import Foundation
import Testing
@testable import WakeUI

struct FlowFrameTests {
    private let size = CGSize(width: 360, height: 200)

    private func body(
        _ id: UUID = UUID(), x: CGFloat = 40, y: CGFloat = 50,
        kind: FluidElement.Kind = .obstacle
    ) -> FluidElement {
        FluidElement(id: id, frame: CGRect(x: x - 20, y: y - 10, width: 40, height: 20),
                     kind: kind, radius: 10, strength: 1)
    }

    @Test func directionRotatesTheViewportAndObstacleTogether() {
        typealias Vector = SIMD4<Float>
        let cases: [(FluidConfiguration.Direction, Vector, Vector, Vector)] = [
            // Direction, basis, viewport at rest, obstacle center and half extents.
            (.right, [1, 0, 0, 1], [360, 200, 0, 0], [40, 50, 20, 10]),
            (.down, [0, 1, -1, 0], [200, 360, 0, 0], [50, 320, 10, 20]),
            (.left, [-1, 0, 0, -1], [360, 200, 0, 0], [320, 150, 20, 10]),
            (.up, [0, -1, 1, 0], [200, 360, 0, 0], [150, 40, 10, 20]),
        ]
        for (direction, basis, viewport, expectedBody) in cases {
            var frame = FlowFrame()
            let space = FlowSpace(size: size, direction: direction)
            let (uniforms, bodies) = frame.update(space: space, configuration: .init(direction: direction),
                                                  elements: [body()], step: 0)
            #expect(uniforms.basis == basis)
            #expect(uniforms.viewport == viewport)
            #expect(bodies.first?.bounds == expectedBody)
        }
    }

    @Test func reversingTheCurrentPreservesTheSignOfCrosswind() {
        var frame = FlowFrame()
        let input = FluidInput(wind: [-250, 60])
        let space = FlowSpace(size: size, direction: .right)
        let (u, _) = frame.update(space: space, configuration: .init(), elements: [],
                                  step: 1.0 / 60, input: input)
        #expect(u.settings.x < 0)
        #expect(u.settings.x * u.motion.z > 0)
    }

    @Test(arguments: [1, 5, 10, 15, 20, 30, 60, 120])
    func oneSecondOfMotionAtRequestedRate(fps: Int) {
        var frame = FlowFrame()
        let config = FluidConfiguration(framesPerSecond: fps)
        let space = FlowSpace(size: size, direction: .right)
        var travel: Float = 0
        for _ in 0..<fps {
            let (u, _) = frame.update(space: space, configuration: config, elements: [], step: 1 / Float(fps))
            travel = u.viewport.z
        }
        #expect(abs(travel - 125) < 0.001)
        let (stalled, _) = frame.update(space: space, configuration: config, elements: [], step: 10)
        #expect(stalled.viewport.w <= max(0.05, 1.5 / Float(fps)))
    }

    @Test(arguments: [5, 10, 12, 15, 20, 30])
    func jitterDoesNotSlowTheClock(fps: Int) {
        let space = FlowSpace(size: size, direction: .right)
        let config = FluidConfiguration(framesPerSecond: fps)
        var frame = FlowFrame()
        for n in 0..<(2 * fps) {
            let step = 1 / Float(fps) + (n.isMultiple(of: 2) ? 1 : -1) / Float(60)
            _ = frame.update(space: space, configuration: config, elements: [], step: step)
        }
        let (u, _) = frame.update(space: space, configuration: config, elements: [], step: 0)
        #expect(abs(u.viewport.z - 250) < 0.001)
    }

    @Test func fractionalStepsKeepTheirSpeedOverLongRuns() {
        let space = FlowSpace(size: size, direction: .right)
        var frame = FlowFrame()
        let config = FluidConfiguration(framesPerSecond: 60)
        let seconds = 7200
        for _ in 0..<(60 * seconds) {
            _ = frame.update(space: space, configuration: config, elements: [], step: 1 / 60)
        }
        let (u, _) = frame.update(space: space, configuration: config, elements: [], step: 0)
        #expect(abs(u.viewport.z - Float(seconds * 125)) < 0.1)
    }

