import Foundation

public enum TransportPreference: String, Codable, CaseIterable, Sendable, Identifiable {
    case auto
    case cableOnly
    case remoteOnly

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .auto: "Auto (Cable → Remote)"
        case .cableOnly: "Thunderbolt Cable"
        case .remoteOnly: "Remote (Tailscale)"
        }
    }
}

public enum ActiveRoute: String, Equatable, Sendable {
    case cable
    case remote
}

public enum StreamDisplayMode: String, Codable, CaseIterable, Sendable, Identifiable {
    case windowed
    case borderless
    case fullscreen

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .windowed: "Floating Window"
        case .borderless: "Borderless Fullscreen"
        case .fullscreen: "Fullscreen"
        }
    }
}

public enum DisplayPreset: String, Codable, CaseIterable, Sendable, Identifiable {
    case automatic
    case floatingCompact
    case floatingLarge
    case retinaScaled
    case retinaNative16
    case qhdWide
    case uhdWide
    case custom

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .automatic: "Automatic"
        case .floatingCompact: "1920 × 1200 (Compact 16:10)"
        case .floatingLarge: "2560 × 1600 (Large 16:10)"
        case .retinaScaled: "3024 × 1964 (Scaled Retina)"
        case .retinaNative16: "3456 × 2234 (16\" MBP Native)"
        case .qhdWide: "2560 × 1440 (QHD 16:9)"
        case .uhdWide: "3840 × 2160 (4K 16:9)"
        case .custom: "Custom"
        }
    }

    public var dimensions: (width: Int, height: Int)? {
        switch self {
        case .floatingCompact: (1920, 1200)
        case .floatingLarge: (2560, 1600)
        case .retinaScaled: (3024, 1964)
        case .retinaNative16: (3456, 2234)
        case .qhdWide: (2560, 1440)
        case .uhdWide: (3840, 2160)
        case .automatic, .custom: nil
        }
    }
}

public enum VideoCodecOption: String, Codable, CaseIterable, Sendable, Identifiable {
    case auto
    case hevc = "HEVC"
    case h264 = "H.264"
    case av1 = "AV1"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .auto: "Auto"
        case .hevc: "HEVC (H.265)"
        case .h264: "H.264"
        case .av1: "AV1"
        }
    }
}

public enum CaptureSystemKeysOption: String, Codable, CaseIterable, Sendable, Identifiable {
    case never
    case fullscreen
    case always

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .never: "Never"
        case .fullscreen: "Fullscreen Only"
        case .always: "Always"
        }
    }
}

public enum KeymapProfile: String, Codable, CaseIterable, Sendable, Identifiable {
    case razerPhysical
    case macShortcuts
    case passthrough

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .razerPhysical: "Razer Physical (⌃Ctrl · ⌥Win · ⌘Alt)"
        case .macShortcuts: "Mac Shortcuts (⌘Ctrl · ⌃Win · ⌥Alt)"
        case .passthrough: "Direct Passthrough (⌃Ctrl · ⌥Alt · ⌘Win)"
        }
    }
}

public struct KeyOverride: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var fromKeyCode: UInt16
    public var toKeyCode: UInt16

    public init(id: UUID = UUID(), fromKeyCode: UInt16, toKeyCode: UInt16) {
        self.id = id
        self.fromKeyCode = fromKeyCode
        self.toKeyCode = toKeyCode
    }
}

public enum SnapOutShortcut: String, Codable, CaseIterable, Sendable, Identifiable {
    case controlOptionEscape
    case commandShiftEscape
    case controlOptionTab
    case controlShiftGrave

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .controlOptionEscape: "⌃⌥Esc"
        case .commandShiftEscape: "⌘⇧Esc"
        case .controlOptionTab: "⌃⌥Tab"
        case .controlShiftGrave: "⌃⇧`"
        }
    }

    public var keyCode: UInt16 {
        switch self {
        case .controlOptionEscape, .commandShiftEscape: MacKeyCode.escape
        case .controlOptionTab: MacKeyCode.tab
        case .controlShiftGrave: MacKeyCode.grave
        }
    }

    public var requiredModifiers: ModifierMask {
        switch self {
        case .controlOptionEscape: [.control, .option]
        case .commandShiftEscape: [.command, .shift]
        case .controlOptionTab: [.control, .option]
        case .controlShiftGrave: [.control, .shift]
        }
    }
}

