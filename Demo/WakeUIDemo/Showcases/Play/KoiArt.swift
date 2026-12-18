import SwiftUI

/// A top-down fish in local length units. Each control point is attached to a
/// station along the backbone. Motion travels aft with increasing amplitude.
struct KoiArt: View {
    let fish: PondFish
    let length: Double

    var body: some View {
        Canvas { ctx, size in
            ctx.translateBy(x: size.width / 2, y: size.height / 2)
            ctx.rotate(by: .radians(fish.heading))
            ctx.scaleBy(x: length, y: length)
            for side in [-1.0, 1.0] {
                tail(&ctx, side)
                fin(&ctx, side)
            }
            bodyPaint(&ctx)
        }
        .frame(width: length * 1.31, height: length * 1.31)
    }

    private var pearl: Color { Color(red: 1, green: 0.97, blue: 0.88) }
    private var lacquer: Color { Color(red: 0.07, green: 0.12, blue: 0.21) }
    private var vermilion: Color {
        switch fish.id {
        case 1: Color(red: 0.98, green: 0.55, blue: 0.05)
        case 2: Color(red: 0.96, green: 0.17, blue: 0.095)
        default: Color(red: 1, green: 0.28, blue: 0.07)
        }
    }

    private func p(_ t: Double, _ w: Double = 0) -> CGPoint {
        let q = t - 0.24
        let phase = fish.phase - 5.6 * t
        let bend = q * q * (0.27 * sin(phase) + fish.turn * 0.13)
        let derivative = 2 * q * (0.27 * sin(phase) + fish.turn * 0.13) - q * q * 1.512 * cos(phase)
        let c = 1.0 / sqrt(1 + derivative * derivative)
        // Shorten the projection of the tail as it flexes off axis.
        let projection = 0.42 - t + (bend * bend) / max(0.2, t)
        return CGPoint(x: projection + w * derivative * c, y: bend + w * c)
    }

    var tailOffset: PlayVector { PlayVector(play: p(0.95)) }

    private func fin(_ ctx: inout GraphicsContext, _ s: Double) {
        let sweep = 0.045 * sin(fish.phase * 0.5 + s)
        let base = p(0.23, s * 0.08)
        let tip = p(0.43 + sweep, s * (0.26 - abs(sweep)))
        var wing = Path()
        wing.move(to: base)
        wing.addCurve(to: tip, control1: p(0.226, s * 0.18), control2: p(0.29 + sweep, s * 0.265))
        wing.addQuadCurve(to: p(0.32, s * 0.075), control: p(0.45 + sweep, s * 0.18))
        wing.closeSubpath()
        ctx.fill(wing, with: .linearGradient(
            Gradient(colors: [vermilion, pearl.opacity(0.94), pearl.opacity(0.47)]),
            startPoint: base, endPoint: tip))
        ctx.stroke(wing, with: .color(pearl.opacity(0.8)), lineWidth: 0.004)
        for i in 1..<9 {
            let u = Double(i) / 9
            var ray = Path()
            ray.move(to: base)
            ray.addQuadCurve(to: p(0.29 + u * (0.14 + sweep), s * (0.208 + u * 0.038 - abs(sweep))),
                             control: p(0.24 + u * 0.094, s * 0.175))
            ctx.stroke(ray, with: .color(vermilion.opacity(0.58)), lineWidth: 0.003)
        }
        var pelvic = Path()
        pelvic.move(to: p(0.45, s * 0.04))
        pelvic.addQuadCurve(to: p(0.63, s * 0.145), control: p(0.55, s * 0.145))
        pelvic.addQuadCurve(to: p(0.52, s * 0.025), control: p(0.62, s * 0.081))
        ctx.fill(pelvic, with: .color(pearl.opacity(0.88)))
    }

    private func tail(_ ctx: inout GraphicsContext, _ s: Double) {
        let root = p(0.65)
        let tip = p(s > 0 ? 0.975 : 1, s * 0.105)
        var lobe = Path()
        lobe.move(to: p(0.66, s * 0.026))
        lobe.addCurve(to: tip, control1: p(0.80, s * 0.02), control2: p(0.82, s * 0.16))
        lobe.addCurve(to: root, control1: p(0.92, s * 0.04), control2: p(0.76, -s * 0.06))
        lobe.closeSubpath()
        ctx.fill(lobe, with: .linearGradient(
            Gradient(colors: [vermilion, pearl, vermilion.opacity(0.82), pearl]),
            startPoint: root, endPoint: tip))
        ctx.stroke(lobe, with: .color(pearl.opacity(0.88)), lineWidth: 0.004)
        for i in 1..<7 {
            let u = Double(i) / 7
            var ray = Path()
            ray.move(to: p(0.72, s * 0.02))
            ray.addQuadCurve(to: p(0.87 + 0.095 * u, s * (0.06 + u * 0.043)),
                             control: p(0.81, s * (0.055 + (u - 0.5) * 0.055)))
            ctx.stroke(ray, with: .color(pearl.opacity(0.68)), lineWidth: 0.003)
        }
    }

