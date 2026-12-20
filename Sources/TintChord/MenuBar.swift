import AppKit
import SwiftUI
import ChordKit

@MainActor
final class MenuBar: NSObject, NSPopoverDelegate {
    private let model: Workbench
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let popover = NSPopover()

    init(model: Workbench) {
        self.model = model
        super.init()
        item.button?.target = self
        item.button?.action = #selector(toggle)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        item.button?.imagePosition = .imageLeading
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        let view = NSHostingController(rootView: QuickPanel(model: model))
        view.sizingOptions = [.preferredContentSize]
        popover.contentViewController = view
        model.dismissPopover = { [weak self] in self?.popover.performClose(nil) }
        model.updateStatus = { [weak self] in self?.update() }
        update()
    }

    func update() {
        let state = model.previewing ? "Preview, \(model.seconds) seconds" : model.status
        item.button?.image = Self.mark(enabled: (model.active || model.previewing) && !model.showingOriginal)
        item.button?.title = model.previewing ? " \(model.seconds)s" : ""
        item.button?.toolTip = "TintChord · \(model.sample ? "Sample setup · " : "")\(state)"
        item.button?.setAccessibilityLabel("TintChord, \(state)")
        if let view = popover.contentViewController?.view {
            view.layoutSubtreeIfNeeded()
        }
    }

