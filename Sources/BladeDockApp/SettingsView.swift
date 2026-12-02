import AppKit
import BladeDockCore
import SwiftUI

struct SettingsView: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            compactHeader
            Divider()
            TabView {
                GeneralSettingsTab(model: model)
                    .tabItem { Label("General", systemImage: "cable.connector") }

                DisplaySettingsTab(model: model)
                    .tabItem { Label("Display", systemImage: "display") }

                KeymapSettingsTab(model: model)
                    .tabItem { Label("Keymap", systemImage: "keyboard") }

                RazerSetupTab(model: model)
                    .tabItem { Label("Razer Setup", systemImage: "checklist") }
            }
        }
        .frame(width: 560, height: 560)
    }

    private var compactHeader: some View {
        HStack(spacing: 12) {
            Image(systemName: model.connectionState.symbolName)
                .font(.title3)
                .foregroundStyle(headerStatusColor)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 2) {
                Text("Razer Blade 15")
                    .font(.headline)
                Text(model.connectionState.title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if model.isStreamRunning {
                Button("Focus Windows") {
                    model.connect(displayModeOverride: nil)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button("Disconnect", role: .destructive) {
                    model.disconnect()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            } else {
                Button("Connect") {
                    model.connect(displayModeOverride: nil)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }

            Button {
                model.refreshDiagnostics()
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.borderless)
            .help("Refresh status")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var headerStatusColor: Color {
        switch model.connectionState {
        case .cableConnected: .green
        case .remoteConnected: .blue
        case .waitingForCable: .secondary
        case .bridgeDisabled: .orange
        }
    }
}

private struct GeneralSettingsTab: View {
    @Bindable var model: AppModel

    var body: some View {
        Form {
            Section("System Status") {
                StatusRow(
                    title: "Moonlight",
                    ready: model.isMoonlightInstalled,
                    detail: model.isMoonlightInstalled ? "/Applications/Moonlight.app" : "Not installed"
                )

                HStack {
                    StatusRow(
                        title: "Thunderbolt Bridge",
                        ready: model.isThunderboltConfigured,
                        detail: thunderboltDetail
                    )
                    if !model.isThunderboltConfigured {
                        Button("Configure") {
                            model.configureThunderboltBridge()
                        }
                    }
                }

                HStack {
                    StatusRow(
                        title: "Accessibility (Keymap)",
                        ready: model.hasAccessibilityPermission,
                        detail: model.hasAccessibilityPermission ? "Granted" : "Required"
                    )
                    if !model.hasAccessibilityPermission {
                        Button("Grant") {
                            model.requestAccessibilityPermission()
                        }
                    }
                }

                StatusRow(
                    title: "Clipboard Sync",
                    ready: model.clipboardSyncStatus.isReady,
                    detail: model.clipboardSyncStatus.label
                )
            }

            Section("Connection") {
                Picker("Route", selection: $model.config.transportPreference) {
                    ForEach(TransportPreference.allCases) { option in
                        Text(option.label).tag(option)
                    }
                }
                TextField("Mac Cable IP", text: $model.config.macCableIP)
                TextField("Razer Cable IP", text: $model.config.cableHostIP)
                TextField("Remote / Tailscale Host", text: $model.config.remoteHost)
                TextField("Apollo App Name", text: $model.config.hostAppName)
                Toggle("Clipboard Sync (Text, Images & Files)", isOn: $model.config.clipboardSyncEnabled)
                Toggle("Auto-launch on Cable Plug-in", isOn: $model.config.autoLaunchOnCable)
            }

            Section("Storage") {
                TextField("SMB Share Name", text: $model.config.smbSharePath)
            }

            if let error = model.lastError {
                Section {
                    Text(error)
                        .foregroundStyle(.red)
                        .font(.callout)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var thunderboltDetail: String {
        if !model.bridgeStatus.serviceEnabled {
            return "Disabled"
        }
        let ip = model.bridgeStatus.ipAddress ?? "No IP"
        let mtu = model.bridgeStatus.mtu.map { "MTU \($0)" } ?? "MTU ?"
        return "\(ip) · \(mtu)"
    }
}

private struct DisplaySettingsTab: View {
    @Bindable var model: AppModel

    var body: some View {
        Form {
            Section("Window & Resolution") {
                Picker("Display Mode", selection: $model.config.displayMode) {
                    ForEach(StreamDisplayMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }

                Picker("Resolution", selection: $model.config.displayPreset) {
                    ForEach(DisplayPreset.allCases) { preset in
                        Text(preset.label).tag(preset)
                    }
                }

                if model.config.displayPreset == .custom {
                    HStack {
                        TextField("Width", value: $model.config.customWidth, format: .number)
                        Text("×")
                        TextField("Height", value: $model.config.customHeight, format: .number)
                        Text("px").foregroundStyle(.secondary)
                    }
                }

                Picker("Refresh Rate", selection: $model.config.fps) {
                    Text("60 Hz").tag(60)
                    Text("90 Hz").tag(90)
                    Text("120 Hz").tag(120)
                }
            }

            Section("Stream Quality") {
                HStack {
                    Text("Cable Bitrate")
                    Slider(
                        value: Binding(
                            get: { Double(model.config.cableBitrateKbps) / 1000.0 },
                            set: { model.config.cableBitrateKbps = Int($0) * 1000 }
                        ),
                        in: 50...300,
                        step: 10
                    )
                    Text("\(model.config.cableBitrateKbps / 1000) Mbps")
                        .monospacedDigit()
                        .frame(width: 72, alignment: .trailing)
                }

                HStack {
                    Text("Remote Bitrate")
                    Slider(
                        value: Binding(
                            get: { Double(model.config.remoteBitrateKbps) / 1000.0 },
                            set: { model.config.remoteBitrateKbps = Int($0) * 1000 }
                        ),
                        in: 10...100,
                        step: 5
                    )
                    Text("\(model.config.remoteBitrateKbps / 1000) Mbps")
                        .monospacedDigit()
                        .frame(width: 72, alignment: .trailing)
                }

                Picker("Codec", selection: $model.config.videoCodec) {
                    ForEach(VideoCodecOption.allCases) { codec in
                        Text(codec.label).tag(codec)
                    }
                }

                Toggle("YUV 4:4:4 (Crisp Text)", isOn: $model.config.yuv444)
                Toggle("HDR", isOn: $model.config.hdr)
                Toggle("V-Sync", isOn: $model.config.vsync)
                Toggle("Frame Pacing", isOn: $model.config.framePacing)
            }

            Section("Input & Session") {
                Toggle("Absolute Mouse (Desktop Mode)", isOn: $model.config.absoluteMouse)
                Toggle("Reverse Scroll Direction", isOn: $model.config.reverseScrollDirection)
                Toggle("Mute on Focus Loss", isOn: $model.config.muteOnFocusLoss)
                Toggle("Prevent Mac Sleep", isOn: $model.config.keepAwake)
                Picker("Capture System Keys", selection: $model.config.captureSystemKeys) {
                    ForEach(CaptureSystemKeysOption.allCases) { option in
                        Text(option.label).tag(option)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct KeymapSettingsTab: View {
    @Bindable var model: AppModel
    @State private var newFromKey: UInt16 = MacKeyCode.isoSection
    @State private var newToKey: UInt16 = MacKeyCode.grave

    var body: some View {
        Form {
            Section("Modifier Layout") {
                Toggle("Active While Moonlight Is Focused", isOn: $model.config.keymap.enabled)

                Picker("Profile", selection: $model.config.keymap.profile) {
                    ForEach(KeymapProfile.allCases) { profile in
                        Text(profile.label).tag(profile)
                    }
                }

                Picker("Snap Out to macOS", selection: $model.config.keymap.snapOutShortcut) {
                    ForEach(SnapOutShortcut.allCases) { shortcut in
                        Text(shortcut.label).tag(shortcut)
                    }
                }

                Toggle("Use F1–F12 as Standard Function Keys", isOn: $model.config.keymap.useStandardFunctionKeys)
                Toggle("Guard ⌘Q", isOn: $model.config.keymap.guardCmdQ)
            }

            Section("Custom Key Remaps") {
                ForEach(model.config.keymap.customOverrides) { item in
                    HStack {
                        Text(MacKeyCode.name(for: item.fromKeyCode))
                        Image(systemName: "arrow.right")
                            .foregroundStyle(.secondary)
                        Text(MacKeyCode.name(for: item.toKeyCode))
                        Spacer()
                        Button(role: .destructive) {
                            model.config.keymap.customOverrides.removeAll { $0.id == item.id }
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                    }
                }

                HStack {
                    Picker("From", selection: $newFromKey) {
                        ForEach(MacKeyCode.selectableKeys) { key in
                            Text(key.name).tag(key.code)
                        }
                    }
                    .labelsHidden()

                    Image(systemName: "arrow.right")
                        .foregroundStyle(.secondary)

                    Picker("To", selection: $newToKey) {
                        ForEach(MacKeyCode.selectableKeys) { key in
                            Text(key.name).tag(key.code)
                        }
                    }
                    .labelsHidden()

                    Button("Add") {
                        let override = KeyOverride(fromKeyCode: newFromKey, toKeyCode: newToKey)
                        model.config.keymap.customOverrides.removeAll { $0.fromKeyCode == newFromKey }
                        model.config.keymap.customOverrides.append(override)
                    }
                    .disabled(newFromKey == newToKey)
                }
            }

            Section("Key Preview") {
                KeymapTesterView(config: model.config.keymap)
            }
        }
        .formStyle(.grouped)
    }
}

private struct RazerSetupTab: View {
    @Bindable var model: AppModel
    @State private var copied = false
    @State private var copyError: String?
    @State private var copiedClipboard = false
    @State private var clipboardCopyError: String?

    var body: some View {
        Form {
            Section("Razer Blade 15 Checklist") {
                LabeledContent("1. Cable") {
                    Text("Certified Thunderbolt 3/4 cable")
                        .foregroundStyle(.secondary)
                }
                LabeledContent("2. Host App") {
                    Link("Download Apollo", destination: URL(string: "https://github.com/ClassicOldSong/Apollo/releases")!)
                }
                LabeledContent("3. Static IP") {
                    VStack(alignment: .trailing, spacing: 4) {
                        HStack(spacing: 8) {
                            Text("\(model.config.cableHostIP) / 24")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                            Button(copied ? "Copied" : "Copy PowerShell") {
                                copyError = model.copyWindowsSetupScript()
                                copied = (copyError == nil)
                            }
                        }
                        if let copyError {
                            Text(copyError)
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                    }
                }
                .onChange(of: model.config.cableHostIP) {
                    copied = false
                    copyError = nil
                }
                .onChange(of: model.config.macCableIP) {
                    copied = false
                    copyError = nil
                }
                LabeledContent("4. Pair Once") {
                    HStack(spacing: 8) {
                        if let pin = model.activePairingPIN {
                            Text("PIN: \(pin)")
                                .font(.body.monospacedDigit().bold())
                        }
                        Button("Start Pairing") {
                            model.startPairing()
                        }
                    }
                }
                LabeledContent("5. Clipboard Sync") {
                    VStack(alignment: .trailing, spacing: 4) {
                        HStack(spacing: 8) {
                            Text(model.clipboardSyncStatus.label)
                                .foregroundStyle(.secondary)
                            Button(copiedClipboard ? "Copied" : "Copy PowerShell") {
                                clipboardCopyError = model.copyWindowsClipboardScript()
                                copiedClipboard = (clipboardCopyError == nil)
                            }
                        }
                        if let clipboardCopyError {
                            Text(clipboardCopyError)
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                    }
                }
                .onChange(of: model.config.macCableIP) {
                    copiedClipboard = false
                    clipboardCopyError = nil
                }
                LabeledContent("6. Remote (Later)") {
                    Link("Install Tailscale", destination: URL(string: "https://tailscale.com/download/windows")!)
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct StatusRow: View {
    let title: String
    let ready: Bool
    let detail: String

    var body: some View {
        HStack {
            Image(systemName: ready ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(ready ? .green : .orange)
            Text(title)
            Spacer()
            Text(detail)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }
}

private struct KeymapTesterView: View {
    let config: KeymapConfig
    @State private var lastSummary = "Click here and press any key"

    var body: some View {
        KeyCaptureRepresentable(config: config, summary: $lastSummary)
            .frame(height: 36)
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(.quaternary, lineWidth: 1)
            )
            .overlay(
                Text(lastSummary)
                    .font(.callout.monospaced())
                    .foregroundStyle(.primary)
                    .allowsHitTesting(false)
            )
    }
}

private struct KeyCaptureRepresentable: NSViewRepresentable {
    let config: KeymapConfig
    @Binding var summary: String

    func makeNSView(context: Context) -> KeyCaptureNSView {
        let view = KeyCaptureNSView()
        view.onSummary = { summary = $0 }
        view.config = config
        return view
    }

    func updateNSView(_ nsView: KeyCaptureNSView, context: Context) {
        nsView.config = config
        nsView.onSummary = { summary = $0 }
    }
}

private final class KeyCaptureNSView: NSView {
    var config = KeymapConfig()
    var onSummary: ((String) -> Void)?
    private var previewEngine = KeymapEngine()

    override var acceptsFirstResponder: Bool { true }

    override func becomeFirstResponder() -> Bool {
        KeymapEventTap.isPreviewCapturing = true
        return super.becomeFirstResponder()
    }

    override func resignFirstResponder() -> Bool {
        KeymapEventTap.isPreviewCapturing = false
        return super.resignFirstResponder()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil {
            KeymapEventTap.isPreviewCapturing = false
        }
        super.viewWillMove(toWindow: newWindow)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        KeymapEventTap.isPreviewCapturing = true
        onSummary?("Listening — press a key combo")
    }

    override func keyDown(with event: NSEvent) {
        report(kind: .keyDown, event: event)
    }

    override func flagsChanged(with event: NSEvent) {
        report(kind: .flagsChanged, event: event)
    }

    private func report(kind: KeyEventKind, event: NSEvent) {
        let mask = modifierMask(from: event.modifierFlags)
        let input = KeyEventInput(kind: kind, keyCode: event.keyCode, modifiers: mask)
        let action = previewEngine.process(input, config: config)

        // Ignore bare modifier-up releases in preview so pressing a mouse side button keeps its pressed label visible.
        if kind == .flagsChanged && mask.isEmpty {
            return
        }

        let inputKeyName = (kind == .flagsChanged && event.keyCode == 0)
            ? (mask.displaySymbols.isEmpty ? "Modifier" : "Mouse \(mask.displaySymbols)")
            : "\(mask.displaySymbols)\(MacKeyCode.name(for: event.keyCode))"

        switch action {
        case .passThrough:
            let winMod = mask.windowsDisplayNames
            let winLabel = winMod.isEmpty ? MacKeyCode.name(for: event.keyCode) : "\(winMod)+\(MacKeyCode.name(for: event.keyCode))"
            onSummary?("\(inputKeyName) → \(winLabel)")
        case .suppress:
            onSummary?("\(inputKeyName) → Blocked")
        case .snapOut:
            onSummary?("\(inputKeyName) → Snap Out to macOS")
        case let .rewrite(newCode, newMask), let .rewriteAsFlagsChanged(newCode, newMask):
            let winMod = newMask.windowsDisplayNames
            let winLabel = winMod.isEmpty ? MacKeyCode.name(for: newCode) : "\(winMod)+\(MacKeyCode.name(for: newCode))"
            onSummary?("\(inputKeyName) → \(winLabel)")
        }
    }

    private func modifierMask(from flags: NSEvent.ModifierFlags) -> ModifierMask {
        var mask: ModifierMask = []
        if flags.contains(.command) { mask.insert(.command) }
        if flags.contains(.option) { mask.insert(.option) }
        if flags.contains(.control) { mask.insert(.control) }
        if flags.contains(.shift) { mask.insert(.shift) }
        if flags.contains(.capsLock) { mask.insert(.capsLock) }
        if flags.contains(.function) { mask.insert(.function) }
        return mask
    }
}
