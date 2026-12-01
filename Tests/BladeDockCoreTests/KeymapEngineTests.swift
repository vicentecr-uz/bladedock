import BladeDockCore
import Foundation
import Testing

struct KeymapEngineTests {
    @Test func razerPhysicalSwapsOptionAndCommand() {
        var engine = KeymapEngine()
        let config = KeymapConfig(profile: .razerPhysical)

        // Mac Option key -> Moonlight Command (Windows Win)
        let optDown = engine.process(
            KeyEventInput(kind: .flagsChanged, keyCode: MacKeyCode.leftOption, modifiers: [.option]),
            config: config
        )
        #expect(optDown == .rewrite(keyCode: MacKeyCode.leftCommand, modifiers: [.command]))

        // Mac Command key -> Moonlight Option (Windows Alt)
        let cmdDown = engine.process(
            KeyEventInput(kind: .flagsChanged, keyCode: MacKeyCode.leftCommand, modifiers: [.command]),
            config: config
        )
        #expect(cmdDown == .rewrite(keyCode: MacKeyCode.leftOption, modifiers: [.option]))

        // Mac Control stays Control (Windows Ctrl)
        let ctrlC = engine.process(
            KeyEventInput(kind: .keyDown, keyCode: MacKeyCode.c, modifiers: [.control]),
            config: config
        )
        #expect(ctrlC == .passThrough)
    }

    @Test func macShortcutsMapsCommandToControlAndControlToWin() {
        var engine = KeymapEngine()
        let config = KeymapConfig(profile: .macShortcuts)

        let cmdC = engine.process(
            KeyEventInput(kind: .keyDown, keyCode: MacKeyCode.c, modifiers: [.command]),
            config: config
        )
        #expect(cmdC == .rewrite(keyCode: MacKeyCode.c, modifiers: [.control]))

        let ctrlE = engine.process(
            KeyEventInput(kind: .keyDown, keyCode: MacKeyCode.e, modifiers: [.control]),
            config: config
        )
        #expect(ctrlE == .rewrite(keyCode: MacKeyCode.e, modifiers: [.command]))
    }

    @Test func cmdQIsSuppressedOnBothDownAndUpEvenAfterCmdRelease() {
        var engine = KeymapEngine()
        let config = KeymapConfig(profile: .macShortcuts, guardCmdQ: true)

        let down = engine.process(
            KeyEventInput(kind: .keyDown, keyCode: MacKeyCode.q, modifiers: [.command]),
            config: config
        )
        #expect(down == .suppress)

        // User releases Command before releasing Q
        let up = engine.process(
            KeyEventInput(kind: .keyUp, keyCode: MacKeyCode.q, modifiers: []),
            config: config
        )
        #expect(up == .suppress)
    }

    @Test func cmdTabAndCmdSpaceFollowActiveModifierProfile() {
        var engine = KeymapEngine()
        let config = KeymapConfig(profile: .razerPhysical)

        let cmdTab = engine.process(
            KeyEventInput(kind: .keyDown, keyCode: MacKeyCode.tab, modifiers: [.command]),
            config: config
        )
        #expect(cmdTab == .rewrite(keyCode: MacKeyCode.tab, modifiers: [.option]))

        let cmdSpace = engine.process(
            KeyEventInput(kind: .keyDown, keyCode: MacKeyCode.space, modifiers: [.command]),
            config: config
        )
        #expect(cmdSpace == .rewrite(keyCode: MacKeyCode.space, modifiers: [.option]))
    }

    @Test func customOverrideMatchesKeyUpEvenIfDisabledMidPress() {
        var engine = KeymapEngine()
        let enabledConfig = KeymapConfig(
            enabled: true,
            profile: .passthrough,
            customOverrides: [KeyOverride(fromKeyCode: MacKeyCode.isoSection, toKeyCode: MacKeyCode.grave)]
        )
        let disabledConfig = KeymapConfig(enabled: false, profile: .passthrough)

        let down = engine.process(
            KeyEventInput(kind: .keyDown, keyCode: MacKeyCode.isoSection, modifiers: []),
            config: enabledConfig
        )
        #expect(down == .rewrite(keyCode: MacKeyCode.grave, modifiers: []))

        let up = engine.process(
            KeyEventInput(kind: .keyUp, keyCode: MacKeyCode.isoSection, modifiers: []),
            config: disabledConfig
        )
        #expect(up == .rewrite(keyCode: MacKeyCode.grave, modifiers: []))
    }

    @Test func resetClearsTrackedState() {
        var engine = KeymapEngine()
        let config = KeymapConfig(
            enabled: true,
            profile: .passthrough,
            customOverrides: [KeyOverride(fromKeyCode: MacKeyCode.isoSection, toKeyCode: MacKeyCode.grave)]
        )

        _ = engine.process(
            KeyEventInput(kind: .keyDown, keyCode: MacKeyCode.isoSection, modifiers: []),
            config: config
        )
        engine.reset()

        let upAfterReset = engine.process(
            KeyEventInput(kind: .keyUp, keyCode: MacKeyCode.isoSection, modifiers: []),
            config: KeymapConfig(enabled: false)
        )
        #expect(upAfterReset == .passThrough)
    }

