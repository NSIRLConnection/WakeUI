import Foundation
import SwiftUI

/// A shared fluid surface behind a centered stack of SwiftUI views.
///
/// The container fills the proposed space. Give it an explicit height inside a
/// vertical scroll view. Each modifier contributes its size and orientation to
/// the nearest container. Views smaller than one point on either axis are ignored.
public struct FluidContainer<Content: View>: View {
    private let configuration: FluidConfiguration
    private let isPaused: Bool
    private let content: Content
    @Environment(\.fluidFrameObserver) private var observer
    @Environment(\.fluidPicture) private var picture
    @Environment(\.fluidController) private var reader
    @Environment(\.fluidStyle) private var style
    @Environment(\.scenePhase) private var scene
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var local = FluidController()
    @State private var field = FluidField()

    private var effective: FluidConfiguration {
        var result = configuration
        if let style { result.style = style }
        return result.resolvingQuality()
    }

    public init(
        configuration: FluidConfiguration = .init(),
        isPaused: Bool = false,
        @ViewBuilder content: () -> Content
    ) {
        self.configuration = configuration
        self.isPaused = isPaused
        self.content = content()
    }

    public var body: some View {
        let controller = reader ?? local
        let paused = isPaused || scene != .active || (configuration.respectsReduceMotion && reduceMotion)
            || !configuration.speed.isFinite || configuration.speed <= 0
        ZStack { content }
            .environment(\.fluidFrameObserver, nil)
            .environment(\.fluidField, field)
            .environment(\.pulseController, controller)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .backgroundPreferenceValue(FluidAnchors.self) { anchors in
                GeometryReader { proxy in
                    let elements = anchors.compactMap { anchor -> FluidElement? in
                        var element = anchor.effect.resolve(id: anchor.id, corners: proxy[anchor.corners])
                        element?.drifter = anchor.drifter
                        return element
                    }
                    let obstacles = DriftObstacles(size: proxy.size, elements: elements)
                    FluidLayer(
                        configuration: effective,
                        isPaused: paused,
                        controller: controller,
                        elements: elements,
                        size: proxy.size,
                        picture: picture, observer: observer
                    )
                    .environment(\.fluidField, field)
                    .allowsHitTesting(false)
                    .onChange(of: obstacles, initial: true) { field.obstacles = obstacles }
                    FluidInputLayer(controller: controller, paused: paused)
                }
                .accessibilityHidden(true)
            }
            // A nested container owns its anchors. Keep them out of the outer field.
            .transformPreference(FluidAnchors.self) { $0 = [] }
            .coordinateSpace(name: field.id)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { field.size = $0 }
    }
}

/// The outline that deflects the current around a view.
public enum FluidShape: Equatable, Sendable {
    /// A circle centered in the view, sized to its shorter dimension.
    case circle
    /// A capsule spanning the full bounds of the view.
    case capsule
    /// A rectangle with the corner radius in points, capped at half the shorter side.
    case roundedRectangle(cornerRadius: CGFloat)
}

public extension View {
    /// Deflects the current around this view. Apply after sizing the control
    /// and before adding any spacing that should remain open to the flow.
    /// Apply `rotationEffect` after this modifier to rotate the obstacle too.
    func fluidObstacle(_ shape: FluidShape = .capsule) -> some View {
        modifier(FluidRegistration(effect: .obstacle(shape)))
    }

    /// Emits fluid at this view's center. Strength is limited to 0...4, with 0 disabling emission.
    func fluidEmitter(strength: Double = 1) -> some View {
        modifier(FluidRegistration(effect: .emitter(strength)))
    }

    /// Pulls fluid toward this view's center. Strength is limited to 0...4, with 0 disabling attraction.
    func fluidAttractor(strength: Double = 1) -> some View {
        modifier(FluidRegistration(effect: .attractor(strength)))
    }
}

struct FluidRegistration: ViewModifier {
    @State private var id = UUID()
    let effect: FluidEffect

