import Foundation

/// Device-dependent and aggregate macOS CGEventFlags bitmasks (from IOKit/hidsystem/IOLLEvent.h).
public enum RawModifierFlags {
    public static let shift: UInt64 = 0x0002_0000
    public static let control: UInt64 = 0x0004_0000
    public static let alternate: UInt64 = 0x0008_0000
    public static let command: UInt64 = 0x0010_0000

    public static let leftControl: UInt64 = 0x0000_0001
    public static let leftShift: UInt64 = 0x0000_0002
    public static let rightShift: UInt64 = 0x0000_0004
    public static let leftCommand: UInt64 = 0x0000_0008
    public static let rightCommand: UInt64 = 0x0000_0010
    public static let leftAlternate: UInt64 = 0x0000_0020
    public static let rightAlternate: UInt64 = 0x0000_0040
    public static let rightControl: UInt64 = 0x0000_2000

    private static let remappableMask: UInt64 =
        control | alternate | command
        | leftControl | rightControl
        | leftAlternate | rightAlternate
        | leftCommand | rightCommand

    /// Atomically remaps both aggregate and side-specific left/right modifier bits so SDL
    /// never sees stale side bits on a remapped key.
    public static func remap(_ rawFlags: UInt64, profile: KeymapProfile) -> UInt64 {
        guard profile != .passthrough else { return rawFlags }

        var result = rawFlags & ~remappableMask
        let hasCtrl = (rawFlags & control) != 0
        let hasLCtrl = (rawFlags & leftControl) != 0
        let hasRCtrl = (rawFlags & rightControl) != 0

        let hasAlt = (rawFlags & alternate) != 0
        let hasLAlt = (rawFlags & leftAlternate) != 0
        let hasRAlt = (rawFlags & rightAlternate) != 0

        let hasCmd = (rawFlags & command) != 0
        let hasLCmd = (rawFlags & leftCommand) != 0
        let hasRCmd = (rawFlags & rightCommand) != 0

        switch profile {
        case .passthrough:
            return rawFlags

        case .razerPhysical:
            // Control stays Control; Option <-> Command (both aggregate and left/right bits).
            if hasCtrl { result |= control }
            if hasLCtrl { result |= leftControl }
            if hasRCtrl { result |= rightControl }

            if hasAlt { result |= command }
            if hasLAlt { result |= leftCommand }
            if hasRAlt { result |= rightCommand }

            if hasCmd { result |= alternate }
            if hasLCmd { result |= leftAlternate }
            if hasRCmd { result |= rightAlternate }

        case .macShortcuts:
            // Option stays Option; Command <-> Control (both aggregate and left/right bits).
            if hasAlt { result |= alternate }
            if hasLAlt { result |= leftAlternate }
            if hasRAlt { result |= rightAlternate }

            if hasCmd { result |= control }
            if hasLCmd { result |= leftControl }
            if hasRCmd { result |= rightControl }

            if hasCtrl { result |= command }
            if hasLCtrl { result |= leftCommand }
            if hasRCtrl { result |= rightCommand }
        }

        return result
    }
}

public struct SyntheticKeyStep: Equatable, Sendable {
    public let kind: KeyEventKind
    public let keyCode: UInt16
    public let rawFlags: UInt64

    public init(kind: KeyEventKind, keyCode: UInt16, rawFlags: UInt64) {
        self.kind = kind
        self.keyCode = keyCode
        self.rawFlags = rawFlags
    }
}

/// Ordered SDL-compatible Ctrl+Option+Shift+Z ungrab sequence for Moonlight-qt on macOS.
/// SDL updates its tracked modifier state on `flagsChanged` events before processing `keyDown`.
public enum MoonlightUngrabSequence {
    public static let steps: [SyntheticKeyStep] = {
        let ctrl = RawModifierFlags.control | RawModifierFlags.leftControl
        let ctrlOpt = ctrl | RawModifierFlags.alternate | RawModifierFlags.leftAlternate
        let ctrlOptShift = ctrlOpt | RawModifierFlags.shift | RawModifierFlags.leftShift

        return [
            SyntheticKeyStep(kind: .flagsChanged, keyCode: MacKeyCode.leftControl, rawFlags: ctrl),
            SyntheticKeyStep(kind: .flagsChanged, keyCode: MacKeyCode.leftOption, rawFlags: ctrlOpt),
            SyntheticKeyStep(kind: .flagsChanged, keyCode: MacKeyCode.leftShift, rawFlags: ctrlOptShift),
            SyntheticKeyStep(kind: .keyDown, keyCode: MacKeyCode.z, rawFlags: ctrlOptShift),
            SyntheticKeyStep(kind: .keyUp, keyCode: MacKeyCode.z, rawFlags: ctrlOptShift),
            SyntheticKeyStep(kind: .flagsChanged, keyCode: MacKeyCode.leftShift, rawFlags: ctrlOpt),
            SyntheticKeyStep(kind: .flagsChanged, keyCode: MacKeyCode.leftOption, rawFlags: ctrl),
            SyntheticKeyStep(kind: .flagsChanged, keyCode: MacKeyCode.leftControl, rawFlags: 0)
        ]
    }()
}

