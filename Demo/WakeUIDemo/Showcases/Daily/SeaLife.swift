import SwiftUI

/// All silhouettes share a 320-point artboard. Drawing just the animal keeps
/// the bloom outside its collision mask when the contour is captured.
struct SeaLife: View {
    let zone: DiveZone
    let time: Double

    private let night = Color(red: 0.01, green: 0.04, blue: 0.13)
    private let azure = Color(red: 0.02, green: 0.37, blue: 0.73)
    private let violet = Color(red: 0.40, green: 0.20, blue: 0.90)

    var body: some View {
        Canvas { g, size in
            g.scaleBy(x: size.width / 320, y: size.height / 320)
            switch zone {
            case .shallows: ray(&g)
            case .bloom: jelly(&g)
            case .drift: squid(&g)
            case .lantern: angler(&g)
            case .garden: garden(&g)
            }
        }
    }

    private func pt(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }

    private func shade(_ g: inout GraphicsContext, _ path: Path, _ colors: [Color]) {
        let rect = path.boundingRect
        let ramp = GraphicsContext.Shading.linearGradient(
            Gradient(colors: colors), startPoint: pt(rect.midX, rect.minY), endPoint: pt(rect.midX, rect.maxY))
        g.fill(path, with: ramp)
        g.stroke(path, with: .color(.white.opacity(0.54)), lineWidth: 0.85)
    }

    private func dot(_ g: inout GraphicsContext, _ point: CGPoint, _ radius: Double, _ color: Color) {
        let circle = CGRect(origin: point, size: .zero).insetBy(dx: -radius, dy: -radius)
        g.fill(Path(ellipseIn: circle), with: .color(color))
    }

    private func ray(_ g: inout GraphicsContext) {
        let wing = 70 + 41 * sin(time * 1.35)
        var tail = Path()
        tail.move(to: pt(160, 205))
        tail.addCurve(to: pt(171 + 13*sin(time*1.3), 303), control1: pt(159, 256), control2: pt(140, 270))
        g.stroke(tail, with: .color(.cyan), lineWidth: 2)
        for s in [-1.0, 1.0] {
            func wingPt(_ x: Double, _ y: Double) -> CGPoint { pt(160 + s*x, y) }
            var fin = Path()
            fin.move(to: wingPt(-0.5, 91))
            fin.addQuadCurve(to: wingPt(29, 66), control: wingPt(19, 99))
            fin.addQuadCurve(to: wingPt(31, 106), control: wingPt(40, 87))
            fin.addCurve(to: wingPt(151, wing), control1: wingPt(83, 127), control2: wingPt(133, wing - 11))
            fin.addCurve(to: wingPt(28, 203), control1: wingPt(124, wing + 90), control2: wingPt(85, 177))
            fin.addQuadCurve(to: wingPt(-0.5, 228), control: wingPt(8, 220))
            shade(&g, fin, [.mint, azure, night, azure])
            dot(&g, wingPt(30, 114), 4, night)
            dot(&g, wingPt(31, 113), 2, .white)
            for i in 0..<7 {
                let j = Double(i)
                var rib = Path()
                rib.move(to: wingPt(8 + j * 3, 136 + j*9))
                rib.addQuadCurve(to: wingPt(108 - j*10, wing * 0.5 + 84 + j*9), control: wingPt(54, 150 + j*4))
                g.stroke(rib, with: .color(.cyan.opacity(0.24)), lineWidth: 1)
                for k in 0..<5 {
                    let f = Double(k)
                    dot(&g, wingPt(12 + 11*f + 4*sin(j*f), 123 + j*9 + 4*cos(j+f)), 1 + cos(j*f), .mint.opacity(0.69))
                }
            }
        }
    }

    private func tendril(_ g: inout GraphicsContext, origin: CGPoint, length: Double, drift: Double,
                         width: Double, phase: Double, color: Color, tip: Bool = false) {
        var path = Path()
        path.move(to: origin)
        var end = origin
        for i in 1...24 {
            let t = Double(i)/24
            let sway = 18 * sin(t*6 - time*1.7 + phase) + 10 * cos(t*11 + phase - time)
            end = pt(origin.x + (drift + sway)*t, origin.y + t*length)
            path.addLine(to: end)
        }
        g.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
        if tip {
            dot(&g, end, width*1.3, color.opacity(0.26))
            dot(&g, end, width*0.58, .white)
        }
    }

    private func jelly(_ g: inout GraphicsContext) {
        let pulse = sin(time*2.3)
        let radius = 95 + 9*pulse
        let base = 140 - 8*pulse
        for i in -11...11 {
            let f = Double(i)
            let x = 160 + radius*f / 12
            let color = i.isMultiple(of: 3) ? Color.cyan : Color.purple
            tendril(&g, origin: pt(x, base - 10), length: 157 + sin(f*7)*14 - abs(f)*4, drift: -f*2,
                    width: i.isMultiple(of: 3) ? 4 : 1.5, phase: f, color: color.opacity(0.86), tip: true)
        }
        var dome = Path()
        dome.move(to: pt(160-radius, base))
        dome.addCurve(to: pt(160+radius, base), control1: pt(160-radius, 4), control2: pt(160+radius, 4))
        for i in 0..<8 {
            let x = 160 + radius - Double(i)*radius/4
            dome.addQuadCurve(to: pt(x-radius/4, base), control: pt(x-radius/8, base+20))
        }
        shade(&g, dome, [.white, .cyan, violet.opacity(0.65), .pink])
        for i in -4...4 {
            let x = Double(i) * radius / 5
            var stripe = Path()
            stripe.move(to: pt(160, 37))
            stripe.addQuadCurve(to: pt(160+x, base), control: pt(160+x, 48))
            g.stroke(stripe, with: .color(.white.opacity(0.50)), lineWidth: 1.7)
        }
        for i in 0..<65 {
            let f = Double(i)
            let x = cos(f * 18) * radius * 0.81
            dot(&g, pt(160+x, base-23+17*sin(f*8)), 1.5 + cos(f), .white.opacity(0.67))
        }
    }

