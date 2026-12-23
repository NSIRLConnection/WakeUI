import SwiftUI
import MetalKit

struct FlowBackdrop {
    let texture: MTLTexture
    let standalone: Bool
    let refraction: Double
    let reveal: Double

    var optics: SIMD4<Float> {
        [standalone ? 2 : 1,
         Float(refraction.isFinite ? max(0, min(1, refraction)) : 0),
         Float(reveal.isFinite ? max(0, min(1, reveal)) : 0), 0]
    }
}

struct FluidPicture {
    let image: Image
    var strength: Double
    var reveal: Double
    var standalone: Bool = false
}

extension EnvironmentValues {
    @Entry var fluidPicture: FluidPicture? = nil
}

public extension View {
    /// Renders a static image in the fluid layer, behind SwiftUI controls.
    /// The image fills and clips to the container. Transparent areas show the
    /// current. Both refraction and reveal are fractions in 0...1.
    func fluidBackdrop(_ image: Image, refraction: Double = 0.5, reveal: Double = 1) -> some View {
        modifier(FlowImageModifier(image: image, strength: refraction, reveal: reveal))
    }

    /// Reveals content from leading to trailing with a rippling edge.
    /// Animate progress from zero to one, or reverse it to dissolve the view.
    /// Reduce Motion substitutes a crossfade.
    func fluidReveal(progress: Double) -> some View {
        modifier(RevealModifier(progress: progress.isFinite ? min(1, max(0, progress)) : 0))
    }
}

public extension Image {
    /// Refracts this static image with an independent current. Apply before
    /// layout modifiers. Use fluidBackdrop for a container's shared field.
    @MainActor func fluidRefraction(strength: Double = 0.5, isPaused: Bool = false) -> some View {
        RefractedImage(image: self, strength: strength, isPaused: isPaused)
    }
}

private struct FlowImageModifier: ViewModifier, Animatable {
    let image: Image
    nonisolated var strength: Double
    nonisolated var reveal: Double
    nonisolated var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(strength, reveal) }
        set { strength = newValue.first; reveal = newValue.second }
    }

    func body(content: Content) -> some View {
        content.environment(\.fluidPicture, FluidPicture(image: image, strength: strength, reveal: reveal))
    }
}

