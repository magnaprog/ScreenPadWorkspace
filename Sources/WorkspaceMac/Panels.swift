import AppKit
import FanControls
import SwiftUI
import WorkspaceBridge
import WorkspaceCore

class UtilityPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init<Content: View>(frame: CGRect, interactive: Bool, view: Content) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isRestorable = false
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        isMovable = false
        // Setting this to false would also catch clicks on the clear area around the bar.
        if !interactive { ignoresMouseEvents = true }
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        animationBehavior = .none
        contentView = FirstClickView(rootView: view)
        setFrame(frame, display: true)
    }

    override func orderFrontRegardless() {
        super.orderFrontRegardless()
        SPPinWindow(UInt32(clamping: windowNumber))
    }

    var used: ((NSEvent.EventType) -> Void)?
    private static let uses: Set<NSEvent.EventType> = [
        .mouseEntered, .mouseMoved, .leftMouseDown, .leftMouseDragged, .leftMouseUp, .scrollWheel,
    ]

    override func sendEvent(_ event: NSEvent) {
        if Self.uses.contains(event.type) { used?(event.type) }
        if !scrolls(event) { super.sendEvent(event) }
    }

    private var drag: (start: CGPoint, last: CGPoint, list: NSScrollView)?
    private var scrolling = false

    /// AppKit scrolls with two fingers or a wheel. Let one finger on the touchscreen drag a list that overflows.
    private func scrolls(_ event: NSEvent) -> Bool {
        let point = event.locationInWindow
        switch event.type {
        case .leftMouseDown:
            scrolling = false
            drag = contentView?.scrollView(at: point).map { (point, point, $0) }
        case .leftMouseDragged:
            guard let drag else { break }
            if !scrolling, hypot(point.x - drag.start.x, point.y - drag.start.y) > 10 {
                scrolling = true
                // Release outside the window so the button under the finger does not fire.
                if let release = NSEvent.mouseEvent(
                    with: .leftMouseUp, location: CGPoint(x: -9_999, y: -9_999), modifierFlags: [],
                    timestamp: event.timestamp, windowNumber: windowNumber, context: nil,
                    eventNumber: event.eventNumber, clickCount: 0, pressure: 0)
                {
                    super.sendEvent(release)
                }
            }
            guard scrolling, let content = drag.list.documentView else { break }
            let clip = drag.list.contentView
            let up = content.isFlipped ? 1.0 : -1.0
            var bounds = clip.bounds
            bounds.origin.x += drag.last.x - point.x
            bounds.origin.y += (point.y - drag.last.y) * up
            clip.scroll(to: clip.constrainBoundsRect(bounds).origin)
            drag.list.reflectScrolledClipView(clip)
            self.drag?.last = point
        case .leftMouseUp:
            drag = nil
            defer { scrolling = false }
            return scrolling
        default: break
        }
        return scrolling && event.type == .leftMouseDragged
    }
}

/// macOS 26 draws glass flat in windows without the focus, and this one never takes it. The window of macOS's own bar also
/// claims to look active. If macOS stops asking, the bar only loses its shine.
final class KeyPanel: UtilityPanel {
    @objc(_hasActiveAppearanceIgnoringKeyFocus) func hasActiveLook() -> Bool { true }

    /// Nobody can see this, but at 0 the glass would stop following the colors behind it.
    static let hidden = 0.004

    func fade(to alpha: Double, during seconds: Double = 0) {
        NSAnimationContext.runAnimationGroup {
            $0.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : seconds
            animator().alphaValue = alpha
        }
        // The animator applies even an instant change later, after what else happens in this turn.
        if seconds == 0 { alphaValue = alpha }
    }
}

extension NSView {
    /// The scroll view under a window point whose content does not fit.
    fileprivate func scrollView(at point: CGPoint) -> NSScrollView? {
        for view in subviews.reversed() where !view.isHidden {
            if let found = view.scrollView(at: point) { return found }
        }
        guard let list = self as? NSScrollView, let size = list.documentView?.frame.size,
            size.width > list.contentSize.width + 1 || size.height > list.contentSize.height + 1,
            convert(bounds, to: nil).contains(point)
        else { return nil }
        return list
    }
}

