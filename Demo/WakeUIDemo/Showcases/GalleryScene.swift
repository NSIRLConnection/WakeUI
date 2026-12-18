import SwiftUI
import WakeUI

struct GalleryScene: View {
    @Environment(\.showcasePaused) private var paused
    @Environment(\.showcaseCinematic) private var cinematic
    @Environment(\.showcaseExporting) private var exporting
    @State private var pictures = [
        Picture(name: "Cosmic Cliffs", image: Image("WebbCarina")),
        Picture(name: "Southern Ring", image: Image("WebbRing")),
        Picture(name: "Pillars of Creation", image: Image("WebbPillars"))
    ]
    @State private var current = 0
    @State private var demoIndex = 0
    @State private var previousIsDemo = false
    private var autoplay: Bool { cinematic && !exporting }
    @State private var previous: Picture?
    @State private var progress = 1.0
    @State private var transition = 0
    @State private var strength = 0.63

    private struct Picture {
        let name: String
        let image: Image
    }

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            ZStack(alignment: .bottom) {
                if let previous, !exporting, previousIsDemo == autoplay {
                    previous.image.resizable().scaledToFill()
                        .frame(width: size.width, height: size.height).clipped()
                }
                FluidContainer(configuration: .init(speed: 85, turbulence: 0.45, respectsReduceMotion: false),
                               isPaused: paused) { Color.clear.allowsHitTesting(false) }
                    .fluidBackdrop(pictures[autoplay ? demoIndex : current].image, refraction: strength)
                    .fluidInteraction(.vortex, strength: 2.2)
                    .fluidReveal(progress: exporting ? 1 : progress)
                    .contentShape(Rectangle())
                    .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { value in
                        guard !cinematic, abs(value.translation.width) > max(abs(value.translation.height), 48) else { return }
                        advance(value.translation.width < 0 ? 1 : -1)
                    })
                if !cinematic {
                    DailyShade(top: 0.6)
                    controls(compact: size.height < 440)
                        .frame(maxWidth: 550)
                        .padding(.horizontal, 22).padding(.bottom, 14)
                }
            }
            .frame(width: size.width, height: size.height).clipped()
        }
        .onChange(of: cinematic) {
            previous = nil
            progress = 1
            transition += 1
            demoIndex = 0
        }
        .task(id: transition) {
            guard previous != nil else { return }
            // Render the reset mask before animating the incoming image.
            do { try await Task.sleep(for: .milliseconds(24)) } catch { return }
            let revision = transition
            withAnimation(paused ? nil : .easeInOut(duration: 0.85)) {
                progress = 1
            } completion: {
                if revision == transition { previous = nil }
            }
        }
        .task(id: cinematic && !exporting && !paused) {
            guard cinematic && !exporting && !paused else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(2.4)) } catch { return }
                advance(1)
            }
        }
    }

    private func controls(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? 4 : 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(pictures[current].name)
                        .font(.system(size: compact ? 25 : 34, weight: .medium, design: .serif))
                        .minimumScaleFactor(0.56).lineLimit(1)
                        .accessibilityIdentifier("galleryTitle")
                    Text(current < 3 ? "Webb  ·  NASA, ESA, CSA, STScI" : "Imported photo")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if current >= 3 {
                    Button("Remove photo", systemImage: "trash") {
                        pictures.remove(at: current)
                        previous = nil
                        current = 0
                        progress = 1
                    }.buttonStyle(DailyRound(diameter: 44))
                }
                PhotoImportButton(needsTransparency: false) { image in
                    if pictures.count == 7 { pictures.removeLast() }
                    pictures.append(Picture(name: "Your photograph", image: Image(uiImage: image)))
                    advance(pictures.count - 1 - current)
                }
                .buttonStyle(DailyRound(diameter: 44))
            }
            HStack(spacing: 15) {
                Button("Previous photo", systemImage: "chevron.left") { advance(-1) }
                    .buttonStyle(DailyRound(diameter: 44))
                VStack(spacing: 0) {
                    Slider(value: $strength, in: 0...1)
                        .accessibilityLabel("Refraction").tint(.white)
                    Text("Refraction  \(Int((strength * 100).rounded()))%")
                        .font(.caption.monospacedDigit())
                }
                Button("Next photo", systemImage: "chevron.right") { advance(1) }
                    .buttonStyle(DailyRound(diameter: 44))
            }
            if !compact {
                HStack(spacing: 6) {
                    ForEach(pictures.indices, id: \.self) { i in
                        Capsule().fill(.white.opacity(i == current ? 1 : 0.34))
                            .frame(width: i == current ? 23 : 6, height: 6)
                    }
                }
                .frame(maxWidth: .infinity).padding(.top, 4)
            }
        }
    }

    private func advance(_ step: Int) {
        previousIsDemo = autoplay
        if autoplay {
            // Personal photographs stay out of the automatic slideshow.
            previous = pictures[demoIndex]
            demoIndex = (demoIndex + 1) % 3
        } else {
            previous = pictures[current]
            current = (current + step + pictures.count) % pictures.count
        }
        progress = 0
        transition += 1
    }
}
