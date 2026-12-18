import Foundation
import Metal
import SwiftUI
import Testing
@testable import WakeUI

/// Exercise the bundled shaders and the same render pass as the onscreen view.
@MainActor
@Suite(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
struct MetalTests {
    let size = 160

    private func draw(_ engine: FluidEngine, _ elements: [FluidElement],
                      step: Float = 0, direction: FluidConfiguration.Direction = .right,
                      style: FluidStyle = .filaments, input: FluidInput = .init(),
                      backdrop: FlowBackdrop? = nil) throws -> [UInt32] {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: size, height: size, mipmapped: false
        )
        descriptor.usage = .renderTarget
        descriptor.storageMode = .shared
        let target = try #require(engine.pipelines.device.makeTexture(descriptor: descriptor))
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].storeAction = .store
        let command = try #require(engine.pipelines.queue.makeCommandBuffer())
        try engine.encode(into: command, pass: pass, size: CGSize(width: size, height: size),
                          configuration: .init(direction: direction, style: style),
                          elements: elements, step: step, input: input, backdrop: backdrop)
        command.commit()
        command.waitUntilCompleted()
        try #require(command.status == .completed, "GPU error: \(String(describing: command.error))")
        var pixels = [UInt32](repeating: 0, count: size * size)
        pixels.withUnsafeMutableBytes {
            target.getBytes($0.baseAddress!, bytesPerRow: size * 4,
                            from: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0)
        }
        return pixels
    }

    private func differences(_ a: [UInt32], _ b: [UInt32]) -> Int {
        zip(a, b).reduce(0) { $0 + ($1.0 == $1.1 ? 0 : 1) }
    }

    @Test func stylesAreDistinctAndAdvanceOnlyWithTime() throws {
        var stills: [[UInt32]] = []
        for style in FluidStyle.allCases {
            let engine = try FluidEngine()
            let first = try draw(engine, [], style: style)
            #expect(Set(first).count > 32, "Flat output for \(style)")
            #expect(stills.allSatisfy { differences($0, first) > 100 }, "Duplicate style \(style)")
            stills.append(first)
            let paused = try draw(engine, [], style: style)
            #expect(differences(first, paused) == 0, "Unexpected movement in \(style)")
            let moving = try draw(engine, [], step: 0.04, style: style)
            #expect(differences(paused, moving) > 100, "No motion in \(style)")
        }
    }

    @Test func particlesMoveIndependentlyOfTheirDimBackgroundAndFreezeOnPause() throws {
        // The particle style's background never reaches this intensity.
        // Counting bright pixels detects a missing point draw or blend pass.
        func brightPixels(_ pixels: [UInt32]) -> Set<Int> {
            Set(pixels.indices.filter { i in
                let color = pixels[i]
                return max(color & 255, (color >> 8) & 255, (color >> 16) & 255) > 80
            })
        }
        let engine = try FluidEngine()
        let first = try draw(engine, [], style: .particles)
        let moved = try draw(engine, [], step: 0.04, style: .particles)
        let frozen = try draw(engine, [], style: .particles)
        let before = brightPixels(first)
        let after = brightPixels(moved)
        #expect(before.count > 20)
        #expect(after.count > 20)
        #expect(before.symmetricDifference(after).count > 20)
        #expect(differences(moved, frozen) == 0)
    }

    @Test func pulsesAreLocalDistinctAndClearedByAFieldReset() throws {
        let reference = try FluidEngine()
        let clear = try draw(reference, [], step: 0.025, direction: .down)
        let reset = try draw(reference, [], step: 0.025, direction: .right)
        var images: [[UInt32]] = []
        for mode in FluidInteraction.allCases where mode != .none {
            let engine = try FluidEngine()
            let pulse = FluidInput.Pulse(point: [0.25, 0.625], mode: mode, strength: 2,
                                         radius: 15, velocity: [64, -80], age: 0.15)
            let disturbed = try draw(engine, [], step: 0.025, direction: .down,
                                     input: .init(pulses: [pulse]))
            // Screen-space (40,100) must still receive the pulse in a downward flow.
            let near = (90..<110).reduce(0) { sum, y in
                let row = (y * size + 30)..<(y * size + 50)
                return sum + row.filter { disturbed[$0] != clear[$0] }.count
            }
            #expect(near > 40)
            #expect(disturbed[60 * size + 120] == clear[60 * size + 120])
            #expect(images.allSatisfy { differences($0, disturbed) > 100 })
            images.append(disturbed)
            let cleared = try draw(engine, [], step: 0.025, direction: .right)
            #expect(differences(cleared, reset) == 0)
        }
    }

    @Test func crosswindSteersWhileTailwindAcceleratesTravel() throws {
        let engine = try FluidEngine()
        let clear = try draw(engine, [])
        let down = try draw(engine, [], input: .init(wind: [0, 60]))
        let up = try draw(engine, [], input: .init(wind: [0, -60]))
        #expect(differences(clear, down) > 100)
        #expect(differences(up, down) > 100)
        #expect(try differences(draw(engine, []), clear) == 0)

        // A tailwind equal to the base speed doubles the distance traveled.
        let fast = try draw(engine, [], step: 0.02, input: .init(wind: [125, 0]))
        let normal = try draw(FluidEngine(), [], step: 0.04)
        #expect(differences(fast, normal) == 0)
        #expect(differences(fast, clear) > 100)
    }

    @Test func revealAndRefractionUseScreenCoordinatesAndPreserveAlpha() throws {
        let engine = try FluidEngine()
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: size, height: size, mipmapped: false)
        desc.usage = .shaderRead
        desc.storageMode = .shared
        let texture = try #require(engine.pipelines.device.makeTexture(descriptor: desc))
        var pixels = [UInt8]()
        for y in 0..<size {
            for x in 0..<size {
                if x < 15 { pixels += [0,0,0,0] }
                else { pixels += [UInt8(x), UInt8(y), 50, 255] }
            }
        }
        texture.replace(region: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0,
                        withBytes: pixels, bytesPerRow: size * 4)
        func image(_ progress: Double, _ strength: Double = 0, alone: Bool = true) -> FlowBackdrop {
            FlowBackdrop(texture: texture, standalone: alone, refraction: strength, reveal: progress)
        }
        let original = try draw(engine, [], backdrop: image(1))
        #expect(original[8] == 0)
        #expect(original[32 * size + 87] == 0xff572032)
        for direction in FluidConfiguration.Direction.allCases {
            let plain = try draw(engine, [], direction: direction)
            let hidden = try draw(engine, [], direction: direction, backdrop: image(0, alone: false))
            #expect(plain == hidden)
            let all = try draw(engine, [], direction: direction, backdrop: image(1))
            #expect(all == original)
            let none = try draw(engine, [], direction: direction, backdrop: image(0))
            #expect(none.allSatisfy { $0 == 0 })
            let half = try draw(engine, [], direction: direction, backdrop: image(0.5))
            #expect((0.3...0.7).contains(Double(half.filter { $0 != 0 }.count) / Double(half.count)))
            let wet = try draw(engine, [], direction: direction, backdrop: image(1, 1))
            #expect(differences(wet, all) > all.count / 2)
            let frozen = try draw(engine, [], direction: direction, backdrop: image(1, 1))
            #expect(frozen == wet)
            let next = try draw(engine, [], step: 0.03, direction: direction, backdrop: image(1, 1))
            #expect(differences(wet, next) > all.count / 3)
        }
    }

    @Test func opaqueBackdropAndMovingSolidsOccludePausedParticles() throws {
        let engine = try FluidEngine()
        let plain = try draw(engine, [], style: .particles)
        let circle = try #require(FluidEffect.obstacle(.circle).resolve(
            id: UUID(), in: CGRect(x: 20, y: 20, width: 120, height: 120)))
        let masked = try draw(engine, [circle], style: .particles)
        let region = (52..<108).flatMap { y in (52..<108).map { x in y * size + x } }
        #expect(Set(region.map { plain[$0] }).count > 10)
        #expect(Set(region.map { masked[$0] }).count == 1)
        #expect(try draw(engine, [], style: .particles) == plain)
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm,
            width: 1, height: 1, mipmapped: false)
        desc.usage = .shaderRead
        desc.storageMode = .shared
        let texture = try #require(engine.pipelines.device.makeTexture(descriptor: desc))
        var pixel: UInt32 = 0xff353332
        texture.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: &pixel, bytesPerRow: 4)
        let picture = FlowBackdrop(texture: texture, standalone: false, refraction: 0, reveal: 1)
        let composite = try draw(engine, [], style: .particles, backdrop: picture)
        #expect(Set(composite).count == 1)
    }

    @Test func pauseAndObstacle() throws {
        let engine = try FluidEngine()
        let still = try draw(engine, [])
        let repeated = try draw(engine, [])
        #expect(still == repeated)
        #expect(Set(still).count > 100)
        let frame = CGRect(x: 60, y: 60, width: 40, height: 40)
        let obstacle = try #require(FluidEffect.obstacle(.circle).resolve(id: UUID(), in: frame))
        let blocked = try draw(engine, [obstacle])
        let center = size * 80 + 80
        #expect(blocked[center] == blocked[center + 4])
        #expect(still[center] != blocked[center])
        // The flow outside the silhouette also changed.
        #expect(still[center - 32] != blocked[center - 32])
        let moving = try draw(engine, [obstacle], step: 0.03)
        #expect(moving[center - 32] != blocked[center - 32])
    }

    @Test func dyePersistsAfterEmitterLeaves() throws {
        let engine = try FluidEngine()
        let frame = CGRect(x: 36, y: 58, width: 44, height: 44)
        let source = try #require(FluidEffect.emitter(2).resolve(id: UUID(), in: frame))
        for _ in 0..<6 { _ = try draw(engine, [source], step: 0.025) }
        let wake = try draw(engine, [], step: 0.025)
        let reference = try FluidEngine()
        for _ in 0..<6 { _ = try draw(reference, [], step: 0.025) }
        let clear = try draw(reference, [], step: 0.025)
        let downstream = 80 * size + 80
        #expect(wake[downstream] != clear[downstream])
        #expect(wake[0] == clear[0])
    }

    @Test func multipleBodiesShareOneField() throws {
        let engine = try FluidEngine()
        let bounds = CGRect(x: 20, y: 40, width: 32, height: 32)
        let a = try #require(FluidEffect.obstacle(.circle).resolve(id: UUID(), in: bounds))
        let b = try #require(FluidEffect.obstacle(.capsule).resolve(
            id: UUID(), in: bounds.offsetBy(dx: 86, dy: 44)
        ))
        let pull = try #require(FluidEffect.attractor(2).resolve(
            id: UUID(), in: bounds.offsetBy(dx: 44, dy: 24)
        ))
        let baseline = try draw(engine, [a, b])
        let bent = try draw(engine, [a, b, pull])
        let reversed = try draw(engine, [b, a, pull])
        #expect(bent == reversed)
        #expect(bent[56 * size + 36] == bent[100 * size + 122])
        #expect(bent[68 * size + 80] != baseline[68 * size + 80])
    }

    @Test func contoursPreserveHolesAndReachTheLastPartialThreadgroup() throws {
        let engine = try FluidEngine()
        func symbol(_ name: String, center: CGFloat) throws -> FluidElement {
            let rect = CGRect(x: center - 31, y: 49, width: 62, height: 62)
            let image = Image(systemName: name).resizable()
            let mask = try #require(AlphaMask.render(image, size: rect.size, environment: EnvironmentValues()))
            let field = try #require(ContourField(mask: mask))
            #expect(!field.width.isMultiple(of: 16))
            return try #require(FluidEffect.contour(field).resolve(id: UUID(), in: rect))
        }
        let ring = try symbol("circle", center: 50)
        let disk = try symbol("circle.fill", center: 155)
        let bare = try draw(engine, [])
        let pair = try draw(engine, [ring, disk])
        let row = 80 * size
        let solid = pair[row + 155]
        #expect(solid == pair[row + size - 1])
        #expect(solid != bare[row + size - 1])
        #expect(pair[row + 50] != solid)
        #expect((19..<38).contains { pair[row + $0] == solid })
        #expect((62..<81).contains { pair[row + $0] == solid })
        #expect(try draw(engine, [ring, disk]) == pair)
        #expect(try draw(engine, []) == bare)
    }

    @Test func textDeflectsOutsideTheInkAndLeavesGapsInEveryDirection() throws {
        let engine = try FluidEngine()
        let rect = CGRect(x: 32, y: 48, width: 96, height: 64)
        // Two separated vertical stems of different heights. The asymmetry
        // detects reflections and transpositions when changing direction.
        var coverage = [UInt8](repeating: 0, count: 96 * 64)
        for y in 6..<58 {
            for x in 14..<28 { coverage[y * 96 + x] = 255 }
            if y < 32 {
                for x in 68..<82 { coverage[y * 96 + x] = 255 }
            }
        }
        let mask = AlphaMask(width: 96, height: 64, coverage: coverage)
        let shape = try #require(ContourField(mask: mask))
        let text = try #require(FluidEffect.contour(shape).resolve(id: UUID(), in: rect))
        for direction in FluidConfiguration.Direction.allCases {
            let bare = try draw(engine, [], direction: direction)
            let ink = try draw(engine, [text], direction: direction)
            let solid = ink[66 * size + 53]
            #expect(solid == ink[66 * size + 107])
            #expect(solid != ink[94 * size + 107])
            #expect(solid != ink[66 * size + 80])
            // Outside the shape the stream must actually bend, even on a still frame.
            #expect((60..<90).contains { y in ink[y * size + 40] != bare[y * size + 40] })
            let again = try draw(engine, [text], direction: direction)
            #expect(ink == again)
        }
    }
}