private final class FirstClickView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
extension Coordinator {
    func positionRail() {
        railSlot = nil
        var frame: CGRect?
        if port.mode != .hidden, let pair = try? port.context().pair, !port.covered(pair.lower) {
            frame = tucked ? RailMode.tab(on: pair, at: port.edge) : port.mode.frame(on: pair, at: port.edge)
        }
        placeTouchBar(visible: frame != nil && !tucked)
        defer { placeLedge() }
        // A bar built anew on every change of desktop flashes.
        if let rail, rail.frame == frame { return }
        rail?.orderOut(nil)
        // SwiftUI may update it once more, and it would take the Touch Bar back.
        rail?.contentView = nil
        rail = nil
        guard let frame else { return }
        let panel =
            tucked
            ? UtilityPanel(frame: frame, interactive: true, view: BarTab(vertical: port.edge.vertical))
            : UtilityPanel(frame: frame, interactive: true, view: Rail(model: self))
        panel.title = "ScreenPad bar"
        panel.hasShadow = port.mode == .expanded && !tucked
        panel.acceptsMouseMovedEvents = true
        panel.used = { [weak self] in self?.railUsed($0) }
        panel.orderFrontRegardless()
        rail = panel
        if !tucked { wakeRail() }
    }

    /// Redraw the bar after its size or edge changes and move windows and Reader out of its way.
    func changeRail(_ message: String?, refitAfter delay: Double = 0) {
        positionRail()
        do {
            try reader.updateToolbar()
            if let message { report(message) }
        } catch {
            report(
                "Reader closed because the new window positions could not be verified. Check the displays before reopening.",
                banner: true)
        }
        refit(after: delay)
    }

    /// Fit the tiled windows of this desktop to the free area of the ScreenPad. The others follow once they are shown.
    /// The Dock needs a moment to settle, and a busy app one to answer.
    func refit(after delay: Double = 0, tries: Int = 8) {
        refitJob?.cancel()
        guard delay == 0, !groupActive else {
            let job = DispatchWorkItem { [weak self] in self?.refit(tries: tries) }
            refitJob = job
            DispatchQueue.main.asyncAfter(deadline: .now() + max(delay, 0.6), execute: job)
            return
        }
        guard let pair = try? port.context().pair else { return }
        let desktop = port.desktop(on: pair.lower).id
        let area = pair.work(.lower)
        let old = fitted[desktop] ?? fitted[0] ?? area
        do {
            if area != old, try workspace.perform(.refit(from: old)).skipped[.unreadable] != nil, tries > 1 {
                return refit(after: 0.6, tries: tries - 1)
            }
        } catch WorkspaceFailure.timeout where tries > 1 {
            return refit(after: 0.6, tries: tries - 1)
        } catch {
            report("Windows on the ScreenPad kept their size. " + ((error as? WorkspaceFailure)?.guidance ?? ""))
        }
        fitted[desktop] = area
    }

    func showControls(_ section: SectionName) {
        guard port.consoleActive else { return }
        windowRecovery.cancel()
        recoveryMenu.clear()
        seeking = nil
        if section == .navigator { updateNavigator() }
        if section == .keys { loadApplications() }
        sectionName = section
        if controls == nil {
            let rect = NSRect(x: 0, y: 0, width: 860, height: 640)
            let window = NSWindow(
                contentRect: rect, styleMask: [.titled, .closable, .resizable],
                backing: .buffered, defer: false)
            window.title = "ScreenPad Workspace"
            window.minSize = NSSize(width: 850, height: 330)
            window.isReleasedWhenClosed = false
            window.tabbingMode = .disallowed
            window.isRestorable = false
            window.delegate = self
            window.contentView = NSHostingView(rootView: Controls(model: self))
            window.collectionBehavior = [.moveToActiveSpace]
            controls = window
        }
        positionControls()
        NSApp.activate(ignoringOtherApps: true)
        controls?.makeKeyAndOrderFront(nil)
    }

    func positionControls() {
        guard let window = controls, let primary = NSScreen.screens.first else { return }
        let fallback = primary.visibleFrame
        let visible = (try? port.context().pair.upper.visible).map(Screens.appKit) ?? fallback
        let w = min(visible.width - 16, max(850, window.frame.width))
        let h = min(visible.height - 16, max(510, window.frame.height))
        window.setFrame(NSRect(x: visible.midX - w / 2, y: visible.midY - h / 2, width: w, height: h), display: true)
    }