    @Test func crosswindIsContinuousThroughReversal() {
        let space = FlowSpace(size: size, direction: .right)
        var frame = FlowFrame()
        var previous: Float?
        for wind in -140 ... -110 {
            let (u, _) = frame.update(space: space, configuration: .init(), elements: [], step: 0.02,
                                      input: .init(wind: [Float(wind), 60]))
            if let previous { #expect(abs(previous - u.motion.z) < 0.05) }
            #expect(u.settings.x * u.motion.z >= 0)
            if u.settings.x == 0 { #expect(u.motion.z == 0) }
            previous = u.motion.z
        }
    }

    @Test func gridPreservesAspectAtTheResolutionCap() {
        let large = CGSize(width: 2048, height: 1024)
        #expect(FlowSpace(size: large, direction: .right).grid == SIMD2(512, 256))
        #expect(FlowSpace(size: large, direction: .down).grid == SIMD2(256, 512))
        #expect(FlowSpace(size: .zero, direction: .right).grid == SIMD2(2, 2))
    }

    @Test func metalBuffersHaveOneAlignedFloat4PerField() {
        let fields: [KeyPath<FlowUniforms, SIMD4<Float>>] = [
            \.viewport, \.settings, \.basis, \.color0, \.color1, \.color2, \.color3, \.motion, \.optics,
        ]
        for (index, field) in fields.enumerated() {
            #expect(MemoryLayout<FlowUniforms>.offset(of: field) == 16 * index)
        }
        #expect(MemoryLayout<FlowUniforms>.stride == 144)
        #expect(MemoryLayout<FlowPulse>.stride == 32)
        #expect(MemoryLayout<FlowBody>.offset(of: \.bounds) == 0)
        #expect(MemoryLayout<FlowBody>.offset(of: \.properties) == 16)
        #expect(MemoryLayout<FlowBody>.offset(of: \.basis) == 32)
        #expect(MemoryLayout<FlowBody>.stride == 48)
    }

    @Test func gpuCountMatchesTheTruncatedBufferInRegistrationOrder() {
        let space = FlowSpace(size: size, direction: .right)
        let kinds: [FluidElement.Kind] = [.obstacle, .emitter, .attractor]
        let elements = (0..<40).map { body(x: CGFloat($0), kind: kinds[$0 % 3]) }
        var frame = FlowFrame()
        let (uniforms, bodies) = frame.update(space: space, configuration: .init(),
                                              elements: elements, step: 0.02)
        #expect(bodies.count == 32)
        #expect(uniforms.settings.z == Float(bodies.count))
        for (index, item) in bodies.enumerated() {
            #expect(item.bounds.x == Float(index))
            #expect(item.properties == SIMD4<Float>(10, Float(index % 3), 1, 0))
        }
    }

    @Test func driftTracksIdentityAndOnlyMotionAcrossTheFlow() {
        var frame = FlowFrame()
        let space = FlowSpace(size: size, direction: .right)
        let a = UUID(), b = UUID()
        let first = frame.update(space: space, configuration: .init(),
                                 elements: [body(a), body(b, y: 180)], step: 0.05)
        #expect(first.0.settings.w == 1)
        let second = frame.update(space: space, configuration: .init(),
                                  elements: [body(b, y: 10), body(a, y: 61.5)], step: 0.05)
        #expect(second.0.settings.w == 0)
        #expect(second.1.map(\.properties.w) == [-1, 0.5])
        let third = frame.update(space: space, configuration: .init(),
                                 elements: [body(a, x: 210, y: 61.5), body(b, y: 180)], step: 0.05)
        #expect(third.1.map(\.properties.w) == [0, 1])
    }

    @Test func layoutChangesAndRemovalDiscardStaleMotion() {
        var frame = FlowFrame()
        let id = UUID()
        let original = FlowSpace(size: size, direction: .right)
        let rotated = FlowSpace(size: size, direction: .down)
        let resized = FlowSpace(size: CGSize(width: 420, height: 200), direction: .down)
        for space in [original, rotated, resized] {
            let (uniforms, bodies) = frame.update(space: space, configuration: .init(),
                                                  elements: [body(id)], step: 0.02)
            #expect(uniforms.settings.w == (space == resized ? 0 : 1))
            #expect(bodies.first?.properties.w == 0)
        }
        _ = frame.update(space: resized, configuration: .init(), elements: [], step: 0.02)
        let (uniforms, bodies) = frame.update(space: resized, configuration: .init(),
                                              elements: [body(id, x: 200)], step: 0.02)
        #expect(uniforms.settings.w == 0)
        #expect(bodies.first?.properties.w == 0)
    }

    @Test func stalledAndInvalidFramesCannotAdvanceOrPoisonTheClock() {
        var frame = FlowFrame()
        let space = FlowSpace(size: size, direction: .right)
        let id = UUID()
        let fast = FluidConfiguration(speed: 800, turbulence: 5)
        let first = frame.update(space: space, configuration: fast, elements: [body(id)], step: 10)
        #expect(first.0.settings == SIMD4<Float>(480, 1, 1, 1))
        #expect(first.0.viewport.w == 0.05)
        let frozen: [(Double, Float)] = [(0, 1), (-5, 1), (.nan, 1), (.infinity, 1),
                                         (80, .nan), (80, .infinity), (80, -1), (80, 0)]
        for (speed, step) in frozen {
            let config = FluidConfiguration(speed: speed, turbulence: .nan)
            let (uniforms, bodies) = frame.update(space: space, configuration: config,
                                                  elements: [body(id, y: 120)], step: step)
            #expect(uniforms.settings.x.isFinite)
            #expect(uniforms.settings.y == 0)
            #expect(uniforms.viewport.z == 24)
            #expect(uniforms.viewport.w == 0)
            #expect(bodies.first?.properties.w == 0)
        }
        let resumed = frame.update(space: space, configuration: .init(),
                                   elements: [body(id, y: 120)], step: 0.05)
        #expect(resumed.0.viewport.z == 24 + 125 * 0.05)
        #expect(resumed.1.first?.properties.w == 0)
    }
}
