import Foundation
import simd

/// The shader always solves a left-to-right flow. This maps the SwiftUI viewport
/// into that coordinate system and passes the same transform to the fragment stage.
struct FlowSpace: Equatable {
    var size: SIMD2<Float>
    var axis: SIMD2<Float>
    var normal: SIMD2<Float> { [-axis.y, axis.x] }

    init(size: CGSize, direction: FluidConfiguration.Direction) {
        let screen = SIMD2(Float(size.width), Float(size.height))
        switch direction {
        case .right: axis = [1, 0]
        case .down: axis = [0, 1]
        case .left: axis = [-1, 0]
        case .up: axis = [0, -1]
        }
        self.size = axis.x == 0 ? SIMD2(screen.y, screen.x) : screen
    }

    func center(_ frame: CGRect) -> SIMD2<Float> {
        let offset = SIMD2(Float(frame.midX), Float(frame.midY))
            - (axis.x == 0 ? SIMD2(size.y, size.x) : size) * 0.5
        return SIMD2(dot(offset, axis), dot(offset, normal)) + size * 0.5
    }

    /// Keep the compute cost independent of a device's Retina scale.
    var grid: SIMD2<Int> {
        let scale = min(0.65, 512 / max(1, size.max()))
        return SIMD2(max(2, Int(ceil(size.x * scale))), max(2, Int(ceil(size.y * scale))))
    }
}

// Each property is one aligned float4. Keep these layouts in sync with Wake.metal.
struct FlowUniforms {
    var viewport: SIMD4<Float>    // size.xy, distance traveled, time step
    var settings: SIMD4<Float>    // speed, turbulence, element count, reset
    var basis: SIMD4<Float>       // axis.xy, normal.xy
    var color0: SIMD4<Float>
    var color1: SIMD4<Float>
    var color2: SIMD4<Float>
    var color3: SIMD4<Float>
    var motion: SIMD4<Float>      // style, pulse count, crosswind slope, reserved
    var optics: SIMD4<Float> = .zero // backdrop enabled, refraction, reveal, reserved
}

struct FlowPulse {
    var bounds: SIMD4<Float>       // center, radius, strength
    var details: SIMD4<Float>      // drag velocity, normalized age, mode

    init(_ pulse: FluidInput.Pulse, space: FlowSpace) {
        let screen = space.axis.x == 0 ? SIMD2(space.size.y, space.size.x) : space.size
        let offset = (pulse.point - SIMD2(repeating: 0.5)) * screen
        let center = SIMD2(dot(offset, space.axis), dot(offset, space.normal)) + space.size * 0.5
        bounds = SIMD4(lowHalf: center, highHalf: SIMD2(pulse.radius, pulse.strength))
        details = [dot(pulse.velocity, space.axis), dot(pulse.velocity, space.normal),
                   pulse.age, Float(pulse.mode.rawValue)]
    }

    init() { bounds = .zero; details = .zero }
}

struct FlowBody {
    var bounds: SIMD4<Float>      // center.xy, half extent.xy
    var properties: SIMD4<Float>  // radius (or contour border in pixels), kind, strength, transverse velocity
}

/// Persistent state is local to one container. A discontinuity in layout should
/// never be interpreted as a high-velocity drag.
struct FlowFrame {
    static let maximumBodies = 32
    private var lastSpace: FlowSpace?
    private var positions: [UUID: Float] = [:]
    private var travel: Float = 0

    mutating func update(space: FlowSpace, configuration: FluidConfiguration,
                         elements: [FluidElement], step: Float, input: FluidInput = .init()) -> (FlowUniforms, [FlowBody]) {
        let reset = space != lastSpace
        let speed = Float(configuration.speed.isFinite ? min(max(0, configuration.speed), 480) : 0)
        let turbulence = Float(configuration.turbulence.isFinite ? min(max(0, configuration.turbulence), 1) : 0)
        let dt = step.isFinite && speed > 0 ? min(max(0, step), 1 / 20) : 0
        let along = dot(input.wind, space.axis)
        let across = dot(input.wind, space.normal)
        let effective = min(720, max(-480, speed + along))
        let limit = min(0.8, 0.85 * space.size.y / max(space.size.x, 1))
        // The perpendicular gradient is multiplied by signed flow speed. Reverse
        // the slope with the current so downstream wind keeps its screen direction.
        let divisor = effective < 0 ? min(-120, effective) : max(120, effective)
        let slope = min(limit, max(-limit, across / divisor))
        travel += dt * effective
        var next: [UUID: Float] = [:]
        var bodies: [FlowBody] = []
        for element in elements.prefix(Self.maximumBodies) {
            let center = space.center(element.frame)
            let halfSize = SIMD2(Float(element.frame.width), Float(element.frame.height)) * 0.5
            var drift: Float = 0
            if !reset, dt > 0, let previous = positions[element.id] {
                drift = min(1, max(-1, (center.y - previous) / (dt * 460)))
            }
            next[element.id] = center.y
            let kind: Float
            var radius = Float(element.radius)
            switch element.kind {
            case .obstacle: kind = 0
            case .emitter: kind = 1
            case .attractor: kind = 2
            case .contour(let field):
                kind = 3
                radius = Float(field.padding)
            }
            bodies.append(FlowBody(
                bounds: SIMD4(lowHalf: center, highHalf: space.axis.x == 0 ? SIMD2(halfSize.y, halfSize.x) : halfSize),
                properties: [radius, kind, Float(element.strength), drift]
            ))
        }
        lastSpace = space
        positions = next
        let p = configuration.palette
        let uniforms = FlowUniforms(
            viewport: [space.size.x, space.size.y, travel, dt],
            settings: [effective, turbulence, Float(bodies.count), reset ? 1 : 0],
            basis: SIMD4(lowHalf: space.axis, highHalf: space.normal),
            color0: SIMD4(p.start, 1), color1: SIMD4(p.middleStart, 1),
            color2: SIMD4(p.middleEnd, 1), color3: SIMD4(p.end, 1),
            motion: [configuration.style.shaderIndex, Float(input.pulses.count), slope, 0]
        )
        return (uniforms, bodies)
    }
}
