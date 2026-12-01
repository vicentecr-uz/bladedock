import BladeDockCore
import Testing

struct MoonlightLauncherTests {
    @Test func buildsExpectedCableStreamCommand() {
        let config = AppConfig(
            cableHostIP: "10.0.0.2",
            hostAppName: "Desktop",
            displayMode: .windowed,
            displayPreset: .floatingLarge,
            fps: 120,
            cableBitrateKbps: 150_000,
            yuv444: true,
            absoluteMouse: true,
            videoCodec: .hevc
        )

        let cmd = MoonlightLauncher.streamCommand(
            config: config,
            host: "10.0.0.2",
            route: .cable
        )

        #expect(cmd.executablePath == MoonlightLauncher.defaultExecutablePath)
        #expect(cmd.arguments.contains("--resolution"))
        #expect(cmd.arguments.contains("2560x1600"))
        #expect(cmd.arguments.contains("--fps"))
        #expect(cmd.arguments.contains("120"))
        #expect(cmd.arguments.contains("--bitrate"))
        #expect(cmd.arguments.contains("150000"))
        #expect(cmd.arguments.contains("--display-mode"))
        #expect(cmd.arguments.contains("windowed"))
        #expect(cmd.arguments.contains("--capture-system-keys"))
        #expect(cmd.arguments.contains("always"))
        #expect(cmd.arguments.contains("--yuv444"))
        #expect(cmd.arguments.contains("--video-decoder"))
        #expect(cmd.arguments.contains("auto"))
        #expect(cmd.arguments.contains("--absolute-mouse"))
        #expect(cmd.arguments.suffix(3) == ["stream", "10.0.0.2", "Desktop"])
    }

    @Test func usesRemoteBitrateAndDisplayModeOverride() {
        let config = AppConfig(
            remoteHost: "razer-blade.ts.net",
            displayMode: .windowed,
            displayPreset: .retinaScaled,
            cableBitrateKbps: 150_000,
            remoteBitrateKbps: 35_000,
            yuv444: false
        )

        let cmd = MoonlightLauncher.streamCommand(
            config: config,
            host: "razer-blade.ts.net",
            route: .remote,
            displayModeOverride: .borderless
        )

        #expect(cmd.arguments.contains("3024x1964"))
        #expect(cmd.arguments.contains("35000"))
        #expect(cmd.arguments.contains("borderless"))
        #expect(cmd.arguments.contains("--no-yuv444"))
        #expect(!cmd.arguments.contains("--video-decoder"))
    }

    @Test func passesWidescreenPresetResolution() {
        let config = AppConfig(cableHostIP: "10.0.0.2", displayPreset: .qhdWide)
        let cmd = MoonlightLauncher.streamCommand(config: config, host: "10.0.0.2", route: .cable)
        #expect(cmd.arguments.contains("2560x1440"))
    }

    @Test func automaticResolutionFollowsScreenShape() {
        let config = AppConfig(cableHostIP: "10.0.0.2")
        #expect(config.displayPreset == .automatic)
        #expect(config.resolution(forScreenAspect: 2560.0 / 1440.0) == (2560, 1440))
        // 16" MacBook Pro safe area below the notch, in points.
        #expect(config.resolution(forScreenAspect: 1728.0 / 1085.0) == (2560, 1600))
        #expect(config.resolution(forScreenAspect: nil) == (2560, 1600))

        let auto = MoonlightLauncher.streamCommand(config: config, host: "10.0.0.2", route: .cable, screenAspect: 16.0 / 9.0)
        #expect(auto.arguments.contains("2560x1440"))
        #expect(auto.environment == ["ML_AUTO_FULLSCREEN_RESOLUTION": "1"])

        let fixed = MoonlightLauncher.streamCommand(
            config: AppConfig(displayPreset: .floatingCompact), host: "10.0.0.2", route: .cable, screenAspect: 16.0 / 9.0
        )
        #expect(fixed.arguments.contains("1920x1200"))
        #expect(fixed.environment.isEmpty)
    }

    @Test func resolvesAutoTransportRoute() {
        let config = AppConfig(
            cableHostIP: "10.0.0.2",
            remoteHost: "100.64.0.10",
            transportPreference: .auto
        )

        let cable = config.resolvedHost(cableReachable: true)
        #expect(cable?.host == "10.0.0.2")
        #expect(cable?.route == .cable)

        let remote = config.resolvedHost(cableReachable: false)
        #expect(remote?.host == "100.64.0.10")
        #expect(remote?.route == .remote)
    }

    @Test func buildsPairCommandWithPIN() {
        let cmd = MoonlightLauncher.pairCommand(host: "10.0.0.2", pin: "4821")
        #expect(cmd.arguments == ["--pin", "4821", "pair", "10.0.0.2"])
    }

    @Test func buildsQuitCommand() {
        let cmd = MoonlightLauncher.quitCommand(host: "10.0.0.2")
        #expect(cmd.executablePath == MoonlightLauncher.defaultExecutablePath)
        #expect(cmd.arguments == ["quit", "10.0.0.2"])
    }
}
