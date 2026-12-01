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
        shift | control | alternate | command
        | leftShift | rightShift
        | leftControl | rightControl
        | leftAlternate | rightAlternate
        | leftCommand | rightCommand

    /// Returns true if an aggregate modifier bit is set without either of its left/right device bits
    /// (characteristic of synthetic mouse-driver modifier events like Logitech Options+).
    public static func hasMissingSideBits(_ rawFlags: UInt64) -> Bool {
        if (rawFlags & shift) != 0 && (rawFlags & (leftShift | rightShift)) == 0 { return true }
        if (rawFlags & control) != 0 && (rawFlags & (leftControl | rightControl)) == 0 { return true }
        if (rawFlags & alternate) != 0 && (rawFlags & (leftAlternate | rightAlternate)) == 0 { return true }
        if (rawFlags & command) != 0 && (rawFlags & (leftCommand | rightCommand)) == 0 { return true }
        return false
    }

    /// Atomically remaps both aggregate and side-specific left/right modifier bits so SDL
    /// never sees stale side bits on a remapped key. Also populates missing left-side device
    /// bits on synthetic modifier events (e.g. Logitech Options+ mouse buttons).
    public static func remap(_ rawFlags: UInt64, profile: KeymapProfile) -> UInt64 {
        var result = rawFlags & ~remappableMask

        let hasShift = (rawFlags & shift) != 0
        let hasLShift = (rawFlags & leftShift) != 0 || (hasShift && (rawFlags & rightShift) == 0)
        let hasRShift = (rawFlags & rightShift) != 0

        let hasCtrl = (rawFlags & control) != 0
        let hasLCtrl = (rawFlags & leftControl) != 0 || (hasCtrl && (rawFlags & rightControl) == 0)
        let hasRCtrl = (rawFlags & rightControl) != 0

        let hasAlt = (rawFlags & alternate) != 0
        let hasLAlt = (rawFlags & leftAlternate) != 0 || (hasAlt && (rawFlags & rightAlternate) == 0)
        let hasRAlt = (rawFlags & rightAlternate) != 0

        let hasCmd = (rawFlags & command) != 0
        let hasLCmd = (rawFlags & leftCommand) != 0 || (hasCmd && (rawFlags & rightCommand) == 0)
        let hasRCmd = (rawFlags & rightCommand) != 0

        if hasShift { result |= shift }
        if hasLShift { result |= leftShift }
        if hasRShift { result |= rightShift }

        switch profile {
        case .passthrough:
            if hasCtrl { result |= control }
            if hasLCtrl { result |= leftControl }
            if hasRCtrl { result |= rightControl }

            if hasAlt { result |= alternate }
            if hasLAlt { result |= leftAlternate }
            if hasRAlt { result |= rightAlternate }

            if hasCmd { result |= command }
            if hasLCmd { result |= leftCommand }
            if hasRCmd { result |= rightCommand }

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
    case rewriteAsFlagsChanged(keyCode: UInt16, modifiers: ModifierMask)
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
    private var previousFlagsModifiers: ModifierMask = []

    public init() {}

    public mutating func reset() {
        activeKeyRemaps.removeAll()
        suppressedKeys.removeAll()
        previousFlagsModifiers = []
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

        // Normalize Logitech Options+ modifier-only mouse macros, which emit keyDown with keyCode 0xFFFF
        // and aggregate modifier flags on press (dropped by macOS before reaching Moonlight/SDL), followed
        // by flagsChanged with keyCode 0 and cleared flags on release.
        if event.kind == .keyDown && event.keyCode == MacKeyCode.invalidSynthetic {
            let prev = previousFlagsModifiers
            let added = event.modifiers.subtracting(prev)
            let delta = event.modifiers.symmetricDifference(prev)
            previousFlagsModifiers = event.modifiers
            if let inferredKeyCode = Self.inferredModifierKeyCode(delta: added)
                ?? Self.inferredModifierKeyCode(delta: delta)
                ?? Self.inferredModifierKeyCode(delta: event.modifiers)
            {
                if config.enabled {
                    let mappedKeyCode = transformModifierKeyCode(
                        inferredKeyCode,
                        profile: config.profile,
                        overrides: config.customOverrides
                    )
                    let mappedModifiers = transformModifiers(event.modifiers, profile: config.profile)
                    return .rewriteAsFlagsChanged(keyCode: mappedKeyCode, modifiers: mappedModifiers)
                }
                return .rewriteAsFlagsChanged(keyCode: inferredKeyCode, modifiers: event.modifiers)
            }
            return .suppress
        }

        // Normalize synthetic modifier-only flagsChanged events with keyCode 0 (e.g. Logi Options+
        // mouse buttons mapped to Shift/Control), which SDL otherwise ignores because keyCode 0 is 'A'.
        let normalizedKeyCode: UInt16
        if event.kind == .flagsChanged {
            let prev = previousFlagsModifiers
            previousFlagsModifiers = event.modifiers
            if event.keyCode == 0 {
                normalizedKeyCode = Self.inferredModifierKeyCode(
                    delta: event.modifiers.symmetricDifference(prev)
                ) ?? event.keyCode
            } else {
                normalizedKeyCode = event.keyCode
            }
        } else {
            normalizedKeyCode = event.keyCode
        }

        guard config.enabled else {
            if event.kind == .flagsChanged && normalizedKeyCode != event.keyCode {
                return .rewrite(keyCode: normalizedKeyCode, modifiers: event.modifiers)
            }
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
        // Side-specific left/right bits still need remapping when both swapped modifiers are held together.
        let needsSideBitRemap = hasSwappedModifierBits(event.modifiers, profile: config.profile)

        switch event.kind {
        case .flagsChanged:
            let mappedKeyCode = transformModifierKeyCode(
                normalizedKeyCode,
                profile: config.profile,
                overrides: config.customOverrides
            )
            if mappedKeyCode == event.keyCode && mappedModifiers == event.modifiers && !needsSideBitRemap {
                return .passThrough
            }
            return .rewrite(keyCode: mappedKeyCode, modifiers: mappedModifiers)

        case .keyDown:
            let mappedKeyCode = customOverride(for: event.keyCode, overrides: config.customOverrides) ?? event.keyCode
            if mappedKeyCode != event.keyCode {
                activeKeyRemaps[event.keyCode] = mappedKeyCode
            }
            if mappedKeyCode == event.keyCode && mappedModifiers == event.modifiers && !needsSideBitRemap {
                return .passThrough
            }
            return .rewrite(keyCode: mappedKeyCode, modifiers: mappedModifiers)

        case .keyUp:
            let mappedKeyCode = activeKeyRemaps.removeValue(forKey: event.keyCode)
                ?? customOverride(for: event.keyCode, overrides: config.customOverrides)
                ?? event.keyCode
            if mappedKeyCode == event.keyCode && mappedModifiers == event.modifiers && !needsSideBitRemap {
                return .passThrough
            }
            return .rewrite(keyCode: mappedKeyCode, modifiers: mappedModifiers)
        }
    }

    private static func inferredModifierKeyCode(delta: ModifierMask) -> UInt16? {
        if delta.contains(.shift) { return MacKeyCode.leftShift }
        if delta.contains(.control) { return MacKeyCode.leftControl }
        if delta.contains(.option) { return MacKeyCode.leftOption }
        if delta.contains(.command) { return MacKeyCode.leftCommand }
        if delta.contains(.capsLock) { return MacKeyCode.capsLock }
        if delta.contains(.function) { return MacKeyCode.functionKey }
        return nil
    }

    private func hasSwappedModifierBits(_ input: ModifierMask, profile: KeymapProfile) -> Bool {
        switch profile {
        case .passthrough:
            return false
        case .razerPhysical:
            return input.contains(.option) || input.contains(.command)
        case .macShortcuts:
            return input.contains(.command) || input.contains(.control)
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
