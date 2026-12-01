import AppKit
import SwiftUI

@main
struct BladeDockApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        Window("BladeDock", id: "main") {
            SettingsView(model: model)
        }
        .windowResizability(.contentSize)
        .defaultSize(width: 560, height: 560)

        MenuBarExtra("BladeDock", systemImage: model.connectionState.symbolName) {
            MenuBarView(model: model)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(model: model)
        }
    }
}
