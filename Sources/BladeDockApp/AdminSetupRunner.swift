import AppKit
import BladeDockCore
import Foundation

enum AdminSetupError: LocalizedError {
    case invalidConfiguration
    case cancelledOrFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidConfiguration:
            return "Invalid IPv4 address, subnet mask, or MTU (must be 1500–9000)."
        case let .cancelledOrFailed(message):
            return message
        }
    }
}

enum AdminSetupRunner {
    /// Triggers the native macOS Touch ID / administrator dialog to enable and configure Thunderbolt Bridge.
    static func configureThunderboltBridge(config: AppConfig) throws {
        guard let shellCommand = NetworkDiagnostics.configureThunderboltShellCommand(for: config) else {
            throw AdminSetupError.invalidConfiguration
        }

        let escaped = shellCommand
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let source = "do shell script \"\(escaped)\" with administrator privileges"

        guard let script = NSAppleScript(source: source) else {
            throw AdminSetupError.cancelledOrFailed("Could not initialize AppleScript.")
        }

        var errorInfo: NSDictionary?
        script.executeAndReturnError(&errorInfo)
        if let errorInfo {
            let message = (errorInfo[NSAppleScript.errorBriefMessage] as? String)
                ?? (errorInfo[NSAppleScript.errorMessage] as? String)
                ?? "Administrator authorization failed."
            throw AdminSetupError.cancelledOrFailed(message)
        }
    }
}
