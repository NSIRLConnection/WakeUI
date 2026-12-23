import SwiftUI

extension EnvironmentValues {
    @Entry var showcaseCinematic = false
    @Entry var showcasePaused = false
    @Entry var showcaseExporting = false
}

enum Showcase: String, CaseIterable, Identifiable, Hashable {
    case aquarium, player, galaxy, weather, canvas, breathe, tunnel, gallery
    case pong, type, invisible, fitness, clock, keyboard, launcher, depths
    case boats, checkout

    static let secondsPerScene = 3
    static var tourDuration: Int { allCases.count * secondsPerScene }

    var id: String { rawValue }

    var title: String {
        switch self {
        case .aquarium: "Aquarium"
        case .player: "Now Playing"
        case .weather: "Weather"
        case .breathe: "Breathing"
        case .type: "Liquid Typography"
        case .fitness: "Fitness"
        case .gallery: "Liquid Gallery"
        case .clock: "Interactive Clock"
        case .depths: "Ocean Depths"
        case .invisible: "Invisible Ink"
        case .keyboard: "Fluid Keyboard"
        case .tunnel: "Wind Tunnel"
        case .canvas: "Liquid Canvas"
        case .galaxy: "Two-Finger Galaxy"
        case .launcher: "Glass Home"
        case .pong: "Fluid Pong"
        case .boats: "Paper Boats"
        case .checkout: "Checkout"
        }
    }

    var isExperiment: Bool {
        switch self {
        case .invisible, .keyboard, .tunnel, .canvas, .galaxy, .launcher, .pong, .aquarium, .boats: true
        default: false
        }
    }

    var next: Self {
        let cases = Self.allCases
        return cases[((cases.firstIndex(of: self) ?? 0) + 1) % cases.count]
    }

    static var requested: Self? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-showcase"), i + 1 < args.count else { return nil }
        return Self(rawValue: args[i+1])
    }

    @MainActor @ViewBuilder var stage: some View {
        switch self {
        case .aquarium: AquariumScene()
        case .player: PlayerScene()
        case .weather: WeatherScene()
        case .breathe: BreathingScene()
        case .type: TypographyScene()
        case .fitness: FitnessScene()
        case .gallery: GalleryScene()
        case .clock: ClockScene()
        case .depths: DepthsScene()
        case .invisible: InvisibleScene()
        case .keyboard: KeyboardScene()
        case .tunnel: TunnelScene()
        case .canvas: PaintScene()
        case .galaxy: GalaxyScene()
        case .launcher: LauncherScene()
        case .pong: PongScene()
        case .boats: BoatsScene()
        case .checkout: CheckoutScene()
        }
    }
}

struct ShowcaseRoot: View {
    @State private var presenting = false
    @State private var checkedLaunch = false

    var body: some View {
        Playground(isCovered: presenting) { presenting = true }
            .fullScreenCover(isPresented: $presenting) {
                ShowcaseDeck()
                    .preferredColorScheme(.dark)
            }
            .onAppear {
                guard !checkedLaunch else { return }
                checkedLaunch = true
                presenting = ProcessInfo.processInfo.arguments.contains("-showcase")
            }
    }
}
