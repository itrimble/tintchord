import SwiftUI
import ServiceManagement
import ChordKit

struct TunePage: View {
    @ObservedObject var model: Workbench

    private var draft: Adjustment { model.adjustments[model.selectedID] ?? .neutral }

    var body: some View {
        if let display = model.selection {
            Heading("Fine-tune \(display.name)", "Match to \(model.reference?.name ?? "your reference")   ·   Choose a different screen in the sidebar.")
            if display.id == model.referenceID || !display.writable {
                ContentUnavailableView {
                    Label(display.id == model.referenceID ? "Reference display" : "Compare only",
                          systemImage: display.id == model.referenceID ? "star" : "rectangle.split.3x1")
                } description: {
                    Text(display.id == model.referenceID ?
                         "This screen stays unchanged. Select another display to adjust it." :
                         "macOS hasn’t provided independent color controls for this display. Use its physical controls with the comparison cards.")
                } actions: {
                    Button("Choose reference") { model.page = .overview }
                    if model.monitors.contains(where: { $0.id != model.referenceID && $0.writable }) {
                        Button("Select next display") { model.selectTarget() }
                    }
                }.frame(minHeight: 260)
            } else {
                HStack {
                    Label(model.sample ? "Sample illustration" : "Illustration", systemImage: "rectangle.on.rectangle")
                        .font(.callout.weight(.medium)).foregroundStyle(.secondary)
                    Spacer()
                    Picker("Illustration", selection: $model.originalIllustration) {
                        Text("Before").tag(true)
                        Text("Estimate").tag(false)
                    }.labelsHidden().pickerStyle(.segmented).frame(width: 160).disabled(model.previewing)
                }
                Panorama(model: model, compact: true).frame(height: 145)
                VStack(spacing: 10) {
                    HStack {
                        Text("Channel balance").font(.headline)
                        Spacer()
                        Button("Reset this screen") {
                            model.adjustments[display.id] = nil
                            model.originalIllustration = false
                            model.notice = nil
                        }.disabled(draft == .neutral)
                    }
                    channel("Red", .red, \.gain.r)
                    channel("Green", .green, \.gain.g)
                    channel("Blue", .blue, \.gain.b)
                    Divider()
                    channel("Brightness", .accentColor, \.brightness, Adjustment.brightnessRange)
                    channel("Midtones", .accentColor, \.exponent, Adjustment.exponentRange)
                }.surface().disabled(model.previewing)
                if model.notice == nil {
                    Text("Lower a channel to reduce its tint. Higher midtone values darken grays.")
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        } else {
            ContentUnavailableView("Choose a display", systemImage: "display")
        }
    }

    private func channel(_ title: String, _ color: Color, _ path: WritableKeyPath<Adjustment, Double>,
                         _ range: ClosedRange<Double> = Adjustment.channelRange) -> some View {
        let isExponent = path == \Adjustment.exponent
        let value = draft[keyPath: path]
        let formatted = isExponent ? String(format: "%.2f", value) : String(format: "%.1f%%", value * 100)
        let binding = Binding<Double>(get: { draft[keyPath: path] }, set: { newValue in
            var updated = draft
            let precision = isExponent ? 100.0 : 1000.0
            let rounded = (newValue * precision).rounded() / precision
            updated[keyPath: path] = min(range.upperBound, max(range.lowerBound, rounded))
            model.adjustments[model.selectedID] = updated
            model.originalIllustration = false
            model.notice = nil
        })
        return HStack(spacing: 10) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(title).frame(width: 84, alignment: .leading)
            Slider(value: binding, in: range)
                .tint(color)
                .accessibilityLabel(title).accessibilityValue(formatted)
                .accessibilityAdjustableAction { direction in
                    binding.wrappedValue += direction == .increment ? 0.01 : -0.01
                }
            Text(formatted).font(.system(.body, design: .monospaced))
                .frame(width: 64, alignment: .trailing).accessibilityHidden(true)
            Button { binding.wrappedValue = 1 } label: {
                Image(systemName: "arrow.counterclockwise").frame(width: 18, height: 18)
            }.buttonStyle(.plain).help("Reset \(title.lowercased())")
                .accessibilityLabel("Reset \(title.lowercased())").disabled(value == 1)
        }
    }
}

struct SettingsPage: View {
    @ObservedObject var model: Workbench

