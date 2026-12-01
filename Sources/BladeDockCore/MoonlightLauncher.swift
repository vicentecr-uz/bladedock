import Foundation

public struct MoonlightCommand: Equatable, Sendable {
    public let executablePath: String
    public let arguments: [String]
    public let environment: [String: String]

    public init(executablePath: String, arguments: [String], environment: [String: String] = [:]) {
        self.executablePath = executablePath
        self.arguments = arguments
        self.environment = environment
    }
}

public enum MoonlightLauncher {
    public static let bundleIdentifier = "com.moonlight-stream.Moonlight"
    public static let defaultExecutablePath = "/Applications/Moonlight.app/Contents/MacOS/Moonlight"

    public static func isInstalled(fileManager: FileManager = .default) -> Bool {
        fileManager.isExecutableFile(atPath: defaultExecutablePath)
    }

    public static func streamCommand(
        config: AppConfig,
        host: String,
        route: ActiveRoute,
        displayModeOverride: StreamDisplayMode? = nil,
        screenAspect: Double? = nil,
        executablePath: String = defaultExecutablePath
    ) -> MoonlightCommand {
        let resolution = config.resolution(forScreenAspect: screenAspect)
        let mode = displayModeOverride ?? config.displayMode
        let bitrate = route == .cable ? config.cableBitrateKbps : config.remoteBitrateKbps

        var args: [String] = [
            "--resolution", "\(resolution.width)x\(resolution.height)",
            "--fps", "\(config.fps)",
            "--bitrate", "\(bitrate)",
            "--display-mode", mode.rawValue,
            "--video-codec", config.videoCodec.rawValue,
            "--capture-system-keys", config.captureSystemKeys.rawValue,
            config.yuv444 ? "--yuv444" : "--no-yuv444",
            config.hdr ? "--hdr" : "--no-hdr",
            config.vsync ? "--vsync" : "--no-vsync",
            config.framePacing ? "--frame-pacing" : "--no-frame-pacing",
            config.absoluteMouse ? "--absolute-mouse" : "--no-absolute-mouse",
            config.reverseScrollDirection ? "--reverse-scroll-direction" : "--no-reverse-scroll-direction",
            config.muteOnFocusLoss ? "--mute-on-focus-loss" : "--no-mute-on-focus-loss",
            config.keepAwake ? "--keep-awake" : "--no-keep-awake",
            "stream",
            host,
            config.hostAppName
        ]

        if config.yuv444 {
            // Let Moonlight choose software fallback automatically on Apple Silicon chips without HW 4:4:4 decode.
            args.insert(contentsOf: ["--video-decoder", "auto"], at: 10)
        }

        // Read by the Moonlight build from scripts/build-moonlight.sh; stock Moonlight ignores it.
        let environment = config.displayPreset == .automatic ? ["ML_AUTO_FULLSCREEN_RESOLUTION": "1"] : [:]
        return MoonlightCommand(executablePath: executablePath, arguments: args, environment: environment)
    }

    public static func pairCommand(
        host: String,
        pin: String? = nil,
        executablePath: String = defaultExecutablePath
    ) -> MoonlightCommand {
        var args: [String] = []
        if let pin, !pin.isEmpty {
            args.append(contentsOf: ["--pin", pin])
        }
        args.append(contentsOf: ["pair", host])
        return MoonlightCommand(executablePath: executablePath, arguments: args)
    }

    public static func quitCommand(
        host: String,
        executablePath: String = defaultExecutablePath
    ) -> MoonlightCommand {
        MoonlightCommand(executablePath: executablePath, arguments: ["quit", host])
    }
}
