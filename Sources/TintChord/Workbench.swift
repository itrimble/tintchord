import AppKit
import ChordKit
import ServiceManagement
import SwiftUI

enum Page: String, CaseIterable {
    case overview = "Overview"
    case photo = "Photo"
    case tune = "Fine-tune"
    case settings = "Settings"
    case help = "Guide"

    var symbol: String {
        switch self {
        case .overview: return "rectangle.on.rectangle"
        case .photo: return "photo"
        case .tune: return "slider.horizontal.3"
        case .settings: return "gearshape"
        case .help: return "questionmark.circle"
        }
    }
}

struct Notice: Equatable {
    let text: String
    var problem = false
}

@MainActor
final class Workbench: ObservableObject {
    @Published var page: Page = .overview
    @Published var monitors = [Monitor]()
    @Published var referenceID = ""
    @Published var selectedID = ""
    @Published var adjustments = [String: Adjustment]()
    @Published var saved: Profile?
    @Published var sample = false
    @Published var busy = false
    @Published var seconds = 0
    @Published var notice: Notice?
    @Published var cardsVisible = false
    @Published var photo: Photo?
    @Published var readings = [String: Reading]()
    @Published var reduceBrightness = false
    @Published var originalIllustration = true
    @Published var loginStatus = SMAppService.mainApp.status
    @Published var automatic = UserDefaults.standard.bool(forKey: "applyOnLaunch")
    @Published var showForget = false
    @Published var showChangeReference = false
    @Published var pendingReference = ""
    @Published private(set) var ready = true
    var showWindow: () -> Void = {}
    var dismissPopover: () -> Void = {}
    var updateStatus: () -> Void = {}
    var imageWork: Task<Void, Never>?
    var imageNonce = UUID()
    let cards = CardPanels()
    private let files: LocalFiles
    private var driver: Playback!
    private var targetAfterSleep: Profile?
    private let clock = ContinuousClock()
    private let start = ContinuousClock.now
    private var lastCheck: TimeInterval = 0

    private var now: TimeInterval {
        let delta = start.duration(to: clock.now).components
        return Double(delta.seconds) + Double(delta.attoseconds) / 1e18
    }

    var selection: Monitor? { monitors.first { $0.id == selectedID } }
    var reference: Monitor? { monitors.first { $0.id == referenceID } }
    var ids: [String] { monitors.map(\.id) }
    func applied(to id: String) -> Adjustment? {
        if driver.showingOriginal { return nil }
        return (driver.preview ?? driver.active)?.adjustments[id]
    }
    var active: Bool { driver.active != nil }
    var previewing: Bool { driver.preview != nil }
    var showingOriginal: Bool { driver.showingOriginal }
    var needsRecovery: Bool { driver.needsRecovery }
    var savedMatches: Bool { saved?.matches(ids) == true }
    var current: Profile { Profile(displays: ids, reference: referenceID, adjustments: adjustments) }
    var canPreview: Bool {
        ready && !needsRecovery && !busy && !previewing && current.matches(ids) && current != driver.active
        && monitors.allSatisfy { $0.writable || current.adjustments[$0.id] == nil }
    }

    var status: String {
        if needsRecovery { return "Restore needed" }
        if previewing { return showingOriginal ? "Original colors" : "Previewing" }
        if active { return "Match active" }
        if savedMatches { return "Match paused" }
        return "Original colors"
    }

    init(sample: Bool = false) {
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        files = LocalFiles(folder: root.appendingPathComponent("TintChord", isDirectory: true))
        cards.didClose = { [weak self] in self?.cardsVisible = false }
        configure(sample: sample, launch: true)
    }

    func configure(sample: Bool, launch: Bool = false) {
        guard launch || self.sample || (!previewing && !active && !needsRecovery && ready) else {
            notify("Pause your match before switching setups.", problem: true)
            return
        }
        cards.hide()
        forgetPhoto()
        notice = nil
        self.sample = sample
        monitors = sample ? Monitor.examples : Monitor.connected()
        ready = true
        driver = nil
        targetAfterSleep = nil
        saved = nil
        do {
            let session: DisplaySession
            if sample {
                session = DisplaySession(driver: SampleDriver())
            } else {
                let recovery = try files.load(DisplaySession.Records.self, file: "Recovery.plist") ?? [:]
                session = DisplaySession(driver: QuartzDriver(), records: recovery) { [files] values in
                    if values.isEmpty { try files.remove("Recovery.plist") }
                    else { try files.write(values, file: "Recovery.plist") }
                }
            }
            driver = Playback(session: session, connected: Set(ids)) { [files] profile in
                if !sample { try files.write(profile, file: "Match.plist") }
            }
            try driver.stop(connected: Set(ids))
            if !sample { saved = try files.load(Profile.self, file: "Match.plist") }
        } catch {
            if driver == nil { driver = Playback(session: DisplaySession(driver: SampleDriver()), connected: []) { _ in } }
            ready = false
            notify("Couldn’t load a safe starting point. \(error.localizedDescription)", problem: true)
        }
        loadDraft()
        page = .overview
        if launch && automatic && !sample && ready && savedMatches { resume() }
        changed()
    }

    func loadDraft() {
        referenceID = (savedMatches ? saved?.reference : nil) ?? monitors.first?.id ?? ""
        adjustments = (savedMatches ? saved?.adjustments : nil) ?? [:]
        selectTarget()
        originalIllustration = !active
    }

