import SwiftUI
import ChordKit

struct PhotoPage: View {
    @ObservedObject var model: Workbench

    var body: some View {
        Heading(model.sample ? "Check the sample cards" : "Sample the gray patches",
                model.sample ? "These generated cards go through the same detector as your photo." :
                    "Use one photo of all the cards. The image stays in memory on this Mac.")
        if model.busy {
            VStack(spacing: 14) {
                ProgressView("Finding the large gray patches…")
                Button("Cancel") { model.forgetPhoto() }
            }.frame(maxWidth: .infinity, minHeight: 290)
        } else if let photo = model.photo {
            HStack {
                Text("\(model.readings.count) of \(model.monitors.count) sampled").font(.headline)
                Spacer()
                Button("Clear markers") { model.readings = [:]; model.selectedID = model.referenceID; model.notice = nil }
                    .disabled(model.previewing || model.active)
                Button("Close photo") { model.forgetPhoto(); model.notice = nil }
            }
            PhotoCanvas(model: model, photo: photo).frame(height: 286)
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(model.monitors) { monitor in
                        let reading = model.readings[monitor.id]
                        Button { model.selectedID = monitor.id } label: {
                            HStack(spacing: 7) {
                                LetterTag(letter: monitor.letter, reference: model.referenceID == monitor.id)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(monitor.name).fontWeight(.medium).lineLimit(1)
                                    if let rgb = reading?.rgb {
                                        Text("\(Int(rgb.r))  \(Int(rgb.g))  \(Int(rgb.b))")
                                            .font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
                                    } else { Text("Choose patch").font(.caption).foregroundStyle(.secondary) }
                                }
                            }
                            .frame(width: 135, alignment: .leading)
                            .padding(8).contentShape(Rectangle())
                            .background(.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10)
                                .strokeBorder(model.selectedID == monitor.id ? Color.accentColor : .clear, lineWidth: 2))
                        }.buttonStyle(.plain)
                            .accessibilityAddTraits(model.selectedID == monitor.id ? .isSelected : [])
                    }
                }
            }.scrollBounceBehavior(.basedOnSize)
            HStack {
                Toggle("Also dim brighter screens", isOn: $model.reduceBrightness)
                    .help("Reduce excess brightness where possible. A dim screen can’t be brightened in software.")
                Spacer()
                Button(model.readings.count == model.monitors.count ? "Calculate match" : "Match sampled screens") { model.suggest() }.buttonStyle(.borderedProminent).controlSize(.large)
                    .disabled(!model.canCalculate)
                    .help("Sample the reference and at least one other display. Screens without samples stay unchanged.")
            }.disabled(model.previewing || model.active)
            if model.readings.count < model.monitors.count {
                Text(model.readings[model.referenceID] == nil ? "Mark the reference screen first." :
                        "Sample at least one other display. Unmarked screens will stay unchanged.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        } else {
            VStack(spacing: 18) {
                Image(systemName: "photo.badge.plus").font(.system(size: 36, weight: .light)).foregroundStyle(.secondary)
                Text(model.sample ? "Explore the example" : "Drop a photo here")
                    .font(.title2.weight(.medium))
                Text(model.sample ? "Four generated displays, including a small prompter." : "HEIC, JPEG or PNG  ·  Up to 80 MB")
                    .foregroundStyle(.secondary)
                Button(model.sample ? "Load sample cards" : "Choose a photo…") { model.pickPhoto() }
                    .controlSize(.large).buttonStyle(.borderedProminent)
                    .disabled(model.active || model.previewing || model.monitors.count < 2)
            }
            .padding(34)
            .frame(maxWidth: .infinity)
            .background(.secondary.opacity(0.04), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.secondary.opacity(0.4),
                                                                       style: StrokeStyle(lineWidth: 1, dash: [5])))
            if model.active {
                Text("Pause the match before taking another photo. This keeps you from correcting the same tint twice.")
            } else if !model.sample {
                Text("Turn off flash. Frame the large gray patches on every screen and lower the exposure if any look white. A little room light helps avoid reflections.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct PhotoCanvas: View {
    @ObservedObject var model: Workbench
    let photo: Photo
    @State private var cursor: CGPoint?
    @State private var keyboardPoint = CGPoint(x: 0.5, y: 0.5)
    @FocusState private var focused: Bool

    var body: some View {
        GeometryReader { box in
            let scale = min(box.size.width / photo.size.width, box.size.height / photo.size.height)
            let w = photo.size.width * scale, h = photo.size.height * scale
            ZStack(alignment: .topLeading) {
                Image(decorative: photo.image, scale: 1).resizable().frame(width: w, height: h)
                ForEach(model.monitors) { monitor in
                    if let sample = model.readings[monitor.id] {
                        let selected = model.selectedID == monitor.id
                        Text(monitor.letter)
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .frame(width: 23, height: 23)
                            .foregroundStyle(selected ? Color.black : .white)
                            .background(selected ? Color.mintInk : .black.opacity(0.82), in: Circle())
                            .overlay(Circle().stroke(.white, lineWidth: 1.5))
                            .shadow(color: .black.opacity(0.6), radius: 2, y: 1)
                            .position(x: sample.point.x * w, y: sample.point.y * h)
                            .allowsHitTesting(false)
                    }
                }
                if let cursor {
                    magnifier(cursor, w: w, h: h)
                } else if focused {
                    Image(systemName: "plus.circle.fill").foregroundStyle(.white, Color.chord)
                        .position(x: keyboardPoint.x * w, y: keyboardPoint.y * h)
                }
            }
            .frame(width: w, height: h)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let point): cursor = point
                case .ended: cursor = nil
                }
            }
            .onTapGesture { location in
                model.mark(CGPoint(x: location.x / w, y: location.y / h))
            }
            .focusable()
            .focused($focused)
            .onKeyPress(keys: [.upArrow, .downArrow, .leftArrow, .rightArrow, .return, .space]) { key in
                let step = key.modifiers.contains(.shift) ? 0.05 : 0.005
                cursor = nil
                switch key.key {
                case .leftArrow: keyboardPoint.x = max(0, keyboardPoint.x - step)
                case .rightArrow: keyboardPoint.x = min(1, keyboardPoint.x + step)
                case .upArrow: keyboardPoint.y = max(0, keyboardPoint.y - step)
                case .downArrow: keyboardPoint.y = min(1, keyboardPoint.y + step)
                default: model.mark(keyboardPoint)
                }
                return .handled
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Photo, selecting \(model.selection?.name ?? "display")")
            .accessibilityHint("Use arrow keys to position the sample, Shift for larger steps, and Return to select.")
            .accessibilityValue("\(Int(keyboardPoint.x * 100)) percent across, \(Int(keyboardPoint.y * 100)) percent down")
            .position(x: box.size.width / 2, y: box.size.height / 2)
        }
        .background(Color(rgb: RGB(22, 24, 34)), in: RoundedRectangle(cornerRadius: 12))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func magnifier(_ point: CGPoint, w: CGFloat, h: CGFloat) -> some View {
        Image(decorative: photo.image, scale: 1)
            .resizable().frame(width: w * 3, height: h * 3)
            .offset(x: 42 - point.x * 3, y: 42 - point.y * 3)
            .frame(width: 84, height: 84, alignment: .topLeading)
            .background(.black)
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(.white, lineWidth: 2))
            .overlay(Image(systemName: "plus").foregroundStyle(.white).shadow(radius: 2))
            .shadow(radius: 4)
            .position(x: min(max(42, point.x), max(42, w - 42)), y: point.y < 110 ? point.y + 62 : point.y - 62)
            .allowsHitTesting(false)
    }
}