    static func mark(enabled: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 22, height: 18), flipped: false) { _ in
            NSColor.black.setStroke()
            let screen = NSBezierPath(roundedRect: NSRect(x: 1.6, y: 4.4, width: 18.8, height: 12.4),
                                      xRadius: 2, yRadius: 2)
            screen.lineWidth = 1.55
            screen.stroke()
            let lines = NSBezierPath()
            lines.lineWidth = 1.45
            lines.lineCapStyle = .round
            lines.move(to: NSPoint(x: 11, y: 4.4))
            lines.line(to: NSPoint(x: 11, y: 1.6))
            lines.move(to: NSPoint(x: 7.7, y: 1.6))
            lines.line(to: NSPoint(x: 14.3, y: 1.6))
            for y in [7.8, 10.6, 13.4] {
                lines.move(to: NSPoint(x: 4.5, y: y))
                lines.curve(to: NSPoint(x: 12.5, y: 10.6), controlPoint1: NSPoint(x: 9, y: y),
                            controlPoint2: NSPoint(x: 9, y: 10.6))
            }
            lines.line(to: NSPoint(x: enabled ? 15 : 17.4, y: 10.6))
            lines.stroke()
            if enabled {
                NSColor.black.setFill()
                NSBezierPath(ovalIn: NSRect(x: 14.3, y: 8.45, width: 4.3, height: 4.3)).fill()
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    @objc func toggle() {
        if NSApp.currentEvent?.type == .rightMouseUp || NSApp.currentEvent?.modifierFlags.contains(.control) == true {
            popover.performClose(nil)
            showMenu()
        } else if popover.isShown {
            popover.performClose(nil)
        } else if let button = item.button {
            if !NSApp.isActive { NSApp.activate(ignoringOtherApps: true) }
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    private func showMenu() {
        guard let button = item.button else { return }
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector) {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = self
        }
        add("Open TintChord", #selector(open))
        if model.previewing {
            add("Undo Preview", #selector(undo))
        } else if model.active || model.savedMatches {
            add(model.active ? "Pause Match" : "Resume Match", #selector(toggleMatch))
        }
        if !model.sample { add(model.cardsVisible ? "Hide Cards" : "Show Cards", #selector(cards)) }
        menu.addItem(.separator())
        add("Settings…", #selector(settings))
        add("Quit TintChord", #selector(quit))
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.minY), in: button)
    }

    @objc private func open() { model.showWindow() }
    @objc private func undo() { model.cancel() }
    @objc private func toggleMatch() { model.active ? model.pause() : model.resume() }
    @objc private func settings() { model.show(.settings) }
    @objc private func cards() { model.toggleCards() }
    @objc private func quit() { NSApp.terminate(nil) }
}

struct QuickPanel: View {
    @ObservedObject var model: Workbench
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                AppIcon().frame(width: 36, height: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text("TintChord").font(.system(size: 17, weight: .semibold, design: .rounded))
                    Text(model.sample ? "Sample setup" : "\(model.monitors.count) displays")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button { model.show(.settings) } label: { Image(systemName: "gearshape").font(.title3) }
                    .buttonStyle(.plain).help("Settings").accessibilityLabel("Settings")
            }
            Divider()
            HStack {
                Label(model.status, systemImage: model.previewing ? "timer" : (model.active ? "checkmark.circle.fill" : "circle.dotted"))
                    .font(.headline)
                    .foregroundStyle(model.active && !model.previewing && scheme == .dark ? Color.mintInk : Color.primary)
                Spacer()
                if model.previewing {
                    Text("\(model.seconds)s").font(.headline.monospacedDigit())
                } else if model.active || model.savedMatches {
                    Toggle("Apply saved match", isOn: Binding(get: { model.active }, set: { if $0 { model.resume() } else { model.pause() } }))
                        .toggleStyle(.switch).labelsHidden()
                }
            }
            if model.previewing {
                ProgressView(value: Double(model.seconds), total: Playback.previewLength)
                    .accessibilityLabel("Preview seconds remaining")
                HStack {
                    Button(model.showingOriginal ? "See match" : "See original") { model.compare() }
                    Spacer()
                    Button("Undo") { model.cancel() }
                    Button("Keep") { model.keep() }.buttonStyle(.borderedProminent).disabled(model.seconds < 1)
                }
            }
            if model.needsRecovery {
                Button("Retry restore") { model.pause() }
            }
            VStack(spacing: 5) {
                ForEach(model.monitors.prefix(6)) { monitor in
                    Button {
                        model.select(monitor.id)
                        model.show(.tune)
                    } label: {
                        HStack(spacing: 9) {
                            LetterTag(letter: monitor.letter, reference: model.referenceID == monitor.id)
                            Text(monitor.name).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            if monitor.id == model.referenceID {
                                Text("Reference").font(.caption).foregroundStyle(.secondary)
                            } else if let applied = model.applied(to: monitor.id) {
                                channelIndicator(applied)
                            } else if !monitor.writable {
                                Text("Compare only").font(.caption).foregroundStyle(.secondary)
                            }
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                        }.contentShape(Rectangle()).frame(minHeight: 32)
                    }.buttonStyle(.plain)
                }
            }
            if let notice = model.notice, notice.problem {
                Text(notice.text).font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button { model.show(model.page) } label: {
                    Text("Open TintChord").frame(maxWidth: .infinity)
                }.buttonStyle(.borderedProminent)
                if !model.sample {
                    Button(model.cardsVisible ? "Hide cards" : "Show cards") { model.toggleCards() }
                }
            }.controlSize(.large)
            Divider()
            HStack {
                Button("Guide") { model.show(.help) }.buttonStyle(.plain)
                Spacer()
                Button("Quit TintChord") { NSApp.terminate(nil) }.buttonStyle(.plain)
            }.foregroundStyle(.secondary)
        }
        .padding(16).frame(width: 318).fixedSize(horizontal: false, vertical: true)
        .background(scheme == .dark ? Color(rgb: RGB(26, 28, 48)) : Color(rgb: RGB(247, 248, 253)))
    }

    private func channelIndicator(_ settings: Adjustment) -> some View {
        let values = settings.channels.values
        return VStack(alignment: .leading, spacing: 3) {
            ForEach(0..<3, id: \.self) { index in
                Capsule().fill(Color.secondary.opacity(0.18)).frame(width: 44, height: 3)
                    .overlay(alignment: .leading) {
                        Capsule().fill([Color.red, .green, .blue][index]).frame(width: 44 * values[index])
                    }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Adjusted. Red \(Int(values[0] * 100)) percent, green \(Int(values[1] * 100)) percent, blue \(Int(values[2] * 100)) percent.")
    }
}