    func selectTarget() {
        let targets = monitors.filter { $0.id != referenceID && $0.writable }
        selectedID = targets.first { adjustments[$0.id] != nil }?.id ?? targets.first?.id ?? referenceID
    }

    func chooseReference(_ id: String, confirmed: Bool = false) {
        guard !previewing, id != referenceID, ids.contains(id) else { return }
        if active {
            notify("Pause your match before changing the reference.", problem: true)
            return
        }
        if !confirmed && !current.adjustments.isEmpty {
            pendingReference = id
            showChangeReference = true
            return
        }
        referenceID = id
        adjustments = [:]
        selectTarget()
        originalIllustration = true
        notice = nil
    }

    func select(_ id: String) {
        selectedID = id
        if page != .photo { page = .tune }
    }

    func show(_ destination: Page) {
        dismissPopover()
        showWindow()
        page = destination
    }

    func notify(_ message: String, problem: Bool = false) {
        notice = Notice(text: message, problem: problem)
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: message, .priority: NSAccessibilityPriorityLevel.medium.rawValue
        ])
    }

    func changed() {
        seconds = driver.remaining(at: now)
        objectWillChange.send()
        updateStatus()
    }

    private func perform(_ operation: () throws -> Void) {
        do {
            notice = nil
            try operation()
        } catch {
            if previewing || !driver.intact || needsRecovery {
                do { try driver.stop(connected: Set(ids)) }
                catch let fault as DisplayError where fault != .conflict {
                    notify(fault.localizedDescription, problem: true)
                    changed()
                    return
                } catch { /* Original error explains why the match was paused. */ }
            }
            notify(error.localizedDescription, problem: true)
        }
        changed()
    }

    func preview() {
        guard canPreview else { return }
        perform {
            try driver.begin(current, now: now)
            originalIllustration = false
        }
    }

    func cancel() {
        guard previewing else { return }
        perform {
            try driver.cancel()
            originalIllustration = !active
            notify("Preview undone. Your edits are still here.")
        }
    }

    func compare() {
        perform {
            try driver.compare()
            originalIllustration = driver.showingOriginal
        }
    }

    func keep() {
        perform {
            try driver.keep(now: now)
            saved = driver.active
            originalIllustration = false
            forgetPhoto(keepSamples: true)
            notify(sample ? "Sample match kept for this demo only." : "Match saved. Use the menu bar to pause or resume.")
        }
    }

    func pause() {
        perform {
            try driver.stop(connected: Set(ids))
            ready = true
            originalIllustration = true
            if !sample && automatic { setAutomatic(false) }
            notify("Original colors restored. Your saved match is available to resume.")
        }
    }

    func resume() {
        guard let saved, ready, savedMatches, !previewing else { return }
        perform {
            try driver.resume(saved)
            loadDraft()
            notify(sample ? "Sample match resumed." : "Saved match applied.")
        }
    }

    func forgetMatch() {
        perform {
            try driver.stop(connected: Set(ids))
            if !sample {
                try files.remove("Match.plist")
                setAutomatic(false)
            }
            saved = nil
            loadDraft()
            forgetPhoto()
            notify("Match removed. Original colors restored.")
        }
    }

    func setAutomatic(_ value: Bool) {
        guard !sample else { return }
        automatic = value
        UserDefaults.standard.set(value, forKey: "applyOnLaunch")
    }

    func setLogin(_ value: Bool) {
        guard !sample else { return }
        do {
            if value { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            notice = nil
        } catch {
            notify("Couldn’t change Login Items. Install TintChord in Applications and try again.", problem: true)
        }
        loginStatus = SMAppService.mainApp.status
    }

    func tick() {
        if previewing {
            let remaining = driver.remaining(at: now)
            if remaining != seconds { seconds = remaining; updateStatus() }
            if remaining == 0 { cancel() }
        }
        if driver.hasControl && now - lastCheck >= 4 {
            lastCheck = now
            if !driver.intact {
                perform {
                    try driver.stop(connected: Set(ids))
                    throw DisplayError.conflict
                }
            }
        }
    }

    func sleep() {
        guard !sample else { return }
        cards.hide()
        targetAfterSleep = driver.active
        if driver.hasControl { perform { try driver.stop(connected: Set(ids)) } }
    }

    func refresh(wake: Bool = false, force: Bool = false) {
        guard !sample else { return }
        let connected = Monitor.connected()
        guard wake || force || connected != monitors else { return }
        if !ready {
            configure(sample: false, launch: true)
            return
        }
        let previous = driver.active ?? targetAfterSleep
        if wake { targetAfterSleep = nil }
        cards.hide()
        forgetPhoto()
        monitors = connected
        perform {
            defer { loadDraft() }
            try driver.stop(connected: Set(ids))
            if let previous, previous.matches(ids), targetAfterSleep == nil {
                try driver.resume(previous)
            } else if automatic && savedMatches && targetAfterSleep == nil, let saved {
                try driver.resume(saved)
            } else if !force {
                notify("Displays changed. Check the reference before continuing.")
            }
        }
    }

    func toggleCards() {
        if cardsVisible { cards.hide(); return }
        dismissPopover()
        if sample { loadExample(); show(.photo); return }
        do {
            try cards.show(monitors)
            cardsVisible = true
            notice = nil
        } catch { notify(error.localizedDescription, problem: true) }
    }

    func terminate() -> Bool {
        cards.hide()
        forgetPhoto()
        do { try driver.stop(connected: Set(ids)); return true }
        catch DisplayError.conflict { return true }
        catch {
            notify(error.localizedDescription, problem: true)
            changed()
            return false
        }
    }
}
