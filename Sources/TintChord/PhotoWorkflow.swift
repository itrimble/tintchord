import AppKit
import ChordKit
import SwiftUI
import UniformTypeIdentifiers

extension Workbench {
    func forgetPhoto(keepSamples: Bool = false) {
        imageWork?.cancel()
        imageWork = nil
        imageNonce = UUID()
        photo = nil
        busy = false
        if !keepSamples { readings = [:] }
    }

    func pickPhoto() {
        guard !previewing && !active else {
            notify("Pause the match before taking a new photo.", problem: true)
            return
        }
        if sample { loadExample(); return }
        cards.hide()
        dismissPopover()
        showWindow()
        let panel = NSOpenPanel()
        panel.title = "Choose one photo of the comparison cards"
        panel.prompt = "Open Photo"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.heic, .heif, .png, .jpeg]
        if panel.runModal() == .OK, let url = panel.url { open(url) }
    }

    func open(_ url: URL) {
        guard !previewing && !active && !sample && monitors.count > 1 else {
            notify("Use your connected displays and pause any active match before opening a photo.", problem: true)
            return
        }
        startPhoto { try Photo(url: url) }
    }

    func loadExample() {
        guard sample, !previewing && !active else { return }
        startPhoto { try CardArt.example() }
    }

    func startPhoto(_ decode: @escaping @Sendable () throws -> Photo) {
        cards.hide()
        forgetPhoto()
        let nonce = imageNonce
        page = .photo
        notice = nil
        busy = true
        let labels = monitors.map(\.letter)
        let job = Task.detached(priority: .userInitiated) { () throws -> (Photo, [String: Reading]) in
            let photo = try decode()
            try Task.checkCancellation()
            return (photo, photo.locate(labels: labels))
        }
        imageWork = Task { [weak self] in
            let result = await withTaskCancellationHandler(operation: { await job.result }, onCancel: { job.cancel() })
            guard let self, nonce == self.imageNonce, !Task.isCancelled else { return }
            self.busy = false
            switch result {
            case let .success((photo, located)):
                self.photo = photo
                for item in self.monitors { self.readings[item.id] = located[item.letter] }
                self.selectedID = self.monitors.first { self.readings[$0.id] == nil }?.id ?? self.referenceID
                if located.count == labels.count {
                    self.notify("Check each marker is on the large gray patch. Click a screen letter to move it.")
                } else {
                    self.notify("Select a screen, then click the middle of its large gray patch.")
                }
            case .failure(let error):
                self.notify(error.localizedDescription, problem: true)
            }
        }
    }

    func mark(_ point: CGPoint) {
        guard let photo, let selected = selection, !active && !previewing else { return }
        do {
            let others = readings.filter { $0.key != selected.id }
            let reading = try photo.sample(at: point, excluding: Array(others.values))
            readings[selected.id] = reading
            if let next = monitors.first(where: { readings[$0.id] == nil }) {
                selectedID = next.id
                notify("Now click the large gray patch for \(next.letter) · \(next.name).")
            } else { notify("All screens sampled. Check the markers before calculating the match.") }
        } catch { notify(error.localizedDescription, problem: true) }
    }

    var canCalculate: Bool {
        Profile.canCompare(reference: referenceID, samples: Set(readings.keys),
                           adjustable: Set(monitors.filter(\.writable).map(\.id)))
    }

    func suggest() {
        guard canCalculate, let target = readings[referenceID], !active && !previewing else { return }
        var proposal = [String: Adjustment]()
        var limited = [String]()
        var skipped = [String]()
        do {
            for item in monitors where item.id != referenceID {
                guard item.writable, let source = readings[item.id] else { skipped.append(item.letter); continue }
                let result = try Recommendation(reference: target.rgb, measured: source.rgb, reduceBrightness: reduceBrightness)
                if result.limited { limited.append(item.letter) }
                if result.adjustment != .neutral { proposal[item.id] = result.adjustment }
            }
        } catch {
            notify(error.localizedDescription, problem: true)
            return
        }
        adjustments = proposal
        selectTarget()
        originalIllustration = false
        page = .tune
        var messages = [String]()
        if !skipped.isEmpty { messages.append("\(skipped.joined(separator: ", ")) will stay unchanged.") }
        if !limited.isEmpty { messages.append("Check brightness on \(limited.joined(separator: ", ")). The display reached the adjustment limit.") }
        if messages.isEmpty {
            messages.append(proposal.isEmpty ? "These samples already match. You can still fine-tune by eye." :
                            "Review the suggested changes before previewing them.")
        }
        notify(messages.joined(separator: " "), problem: !limited.isEmpty || !skipped.isEmpty)
    }
}