    @Test func snapOutShortcutFiresBeforeRemappingAndEvenWhenDisabled() {
        var engine = KeymapEngine()
        let disabledConfig = KeymapConfig(
            enabled: false,
            profile: .razerPhysical,
            snapOutShortcut: .controlOptionEscape
        )

        let down = engine.process(
            KeyEventInput(kind: .keyDown, keyCode: MacKeyCode.escape, modifiers: [.control, .option]),
            config: disabledConfig
        )
        #expect(down == .snapOut)

        // Key-up for Escape is suppressed so Windows never receives a stray Escape.
        let up = engine.process(
            KeyEventInput(kind: .keyUp, keyCode: MacKeyCode.escape, modifiers: []),
            config: disabledConfig
        )
        #expect(up == .suppress)
    }

    @Test func rawModifierFlagsRemapsSideSpecificBitsCleanly() {
        // Right Command pressed in razerPhysical must become Right Option ONLY (no stale RCMD, no LALT).
        let rightCmdRaw = RawModifierFlags.command | RawModifierFlags.rightCommand
        let mappedRazer = RawModifierFlags.remap(rightCmdRaw, profile: .razerPhysical)
        #expect((mappedRazer & RawModifierFlags.alternate) != 0)
        #expect((mappedRazer & RawModifierFlags.rightAlternate) != 0)
        #expect((mappedRazer & RawModifierFlags.leftAlternate) == 0)
        #expect((mappedRazer & RawModifierFlags.command) == 0)
        #expect((mappedRazer & RawModifierFlags.rightCommand) == 0)

        // Left Command + Left Shift in macShortcuts must become Left Control + Left Shift ONLY.
        let leftCmdShift = RawModifierFlags.command | RawModifierFlags.leftCommand | RawModifierFlags.shift | RawModifierFlags.leftShift
        let mappedMac = RawModifierFlags.remap(leftCmdShift, profile: .macShortcuts)
        #expect((mappedMac & RawModifierFlags.control) != 0)
        #expect((mappedMac & RawModifierFlags.leftControl) != 0)
        #expect((mappedMac & RawModifierFlags.rightControl) == 0)
        #expect((mappedMac & RawModifierFlags.shift) != 0)
        #expect((mappedMac & RawModifierFlags.leftShift) != 0)
        #expect((mappedMac & RawModifierFlags.command) == 0)
        #expect((mappedMac & RawModifierFlags.leftCommand) == 0)
    }

    @Test func simultaneousSwappedModifiersStillRewriteSideBitsOnShift() {
        var engine = KeymapEngine()
        let config = KeymapConfig(profile: .razerPhysical)

        // Holding Left Option + Right Command yields aggregate [.option, .command].
        // Pressing Shift keeps aggregate [.option, .command, .shift] unchanged, yet must still
        // return .rewrite so KeymapEventTap swaps the raw left/right side bits for SDL.
        let shiftWhileBothHeld = engine.process(
            KeyEventInput(kind: .flagsChanged, keyCode: MacKeyCode.leftShift, modifiers: [.option, .command, .shift]),
            config: config
        )
        #expect(shiftWhileBothHeld == .rewrite(keyCode: MacKeyCode.leftShift, modifiers: [.option, .command, .shift]))

        let rawBothHeld = RawModifierFlags.optionOrCommandBothSidesFixture
        let remapped = RawModifierFlags.remap(rawBothHeld, profile: .razerPhysical)
        #expect((remapped & RawModifierFlags.leftCommand) != 0)
        #expect((remapped & RawModifierFlags.rightAlternate) != 0)
        #expect((remapped & RawModifierFlags.leftAlternate) == 0)
        #expect((remapped & RawModifierFlags.rightCommand) == 0)
    }

    @Test func syntheticMouseButtonFlagsChangedWithKeyCodeZeroInfersRealModifierKeyCode() {
        var engine = KeymapEngine()
        let config = KeymapConfig(profile: .razerPhysical)

        // Logi Options+ side button mapped to Shift sends flagsChanged with keyCode 0 and aggregate .shift.
        let shiftDown = engine.process(
            KeyEventInput(kind: .flagsChanged, keyCode: 0, modifiers: [.shift]),
            config: config
        )
        #expect(shiftDown == .rewrite(keyCode: MacKeyCode.leftShift, modifiers: [.shift]))

        // Holding a second side button mapped to Control while Shift is still held infers Left Control.
        let ctrlDown = engine.process(
            KeyEventInput(kind: .flagsChanged, keyCode: 0, modifiers: [.shift, .control]),
            config: config
        )
        #expect(ctrlDown == .rewrite(keyCode: MacKeyCode.leftControl, modifiers: [.shift, .control]))

        // Releasing Shift infers Left Shift up; releasing Control infers Left Control up.
        let shiftUp = engine.process(
            KeyEventInput(kind: .flagsChanged, keyCode: 0, modifiers: [.control]),
            config: config
        )
        #expect(shiftUp == .rewrite(keyCode: MacKeyCode.leftShift, modifiers: [.control]))

        let ctrlUp = engine.process(
            KeyEventInput(kind: .flagsChanged, keyCode: 0, modifiers: []),
            config: config
        )
        #expect(ctrlUp == .rewrite(keyCode: MacKeyCode.leftControl, modifiers: []))

        // RawModifierFlags must also populate left-side device bits when synthetic aggregate flags omit them.
        let rawShiftOnly = RawModifierFlags.shift
        #expect(RawModifierFlags.hasMissingSideBits(rawShiftOnly) == true)
        let remappedShift = RawModifierFlags.remap(rawShiftOnly, profile: .razerPhysical)
        #expect((remappedShift & RawModifierFlags.shift) != 0)
        #expect((remappedShift & RawModifierFlags.leftShift) != 0)
        #expect(RawModifierFlags.hasMissingSideBits(remappedShift) == false)
    }