public struct KeymapConfig: Codable, Equatable, Sendable {
    public var enabled: Bool
    public var profile: KeymapProfile
    public var snapOutShortcut: SnapOutShortcut
    public var useStandardFunctionKeys: Bool
    public var guardCmdQ: Bool
    public var customOverrides: [KeyOverride]

    public init(
        enabled: Bool = true,
        profile: KeymapProfile = .razerPhysical,
        snapOutShortcut: SnapOutShortcut = .controlOptionEscape,
        useStandardFunctionKeys: Bool = true,
        guardCmdQ: Bool = true,
        customOverrides: [KeyOverride] = []
    ) {
        self.enabled = enabled
        self.profile = profile
        self.snapOutShortcut = snapOutShortcut
        self.useStandardFunctionKeys = useStandardFunctionKeys
        self.guardCmdQ = guardCmdQ
        self.customOverrides = customOverrides
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        self.profile = try c.decodeIfPresent(KeymapProfile.self, forKey: .profile) ?? .razerPhysical
        self.snapOutShortcut = try c.decodeIfPresent(SnapOutShortcut.self, forKey: .snapOutShortcut) ?? .controlOptionEscape
        self.useStandardFunctionKeys = try c.decodeIfPresent(Bool.self, forKey: .useStandardFunctionKeys) ?? true
        self.guardCmdQ = try c.decodeIfPresent(Bool.self, forKey: .guardCmdQ) ?? true
        self.customOverrides = try c.decodeIfPresent([KeyOverride].self, forKey: .customOverrides) ?? []
    }
}

public struct AppConfig: Codable, Equatable, Sendable {
    public var macCableIP: String
    public var cableHostIP: String
    public var cableSubnetMask: String
    public var cableMTU: Int
    public var remoteHost: String
    public var hostAppName: String
    public var transportPreference: TransportPreference
    public var autoLaunchOnCable: Bool
    public var clipboardSyncEnabled: Bool
    public var clipboardSyncPort: UInt16
    public var clipboardSyncToken: String
    public var smbSharePath: String

    public var displayMode: StreamDisplayMode
    public var displayPreset: DisplayPreset
    public var customWidth: Int
    public var customHeight: Int
    public var fps: Int
    public var cableBitrateKbps: Int
    public var remoteBitrateKbps: Int
    public var yuv444: Bool
    public var hdr: Bool
    public var vsync: Bool
    public var framePacing: Bool
    public var absoluteMouse: Bool
    public var reverseScrollDirection: Bool
    public var muteOnFocusLoss: Bool
    public var keepAwake: Bool
    public var videoCodec: VideoCodecOption
    public var captureSystemKeys: CaptureSystemKeysOption

    public var keymap: KeymapConfig

