// The status item (plain words, no glyph while a meeting is left), the floating panel
// under it and the settings window.
import AppKit
import EventKit
import os
import SwiftUI

let appID = "io.github.erenes1667.tickdial"
let popDryRun = Notification.Name("\(appID).popDryRun")

/// Only when nothing is left today: a calendar page with today's number, like the Calendar
/// app's icon. A template drawn on demand, so it is sharp at any scale and the menu bar tints
/// it for light and dark.
func menuBarIcon(on date: Date, calendar: Calendar) -> NSImage {
    let day = String(calendar.component(.day, from: date))
    let icon = NSImage(size: NSSize(width: 19, height: 17), flipped: false) { rect in
        let page = rect.insetBy(dx: 1, dy: 0.5)
        let header: CGFloat = 4
        NSColor.black.set()
        let outline = NSBezierPath(roundedRect: page.insetBy(dx: 0.5, dy: 0.5), xRadius: 3.5, yRadius: 3.5)
        outline.lineWidth = 1
        outline.stroke()
        NSGraphicsContext.saveGraphicsState()   // the filled top band, inside the page's corners
        NSBezierPath(roundedRect: page, xRadius: 4, yRadius: 4).addClip()
        NSRect(x: page.minX, y: page.maxY - header, width: page.width, height: header).fill()
        NSGraphicsContext.restoreGraphicsState()
        let font = NSFont.systemFont(ofSize: 9.5, weight: .bold)
        let number = NSAttributedString(string: day, attributes: [.font: font, .foregroundColor: NSColor.black])
        // Centred by cap height in the space under the band; draw(at:) wants the line's bottom.
        let baseline = page.minY + (page.height - header - font.capHeight) / 2
        number.draw(at: NSPoint(x: rect.midX - number.size().width / 2, y: baseline + font.descender))
        return true
    }
    icon.isTemplate = true
    icon.accessibilityDescription = "No meetings left today"
    return icon
}

/// Borderless, can take the keyboard without activating the app, closes on Escape.
private final class FloatingPanel: NSPanel {
    var onCancel: () -> Void = {}
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onCancel() }
}

private let panelMargin: CGFloat = 20   // room for the window shadow and the Join glow

