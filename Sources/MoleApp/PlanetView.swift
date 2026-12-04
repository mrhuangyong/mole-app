import SwiftUI

/// Stylized rotating planet used on the clean / optimize hero and progress screens.
/// Earth: blue ocean + green landmasses. Mercury: gray with craters.
struct PlanetView: View {
    enum Style { case earth, mercury }
    var style: Style = .earth
    var diameter: CGFloat = 240

    @State private var angle: Double = 0

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                let radius = min(size.width, size.height) / 2
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let circle = Path(ellipseIn: CGRect(
                    x: center.x - radius, y: center.y - radius,
                    width: radius * 2, height: radius * 2
                ))

                // Base sphere.
                let base = style == .earth
                    ? Color(red: 0.16, green: 0.38, blue: 0.72)
                    : Color(red: 0.62, green: 0.60, blue: 0.58)
                context.fill(circle, with: .color(base))

                // Rotating surface features, clipped to the sphere.
                context.clip(to: circle)
                let rotation = (t * 0.05).truncatingRemainder(dividingBy: 1)
                for blob in surfaceBlobs {
                    let x = wrap(blob.x + rotation)
                    let px = center.x + (x - 0.5) * 2.4 * radius
                    let py = center.y + (blob.y - 0.5) * 1.8 * radius
                    let w = blob.w * radius * 1.6
                    let h = blob.h * radius * 1.6
                    let rect = CGRect(x: px - w / 2, y: py - h / 2, width: w, height: h)
                    if style == .earth {
                        context.fill(Path(ellipseIn: rect), with: .color(Color(red: 0.30, green: 0.52, blue: 0.26).opacity(0.9)))
                    } else {
                        context.fill(Path(ellipseIn: rect), with: .color(Color(red: 0.45, green: 0.43, blue: 0.41).opacity(0.7)))
                        context.fill(Path(ellipseIn: rect.insetBy(dx: w * 0.25, dy: h * 0.25)),
                                     with: .color(Color(red: 0.55, green: 0.53, blue: 0.51).opacity(0.6)))
                    }
                }

                // Sphere shading: light from top-left, dark rim bottom-right.
                let shade = Gradient(stops: [
                    .init(color: Color.white.opacity(0.28), location: 0),
                    .init(color: Color.clear, location: 0.45),
                    .init(color: Color.black.opacity(0.55), location: 1),
                ])
                context.fill(circle, with: .linearGradient(
                    shade,
                    startPoint: CGPoint(x: center.x - radius, y: center.y - radius),
                    endPoint: CGPoint(x: center.x + radius, y: center.y + radius)
                ))
            }
        }
        .frame(width: diameter, height: diameter)
        .shadow(color: .black.opacity(0.45), radius: 24, y: 8)
    }

    private func wrap(_ v: Double) -> Double {
        var x = v
        while x > 1 { x -= 1 }
        while x < 0 { x += 1 }
        return x
    }

    /// Deterministic pseudo-random surface blobs.
    private var surfaceBlobs: [(x: Double, y: Double, w: Double, h: Double)] {
        var blobs: [(Double, Double, Double, Double)] = []
        var seed: UInt64 = style == .earth ? 0x5EED : 0xC0FFEE
        func next() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double((seed >> 33) % 1000) / 1000.0
        }
        let count = style == .earth ? 7 : 10
        for _ in 0..<count {
            blobs.append((next(), next(), 0.18 + next() * 0.3, 0.14 + next() * 0.24))
        }
        return blobs
    }
}