    public init(
        macCableIP: String = "10.0.0.1",
        cableHostIP: String = "10.0.0.2",
        cableSubnetMask: String = "255.255.255.0",
        cableMTU: Int = 1500,
        remoteHost: String = "",
        hostAppName: String = "Desktop",
        transportPreference: TransportPreference = .auto,
        autoLaunchOnCable: Bool = true,
        clipboardSyncEnabled: Bool = true,
        clipboardSyncPort: UInt16 = ClipboardSyncProtocol.defaultPort,
        clipboardSyncToken: String = ClipboardSyncProtocol.generateToken(),
        smbSharePath: String = "Blade2TB",
        displayMode: StreamDisplayMode = .windowed,
        displayPreset: DisplayPreset = .automatic,
        customWidth: Int = 2560,
        customHeight: Int = 1600,
        fps: Int = 120,
        cableBitrateKbps: Int = 80_000,
        remoteBitrateKbps: Int = 35_000,
        yuv444: Bool = true,
        hdr: Bool = false,
        vsync: Bool = true,
        framePacing: Bool = true,
        absoluteMouse: Bool = true,
        reverseScrollDirection: Bool = false,
        muteOnFocusLoss: Bool = false,
        keepAwake: Bool = true,
        videoCodec: VideoCodecOption = .hevc,
        captureSystemKeys: CaptureSystemKeysOption = .always,
        keymap: KeymapConfig = KeymapConfig()
    ) {
        self.macCableIP = macCableIP
        self.cableHostIP = cableHostIP
        self.cableSubnetMask = cableSubnetMask
        self.cableMTU = cableMTU
        self.remoteHost = remoteHost
        self.hostAppName = hostAppName
        self.transportPreference = transportPreference
        self.autoLaunchOnCable = autoLaunchOnCable
        self.clipboardSyncEnabled = clipboardSyncEnabled
        self.clipboardSyncPort = clipboardSyncPort
        self.clipboardSyncToken = clipboardSyncToken
        self.smbSharePath = smbSharePath
        self.displayMode = displayMode
        self.displayPreset = displayPreset
        self.customWidth = customWidth
        self.customHeight = customHeight
        self.fps = fps
        self.cableBitrateKbps = cableBitrateKbps
        self.remoteBitrateKbps = remoteBitrateKbps
        self.yuv444 = yuv444
        self.hdr = hdr
        self.vsync = vsync
        self.framePacing = framePacing
        self.absoluteMouse = absoluteMouse
        self.reverseScrollDirection = reverseScrollDirection
        self.muteOnFocusLoss = muteOnFocusLoss
        self.keepAwake = keepAwake
        self.videoCodec = videoCodec
        self.captureSystemKeys = captureSystemKeys
        self.keymap = keymap
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = AppConfig()
        self.macCableIP = try c.decodeIfPresent(String.self, forKey: .macCableIP) ?? defaults.macCableIP
        self.cableHostIP = try c.decodeIfPresent(String.self, forKey: .cableHostIP) ?? defaults.cableHostIP
        self.cableSubnetMask = try c.decodeIfPresent(String.self, forKey: .cableSubnetMask) ?? defaults.cableSubnetMask
        self.cableMTU = try c.decodeIfPresent(Int.self, forKey: .cableMTU) ?? defaults.cableMTU
        self.remoteHost = try c.decodeIfPresent(String.self, forKey: .remoteHost) ?? defaults.remoteHost
        self.hostAppName = try c.decodeIfPresent(String.self, forKey: .hostAppName) ?? defaults.hostAppName
        self.transportPreference = try c.decodeIfPresent(TransportPreference.self, forKey: .transportPreference) ?? defaults.transportPreference
        self.autoLaunchOnCable = try c.decodeIfPresent(Bool.self, forKey: .autoLaunchOnCable) ?? defaults.autoLaunchOnCable
        self.clipboardSyncEnabled = try c.decodeIfPresent(Bool.self, forKey: .clipboardSyncEnabled) ?? defaults.clipboardSyncEnabled
        self.clipboardSyncPort = try c.decodeIfPresent(UInt16.self, forKey: .clipboardSyncPort) ?? defaults.clipboardSyncPort
        let decodedToken = try c.decodeIfPresent(String.self, forKey: .clipboardSyncToken)
        self.clipboardSyncToken = (decodedToken?.isEmpty == false) ? decodedToken! : defaults.clipboardSyncToken
        self.smbSharePath = try c.decodeIfPresent(String.self, forKey: .smbSharePath) ?? defaults.smbSharePath
        self.displayMode = try c.decodeIfPresent(StreamDisplayMode.self, forKey: .displayMode) ?? defaults.displayMode
        self.displayPreset = try c.decodeIfPresent(DisplayPreset.self, forKey: .displayPreset) ?? defaults.displayPreset
        self.customWidth = try c.decodeIfPresent(Int.self, forKey: .customWidth) ?? defaults.customWidth
        self.customHeight = try c.decodeIfPresent(Int.self, forKey: .customHeight) ?? defaults.customHeight
        self.fps = try c.decodeIfPresent(Int.self, forKey: .fps) ?? defaults.fps
        self.cableBitrateKbps = try c.decodeIfPresent(Int.self, forKey: .cableBitrateKbps) ?? defaults.cableBitrateKbps
        self.remoteBitrateKbps = try c.decodeIfPresent(Int.self, forKey: .remoteBitrateKbps) ?? defaults.remoteBitrateKbps
        self.yuv444 = try c.decodeIfPresent(Bool.self, forKey: .yuv444) ?? defaults.yuv444
        self.hdr = try c.decodeIfPresent(Bool.self, forKey: .hdr) ?? defaults.hdr
        self.vsync = try c.decodeIfPresent(Bool.self, forKey: .vsync) ?? defaults.vsync
        self.framePacing = try c.decodeIfPresent(Bool.self, forKey: .framePacing) ?? defaults.framePacing
        self.absoluteMouse = try c.decodeIfPresent(Bool.self, forKey: .absoluteMouse) ?? defaults.absoluteMouse
        self.reverseScrollDirection = try c.decodeIfPresent(Bool.self, forKey: .reverseScrollDirection) ?? defaults.reverseScrollDirection
        self.muteOnFocusLoss = try c.decodeIfPresent(Bool.self, forKey: .muteOnFocusLoss) ?? defaults.muteOnFocusLoss
        self.keepAwake = try c.decodeIfPresent(Bool.self, forKey: .keepAwake) ?? defaults.keepAwake
        self.videoCodec = try c.decodeIfPresent(VideoCodecOption.self, forKey: .videoCodec) ?? defaults.videoCodec
        self.captureSystemKeys = try c.decodeIfPresent(CaptureSystemKeysOption.self, forKey: .captureSystemKeys) ?? defaults.captureSystemKeys
        self.keymap = try c.decodeIfPresent(KeymapConfig.self, forKey: .keymap) ?? defaults.keymap
    }

