import SwiftUI

/// What a moment of setup feels like: daylight when it is good, gold while waiting, overcast while working, ember when stuck.
enum SetupTone {
    case day, gold, cool, ember

    var rgb: (Double, Double, Double) {
        switch self {
        case .day: (1, 0.93, 0.78)
        case .gold: (1, 0.80, 0.50)
        case .cool: (0.80, 0.88, 1)
        case .ember: (1, 0.52, 0.44)
        }
    }
    var color: Color { Color(red: rgb.0, green: rgb.1, blue: rgb.2) }
}

/// The shaft of daylight under the window's own notch. The same light as on the desktop, drawn small.
struct SetupLight: View, Animatable {
    var power: Double          // 0 dark, 1 full
    var reach: Double          // 0 held up in the notch, 1 down to the floor
    var red: Double, green: Double, blue: Double
    var voice = 0.0            // Microphone level; not animated, it is already live
    var slit: CGFloat          // Half the width of the opening
    var top: CGFloat           // Where the opening is

    var animatableData: AnimatablePair<AnimatablePair<Double, Double>, AnimatablePair<Double, AnimatablePair<Double, Double>>> {
        get { .init(.init(power, reach), .init(red, .init(green, blue))) }
        set { (power, reach, red, green, blue) = (newValue.first.first, newValue.first.second, newValue.second.first, newValue.second.second.first, newValue.second.second.second) }
    }

    var body: some View {
        Canvas { g, size in
            let cx = size.width / 2
            let p = max(0, power) * (1 + 0.55 * voice), far = max(reach, 0.001) * (1 + 0.06 * voice)
            let tint = Color(red: red, green: green, blue: blue)
            let length = (size.height - top) * 1.2 * far
            let open = slit * (1 + 0.1 * voice)

            // Nothing above the opening, and a soft start just under it.
            g.clipToLayer { m in
                m.fill(Path(CGRect(x: 0, y: top, width: size.width, height: size.height - top)),
                       with: .linearGradient(Gradient(colors: [.clear, .white]), startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: top + 12)))
            }
            func shaft(_ half: CGFloat, _ spread: CGFloat, lean: CGFloat = 0) -> Path {
                var path = Path()
                path.move(to: CGPoint(x: cx - half, y: top - 4))
                path.addLine(to: CGPoint(x: cx + half, y: top - 4))
                path.addLine(to: CGPoint(x: cx + half + spread + lean, y: top + length))
                path.addLine(to: CGPoint(x: cx - half - spread + lean, y: top + length))
                path.closeSubpath()
                return path
            }
            func fall(_ a: Double) -> GraphicsContext.Shading {
                .linearGradient(Gradient(stops: [.init(color: tint.opacity(a), location: 0), .init(color: tint.opacity(a * 0.42), location: 0.36), .init(color: .clear, location: 1)]),
                                startPoint: CGPoint(x: cx, y: top), endPoint: CGPoint(x: cx, y: top + length))
            }
            var wide = g
            wide.addFilter(.blur(radius: 40))
            wide.fill(shaft(open * 0.9, 250 + 70 * far), with: fall(0.36 * p))
            var core = g
            core.addFilter(.blur(radius: 22))
            core.fill(shaft(open * 0.8, 110), with: fall(0.30 * p))
            var rays = g
            rays.addFilter(.blur(radius: 12))
            for (at, width, lean, a) in [(-0.62, 0.10, -150.0, 0.07), (-0.18, 0.16, -45.0, 0.05), (0.34, 0.08, 80.0, 0.08), (0.70, 0.13, 170.0, 0.05)] {
                var path = Path()
                let x = cx + open * at, w = open * width
                path.move(to: CGPoint(x: x - w, y: top - 4))
                path.addLine(to: CGPoint(x: x + w, y: top - 4))
                path.addLine(to: CGPoint(x: x + w * 2.6 + lean * far * 1.6, y: top + length * 0.9))
                path.addLine(to: CGPoint(x: x - w * 2.6 + lean * far * 1.6, y: top + length * 0.9))
                path.closeSubpath()
                rays.fill(path, with: fall(a * p))
            }
            var glow = g
            glow.addFilter(.blur(radius: 20))
            glow.fill(Path(ellipseIn: CGRect(x: cx - open * 1.05, y: top - 26, width: open * 2.1, height: 62)), with: .color(tint.opacity(0.42 * p)))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The notch at the top of the window, saying how things stand, as the real one will.
struct SetupNotch: View {
    var word: String
    var tone: SetupTone
    var contrast = false

    static let size = CGSize(width: 232, height: 36)

    var body: some View {
        ZStack(alignment: .bottom) {
            NotchShape(ear: 7, radius: 13).fill(.black)
                .overlay { if contrast { NotchShape(ear: 7, radius: 13).stroke(.white.opacity(0.7), lineWidth: 1.5) } }
            Text(word)
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(contrast ? .white : tone.color)
                .lineLimit(1)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.top, 1)
            LinearGradient(colors: [.clear, tone.color, tone.color, .clear], startPoint: .leading, endPoint: .trailing)
                .frame(width: Self.size.width - 34, height: 1.5)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .accessibilityElement()
        .accessibilityLabel("Status: \(word)")
    }
}

/// The buttons of setup: the notch's chips, sized for a window. The main one is filled with daylight.
struct SetupButton: ButtonStyle {
    var main = false
    var height: CGFloat = 40
    var contrast = false

    func makeBody(configuration c: Configuration) -> some View { Face(style: self, pressed: c.isPressed, label: c.label) }

    private struct Face: View {
        let style: SetupButton
        let pressed: Bool
        let label: Configuration.Label
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: style.height * 0.31, style: .continuous)
            label
                .font(.system(size: style.height >= 36 ? 14 : 12, weight: style.main ? .semibold : .medium))
                .foregroundStyle(style.main ? .black : .white.opacity(style.contrast ? 1 : 0.88))
                .lineLimit(1)
                .padding(.horizontal, style.height >= 36 ? (style.main ? 24 : 18) : 12)
                .frame(minWidth: style.main ? 132 : nil)
                .frame(height: style.height)
                .background(style.main ? AnyShapeStyle(style.contrast ? Color.white : SetupTone.day.color) : AnyShapeStyle(.white.opacity(0.11)), in: shape)
                .overlay { if style.contrast, !style.main { shape.strokeBorder(.white.opacity(0.7), lineWidth: 1) } }
                .opacity(!enabled ? (style.contrast ? 0.5 : 0.3) : pressed ? 0.6 : 1)
                .contentShape(Rectangle())
        }
    }
}

/// The microphone level, smoothed, for as long as the voice step is showing.
@MainActor final class SetupMeter: ObservableObject {
    @Published private(set) var level = 0.0
    private var timer: Timer?

    func start(_ read: @escaping @MainActor () -> Float) {
        stop()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let now = Double(min(max(read(), 0), 1))
                let next = self.level + (now - self.level) * (now > self.level ? 0.5 : 0.12)
                if abs(next - self.level) > 0.002 { self.level = next }
            }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        level = 0
    }
}
