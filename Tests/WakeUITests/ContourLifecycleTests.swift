#if os(macOS)
import MetalKit
import SwiftUI
import Testing
@testable import WakeUI

@MainActor
@Suite(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
struct ContourLifecycleTests {
    private struct ResizableSymbol: View {
        let side: CGFloat
        var body: some View {
            FluidContainer(isPaused: true) {
                Image(systemName: "airplane").resizable().fluidImageObstacle()
                    .frame(width: side, height: side)
            }
            .frame(width: 200, height: 200)
        }
    }

    @Test func resizingSymbolKeepsItsRegistrationWhileLayoutChanges() async throws {
        let host = HostedSurface(ResizableSymbol(side: 60), size: CGSize(width: 200, height: 200))
        defer { host.close() }
        func field() -> ContourField? {
            guard let element = host.coordinator?.elements.first,
                  case .contour(let field) = element.kind else { return nil }
            return field
        }
        try await host.waitUntil { field() != nil }
        let initial = try #require(field())
        for side in stride(from: 64, through: 180, by: 4) {
            let prior = ObjectIdentifier(try #require(field()))
            let start = ContinuousClock.now
            host.update(ResizableSymbol(side: CGFloat(side)))
            #expect(host.coordinator?.elements.first?.frame.width == CGFloat(side))
            #expect(field().map(ObjectIdentifier.init) == prior)
            try await Task.sleep(for: .milliseconds(8))
            let visible = try #require(field())
            if ContinuousClock.now - start < .milliseconds(100) {
                // A previous size may have finished while SwiftUI delivered
                // this update. The current size must still be debouncing.
                #expect(visible.width - 2 * visible.padding < side * 3 / 2)
            }
        }
        try await host.waitUntil { field().map { $0.width - 2 * $0.padding == 270 } == true }
        let final = try #require(field())
        #expect(final !== initial)
    }

    private struct Tabs: View {
        let selection: Int
        let onDisappear: () -> Void

        var body: some View {
            TabView(selection: .constant(selection)) {
                FluidContainer(isPaused: true) {
                    Image(systemName: "circle.fill").resizable().fluidImageObstacle()
                        .frame(width: 64, height: 64)
                        .onDisappear(perform: onDisappear)
                }
                .tag(0)
                .tabItem { Text("Current") }
                Color.clear.tag(1).tabItem { Text("Other") }
            }
        }
    }

    @Test func retainedTabRestoresContourWithoutLayoutChanges() async throws {
        var disappeared = false
        func tabs(_ selection: Int) -> Tabs {
            Tabs(selection: selection) { disappeared = true }
        }
        let host = HostedSurface(tabs(0), size: CGSize(width: 360, height: 250))
        defer { host.close() }

        func contour() -> (id: UUID, frame: CGRect, field: ContourField)? {
            guard let element = host.coordinator?.elements.first,
                  case .contour(let field) = element.kind else { return nil }
            return (element.id, element.frame, field)
        }

        try await host.waitUntil { contour() != nil }
        let first = try #require(contour())
        host.update(tabs(1))
        try await host.waitUntil { disappeared }
        host.update(tabs(0))
        // A stale registration could briefly remain while the new field is solved.
        try await host.waitUntil { contour().map { $0.field !== first.field } == true }
        let restored = try #require(contour())
        #expect(restored.id == first.id)
        #expect(restored.frame == first.frame)
        #expect(restored.field.texels.elementsEqual(first.field.texels))
    }
}
#endif