    func beginPairing() {
        guard port.consoleActive else { return }
        dismissMarkers()
        do {
            let candidate = try PairingProposal(Screens.inventory())
            for display in candidate.inventory {
                let area = Screens.appKit(display.visible)
                let label = display.primary ? "A    Main screen" : "B    ScreenPad"
                let rect = NSRect(x: area.midX - 148, y: area.maxY - 90, width: 296, height: 70)
                let marker = UtilityPanel(
                    frame: rect, interactive: false,
                    view:
                        Text(label).font(.title2.bold()).foregroundColor(.white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color.accentColor).cornerRadius(16))
                marker.orderFrontRegardless()
                markers.append(marker)
            }
            proposal = candidate
            report("Look at the letters on both screens, then confirm them here.")
        } catch { fail(error) }
    }

    func confirmPairing() {
        guard port.consoleActive, let proposal else { return }
        do {
            var answers = Set<Panel>()
            if upperConfirmed { answers.insert(.upper) }
            if lowerConfirmed { answers.insert(.lower) }
            let binding = try proposal.confirm(markers: answers, current: Screens.inventory())
            let record = try JSONEncoder().encode(binding)
            UserDefaults.standard.set(record, forKey: Keys.pair)
            port.binding = binding
            resetContext()
            report("Both internal displays are paired.")
        } catch {
            dismissMarkers()
            fail(error)
        }
    }

    func dismissMarkers() {
        for marker in markers { marker.orderOut(nil) }
        markers.removeAll()
        proposal = nil
        upperConfirmed = false
        lowerConfirmed = false
    }

    func forgetPair() {
        guard port.consoleActive else { return }
        UserDefaults.standard.removeObject(forKey: Keys.pair)
        port.binding = nil
        resetContext()
        report("Pairing cleared. No display or power command was sent.")
    }
}

@MainActor
extension Coordinator {
    func showKey(_ key: Int32, _ panel: SPPanel) {
        switch Int(key) {
        case Int(SPKeyFan):
            guard let mode = FanMode(panel) else { return }
            overlay(.fan(mode))
        case Int(SPKeyScreenPad):
            overlay(.screenPad(on: panel.level >= 0))
            followOLED()
        default: break
        }
    }

    /// The invisible key bar in its place. It stays there, so that its glass is drawn before the first key.
    @discardableResult
    func readyKeys() -> KeyPanel? {
        // The first screen holds the menu bar. The ScreenPad may have just gone dark.
        guard let screen = NSScreen.screens.first else { return nil }
        let frame = KeyOverlay.frame(on: screen)
        let panel = keyPanel ?? KeyPanel(frame: frame, interactive: false, view: KeyOverlay(state: keyState))
        if keyPanel == nil {
            panel.hasShadow = false
            panel.alphaValue = KeyPanel.hidden
            keyPanel = panel
            // Loading it takes too long once a key is pressed.
            if KeyOverlay.bar { _ = SystemBar.manager }
        }
        panel.setFrame(frame, display: true)
        panel.orderFrontRegardless()
        return panel
    }

