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
    private let fnKeyController = FunctionKeyModeController()
    private var config: KeymapConfig
    private var isTargetFrontmost = false
    nonisolated(unsafe) private var workspaceObserver: NSObjectProtocol?

    private(set) var previousMacApp: NSRunningApplication?
    var onHookStateChanged: (@MainActor (Bool) -> Void)?
    var onSnapOut: (@MainActor () -> Void)?
    static var isPreviewCapturing: Bool = false
    private static let directDeliveryTag: Int64 = 0x424C_4144

    var isRunning: Bool { eventTap != nil }

    init(config: KeymapConfig) {
        self.config = config
        let front = NSWorkspace.shared.frontmostApplication
        self.isTargetFrontmost = (front?.bundleIdentifier == MoonlightLauncher.bundleIdentifier)
        if let front, Self.isReturnableMacApp(front) {
            self.previousMacApp = front
        }
        installWorkspaceObserver()
        syncFunctionKeyMode()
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
        syncFunctionKeyMode()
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
        fnKeyController.restoreIfNeeded()
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        eventTap = nil
        runLoopSource = nil
    }

    /// Idempotently hides the Moonlight stream app and activates the previous macOS app (or Finder).
    /// Hiding guarantees Moonlight stops receiving pointer and keyboard events in both windowed
    /// absolute-mouse mode and borderless/fullscreen mode without risking a capture-toggle inversion.
    func releaseToMac(targetPID: pid_t? = nil) {
        engine.reset()
        isTargetFrontmost = false
        fnKeyController.restoreIfNeeded()
        onHookStateChanged?(false)

        if let moonlightApp = resolveMoonlightApp(targetPID: targetPID) {
            moonlightApp.hide()
        }

        if let previous = previousMacApp, !previous.isTerminated {
            previous.unhide()
            previous.activate()
        } else if let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first {
            finder.unhide()
            finder.activate()
        }
    }

    private func resolveMoonlightApp(targetPID: pid_t?) -> NSRunningApplication? {
        if let front = NSWorkspace.shared.frontmostApplication,
           front.bundleIdentifier == MoonlightLauncher.bundleIdentifier
        {
            return front
        }
        if let targetPID, let app = NSRunningApplication(processIdentifier: targetPID), !app.isTerminated {
            return app
        }
        return NSRunningApplication.runningApplications(withBundleIdentifier: MoonlightLauncher.bundleIdentifier).first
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
                self.syncFunctionKeyMode()
                self.onHookStateChanged?(nowFrontmost)
            }
        }
    }

    private func syncFunctionKeyMode() {
        fnKeyController.setStandardFunctionKeysActive(
            isTargetFrontmost && config.useStandardFunctionKeys
        )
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

        if event.getIntegerValueField(.eventSourceUserData) == Self.directDeliveryTag {
            return true
        }

        // Validate current focus synchronously so keys arriving mid-app-switch never leak a rewrite.
        let frontBundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let currentlyFrontmost = (frontBundleID == MoonlightLauncher.bundleIdentifier)
        if isTargetFrontmost != currentlyFrontmost {
            if !currentlyFrontmost {
                engine.reset()
            }
            isTargetFrontmost = currentlyFrontmost
            syncFunctionKeyMode()
            onHookStateChanged?(currentlyFrontmost)
        }

        // Allow BladeDock's own Key Preview box to observe Logi Options+ synthetic keyDown(0xFFFF)
        // mouse modifier presses before macOS drops them between session and annotated taps.
        if !currentlyFrontmost {
            if Self.isPreviewCapturing,
               frontBundleID == Bundle.main.bundleIdentifier,
               type == .keyDown,
               UInt16(event.getIntegerValueField(.keyboardEventKeycode)) == MacKeyCode.invalidSynthetic
            {
                let remappedFlags = RawModifierFlags.remap(event.flags.rawValue, profile: .passthrough)
                if let synthetic = makeSyntheticFlagsChanged(
                    keyCode: 0,
                    rawFlags: remappedFlags,
                    targetPID: event.getIntegerValueField(.eventTargetUnixProcessID)
                ) {
                    synthetic.tapPostEvent(proxy)
                    return false
                }
            }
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
        // Read physical HID modifier state for normal keyDown/keyUp so an earlier rewritten flagsChanged
        // (e.g. Option -> Command in Razer Physical) never prevents Snap-Out (⌃⌥Esc) from matching.
        // Synthetic modifier presses (flagsChanged and Logi Options+ keyDown 0xFFFF) carry their flags on the event.
        let sourceFlags = (kind == .flagsChanged || keyCode == MacKeyCode.invalidSynthetic)
            ? event.flags
            : CGEventSource.flagsState(.hidSystemState)
        let modifiers = Self.modifierMask(from: sourceFlags)
        let action = engine.process(
            KeyEventInput(kind: kind, keyCode: keyCode, modifiers: modifiers),
            config: config
        )

        switch action {
        case .passThrough:
            if kind == .flagsChanged && RawModifierFlags.hasMissingSideBits(sourceFlags.rawValue) {
                event.flags = CGEventFlags(
                    rawValue: RawModifierFlags.remap(sourceFlags.rawValue, profile: .passthrough)
                )
            }
            if config.enabled,
               (kind == .keyDown || kind == .keyUp),
               !modifiers.isEmpty,
               deliverDirectlyToMoonlight(event)
            {
                return false
            }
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
            // Synthetic mouse-button flagsChanged (keyCode 0) stays passthrough so mouse Shift/Ctrl
            // buttons are not remapped by the physical keyboard profile.
            let isSyntheticMouseFlags = (kind == .flagsChanged && keyCode == 0)
            let activeProfile: KeymapProfile = (config.enabled && !isSyntheticMouseFlags) ? config.profile : .passthrough
            event.flags = CGEventFlags(
                rawValue: RawModifierFlags.remap(sourceFlags.rawValue, profile: activeProfile)
            )
            if (kind == .keyDown || kind == .keyUp), deliverDirectlyToMoonlight(event) {
                return false
            }
            return true
        case let .rewriteAsFlagsChanged(newKeyCode, _):
            // Synthetic mouse-button presses (Logi Options+ keyDown 0xFFFF) stay passthrough so
            // Shift/Ctrl side buttons keep their direct Windows modifier meaning across all profiles.
            let remappedFlags = RawModifierFlags.remap(sourceFlags.rawValue, profile: .passthrough)
            if let synthetic = makeSyntheticFlagsChanged(
                keyCode: newKeyCode,
                rawFlags: remappedFlags,
                targetPID: event.getIntegerValueField(.eventTargetUnixProcessID)
            ) {
                synthetic.tapPostEvent(proxy)
                return false
            }
            return false
        }
    }

    /// Delivers a keyDown/keyUp directly to Moonlight's PID so downstream macOS session event taps
    /// cannot hijack chords (e.g. ⌥Tab in any profile) before Moonlight receives them.
    private func deliverDirectlyToMoonlight(_ event: CGEvent) -> Bool {
        guard let moonlightPID = resolveMoonlightApp(
            targetPID: pid_t(event.getIntegerValueField(.eventTargetUnixProcessID))
        )?.processIdentifier else {
            return false
        }
        event.setIntegerValueField(.eventSourceUserData, value: Self.directDeliveryTag)
        event.postToPid(moonlightPID)
        return true
    }

    private func makeSyntheticFlagsChanged(
        keyCode: UInt16,
        rawFlags: UInt64,
        targetPID: Int64
    ) -> CGEvent? {
        guard let synthetic = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: true) else {
            return nil
        }
        synthetic.type = .flagsChanged
        synthetic.flags = CGEventFlags(rawValue: rawFlags)
        if targetPID > 0 {
            synthetic.setIntegerValueField(.eventTargetUnixProcessID, value: targetPID)
        }
        return synthetic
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
