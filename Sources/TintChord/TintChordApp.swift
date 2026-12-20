import AppKit
import Carbon
import ServiceManagement
import SwiftUI

@main
@MainActor
final class TintChordApp: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
    private var window: NSWindow!
    private var model: Workbench!
    private var bar: MenuBar!
    private var timer: Timer?
    private var pending: DispatchWorkItem?
    private var observations = [NSObjectProtocol]()
    private var isQuitting = false
    private var login = false
    private var duplicate = false

    static func main() {
        let app = NSApplication.shared
        let delegate = TintChordApp()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        if let bundleID = Bundle.main.bundleIdentifier,
           let other = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .first(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier && !$0.isTerminated }) {
            duplicate = true
            other.activate(options: [.activateAllWindows])
            return
        }
        let event = NSAppleEventManager.shared().currentAppleEvent
        login = event?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == keyAELaunchedAsLogInItem
            || event?.paramDescriptor(forKeyword: AEKeyword(keyAELaunchedAsLogInItem)) != nil
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard !duplicate else { NSApp.terminate(nil); return }
        model = Workbench(sample: CommandLine.arguments.contains("--sample"))
        model.showWindow = { [weak self] in self?.openWindow() }
        let content = NSHostingView(rootView: WorkspaceView(model: model))
        let rect = NSRect(x: 0, y: 0, width: 1040, height: 726)
        window = NSWindow(contentRect: rect, styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        window.identifier = NSUserInterfaceItemIdentifier("TintChord.workspace")
        window.title = "TintChord"
        window.isReleasedWhenClosed = false
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isRestorable = false
        window.contentMinSize = NSSize(width: 892, height: 524)
        window.contentView = content
        window.setContentSize(rect.size)
        window.center()
        window.delegate = self
        if !model.sample { window.setFrameAutosaveName("Workspace") }
        bar = MenuBar(model: model)
        installMenu()
        observeScreens()
        let tick = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.model.tick() }
        }
        RunLoop.main.add(tick, forMode: .common)
        timer = tick
        if login && !model.sample && model.ready {
            NSApp.setActivationPolicy(.accessory)
        } else {
            openWindow()
        }
    }

    func openWindow() {
        bar?.popover.performClose(nil)
        let wasAccessory = NSApp.activationPolicy() == .accessory
        if wasAccessory { NSApp.setActivationPolicy(.regular) }
        // Finish dismissing the menu panel before ordering the main window.
        // Switching activation policy can otherwise order it out a second time.
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.isQuitting else { return }
            NSApp.activate(ignoringOtherApps: true)
            self.window.makeKeyAndOrderFront(nil)
        }
    }

    func windowWillClose(_ notification: Notification) {
        if !isQuitting { NSApp.setActivationPolicy(.accessory) }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if window != nil { openWindow() }
        return true
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        model?.loginStatus = SMAppService.mainApp.status
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model else { return .terminateNow }
        isQuitting = true
        if !model.terminate() {
            openWindow()
            let alert = NSAlert()
            alert.messageText = "Some displays couldn’t be restored"
            alert.informativeText = "Reconnect them and try again. TintChord will check for interrupted adjustments on the next launch."
            alert.addButton(withTitle: "Stay Open")
            alert.addButton(withTitle: "Quit Anyway")
            if alert.runModal() == .alertFirstButtonReturn {
                isQuitting = false
                return .terminateCancel
            }
        }
        timer?.invalidate()
        pending?.cancel()
        return .terminateNow
    }

    private func observeScreens() {
        let workspace = NSWorkspace.shared.notificationCenter
        observations.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                                                  object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.scheduleScan() }
        })
        observations.append(workspace.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil,
                                                  queue: .main) { [weak self] _ in
            Task { @MainActor in self?.model.sleep() }
        })
        observations.append(workspace.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil,
                                                  queue: .main) { [weak self] _ in
            Task { @MainActor in self?.scheduleScan(wake: true) }
        })
    }

    private var waking = false
    private func scheduleScan(wake: Bool = false) {
        waking = waking || wake
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.model.refresh(wake: self.waking)
            self.waking = false
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.75, execute: work)
    }

    private func installMenu() {
        let main = NSMenu()
        func section(_ name: String) -> NSMenu {
            let item = NSMenuItem()
            main.addItem(item)
            let menu = NSMenu(title: name)
            item.submenu = menu
            return menu
        }
        func add(_ menu: NSMenu, _ title: String, _ action: Selector, _ key: String) {
            menu.addItem(withTitle: title, action: action, keyEquivalent: key).target = self
        }
        let app = section("TintChord")
        app.addItem(withTitle: "About TintChord", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        add(app, "Settings…", #selector(settings), ",")
        app.addItem(.separator())
        app.addItem(withTitle: "Hide TintChord", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "Quit TintChord", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let file = section("File")
        add(file, "Open Photo…", #selector(photo), "o")
        add(file, "Show Comparison Cards", #selector(cards), "k")
        file.addItem(.separator())
        file.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let view = section("View")
        add(view, "Overview", #selector(overview), "1")
        add(view, "Photo", #selector(photoPage), "2")
        add(view, "Fine-tune", #selector(tune), "3")
        view.addItem(.separator())
        add(view, "Pause Match", #selector(toggleMatch), "p")
        add(view, "Undo Preview", #selector(cancelPreview), ".")
        let windowMenu = section("Window")
        NSApp.windowsMenu = windowMenu
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        add(windowMenu, "Show TintChord", #selector(reopen), "0")
        let help = section("Help")
        add(help, "TintChord Guide", #selector(guide), "?")
        NSApp.mainMenu = main
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(toggleMatch):
            item.title = model.active ? "Pause Match" : "Resume Match"
            return !model.previewing && (model.active || model.savedMatches)
        case #selector(cancelPreview): return model.previewing
        case #selector(photo):
            item.title = model.sample ? "Load Sample Cards" : "Open Photo…"
            return !model.active && !model.previewing && model.monitors.count > 1
        case #selector(cards):
            item.title = model.cardsVisible ? "Hide Comparison Cards" : "Show Comparison Cards"
            return !model.sample
        default: return true
        }
    }

    @objc private func reopen() { openWindow() }
    @objc private func settings() { model.show(.settings) }
    @objc private func guide() { model.show(.help) }
    @objc private func overview() { model.show(.overview) }
    @objc private func tune() { model.show(.tune) }
    @objc private func photoPage() { model.show(.photo) }
    @objc private func photo() { model.pickPhoto() }
    @objc private func cards() { model.toggleCards() }
    @objc private func toggleMatch() { model.active ? model.pause() : model.resume() }
    @objc private func cancelPreview() { model.cancel() }
}
