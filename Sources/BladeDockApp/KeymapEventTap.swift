import AppKit
import ApplicationServices
import BladeDockCore
@preconcurrency import CoreGraphics
import Foundation

@MainActor
final class KeymapEventTap {
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var engine = KeymapEngine()
    private var config: KeymapConfig
    private var isTargetFrontmost = false
    nonisolated(unsafe) private var workspaceObserver: NSObjectProtocol?

    private(set) var previousMacApp: NSRunningApplication?
    var onHookStateChanged: (@MainActor (Bool) -> Void)?
    var onSnapOut: (@MainActor () -> Void)?

    var isRunning: Bool { eventTap != nil }

    init(config: KeymapConfig) {
        self.config = config
        let front = NSWorkspace.shared.frontmostApplication
        self.isTargetFrontmost = (front?.bundleIdentifier == MoonlightLauncher.bundleIdentifier)
        if let front, Self.isReturnableMacApp(front) {
            self.previousMacApp = front
        }
        installWorkspaceObserver()
    }

    deinit {
        if let observer = workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
    }

    static func hasAccessibilityPermission(prompt: Bool = false) -> Bool {
        let options = ["AXTrustedCheckOptionPrompt": prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    func updateConfig(_ newConfig: KeymapConfig) {
        self.config = newConfig
        if !newConfig.enabled {
            engine.reset()
        }
    }

    @discardableResult
    func start() -> Bool {
        guard eventTap == nil else { return true }
        guard Self.hasAccessibilityPermission(prompt: false) else { return false }

        let mask: CGEventMask =
            (1 << CGEventType.keyDown.rawValue)
            | (1 << CGEventType.keyUp.rawValue)
            | (1 << CGEventType.flagsChanged.rawValue)

        let userInfo = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { proxy, type, event, refcon in
                guard let refcon else {
                    return Unmanaged.passUnretained(event)
                }
                let instance = Unmanaged<KeymapEventTap>.fromOpaque(refcon).takeUnretainedValue()
                let keepEvent = MainActor.assumeIsolated {
                    instance.handle(proxy: proxy, type: type, event: event)
                }
                return keepEvent ? Unmanaged.passUnretained(event) : nil
            },
            userInfo: userInfo
        ) else {
            return false
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        self.eventTap = tap
        self.runLoopSource = source
        return true
    }

    func stop() {
        engine.reset()
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        eventTap = nil
        runLoopSource = nil
    }

    /// Sends the full SDL-compatible modifier + Z ungrab sequence directly to the focused Moonlight
    /// process, waits briefly for SDL to consume it, then switches focus back to the previous Mac app.
    func releaseToMac(targetPID: pid_t? = nil) {
        engine.reset()

        let frontApp = NSWorkspace.shared.frontmostApplication
        let moonlightPID: pid_t?
        if let frontApp, frontApp.bundleIdentifier == MoonlightLauncher.bundleIdentifier {
            moonlightPID = frontApp.processIdentifier
        } else if let targetPID,
                  let running = NSRunningApplication(processIdentifier: targetPID),
                  running.isActive
        {
            moonlightPID = targetPID
        } else {
            moonlightPID = nil
        }

        if let pid = moonlightPID, let source = CGEventSource(stateID: .hidSystemState) {
            // known limit: Moonlight has no IPC ungrab command; Ctrl+Option+Shift+Z is its documented ungrab chord.
            for step in MoonlightUngrabSequence.steps {
                guard let event = CGEvent(
                    keyboardEventSource: source,
                    virtualKey: step.keyCode,
                    keyDown: step.kind == .keyDown
                ) else { continue }

                if step.kind == .flagsChanged {
                    event.type = .flagsChanged
                }
                event.flags = CGEventFlags(rawValue: step.rawFlags)
                event.postToPid(pid)
            }
        }

        let returnTarget = previousMacApp
        let delayMs: UInt64 = moonlightPID != nil ? 60 : 0

        Task { @MainActor [weak self] in
            if delayMs > 0 {
                try? await Task.sleep(for: .milliseconds(delayMs))
            }
            guard let self else { return }
            self.isTargetFrontmost = false
            self.onHookStateChanged?(false)

            if let previous = returnTarget, !previous.isTerminated {
                previous.activate()
            } else if let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first {
                finder.activate()
            }
        }
    }

    private func installWorkspaceObserver() {
        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            Task { @MainActor [weak self] in
                guard let self else { return }
                let nowFrontmost = (app?.bundleIdentifier == MoonlightLauncher.bundleIdentifier)
                if let app, Self.isReturnableMacApp(app) {
                    self.previousMacApp = app
                }
                if self.isTargetFrontmost && !nowFrontmost {
                    self.engine.reset()
                }
                self.isTargetFrontmost = nowFrontmost
                self.onHookStateChanged?(nowFrontmost)
            }
        }
    }

    private static func isReturnableMacApp(_ app: NSRunningApplication) -> Bool {
        guard let id = app.bundleIdentifier else { return false }
        return id != MoonlightLauncher.bundleIdentifier && id != Bundle.main.bundleIdentifier
    }

    /// Returns true to pass the (possibly modified) event through, false to suppress it.
    private func handle(
        proxy: CGEventTapProxy,
        type: CGEventType,
        event: CGEvent
    ) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return true
        }

        // Validate current focus synchronously so keys arriving mid-app-switch never leak a rewrite.
        let currentlyFrontmost =
            NSWorkspace.shared.frontmostApplication?.bundleIdentifier == MoonlightLauncher.bundleIdentifier
        if isTargetFrontmost != currentlyFrontmost {
            if !currentlyFrontmost {
                engine.reset()
            }
            isTargetFrontmost = currentlyFrontmost
            onHookStateChanged?(currentlyFrontmost)
        }

        guard currentlyFrontmost else {
            return true
        }

        let kind: KeyEventKind
        switch type {
        case .keyDown: kind = .keyDown
        case .keyUp: kind = .keyUp
        case .flagsChanged: kind = .flagsChanged
        default: return true
        }

        let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        let modifiers = Self.modifierMask(from: event.flags)
        let action = engine.process(
            KeyEventInput(kind: kind, keyCode: keyCode, modifiers: modifiers),
            config: config
        )

        switch action {
        case .passThrough:
            return true
        case .suppress:
            return false
        case .snapOut:
            let callback = onSnapOut
            Task { @MainActor in
                callback?()
            }
            return false
        case let .rewrite(newKeyCode, _):
            event.setIntegerValueField(.keyboardEventKeycode, value: Int64(newKeyCode))
            event.flags = CGEventFlags(
                rawValue: RawModifierFlags.remap(event.flags.rawValue, profile: config.profile)
            )
            return true
        }
    }

    static func modifierMask(from flags: CGEventFlags) -> ModifierMask {
        var mask: ModifierMask = []
        if flags.contains(.maskCommand) { mask.insert(.command) }
        if flags.contains(.maskAlternate) { mask.insert(.option) }
        if flags.contains(.maskControl) { mask.insert(.control) }
        if flags.contains(.maskShift) { mask.insert(.shift) }
        if flags.contains(.maskAlphaShift) { mask.insert(.capsLock) }
        if flags.contains(.maskSecondaryFn) { mask.insert(.function) }
        return mask
    }
}