    private func bodyPaint(_ ctx: inout GraphicsContext) {
        var body = Path()
        body.move(to: p(0))
        body.addCurve(to: p(0.24, 0.116), control1: p(0.011, 0.063), control2: p(0.118, 0.12))
        body.addCurve(to: p(0.74, 0.023), control1: p(0.45, 0.124), control2: p(0.62, 0.029))
        body.addQuadCurve(to: p(0.74, -0.023), control: p(0.79))
        body.addCurve(to: p(0.24, -0.116), control1: p(0.62, -0.029), control2: p(0.45, -0.124))
        body.addCurve(to: p(0), control1: p(0.118, -0.12), control2: p(0.011, -0.063))
        body.closeSubpath()
        ctx.fill(body, with: .color(fish.id == 1 ? .yellow : pearl))
        var pigment = ctx
        pigment.clip(to: body)

        func spot(_ t: Double, _ v: Double, _ rx: Double, _ ry: Double, _ color: Color) {
            var path = Path()
            for i in 0..<28 {
                let a = Double(i) * .pi / 14
                let waviness = 1 + 0.13 * cos(5 * a + v * 5) + 0.09 * sin(3 * a + t * 15)
                let point = p(t + rx * cos(a) * waviness, v + ry * sin(a) * waviness)
                if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            path.closeSubpath()
            pigment.fill(path, with: .color(color))
        }
        switch fish.id {
        case 1:
            spot(0.55, 0.02, 0.29, 0.11, vermilion)
            spot(0.12, 0, 0.07, 0.083, vermilion)
            spot(0.31, -0.067, 0.083, 0.05, pearl)
            spot(0.35, 0.02, 0.042, 0.024, lacquer)
        case 2:
            spot(0.31, -0.014, 0.12, 0.117, lacquer)
            spot(0.59, 0.025, 0.11, 0.08, lacquer)
            spot(0.093, 0, 0.065, 0.064, vermilion)
            spot(0.36, 0.044, 0.085, 0.076, vermilion)
            spot(0.55, -0.036, 0.05, 0.04, vermilion)
        default:
            spot(0.10, 0, 0.075, 0.071, vermilion)
            spot(0.31, 0.042, 0.131, 0.105, vermilion)
            spot(0.48, -0.04, 0.074, 0.073, vermilion)
            spot(0.65, 0.01, 0.047, 0.079, vermilion)
            spot(0.25, -0.064, 0.044, 0.051, lacquer)
            spot(0.36, 0.021, 0.041, 0.031, lacquer)
            spot(0.48, 0.068, 0.035, 0.053, lacquer)
            spot(0.47, -0.01, 0.01, 0.015, lacquer)
        }

        // Small overlapping arcs catch light across the scales.
        var scales = Path()
        for row in 0..<16 {
            for col in -3...3 {
                let t = 0.248 + Double(row) * 0.026 + (col.isMultiple(of: 2) ? 0.013 : 0)
                let w = Double(col) * 0.033
                scales.move(to: p(t, w - 0.018))
                scales.addQuadCurve(to: p(t, w + 0.018), control: p(t + 0.034, w))
            }
        }
        pigment.stroke(scales, with: .color(.white.opacity(0.34)), lineWidth: 0.003)
        pigment.fill(body, with: .linearGradient(
            Gradient(colors: [lacquer.opacity(0.38), .clear, .white.opacity(0.18), .clear, lacquer.opacity(0.45)]),
            startPoint: p(0.3, -0.126), endPoint: p(0.3, 0.126)))
        var crest = Path()
        crest.move(to: p(0.25))
        crest.addQuadCurve(to: p(0.55), control: p(0.41, -0.032))
        crest.addQuadCurve(to: p(0.25), control: p(0.45, 0.014))
        ctx.fill(crest, with: .color(.white.opacity(0.58)))
        for s in [-1.0, 1.0] {
            var gill = Path()
            gill.move(to: p(0.16, 0.103*s))
            gill.addQuadCurve(to: p(0.20, s*0.029), control: p(0.22, s*0.081))
            ctx.stroke(gill, with: .color(lacquer.opacity(0.35)), lineWidth: 0.004)
            var barb = Path()
            barb.move(to: p(0.013, s * 0.026))
            barb.addQuadCurve(to: p(0.033, s * 0.079), control: p(-0.011, s * 0.074))
            ctx.stroke(barb, with: .color(pearl.opacity(0.8)), lineWidth: 0.005)
            let eye = p(0.097, s * 0.082)
            func dot(_ r: Double, _ color: Color, _ d: Double = 0) {
                ctx.fill(Path(ellipseIn: CGRect(x: eye.x-r+d, y: eye.y-r+d, width: r*2, height: r*2)),
                         with: .color(color))
            }
            dot(0.022, pearl)
            dot(0.0175, lacquer)
            dot(0.012, .black)
            dot(0.005, .white, -0.005)
        }
    }
}
