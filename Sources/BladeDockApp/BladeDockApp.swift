import AppKit
import SwiftUI

@main
struct BladeDockApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        Window("BladeDock", id: "zen-stage") {
            ZenStageView(model: model)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 920, height: 580)

        MenuBarExtra("BladeDock", systemImage: model.connectionState.symbolName) {
            MenuBarView(model: model)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(model: model)
        }
    }
}
