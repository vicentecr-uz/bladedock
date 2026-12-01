import Foundation

public struct ThunderboltBridgeStatus: Equatable, Sendable {
    public let serviceExists: Bool
    public let serviceEnabled: Bool
    public let ipAddress: String?
    public let subnetMask: String?
    public let mtu: Int?
    public let interfaceActive: Bool

    public init(
        serviceExists: Bool,
        serviceEnabled: Bool,
        ipAddress: String?,
        subnetMask: String?,
        mtu: Int?,
        interfaceActive: Bool
    ) {
        self.serviceExists = serviceExists
        self.serviceEnabled = serviceEnabled
        self.ipAddress = ipAddress
        self.subnetMask = subnetMask
        self.mtu = mtu
        self.interfaceActive = interfaceActive
    }

    public func isConfigured(for config: AppConfig) -> Bool {
        serviceExists
            && serviceEnabled
            && ipAddress == config.macCableIP
            && subnetMask == config.cableSubnetMask
            && (mtu ?? 0) >= config.cableMTU
    }
}

public enum NetworkDiagnostics {
    public static let thunderboltServiceName = "Thunderbolt Bridge"
    public static let thunderboltDeviceName = "bridge0"
    public static let apolloHTTPSPort: UInt16 = 47984
    public static let apolloHTTPPort: UInt16 = 47989

    public static func parseServicesList(_ output: String) -> (exists: Bool, enabled: Bool) {
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line == thunderboltServiceName {
                return (true, true)
            }
            if line == "*\(thunderboltServiceName)" {
                return (true, false)
            }
        }
        return (false, false)
    }

    public static func parseServiceInfo(_ output: String) -> (ip: String?, subnet: String?) {
        var ip: String?
        var subnet: String?
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("IP address:") {
                let value = line.dropFirst("IP address:".count).trimmingCharacters(in: .whitespaces)
                if !value.isEmpty && value.lowercased() != "none" {
                    ip = value
                }
            } else if line.hasPrefix("Subnet mask:") {
                let value = line.dropFirst("Subnet mask:".count).trimmingCharacters(in: .whitespaces)
                if !value.isEmpty && value.lowercased() != "none" {
                    subnet = value
                }
            }
        }
        return (ip, subnet)
    }

    public static func parseIfconfigBridge(_ output: String) -> (mtu: Int?, active: Bool) {
        var mtu: Int?
        var active = false

        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if let mtuRange = line.range(of: "mtu ") {
                let tail = line[mtuRange.upperBound...]
                let digits = tail.prefix { $0.isNumber }
                if let parsed = Int(digits) {
                    mtu = parsed
                }
            }
            if line == "status: active" {
                active = true
            }
        }

        return (mtu, active)
    }

    public static func isValidIPv4(_ address: String) -> Bool {
        let octets = address.split(separator: ".", omittingEmptySubsequences: false)
        guard octets.count == 4 else { return false }
        return octets.allSatisfy { part in
            guard !part.isEmpty, part.allSatisfy(\.isNumber), let value = Int(part) else {
                return false
            }
            return (0...255).contains(value)
        }
    }

    /// Generates an idempotent shell command to enable and configure Thunderbolt Bridge.
    /// Returns nil if IP/subnet inputs fail strict IPv4 validation.
    public static func configureThunderboltShellCommand(for config: AppConfig) -> String? {
        guard isValidIPv4(config.macCableIP),
              isValidIPv4(config.cableSubnetMask),
              (1500...9000).contains(config.cableMTU)
        else {
            return nil
        }

        return [
            "/usr/sbin/networksetup -setnetworkserviceenabled '\(thunderboltServiceName)' on",
            "/usr/sbin/networksetup -setmanual '\(thunderboltServiceName)' \(config.macCableIP) \(config.cableSubnetMask)",
            "/usr/sbin/networksetup -setMTU \(thunderboltDeviceName) \(config.cableMTU)"
        ].joined(separator: " && ")
    }
}
