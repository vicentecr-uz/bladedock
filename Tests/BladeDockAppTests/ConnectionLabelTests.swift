@testable import BladeDockApp
import SwiftUI
import Testing

@Test @MainActor
func connectionLabelUsesTheSameRolesAcrossSurfaces() {
    #expect(ConnectionLabel(state: .waitingForCable).tint == .secondary)
    #expect(ConnectionLabel(state: .bridgeDisabled).tint == .orange)
    #expect(ConnectionLabel(state: .cableConnected(host: "local")).tint == .green)
    #expect(ConnectionLabel(state: .remoteConnected(host: "remote")).tint == .blue)
}
