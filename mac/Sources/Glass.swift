import SwiftUI

/// Liquid Glass on macOS 26 and later, a plain material before that. Following Apple's guidance it is
/// used only for floating controls, never for backgrounds, and never on top of other glass.
extension View {
    @ViewBuilder func glass<S: Shape>(_ shape: S, clear: Bool = false, tint: Color? = nil) -> some View {
        if #available(macOS 26, *) {
            glassEffect((clear ? Glass.clear : .regular).tint(tint).interactive(), in: shape)
        } else {
            background(shape.fill(tint ?? .clear)).background(shape.fill(.ultraThinMaterial)).overlay(shape.stroke(.white.opacity(0.2)))
        }
    }
    @ViewBuilder func prominentButton() -> some View {
        if #available(macOS 26, *) { buttonStyle(.glassProminent) } else { buttonStyle(.borderedProminent) }
    }
}

/// Glass can't sample other glass, so neighbouring pieces share one container.
struct GlassGroup<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        if #available(macOS 26, *) { GlassEffectContainer(spacing: 4) { content } } else { content }
    }
}

/// The picture behind the glass in the window: colour and fine lines for it to bend.
struct Aurora: View {
    var body: some View {
        Canvas { g, size in
            let all = CGRect(origin: .zero, size: size)
            g.fill(Path(all), with: .linearGradient(Gradient(colors: [Color(red: 0.06, green: 0.07, blue: 0.26), Color(red: 0.24, green: 0.10, blue: 0.42), Color(red: 0.86, green: 0.36, blue: 0.42)]),
                                                    startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height)))
            for (x, y, r, c) in [(0.15, 0.1, 0.55, Color.cyan), (0.85, 0.15, 0.5, .purple), (0.1, 0.95, 0.5, .blue), (0.7, 0.9, 0.55, .orange), (0.5, 0.5, 0.35, .pink)] {
                let p = CGPoint(x: x * size.width, y: y * size.height)
                g.fill(Path(all), with: .radialGradient(Gradient(colors: [c.opacity(0.65), .clear]), center: p, startRadius: 0, endRadius: r * size.width))
            }
            for i in 0..<16 {
                var line = Path()
                for s in 0...80 {
                    let t = Double(s) / 80, y = (Double(i) / 15 + 0.09 * sin(t * 6 + Double(i) * 0.35)) * size.height
                    let p = CGPoint(x: t * size.width, y: y)
                    s == 0 ? line.move(to: p) : line.addLine(to: p)
                }
                g.stroke(line, with: .color(.white.opacity(0.22)), lineWidth: 1.2)
            }
        }
    }
}