public struct ModifierMask: OptionSet, Equatable, Hashable, Sendable {
    public let rawValue: UInt64

    public init(rawValue: UInt64) {
        self.rawValue = rawValue
    }

    public static let command = ModifierMask(rawValue: 1 << 0)
    public static let option = ModifierMask(rawValue: 1 << 1)
    public static let control = ModifierMask(rawValue: 1 << 2)
    public static let shift = ModifierMask(rawValue: 1 << 3)
    public static let capsLock = ModifierMask(rawValue: 1 << 4)
    public static let function = ModifierMask(rawValue: 1 << 5)

    public var displaySymbols: String {
        var parts: [String] = []
        if contains(.control) { parts.append("⌃") }
        if contains(.option) { parts.append("⌥") }
        if contains(.shift) { parts.append("⇧") }
        if contains(.command) { parts.append("⌘") }
        return parts.joined()
    }

    public var windowsDisplayNames: String {
        // Moonlight macOS maps: Control -> Ctrl, Option -> Alt, Command -> Win.
        var parts: [String] = []
        if contains(.control) { parts.append("Ctrl") }
        if contains(.command) { parts.append("Win") }
        if contains(.option) { parts.append("Alt") }
        if contains(.shift) { parts.append("Shift") }
        return parts.joined(separator: "+")
    }
}

public enum KeyEventKind: Equatable, Sendable {
    case keyDown
    case keyUp
    case flagsChanged
}

public struct KeyEventInput: Equatable, Sendable {
    public let kind: KeyEventKind
    public let keyCode: UInt16
    public let modifiers: ModifierMask

    public init(kind: KeyEventKind, keyCode: UInt16, modifiers: ModifierMask) {
        self.kind = kind
        self.keyCode = keyCode
        self.modifiers = modifiers
    }
}

public enum KeyEventAction: Equatable, Sendable {
    case passThrough
    case suppress
    case snapOut
    case rewrite(keyCode: UInt16, modifiers: ModifierMask)
}

/// Pure, stateful event translator that guarantees matching keyUp events for every rewritten keyDown.
///
/// Moonlight on macOS translates macOS modifiers to Windows as:
/// - macOS Control -> Windows Ctrl
/// - macOS Option  -> Windows Alt
/// - macOS Command -> Windows Win (Super)
///
/// Rewriting macOS keycodes and modifier flags before Moonlight receives them yields
/// zero-latency per-window Razer keymapping without altering any other macOS application.
public struct KeymapEngine: Sendable {
    private var activeKeyRemaps: [UInt16: UInt16] = [:]
    private var suppressedKeys: Set<UInt16> = []

    public init() {}

    public mutating func reset() {
        activeKeyRemaps.removeAll()
        suppressedKeys.removeAll()
    }

