import Darwin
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
            && mtu == config.cableMTU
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
    /// Uses `ifconfig` on bridge members and `bridge0` because macOS `networksetup -setMTU` rejects `bridge0`.
    /// Verifies the effective MTU on `bridge0` before succeeding.
    /// Returns nil if IP/subnet/MTU inputs fail strict validation.
    public static func configureThunderboltShellCommand(for config: AppConfig) -> String? {
        guard isValidIPv4(config.macCableIP),
              isValidIPv4(config.cableSubnetMask),
              (1500...9000).contains(config.cableMTU)
        else {
            return nil
        }

        let mtu = config.cableMTU
        return [
            "/usr/sbin/networksetup -setnetworkserviceenabled '\(thunderboltServiceName)' on",
            "/usr/sbin/networksetup -setmanual '\(thunderboltServiceName)' \(config.macCableIP) \(config.cableSubnetMask)",
            "for m in $(/sbin/ifconfig \(thunderboltDeviceName) | /usr/bin/awk '/member:/ {print $2}'); do /sbin/ifconfig \"$m\" mtu \(mtu); done",
            "/sbin/ifconfig \(thunderboltDeviceName) mtu \(mtu)",
            "/sbin/ifconfig \(thunderboltDeviceName) | /usr/bin/grep -q 'mtu \(mtu)'"
        ].joined(separator: " && ")
    }

    /// Generates a strict, fail-fast PowerShell script to configure the Razer Blade 15 Thunderbolt adapter.
    /// Returns nil if the configured Mac or PC cable IP is not a valid IPv4 address.
    public static func windowsSetupPowerShell(for config: AppConfig) -> String? {
        let ip = config.cableHostIP.trimmingCharacters(in: .whitespacesAndNewlines)
        let macIP = config.macCableIP.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isValidIPv4(ip), isValidIPv4(macIP) else { return nil }

        return """
        # Run in PowerShell (Administrator) on your Razer Blade 15
        $ErrorActionPreference = 'Stop'
        $adapters = @(Get-NetAdapter | Where-Object { $_.Status -eq 'Up' -and ($_.InterfaceDescription -match 'USB4|Thunderbolt' -or $_.Name -match 'Thunderbolt|USB4') })
        if ($adapters.Count -ne 1) {
            throw "Expected 1 connected Thunderbolt/USB4 adapter, found $($adapters.Count). Plug in the cable directly and re-run."
        }
        $adapter = $adapters[0]
        Set-NetIPInterface -InterfaceIndex $adapter.ifIndex -AddressFamily IPv4 -Dhcp Disabled
        Get-NetIPAddress -InterfaceIndex $adapter.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue | Remove-NetIPAddress -Confirm:$false
        New-NetIPAddress -InterfaceIndex $adapter.ifIndex -AddressFamily IPv4 -IPAddress \(ip) -PrefixLength 24 | Out-Null
        Set-NetConnectionProfile -InterfaceIndex $adapter.ifIndex -NetworkCategory Private
        $smbRule = 'BladeDock SMB (Thunderbolt)'
        Get-NetFirewallRule -DisplayName $smbRule -ErrorAction SilentlyContinue | Remove-NetFirewallRule
        New-NetFirewallRule -DisplayName $smbRule -Direction Inbound -Action Allow -Protocol TCP -LocalPort 445 -RemoteAddress \(macIP) -Profile Any | Out-Null
        Write-Host "Thunderbolt ready on '$($adapter.Name)' at \(ip)/24 (Private profile, SMB allowed from \(macIP))."
        """
    }

    /// Probes a numeric IPv4/IPv6 TCP endpoint with packets bound strictly to `interfaceName` via `IP_BOUND_IF`/`IPV6_BOUND_IF`.
    /// Works on point-to-point interfaces without a default gateway (like `bridge0`), which `NWPathMonitor` omits.
    public static func probeTCPBoundToInterface(
        host: String,
        port: UInt16,
        interfaceName: String,
        timeoutMs: Int32 = 750
    ) -> Bool {
        let trimmedHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedHost.isEmpty, port > 0 else { return false }

        let ifIndex = if_nametoindex(interfaceName)
        guard ifIndex != 0 else { return false }

        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        hints.ai_protocol = IPPROTO_TCP
        hints.ai_flags = AI_NUMERICHOST

        var results: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(trimmedHost, String(port), &hints, &results) == 0, let first = results else {
            return false
        }
        defer { freeaddrinfo(first) }

        var cursor: UnsafeMutablePointer<addrinfo>? = first
        while let current = cursor {
            let info = current.pointee
            cursor = info.ai_next

            guard info.ai_family == AF_INET || info.ai_family == AF_INET6 else { continue }
            let fd = socket(info.ai_family, info.ai_socktype, info.ai_protocol)
            guard fd >= 0 else { continue }
            defer { close(fd) }

            var boundIndex = ifIndex
            let bindResult: Int32
            if info.ai_family == AF_INET {
                bindResult = setsockopt(
                    fd,
                    IPPROTO_IP,
                    IP_BOUND_IF,
                    &boundIndex,
                    socklen_t(MemoryLayout<UInt32>.size)
                )
            } else {
                bindResult = setsockopt(
                    fd,
                    IPPROTO_IPV6,
                    IPV6_BOUND_IF,
                    &boundIndex,
                    socklen_t(MemoryLayout<UInt32>.size)
                )
            }
            guard bindResult == 0 else { continue }

            let flags = fcntl(fd, F_GETFL, 0)
            guard flags >= 0, fcntl(fd, F_SETFL, flags | O_NONBLOCK) == 0 else { continue }

            if connect(fd, info.ai_addr, info.ai_addrlen) == 0 {
                return true
            }
            guard errno == EINPROGRESS else { continue }

            var pfd = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
            var remainingMs = max(1, timeoutMs)
            let deadline = ContinuousClock.now + .milliseconds(Int(remainingMs))

            while remainingMs > 0 {
                let ready = poll(&pfd, 1, remainingMs)
                if ready > 0 {
                    guard (pfd.revents & Int16(POLLNVAL)) == 0 else { break }
                    var soError: Int32 = 0
                    var len = socklen_t(MemoryLayout<Int32>.size)
                    if getsockopt(fd, SOL_SOCKET, SO_ERROR, &soError, &len) == 0, soError == 0 {
                        return true
                    }
                    break
                } else if ready < 0 && errno == EINTR {
                    let remaining = deadline - ContinuousClock.now
                    let ms = remaining.components.seconds * 1000
                        + remaining.components.attoseconds / 1_000_000_000_000_000
                    remainingMs = ms > 0 ? Int32(min(ms, Int64(Int32.max))) : 0
                    continue
                } else {
                    break
                }
            }
        }

        return false
    }
}