    public var resolvedResolution: (width: Int, height: Int) {
        resolution(forScreenAspect: nil)
    }

    /// `screenAspect` is the usable width ÷ height of the screen the stream opens on; only `.automatic` uses it.
    public func resolution(forScreenAspect screenAspect: Double?) -> (width: Int, height: Int) {
        if let preset = displayPreset.dimensions {
            return preset
        }
        if displayPreset == .automatic {
            // Fixed 2560 width keeps encoder load near the tested 2560×1600; ultrawide screens get fewer rows.
            // Must match the rounding in patches/moonlight-auto-fullscreen-resolution.patch.
            guard let screenAspect, screenAspect > 0 else { return (2560, 1600) }
            return (2560, Int((2560 / screenAspect / 16).rounded()) * 16)
        }
        return (max(640, customWidth), max(480, customHeight))
    }

    public func resolvedHost(cableReachable: Bool) -> (host: String, route: ActiveRoute)? {
        let trimmedCable = cableHostIP.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedRemote = remoteHost.trimmingCharacters(in: .whitespacesAndNewlines)

        switch transportPreference {
        case .cableOnly:
            return trimmedCable.isEmpty ? nil : (trimmedCable, .cable)
        case .remoteOnly:
            return trimmedRemote.isEmpty ? nil : (trimmedRemote, .remote)
        case .auto:
            if cableReachable, !trimmedCable.isEmpty {
                return (trimmedCable, .cable)
            }
            if !trimmedRemote.isEmpty {
                return (trimmedRemote, .remote)
            }
            return trimmedCable.isEmpty ? nil : (trimmedCable, .cable)
        }
    }

    public var smbURL: URL? {
        let host = cableHostIP.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty else { return nil }
        let share = smbSharePath.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        var components = URLComponents()
        components.scheme = "smb"
        components.host = host
        if !share.isEmpty {
            components.path = "/\(share)"
        }
        return components.url
    }
}

public struct AppConfigStore: Sendable {
    private static let storageKey = "com.vicentecruz.bladedock.config.v2"
    private static let legacyV1StorageKey = "com.vicentecruz.bladedock.config.v1"

    public static func load(from defaults: UserDefaults = .standard) -> AppConfig {
        if let data = defaults.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(AppConfig.self, from: data)
        {
            return decoded
        }

        if let legacyData = defaults.data(forKey: legacyV1StorageKey),
           var decoded = try? JSONDecoder().decode(AppConfig.self, from: legacyData)
        {
            // v1 hardcoded cableMTU = 9000 with no UI control; migrate to the 1500 default.
            if decoded.cableMTU == 9000 {
                decoded.cableMTU = 1500
            }
            save(decoded, to: defaults)
            return decoded
        }

        return AppConfig()
    }

    public static func save(_ config: AppConfig, to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(config) {
            defaults.set(data, forKey: storageKey)
        }
    }
}
