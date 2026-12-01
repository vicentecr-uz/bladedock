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

    /// Synthesizes Moonlight's built-in ungrab shortcut (Ctrl+Option+Shift+Z) if Moonlight is frontmost,
    /// then switches focus back to the previous macOS app.
    func releaseToMac() {
        engine.reset()

        if isTargetFrontmost {
            // known limit: Moonlight has no IPC ungrab command; Ctrl+Option+Shift+Z is its documented ungrab chord.
            let ungrabFlags: CGEventFlags = [.maskControl, .maskAlternate, .maskShift]
            if let source = CGEventSource(stateID: .hidSystemState),
               let down = CGEvent(keyboardEventSource: source, virtualKey: MacKeyCode.z, keyDown: true),
               let up = CGEvent(keyboardEventSource: source, virtualKey: MacKeyCode.z, keyDown: false)
            {
                down.flags = ungrabFlags
                up.flags = ungrabFlags
                down.post(tap: .cgAnnotatedSessionEventTap)
                up.post(tap: .cgAnnotatedSessionEventTap)
            }
        }

        isTargetFrontmost = false
        onHookStateChanged?(false)

        if let previous = previousMacApp, !previous.isTerminated {
            previous.activate()
        } else if let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first {
            finder.activate()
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

        guard isTargetFrontmost else {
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
        case let .rewrite(newKeyCode, newModifiers):
            event.setIntegerValueField(.keyboardEventKeycode, value: Int64(newKeyCode))
            event.flags = Self.applying(newModifiers, onto: event.flags)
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

    static func applying(_ mask: ModifierMask, onto existing: CGEventFlags) -> CGEventFlags {
        var updated = existing
        updated.remove([.maskCommand, .maskAlternate, .maskControl, .maskShift, .maskAlphaShift, .maskSecondaryFn])
        if mask.contains(.command) { updated.insert(.maskCommand) }
        if mask.contains(.option) { updated.insert(.maskAlternate) }
        if mask.contains(.control) { updated.insert(.maskControl) }
        if mask.contains(.shift) { updated.insert(.maskShift) }
        if mask.contains(.capsLock) { updated.insert(.maskAlphaShift) }
        if mask.contains(.function) { updated.insert(.maskSecondaryFn) }
        return updated
    }
}
