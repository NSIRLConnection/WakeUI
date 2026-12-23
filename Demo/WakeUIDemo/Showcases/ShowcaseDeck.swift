import SwiftUI

struct ShowcaseDeck: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @State private var recorder = StageRecorder()
    @State private var selection = Showcase.requested
    @State private var userPaused: Bool?
    @State private var cinematic = ProcessInfo.processInfo.arguments.contains("-cleanFrame")
    @State private var tour = false
    @State private var recordingTour = false
    @State private var showExport = false
    @State private var filter = 0

    private var clean: Bool { cinematic || tour || recorder.busy }
    private var paused: Bool {
        let respectsPause = !clean || recorder.output == .wallpaper
        return phase != .active || recorder.item != nil || (respectsPause && (userPaused ?? reduceMotion))
    }

    var body: some View {
        @Bindable var recorder = recorder
        ZStack {
            Playground.backdrop.ignoresSafeArea()
            if let selection {
                StageHost(recorder: recorder) {
                    selection.stage.id(selection)
                        .environment(\.showcaseCinematic, clean)
                        .environment(\.showcasePaused, paused)
                        .environment(\.showcaseExporting, recorder.busy && !recordingTour)
                        .preferredColorScheme(.dark)
                }
                // Keep the paint grid stable when its tools disappear for export.
                .ignoresSafeArea(.container, edges: clean || selection == .canvas ? .all : [])
                .overlay(alignment: .topLeading) {
                    if !clean {
                        toolbar(selection)
                    } else if recorder.output == .movie && !recordingTour {
                        // This is outside the recorded host, so the canvas stays interactive.
                        Button("Cancel recording", systemImage: "stop.circle.fill") { recorder.cancel() }
                            .font(.subheadline.bold())
                            .tint(.red)
                            .buttonStyle(.borderedProminent)
                            .buttonBorderShape(.capsule)
                            .padding(14)
                            .accessibilityIdentifier("cancelRecording")
                    }
                }
                .overlay {
                    if clean && (!recorder.busy || recordingTour) {
                        Button(action: exitPlayback) {
                            Color.clear.contentShape(Rectangle()).ignoresSafeArea()
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(recorder.busy ? "Cancel recording" : "Exit Cinematic Mode")
                        .accessibilityIdentifier("stopCinema")
                    }
                }
                .accessibilityAction(.escape) { exitPlayback() }
                .task(id: tour && !paused) {
                    guard tour && !paused else { return }
                    let interval: Double = recordingTour ? Double(Showcase.secondsPerScene) : 7
                    let start = ContinuousClock.now
                    var index = 0
                    while !Task.isCancelled {
                        index += 1
                        do {
                            let delay = recordingTour ? 0.55 : 0
                            try await Task.sleep(until: start + .seconds(delay + Double(index) * interval),
                                                 clock: .continuous)
                        } catch { return }
                        guard !Task.isCancelled, tour, let current = self.selection else { return }
                        self.selection = current.next
                        if recordingTour && index == Showcase.allCases.count - 1 { return }
                    }
                }
            } else {
                ShowcaseBrowser(open: { userPaused = nil; selection = $0 },
                                play: { startTour(recording: false) },
                                record: { startTour(recording: true) },
                                close: { dismiss() }, filter: $filter)
            }
        }
        .foregroundStyle(.white)
        .statusBarHidden(clean)
        .persistentSystemOverlays(clean ? .hidden : .automatic)
        .onChange(of: phase) { _, newPhase in
            if newPhase != .active { recorder.cancel(interrupted: true) }
        }
        .onDisappear { recorder.cancel() }
        .sheet(item: $recorder.item, onDismiss: recorder.clearFile) {
            ShowcasePreview(file: $0)
        }
        .alert("Couldn’t export", isPresented: Binding(
            get: { phase == .active && recorder.error != nil }, set: { if !$0 { recorder.error = nil } }
        )) {
            Button("OK") { recorder.error = nil }
        } message: { Text(recorder.error ?? "") }
    }

    private func startTour(recording: Bool) {
        selection = .aquarium
        recordingTour = recording
        tour = true
        if recording {
            recorder.start(seconds: Showcase.tourDuration, name: "Tour") {
                tour = false
                recordingTour = false
                selection = nil
            }
        }
    }

    private func exitPlayback() {
        if recorder.busy {
            recorder.cancel()
        } else if tour {
            tour = false
            selection = nil
        } else {
            cinematic = false
        }
    }

    private func toolbar(_ scene: Showcase) -> some View {
        HStack(spacing: 0) {
            Button("All showcases", systemImage: "chevron.left") { selection = nil }
                .accessibilityIdentifier("backToShowcases")
            Text(scene.title)
                .font(.headline).minimumScaleFactor(0.7).lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(paused ? "Resume" : "Pause", systemImage: paused ? "play.fill" : "pause.fill") {
                userPaused = !paused
            }
            .accessibilityIdentifier("scenePlayback")
            Button("Cinematic Mode", systemImage: "viewfinder") { cinematic = true }
                .accessibilityIdentifier("cinematicMode")
                .accessibilityHint("Tap anywhere to return to the controls.")
            Button("Export scene", systemImage: "square.and.arrow.up") { showExport = true }
                .accessibilityIdentifier("exportScene")
                .confirmationDialog("Export " + scene.title, isPresented: $showExport, titleVisibility: .visible) {
                    Button("Export wallpaper") { recorder.start(seconds: 0, name: scene.rawValue) {} }
                    Button("Record 12 seconds") { recorder.start(seconds: 12, name: scene.rawValue) {} }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("Only this scene is captured. Movies are silent. You can preview the result before sharing.")
                }
        }
        .buttonStyle(StageButtonStyle())
        .font(.system(size: 17, weight: .medium))
        .labelStyle(.iconOnly)
        .padding(.horizontal, 6)
        .frame(height: 52)
        .background(LinearGradient(colors: [.black.opacity(0.76), .black.opacity(0.48), .clear],
                                   startPoint: .top, endPoint: .bottom).ignoresSafeArea())
    }
}

