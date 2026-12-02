import AppKit
import BladeDockCore
import Darwin
import Foundation
import IOKit
import IOKit.hidsystem

/// Switches macOS `HIDFKeyMode` to standard F1–F12 while Moonlight is focused and restores
/// the user's original mode (media/brightness keys) whenever focus leaves Moonlight or BladeDock quits.
@MainActor
final class FunctionKeyModeController {
    private static let hidFKeyModeKey = "HIDFKeyMode" as CFString
    private static let systemFnStateKey = "com.apple.keyboard.fnState" as CFString
    private static let persistedOriginalModeKey = "com.vicentecruz.bladedock.savedHIDFKeyMode"

    private let state: FunctionKeyModeState
    nonisolated(unsafe) private var terminateObserver: NSObjectProtocol?
    nonisolated(unsafe) private var signalSources: [DispatchSourceSignal] = []

    init(defaults: UserDefaults = .standard) {
        self.state = FunctionKeyModeState(
            readHIDFKeyMode: Self.readHIDFKeyMode,
            writeHIDFKeyMode: Self.writeHIDFKeyMode,
            readSystemFnState: Self.readSystemFnState,
            readPersistedOriginalMode: {
                guard let number = defaults.object(forKey: Self.persistedOriginalModeKey) as? NSNumber else {
                    return nil
                }
                return number.uint32Value
            },
            writePersistedOriginalMode: { mode in
                if let mode {
                    defaults.set(NSNumber(value: mode), forKey: Self.persistedOriginalModeKey)
                } else {
                    defaults.removeObject(forKey: Self.persistedOriginalModeKey)
                }
            }
        )

        terminateObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.restoreIfNeeded()
            }
        }

        installTerminationSignalHandlers()
    }

    deinit {
        if let observer = terminateObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        for source in signalSources {
            source.cancel()
        }
    }

    func setStandardFunctionKeysActive(_ active: Bool) {
        state.setStandardFunctionKeysActive(active)
    }

    func restoreIfNeeded() {
        state.restoreIfNeeded()
    }

    private func installTerminationSignalHandlers() {
        for sig in [SIGTERM, SIGINT] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler { [weak self] in
                MainActor.assumeIsolated {
                    self?.restoreIfNeeded()
                }
                signal(sig, SIG_DFL)
                raise(sig)
            }
            source.resume()
            signalSources.append(source)
        }
    }

    private static func readSystemFnState() -> Bool {
        guard let value = CFPreferencesCopyAppValue(systemFnStateKey, kCFPreferencesAnyApplication) else {
            return false
        }
        if let boolValue = value as? Bool {
            return boolValue
        }
        if let number = value as? NSNumber {
            return number.boolValue
        }
        return false
    }

    private static func withHIDConnect<T>(_ body: (io_connect_t) -> T?) -> T? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOHIDSystem"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }

        var connect: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, UInt32(kIOHIDParamConnectType), &connect) == KERN_SUCCESS else {
            return nil
        }
        defer { IOServiceClose(connect) }
        return body(connect)
    }

    private static func readHIDFKeyMode() -> UInt32? {
        withHIDConnect { connect in
            var value: UInt32 = 0
            var size = IOByteCount(MemoryLayout<UInt32>.size)
            let kr = IOHIDGetParameter(connect, hidFKeyModeKey, size, &value, &size)
            return kr == KERN_SUCCESS ? value : nil
        }
    }

    private static func writeHIDFKeyMode(_ mode: UInt32) -> Bool {
        withHIDConnect { connect in
            var value = mode
            let kr = IOHIDSetParameter(connect, hidFKeyModeKey, &value, IOByteCount(MemoryLayout<UInt32>.size))
            return kr == KERN_SUCCESS
        } ?? false
    }
}
