//
//  HotkeyManager.swift
//  AltTab — Windows-style Window Switcher for macOS
//
//  Global hotkey detection via a CGEvent tap installed at the session level.
//  Event decoding lives here; the switcher session state lives in
//  SwitcherStateMachine (pure and unit-tested). The CGEvent callback is a C
//  function pointer bridged to Swift via Unmanaged<HotkeyManager>. Only
//  keyDown events are swallowed; flagsChanged is always passed through to
//  avoid breaking system modifier state. Includes retry logic with
//  exponential backoff for event tap creation, handling the case where the
//  Accessibility subsystem isn't ready at login time.
//
//  Author:  Sergio Farfan <sergio.farfan@gmail.com>
//  Version: 1.2.0
//  Date:    2026-07-01
//  License: MIT
//

import Cocoa
import Carbon.HIToolbox

// MARK: - Delegate Protocol

protocol HotkeyDelegate: AnyObject {
    /// `reverse` is true when the session opened with Shift held —
    /// the initial selection anchors at the list tail instead of slot 1.
    func hotkeyDidActivate(reverse: Bool)
    func hotkeyDidCycleNext()
    func hotkeyDidCyclePrevious()
    func hotkeyDidConfirm()
    func hotkeyDidCancel()
}

// MARK: - HotkeyManager

final class HotkeyManager {

    /// UserDefaults key for the trigger: absent/"option" or "command".
    static let shortcutDefaultsKey = "SwitcherShortcut"

    static func storedShortcut() -> SwitcherShortcut {
        SwitcherShortcut.resolve(UserDefaults.standard.string(forKey: shortcutDefaultsKey))
    }

    weak var delegate: HotkeyDelegate?

    private var stateMachine = SwitcherStateMachine(shortcut: HotkeyManager.storedShortcut())
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var reEnableTimer: Timer?

    // MARK: - Lifecycle

    /// Maximum number of retries for event tap creation at startup.
    private static let maxTapRetries = 10
    /// Delay between retries, in seconds (doubles each attempt, capped at 4s).
    private static let baseTapRetryInterval: TimeInterval = 0.5
    private var tapRetryCount = 0

    func start() {
        if !installEventTap() {
            scheduleRetry()
        }
        startReEnablePolling()
    }

    /// Retry event tap creation with exponential back-off.
    /// At login the accessibility subsystem may not be ready yet.
    private func scheduleRetry() {
        guard tapRetryCount < Self.maxTapRetries else {
            NSLog("AltTab: Gave up creating event tap after \(Self.maxTapRetries) retries.")
            return
        }
        let delay = min(Self.baseTapRetryInterval * pow(2.0, Double(tapRetryCount)), 4.0)
        tapRetryCount += 1
        NSLog("AltTab: Will retry event tap in %.1fs (attempt %d/%d)", delay, tapRetryCount, Self.maxTapRetries)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self = self, self.eventTap == nil else { return }
            if self.installEventTap() {
                NSLog("AltTab: Event tap created on retry %d", self.tapRetryCount)
            } else {
                self.scheduleRetry()
            }
        }
    }

    func stop() {
        reEnableTimer?.invalidate()
        reEnableTimer = nil
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            if let source = runLoopSource {
                CFRunLoopRemoveSource(CFRunLoopGetCurrent(), source, .commonModes)
            }
            eventTap = nil
            runLoopSource = nil
        }
    }

    /// Ends the current switcher session without dispatching an action — used
    /// when the app confirmed a selection through another path (thumbnail click)
    /// or found nothing to show. Main thread only, the same thread the tap
    /// callbacks run on.
    func cancelSession() {
        stateMachine.cancelSession()
    }

    /// Applies a new trigger without reinstalling the tap. Main thread only.
    func setShortcut(_ shortcut: SwitcherShortcut) {
        dispatch(stateMachine.setShortcut(shortcut))
    }

    // MARK: - Event Tap

    @discardableResult
    private func installEventTap() -> Bool {
        let mask: CGEventMask = (1 << CGEventType.flagsChanged.rawValue) |
                                (1 << CGEventType.keyDown.rawValue)

        let userInfo = Unmanaged.passUnretained(self).toOpaque()

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: hotkeyEventCallback,
            userInfo: userInfo
        ) else {
            NSLog("AltTab: Failed to create event tap. Is Accessibility enabled?")
            return false
        }

        eventTap = tap
        runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetCurrent(), runLoopSource, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    /// The system can disable our tap if the callback takes too long. Poll to re-enable.
    /// If the tap was disabled while the switcher was active, we missed the modifier release —
    /// force-cancel to prevent the panel from sticking.
    private func startReEnablePolling() {
        reEnableTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            guard let self = self else { return }

            // If the tap was never created (e.g. permissions weren't ready at launch),
            // keep trying — accessibility may have been granted in the meantime.
            guard let tap = self.eventTap else {
                if AXIsProcessTrusted() {
                    NSLog("AltTab: Accessibility now trusted, retrying event tap creation.")
                    self.installEventTap()
                }
                return
            }

            if !CGEvent.tapIsEnabled(tap: tap) {
                NSLog("AltTab: Event tap was disabled by system, re-enabling.")
                CGEvent.tapEnable(tap: tap, enable: true)
                // If we were active, we missed the modifier release — force cancel
                self.dispatch(self.stateMachine.handleTapDisabled())
            }
        }
        reEnableTimer?.tolerance = 0.5 // let the kernel coalesce watchdog wakeups
    }

    // MARK: - Event Handling

    fileprivate func handleEvent(_ proxy: CGEventTapProxy, type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        // If tap is disabled, re-enable and force-cancel any active switcher
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            dispatch(stateMachine.handleTapDisabled())
            return Unmanaged.passUnretained(event)
        }

        switch type {
        case .flagsChanged:
            // NEVER swallow flagsChanged — always pass through
            dispatch(stateMachine.handleFlagsChanged(flags: event.flags))
            return Unmanaged.passUnretained(event)

        case .keyDown:
            let (action, swallow) = stateMachine.handleKeyDown(
                keyCode: Int(event.getIntegerValueField(.keyboardEventKeycode)),
                flags: event.flags
            )
            dispatch(action)
            return swallow ? nil : Unmanaged.passUnretained(event)

        default:
            return Unmanaged.passUnretained(event)
        }
    }

    /// Dispatches a state-machine action to the delegate on the main queue.
    private func dispatch(_ action: SwitcherAction) {
        guard action != .none else { return }
        DispatchQueue.main.async { [weak self] in
            guard let delegate = self?.delegate else { return }
            switch action {
            case .activate: delegate.hotkeyDidActivate(reverse: false)
            case .activateBackward: delegate.hotkeyDidActivate(reverse: true)
            case .cycleNext: delegate.hotkeyDidCycleNext()
            case .cyclePrevious: delegate.hotkeyDidCyclePrevious()
            case .confirm: delegate.hotkeyDidConfirm()
            case .cancel: delegate.hotkeyDidCancel()
            case .none: break
            }
        }
    }
}

// MARK: - C Callback Bridge

private func hotkeyEventCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let userInfo = userInfo else {
        return Unmanaged.passUnretained(event)
    }
    let manager = Unmanaged<HotkeyManager>.fromOpaque(userInfo).takeUnretainedValue()
    return manager.handleEvent(proxy, type: type, event: event)
}
