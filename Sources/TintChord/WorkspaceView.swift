import SwiftUI
import ChordKit

struct WorkspaceView: View {
    @ObservedObject var model: Workbench
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 222)
            VStack(spacing: 0) {
                toolbar.padding(.horizontal, 26).frame(height: 68)
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: model.page == .tune || model.page == .photo ? 14 : 18) {
                        switch model.page {
                        case .overview: Overview(model: model)
                        case .photo: PhotoPage(model: model)
                        case .tune: TunePage(model: model)
                        case .settings: SettingsPage(model: model)
                        case .help: GuidePage(model: model)
                        }
                    }
                    .padding(.horizontal, 30)
                    .padding(.vertical, 23)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .id(model.page)
                }
                .scrollBounceBehavior(.basedOnSize)
                if let notice = model.notice { MessageBar(notice: notice) { model.notice = nil } }
                Divider()
                PlaybackBar(model: model)
                    .padding(.horizontal, 24)
                    .frame(minHeight: 66)
                    .background(.regularMaterial)
            }
            .background(scheme == .dark ? Color(rgb: RGB(28, 29, 36)) : Color(rgb: RGB(246, 247, 250)))
        }
        .frame(minWidth: 892, minHeight: 524)
        .ignoresSafeArea()
        .alert("Remove the saved match?", isPresented: $model.showForget) {
            Button("Cancel", role: .cancel) {}
            Button("Remove Match", role: .destructive) { model.forgetMatch() }
        } message: { Text("TintChord will restore the colors it changed and forget your saved adjustments.") }
        .alert("Change the reference?", isPresented: $model.showChangeReference) {
            Button("Cancel", role: .cancel) {}
            Button("Change Reference") { model.chooseReference(model.pendingReference, confirmed: true) }
        } message: { Text("This clears the edits in this window. Your saved match stays available until you keep a new one.") }
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            guard let provider = providers.first, !model.sample, !model.previewing else { return false }
            provider.loadDataRepresentation(forTypeIdentifier: "public.file-url") { data, _ in
                if let data, let url = URL(dataRepresentation: data, relativeTo: nil), url.isFileURL {
                    Task { @MainActor in model.open(url) }
                }
            }
            return true
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                AppIcon().frame(width: 40, height: 40)
                Text("TintChord").font(.system(size: 22, weight: .semibold, design: .rounded))
            }.padding(.top, 38).padding(.leading, 5)
            if model.sample {
                Label("Sample setup", systemImage: "sparkles.rectangle.stack")
                    .font(.callout.weight(.semibold)).foregroundStyle(Color.mintInk)
                    .padding(.horizontal, 10)
            }
            VStack(spacing: 3) {
                HStack {
                    Text("DISPLAYS").font(.system(size: 10.5, weight: .bold)).tracking(1)
                    Spacer()
                    if !model.sample {
                        Button { model.refresh(force: true) } label: { Image(systemName: "arrow.clockwise") }
                            .buttonStyle(.plain)
                            .help("Rescan connected displays")
                            .accessibilityLabel("Rescan connected displays")
                            .disabled(model.previewing || model.busy)
                    }
                }.padding(.horizontal, 10).padding(.bottom, 7).foregroundStyle(.white.opacity(0.68))
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(model.monitors) { display in monitorRow(display) }
                    }
                }.scrollBounceBehavior(.basedOnSize)
            }
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 4) {
                sideButton(.help)
                sideButton(.settings)
                Divider().overlay(.white.opacity(0.12)).padding(.vertical, 6)
                Button {
                    model.configure(sample: !model.sample)
                } label: {
                    Label(model.sample ? "Use my displays" : "Try sample setup",
                          systemImage: model.sample ? "display" : "play.circle")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 7).padding(.horizontal, 9).contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .disabled(!model.sample && (model.previewing || model.active || model.needsRecovery))
                    .help(!model.sample && model.active ? "Pause the match first." : "Explore four sample displays without changing your screens.")
            }.foregroundStyle(.white.opacity(0.9)).font(.body.weight(.medium))
        }
        .padding(.horizontal, 13)
        .padding(.bottom, 20)
        .foregroundStyle(.white)
        .background(LinearGradient(colors: [Color(rgb: RGB(36, 37, 67)), Color(rgb: RGB(20, 22, 43))],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
        .environment(\.colorScheme, .dark)
    }

    private func sideButton(_ page: Page) -> some View {
        Button {
            model.page = page
        } label: {
            Label(page.rawValue, systemImage: page.symbol)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 8).padding(.horizontal, 9)
                .background(.white.opacity(model.page == page ? 0.14 : 0), in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private func monitorRow(_ display: Monitor) -> some View {
        let isReference = display.id == model.referenceID
        let selected = [.tune, .photo].contains(model.page) && display.id == model.selectedID
        let changed = model.current.adjustments[display.id] != nil
        return Button {
            model.select(display.id)
        } label: {
            HStack(spacing: 10) {
                LetterTag(letter: display.letter, reference: isReference)
                VStack(alignment: .leading, spacing: 3) {
                    Text(display.name).font(.body.weight(.semibold)).lineLimit(1).truncationMode(.middle)
                    HStack(spacing: 4) {
                        if isReference { Image(systemName: "star.fill").font(.system(size: 9)) }
                        Text(isReference ? "Reference" : display.detail)
                    }
                    .font(.caption)
                    .foregroundStyle(isReference ? Color.mintInk : .white.opacity(0.73))
                }
                Spacer(minLength: 0)
                if let reading = model.readings[display.id] {
                    Circle().fill(Color(rgb: reading.rgb)).frame(width: 12, height: 12)
                        .overlay(Circle().strokeBorder(.white.opacity(0.4)))
                } else if changed { Image(systemName: "slider.horizontal.3").font(.caption) }
            }
            .padding(.vertical, 10).padding(.horizontal, 10)
            .background(.white.opacity(selected ? 0.15 : 0), in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("\(display.letter) · \(display.name) · \(display.detail)")
        .accessibilityLabel("\(display.letter), \(display.name), \(isReference ? "Reference" : display.detail)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var toolbar: some View {
        HStack(spacing: 15) {
            HStack(spacing: 3) {
                ForEach([Page.overview, .photo, .tune], id: \.self) { item in
                    let current = item == model.page
                    Button { model.page = item } label: {
                        Label(item.rawValue, systemImage: item.symbol)
                            .font(.body.weight(.medium)).padding(.horizontal, 13).padding(.vertical, 8)
                            .background(current ? Color(nsColor: .controlBackgroundColor) : .clear,
                                        in: RoundedRectangle(cornerRadius: 7))
                            .shadow(color: .black.opacity(current ? 0.07 : 0), radius: 2, y: 1)
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(current ? .isSelected : [])
                }
            }.padding(3).background(.secondary.opacity(0.105), in: RoundedRectangle(cornerRadius: 10))
            Spacer(minLength: 3)
            if !model.sample {
                Button { model.toggleCards() } label: {
                    Label(model.cardsVisible ? "Hide cards" : "Show cards", systemImage: "rectangle.split.3x1")
                }
                .controlSize(.large)
                .keyboardShortcut("k", modifiers: .command)
                .help("Show the same comparison card on each screen. Close any card to dismiss them all.")
            } else {
                Label("No display changes", systemImage: "shield.checkered").font(.callout).foregroundStyle(.secondary)
            }
        }
    }
}

struct LetterTag: View {
    let letter: String
    var reference = false
    var body: some View {
        Text(letter).font(.system(.body, design: .rounded, weight: .bold))
            .frame(width: 29, height: 29)
            .foregroundStyle(reference ? Color(rgb: RGB(19, 58, 61)) : .white)
            .background(reference ? Color.mintInk : Color(rgb: RGB(76, 82, 123)), in: RoundedRectangle(cornerRadius: 8))
    }
}

struct AppIcon: View {
    var body: some View {
        Image(nsImage: NSApplication.shared.applicationIconImage).resizable().aspectRatio(contentMode: .fit).accessibilityHidden(true)
    }
}

struct Heading: View {
    let title: String
    let detail: String
    init(_ title: String, _ detail: String) { self.title = title; self.detail = detail }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 26, weight: .semibold, design: .rounded)).accessibilityAddTraits(.isHeader)
            Text(detail).font(.system(size: 14)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct MessageBar: View {
    let notice: Notice
    let dismiss: () -> Void
    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: notice.problem ? "exclamationmark.triangle.fill" : "info.circle")
                .foregroundStyle(notice.problem ? Color.orange : .secondary)
            Text(notice.text).font(.callout).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button(action: dismiss) { Image(systemName: "xmark.circle.fill") }
                .accessibilityLabel("Dismiss message").foregroundStyle(.secondary).buttonStyle(.plain)
        }
        .padding(.horizontal, 25).padding(.vertical, 10)
        .background(notice.problem ? Color.orange.opacity(0.12) : Color.blue.opacity(0.06))
    }
}

extension View {
    func surface() -> some View {
        self.padding(16).background(Color(nsColor: .controlBackgroundColor).opacity(0.77),
                                    in: RoundedRectangle(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(.primary.opacity(0.09)))
    }
}