    func body(content: Content) -> some View {
        // A transformed CGRect only gives the enclosing box. Three points
        // retain the two edges even when SwiftUI rotates an ancestor.
        let source = Anchor<[CGPoint]>.Source([.topLeading, .topTrailing, .bottomLeading])
        content.transformAnchorPreference(key: FluidAnchors.self, value: source) { [id, effect] values, corners in
            values.append(FluidAnchor(id: id, effect: effect, corners: corners))
        }
    }
}

struct FluidAnchor {
    let id: UUID
    let effect: FluidEffect
    let corners: Anchor<[CGPoint]>
    var drifter: UUID? = nil  // The drifting view that contains this one.
}

enum FluidAnchors: PreferenceKey {
    static var defaultValue: [FluidAnchor] { [] }

    static func reduce(value: inout [FluidAnchor], nextValue: () -> [FluidAnchor]) {
        value.append(contentsOf: nextValue())
    }
}

/// Resolved in container-local points, independent of the drawable's pixel scale.
struct FluidElement: Equatable, Sendable {
    enum Kind: Equatable, Sendable { case obstacle, emitter, attractor, contour(ContourField) }

    let id: UUID
    let frame: CGRect  // Center and lengths of the two edges before rotation.
    let kind: Kind
    let radius: CGFloat
    let strength: Double
    var basis: SIMD4<Float> = [1, 0, 0, 1]  // Local x and y unit vectors in screen space.
    var drifter: UUID? = nil
}

enum FluidEffect: Equatable, Sendable {
    case obstacle(FluidShape)
    case emitter(Double)
    case attractor(Double)
    case contour(ContourField?)

    func resolve(id: UUID, corners: [CGPoint]) -> FluidElement? {
        guard corners.count == 3 else { return nil }
        let origin = corners[0], right = corners[1], bottom = corners[2]
        let dx = CGVector(dx: right.x - origin.x, dy: right.y - origin.y)
        let dy = CGVector(dx: bottom.x - origin.x, dy: bottom.y - origin.y)
        if dx.dy == 0, dy.dx == 0, dx.dx > 0, dy.dy > 0 {
            return resolve(id: id, in: CGRect(origin: origin, size: CGSize(width: dx.dx, height: dy.dy)))
        }
        let width = hypot(dx.dx, dx.dy), height = hypot(dy.dx, dy.dy)
        let bounds = CGRect(x: (right.x + bottom.x - width) / 2, y: (right.y + bottom.y - height) / 2,
                            width: width, height: height)
        guard var element = resolve(id: id, in: bounds) else { return nil }
        let basis = SIMD4(Float(dx.dx / width), Float(dx.dy / width),
                          Float(dy.dx / height), Float(dy.dy / height))
        // Reject an edge-on view before the shader inverts its basis.
        guard abs(basis.x * basis.w - basis.y * basis.z) > 0.0001 else { return nil }
        element.basis = basis
        return element
    }

    func resolve(id: UUID, in bounds: CGRect) -> FluidElement? {
        guard bounds.size.width >= 1, bounds.size.height >= 1,
              Float(bounds.midX).isFinite, Float(bounds.midY).isFinite,
              Float(bounds.width).isFinite, Float(bounds.height).isFinite else { return nil }

        let diameter = min(bounds.width, bounds.height)
        var radius = diameter / 2
        var frame = bounds
        let kind: FluidElement.Kind
        let strength: Double
        switch self {
        case .obstacle(let shape):
            kind = .obstacle
            strength = 1
            switch shape {
            case .circle:
                frame = CGRect(x: bounds.midX - radius, y: bounds.midY - radius,
                               width: diameter, height: diameter)
            case .capsule:
                break
            case .roundedRectangle(let requested):
                radius = requested.isFinite ? min(max(0, requested), radius) : 0
            }
        case .emitter(let value):
            kind = .emitter
            strength = value
        case .attractor(let value):
            kind = .attractor
            strength = value
        case .contour(let field):
            guard let field else { return nil }
            kind = .contour(field)
            strength = 1
        }
        guard strength.isFinite, strength > 0 else { return nil }
        return FluidElement(id: id, frame: frame, kind: kind, radius: radius, strength: min(strength, 4))
    }
}
