import Foundation

/// macOS virtual key codes (from Carbon HIToolbox Events.h) used by CoreGraphics CGEvents.
public enum MacKeyCode {
    // Letters
    public static let a: UInt16 = 0x00
    public static let s: UInt16 = 0x01
    public static let d: UInt16 = 0x02
    public static let f: UInt16 = 0x03
    public static let h: UInt16 = 0x04
    public static let g: UInt16 = 0x05
    public static let z: UInt16 = 0x06
    public static let x: UInt16 = 0x07
    public static let c: UInt16 = 0x08
    public static let v: UInt16 = 0x09
    public static let isoSection: UInt16 = 0x0A
    public static let b: UInt16 = 0x0B
    public static let q: UInt16 = 0x0C
    public static let w: UInt16 = 0x0D
    public static let e: UInt16 = 0x0E
    public static let r: UInt16 = 0x0F
    public static let y: UInt16 = 0x10
    public static let t: UInt16 = 0x11
    public static let o: UInt16 = 0x1F
    public static let u: UInt16 = 0x20
    public static let i: UInt16 = 0x22
    public static let p: UInt16 = 0x23
    public static let l: UInt16 = 0x25
    public static let j: UInt16 = 0x26
    public static let k: UInt16 = 0x28
    public static let n: UInt16 = 0x2D
    public static let m: UInt16 = 0x2E

    // Punctuation / editing
    public static let grave: UInt16 = 0x32
    public static let backslash: UInt16 = 0x2A
    public static let returnKey: UInt16 = 0x24
    public static let tab: UInt16 = 0x30
    public static let space: UInt16 = 0x31
    public static let backspace: UInt16 = 0x33
    public static let escape: UInt16 = 0x35
    public static let forwardDelete: UInt16 = 0x75
    public static let home: UInt16 = 0x73
    public static let end: UInt16 = 0x77
    public static let pageUp: UInt16 = 0x74
    public static let pageDown: UInt16 = 0x79
    public static let leftArrow: UInt16 = 0x7B
    public static let rightArrow: UInt16 = 0x7C
    public static let downArrow: UInt16 = 0x7D
    public static let upArrow: UInt16 = 0x7E

    // Modifiers
    public static let rightCommand: UInt16 = 0x36
    public static let leftCommand: UInt16 = 0x37
    public static let leftShift: UInt16 = 0x38
    public static let capsLock: UInt16 = 0x39
    public static let leftOption: UInt16 = 0x3A
    public static let leftControl: UInt16 = 0x3B
    public static let rightShift: UInt16 = 0x3C
    public static let rightOption: UInt16 = 0x3D
    public static let rightControl: UInt16 = 0x3E
    public static let functionKey: UInt16 = 0x3F

    // Function row
    public static let f1: UInt16 = 0x7A
    public static let f2: UInt16 = 0x78
    public static let f3: UInt16 = 0x63
    public static let f4: UInt16 = 0x76
    public static let f5: UInt16 = 0x60
    public static let f6: UInt16 = 0x61
    public static let f7: UInt16 = 0x62
    public static let f8: UInt16 = 0x64
    public static let f9: UInt16 = 0x65
    public static let f10: UInt16 = 0x6D
    public static let f11: UInt16 = 0x67
    public static let f12: UInt16 = 0x6F
    public static let f13: UInt16 = 0x69

    /// Invalid synthetic virtual keycode emitted by Logitech Options+ modifier-only mouse macros on press.
    public static let invalidSynthetic: UInt16 = 0xFFFF

    public struct Choice: Identifiable, Hashable, Sendable {
        public let code: UInt16
        public let name: String
        public var id: UInt16 { code }
    }

    /// Non-modifier keys safe for 1:1 keyDown/keyUp remapping via CGEvent keycode rewrite.
    public static let selectableKeys: [Choice] = [
        Choice(code: isoSection, name: "ISO Section (§ / ±)"),
        Choice(code: grave, name: "Grave / Tilde (` / ~)"),
        Choice(code: backslash, name: "Backslash (\\)"),
        Choice(code: escape, name: "Escape (⎋)"),
        Choice(code: backspace, name: "Backspace (⌫)"),
        Choice(code: forwardDelete, name: "Forward Delete (⌦)"),
        Choice(code: home, name: "Home"),
        Choice(code: end, name: "End"),
        Choice(code: pageUp, name: "Page Up"),
        Choice(code: pageDown, name: "Page Down"),
        Choice(code: tab, name: "Tab (⇥)"),
        Choice(code: returnKey, name: "Return (↩)"),
        Choice(code: f13, name: "F13 / PrintScreen")
    ]

    public static func name(for keyCode: UInt16) -> String {
        if let found = selectableKeys.first(where: { $0.code == keyCode }) {
            return found.name
        }
        switch keyCode {
        case a: return "A"
        case b: return "B"
        case c: return "C"
        case d: return "D"
        case e: return "E"
        case f: return "F"
        case g: return "G"
        case h: return "H"
        case i: return "I"
        case j: return "J"
        case k: return "K"
        case l: return "L"
        case m: return "M"
        case n: return "N"
        case o: return "O"
        case p: return "P"
        case q: return "Q"
        case r: return "R"
        case s: return "S"
        case t: return "T"
        case u: return "U"
        case v: return "V"
        case w: return "W"
        case x: return "X"
        case y: return "Y"
        case z: return "Z"
        case tab: return "Tab"
        case space: return "Space"
        case returnKey: return "Return"
        case leftShift: return "Left Shift"
        case rightShift: return "Right Shift"
        case leftArrow: return "Left Arrow"
        case rightArrow: return "Right Arrow"
        case upArrow: return "Up Arrow"
        case downArrow: return "Down Arrow"
        default: return String(format: "Key 0x%02X", keyCode)
        }
    }
}