    @Test func legacyKeymapConfigWithoutFunctionKeyFieldDecodesCleanly() throws {
        let legacyJSON = Data("""
        {
          "enabled": true,
          "profile": "razerPhysical",
          "snapOutShortcut": "controlOptionEscape",
          "guardCmdQ": true,
          "keepMacCmdTab": true,
          "keepMacSpotlight": true,
          "customOverrides": []
        }
        """.utf8)
        let decoded = try JSONDecoder().decode(KeymapConfig.self, from: legacyJSON)
        #expect(decoded.useStandardFunctionKeys == true)
        #expect(decoded.profile == .razerPhysical)
    }

    @Test func logiOptionsPlusKeyDown0xFFFFConvertsToFlagsChangedAndMatchesRelease() {
        var engine = KeymapEngine()
        let config = KeymapConfig(profile: .razerPhysical)

        // Exact sequence captured from Logi Options+ MX Master 3S Forward button mapped to Shift:
        let shiftDown = engine.process(
            KeyEventInput(kind: .keyDown, keyCode: MacKeyCode.invalidSynthetic, modifiers: [.shift]),
            config: config
        )
        #expect(shiftDown == .rewriteAsFlagsChanged(keyCode: MacKeyCode.leftShift, modifiers: [.shift]))

        let shiftUp = engine.process(
            KeyEventInput(kind: .flagsChanged, keyCode: 0, modifiers: []),
            config: config
        )
        #expect(shiftUp == .rewrite(keyCode: MacKeyCode.leftShift, modifiers: []))

        // Exact sequence captured from Logi Options+ MX Master 3S Back button mapped to Control:
        let ctrlDown = engine.process(
            KeyEventInput(kind: .keyDown, keyCode: MacKeyCode.invalidSynthetic, modifiers: [.control]),
            config: config
        )
        #expect(ctrlDown == .rewriteAsFlagsChanged(keyCode: MacKeyCode.leftControl, modifiers: [.control]))

        let ctrlUp = engine.process(
            KeyEventInput(kind: .flagsChanged, keyCode: 0, modifiers: []),
            config: config
        )
        #expect(ctrlUp == .rewrite(keyCode: MacKeyCode.leftControl, modifiers: []))
    }

    @Test func syntheticMouseModifiersStayDirectInMacShortcutsProfile() {
        var engine = KeymapEngine()
        let config = KeymapConfig(profile: .macShortcuts)

        // Even though Mac Shortcuts swaps physical Control -> Command (Win), synthetic mouse
        // Back button (Control) must stay Left Control (Windows Ctrl) on both press and release.
        let ctrlDown = engine.process(
            KeyEventInput(kind: .keyDown, keyCode: MacKeyCode.invalidSynthetic, modifiers: [.control]),
            config: config
        )
        #expect(ctrlDown == .rewriteAsFlagsChanged(keyCode: MacKeyCode.leftControl, modifiers: [.control]))

        let ctrlUp = engine.process(
            KeyEventInput(kind: .flagsChanged, keyCode: 0, modifiers: []),
            config: config
        )
        #expect(ctrlUp == .rewrite(keyCode: MacKeyCode.leftControl, modifiers: []))

        let shiftDown = engine.process(
            KeyEventInput(kind: .keyDown, keyCode: MacKeyCode.invalidSynthetic, modifiers: [.shift]),
            config: config
        )
        #expect(shiftDown == .rewriteAsFlagsChanged(keyCode: MacKeyCode.leftShift, modifiers: [.shift]))

        let shiftUp = engine.process(
            KeyEventInput(kind: .flagsChanged, keyCode: 0, modifiers: []),
            config: config
        )
        #expect(shiftUp == .rewrite(keyCode: MacKeyCode.leftShift, modifiers: []))
    }
}

private extension RawModifierFlags {
    static var optionOrCommandBothSidesFixture: UInt64 {
        alternate | leftAlternate | command | rightCommand | shift | leftShift
    }
}
