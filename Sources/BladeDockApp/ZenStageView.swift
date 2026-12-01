import AppKit
import BladeDockCore
import SwiftUI

/// Zen-browser-inspired thin-chrome Dock window with hover-reveal top bar and left sidebar.
///
/// known limit: v1 hosts the live Windows video stream via Moonlight's window while BladeDock
/// provides the thin-chrome dock stage, click-to-hook focus control, and Snap-Out keybind.
/// v2 can embed a Metal/VideoToolbox surface backed by moonlight-common-c directly in this canvas.
struct ZenStageView: View {
    @Bindable var model: AppModel
    @Environment(\.openSettings) private var openSettings

    @State private var isTopChromeHovered = false
    @State private var isLeftStripHovered = false
    @State private var isSidebarPanelHovered = false
    @State private var isSidebarPinned = false

    private var showTopBar: Bool {
        isTopChromeHovered || isSidebarPinned
    }

    private var showSidebar: Bool {
        isLeftStripHovered || isSidebarPanelHovered || isSidebarPinned
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color(red: 0.055, green: 0.06, blue: 0.075)

            // Main viewport canvas with thin Zen-style 6pt outer frame
            canvasSurface
                .padding(6)

            // Left edge hover hotzone + Zen floating sidebar (unified hover footprint)
            HStack(spacing: 0) {
                Color.clear
                    .frame(width: 14)
                    .contentShape(Rectangle())
                    .onHover { hovering in
                        withAnimation(.easeOut(duration: 0.16)) {
                            isLeftStripHovered = hovering
                        }
                    }
                Spacer(minLength: 0)
            }

            if showSidebar {
                zenSidebar
                    .padding(.top, showTopBar ? 42 : 12)
                    .padding(.leading, 8)
                    .padding(.bottom, 12)
                    .transition(.move(edge: .leading).combined(with: .opacity))
                    .onHover { hovering in
                        withAnimation(.easeOut(duration: 0.16)) {
                            isSidebarPanelHovered = hovering
                        }
                    }
            }

            // Top edge hover hotzone + Zen floating title bar
            VStack(spacing: 0) {
                ZStack {
                    Color.clear
                        .frame(height: 18)
                        .contentShape(Rectangle())

                    if showTopBar {
                        zenTitleBar
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
                .onHover { hovering in
                    withAnimation(.easeOut(duration: 0.15)) {
                        isTopChromeHovered = hovering
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .background(ZenWindowAccessor(showTrafficLights: showTopBar))
        .frame(minWidth: 760, minHeight: 480)
        .ignoresSafeArea(.container, edges: .top)
    }

    private var canvasSurface: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(
                    RadialGradient(
                        colors: [
                            Color(red: 0.10, green: 0.11, blue: 0.14),
                            Color(red: 0.06, green: 0.065, blue: 0.08)
                        ],
                        center: .center,
                        startRadius: 40,
                        endRadius: 520
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(
                            model.isInputHooked ? Color.green.opacity(0.45) : Color.white.opacity(0.08),
                            lineWidth: 1
                        )
                )

            VStack(spacing: 18) {
                Image(systemName: model.connectionState.symbolName)
                    .font(.system(size: 30, weight: .light))
                    .foregroundStyle(statusColor)

                VStack(spacing: 4) {
                    Text("Razer Blade 15")
                        .font(.system(size: 18, weight: .semibold))
                        .tracking(-0.3)
                    Text(stageSubtitle)
                        .font(.callout.monospaced())
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 10) {
                    Button {
                        model.connect(displayModeOverride: nil)
                    } label: {
                        Label(
                            model.isStreamRunning ? "Focus Windows" : "Connect",
                            systemImage: model.isStreamRunning ? "macwindow" : "play.fill"
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)

                    if !model.isThunderboltConfigured {
                        Button("Configure Thunderbolt") {
                            model.configureThunderboltBridge()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                    }

                    if !model.hasAccessibilityPermission {
                        Button("Enable Keymap") {
                            model.requestAccessibilityPermission()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                    }
                }

                HStack(spacing: 14) {
                    KeycapPill(label: model.config.keymap.snapOutShortcut.label, detail: "Snap out")
                    KeycapPill(label: "\(model.config.resolvedResolution.width)×\(model.config.resolvedResolution.height)", detail: "\(model.config.fps) Hz")
                    if model.isStreamRunning && model.activeStreamUsesRelativeMouse {
                        KeycapPill(label: "Relative Mouse", detail: "Click stream to capture")
                    } else {
                        KeycapPill(label: model.config.keymap.enabled ? "Razer Keymap" : "Keymap Off", detail: model.config.keymap.profile.shortLabel)
                    }
                }
                .padding(.top, 4)

                if let error = model.lastError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
            .padding(32)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if model.isStreamRunning || model.connectionState.isCableReady {
                model.connect(displayModeOverride: nil)
            }
        }
    }

    private var zenTitleBar: some View {
        HStack(spacing: 10) {
            // Reserve space for native traffic light buttons when revealed
            Spacer().frame(width: 68)

            Button {
                withAnimation(.easeOut(duration: 0.16)) {
                    isSidebarPinned.toggle()
                }
            } label: {
                Image(systemName: isSidebarPinned ? "sidebar.left" : "sidebar.leading")
                    .font(.system(size: 12, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(isSidebarPinned ? .primary : .secondary)
            .help("Pin sidebar")

            Spacer()

            HStack(spacing: 6) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 6, height: 6)
                Text("Razer Blade 15")
                    .font(.system(size: 12, weight: .medium))
                Text("·")
                    .foregroundStyle(.tertiary)
                Text(model.config.cableHostIP)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            HStack(spacing: 8) {
                Text(model.isInputHooked ? "Hooked" : "macOS")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(model.isInputHooked ? .green : .secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(.quaternary.opacity(0.6), in: Capsule())

                Text(model.config.keymap.snapOutShortcut.label)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)

                Button {
                    openSettings()
                    NSApp.activate(ignoringOtherApps: true)
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 12))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Settings")
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 32)
        .background(.ultraThinMaterial)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color.white.opacity(0.08))
                .frame(height: 1)
        }
    }

    private var zenSidebar: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("BladeDock")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    withAnimation(.easeOut(duration: 0.16)) {
                        isSidebarPinned.toggle()
                    }
                } label: {
                    Image(systemName: isSidebarPinned ? "pin.fill" : "pin")
                        .font(.system(size: 11))
                }
                .buttonStyle(.plain)
                .foregroundStyle(isSidebarPinned ? .primary : .secondary)
            }

            VStack(spacing: 6) {
                Button {
                    model.connect(displayModeOverride: .windowed)
                } label: {
                    Label(model.isStreamRunning ? "Focus Windows" : "Floating Window", systemImage: "macwindow")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button {
                    model.connect(displayModeOverride: .borderless)
                } label: {
                    Label("Borderless Retina", systemImage: "rectangle.inset.filled")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                if model.isStreamRunning {
                    Button(role: .destructive) {
                        model.disconnect()
                    } label: {
                        Label("Disconnect", systemImage: "xmark.circle")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Text("Display")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                Picker("Preset", selection: $model.config.displayPreset) {
                    ForEach(DisplayPreset.allCases) { preset in
                        Text(preset.shortLabel).tag(preset)
                    }
                }
                .labelsHidden()
                .controlSize(.small)

                Picker("Hz", selection: $model.config.fps) {
                    Text("60 Hz").tag(60)
                    Text("120 Hz").tag(120)
                }
                .pickerStyle(.segmented)
                .controlSize(.small)
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Toggle("Razer Keymap", isOn: $model.config.keymap.enabled)
                    .toggleStyle(.switch)
                    .controlSize(.small)

                Picker("Profile", selection: $model.config.keymap.profile) {
                    ForEach(KeymapProfile.allCases) { profile in
                        Text(profile.shortLabel).tag(profile)
                    }
                }
                .labelsHidden()
                .controlSize(.small)

                HStack {
                    Text("Snap Out")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Picker("Snap Out", selection: $model.config.keymap.snapOutShortcut) {
                        ForEach(SnapOutShortcut.allCases) { shortcut in
                            Text(shortcut.label).tag(shortcut)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(width: 92)
                }
            }

            Spacer()

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                SidebarLinkButton(title: "Mount 2 TB Drive", systemImage: "externaldrive") {
                    model.mountSMBDrive()
                }
                SidebarLinkButton(title: "Settings…", systemImage: "gearshape") {
                    openSettings()
                    NSApp.activate(ignoringOtherApps: true)
                }
            }
        }
        .padding(12)
        .frame(width: 212)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
    }

    private var stageSubtitle: String {
        switch model.connectionState {
        case .cableConnected(let host): "Thunderbolt · \(host)"
        case .remoteConnected(let host): "Tailscale · \(host)"
        case .waitingForCable: "Waiting for Thunderbolt · \(model.config.cableHostIP)"
        case .bridgeDisabled: "Thunderbolt Bridge Disabled"
        }
    }

    private var statusColor: Color {
        switch model.connectionState {
        case .cableConnected: .green
        case .remoteConnected: .blue
        case .waitingForCable: .secondary
        case .bridgeDisabled: .orange
        }
    }
}

private struct KeycapPill: View {
    let label: String
    let detail: String

    var body: some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.caption.monospaced().weight(.medium))
                .foregroundStyle(.primary)
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Color.white.opacity(0.05), in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
    }
}

private struct SidebarLinkButton: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.callout)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, 2)
    }
}

private struct ZenWindowAccessor: NSViewRepresentable {
    let showTrafficLights: Bool

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            configure(window: view.window)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            configure(window: nsView.window)
        }
    }

    private func configure(window: NSWindow?) {
        guard let window else { return }
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.isMovableByWindowBackground = true
        window.backgroundColor = NSColor(red: 0.055, green: 0.06, blue: 0.075, alpha: 1.0)

        let alpha: CGFloat = showTrafficLights ? 1.0 : 0.0
        for buttonType: NSWindow.ButtonType in [.closeButton, .miniaturizeButton, .zoomButton] {
            window.standardWindowButton(buttonType)?.animator().alphaValue = alpha
        }
    }
}

private extension DisplayPreset {
    var shortLabel: String {
        switch self {
        case .floatingCompact: "1920 × 1200"
        case .floatingLarge: "2560 × 1600"
        case .retinaScaled: "3024 × 1964"
        case .retinaNative16: "3456 × 2234"
        case .custom: "Custom"
        }
    }
}

private extension KeymapProfile {
    var shortLabel: String {
        switch self {
        case .razerPhysical: "Razer Physical"
        case .macShortcuts: "Mac Shortcuts"
        case .passthrough: "Passthrough"
        }
    }
}
