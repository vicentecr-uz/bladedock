import AppKit
import Foundation
import IOKit
import IOKit.hidsystem

/// Switches macOS `HIDFKeyMode` to standard F1–F12 while Moonlight is focused and restores
/// the user's original mode (media/brightness keys) whenever focus leaves Moonlight or BladeDock quits.
@MainActor
final class FunctionKeyModeController {
    private static let hidFKeyModeKey = "HIDFKeyMode" as CFString
    private var savedOriginalMode: UInt32?
    nonisolated(unsafe) private var terminateObserver: NSObjectProtocol?

    init() {
        terminateObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.restoreIfNeeded()
            }
        }
    }

    deinit {
        if let observer = terminateObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    func setStandardFunctionKeysActive(_ active: Bool) {
        if active {
            activateStandardMode()
        } else {
            restoreIfNeeded()
        }
    }

    func restoreIfNeeded() {
        guard let original = savedOriginalMode else { return }
        _ = writeHIDFKeyMode(original)
        savedOriginalMode = nil
    }

    private func activateStandardMode() {
        guard savedOriginalMode == nil else { return }
        guard let current = readHIDFKeyMode() else { return }
        if current == 1 {
            // User already uses standard F1–F12 globally; nothing to override or restore.
            return
        }
        if writeHIDFKeyMode(1) {
            savedOriginalMode = current
        }
    }

    private func withHIDConnect<T>(_ body: (io_connect_t) -> T?) -> T? {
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

    private func readHIDFKeyMode() -> UInt32? {
        withHIDConnect { connect in
            var value: UInt32 = 0
            var size = IOByteCount(MemoryLayout<UInt32>.size)
            let kr = IOHIDGetParameter(connect, Self.hidFKeyModeKey, size, &value, &size)
            return kr == KERN_SUCCESS ? value : nil
        }
    }

    private func writeHIDFKeyMode(_ mode: UInt32) -> Bool {
        withHIDConnect { connect in
            var value = mode
            let kr = IOHIDSetParameter(connect, Self.hidFKeyModeKey, &value, IOByteCount(MemoryLayout<UInt32>.size))
            return kr == KERN_SUCCESS
        } ?? false
    }
}
