import SwiftUI
import WakeUI

struct TypographyScene: View {
    @Environment(\.showcasePaused) private var paused
    @Environment(\.showcaseCinematic) private var cinematic
    @Environment(\.showcaseExporting) private var exporting
    private var autoplay: Bool { cinematic && !exporting }

    @State private var family = Typeface.serif
    @State private var sample = 0
    @State private var demoSample = 0
    @State private var custom: String?
    @State private var draft = ""
    @State private var editing = false
    @State private var weight = 4.0
    @State private var tracking = 4.0

    private let samples: [(word: String, family: Typeface, weight: Int, tracking: Double)] = [
        ("Form", .serif, 4, 4), ("DRIFT", .round, 6, 8),
        ("Silk", .sans, 3, 3), ("echo", .mono, 5, 2)
    ]
    private let weights: [Font.Weight] = [.light, .regular, .medium, .semibold, .bold, .heavy, .black]
    private let labels = ["Light", "Regular", "Medium", "Semi", "Bold", "Heavy", "Black"]

    private enum Typeface: String, CaseIterable {
        case serif = "Serif", round = "Round", sans = "Sans", mono = "Mono"

        var design: Font.Design {
            switch self {
            case .sans: .default
            case .serif: .serif
            case .round: .rounded
            case .mono: .monospaced
            }
        }
    }

    private var word: String { custom ?? samples[sample].word }
    private var index: Int { max(0, min(weights.count - 1, Int(weight.rounded()))) }
    private var proposed: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }
    private let accent = Color(red: 1, green: 0.57, blue: 0.5)

    var body: some View {
        TactileFrame { size in
            let palette = FluidPalette([1, 0.47, 0.28], [0.89, 0.19, 0.35], [0.7, 0.16, 0.76], [0.25, 0.36, 1])
            FluidContainer(configuration: .init(palette: palette, speed: 78, turbulence: 0.48,
                                                direction: .down, respectsReduceMotion: false, style: .silk),
                           isPaused: paused) {
                specimen(in: size)
            }
            .fluidInteraction(.stir)
            .task(id: autoplay && !paused) {
                guard autoplay && !paused else { return }
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .milliseconds(2150)) } catch { return }
                    withAnimation(.easeInOut(duration: 0.55)) {
                        demoSample = (demoSample + 1) % samples.count
                    }
                }
            }
        } controls: {
            VStack(spacing: 10) {
                HStack {
                    Button("Edit", systemImage: "pencil") {
                        draft = word
                        editing = true
                    }
                    .accessibilityIdentifier("typeEdit")
                    Spacer()
                    Button("Next", systemImage: "arrow.right") { next() }
                        .accessibilityIdentifier("typeNext")
                }
                Picker("Typeface", selection: $family.animation(paused ? nil : .easeInOut(duration: 0.35))) {
                    ForEach(Typeface.allCases, id: \.self) { face in
                        Text(face.rawValue).tag(face)
                    }
                }
                .pickerStyle(.segmented)
                TactileSlider(name: "Weight", value: labels[index], selection: $weight,
                              range: 0...6, step: 1)
                TactileSlider(name: "Tracking", value: "\(Int(tracking)) pt", selection: $tracking,
                              range: -3...14, step: 1)
            }
            .tint(accent)
        }
        .alert("Edit specimen", isPresented: $editing) {
            TextField("Word", text: $draft)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            Button("Cancel", role: .cancel) {}
            Button("Apply") {
                withAnimation(paused ? nil : .easeInOut(duration: 0.45)) { custom = proposed }
            }
            .disabled(proposed.isEmpty || proposed.count > 12)
        } message: {
            Text("Enter up to 12 characters.")
        }
    }

    private func next() {
        withAnimation(paused ? nil : .easeInOut(duration: 0.55)) {
            custom = nil
            sample = (sample + 1) % samples.count
        }
    }

    private func specimen(in size: CGSize) -> some View {
        let demo = samples[demoSample]
        let word = autoplay ? demo.word : self.word
        let family = autoplay ? demo.family : self.family
        let index = autoplay ? demo.weight : self.index
        let tracking = autoplay ? demo.tracking : self.tracking
        let em = min(212, size.width * 0.36, size.height * 0.5)
        return ZStack {
            if !cinematic {
                VStack(spacing: 0) {
                    HStack {
                        Text(family.rawValue.uppercased())
                        Spacer()
                        Text(labels[index].uppercased())
                    }
                    .padding(.bottom, 9)
                    Rectangle().frame(height: 0.6)
                    Color.clear.frame(height: em * 1.05)
                    Rectangle().frame(height: 0.6)
                    HStack {
                        Text("Aa")
                        Spacer()
                        Text("\(Int(tracking)) PT")
                    }
                    .padding(.top, 9)
                }
                .font(.system(.caption, design: .monospaced).weight(.medium))
                .foregroundStyle(.white.opacity(0.78))
                .shadow(color: .black, radius: 2)
                .padding(.horizontal, 22)
                .accessibilityHidden(true)
            }
            Text(verbatim: word)
                .font(.system(size: em, weight: weights[index], design: family.design))
                .tracking(tracking)
                .foregroundStyle(.white)
                .fluidTextObstacle()
                .minimumScaleFactor(0.13)
                .lineLimit(1)
                .frame(maxWidth: max(1, size.width - 40))
                .shadow(color: .black.opacity(0.35), radius: 6, y: 4)
                .accessibilityIdentifier("typeSpecimen")
                .id(family.rawValue + "|" + word)
                .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity),
                                        removal: .move(edge: .bottom).combined(with: .opacity)))
        }
        .frame(width: size.width, height: size.height)
    }
}
