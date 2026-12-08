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
            syncClipboardServiceState()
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
    var clipboardSyncStatus: ClipboardSyncStatus = .disabled
    var isStreamRunning: Bool = false
    var lastError: String?
    var activePairingPIN: String?

    private var streamProcess: Process?
    private var activeStreamHost: String?
    private var didQuitActiveStream: Bool = false
    private var helperPIDs: Set<pid_t> = []
    private let keymapTap: KeymapEventTap
    private var clipboardSync: ClipboardSyncService?
    private var monitor: ThunderboltMonitor?
    @ObservationIgnored nonisolated(unsafe) private var appLaunchObserver: NSObjectProtocol?
    @ObservationIgnored nonisolated(unsafe) private var appTerminateObserver: NSObjectProtocol?

    init() {
        let loaded = AppConfigStore.load()
        AppConfigStore.save(loaded)
        self.config = loaded
        self.keymapTap = KeymapEventTap(config: loaded.keymap)

        self.keymapTap.onSnapOut = { [weak self] in
            self?.snapOutToMac()
        }

        self.clipboardSync = ClipboardSyncService { [weak self] status in
            self?.clipboardSyncStatus = status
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
                self.syncStreamRunningState()
                self.syncKeymapTapState()
                self.syncClipboardServiceState()

                if didJustConnectCable && self.config.autoLaunchOnCable && !self.isStreamRunning {
                    self.connect(displayModeOverride: nil)
                }
            }
        )

        installMoonlightObservers()
        syncStreamRunningState()
        syncKeymapTapState()
        syncClipboardServiceState()
        monitor?.start()
    }

    deinit {
        if let observer = appLaunchObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        if let observer = appTerminateObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
    }

    var isThunderboltConfigured: Bool {
        bridgeStatus.isConfigured(for: config)
    }

    func refreshDiagnostics() {
        isMoonlightInstalled = MoonlightLauncher.isInstalled()
        hasAccessibilityPermission = KeymapEventTap.hasAccessibilityPermission(prompt: false)
        syncStreamRunningState()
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

        if (streamProcess?.isRunning == true) || !runningMoonlightApps().isEmpty {
            syncStreamRunningState()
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
            displayModeOverride: displayModeOverride,
            // Moonlight opens on the main screen; its fullscreen Space sits below the notch.
            screenAspect: NSScreen.screens.first.map { Double($0.frame.width / ($0.frame.height - $0.safeAreaInsets.top)) }
        )

        activeStreamHost = target.host
        didQuitActiveStream = false
        launchProcess(command, trackAsStream: true)
    }

    func disconnect() {
        let hostToQuit = activeStreamHost
            ?? config.resolvedHost(cableReachable: connectionState.isCableReady)?.host
        if let process = streamProcess, process.isRunning {
            process.terminate()
        }
        for app in runningMoonlightApps() {
            app.terminate()
        }
        streamProcess = nil
        isStreamRunning = false
        if let hostToQuit {
            quitHostSessionOnce(host: hostToQuit)
        }
        activeStreamHost = nil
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
            return "Mac and Razer Cable IPs must be valid IPv4 addresses."
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(script, forType: .string)
        return nil
    }

    /// Copies the Windows Clipboard Sync installer PowerShell script. Returns nil on success, or a validation error message.
    func copyWindowsClipboardScript() -> String? {
        guard let script = ClipboardSyncProtocol.windowsClipboardInstallerPowerShell(for: config) else {
            return "Mac Cable IP must be a valid IPv4 address."
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(script, forType: .string)
        return nil
    }

    private func launchProcess(_ command: MoonlightCommand, trackAsStream: Bool) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: command.executablePath)
        process.arguments = command.arguments
        if !command.environment.isEmpty {
            process.environment = ProcessInfo.processInfo.environment.merging(command.environment) { $1 }
        }
        process.terminationHandler = { [weak self] terminated in
            let terminatedPID = terminated.processIdentifier
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.helperPIDs.remove(terminatedPID)
                if trackAsStream, self.streamProcess === terminated {
                    let hostToQuit = self.activeStreamHost
                    self.streamProcess = nil
                    self.activeStreamHost = nil
                    self.syncStreamRunningState()
                    if let hostToQuit, !self.isStreamRunning {
                        self.quitHostSessionOnce(host: hostToQuit)
                    }
                }
            }
        }

        do {
            try process.run()
            if trackAsStream {
                streamProcess = process
                isStreamRunning = true
            } else {
                helperPIDs.insert(process.processIdentifier)
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func quitHostSessionOnce(host: String) {
        guard !didQuitActiveStream, MoonlightLauncher.isInstalled() else { return }
        didQuitActiveStream = true

        let command = MoonlightLauncher.quitCommand(host: host)
        let quitProcess = Process()
        quitProcess.executableURL = URL(fileURLWithPath: command.executablePath)
        quitProcess.arguments = command.arguments
        quitProcess.standardOutput = FileHandle.nullDevice
        quitProcess.standardError = FileHandle.nullDevice
        quitProcess.terminationHandler = { [weak self] terminated in
            let terminatedPID = terminated.processIdentifier
            Task { @MainActor [weak self] in
                self?.helperPIDs.remove(terminatedPID)
            }
        }

        do {
            try quitProcess.run()
            helperPIDs.insert(quitProcess.processIdentifier)
            // Cap wait so an already-unplugged cable never leaves a lingering Moonlight CLI helper.
            Task {
                try? await Task.sleep(for: .seconds(5))
                if quitProcess.isRunning {
                    quitProcess.terminate()
                }
            }
        } catch {
            // Best-effort cleanup; ignore if host is already unreachable.
        }
    }

    private func runningMoonlightApps() -> [NSRunningApplication] {
        NSRunningApplication.runningApplications(
            withBundleIdentifier: MoonlightLauncher.bundleIdentifier
        ).filter { !$0.isTerminated && !helperPIDs.contains($0.processIdentifier) }
    }

    private func syncStreamRunningState() {
        let running = (streamProcess?.isRunning == true) || !runningMoonlightApps().isEmpty
        if running && !isStreamRunning {
            // Re-attached to an existing Moonlight instance (e.g. after BladeDock restarted).
            didQuitActiveStream = false
        }
        isStreamRunning = running
    }

    private func installMoonlightObservers() {
        let nc = NSWorkspace.shared.notificationCenter
        appLaunchObserver = nc.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard app?.bundleIdentifier == MoonlightLauncher.bundleIdentifier else { return }
            Task { @MainActor [weak self] in
                self?.syncStreamRunningState()
            }
        }

        appTerminateObserver = nc.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard app?.bundleIdentifier == MoonlightLauncher.bundleIdentifier else { return }
            let pid = app?.processIdentifier ?? 0
            Task { @MainActor [weak self] in
                guard let self else { return }
                let wasHelper = self.helperPIDs.remove(pid) != nil
                guard !wasHelper else { return }
                let wasRunning = self.isStreamRunning
                self.syncStreamRunningState()
                if wasRunning && !self.isStreamRunning {
                    let hostToQuit = self.activeStreamHost
                        ?? self.config.resolvedHost(cableReachable: self.connectionState.isCableReady)?.host
                    self.activeStreamHost = nil
                    if let hostToQuit {
                        self.quitHostSessionOnce(host: hostToQuit)
                    }
                }
            }
        }
    }

    private func focusMoonlightWindow() {
        if let pid = streamProcess?.processIdentifier,
           let running = NSRunningApplication(processIdentifier: pid),
           !running.isTerminated
        {
            running.unhide()
            running.activate()
            return
        }
        if let first = runningMoonlightApps().first {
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

    private func syncClipboardServiceState() {
        clipboardSync?.reconfigure(config: config, bridgeReady: isThunderboltConfigured)
    }
}
