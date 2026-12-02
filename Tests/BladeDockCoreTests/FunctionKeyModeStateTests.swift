import BladeDockCore
import Testing

@Suite("FunctionKeyModeState")
struct FunctionKeyModeStateTests {
    @Test("Toggles HIDFKeyMode on focus and clears persisted mode on restore")
    func normalToggleCycle() {
        var hidMode: UInt32 = 0
        var persisted: UInt32?

        let state = FunctionKeyModeState(
            readHIDFKeyMode: { hidMode },
            writeHIDFKeyMode: { hidMode = $0; return true },
            readSystemFnState: { false },
            readPersistedOriginalMode: { persisted },
            writePersistedOriginalMode: { persisted = $0 }
        )

        state.setStandardFunctionKeysActive(true)
        #expect(hidMode == 1)
        #expect(persisted == 0)
        #expect(state.savedOriginalMode == 0)

        state.setStandardFunctionKeysActive(false)
        #expect(hidMode == 0)
        #expect(persisted == nil)
        #expect(state.savedOriginalMode == nil)
    }

    @Test("Restores media keys on relaunch after crash or kill while Moonlight was focused")
    func recoversFromPersistedModeOnNextLaunch() {
        var hidMode: UInt32 = 1
        var persisted: UInt32? = 0

        let state = FunctionKeyModeState(
            readHIDFKeyMode: { hidMode },
            writeHIDFKeyMode: { hidMode = $0; return true },
            readSystemFnState: { false },
            readPersistedOriginalMode: { persisted },
            writePersistedOriginalMode: { persisted = $0 }
        )

        // Relaunched while Moonlight is not frontmost: immediately heals HIDFKeyMode back to 0.
        state.setStandardFunctionKeysActive(false)
        #expect(hidMode == 0)
        #expect(persisted == nil)
        #expect(state.savedOriginalMode == nil)
    }

    @Test("Preserves persisted recovery when relaunched while Moonlight is still frontmost")
    func keepsOverrideUntilMoonlightLosesFocusAfterRelaunch() {
        var hidMode: UInt32 = 1
        var persisted: UInt32? = 0

        let state = FunctionKeyModeState(
            readHIDFKeyMode: { hidMode },
            writeHIDFKeyMode: { hidMode = $0; return true },
            readSystemFnState: { false },
            readPersistedOriginalMode: { persisted },
            writePersistedOriginalMode: { persisted = $0 }
        )

        state.setStandardFunctionKeysActive(true)
        #expect(hidMode == 1)
        #expect(persisted == 0)

        state.setStandardFunctionKeysActive(false)
        #expect(hidMode == 0)
        #expect(persisted == nil)
    }

    @Test("Respects global standard F1–F12 when macOS fnState preference is enabled")
    func respectsGlobalStandardFunctionKeysPreference() {
        var hidMode: UInt32 = 1
        var persisted: UInt32?

        let state = FunctionKeyModeState(
            readHIDFKeyMode: { hidMode },
            writeHIDFKeyMode: { hidMode = $0; return true },
            readSystemFnState: { true },
            readPersistedOriginalMode: { persisted },
            writePersistedOriginalMode: { persisted = $0 }
        )

        state.setStandardFunctionKeysActive(true)
        #expect(hidMode == 1)
        #expect(persisted == nil)

        state.setStandardFunctionKeysActive(false)
        #expect(hidMode == 1)
        #expect(persisted == nil)
    }

    @Test("Adopts orphaned HIDFKeyMode=1 when macOS fnState preference is off")
    func healsOrphanedKernelModeWhenSystemPrefersMediaKeys() {
        var hidMode: UInt32 = 1
        var persisted: UInt32?

        let state = FunctionKeyModeState(
            readHIDFKeyMode: { hidMode },
            writeHIDFKeyMode: { hidMode = $0; return true },
            readSystemFnState: { false },
            readPersistedOriginalMode: { persisted },
            writePersistedOriginalMode: { persisted = $0 }
        )

        state.setStandardFunctionKeysActive(true)
        #expect(hidMode == 1)
        #expect(persisted == 0)

        state.setStandardFunctionKeysActive(false)
        #expect(hidMode == 0)
        #expect(persisted == nil)
    }

    @Test("Clears persisted mode if writing HIDFKeyMode fails")
    func clearsPersistedModeOnWriteFailure() {
        var persisted: UInt32?

        let state = FunctionKeyModeState(
            readHIDFKeyMode: { 0 },
            writeHIDFKeyMode: { _ in false },
            readSystemFnState: { false },
            readPersistedOriginalMode: { persisted },
            writePersistedOriginalMode: { persisted = $0 }
        )

        state.setStandardFunctionKeysActive(true)
        #expect(persisted == nil)
        #expect(state.savedOriginalMode == nil)
    }
}
