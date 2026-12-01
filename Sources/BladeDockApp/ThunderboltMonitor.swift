import BladeDockCore
import Foundation
import Network
import SystemConfiguration

enum ConnectionState: Equatable, Sendable {
    case bridgeDisabled
    case waitingForCable
    case cableConnected(host: String)
    case remoteConnected(host: String)

    var title: String {
        switch self {
        case .bridgeDisabled: "Thunderbolt Bridge Off"
        case .waitingForCable: "Waiting for Cable"
        case .cableConnected: "Connected via Thunderbolt"
        case .remoteConnected: "Reachable Remotely"
        }
    }

    var symbolName: String {
        switch self {
        case .bridgeDisabled: "exclamationmark.triangle"
        case .waitingForCable: "cable.connector"
        case .cableConnected: "bolt.horizontal.fill"
        case .remoteConnected: "globe"
        }
    }

    var isCableReady: Bool {
        if case .cableConnected = self { return true }
        return false
    }
}

@MainActor
final class ThunderboltMonitor {
    private var pathMonitor: NWPathMonitor?
    private var pollTask: Task<Void, Never>?
    private var lastCableConnected = false
    private var linkStore: SCDynamicStore?
    private var linkUpAwaitingHost = false
    private var refreshGeneration: UInt64 = 0
    private var configProvider: @MainActor () -> AppConfig
    private var onUpdate: @MainActor (ThunderboltBridgeStatus, ConnectionState, Bool) -> Void

    init(
        configProvider: @escaping @MainActor () -> AppConfig,
        onUpdate: @escaping @MainActor (ThunderboltBridgeStatus, ConnectionState, Bool) -> Void
    ) {
        self.configProvider = configProvider
        self.onUpdate = onUpdate
    }

