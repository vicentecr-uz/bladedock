import BladeDockCore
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
        bridge0: flags=8863<UP,BROADCAST,SMART,RUNNING,SIMPLEX,MULTICAST> mtu 9000
        \tstatus: active
        """
        let parsedIface = NetworkDiagnostics.parseIfconfigBridge(ifconfig)
        #expect(parsedIface.mtu == 9000)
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
        #expect(good?.contains("/sbin/ifconfig bridge0 mtu 9000") == true)
        #expect(good?.contains("grep -q 'mtu 9000'") == true)
        #expect(good?.contains("networksetup -setMTU") == false)
    }

    @Test func windowsSetupPowerShellValidatesIPAndScopesIPv4() {
        var invalid = AppConfig()
        invalid.cableHostIP = "10.0.0.2; calc.exe"
        #expect(NetworkDiagnostics.windowsSetupPowerShell(for: invalid) == nil)

        let script = NetworkDiagnostics.windowsSetupPowerShell(for: AppConfig())
        #expect(script != nil)
        #expect(script?.contains("$ErrorActionPreference = 'Stop'") == true)
        #expect(script?.contains("$_.Status -eq 'Up'") == true)
        #expect(script?.contains("$adapters.Count -ne 1") == true)
        #expect(script?.contains("-AddressFamily IPv4") == true)
    }
}
