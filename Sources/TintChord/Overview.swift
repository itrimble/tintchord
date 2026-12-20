import SwiftUI
import ChordKit

struct PlaybackBar: View {
    @ObservedObject var model: Workbench

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 9) {
                Image(systemName: model.previewing ? "timer" : (model.active ? "checkmark.circle.fill" : "circle.dotted"))
                    .font(.title3).foregroundStyle(model.active && !model.previewing ? Color.green : .secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.status).font(.body.weight(.semibold))
                    if model.previewing {
                        Text("Reverts in \(model.seconds)s").font(.caption).monospacedDigit()
                    } else {
                        Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
            }
            Spacer(minLength: 3)
            if model.needsRecovery {
                Button("Retry restore") { model.pause() }.buttonStyle(.borderedProminent)
            } else if model.previewing {
                Button(model.showingOriginal ? "See match" : "See original") { model.compare() }
                Button("Undo") { model.cancel() }.keyboardShortcut(.cancelAction)
                Button("Keep match") { model.keep() }.buttonStyle(.borderedProminent)
                    .disabled(model.seconds <= 0)
            } else {
                if model.active {
                    Button("Pause match") { model.pause() }
                } else if model.savedMatches {
                    Button("Resume saved") { model.resume() }
                }
                if model.canPreview || (!model.active && !model.savedMatches && model.page == .tune) {
                    Button { model.preview() } label: {
                        Label("Preview for 30s", systemImage: "play.fill")
                    }.buttonStyle(.borderedProminent).disabled(!model.canPreview)
                        .keyboardShortcut(.return, modifiers: .command)
                } else if !model.savedMatches && !model.active && model.page != .tune && model.monitors.count > 1 {
                    Button("Adjust by hand") { model.selectTarget(); model.page = .tune }
                }
            }
        }.controlSize(.large)
    }

    private var subtitle: String {
        if model.sample { return "Sample setup only" }
        if model.needsRecovery { return "Reconnect any missing screens" }
        if model.canPreview { return "Changes are ready to preview" }
        if model.active { return "Available in the menu bar" }
        if model.savedMatches { return "Saved on this Mac" }
        return "No changes applied by TintChord"
    }
}

struct Overview: View {
    @ObservedObject var model: Workbench

    var body: some View {
        Heading(model.active ? "Your match is active" : "Match your displays",
                model.sample ? "Explore a four-screen setup. Your own displays stay untouched." :
                    "Pick the screen you trust. Use its gray patch to balance the others.")
        if model.monitors.isEmpty {
            ContentUnavailableView("No displays detected", systemImage: "display.trianglebadge.exclamationmark",
                                   description: Text("Reconnect a display, then rescan using the arrow in the sidebar."))
        } else {
            HStack {
                Label("Reference", systemImage: "star").fontWeight(.medium)
                Picker("Reference display", selection: Binding(get: { model.referenceID }, set: { model.chooseReference($0) })) {
                    ForEach(model.monitors) { item in
                        Text("\(item.letter)   \(item.name)").tag(item.id)
                    }
                }.labelsHidden().frame(maxWidth: 230).disabled(model.active || model.previewing || model.busy)
                Spacer()
                if !model.current.adjustments.isEmpty && !model.previewing {
                    Picker("Illustration", selection: $model.originalIllustration) {
                        Text("Before").tag(true)
                        Text("Estimate").tag(false)
                    }.labelsHidden().pickerStyle(.segmented).frame(width: 157)
                }
            }
            VStack(spacing: 8) {
                Panorama(model: model).frame(height: 205)
                Text(illustrationText).font(.caption).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            if model.monitors.count < 2 {
                HStack(spacing: 15) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("One display connected").font(.headline)
                        Text("Connect another display in extended mode, or try the sample setup.")
                            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Button("Try sample setup") { model.configure(sample: true) }.buttonStyle(.borderedProminent)
                }.surface()
            } else if model.previewing {
                Text("Compare your screens in the same light. Keep the match only if the gray patches look closer.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else if model.active {
                HStack(spacing: 15) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Saved for these displays").font(.headline)
                        Text("Close this window to keep working. Quit TintChord to restore the original colors.")
                            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Button("Fine-tune") { model.selectTarget(); model.page = .tune }.controlSize(.large)
                }.surface()
            } else {
                VStack(alignment: .leading, spacing: 13) {
                    if model.sample {
                        action("1", "Look for the color casts", "Each example monitor shows the same scene with a different tint.")
                        Divider()
                        action("2", "Compare the samples", "Use the same marker detection as a real photo.") {
                            Button("Load sample cards") { model.loadExample() }.buttonStyle(.borderedProminent)
                        }
                    } else {
                        action("1", "Take one photo", "Show the cards. Fit all screens in one shot with flash off.") {
                            Button(model.cardsVisible ? "Hide cards" : "Show cards") { model.toggleCards() }
                        }
                        Divider()
                        action("2", "Find the neutral patches", "Drop your photo here or open it from your Mac.") {
                            Button(model.photo == nil ? "Open photo…" : "Review photo") {
                                if model.photo == nil { model.pickPhoto() } else { model.page = .photo }
                            }.buttonStyle(.borderedProminent)
                        }
                    }
                }.surface().disabled(model.busy)
            }
        }
    }

    private var illustrationText: String {
        if model.readings.isEmpty && !model.sample && model.current.adjustments.isEmpty {
            return "Illustration of your display list. Open a photo to compare color casts."
        }
        let kind = model.originalIllustration ? "Before" : "Estimated result"
        if model.sample { return "\(kind)  ·  Illustration based on sample colors" }
        if !model.readings.isEmpty { return "\(kind)  ·  Illustration based on your gray samples" }
        return "\(kind)  ·  Illustration of adjustments on a neutral starting image"
    }

    private func action<Accessory: View>(_ step: String, _ title: String, _ text: String,
                                         @ViewBuilder accessory: () -> Accessory = { EmptyView() }) -> some View {
        HStack(spacing: 13) {
            Text(step).font(.system(.body, design: .rounded, weight: .bold))
                .frame(width: 28, height: 28).foregroundStyle(Color.accentColor)
                .background(Color.accentColor.opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            accessory().controlSize(.large)
        }
    }
}
