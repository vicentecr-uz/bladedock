import AppKit
import BladeDockCore
import SwiftUI

struct MenuBarView: View {
    @Bindable var model: AppModel
    @Environment(\.openSettings) private var openSettings
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            statusHeader

            Divider()

            VStack(spacing: 6) {
                if model.isStreamRunning {
                    Button {
                        model.connect(displayModeOverride: nil)
                    } label: {
                        Label("Focus Razer Window", systemImage: "macwindow")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.borderedProminent)

                    Button(role: .destructive) {
                        model.disconnect()
                    } label: {
                        Label("Disconnect", systemImage: "xmark.circle")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.bordered)
                } else {
                    Button {
                        model.connect(displayModeOverride: .windowed)
                    } label: {
                        Label("Connect Floating Window", systemImage: "macwindow.on.rectangle")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.borderedProminent)

                    Button {
                        model.connect(displayModeOverride: .borderless)
                    } label: {
                        Label("Connect Borderless Retina", systemImage: "rectangle.inset.filled")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.bordered)
                }
            }

            if !model.isThunderboltConfigured || !model.hasAccessibilityPermission {
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    if !model.isThunderboltConfigured {
                        Button {
                            model.configureThunderboltBridge()
                        } label: {
                            Label("Configure Thunderbolt Bridge", systemImage: "bolt.shield")
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.bordered)
                    }

                    if !model.hasAccessibilityPermission {
                        Button {
                            model.requestAccessibilityPermission()
                        } label: {
                            Label("Enable Keymap Permission", systemImage: "keyboard")
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Toggle("Razer Keymap", isOn: $model.config.keymap.enabled)
                Toggle("Auto-launch on Cable", isOn: $model.config.autoLaunchOnCable)
            }
            .toggleStyle(.switch)
            .controlSize(.small)

            Divider()

            VStack(alignment: .leading, spacing: 4) {
                MenuActionRow(title: "Open Dock Window", systemImage: "macwindow") {
                    openWindow(id: "zen-stage")
                    NSApp.activate(ignoringOtherApps: true)
                }
                MenuActionRow(title: "Mount 2 TB Drive", systemImage: "externaldrive.connected.to.line.below") {
                    model.mountSMBDrive()
                }
                MenuActionRow(title: "Open Moonlight", systemImage: "display") {
                    model.openMoonlightApp()
                }
                MenuActionRow(title: "Settings…", systemImage: "gearshape") {
                    openSettings()
                    NSApp.activate(ignoringOtherApps: true)
                }
                MenuActionRow(title: "Quit BladeDock", systemImage: "power") {
                    NSApp.terminate(nil)
                }
            }

            if let error = model.lastError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(width: 280)
    }

    private var statusHeader: some View {
        HStack(spacing: 10) {
            Image(systemName: model.connectionState.symbolName)
                .font(.title3)
                .foregroundStyle(statusColor)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 2) {
                Text("Razer Blade 15")
                    .font(.headline)
                Text(model.connectionState.title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                model.refreshDiagnostics()
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.borderless)
            .help("Refresh status")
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

private struct MenuActionRow: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, 3)
    }
}
