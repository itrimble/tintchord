import SwiftUI
import ChordKit

extension Color {
    init(rgb: RGB) {
        self.init(.sRGB, red: rgb.r / 255, green: rgb.g / 255, blue: rgb.b / 255)
    }
    static let chord = Color(red: 0.26, green: 0.32, blue: 0.82)
    static let mintInk = Color(red: 0.32, green: 0.91, blue: 0.8)
}

/// One continuous illustration, clipped to each monitor. Normalizing relative
/// to the brightest sample keeps the estimated color casts visible together.
struct Panorama: View {
    @ObservedObject var model: Workbench
    var compact = false

    private var monitors: [Monitor] { model.monitors }
    private var colors: [RGB] {
        let values = monitors.enumerated().map { index, display in
            let rgb = model.readings[display.id]?.rgb ?? (model.sample ? CardArt.exampleColors[index] : .gray)
            let adjustment = model.adjustments[display.id] ?? .neutral
            return model.originalIllustration ? rgb : adjustment.estimate(rgb)
        }
        let maximum = max(1, values.map(\.peak).max() ?? 1)
        return values.map { rgb in rgb.map { min(255, 255 * $0 / maximum) } }
    }

    var body: some View {
        let tint = colors
        GeometryReader { proxy in
            let count = CGFloat(max(monitors.count, 1))
            let spacing: CGFloat = 7
            let available = proxy.size.width - 32
            let width = min(max((available - (count - 1) * spacing) / count, 104), compact ? 197 : 270)
            let height = min(width * 0.63, proxy.size.height - 66)
            let total = (width + spacing) * count - spacing
            ScrollView(.horizontal) {
                HStack(spacing: spacing) {
                    ForEach(Array(monitors.enumerated()), id: \.element.id) { index, monitor in
                        VStack(spacing: 0) {
                            Landscape()
                                .frame(width: total, height: height)
                                .offset(x: -CGFloat(index) * (width + spacing))
                                .frame(width: width, height: height, alignment: .leading)
                                .clipped()
                                .colorMultiply(Color(rgb: tint[index]))
                                .overlay(alignment: .bottom) {
                                    HStack(spacing: 0) {
                                        ForEach([0.22, 0.44, 0.66, 0.88, 1.0], id: \.self) { value in
                                            Color(rgb: tint[index].map { $0 * value })
                                        }
                                    }
                                    .frame(height: 11)
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(.black, lineWidth: 3))
                                .overlay(RoundedRectangle(cornerRadius: 7).stroke(.white.opacity(0.4), lineWidth: 0.75))
                                .shadow(color: .black.opacity(0.23), radius: 6, y: 5)
                            Rectangle().fill(LinearGradient(colors: [.gray.opacity(0.55), .white.opacity(0.7)],
                                                             startPoint: .top, endPoint: .bottom))
                                .frame(width: width * 0.17, height: 11)
                            Capsule().fill(.white.opacity(0.72)).frame(width: width * 0.4, height: 3)
                            HStack(spacing: 4) {
                                if model.referenceID == monitor.id { Image(systemName: "star.fill").font(.caption2) }
                                Text(monitor.letter).fontWeight(.bold)
                                if width > 125 && !compact {
                                    Text(monitor.name).lineLimit(1)
                                }
                            }
                            .frame(maxWidth: width)
                            .font(.caption)
                            .foregroundStyle(model.referenceID == monitor.id ? Color.mintInk : .white.opacity(0.85))
                            .padding(.top, 8)
                        }
                    }
                }
                .frame(minWidth: available, minHeight: proxy.size.height)
                .padding(.horizontal, 16)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(LinearGradient(colors: [Color(rgb: RGB(38, 42, 71)), Color(rgb: RGB(15, 16, 34))],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Panoramic illustration across \(monitors.count) displays. \(model.originalIllustration ? "Before" : "Estimated match").")
    }
}

private struct Landscape: View {
    var body: some View {
        Canvas { context, size in
            func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: size.width * x, y: size.height * y) }
            func gradient(_ colors: [RGB], _ y0: Double, _ y1: Double) -> GraphicsContext.Shading {
                .linearGradient(Gradient(colors: colors.map { Color(rgb: $0) }), startPoint: p(0, y0), endPoint: p(0, y1))
            }
            let rect = Path(CGRect(origin: .zero, size: size))
            context.fill(rect, with: gradient([RGB(45, 51, 137), RGB(132, 115, 200), RGB(245, 150, 160),
                                               RGB(255, 207, 131), RGB(250, 158, 132)], 0, 0.78))
            let center = p(0.618, 0.45)
            let diameter = size.height * 0.29
            context.fill(rect, with: .radialGradient(Gradient(colors: [.orange.opacity(0.82), .orange.opacity(0)]),
                                                     center: center, startRadius: 0, endRadius: diameter * 2.45))
            context.fill(Path(ellipseIn: CGRect(x: center.x - diameter / 2, y: center.y - diameter / 2,
                                                width: diameter, height: diameter)),
                         with: .color(Color(rgb: RGB(255, 243, 210))))
            func ridge(_ points: [(Double, Double)], _ color: RGB, opacity: Double = 1) {
                var path = Path()
                path.move(to: p(0, 1))
                for (x, y) in points { path.addLine(to: p(x, y)) }
                path.addLine(to: p(1, 1))
                path.closeSubpath()
                context.fill(path, with: .color(Color(rgb: color).opacity(opacity)))
            }
            ridge([(0,0.36),(0.09,0.58),(0.18,0.43),(0.26,0.57),(0.34,0.4),(0.39,0.51),(0.42,0.49),
                   (0.49,0.59),(0.55,0.53),(0.63,0.63),(0.7,0.47),(0.78,0.56),(0.92,0.21),(1,0.37)],
                  RGB(132, 83, 159), opacity: 0.64)
            ridge([(0,0.53),(0.08,0.36),(0.12,0.51),(0.15,0.46),(0.21,0.61),(0.36,0.69),(0.46,0.56),
                   (0.53,0.66),(0.65,0.71),(0.72,0.58),(0.79,0.46),(0.86,0.58),(0.95,0.47),(1,0.32)],
                  RGB(87, 76, 151))
            let water = Path(CGRect(origin: p(0, 0.7), size: CGSize(width: size.width, height: size.height * 0.3)))
            context.fill(water, with: gradient([RGB(242, 157, 157), RGB(109, 119, 189), RGB(54, 53, 134)], 0.7, 1))
            for i in 0..<13 {
                let w = diameter * (0.14 + 0.36 * abs(cos(Double(i) * 4.49)))
                let origin = CGPoint(x: center.x + sin(Double(i) * 2.93) * 6 - w / 2,
                                     y: size.height * (0.7 + Double(i) * 0.016))
                context.fill(Path(CGRect(origin: origin, size: CGSize(width: w, height: 1))),
                             with: .color(.yellow.opacity(0.66 - Double(i) * 0.04)))
            }
            ridge([(0,0.47),(0.1,0.61),(0.15,0.7),(0.23,0.75),(0.35,0.79),(0.39,0.83),(0.48,0.87),
                   (0.69,0.99),(0.84,0.76),(0.91,0.66),(1,0.5)], RGB(43, 48, 105))
            ridge([(0,0.64),(0.1,0.76),(0.22,0.86),(0.35,0.92),(0.57,1),(0.74,1),(0.9,0.82),(1,0.67)],
                  RGB(29, 32, 81))
        }
    }
}