    var body: some View {
        Heading("Settings", "Choose what happens when you sign in and how a match returns.")
        VStack(alignment: .leading, spacing: 15) {
            setting("Open at login", "Start TintChord in the menu bar after you sign in.",
                    Binding(get: { model.loginStatus == .enabled || model.loginStatus == .requiresApproval },
                            set: { model.setLogin($0) }))
            if model.loginStatus == .requiresApproval {
                Button("Approve in Login Items…") { SMAppService.openSystemSettingsLoginItems() }
            }
            Divider()
            setting("Apply saved match automatically", "Only when the same displays are connected at launch or after reconnecting. Pausing turns this off.",
                    Binding(get: { model.automatic }, set: { model.setAutomatic($0) }))
                .disabled(!model.savedMatches && !model.automatic)
        }.surface().disabled(model.sample || model.previewing)
        if model.sample {
            Label("Use your own displays to change startup settings.", systemImage: "info.circle")
                .foregroundStyle(.secondary)
        }
        VStack(alignment: .leading, spacing: 10) {
            Text("Saved match").font(.headline)
            Text(savedDescription).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if model.saved != nil {
                Button("Remove saved match…", role: .destructive) { model.showForget = true }.disabled(model.previewing)
            }
        }.frame(maxWidth: .infinity, alignment: .leading).surface()
        HStack(spacing: 12) {
            AppIcon().frame(width: 38, height: 38)
            VStack(alignment: .leading, spacing: 3) {
                Text("TintChord \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
                    .font(.headline)
                Text("Made by Ian Trimble").font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Link("GitHub", destination: URL(string: "https://github.com/itrimble/tintchord")!)
            Link("Report a problem", destination: URL(string: "https://github.com/itrimble/tintchord/issues/new/choose")!)
        }
    }

    private var savedDescription: String {
        if model.sample { return "Demo adjustments last until you leave this setup. They never affect your screens." }
        if let saved = model.saved {
            return model.savedMatches ?
                "Settings for \(saved.displays.count) displays are saved on this Mac. Your photo isn’t saved." :
                "A match for another set of displays is saved here. Reconnect that set to resume it. Keeping a new match replaces it."
        }
        return "No match saved yet. Keep a preview to save one match on this Mac."
    }

    private func setting(_ label: String, _ description: String, _ binding: Binding<Bool>) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(label).font(.headline)
                Text(description).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Toggle(label, isOn: binding).toggleStyle(.switch).labelsHidden()
        }
    }
}

struct GuidePage: View {
    @ObservedObject var model: Workbench

    var body: some View {
        Heading("A closer match, by eye", "Start with a neutral reference and make small changes.")
        VStack(alignment: .leading, spacing: 16) {
            tip("display.2", "Choose your reference",
                "Use extended displays in SDR. Set similar brightness with the monitor buttons first. Pause Night Shift, True Tone and other color adjustments so your starting point stays steady.")
            tip("camera", "Keep all the screens in one photo",
                "Choose Show cards. Keep the camera near eye level, turn off flash and include every large gray patch. Lower exposure if any patch looks white. Close one card to dismiss all of them.")
            tip("scope", "Check the letter on each gray patch",
                "Open the photo or drop it into the window. The code identifies only a screen letter. Select any missed screen and click the center of its patch. Hover to magnify or use the arrow keys, Shift and Return.")
            tip("slider.horizontal.3", "Preview and compare",
                "Calculate a match or adjust by hand. Preview it, then use See original to compare. Keep it within 30 seconds or TintChord restores the previous colors. Quit to stop all adjustments.")
        }.surface()
        Text("A phone photo helps compare casts. It can’t measure absolute color, match different gamuts or replace a colorimeter. HDR, viewing angle, reflections and virtual displays can affect the result.")
            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        Button("Back to overview") { model.page = .overview }
    }

    private func tip(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 15) {
            Image(systemName: symbol).font(.title2).frame(width: 26).foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
