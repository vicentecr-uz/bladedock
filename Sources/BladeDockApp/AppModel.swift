import AppKit
import BladeDockCore
import Foundation
import Observation

@MainActor
@Observable
final class AppModel {
    var config: AppConfig {
        didSet {
            AppConfigStore.save(config)
            keymapTap.updateConfig(config.keymap)
            syncKeymapTapState()
        }
    }

    var bridgeStatus = ThunderboltBridgeStatus(
        serviceExists: false,
        serviceEnabled: false,
        ipAddress: nil,
        subnetMask: nil,
        mtu: nil,
        interfaceActive: false
    )
    var connectionState: ConnectionState = .waitingForCable
    var isMoonlightInstalled: Bool = MoonlightLauncher.isInstalled()
    var hasAccessibilityPermission: Bool = KeymapEventTap.hasAccessibilityPermission(prompt: false)
    var isKeymapTapActive: Bool = false
    var isInputHooked: Bool = false
    var isStreamRunning: Bool = false
    var activeStreamUsesRelativeMouse: Bool = false
    var lastError: String?
    var activePairingPIN: String?

    private var streamProcess: Process?
    private let keymapTap: KeymapEventTap
    private var monitor: ThunderboltMonitor?

    init() {
        let loaded = AppConfigStore.load()
        self.config = loaded
        self.keymapTap = KeymapEventTap(config: loaded.keymap)

        self.keymapTap.onHookStateChanged = { [weak self] hooked in
            self?.isInputHooked = hooked
        }
        self.keymapTap.onSnapOut = { [weak self] in
            self?.snapOutToMac()
        }

        self.monitor = ThunderboltMonitor(
            configProvider: { [weak self] in
                self?.config ?? AppConfig()
            },
            onUpdate: { [weak self] bridge, state, didJustConnectCable in
                guard let self else { return }
                self.bridgeStatus = bridge
                self.connectionState = state
                self.isMoonlightInstalled = MoonlightLauncher.isInstalled()
                self.hasAccessibilityPermission = KeymapEventTap.hasAccessibilityPermission(prompt: false)
                self.syncKeymapTapState()

                if didJustConnectCable && self.config.autoLaunchOnCable && !self.isStreamRunning {
                    self.connect(displayModeOverride: nil)
                }
            }
        )

        syncKeymapTapState()
        monitor?.start()
    }

    var isThunderboltConfigured: Bool {
        bridgeStatus.isConfigured(for: config)
    }

    func refreshDiagnostics() {
        isMoonlightInstalled = MoonlightLauncher.isInstalled()
        hasAccessibilityPermission = KeymapEventTap.hasAccessibilityPermission(prompt: false)
        syncKeymapTapState()
        Task {
            await monitor?.refreshNow()
        }
    }

    func requestAccessibilityPermission() {
        hasAccessibilityPermission = KeymapEventTap.hasAccessibilityPermission(prompt: true)
        syncKeymapTapState()
    }

    func configureThunderboltBridge() {
        lastError = nil
        do {
            try AdminSetupRunner.configureThunderboltBridge(config: config)
            refreshDiagnostics()
        } catch {
            lastError = error.localizedDescription
        }
    }

    func connect(displayModeOverride: StreamDisplayMode? = nil) {
        lastError = nil
        guard MoonlightLauncher.isInstalled() else {
            lastError = "Moonlight.app not found in /Applications."
            return
        }

        if let existing = streamProcess, existing.isRunning {
            focusMoonlightWindow()
            return
        }

        guard let target = config.resolvedHost(cableReachable: connectionState.isCableReady) else {
            lastError = "No host address configured."
            return
        }

        let command = MoonlightLauncher.streamCommand(
            config: config,
            host: target.host,
            route: target.route,
            displayModeOverride: displayModeOverride
        )

        launchProcess(command, trackAsStream: true, relativeMouse: !config.absoluteMouse)
    }

    func disconnect() {
        if let process = streamProcess, process.isRunning {
            process.terminate()
        }
        streamProcess = nil
        isStreamRunning = false
        activeStreamUsesRelativeMouse = false
    }

    func openMoonlightApp() {
        lastError = nil
        let appURL = URL(fileURLWithPath: "/Applications/Moonlight.app")
        guard FileManager.default.fileExists(atPath: appURL.path) else {
            lastError = "Moonlight.app not found in /Applications."
            return
        }
        NSWorkspace.shared.open(appURL)
    }

    func startPairing() {
        lastError = nil
        guard MoonlightLauncher.isInstalled() else {
            lastError = "Moonlight.app not found in /Applications."
            return
        }
        let host = config.cableHostIP.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty else {
            lastError = "Set the Razer Thunderbolt IP first."
            return
        }

        let pin = String(format: "%04d", Int.random(in: 0...9999))
        activePairingPIN = pin
        let command = MoonlightLauncher.pairCommand(host: host, pin: pin)
        launchProcess(command, trackAsStream: false)
    }

    func mountSMBDrive() {
        lastError = nil
        guard let url = config.smbURL else {
            lastError = "Invalid SMB host or share."
            return
        }
        NSWorkspace.shared.open(url)
    }

    /// Copies the Razer PowerShell setup script. Returns nil on success, or a validation error message.
    func copyWindowsSetupScript() -> String? {
        guard let script = NetworkDiagnostics.windowsSetupPowerShell(for: config) else {
            return "Razer Cable IP must be a valid IPv4 address."
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(script, forType: .string)
        return nil
    }

    private func launchProcess(_ command: MoonlightCommand, trackAsStream: Bool, relativeMouse: Bool = false) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: command.executablePath)
        process.arguments = command.arguments
        process.terminationHandler = { [weak self] terminated in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if trackAsStream, self.streamProcess === terminated {
                    self.streamProcess = nil
                    self.isStreamRunning = false
                    self.activeStreamUsesRelativeMouse = false
                }
            }
        }

        do {
            try process.run()
            if trackAsStream {
                streamProcess = process
                isStreamRunning = true
                activeStreamUsesRelativeMouse = relativeMouse
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func focusMoonlightWindow() {
        if let pid = streamProcess?.processIdentifier,
           let running = NSRunningApplication(processIdentifier: pid)
        {
            running.unhide()
            running.activate()
            return
        }
        if let first = NSRunningApplication.runningApplications(
            withBundleIdentifier: MoonlightLauncher.bundleIdentifier
        ).first {
            first.unhide()
            first.activate()
        }
    }

    func snapOutToMac() {
        keymapTap.releaseToMac(targetPID: streamProcess?.processIdentifier)
    }

    private func syncKeymapTapState() {
        // Keep the tap alive whenever Accessibility is granted so the Snap-Out keybind always works.
        if hasAccessibilityPermission {
            isKeymapTapActive = keymapTap.start()
        } else {
            keymapTap.stop()
            isKeymapTapActive = false
        }
    }
}
