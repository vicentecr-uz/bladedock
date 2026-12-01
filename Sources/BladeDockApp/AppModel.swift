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

        launchProcess(command, trackAsStream: true)
    }

    func disconnect() {
        if let process = streamProcess, process.isRunning {
            process.terminate()
        }
        streamProcess = nil
        isStreamRunning = false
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

    func copyWindowsSetupScript() {
        let script = """
        # Run in PowerShell (Administrator) on your Razer Blade 15
        $adapter = Get-NetAdapter | Where-Object { $_.InterfaceDescription -match 'USB4|Thunderbolt' -or $_.Name -match 'Thunderbolt|USB4' } | Select-Object -First 1
        if (-not $adapter) { Write-Error "Plug in the Thunderbolt cable first, then re-run."; exit 1 }
        Set-NetIPInterface -InterfaceIndex $adapter.ifIndex -Dhcp Disabled -ErrorAction SilentlyContinue
        Remove-NetIPAddress -InterfaceIndex $adapter.ifIndex -Confirm:$false -ErrorAction SilentlyContinue
        New-NetIPAddress -InterfaceIndex $adapter.ifIndex -IPAddress \(config.cableHostIP) -PrefixLength 24
        Set-NetConnectionProfile -InterfaceIndex $adapter.ifIndex -NetworkCategory Private
        Write-Host "Thunderbolt ready at \(config.cableHostIP) (Private profile)."
        """
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(script, forType: .string)
    }

    private func launchProcess(_ command: MoonlightCommand, trackAsStream: Bool) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: command.executablePath)
        process.arguments = command.arguments
        process.terminationHandler = { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if trackAsStream {
                    self.streamProcess = nil
                    self.isStreamRunning = false
                }
            }
        }

        do {
            try process.run()
            if trackAsStream {
                streamProcess = process
                isStreamRunning = true
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func focusMoonlightWindow() {
        let apps = NSRunningApplication.runningApplications(
            withBundleIdentifier: MoonlightLauncher.bundleIdentifier
        )
        apps.first?.activate()
    }

    func snapOutToMac() {
        keymapTap.releaseToMac()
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
