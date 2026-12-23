import AVKit
import SwiftUI

/// Only this host's scene is rendered into the movie. Navigation, alerts,
/// the share sheet, other apps and system chrome are outside the capture.
struct StageHost<Stage: View>: UIViewControllerRepresentable {
    let recorder: StageRecorder
    @ViewBuilder let content: () -> Stage

    func makeUIViewController(context: Context) -> UIHostingController<Stage> {
        let host = UIHostingController(rootView: content())
        host.view.backgroundColor = UIColor(Playground.backdrop)
        host.safeAreaRegions = []
        recorder.view = host.view
        return host
    }

    func updateUIViewController(_ host: UIHostingController<Stage>, context: Context) {
        host.rootView = content()
        recorder.view = host.view
    }
}

struct ShowcaseFile: Identifiable {
    let url: URL
    let isVideo: Bool
    var id: URL { url }

    /// A force quit can skip both cancellation and preview dismissal.
    static func removeAbandonedExports(in directory: URL = FileManager.default.temporaryDirectory) {
        let manager = FileManager.default
        guard let files = try? manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isRegularFileKey])
        else { return }
        for file in files where file.lastPathComponent.hasPrefix("WakeUI-") &&
            (file.pathExtension == "png" || file.pathExtension == "mp4") {
            guard (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
            try? manager.removeItem(at: file)
        }
    }
}

@MainActor @Observable
final class StageRecorder {
    @ObservationIgnored weak var view: UIView?
    enum Output { case wallpaper, movie }

    private(set) var output: Output?
    var busy: Bool { output != nil }
    var item: ShowcaseFile?
    var error: String?
    @ObservationIgnored private var capture: Task<Void, Never>?
    @ObservationIgnored private var lastFile: URL?

    // The idle timer is shared by every window, even if two are recording at once.
    private static var activeMovies = 0
    private static var previousIdleTimerDisabled = false

    private static func beginMovie() {
        if activeMovies == 0 {
            previousIdleTimerDisabled = UIApplication.shared.isIdleTimerDisabled
            UIApplication.shared.isIdleTimerDisabled = true
        }
        activeMovies += 1
    }

    private static func endMovie() {
        activeMovies -= 1
        if activeMovies == 0 {
            UIApplication.shared.isIdleTimerDisabled = previousIdleTimerDisabled
        }
    }

    enum Problem: LocalizedError {
        case missingStage, buffer, encode, rotated
        var errorDescription: String? {
            switch self {
            case .missingStage: "The scene is unavailable. Open it and try again."
            case .buffer: "This device ran out of image memory. Try a shorter recording."
            case .encode: "The movie could not be encoded. Check the available storage."
            case .rotated: "The frame size changed. Keep the same orientation while recording."
            }
        }
    }