    /// macOS shows its own bar in the same place. That one waits off the screen while ours is up, so either can take over at once,
    /// and the motion goes on.
    func overlay(_ glyph: KeyGlyph) {
        guard port.consoleActive, let panel = readyKeys() else { return }
        keyState.glyph = glyph
        NSAccessibility.post(element: panel, notification: .announcementRequested,
            userInfo: [.announcement: glyph.label, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
        guard KeyOverlay.bar else {
            panel.level = .statusBar
            draw(panel)
            panel.fade(to: 1)
            return after(Self.keyTime) { panel.fade(to: KeyPanel.hidden, during: 0.3) }
        }
        panel.level = SystemBar.above
        let now = Date(), up = SystemBar.isUp
        // Not every bar comes from a key we saw.
        if up, keyState.motion.away(at: now) > 0.99 { keyState.motion.isUp(at: now) }
        keyState.motion.show(at: now, for: Self.keyTime)
        keyState.shows = true
        keyYields = nil
        keyEnd = now + Self.keyTime
        draw(panel)
        if up {
            SystemBar.move(aside: true)
            SystemBar.waitUntilAside()
        }
        panel.fade(to: 1)
        watchBar()
        // It has left by then.
        after(Self.keyTime + 0.6) { [weak self] in
            self?.hideKeys()
            // A key of macOS may still wait for its bar.
            if self?.keyYields == nil { self?.keyWatch?.invalidate() }
        }
    }

    /// How long a key bar stays, in seconds.
    private static let keyTime = 1.2

    private func after(_ seconds: Double, _ action: @escaping () -> Void) {
        keyFade?.cancel()
        let item = DispatchWorkItem(block: action)
        keyFade = item
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: item)
    }

    /// Before anyone sees it.
    private func draw(_ panel: KeyPanel) {
        panel.contentView?.layoutSubtreeIfNeeded()
        panel.displayIfNeeded()
        CATransaction.flush()
    }

    private func hideKeys() {
        keyPanel?.fade(to: KeyPanel.hidden)
        keyState.shows = false
    }

    /// A key of macOS was pressed. Its bar stays for 4 seconds, or for 1 after the key is let go.
    func systemKey(down: Bool) {
        let now = Date()
        if down {
            keyYields = now
            SystemBar.stopMoving()
        } else {
            keyLetGo = now
        }
        // Letting go of it after our key changes nothing.
        guard keyYields != nil, KeyOverlay.bar else { return }
        keyState.motion.show(at: now, for: down ? 4 : 1, after: 0.035)
        if down { watchBar() }
    }

    private func watchBar() {
        keyWatch?.invalidate()
        keyWatch = Timer.scheduledTimer(withTimeInterval: 0.004, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.meetBar() }
        }
    }

    /// The last key decides which bar is seen.
    private func meetBar() {
        let now = Date()
        if let asked = keyYields {
            // macOS does not move its bar for a key it already shows.
            if now > asked + 0.03 { SystemBar.move(aside: false) }
            if now > asked + 1 { keyWatch?.invalidate() }
            guard SystemBar.isUp else { return }
            keyWatch?.invalidate()
            keyFade?.cancel()
            return hideKeys()
        }
        // Letting go of a key brings macOS's bar back within some 30 ms. Asking ahead sends it away before it is drawn.
        if now < keyLetGo + 0.1 { SystemBar.keepAside() }
        if SystemBar.isUp {
            SystemBar.move(aside: true)
        } else if SystemBar.isGone, now > keyAsked + 0.3, now < keyEnd - 0.1 {
            // It starts clear, and is away before it can be seen.
            keyAsked = now
            SystemBar.show(for: keyEnd.timeIntervalSince(now))
        }
    }
}

/// Control Center's bar for volume and brightness on macOS 26.
@MainActor
enum SystemBar {
    /// The window of the bar, which Control Center keeps. It is the only one this high (level 2005 on macOS 26).
    private static var window: CGWindowID = 0
    /// Far above every screen.
    private static let away = -20_000.0
    /// The middle of its place.
    private static var home = 0.0

    /// Where the bar is, also after it was moved aside. Nil once it has left the screen by itself.
    private static var place: CGRect? {
        var number = UnsafeRawPointer(bitPattern: UInt(window))
        let known = CGWindowListCreateDescriptionFromArray(CFArrayCreate(nil, &number, 1, nil)) as? [[CFString: Any]]
        guard let bar = known?.first ?? windows({ $0 > 1000 }).first else { return nil }
        window = bar[kCGWindowNumber] as? CGWindowID ?? 0
        return bar[kCGWindowIsOnscreen] as? Bool == true ? frame(bar) : nil
    }

    static var isUp: Bool { place.map { $0.minY > away / 2 } ?? false }
    static var isGone: Bool { place == nil }

    static let manager: NSObject? = {
        dlopen("/System/Library/PrivateFrameworks/OSD.framework/OSD", RTLD_LAZY)
        let shared = NSSelectorFromString("sharedManager")
        guard let type = NSClassFromString("OSDManager") as? NSObject.Type, type.responds(to: shared) else { return nil }
        return type.perform(shared)?.takeUnretainedValue() as? NSObject
    }()

