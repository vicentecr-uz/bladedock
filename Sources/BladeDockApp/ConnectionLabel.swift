import SwiftUI

struct ConnectionLabel: View {
    let state: ConnectionState

    var body: some View {
        Group {
            Image(systemName: state.symbolName)
                .font(.title3)
                .foregroundStyle(tint)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 2) {
                Text("Razer Blade 15")
                    .font(.headline)
                Text(state.title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    var tint: Color {
        switch state {
        case .cableConnected: .green
        case .remoteConnected: .blue
        case .waitingForCable: .secondary
        case .bridgeDisabled: .orange
        }
    }
}
