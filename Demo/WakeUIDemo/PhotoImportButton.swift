import ImageIO
import PhotosUI
import SwiftUI
import UIKit

struct PhotoImportButton: View {
    var needsTransparency = true
    let onImport: (UIImage) -> Void
    @State private var selection: PhotosPickerItem?
    @State private var message = ""
    @State private var showingError = false

    var body: some View {
        let loading = selection != nil
        PhotosPicker(selection: $selection, matching: .images, preferredItemEncoding: .current) {
            Label("Choose photo", systemImage: "photo.badge.plus")
                .opacity(loading ? 0 : 1)
                .overlay {
                    if loading { ProgressView().controlSize(.small) }
                }
        }
        .accessibilityIdentifier("pickImage")
        .task(id: selection) {
            guard let item = selection else { return }
            do {
                guard let data = try await item.loadTransferable(type: Data.self) else {
                    throw ImportError.unreadable
                }
                try Task.checkCancellation()
                let image = try await PhotoDecoder().decode(data, needsTransparency: needsTransparency)
                guard !Task.isCancelled, selection == item else { return }
                onImport(UIImage(cgImage: image))
            } catch {
                guard !Task.isCancelled, selection == item else { return }
                if !(error is CancellationError) {
                    message = (error as? ImportError ?? .unreadable).rawValue
                    showingError = true
                }
            }
            selection = nil
        }
        .onDisappear { selection = nil }
        .alert("Couldn’t use this image", isPresented: $showingError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message)
        }
    }
}

private enum ImportError: String, Error {
    case unreadable = "Try another image or make sure the photo is downloaded."
    case noContour = "Choose a cutout with a transparent background, such as a PNG sticker."
}

/// Decode and check the actual alpha values off the main actor.
private actor PhotoDecoder {
    func decode(_ data: Data, needsTransparency: Bool) throws -> CGImage {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: needsTransparency ? 1024 : 2048,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { throw ImportError.unreadable }

        try Task.checkCancellation()
        guard needsTransparency else { return image }
        let width = image.width, height = image.height
        var alpha = [UInt8](repeating: 0, count: width * height)
        try alpha.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(data: bytes.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width, space: nil,
                                          bitmapInfo: CGBitmapInfo(alpha: .alphaOnly))
            else { throw ImportError.unreadable }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        guard alpha.contains(where: { $0 < 128 }), alpha.contains(where: { $0 >= 128 })
        else { throw ImportError.noContour }
        return image
    }
}
