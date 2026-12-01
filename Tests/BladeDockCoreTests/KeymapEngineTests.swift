import BladeDockCore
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

    @Test func macCmdTabAndSpotlightPassThroughUnmodified() {
        var engine = KeymapEngine()
        let config = KeymapConfig(profile: .razerPhysical, keepMacCmdTab: true, keepMacSpotlight: true)

        let cmdTab = engine.process(
            KeyEventInput(kind: .keyDown, keyCode: MacKeyCode.tab, modifiers: [.command]),
            config: config
        )
        #expect(cmdTab == .passThrough)

        let cmdSpace = engine.process(
            KeyEventInput(kind: .keyDown, keyCode: MacKeyCode.space, modifiers: [.command]),
            config: config
        )
        #expect(cmdSpace == .passThrough)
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

    @Test func ungrabSequenceEmitsFullSDLModifierFlagsChangedAndZ() {
        let steps = MoonlightUngrabSequence.steps
        #expect(steps.count == 8)
        #expect(steps[0].kind == .flagsChanged && steps[0].keyCode == MacKeyCode.leftControl)
        #expect(steps[1].kind == .flagsChanged && steps[1].keyCode == MacKeyCode.leftOption)
        #expect(steps[2].kind == .flagsChanged && steps[2].keyCode == MacKeyCode.leftShift)
        #expect(steps[3].kind == .keyDown && steps[3].keyCode == MacKeyCode.z)
        #expect(steps[4].kind == .keyUp && steps[4].keyCode == MacKeyCode.z)
        #expect(steps[5].kind == .flagsChanged && steps[5].keyCode == MacKeyCode.leftShift)
        #expect(steps[6].kind == .flagsChanged && steps[6].keyCode == MacKeyCode.leftOption)
        #expect(steps[7].kind == .flagsChanged && steps[7].keyCode == MacKeyCode.leftControl && steps[7].rawFlags == 0)
    }
}
