import BladeDockCore
import Darwin
import Foundation
import Testing

struct NetworkDiagnosticsTests {
    @Test func parsesDisabledAndEnabledThunderboltBridge() {
        let disabled = """
        An asterisk (*) denotes that a network service is disabled.
        Wi-Fi
        *Thunderbolt Bridge
        iPhone USB
        """
        let parsedDisabled = NetworkDiagnostics.parseServicesList(disabled)
        #expect(parsedDisabled.exists == true)
        #expect(parsedDisabled.enabled == false)

        let enabled = """
        An asterisk (*) denotes that a network service is disabled.
        Wi-Fi
        Thunderbolt Bridge
        """
        let parsedEnabled = NetworkDiagnostics.parseServicesList(enabled)
        #expect(parsedEnabled.exists == true)
        #expect(parsedEnabled.enabled == true)
    }

    @Test func parsesServiceInfoAndIfconfigMTU() {
        let info = """
        Manual Configuration
        IP address: 10.0.0.1
        Subnet mask: 255.255.255.0
        Router: (null)
        """
        let parsedInfo = NetworkDiagnostics.parseServiceInfo(info)
        #expect(parsedInfo.ip == "10.0.0.1")
        #expect(parsedInfo.subnet == "255.255.255.0")

        let ifconfig = """
        bridge0: flags=8863<UP,BROADCAST,SMART,RUNNING,SIMPLEX,MULTICAST> mtu 1500
        \tstatus: active
        """
        let parsedIface = NetworkDiagnostics.parseIfconfigBridge(ifconfig)
        #expect(parsedIface.mtu == 1500)
        #expect(parsedIface.active == true)

        let status = ThunderboltBridgeStatus(
            serviceExists: true,
            serviceEnabled: true,
            ipAddress: parsedInfo.ip,
            subnetMask: parsedInfo.subnet,
            mtu: parsedIface.mtu,
            interfaceActive: parsedIface.active
        )
        #expect(status.isConfigured(for: AppConfig()) == true)

        let mismatchedMTU = ThunderboltBridgeStatus(
            serviceExists: true,
            serviceEnabled: true,
            ipAddress: parsedInfo.ip,
            subnetMask: parsedInfo.subnet,
            mtu: 9000,
            interfaceActive: parsedIface.active
        )
        #expect(mismatchedMTU.isConfigured(for: AppConfig()) == false)
    }

    @Test func rejectsInvalidIPv4InShellCommandGenerator() {
        var bad = AppConfig()
        bad.macCableIP = "10.0.0.1; rm -rf /"
        #expect(NetworkDiagnostics.configureThunderboltShellCommand(for: bad) == nil)

        var badMTU = AppConfig()
        badMTU.cableMTU = 12000
        #expect(NetworkDiagnostics.configureThunderboltShellCommand(for: badMTU) == nil)

        let good = NetworkDiagnostics.configureThunderboltShellCommand(for: AppConfig())
        #expect(good?.contains("10.0.0.1 255.255.255.0") == true)
        #expect(good?.contains("/sbin/ifconfig bridge0 mtu 1500") == true)
        #expect(good?.contains("grep -q 'mtu 1500'") == true)
        #expect(good?.contains("networksetup -setMTU") == false)
    }

    @Test func migratesLegacyV1ConfigDefaultMTUFrom9000To1500() throws {
        let suiteName = "com.vicentecruz.bladedock.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        var legacy = AppConfig()
        legacy.cableMTU = 9000
        legacy.remoteHost = "razer.ts.net"
        legacy.fps = 60
        let legacyData = try JSONEncoder().encode(legacy)
        defaults.set(legacyData, forKey: "com.vicentecruz.bladedock.config.v1")

        let loaded = AppConfigStore.load(from: defaults)
        #expect(loaded.cableMTU == 1500)
        #expect(loaded.remoteHost == "razer.ts.net")
        #expect(loaded.fps == 60)

        // Subsequent explicit override persists in v2 without being overwritten.
        var custom = loaded
        custom.cableMTU = 9000
        AppConfigStore.save(custom, to: defaults)
        #expect(AppConfigStore.load(from: defaults).cableMTU == 9000)
    }

    @Test func probesTCPBoundToNamedInterface() throws {
        let listenFD = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
        try #require(listenFD >= 0)
        defer { close(listenFD) }

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))

        let bindResult = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                bind(listenFD, sockPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        try #require(bindResult == 0)
        try #require(listen(listenFD, 4) == 0)

        var boundAddr = sockaddr_in()
        var boundLen = socklen_t(MemoryLayout<sockaddr_in>.size)
        let nameResult = withUnsafeMutablePointer(to: &boundAddr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                getsockname(listenFD, sockPtr, &boundLen)
            }
        }
        try #require(nameResult == 0)
        let port = UInt16(bigEndian: boundAddr.sin_port)

        #expect(
            NetworkDiagnostics.probeTCPBoundToInterface(
                host: "127.0.0.1",
                port: port,
                interfaceName: "lo0",
                timeoutMs: 500
            ) == true
        )
        #expect(
            NetworkDiagnostics.probeTCPBoundToInterface(
                host: "127.0.0.1",
                port: port,
                interfaceName: "nonexistent_if99",
                timeoutMs: 200
            ) == false
        )
        #expect(
            NetworkDiagnostics.probeTCPBoundToInterface(
                host: "not-an-ip",
                port: port,
                interfaceName: "lo0",
                timeoutMs: 200
            ) == false
        )
    }

    @Test func windowsSetupPowerShellValidatesIPAndScopesIPv4() {
        var invalidHost = AppConfig()
        invalidHost.cableHostIP = "10.0.0.2; calc.exe"
        #expect(NetworkDiagnostics.windowsSetupPowerShell(for: invalidHost) == nil)

        var invalidMac = AppConfig()
        invalidMac.macCableIP = "10.0.0.1; calc.exe"
        #expect(NetworkDiagnostics.windowsSetupPowerShell(for: invalidMac) == nil)

        let script = NetworkDiagnostics.windowsSetupPowerShell(for: AppConfig())
        #expect(script != nil)
        #expect(script?.contains("$ErrorActionPreference = 'Stop'") == true)
        #expect(script?.contains("$_.Status -eq 'Up'") == true)
        #expect(script?.contains("$adapters.Count -ne 1") == true)
        #expect(script?.contains("-AddressFamily IPv4") == true)
        #expect(script?.contains("-LocalPort 445 -RemoteAddress 10.0.0.1 -Profile Any") == true)
    }

    @Test func smbURLPercentEncodesShareNamesWithSpaces() {
        var config = AppConfig()
        config.cableHostIP = "10.0.0.2"
        config.smbSharePath = "Blade 15 SSD"
        #expect(config.smbURL?.absoluteString == "smb://10.0.0.2/Blade%2015%20SSD")

        config.smbSharePath = "/Blade2TB/"
        #expect(config.smbURL?.absoluteString == "smb://10.0.0.2/Blade2TB")

        config.smbSharePath = ""
        #expect(config.smbURL?.absoluteString == "smb://10.0.0.2")

        config.cableHostIP = ""
        #expect(config.smbURL == nil)
    }
}