    private func squid(_ g: inout GraphicsContext) {
        for i in -4...4 {
            let f = Double(i)
            tendril(&g, origin: pt(160 + f*4, 177), length: abs(i) == 4 ? 112 : 71 + sin(f)*15,
                    drift: f*14, width: 5, phase: f*0.7, color: .mint.opacity(0.85), tip: true)
        }
        for s in [-1.0, 1.0] {
            var fin = Path()
            fin.move(to: pt(160, 22))
            fin.addQuadCurve(to: pt(160 + s*92, 128 + 17*sin(time*2)), control: pt(160+s*118, 93))
            fin.addQuadCurve(to: pt(160, 164), control: pt(160+s*47, 113))
            shade(&g, fin, [.pink, violet.opacity(0.72), .mint])
        }
        var body = Path()
        body.move(to: pt(160, 22))
        body.addCurve(to: pt(160, 189), control1: pt(98, 76), control2: pt(105, 196))
        body.addCurve(to: pt(160, 22), control1: pt(215, 196), control2: pt(222, 76))
        shade(&g, body, [.white, azure, violet.opacity(0.84), night])
        for s in [-1.0, 1.0] {
            for i in 0..<16 {
                let t = Double(i)/16
                dot(&g, pt(160 + s*sin(t*2)*33, 37+t*104), 2, .mint.opacity(0.68 + 0.32*cos(t*10-time*4)))
            }
            dot(&g, pt(160+s*31, 157), 17, .mint)
            dot(&g, pt(160+s*33, 159), 14, night)
            dot(&g, pt(155+s*33, 155), 4, .white)
        }
    }

    private func angler(_ g: inout GraphicsContext) {
        let wag = sin(time*2.4)*17
        var tail = Path()
        tail.move(to: pt(205, 160))
        tail.addLine(to: pt(298, 117+wag))
        tail.addQuadCurve(to: pt(292, 230+wag), control: pt(272, 165+wag))
        tail.addLine(to: pt(205, 194))
        shade(&g, tail, [.mint, azure, night])
        let lure = pt(47 + wag, 87)
        var stalk = Path()
        stalk.move(to: pt(142, 112))
        stalk.addCurve(to: lure, control1: pt(170, -18), control2: pt(40, 19))
        g.stroke(stalk, with: .color(.mint), lineWidth: 3)
        dot(&g, lure, 30, .mint.opacity(0.15))
        dot(&g, lure, 19, .mint.opacity(0.44))
        dot(&g, lure, 12, .white)
        var body = Path()
        body.move(to: pt(38, 141))
        body.addCurve(to: pt(249, 174), control1: pt(101, 47), control2: pt(225, 94))
        body.addCurve(to: pt(35, 218), control1: pt(226, 262), control2: pt(79, 289))
        body.addQuadCurve(to: pt(111, 202), control: pt(94, 237))
        body.closeSubpath()
        shade(&g, body, [.cyan, azure, night, violet])
        for i in 0..<7 {
            let f = Double(i)
            let x = 44 + f*9
            let y = 144+f*7.5
            var tooth = Path()
            tooth.move(to: pt(x, y))
            tooth.addLine(to: pt(x+1, y+29-f*3))
            tooth.addLine(to: pt(x+7, y+5))
            g.fill(tooth, with: .color(.mint))
        }
        dot(&g, pt(102, 137), 19, .mint)
        dot(&g, pt(98, 138), 14, night)
        dot(&g, pt(94, 133), 5, .white)
        for i in 0..<12 {
            let t = Double(i)/12
            dot(&g, pt(122+111*t, 206-32*t), 3, .cyan.opacity(0.64 + 0.35*sin(time*3+t*8)))
        }
    }

    private func garden(_ g: inout GraphicsContext) {
        for i in 0..<5 {
            let x = [160.0, 85, 234, 134, 190][i]
            let y = [174.0, 224, 234, 260, 279][i]
            let colors: [Color] = [.cyan, .pink, .mint, .purple, .orange]
            let tint = colors[i]
            let scale = i == 0 ? 1.25 : 0.72
            let rock = Path(ellipseIn: CGRect(x: x-64, y: y-22, width: 128, height: 59))
            shade(&g, rock, [tint, violet, night])
            for j in -10...10 {
                let f = Double(j)
                let length = scale * (78 + 17*cos(f*2.7) - 0.48*f*f)
                tendril(&g, origin: pt(x+f*3.8, y), length: -length, drift: scale*f*4.2,
                        width: 6*scale, phase: f*0.6+Double(i), color: tint.opacity(0.78), tip: true)
            }
        }
    }
}
