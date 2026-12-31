# Composing BladeDock UI

Follow [MenuBarView](Sources/BladeDockApp/MenuBarView.swift) and [SettingsView](Sources/BladeDockApp/SettingsView.swift). Each header places the same [ConnectionLabel](Sources/BladeDockApp/ConnectionLabel.swift) beside its own actions. The label takes a state, owns the symbol styling and text layout, and leaves spacing between siblings to the enclosing stack.

Use SwiftUI typography, semantic colours and native button roles. Compose a new arrangement locally. Share a view when another surface needs the same behaviour. Pass values and actions from AppModel. Keep networking and device access out of controls and SwiftUI out of BladeDockCore.

Run `scripts/check`. Cover new connection states in [the label tests](Tests/BladeDockAppTests/ConnectionLabelTests.swift). Check both headers for changes to the label.