    func start() {
        guard pathMonitor == nil else { return }

        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.refreshNow()
            }
        }
        monitor.start(queue: DispatchQueue(label: "com.vicentecruz.bladedock.netmonitor"))
        self.pathMonitor = monitor

        // NWPathMonitor never reports bridge0, so watch its link/IP keys directly for instant plug/unplug updates.
        var context = SCDynamicStoreContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )
        if let store = SCDynamicStoreCreate(nil, "BladeDock" as CFString, { _, _, info in
            guard let info else { return }
            let address = UInt(bitPattern: info)
            Task { @MainActor in
                guard let pointer = UnsafeRawPointer(bitPattern: address) else { return }
                await Unmanaged<ThunderboltMonitor>.fromOpaque(pointer).takeUnretainedValue().refreshNow()
            }
        }, &context) {
            let pattern = "State:/Network/Interface/\(NetworkDiagnostics.thunderboltDeviceName)/.*"
            SCDynamicStoreSetNotificationKeys(store, nil, [pattern] as CFArray)
            SCDynamicStoreSetDispatchQueue(store, .main)
            linkStore = store
        }

        pollTask = Task { [weak self] in
            let clock = ContinuousClock()
            var nextIdleRefresh = clock.now
            while !Task.isCancelled {
                // Every 4 s normally; every second while the link is up but the host has not answered yet.
                // Ticks are measured from the start, so a refresh that outlasts a second is retried at once.
                let started = clock.now
                if started >= nextIdleRefresh || self?.linkUpAwaitingHost == true {
                    await self?.refreshNow()
                    nextIdleRefresh = started + .seconds(4)
                }
                try? await Task.sleep(until: started + .seconds(1), clock: clock)
            }
        }
    }

    func stop() {
        pathMonitor?.cancel()
        pathMonitor = nil
        pollTask?.cancel()
        pollTask = nil
        if let linkStore {
            SCDynamicStoreSetDispatchQueue(linkStore, nil)
        }
        linkStore = nil
    }

    func refreshNow() async {
        refreshGeneration &+= 1
        let generation = refreshGeneration
        let config = configProvider()
        let bridge = await Task.detached(priority: .utility) {
            Self.inspectThunderboltBridge()
        }.value

        // Require an active bridge0 link AND bind the probe to bridge0 via IP_BOUND_IF
        // so Wi-Fi/VPN can never fake a cable hit (NWPathMonitor omits gateway-less interfaces like bridge0).
        let cableReachable: Bool
        if bridge.serviceEnabled,
           bridge.interfaceActive,
           !config.cableHostIP.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        {
            cableReachable = await Self.probeApolloHost(
                config.cableHostIP,
                requiredInterfaceName: NetworkDiagnostics.thunderboltDeviceName
            )
        } else {
            cableReachable = false
        }

        let state: ConnectionState
        if !bridge.serviceEnabled {
            state = .bridgeDisabled
        } else if cableReachable {
            state = .cableConnected(host: config.cableHostIP)
        } else if !config.remoteHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  await Self.probeApolloHost(config.remoteHost, requiredInterfaceName: nil)
        {
            state = .remoteConnected(host: config.remoteHost)
        } else {
            state = .waitingForCable
        }

        // Discard stale refreshes that finished after a newer refresh started.
        guard generation == refreshGeneration else { return }

        linkUpAwaitingHost = bridge.serviceEnabled && bridge.interfaceActive && !cableReachable
        let didJustConnectCable = cableReachable && !lastCableConnected
        lastCableConnected = cableReachable
        onUpdate(bridge, state, didJustConnectCable)
    }

    private nonisolated static func inspectThunderboltBridge() -> ThunderboltBridgeStatus {
        let servicesOut = runCommand("/usr/sbin/networksetup", ["-listallnetworkservices"])
        let serviceInfoOut = runCommand("/usr/sbin/networksetup", ["-getinfo", NetworkDiagnostics.thunderboltServiceName])
        let ifconfigOut = runCommand("/sbin/ifconfig", [NetworkDiagnostics.thunderboltDeviceName])

        let services = NetworkDiagnostics.parseServicesList(servicesOut)
        let info = NetworkDiagnostics.parseServiceInfo(serviceInfoOut)
        let iface = NetworkDiagnostics.parseIfconfigBridge(ifconfigOut)

        return ThunderboltBridgeStatus(
            serviceExists: services.exists,
            serviceEnabled: services.enabled,
            ipAddress: info.ip,
            subnetMask: info.subnet,
            mtu: iface.mtu,
            interfaceActive: iface.active
        )
    }

    private nonisolated static func runCommand(_ executable: String, _ arguments: [String]) -> String {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = Pipe()

        do {
            try process.run()
            process.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            return String(data: data, encoding: .utf8) ?? ""
        } catch {
            return ""
        }
    }

    private nonisolated static func probeApolloHost(
        _ host: String,
        requiredInterfaceName: String?
    ) async -> Bool {
        let trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }

        // Apollo/Sunshine listens on TCP 47989 (HTTP) and 47984 (HTTPS).
        if let interfaceName = requiredInterfaceName {
            if await probeTCPBoundToInterface(
                host: trimmed,
                port: NetworkDiagnostics.apolloHTTPPort,
                interfaceName: interfaceName
            ) {
                return true
            }
            return await probeTCPBoundToInterface(
                host: trimmed,
                port: NetworkDiagnostics.apolloHTTPSPort,
                interfaceName: interfaceName
            )
        }

        if await probeTCP(host: trimmed, port: NetworkDiagnostics.apolloHTTPPort) {
            return true
        }
        return await probeTCP(host: trimmed, port: NetworkDiagnostics.apolloHTTPSPort)
    }

    private nonisolated static func probeTCPBoundToInterface(
        host: String,
        port: UInt16,
        interfaceName: String
    ) async -> Bool {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let reachable = NetworkDiagnostics.probeTCPBoundToInterface(
                    host: host,
                    port: port,
                    interfaceName: interfaceName
                )
                continuation.resume(returning: reachable)
            }
        }
    }

    private final class ProbeGate: @unchecked Sendable {
        private let lock = NSLock()
        private var finished = false
        private let connection: NWConnection
        private let continuation: CheckedContinuation<Bool, Never>

        init(connection: NWConnection, continuation: CheckedContinuation<Bool, Never>) {
            self.connection = connection
            self.continuation = continuation
        }

        func finish(_ result: Bool) {
            lock.lock()
            let shouldResume = !finished
            finished = true
            lock.unlock()

            guard shouldResume else { return }
            connection.cancel()
            continuation.resume(returning: result)
        }
    }

    private nonisolated static func probeTCP(
        host: String,
        port: UInt16
    ) async -> Bool {
        guard let nwPort = NWEndpoint.Port(rawValue: port) else { return false }

        return await withCheckedContinuation { continuation in
            let queue = DispatchQueue(label: "com.vicentecruz.bladedock.probe.\(port)")
            let parameters = NWParameters.tcp
            let connection = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: parameters)
            let gate = ProbeGate(connection: connection, continuation: continuation)

            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    gate.finish(true)
                case .failed, .cancelled:
                    gate.finish(false)
                default:
                    break
                }
            }

            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + 0.75) {
                gate.finish(false)
            }
        }
    }
}