    public mutating func process(_ event: KeyEventInput, config: KeymapConfig) -> KeyEventAction {
        // Snap-Out shortcut always works even when modifier remapping is disabled.
        if event.kind == .keyDown || event.kind == .keyUp {
            let shortcut = config.snapOutShortcut
            let physicalMods = event.modifiers.intersection([.command, .option, .control, .shift])
            if event.kind == .keyDown,
               event.keyCode == shortcut.keyCode,
               physicalMods == shortcut.requiredModifiers
            {
                suppressedKeys.insert(event.keyCode)
                return .snapOut
            }
            if event.kind == .keyUp, suppressedKeys.remove(event.keyCode) != nil {
                return .suppress
            }
        }

        guard config.enabled else {
            return drainIfTracked(event) ?? .passThrough
        }

        // Escape hatches evaluated against physical macOS modifiers BEFORE remapping.
        if event.kind == .keyDown || event.kind == .keyUp {
            if config.guardCmdQ,
               event.kind == .keyDown,
               event.keyCode == MacKeyCode.q,
               event.modifiers.contains(.command)
            {
                suppressedKeys.insert(MacKeyCode.q)
                return .suppress
            }

            if config.keepMacCmdTab,
               event.keyCode == MacKeyCode.tab,
               event.modifiers.contains(.command)
            {
                return .passThrough
            }

            if config.keepMacSpotlight,
               event.keyCode == MacKeyCode.space,
               event.modifiers.contains(.command)
            {
                return .passThrough
            }
        }

        let mappedModifiers = transformModifiers(event.modifiers, profile: config.profile)

        switch event.kind {
        case .flagsChanged:
            let mappedKeyCode = transformModifierKeyCode(
                event.keyCode,
                profile: config.profile,
                overrides: config.customOverrides
            )
            if mappedKeyCode == event.keyCode && mappedModifiers == event.modifiers {
                return .passThrough
            }
            return .rewrite(keyCode: mappedKeyCode, modifiers: mappedModifiers)

        case .keyDown:
            let mappedKeyCode = customOverride(for: event.keyCode, overrides: config.customOverrides) ?? event.keyCode
            if mappedKeyCode != event.keyCode {
                activeKeyRemaps[event.keyCode] = mappedKeyCode
            }
            if mappedKeyCode == event.keyCode && mappedModifiers == event.modifiers {
                return .passThrough
            }
            return .rewrite(keyCode: mappedKeyCode, modifiers: mappedModifiers)

        case .keyUp:
            let mappedKeyCode = activeKeyRemaps.removeValue(forKey: event.keyCode)
                ?? customOverride(for: event.keyCode, overrides: config.customOverrides)
                ?? event.keyCode
            if mappedKeyCode == event.keyCode && mappedModifiers == event.modifiers {
                return .passThrough
            }
            return .rewrite(keyCode: mappedKeyCode, modifiers: mappedModifiers)
        }
    }

    private mutating func drainIfTracked(_ event: KeyEventInput) -> KeyEventAction? {
        guard event.kind == .keyUp else { return nil }
        if suppressedKeys.remove(event.keyCode) != nil {
            return .suppress
        }
        if let mapped = activeKeyRemaps.removeValue(forKey: event.keyCode) {
            return .rewrite(keyCode: mapped, modifiers: event.modifiers)
        }
        return nil
    }

    private func customOverride(for keyCode: UInt16, overrides: [KeyOverride]) -> UInt16? {
        overrides.first(where: { $0.fromKeyCode == keyCode })?.toKeyCode
    }

    private func transformModifierKeyCode(
        _ keyCode: UInt16,
        profile: KeymapProfile,
        overrides: [KeyOverride]
    ) -> UInt16 {
        if let custom = customOverride(for: keyCode, overrides: overrides) {
            return custom
        }

        switch profile {
        case .passthrough:
            return keyCode

        case .razerPhysical:
            // Mac bottom row: [Ctrl] [Opt] [Cmd] -> Razer bottom row: [Ctrl] [Win] [Alt]
            // Since Moonlight maps Option->Alt and Command->Win, swap Option <-> Command.
            switch keyCode {
            case MacKeyCode.leftOption: return MacKeyCode.leftCommand
            case MacKeyCode.rightOption: return MacKeyCode.rightCommand
            case MacKeyCode.leftCommand: return MacKeyCode.leftOption
            case MacKeyCode.rightCommand: return MacKeyCode.rightOption
            default: return keyCode
            }

        case .macShortcuts:
            // Keep thumb Command key acting as Windows Ctrl; Control becomes Windows Win.
            switch keyCode {
            case MacKeyCode.leftCommand: return MacKeyCode.leftControl
            case MacKeyCode.rightCommand: return MacKeyCode.rightControl
            case MacKeyCode.leftControl: return MacKeyCode.leftCommand
            case MacKeyCode.rightControl: return MacKeyCode.rightCommand
            default: return keyCode
            }
        }
    }

    private func transformModifiers(_ input: ModifierMask, profile: KeymapProfile) -> ModifierMask {
        var result: ModifierMask = []
        if input.contains(.shift) { result.insert(.shift) }
        if input.contains(.capsLock) { result.insert(.capsLock) }
        if input.contains(.function) { result.insert(.function) }

        switch profile {
        case .passthrough:
            if input.contains(.control) { result.insert(.control) }
            if input.contains(.option) { result.insert(.option) }
            if input.contains(.command) { result.insert(.command) }

        case .razerPhysical:
            if input.contains(.control) { result.insert(.control) }
            if input.contains(.option) { result.insert(.command) }
            if input.contains(.command) { result.insert(.option) }

        case .macShortcuts:
            if input.contains(.command) { result.insert(.control) }
            if input.contains(.control) { result.insert(.command) }
            if input.contains(.option) { result.insert(.option) }
        }

        return result
    }
}