    /// Start after menus and toolbars have dismissed. Do not request access
    /// to the display, photos, camera or microphone. Save only on user action.
    func start(seconds: Int, name: String, completion: @escaping @MainActor () -> Void) {
        guard !busy else { return }
        clearFile()
        let movie = seconds > 0
        output = movie ? .movie : .wallpaper
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("WakeUI-" + name + "-" + UUID().uuidString.prefix(6))
            .appendingPathExtension(movie ? "mp4" : "png")
        capture = Task { [weak self] in
            guard let self else { return }
            if movie { Self.beginMovie() }
            defer { if movie { Self.endMovie() } }
            do {
                try await Task.sleep(for: .milliseconds(550))
                guard let view = self.view, view.window != nil, view.bounds.width > 0, view.bounds.height > 0 else {
                    throw Problem.missingStage
                }
                if movie {
                    try await record(view, to: url, duration: Double(seconds))
                } else {
                    let format = UIGraphicsImageRendererFormat()
                    format.scale = view.traitCollection.displayScale
                    format.opaque = true
                    let renderer = UIGraphicsImageRenderer(bounds: view.bounds, format: format)
                    var rendered = false
                    let png = renderer.pngData { _ in
                        rendered = view.drawHierarchy(in: view.bounds, afterScreenUpdates: true)
                    }
                    guard rendered else { throw Problem.missingStage }
                    try png.write(to: url, options: .atomic)
                }
                try Task.checkCancellation()
                lastFile = url
                item = ShowcaseFile(url: url, isVideo: movie)
            } catch {
                try? FileManager.default.removeItem(at: url)
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
            output = nil
            capture = nil
            completion()
        }
    }

    func cancel(interrupted: Bool = false) {
        guard let capture, !capture.isCancelled else { return }
        capture.cancel()
        if interrupted {
            error = "The export was interrupted. Keep WakeUI open until the preview appears and try again."
        }
    }

    func clearFile() {
        if let lastFile { try? FileManager.default.removeItem(at: lastFile) }
        lastFile = nil
    }

    private func record(_ view: UIView, to url: URL, duration: Double) async throws {
        let size = view.bounds.size
        let scale = min(view.traitCollection.displayScale, 1440 / max(size.width, size.height))
        let width = max(2, Int(size.width * scale / 2) * 2)
        let height = max(2, Int(size.height * scale / 2) * 2)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 5_000_000, AVVideoExpectedSourceFrameRateKey: 24]
        ])
        input.expectsMediaDataInRealTime = true
        guard writer.canAdd(input) else { throw Problem.encode }
        writer.add(input)
        let frames = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ])
        guard writer.startWriting() else { throw writer.error ?? Problem.encode }
        writer.startSession(atSourceTime: .zero)
        defer { if writer.status == .writing { writer.cancelWriting() } }
        guard let pool = frames.pixelBufferPool else { throw Problem.buffer }

        let start = CACurrentMediaTime()
        var next = 0.0
        var added = 0
        while CACurrentMediaTime() - start < duration {
            try Task.checkCancellation()
            guard view.bounds.size == size, view.window != nil else { throw Problem.rotated }
            guard writer.status == .writing else { throw writer.error ?? Problem.encode }
            let now = CACurrentMediaTime() - start
            if now >= next, input.isReadyForMoreMediaData {
                try autoreleasepool {
                    let buffer = try Self.pixelBuffer(view, pool: pool, width: width, height: height)
                    let time = CMTime(seconds: added == 0 ? 0 : now, preferredTimescale: 600)
                    guard frames.append(buffer, withPresentationTime: time) else { throw writer.error ?? Problem.encode }
                }
                added += 1
                next = (floor(now * 24) + 1) / 24
            }
            try await Task.sleep(for: .seconds(max(0.004, next - (CACurrentMediaTime() - start))))
        }
        guard added > 1 else { throw Problem.encode }
        writer.endSession(atSourceTime: CMTime(seconds: duration, preferredTimescale: 600))
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? Problem.encode }
    }

    private static func pixelBuffer(_ view: UIView, pool: CVPixelBufferPool, width: Int, height: Int) throws -> CVPixelBuffer {
        var result: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &result) == kCVReturnSuccess,
              let result, CVPixelBufferLockBaseAddress(result, []) == kCVReturnSuccess else { throw Problem.buffer }
        defer { CVPixelBufferUnlockBaseAddress(result, []) }
        let bitmap = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let context = CGContext(data: CVPixelBufferGetBaseAddress(result), width: width, height: height,
                     bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(result),
                     space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: bitmap) else { throw Problem.buffer }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: CGFloat(width) / view.bounds.width, y: -CGFloat(height) / view.bounds.height)
        UIGraphicsPushContext(context)
        defer { UIGraphicsPopContext() }
        guard view.drawHierarchy(in: view.bounds, afterScreenUpdates: false) else { throw Problem.missingStage }
        return result
    }
}

struct ShowcasePreview: View {
    let file: ShowcaseFile
    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer?

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                Group {
                    if file.isVideo {
                        VideoPlayer(player: player)
                            .onAppear {
                                player = AVPlayer(url: file.url)
                                player?.play()
                            }
                            .onDisappear { player?.pause() }
                    } else if let image = UIImage(contentsOfFile: file.url.path) {
                        Image(uiImage: image).resizable().scaledToFit()
                            .accessibilityLabel("Exported wallpaper")
                            .accessibilityIdentifier("exportedWallpaper")
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                ShareLink(item: file.url) {
                    Label("Save or share", systemImage: "square.and.arrow.up").font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.borderedProminent).tint(.indigo)
                .accessibilityIdentifier("shareArtwork")
            }
            .padding()
            .navigationTitle(file.isVideo ? "Movie preview" : "Wallpaper preview")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
