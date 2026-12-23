import SwiftUI
import WakeUI

enum DiveZone: Int, CaseIterable {
    case shallows, bloom, drift, lantern, garden

    var title: String {
        switch self {
        case .shallows: "Sunlit shallows"
        case .bloom: "Twilight bloom"
        case .drift: "Midnight drift"
        case .lantern: "Lantern passage"
        case .garden: "Abyssal garden"
        }
    }
    var subject: String {
        ["Manta ray", "Moon jelly", "Glass squid", "Anglerfish", "Sea anemones"][rawValue]
    }
    var color: SIMD3<Float> {
        switch self {
        case .shallows: [0.14,0.91,0.85]
        case .bloom: [0.28,0.68,1]
        case .drift: [0.44,0.34,1]
        case .lantern: [0.09,0.36,0.8]
        case .garden: [0.02,0.54,0.57]
        }
    }
    var distance: Double { [0, 180, 720, 1_600, 3_900][rawValue] }
}

struct DepthsScene: View {
    @Environment(\.showcaseCinematic) private var cinematic
    @Environment(\.showcasePaused) private var paused
    @Environment(\.showcaseExporting) private var exporting
    @State private var offset = 0.0
    @State private var selectedZone: Int? = 0
    private var autoplay: Bool { cinematic && !exporting }

    var body: some View {
        GeometryReader { geo in
            // Keep the same fluid surface and its ink when switching to the export layout.
            DailyTimeline(paused: paused, active: autoplay) { time in
                ocean(geo.size, page: page(at: time))
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private func page(at time: Double) -> Double {
        guard autoplay else { return exporting ? offset.rounded() : offset }
        // Descend, turn around at the garden, then resurface.
        let total = time / 2.55
        let phase = max(0, ((total - floor(total)) - 0.52) / 0.48)
        let step = floor(total) + (1 - cos(phase * .pi)) * 0.5
        return 4 - abs(4 - step.truncatingRemainder(dividingBy: 8))
    }

    private func ocean(_ size: CGSize, page: Double) -> some View {
        let i = Int(floor(page))
        let fraction = page - Double(i)
        let lower = DiveZone.allCases[i]
        let upper = DiveZone.allCases[min(4, i + 1)]
        let depth = lower.distance + (upper.distance - lower.distance) * fraction
        let light = lower.color + (upper.color - lower.color) * Float(fraction)
        let palette = FluidPalette(light * 0.36, light, SIMD3(0.025,0.49,0.86) * (1 - Float(page) * 0.18), light * 0.38)
        let config = FluidConfiguration(palette: palette, speed: 108 - 17 * page, turbulence: 0.67,
                                        direction: .up, respectsReduceMotion: false, style: .ink)
        return FluidContainer(configuration: config, isPaused: paused) {
            Color.black.opacity(0.22 + page * 0.08)
            DailyTimeline(paused: paused, fps: 20) { time in
                WaterColumn(time: time, page: page, light: Color(daily: light))
            }
            .allowsHitTesting(false)
            DailyShade(top: 0.75, bottom: 0.95)
            // Preserve the interactive scroll position while autoplay uses its own page.
            scroll(size)
                .opacity(cinematic ? 0 : 1)
                .allowsHitTesting(!cinematic)
                .accessibilityHidden(cinematic)
            if cinematic {
                // Offset pages in the same coordinate space as the interactive dive.
                ForEach(DiveZone.allCases, id: \.self) { zone in
                    let displacement = Double(zone.rawValue) - page
                    if abs(displacement) < 1 {
                        divePage(zone, size: size, visible: true)
                            .offset(y: displacement * size.height)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(zone.title)
                            .accessibilityIdentifier("oceanPreview\(zone.rawValue)")
                            .accessibilityHidden(zone.rawValue != Int(page.rounded()))
                    }
                }
            }
            if !cinematic {
                VStack {
                    HStack {
                        Image(systemName: "water.waves")
                        Text("\(Int(depth.rounded())) m").monospacedDigit()
                            .accessibilityIdentifier("oceanMeter")
                        Spacer()
                        HStack(spacing: 5) {
                            ForEach(DiveZone.allCases, id: \.self) { zone in
                                let reached = Double(zone.rawValue) <= page + 0.05
                                Capsule().fill(.white.opacity(reached ? 1 : 0.28))
                                    .frame(width: 16, height: 3)
                            }
                        }
                        .accessibilityHidden(true)
                    }
                    .foregroundStyle(.white.opacity(0.94))
                    .font(.subheadline.weight(.semibold))
                    .shadow(color: .black.opacity(0.75), radius: 6)
                    Spacer()
                }
                .padding(.top, size.height < 460 ? 54 : 76)
                .padding(.horizontal, 24)
                .allowsHitTesting(false)
            }
        }
        .fluidScrollInteraction(strength: cinematic ? 0 : 1.5)
        .clipped()
    }

    private func scroll(_ size: CGSize) -> some View {
        ScrollViewReader { reader in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 0) {
                    ForEach(DiveZone.allCases, id: \.self) { zone in
                        let difference = abs(Double(zone.rawValue) - offset)
                        // Hidden pages must not register obstacles in the preview.
                        divePage(zone, size: size, visible: !cinematic && difference < 1)
                            .id(zone.rawValue)
                    }
                }
                .scrollTargetLayout()
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.frame(in: .named("oceanDive")).minY
                } action: { top in
                    guard !cinematic else { return }
                    offset = min(4, max(0, -top / max(1, size.height)))
                }
            }
            .coordinateSpace(name: "oceanDive")
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $selectedZone, anchor: .top)
            .overlay(alignment: .bottomTrailing) {
                let index = Int(offset.rounded())
                let final = index == 4
                Button(final ? "Surface" : "Dive deeper", systemImage: final ? "arrow.up" : "arrow.down") {
                    withAnimation(paused ? nil : .easeInOut(duration: final ? 1.1 : 0.7)) {
                        reader.scrollTo(final ? 0 : index + 1, anchor: .top)
                    }
                }
                .buttonStyle(DailyRound(diameter: 50, color: .white.opacity(0.15)))
                .padding(.bottom, size.height < 460 ? 12 : 30)
                .padding(.trailing, 24)
                .accessibilityIdentifier("oceanDiveNext")
            }
        }
    }

    private func divePage(_ zone: DiveZone, size: CGSize, visible: Bool) -> some View {
        let compact = size.height < 460
        let side = min(490, min(size.width * 0.92, size.height * (compact ? 0.68 : 0.56)))
        return ZStack(alignment: .bottomLeading) {
            Color.clear
            if visible {
                DailyTimeline(paused: paused, fps: 12) { time in
                    SeaLife(zone: zone, time: time)
                        .frame(width: side, height: side)
                        .fluidContour(id: time)
                        .shadow(color: Color(daily: zone.color).opacity(0.56), radius: 18)
                        .offset(x: sin(time * 0.7) * 10, y: sin(time * 1.55) * 10)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityHidden(true)
            }
            if !cinematic {
                VStack(alignment: .leading, spacing: 6) {
                    Text(zone.subject.uppercased())
                        .tracking(2.1)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color(daily: zone.color * 0.65 + SIMD3(repeating: 0.35)))
                    Text(zone.title)
                        .font(.system(size: compact ? 25 : 34, weight: .regular, design: .serif))
                        .lineLimit(1).minimumScaleFactor(0.6)
                        .accessibilityIdentifier("oceanZone\(zone.rawValue)")
                }
                .shadow(color: .black, radius: 6)
                .padding(.leading, 24)
                .padding(.trailing, 85)
                .padding(.bottom, compact ? 10 : 26)
            }
        }
        .frame(width: size.width, height: size.height)
    }
}

