import AppKit

// ══════════════════════════════════════════════════════════════════════════
// Stealth Mode for EVERY window the app owns.
//
// Past Sessions, Settings, sign-in and the debug log are sheets; the profile menu, the credits box and the
// resume list are popovers; a quit question is an alert. Each one is its own NSWindow, and sharingType belongs to
// the window and starts as .readOnly (a screen share can capture it). They do NOT take the main window's setting.
// The note that used to sit in applyStealthMode said they did, from CGWindowListCopyWindowInfo, whose sharing field
// read 0 for them; the windows' own sharingType said 1 (measured inside the app, 2026-10-16). So with Stealth Mode
// ON, opening Past Sessions or the profile menu during a screen share showed them to the other side.
//
// The rule is applied to all of NSApp.windows, at every moment a window can first appear or change:
//   - just before any window is put on screen (orderWindow), which is before its first frame,
//   - on every window update, on becoming key or main, and as a sheet begins,
//   - and four times a second, for anything the above does not announce (popovers, alerts).
// ══════════════════════════════════════════════════════════════════════════
@MainActor
enum StealthWindows {
    private(set) static var enabled = true
    private static var installed = false

    /// Turn Stealth Mode on or off for every window, now and for any window that opens later.
    static func setEnabled(_ on: Bool) {
        enabled = on
        install()
        applyToAll(via: "setEnabled")
    }

    static var wanted: NSWindow.SharingType { enabled ? .none : .readOnly }

    /// Windows the guard leaves alone. Only the self-test's control probe (developer builds) is ever in it.
    static var exempt = Set<ObjectIdentifier>()

    static func apply(to window: NSWindow, via: String = "") {
        guard !exempt.contains(ObjectIdentifier(window)) else { return }
        keepPointerPlain(window)
        guard window.sharingType != wanted else { return }
        let wasShowing = window.isVisible
        window.sharingType = wanted
        if enabled, wasShowing {
            // Already on screen while a share could see it: whatever showed it did not go through orderWindow.
            dlog("STEALTH: \(type(of: window)) \(Int(window.frame.width))x\(Int(window.frame.height)) was on screen before it was hidden (caught by \(via))", tag: "STEALTH")
        }
    }

    static func applyToAll(via: String = "timer") {
        for window in NSApp.windows { apply(to: window, via: via) }
        resetPointerIfOverUs()
    }

    // THE POINTER IS IN THE SHARE. A window hidden from capture is not, but the mouse pointer is drawn on top of everything,
    // so over a Replysis text box it turned into an I-beam (a pointing hand over a link) floating over empty desktop, and
    // the interviewer could tell something was there (Windows MAC_CATCHUP 2026-12-01, found by the owner on 1.0.55). While
    // stealth is on, our windows set no pointer of their own: cursor rects off, and anything that sets one anyway (a
    // tracking area's cursorUpdate) is put back to the arrow by the four-times-a-second sweep. Stealth off gives each
    // control its own pointer again.
    private static func keepPointerPlain(_ window: NSWindow) {
        if enabled {
            if window.areCursorRectsEnabled { window.disableCursorRects() }
        } else if !window.areCursorRectsEnabled {
            window.enableCursorRects()
            window.resetCursorRects()
        }
    }

    private static func resetPointerIfOverUs() {
        guard enabled, NSCursor.current != NSCursor.arrow else { return }
        let at = NSEvent.mouseLocation
        guard NSApp.windows.contains(where: { $0.isVisible && $0.frame.contains(at) && !exempt.contains(ObjectIdentifier($0)) }) else { return }
        NSCursor.arrow.set()
    }

    private static func install() {
        guard !installed else { return }
        installed = true
        swizzleOrderWindow()
        let center = NotificationCenter.default
        let names: [Notification.Name] = [NSWindow.didUpdateNotification, NSWindow.didBecomeKeyNotification,
                                          NSWindow.didBecomeMainNotification, NSWindow.willBeginSheetNotification,
                                          NSWindow.didExposeNotification, NSWindow.didChangeScreenNotification]
        for name in names {
            center.addObserver(forName: name, object: nil, queue: .main) { note in
                MainActor.assumeIsolated {
                    guard let window = note.object as? NSWindow else { return }
                    apply(to: window, via: name.rawValue)
                    if let sheet = window.attachedSheet { apply(to: sheet, via: name.rawValue) }
                }
            }
        }
        let timer = Timer(timeInterval: 0.25, repeats: true) { _ in MainActor.assumeIsolated { applyToAll() } }
        RunLoop.main.add(timer, forMode: .common)
    }

    private static func swizzleOrderWindow() {
        let original = #selector(NSWindow.order(_:relativeTo:))
        let replacement = #selector(NSWindow.stealth_orderWindow(_:relativeTo:))
        guard let a = class_getInstanceMethod(NSWindow.self, original),
              let b = class_getInstanceMethod(NSWindow.self, replacement) else { return }
        method_exchangeImplementations(a, b)
    }
}

extension NSWindow {
    /// After the swap this IS orderWindow(_:relativeTo:): the setting goes on first, then the window is ordered by the original code
    /// (the call below reaches it because the two implementations were exchanged; orderWindow:relativeTo: is order(_:relativeTo:) in Swift).
    @objc fileprivate func stealth_orderWindow(_ place: NSWindow.OrderingMode, relativeTo other: Int) {
        if place != .out {
            MainActor.assumeIsolated { StealthWindows.apply(to: self, via: "orderWindow") }
        }
        stealth_orderWindow(place, relativeTo: other)
    }
}
