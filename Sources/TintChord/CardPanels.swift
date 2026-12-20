import AppKit
import ChordKit

@MainActor
final class CardPanels: NSObject, NSWindowDelegate {
    private var panels: [NSPanel] = []
    private var timeout: Timer?
    var didClose: () -> Void = {}

    func show(_ monitors: [Monitor]) throws {
        hide()
        for display in monitors {
            guard let screen = NSScreen.screens.first(where: { Monitor.key(for: $0) == display.id }) else {
                hide()
                throw DisplayError.unavailable
            }
            let visible = screen.visibleFrame
            let width = floor(min(visible.width * 0.88, (visible.height - 70) / 0.42, 1400))
            let height = floor(width * 0.42)
            guard width >= 340 else { hide(); throw DisplayError.unsupported }
            let rect = NSRect(x: floor(visible.midX - width / 2), y: floor(visible.midY - height / 2),
                              width: width, height: height)
            let panel = NSPanel(contentRect: rect, styleMask: [.titled, .closable, .nonactivatingPanel],
                                backing: .buffered, defer: false)
            panel.title = "\(display.letter)   ·   \(display.name)   —   Close any card to dismiss all"
            panel.isRestorable = false
            panel.isReleasedWhenClosed = false
            panel.hidesOnDeactivate = false
            panel.level = .floating
            panel.delegate = self
            let image = try CardArt.make(label: display.letter)
            let view = NSImageView(frame: NSRect(origin: .zero, size: rect.size))
            view.image = NSImage(cgImage: image, size: rect.size)
            view.imageScaling = .scaleAxesIndependently
            view.setAccessibilityLabel("Comparison card \(display.letter). Large neutral patch in the center, six colors below.")
            panel.contentView = view
            // AppKit may initially put negative-origin windows on the primary display.
            panel.setFrame(panel.frameRect(forContentRect: rect), display: false)
            guard panel.screen == screen && visible.contains(panel.frame) else { hide(); throw DisplayError.unavailable }
            panels.append(panel)
        }
        guard !panels.isEmpty else { throw DisplayError.unavailable }
        for panel in panels { panel.orderFrontRegardless() }
        timeout = Timer.scheduledTimer(withTimeInterval: 300, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.hide() }
        }
    }

    func hide() {
        timeout?.invalidate()
        timeout = nil
        for panel in panels {
            panel.delegate = nil
            panel.close()
        }
        panels = []
        didClose()
    }

    func windowWillClose(_ notification: Notification) {
        if let source = notification.object as? NSPanel {
            panels.removeAll { $0 === source }
        }
        hide()
    }
}