private struct RefractedImage: View, Animatable {
    let image: Image
    nonisolated var strength: Double
    let isPaused: Bool
    nonisolated var animatableData: Double {
        get { strength }
        set { strength = newValue }
    }
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.fluidController) private var reader
    @State private var local = FluidController()

    var body: some View {
        let enabled = strength > 0 && strength.isFinite && !reduceMotion
        image
            .opacity(enabled ? 0 : 1)
            .overlay {
                if enabled {
                    GeometryReader { proxy in
                        FluidLayer(configuration: .init(), isPaused: isPaused || phase != .active,
                                   controller: reader ?? local, elements: [], size: proxy.size,
                                   picture: FluidPicture(image: image, strength: strength,
                                                         reveal: 1, standalone: true))
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            .accessibilityRepresentation { image }
    }
}

// The layout key deliberately omits animation time, refraction and reveal.
// Moving sliders must not rasterize and upload the picture on every draw.
struct FluidLayer: View {
    let configuration: FluidConfiguration
    let isPaused: Bool
    let controller: FluidController
    let elements: [FluidElement]
    let size: CGSize
    let picture: FluidPicture?
    var observer: FrameObserver? = nil
    @Environment(\.self) private var environment
    var cache: PipelineCache = .shared
    @State private var loaded: (request: Request, texture: MTLTexture)?

    private struct Request: Equatable {
        let key: Key
        let size: CGSize
    }

    private struct Key: Equatable {
        let image: Image
        let scale: CGFloat
        let scheme: ColorScheme
        let standalone: Bool
        let variants: SymbolVariants
        let imageScale: Image.Scale
        let font: Font?
        let direction: LayoutDirection
        let dynamicType: DynamicTypeSize
        let weight: LegibilityWeight?
        let locale: Locale
    }

    var body: some View {
        let key = picture.map { Key(image: $0.image, scale: environment.displayScale,
                                    scheme: environment.colorScheme, standalone: $0.standalone,
                                    variants: environment.symbolVariants, imageScale: environment.imageScale,
                                    font: environment.font, direction: environment.layoutDirection,
                                    dynamicType: environment.dynamicTypeSize, weight: environment.legibilityWeight,
                                    locale: environment.locale) }
        // Observe shared success even after this view has exhausted its retries.
        let pipelines = cache.ready
        let request = pipelines == nil ? nil : key.map { Request(key: $0, size: size) }
        let backdrop = picture.flatMap { item -> FlowBackdrop? in
            // Keep the last frame visible until the replacement is uploaded.
            guard let loaded, loaded.request.key.standalone == item.standalone else { return nil }
            return FlowBackdrop(texture: loaded.texture, standalone: item.standalone,
                                refraction: item.strength, reveal: item.reveal)
        }
        Group {
            if let picture, picture.standalone, backdrop == nil {
                picture.image
            } else if let pipelines {
                FluidSurface(pipelines: pipelines, configuration: configuration, isPaused: isPaused,
                             controller: controller, elements: elements, backdrop: backdrop, observer: observer)
            } else {
                Color.clear
            }
        }
        .task {
            for delay in [0, 150, 450] {
                guard cache.ready == nil else { return }
                if delay > 0 { try? await Task.sleep(for: .milliseconds(delay)) }
                guard !Task.isCancelled else { return }
                do {
                    _ = try await cache.load()
                    return
                } catch {
                    if delay == 450 { FluidSurface.Coordinator.reportFailure(error) }
                }
            }
        }
        .task(id: request) {
            guard let pipelines else { return }
            guard loaded?.request != request else { return }
            guard let request else { loaded = nil; return }
            let size = request.size
            guard size.width >= 1, size.height >= 1, size.width.isFinite, size.height.isFinite else { return }
            // Stretch the last texture during a resize. SwiftUI cancels pending
            // work as the layout changes, so only the settled size is uploaded.
            if loaded?.request.key == request.key {
                try? await Task.sleep(for: .milliseconds(100))
            }
            guard !Task.isCancelled else { return }
            loaded = Self.upload(request, environment: environment, device: pipelines.device).map { (request, $0) }
        }
    }

    private static func upload(_ request: Request, environment: EnvironmentValues, device: MTLDevice) -> MTLTexture? {
        let size = request.size, key = request.key
        let image = Group {
            if key.standalone { key.image }
            else { key.image.resizable().scaledToFill() }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .environment(\.self, environment)
        let renderer = ImageRenderer(content: image)
        renderer.proposedSize = ProposedViewSize(size)
        renderer.scale = min(max(1, key.scale), 2048 / max(size.width, size.height))
        guard let cg = renderer.cgImage else { return nil }
        // Convert gray, indexed and wide-gamut sources to premultiplied sRGB.
        let width = cg.width, height = cg.height
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let bytes = context.data else { return nil }
        context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm,
                            width: width, height: height, mipmapped: false)
        descriptor.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0,
                        withBytes: bytes, bytesPerRow: width * 4)
        return texture
    }
}

public extension AnyTransition {
    /// Ripple across inserted or removed content. Reduce Motion uses a fade.
    static var fluidReveal: AnyTransition {
        .modifier(active: RevealModifier(progress: 0), identity: RevealModifier(progress: 1))
    }
}

private struct RevealModifier: ViewModifier {
    let progress: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(reduceMotion ? progress : 1)
            // Shapes already mirror in right-to-left layouts. Keep the same
            // modifier at both endpoints to preserve the content's state.
            .clipShape(RippleFront(progress: reduceMotion ? 1 : progress))
            .allowsHitTesting(progress > 0)
            .accessibilityHidden(progress == 0)
    }
}

struct RippleFront: Shape {
    var progress: Double
    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        guard progress > 0 else { return Path() }
        if progress >= 1 { return Path(.infinite) }
        // Only the advancing edge should clip shadows and overlaid badges.
        let bleed = max(64, rect.width, rect.height)
        let outer = rect.insetBy(dx: -bleed, dy: -bleed)
        var path = Path()
        let steps = max(32, min(512, Int(rect.height / 2)))
        let amplitude = sin(progress * .pi) * min(55, rect.width * 0.16)
        path.move(to: outer.origin)
        for i in 0...steps {
            let y = Double(i) / Double(steps)
            let phase = 15 * y + progress * 9
            let ripple = 0.55 * sin(phase) + 0.25 * cos(phase * 2.5 - progress * 7)
                + 0.14 * sin(phase * 5.2 + progress)
            let x = rect.minX + rect.width * progress + amplitude * ripple
            if i == 0 { path.addLine(to: CGPoint(x: x, y: outer.minY)) }
            path.addLine(to: CGPoint(x: x, y: rect.minY + rect.height * y))
            if i == steps { path.addLine(to: CGPoint(x: x, y: outer.maxY)) }
        }
        path.addLine(to: CGPoint(x: outer.minX, y: outer.maxY))
        path.closeSubpath()
        return path
    }
}