final class MenuBar: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let model = AppModel()
    private var item: NSStatusItem!
    private var panel: FloatingPanel!
    private var settings: NSWindow?
    private lazy var pop = CountdownPop(model: model) { [weak self] in self?.item.button?.window }
    private var timer: Timer?
    private var monitors: [Any] = []
    private var contentHeight: CGFloat = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        // One menu bar item even if launched twice. A lock, not a process count: the
        // command-line modes are the same app and must not push the menu bar one out.
        let lock = open(NSTemporaryDirectory() + "\(appID).lock", O_CREAT | O_RDWR, 0o600)
        if flock(lock, LOCK_EX | LOCK_NB) != 0 { return NSApp.terminate(nil) }

        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = "Tickdial"
        item.button?.font = .monospacedDigitSystemFont(ofSize: NSFont.menuBarFont(ofSize: 0).pointSize, weight: .regular)
        item.button?.target = self
        item.button?.action = #selector(togglePanel)

        makeMainMenu()
        makePanel()
        model.changed = { [weak self] in
            self?.drawItem()
            self?.pop.schedule()
        }
        model.joined = { [weak self] in self?.pop.joined($0) }
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(rehearsePop), name: popDryRun, object: nil)
        for name in [Notification.Name.NSSystemClockDidChange, .NSSystemTimeZoneDidChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(replanPop), name: name, object: nil)
        }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(replanPop), name: NSWorkspace.didWakeNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(dropPop), name: NSWorkspace.willSleepNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(placePop), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        model.showSettings = { [weak self] in self?.openSettings() }
        model.welcoming = !model.defaults.bool(forKey: "welcomed")
        model.refresh()

        for name in [Notification.Name.EKEventStoreChanged, .NSCalendarDayChanged,
                     .NSSystemClockDidChange, .NSSystemTimeZoneDidChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: name, object: nil)
        }
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(refresh), name: NSWorkspace.didWakeNotification, object: nil)
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification] {
            workspace.addObserver(self, selector: #selector(closePanel), name: name, object: nil)
        }

        // On the minute, so "in 12m" never lags the clock.
        let nextMinute = (Date().timeIntervalSinceReferenceDate / 60).rounded(.down) * 60 + 60
        let timer = Timer(fireAt: Date(timeIntervalSinceReferenceDate: nextMinute), interval: 60,
                          target: self, selector: #selector(refresh), userInfo: nil, repeats: true)
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer

        if model.welcoming {
            openSettings()
        } else {
            // Set up on an earlier version or by hand: ask now, and start at login as before.
            if model.access == .waiting { model.requestAccess() }
            if !model.defaults.bool(forKey: "turnedOnOpenAtLogin") {
                model.setOpensAtLogin(true)
                model.defaults.set(true, forKey: "turnedOnOpenAtLogin")
            }
        }

        // Where the item landed: `log show --predicate 'subsystem == "io.github.erenes1667.tickdial"'`.
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self, let window = item.button?.window else { return }
            let spot = "x=\(Int(window.frame.minX)) width=\(Int(window.frame.width)) screen=\(Int(window.screen?.frame.width ?? 0))"
            Logger(subsystem: appID, category: "menubar").notice("status item at \(spot, privacy: .public)")
        }
    }

    /// Opening the app again (Finder, Spotlight) shows Settings: there is no Dock icon to click.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return false
    }

    @objc private func refresh() {
        // EventKit posts from its own queue.
        DispatchQueue.main.async { self.model.refresh() }
    }

    @objc private func rehearsePop() { pop.rehearse() }
    @objc private func dropPop() { pop.close(animated: false) }
    @objc private func placePop() { pop.place() }
    /// This observer was added first, so this usually runs before the calendar reload that the
    /// same notification asks for. The reload then schedules again with what it read.
    @objc private func replanPop() {
        DispatchQueue.main.async { self.pop.replan() }
    }

    private func drawItem() {
        guard let button = item.button else { return }
        let state = menuBarState(model.meetings, now: model.now, calendar: model.calendar)
        let text = menuBarText(state, style: model.prefs.menuBarStyle)
        // model.now is renewed each minute, at midnight and on wake, so the number follows.
        button.image = text.isEmpty ? menuBarIcon(on: model.now, calendar: model.calendar) : nil
        button.imagePosition = text.isEmpty ? .imageOnly : .noImage
        button.title = text
        button.setAccessibilityLabel(model.access == .granted
            ? menuBarSpoken(model.meetings, now: model.now, calendar: model.calendar)
            : "Tickdial needs calendar access")
    }

    // MARK: - Settings

    /// Never shown (there is no Dock icon), but it is what makes ⌘, ⌘W ⌘Q and copy and paste work.
    private func makeMainMenu() {
        let main = NSMenu()
        func add(_ title: String, _ items: [(String, Selector, String)]) {
            let menu = NSMenu(title: title)
            for (name, action, key) in items { menu.addItem(withTitle: name, action: action, keyEquivalent: key) }
            let item = NSMenuItem()
            item.submenu = menu
            main.addItem(item)
        }
        add("Tickdial", [("Settings…", #selector(openSettings), ","), ("Quit Tickdial", #selector(NSApplication.terminate(_:)), "q")])
        add("Edit", [("Undo", Selector(("undo:")), "z"), ("Cut", #selector(NSText.cut(_:)), "x"),
                     ("Copy", #selector(NSText.copy(_:)), "c"), ("Paste", #selector(NSText.paste(_:)), "v"),
                     ("Select All", #selector(NSText.selectAll(_:)), "a")])
        add("Window", [("Close", #selector(NSWindow.performClose(_:)), "w")])
        main.items.first?.submenu?.items.first?.target = self
        NSApp.mainMenu = main
    }

    @objc private func openSettings() {
        closePanel()
        if settings == nil {
            let view = SettingsView(model: model) { [weak self] in self?.settings?.performClose(nil) }
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.styleMask = [.titled, .closable, .resizable]
            window.title = model.welcoming ? "Welcome to Tickdial" : "Tickdial Settings"
            window.isReleasedWhenClosed = false
            window.delegate = self
            let room = NSScreen.main?.visibleFrame.height ?? 800
            window.setContentSize(NSSize(width: 480, height: min(660, room - 60)))
            window.center()
            settings = window
        }
        model.refresh()
        NSApp.activate()
        settings?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        // Closing the welcome window is Done, once there is calendar access to be done with.
        if model.welcoming && model.access == .granted { model.finishWelcome() }
        settings = nil
    }

    // MARK: - Panel

    private func makePanel() {
        panel = FloatingPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                              backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.isReleasedWhenClosed = false
        panel.onCancel = { [weak self] in self?.closePanel() }
        let content = PopoverView(model: model)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { [weak self] height in
                self?.contentHeight = height
                self?.panel.invalidateShadow()
            }
            .padding(.horizontal, panelMargin)
            .padding(.top, 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        panel.contentView = NSHostingView(rootView: content)
    }

    @objc private func togglePanel() {
        if panel.isVisible { return closePanel() }
        guard let anchor = item.button?.window, let screen = anchor.screen ?? NSScreen.main else { return }
        model.refresh()
        model.opened()
        // A tall transparent window with the object pinned to its top: rows can open
        // without the window moving.
        let width = popoverWidth + panelMargin * 2
        let top = anchor.frame.minY - 2
        let height = top - screen.visibleFrame.minY - 8
        let x = min(max(anchor.frame.midX - width / 2, screen.frame.minX), screen.frame.maxX - width)
        panel.setFrame(NSRect(x: x, y: top - height, width: width, height: height), display: true)
        panel.makeKeyAndOrderFront(nil)

        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
        monitors = [
            NSEvent.addGlobalMonitorForEvents(matching: clicks) { [weak self] _ in self?.closePanel() },
            NSEvent.addLocalMonitorForEvents(matching: clicks) { [weak self] event in
                // A click in the empty part of our own window, below the object.
                guard let self, event.window === panel,
                      event.locationInWindow.y < panel.frame.height - contentHeight - 4 else { return event }
                closePanel()
                return nil
            },
        ].compactMap { $0 }
    }

    @objc private func closePanel() {
        guard panel?.isVisible == true else { return }
        panel.orderOut(nil)
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        model.closed()
    }
}