    /// Asks macOS for its volume bar, which only shows the volume. Without Accessibility access it could not be moved aside.
    static func show(for seconds: Double) {
        let name = NSSelectorFromString("showImage:onDisplayID:priority:msecUntilFade:filledChiclets:totalChiclets:locked:")
        guard AX.permitted, let manager, manager.responds(to: name) else { return }
        typealias Show = @convention(c) (NSObject, Selector, Int, UInt32, UInt32, UInt32, UInt32, UInt32, Bool) -> Void
        let show = unsafeBitCast(manager.method(for: name), to: Show.self)
        // macOS loses the first request of every program.
        for _ in 1...2 { show(manager, name, 23, CGMainDisplayID(), 0x1F4, UInt32(seconds * 1000), 8, 16, false) }
    }

    private static var item: AXUIElement?
    private static var job: (work: DispatchWorkItem, aside: Bool, sent: Date)?
    private static let queue = DispatchQueue(label: "ScreenPadWorkspace.bar", qos: .userInteractive)

    /// Takes the bar off the screen or back to its place. Control Center has no way to end it early, and may take some 30 ms to answer,
    /// so this does not wait for it.
    static func move(aside: Bool) {
        guard let bar = place, isUp == aside, let owner = owners.first else { return }
        if let job, job.aside == aside, Date() < job.sent + 0.04 { return }
        stopMoving()
        if aside { home = bar.midX }
        let target = aside ? CGPoint(x: bar.minX, y: away) : CGPoint(x: home - bar.width / 2, y: 0)
        var work: DispatchWorkItem!
        work = DispatchWorkItem {
            defer { work = nil }
            guard let found = find(at: bar.origin, of: owner), !work.isCancelled else { return }
            put(found, at: target)
            DispatchQueue.main.async { item = found }
        }
        job = (work, aside, Date())
        queue.async(execute: work)
    }

    /// A move that has not gone out yet no longer counts.
    static func stopMoving() { job?.work.cancel() }

    static func waitUntilAside() {
        let limit = Date() + 0.05
        while isUp, Date() < limit { usleep(500) }
    }

    static func keepAside() {
        if let item { put(item, at: CGPoint(x: home, y: away)) }
    }

    nonisolated private static func put(_ item: AXUIElement, at point: CGPoint) {
        var point = point
        guard let value = AXValueCreate(.cgPoint, &point) else { return }
        AXUIElementSetAttributeValue(item, kAXPositionAttribute as CFString, value)
    }

    /// Control Center's own menu may be open too. The bar still grows by a point or two at first.
    nonisolated private static func find(at origin: CGPoint, of owner: pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(owner)
        AXUIElementSetMessagingTimeout(app, 0.1)
        var list: CFTypeRef?
        AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &list)
        return (list as? [AXUIElement])?.first {
            AXUIElementSetMessagingTimeout($0, 0.1)
            var spot = CGPoint.zero, value: CFTypeRef?
            guard AXUIElementCopyAttributeValue($0, kAXPositionAttribute as CFString, &value) == .success, let value else { return false }
            return AXValueGetValue(value as! AXValue, .cgPoint, &spot) && abs(spot.x - origin.x) < 5 && abs(spot.y - origin.y) < 5
        }
    }

    static let above = NSWindow.Level(2006)

    /// The bar hangs below the Control Center icon of the main screen, the last one before the clock. In full screen it is in the middle.
    static func middle(of screen: NSScreen) -> CGFloat {
        let icons = windows { $0 == NSWindow.Level.statusBar.rawValue }
            .map(frame).filter { CGDisplayBounds(CGMainDisplayID()).contains($0) }.map(\.midX).sorted()
        return icons.dropLast().last ?? screen.frame.midX
    }

    private static var owners: [pid_t] {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.controlcenter").map(\.processIdentifier)
    }

    private static func frame(_ window: [CFString: Any]) -> CGRect {
        (window[kCGWindowBounds] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } ?? .null
    }

    private static func windows(_ level: (Int) -> Bool) -> [[CFString: Any]] {
        let owners = owners
        let all = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[CFString: Any]] ?? []
        return all.filter { owners.contains($0[kCGWindowOwnerPID] as? pid_t ?? 0) && level($0[kCGWindowLayer] as? Int ?? 0) }
    }
}