private struct StageButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.frame(width: 44, height: 44)
            .contentShape(Rectangle()).opacity(configuration.isPressed ? 0.55 : 1)
    }
}

private struct ShowcaseBrowser: View {
    let open: (Showcase) -> Void
    let play: () -> Void
    let record: () -> Void
    let close: () -> Void
    @Binding var filter: Int
    @State private var confirmRecording = false

    private var scenes: [Showcase] {
        Showcase.allCases.filter { filter == 0 || $0.isExperiment == (filter == 2) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 8) {
                    Text("Showcase").font(.largeTitle.bold()).minimumScaleFactor(0.7).lineLimit(1)
                    Spacer(minLength: 0)
                    Button("Record tour", systemImage: "record.circle") { confirmRecording = true }
                        .accessibilityIdentifier("recordTour")
                        .buttonStyle(DailyRound(diameter: 44))
                    Button("Close", systemImage: "xmark", action: close)
                        .buttonStyle(DailyRound(diameter: 44))
                        .accessibilityIdentifier("closeShowcases")
                }
                Button(action: play) {
                    artwork(.aquarium, height: 204, landscape: true)
                        .overlay(alignment: .bottomLeading) {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Cinematic Mode").font(.title2.bold())
                                    Text("Play all \(Showcase.allCases.count) scenes  ·  Tap to exit")
                                        .font(.subheadline).foregroundStyle(.white.opacity(0.84))
                                }
                                Spacer()
                                Image(systemName: "play.fill").foregroundStyle(.black)
                                    .frame(width: 44, height: 44).background(.white, in: Circle())
                            }
                            .padding(18)
                        }
                }
                .accessibilityIdentifier("playTour")
                Picker("Showcases", selection: $filter) {
                    Text("All").tag(0)
                    Text("Apps").tag(1)
                    Text("Experiments").tag(2)
                }
                .pickerStyle(.segmented)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 136), spacing: 12)], spacing: 12) {
                    ForEach(scenes) { scene in
                        Button { open(scene) } label: {
                            artwork(scene, height: 190)
                                .overlay(alignment: .bottomLeading) {
                                    Text(scene.title).font(.headline).lineLimit(2)
                                        .multilineTextAlignment(.leading).padding(14)
                                }
                        }
                        .accessibilityIdentifier("showcase." + scene.id)
                    }
                }
            }
            .frame(maxWidth: 850)
            .padding(18).frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .alert("Record the tour?", isPresented: $confirmRecording) {
            Button("Record \(Showcase.tourDuration) seconds", action: record)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Capture all \(Showcase.allCases.count) sample scenes as a silent movie. Tap anywhere to cancel, or wait for the preview to save or share.")
        }
    }

    private func artwork(_ scene: Showcase, height: CGFloat, landscape: Bool = false) -> some View {
        Color.indigo.opacity(0.22)
            .overlay {
                let image = Image("Preview" + scene.rawValue)
                    .resizable().scaledToFill().accessibilityHidden(true)
                if landscape {
                    GeometryReader { geometry in
                        let size = geometry.size
                        image.frame(width: size.height, height: size.width)
                            .rotationEffect(.degrees(-90))
                            .position(x: size.width / 2, y: size.height / 2)
                    }
                } else {
                    image
                }
            }
            .overlay {
                LinearGradient(stops: [.init(color: .clear, location: 0.42),
                                        .init(color: .black.opacity(0.86), location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .frame(height: height)
            .clipShape(.rect(cornerRadius: 22))
            .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(.white.opacity(0.13)))
            .contentShape(.rect(cornerRadius: 22))
    }
}
