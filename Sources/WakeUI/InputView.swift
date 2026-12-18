import SwiftUI

#if os(iOS)
import CoreMotion
import UIKit

struct PlatformInput: UIViewRepresentable {
    let controller: FluidController
    let settings: InputSettings

    func makeUIView(context: Context) -> InputView {
        let view = InputView()
        view.isMultipleTouchEnabled = true
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ view: InputView, context: Context) {
        view.relay.configure(controller, settings)
        view.refresh()
    }

    static func dismantleUIView(_ view: InputView, coordinator: ()) { view.stop() }
}

final class InputView: UIView {
    let relay = InputRelay()
    private let observer = TouchObserver()
    private var tiltTask: Task<Void, Never>?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        refresh()
    }

    func refresh() {
        guard window != nil else { stop(); return }
        isUserInteractionEnabled = relay.settings.listensToPointer
        // Observe from the hosting controller to include scrollable content,
        // even when the touch lands on a SwiftUI control above the fluid.
        let host = relay.settings.listensToPointer ? hostingView : nil
        if observer.view !== host {
            observer.view?.removeGestureRecognizer(observer)
            observer.surface = self
            host?.addGestureRecognizer(observer)
        }
        if relay.settings.tilt == 0 {
            tiltTask?.cancel()
            tiltTask = nil
        } else if tiltTask == nil {
            tiltTask = Task { [weak self] in
                await DeviceGravity.observe { [weak self] gravity in
                    guard let self, let scene = self.window?.windowScene else { return }
                    let orientation = scene.effectiveGeometry.interfaceOrientation
                    self.relay.tilt(DeviceGravity.convert(gravity, to: orientation))
                }
            }
        }
    }

    private var hostingView: UIView {
        var responder: UIResponder? = next
        while let item = responder {
            if let owner = item as? UIViewController, let view = owner.viewIfLoaded,
               isDescendant(of: view) { return view }
            responder = item.next
        }
        return superview ?? self
    }

    func stop() {
        observer.view?.removeGestureRecognizer(observer)
        tiltTask?.cancel()
        tiltTask = nil
        relay.stop()
    }
}

/// Sample only touches that begin over the local fluid. This observer never
/// claims a gesture, delays delivery or cancels UIControl and SwiftUI touches.
private final class TouchObserver: UIGestureRecognizer, UIGestureRecognizerDelegate {
    weak var surface: InputView?
    private var last: [ObjectIdentifier: PointerSample] = [:]

    init() {
        super.init(target: nil, action: nil)
        delegate = self
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let surface, surface.window != nil else { return false }
        var cursor: UIView? = surface
        while let candidate = cursor {
            if candidate.isHidden || candidate.alpha <= 0.01 { return false }
            if (candidate === surface || candidate.clipsToBounds)
                && !candidate.bounds.contains(touch.location(in: candidate)) { return false }
            if candidate === view { break }
            cursor = candidate.superview
        }
        return true
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        sample(touches)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        sample(touches)
    }

    private func sample(_ touches: Set<UITouch>) {
        guard let surface else { return }
        for touch in touches {
            let point = PointerSample(location: touch.location(in: surface), time: touch.timestamp,
                                      screen: touch.location(in: nil))
            let previous = last.updateValue(point, forKey: ObjectIdentifier(touch))
            surface.relay.receive(point, previous: previous, in: surface.bounds)
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        for touch in touches { last.removeValue(forKey: ObjectIdentifier(touch)) }
        if last.isEmpty { state = .failed }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        touchesEnded(touches, with: event)
    }

    override func reset() {
        last.removeAll(keepingCapacity: true)
        super.reset()
    }
}

/// Multiple active surfaces share one sensor. A cancelled view releases its
/// subscription even when no measurements have arrived.
@MainActor
enum DeviceGravity {
    private static let motion = CMMotionManager()
    private static var consumers = 0

    static func observe(_ callback: (CGVector) -> Void) async {
        guard !Task.isCancelled, motion.isDeviceMotionAvailable else { return }
        if consumers == 0 {
            motion.deviceMotionUpdateInterval = 1.0 / 30
            motion.startDeviceMotionUpdates()
        }
        consumers += 1
        defer {
            consumers -= 1
            if consumers == 0 { motion.stopDeviceMotionUpdates() }
        }
        while !Task.isCancelled {
            if let g = motion.deviceMotion?.gravity { callback(CGVector(dx: g.x, dy: g.y)) }
            do { try await Task.sleep(for: .milliseconds(33)) } catch { return }
        }
    }

    static func convert(_ g: CGVector, to orientation: UIInterfaceOrientation) -> CGVector {
        switch orientation {
        case .landscapeLeft: CGVector(dx: g.dy, dy: g.dx)
        case .landscapeRight: CGVector(dx: -g.dy, dy: -g.dx)
        case .portraitUpsideDown: CGVector(dx: -g.dx, dy: g.dy)
        default: CGVector(dx: g.dx, dy: -g.dy)
        }
    }
}
#elseif os(macOS)
import AppKit

struct PlatformInput: NSViewRepresentable {
    let controller: FluidController
    let settings: InputSettings

    func makeNSView(context: Context) -> InputView { InputView() }

    func updateNSView(_ view: InputView, context: Context) {
        view.relay.configure(controller, settings)
        view.refresh()
    }

    static func dismantleNSView(_ view: InputView, coordinator: ()) { view.stop() }
}

final class InputView: NSView {
    let relay = InputRelay()
    private var monitor: Any?
    private var last: PointerSample?
    override var isFlipped: Bool { true }

    // The event monitor is passive. Do not block clicks meant for a parent.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        refresh()
    }

    func refresh() {
        guard window != nil, relay.settings.listensToPointer else { stop(); return }
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .scrollWheel]
        ) { [weak self] event in
            self?.receive(event)
            return event
        }
    }

    private func receive(_ event: NSEvent) {
        if event.type == .leftMouseUp || event.type == .leftMouseDown { last = nil }
        guard let window, event.window === window, !isHiddenOrHasHiddenAncestor else { return }
        let point = convert(event.locationInWindow, from: nil)
        guard visibleRect.contains(point) else { return }
        if event.type == .scrollWheel {
            let scale = event.hasPreciseScrollingDeltas ? 50.0 : 240.0
            relay.scroll(CGVector(dx: event.scrollingDeltaX * scale, dy: event.scrollingDeltaY * scale))
        } else if event.type == .leftMouseDown || (event.type == .leftMouseDragged && last != nil) {
            let sample = PointerSample(location: point, time: event.timestamp,
                                       screen: CGPoint(x: event.locationInWindow.x, y: -event.locationInWindow.y))
            relay.receive(sample, previous: last, in: bounds)
            last = sample
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        last = nil
        relay.stop()
    }
}
#endif
