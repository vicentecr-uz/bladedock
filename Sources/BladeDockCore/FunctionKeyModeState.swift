import Foundation

/// Pure state machine for toggling macOS `HIDFKeyMode` while Moonlight is focused.
/// Persists the pre-override mode so a crash, `killall`, or rebuild while Moonlight is
/// frontmost self-heals on the next launch instead of leaving standard F1–F12 stuck on.
public final class FunctionKeyModeState {
    private let readHIDFKeyMode: () -> UInt32?
    private let writeHIDFKeyMode: (UInt32) -> Bool
    private let readSystemFnState: () -> Bool
    private let writePersistedOriginalMode: (UInt32?) -> Void

    public private(set) var savedOriginalMode: UInt32?

    public init(
        readHIDFKeyMode: @escaping () -> UInt32?,
        writeHIDFKeyMode: @escaping (UInt32) -> Bool,
        readSystemFnState: @escaping () -> Bool,
        readPersistedOriginalMode: () -> UInt32?,
        writePersistedOriginalMode: @escaping (UInt32?) -> Void
    ) {
        self.readHIDFKeyMode = readHIDFKeyMode
        self.writeHIDFKeyMode = writeHIDFKeyMode
        self.readSystemFnState = readSystemFnState
        self.writePersistedOriginalMode = writePersistedOriginalMode
        self.savedOriginalMode = readPersistedOriginalMode()
    }

    public func setStandardFunctionKeysActive(_ active: Bool) {
        if active {
            activateStandardMode()
        } else {
            restoreIfNeeded()
        }
    }

    public func restoreIfNeeded() {
        guard let original = savedOriginalMode else { return }
        _ = writeHIDFKeyMode(original)
        savedOriginalMode = nil
        writePersistedOriginalMode(nil)
    }

    private func activateStandardMode() {
        if savedOriginalMode != nil {
            if readHIDFKeyMode() != 1 {
                _ = writeHIDFKeyMode(1)
            }
            return
        }

        guard let current = readHIDFKeyMode() else { return }
        if current == 1 {
            if readSystemFnState() {
                // User genuinely uses standard F1–F12 globally in macOS System Settings.
                return
            }
            // Kernel HIDFKeyMode is 1 while macOS System Settings still prefers media keys
            // (e.g. left behind by an earlier crash/kill). Adopt 0 so leaving Moonlight restores it.
            savedOriginalMode = 0
            writePersistedOriginalMode(0)
            return
        }

        writePersistedOriginalMode(current)
        if writeHIDFKeyMode(1) {
            savedOriginalMode = current
        } else {
            writePersistedOriginalMode(nil)
        }
    }
}
