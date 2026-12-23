import TodoCore
import SwiftUI

struct ListBackgroundView: View {
    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height

            let sky = Gradient(colors: [
                Color(red: 0.13, green: 0.32, blue: 0.45),
                Color(red: 0.19, green: 0.44, blue: 0.58),
                Color(red: 0.38, green: 0.63, blue: 0.72),
                Color(red: 0.72, green: 0.84, blue: 0.82),
                Color(red: 0.97, green: 0.92, blue: 0.76)
            ])
            context.fill(
                Path(CGRect(origin: .zero, size: size)),
                with: .linearGradient(sky,
                                      startPoint: .zero,
                                      endPoint: CGPoint(x: w * 0.55, y: h * 0.68))
            )

            var generator = SeededGenerator(seed: 20261222)
            for _ in 0..<80 {
                let x = CGFloat.random(in: 0...w, using: &generator)
                let y = CGFloat.random(in: 0...(h * 0.42), using: &generator)
                let r = CGFloat.random(in: 0.5...1.6, using: &generator)
                let alpha = Double.random(in: 0.18...0.65, using: &generator)
                let dot = Path(ellipseIn: CGRect(x: x, y: y, width: r, height: r))
                context.fill(dot, with: .color(.white.opacity(alpha)))
            }

            let glow = Gradient(colors: [
                Color(red: 1.0, green: 0.93, blue: 0.72).opacity(0.85),
                Color(red: 1.0, green: 0.93, blue: 0.72).opacity(0.0)
            ])
            let glowRect = CGRect(x: w * 0.05, y: h * 0.45, width: w * 0.9, height: h * 0.28)
            context.fill(Path(ellipseIn: glowRect),
                         with: .radialGradient(glow,
                                               center: CGPoint(x: glowRect.midX, y: glowRect.midY),
                                               startRadius: 2,
                                               endRadius: w * 0.45))

            // 远山
            var far = Path()
            far.move(to: CGPoint(x: 0, y: h * 0.60))
            far.addCurve(to: CGPoint(x: w * 0.16, y: h * 0.55),
                         control1: CGPoint(x: w * 0.05, y: h * 0.57),
                         control2: CGPoint(x: w * 0.10, y: h * 0.54))
            far.addCurve(to: CGPoint(x: w * 0.34, y: h * 0.58),
                         control1: CGPoint(x: w * 0.22, y: h * 0.53),
                         control2: CGPoint(x: w * 0.28, y: h * 0.60))
            far.addCurve(to: CGPoint(x: w * 0.55, y: h * 0.56),
                         control1: CGPoint(x: w * 0.42, y: h * 0.56),
                         control2: CGPoint(x: w * 0.48, y: h * 0.54))
            far.addCurve(to: CGPoint(x: w * 0.78, y: h * 0.60),
                         control1: CGPoint(x: w * 0.64, y: h * 0.57),
                         control2: CGPoint(x: w * 0.70, y: h * 0.61))
            far.addCurve(to: CGPoint(x: w, y: h * 0.57),
                         control1: CGPoint(x: w * 0.86, y: h * 0.57),
                         control2: CGPoint(x: w * 0.93, y: h * 0.54))
            far.addLine(to: CGPoint(x: w, y: h))
            far.addLine(to: CGPoint(x: 0, y: h))
            far.closeSubpath()
            context.fill(far, with: .linearGradient(
                Gradient(colors: [
                    Color(red: 0.24, green: 0.42, blue: 0.54),
                    Color(red: 0.16, green: 0.30, blue: 0.43)
                ]),
                startPoint: CGPoint(x: 0, y: h * 0.53),
                endPoint: CGPoint(x: 0, y: h * 0.75)))

            // 中景沙丘
            var mid = Path()
            mid.move(to: CGPoint(x: 0, y: h * 0.68))
            mid.addCurve(to: CGPoint(x: w * 0.30, y: h * 0.64),
                         control1: CGPoint(x: w * 0.10, y: h * 0.65),
                         control2: CGPoint(x: w * 0.20, y: h * 0.61))
            mid.addCurve(to: CGPoint(x: w * 0.62, y: h * 0.72),
                         control1: CGPoint(x: w * 0.44, y: h * 0.67),
                         control2: CGPoint(x: w * 0.52, y: h * 0.75))
            mid.addCurve(to: CGPoint(x: w, y: h * 0.68),
                         control1: CGPoint(x: w * 0.75, y: h * 0.69),
                         control2: CGPoint(x: w * 0.88, y: h * 0.65))
            mid.addLine(to: CGPoint(x: w, y: h))
            mid.addLine(to: CGPoint(x: 0, y: h))
            mid.closeSubpath()
            context.fill(mid, with: .linearGradient(
                Gradient(colors: [
                    Color(red: 0.20, green: 0.36, blue: 0.48),
                    Color(red: 0.12, green: 0.24, blue: 0.36)
                ]),
                startPoint: CGPoint(x: 0, y: h * 0.62),
                endPoint: CGPoint(x: 0, y: h * 0.85)))

            // 近景沙丘
            var near = Path()
            near.move(to: CGPoint(x: 0, y: h * 0.80))
            near.addCurve(to: CGPoint(x: w * 0.36, y: h * 0.78),
                          control1: CGPoint(x: w * 0.12, y: h * 0.78),
                          control2: CGPoint(x: w * 0.24, y: h * 0.74))
            near.addCurve(to: CGPoint(x: w * 0.72, y: h * 0.87),
                          control1: CGPoint(x: w * 0.52, y: h * 0.83),
                          control2: CGPoint(x: w * 0.60, y: h * 0.90))
            near.addCurve(to: CGPoint(x: w, y: h * 0.82),
                          control1: CGPoint(x: w * 0.86, y: h * 0.84),
                          control2: CGPoint(x: w * 0.93, y: h * 0.80))
            near.addLine(to: CGPoint(x: w, y: h))
            near.addLine(to: CGPoint(x: 0, y: h))
            near.closeSubpath()
            context.fill(near, with: .linearGradient(
                Gradient(colors: [
                    Color(red: 0.15, green: 0.28, blue: 0.41),
                    Color(red: 0.07, green: 0.15, blue: 0.25)
                ]),
                startPoint: CGPoint(x: 0, y: h * 0.76),
                endPoint: CGPoint(x: 0, y: h)))

            // 沙丘纹理
            var ridges = Path()
            ridges.move(to: CGPoint(x: w * 0.08, y: h * 0.86))
            ridges.addCurve(to: CGPoint(x: w * 0.42, y: h * 0.91),
                            control1: CGPoint(x: w * 0.20, y: h * 0.89),
                            control2: CGPoint(x: w * 0.30, y: h * 0.93))
            ridges.move(to: CGPoint(x: w * 0.52, y: h * 0.94))
            ridges.addCurve(to: CGPoint(x: w * 0.90, y: h * 0.92),
                            control1: CGPoint(x: w * 0.64, y: h * 0.92),
                            control2: CGPoint(x: w * 0.78, y: h * 0.95))
            context.stroke(ridges, with: .color(.white.opacity(0.16)), lineWidth: 1)
        }
        .ignoresSafeArea()
    }
}

private struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state
    }
}