private struct WaterColumn: View {
    let time: Double
    let page: Double
    let light: Color

    var body: some View {
        Canvas { g, size in
            let w = size.width, h = size.height
            if page < 2 {
                for i in 0..<10 {
                    let x = Double(i) * w * 0.126 - w * 0.15
                    let y = h * (0.67 + 0.18 * sin(Double(i)*45))
                    let drift = 0.06 * w * sin(time * 0.47 + Double(i) * 0.51)
                    var ray = Path()
                    ray.move(to: CGPoint(x: x, y: 0))
                    ray.addLine(to: CGPoint(x: x+w*0.031, y: 0))
                    ray.addLine(to: CGPoint(x: x+w*0.37+drift, y: y))
                    ray.addLine(to: CGPoint(x: x+w*0.13+drift, y: y))
                    let gradient = Gradient(colors: [light.opacity(0.22 * (2-page)), .clear])
                    g.fill(ray, with: .linearGradient(gradient, startPoint: .zero, endPoint: CGPoint(x: 0, y: y)))
                }
            }
            for i in 1...120 {
                let seed = Double(i)
                let r = 0.75 + 0.54 * Double(i % 5)
                let x = w * (0.5 + 0.48 * cos(seed * 7.39)) + 9 * sin(time + seed)
                let v = seed * 0.415 - time * r * 0.018 - page * 0.44
                let y = h * (v - floor(v))
                let glint = (1 + sin(time * 1.3 + seed * 3)) * 0.23
                if page > 1 {
                    let radius = r * 3
                    let halo = Path(ellipseIn: CGRect(x: x-radius, y: y-radius, width: 2*radius, height: 2*radius))
                    let colors = Gradient(colors: [.mint.opacity(glint * min(1, page - 1)), .clear])
                    g.fill(halo, with: .radialGradient(colors, center: CGPoint(x: x, y: y), startRadius: 0, endRadius: radius))
                }
                let dot = Path(ellipseIn: CGRect(x: x-r/2, y: y-r/2, width: r, height: r))
                g.fill(dot, with: .color(.white.opacity(0.21 + glint)))
            }
        }
    }
}
