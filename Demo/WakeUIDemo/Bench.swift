import Metal
import SwiftUI
import UniformTypeIdentifiers
import WakeUI

/// One uninterrupted measurement of the WAKE scene, with fixed simulation
/// steps. Keep one Metal surface and one cached contour across all blocks.
struct Bench: View {
    @Environment(\.scenePhase) private var phase
    @State private var recorder = BenchRecorder()
    @State private var target = 0
    @State private var exporting = false
    @State private var exportError: String?

    private var targets: [Int] { target == 0 ? [30, 60, 120] : [target] }

    var body: some View {
        Group {
            if let block = recorder.current {
                running(block)
            } else {
                GeometryReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            if let result = recorder.result {
                                results(result, width: max(0, min(540, proxy.size.width - 36)))
                            } else {
                                setup
                            }
                        }
                        .frame(maxWidth: 540)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .tint(.cyan)
        .onChange(of: phase) {
            if phase != .active { recorder.stop("Run interrupted. Keep Bench open until it finishes.") }
        }
        .onDisappear { recorder.stop() }
        .fileExporter(isPresented: $exporting, item: recorder.result,
                      contentTypes: [.commaSeparatedText], defaultFilename: "WakeUI-Bench") { result in
            if case .failure(let error) = result { exportError = error.localizedDescription }
        }
    }

    @ViewBuilder private var setup: some View {
        GeometryReader { proxy in
            scene(size: proxy.size, block: nil)
        }
        .frame(height: 140)
        .clipShape(RoundedRectangle(cornerRadius: 22))
        Text("Render benchmark")
            .font(.system(.title, design: .rounded, weight: .bold))
        Text("Compare all six styles on this device. Each run renders WAKE in forward and reverse style order.")
            .foregroundStyle(.secondary)
        VStack(alignment: .leading, spacing: 8) {
            Text("Requested frame rate").font(.subheadline.bold())
            Picker("Requested frame rate", selection: $target) {
                Text("All").tag(0)
                ForEach([30, 60, 120], id: \.self) { rate in
                    Text("\(rate) fps").tag(rate)
                }
            }
            .pickerStyle(.segmented)
        }
        if let notice = recorder.notice {
            Text(notice).font(.callout).foregroundStyle(.orange).accessibilityIdentifier("benchNotice")
        }
        Button {
            exportError = nil
            recorder.start(targets)
        } label: {
            Label("Run benchmark", systemImage: "play.fill")
                .frame(maxWidth: .infinity, minHeight: 32)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .accessibilityIdentifier("benchRun")
        .disabled(phase != .active)

        VStack(alignment: .leading, spacing: 8) {
            Label("\(targets.count * 720) measured frames, plus warm-up", systemImage: "square.stack.3d.up")
            Label("The display may cap the requested frame rate.", systemImage: "speedometer")
            #if targetEnvironment(simulator)
            Label("Use a release build on a device for representative timings.", systemImage: "iphone")
            #endif
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
    }

    private func scene(size: CGSize, block: BenchBlock?) -> some View {
        let fontSize = min(140, size.width * 0.22, size.height * 0.54)
        let config = FluidConfiguration(turbulence: 0.6, direction: .down,
                                        framesPerSecond: block?.target ?? 30,
                                        respectsReduceMotion: false, style: block?.style ?? .filaments)
        return FluidContainer(configuration: config, isPaused: block == nil) {
            EdgeFade()
            Text(verbatim: "WAKE")
                .font(.system(size: fontSize, weight: .black, design: .rounded))
                .tracking(fontSize * 0.12)
                .foregroundStyle(.white)
                .fluidTextObstacle()
                .lineLimit(1)
                .minimumScaleFactor(0.2)
                .frame(maxWidth: size.width * 0.88)
        }
        .accessibilityHidden(true)
    }

    private func running(_ block: BenchBlock) -> some View {
        GeometryReader { proxy in
            scene(size: proxy.size, block: block)
                .onFluidFrame(simulationStep: 1.0 / 60) { frame in
                    recorder.receive(frame, for: block.id)
                }
                .onChange(of: proxy.size) {
                    recorder.stop("The render size changed. Keep the same orientation during a run.")
                }
        }
        .overlay(alignment: .top) {
            VStack(spacing: 8) {
                HStack {
                    Text(block.style.rawValue.capitalized).fontWeight(.bold)
                    Spacer()
                    Text("\(block.target) fps").foregroundStyle(.cyan)
                }
                ProgressView(value: Double(block.number - 1), total: Double(recorder.count))
                HStack {
                    Text(block.reverse ? "Reverse pass" : "Forward pass")
                    Spacer()
                    Text("Block \(block.number) of \(recorder.count)")
                }
                .foregroundStyle(.secondary)
                .font(.footnote)
            }
            .monospacedDigit()
            .padding(14)
            .background(Playground.backdrop.opacity(0.9), in: RoundedRectangle(cornerRadius: 16))
            .frame(maxWidth: 500)
            .padding(.horizontal, 14)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("benchProgress")
        }
        .overlay(alignment: .bottom) {
            Button("Cancel run", systemImage: "stop.fill") { recorder.stop("Run cancelled.") }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .accessibilityIdentifier("benchCancel")
                .padding(.bottom, 10)
        }
        .task(id: block.id) {
            do { try await Task.sleep(for: .seconds(20)) } catch { return }
            if recorder.current?.id == block.id {
                recorder.stop("Frame timing stalled. Check Metal availability and try again.")
            }
        }
    }

    @ViewBuilder private func results(_ report: BenchReport, width: CGFloat) -> some View {
        Text("Bench results").font(.system(.title, design: .rounded, weight: .bold))
        VStack(alignment: .leading, spacing: 6) {
            Text("\(report.frameCount) measured frames across six styles.")
                .accessibilityIdentifier("benchSummary")
            Label(report.device, systemImage: "cpu").font(.subheadline).foregroundStyle(.secondary)
            let conditions = report.conditions
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: conditions.warning ? "exclamationmark.triangle.fill" : "thermometer.medium")
                    .accessibilityHidden(true)
                Text(conditions.summary).accessibilityIdentifier("benchConditions")
            }
            .font(.footnote)
            .foregroundStyle(conditions.warning ? Color.orange : Color.secondary)
        }
        HStack {
            Button("Export CSV", systemImage: "square.and.arrow.up") {
                exportError = nil
                exporting = true
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("benchExport")
            Button("New run") { recorder.result = nil }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("benchReset")
        }
        .buttonBorderShape(.capsule)
        if let exportError { Text(exportError).foregroundStyle(.orange) }
        VStack(alignment: .leading, spacing: 6) {
            Text(report.timingNote)
            Text("GPU times in milliseconds. Each row combines both passes. Missing timings appear as a dash.")
        }
            .font(.footnote)
            .foregroundStyle(.secondary)
        ForEach(report.targets, id: \.self) { target in
            let blocks = report.blocks.filter { $0.target == target }
            Text("\(target) fps requested").font(.headline)
            ScrollView(.horizontal) {
                Grid(alignment: .trailing, horizontalSpacing: 16, verticalSpacing: 14) {
                    GridRow {
                        Text("Style").gridColumnAlignment(.leading)
                        Text("FPS")
                        Text("Median")
                        Text("P95")
                        Text("Max")
                    }
                    .foregroundStyle(.secondary)
                    ForEach(FluidStyle.allCases, id: \.self) { style in
                        let samples = blocks.filter { $0.style == style }
                        let times = samples.flatMap(\.frames).compactMap(\.gpuDuration).sorted()
                        GridRow {
                            Text(style.rawValue.capitalized)
                            Text(BenchReport.rate(samples)).foregroundStyle(.cyan)
                            Text(BenchReport.percentile(0.5, in: times))
                            Text(BenchReport.percentile(0.95, in: times))
                            Text(BenchReport.percentile(1, in: times))
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .fixedSize()
                .font(.subheadline.monospacedDigit())
                .padding(.horizontal, 12)
                .padding(.vertical, 16)
                .frame(minWidth: width)
                .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

private struct BenchBlock {
    let id = UUID()
    let number: Int
    let target: Int
    let style: FluidStyle
    let reverse: Bool
    var warmup: Int
    var frames: [FluidFrameMetrics] = []
    var thermalState = ProcessInfo.ThermalState.nominal
    var lowPower = false
}

@MainActor @Observable
private final class BenchRecorder {
    // Only block boundaries should invalidate the screen. Never publish an
    // array of frame samples back to SwiftUI on each Metal callback.
    @ObservationIgnored private var plan: [BenchBlock] = []
    private var index: Int?
    var current: BenchBlock? { index.map { plan[$0] } }
    var count: Int { plan.count }
    var result: BenchReport?
    private(set) var notice: String?

    func start(_ targets: [Int]) {
        guard index == nil else { return }
        notice = nil
        plan = []
        for rate in targets {
            for reverse in [false, true] {
                let order = reverse ? Array(FluidStyle.allCases.reversed()) : FluidStyle.allCases
                for (i, style) in order.enumerated() {
                    plan.append(BenchBlock(number: plan.count + 1, target: rate, style: style,
                                           reverse: reverse, warmup: i == 0 ? 60 : 20))
                }
            }
        }
        WakeIdleTimer.begin()
        index = 0
    }

    func receive(_ frame: FluidFrameMetrics, for id: UUID) {
        // Old drawables may present after advancing or cancelling a block.
        guard let i = index, plan[i].id == id, frame.style == plan[i].style,
              frame.framesPerSecond == plan[i].target,
              frame.elementCount == 1, frame.timestamp.isFinite else { return }
        if plan[i].warmup > 0 {
            plan[i].warmup -= 1
            return
        }
        if plan[i].frames.isEmpty {
            plan[i].thermalState = ProcessInfo.processInfo.thermalState
            plan[i].lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        plan[i].frames.append(frame)
        guard plan[i].frames.count == 60 else { return }
        if i + 1 < plan.count {
            index = i + 1
        } else {
            result = BenchReport(blocks: plan)
            stop()
        }
    }

    func stop(_ message: String? = nil) {
        guard index != nil else { return }
        index = nil
        notice = message
        plan = []
        WakeIdleTimer.end()
    }
}

private struct BenchReport: Transferable {
    let blocks: [BenchBlock]
    private let gpuName = MTLCreateSystemDefaultDevice()?.name ?? "Unknown GPU"
    private let system = ProcessInfo.processInfo.operatingSystemVersion
    #if targetEnvironment(simulator)
    private let platform = "Simulator"
    #else
    private let platform = "Device"
    #endif
    #if DEBUG
    private let build = "Debug"
    #else
    private let build = "Release"
    #endif
    var device: String { "\(gpuName) · \(platform) · \(build)" }
    var targets: [Int] { Set(blocks.map(\.target)).sorted() }
    var frameCount: Int { blocks.reduce(0) { $0 + $1.frames.count } }

    // Conditions belong to the captured run, even if the device has cooled
    // or Low Power Mode has changed by the time the report is viewed.
    var conditions: (summary: String, warning: Bool) {
        let states = Set(blocks.map(\.thermalState))
        let names = states.sorted { $0.rawValue < $1.rawValue }.map { state in
            switch state {
            case .nominal: "nominal"
            case .fair: "fair"
            case .serious: "serious"
            case .critical: "critical"
            @unknown default: "unknown"
            }
        }
        let thermal = names.count > 1 ? "varied (\(names.joined(separator: ", ")))" : "was \(names.first ?? "unknown")"
        let enabled = blocks.filter(\.lowPower).count
        let power = enabled == 0 ? "off" : "on in \(enabled) of \(blocks.count) samples"
        let warning = enabled > 0 || states.contains { $0 != .nominal }
        let summary = "Sampled once per block. Thermal state \(thermal). Low Power Mode was \(power)."
        return (warning ? summary + " These conditions may affect timings." : summary, warning)
    }

    var timingNote: String {
        if blocks.allSatisfy({ $0.frames.allSatisfy(\.isPresented) }) {
            return "FPS uses actual drawable presentation times."
        }
        if blocks.allSatisfy({ $0.frames.allSatisfy { !$0.isPresented } }) {
            return "FPS uses submission times. Display timing was unavailable."
        }
        return "FPS uses one timing source per row. Rows with mixed timing are omitted from FPS. See the CSV for details."
    }

    static func rate(_ blocks: [BenchBlock]) -> String {
        guard let clock = blocks.first?.frames.first?.isPresented else { return "—" }
        var intervals = 0
        var elapsed = 0.0
        for block in blocks {
            guard let first = block.frames.first, let last = block.frames.last,
                  last.timestamp > first.timestamp,
                  block.frames.allSatisfy({ $0.isPresented == clock }) else { return "—" }
            intervals += block.frames.count - 1
            elapsed += last.timestamp - first.timestamp
        }
        return elapsed > 0 ? String(format: "%.1f", Double(intervals) / elapsed) : "—"
    }

    static func percentile(_ p: Double, in times: [Double]) -> String {
        guard !times.isEmpty else { return "—" }
        let rank = Double(times.count - 1) * p
        let lower = Int(rank)
        let value = times[lower] + (times[Int(ceil(rank))] - times[lower]) * (rank - Double(lower))
        return String(format: "%.2f", value * 1_000)
    }

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .commaSeparatedText) { report in
            Data(report.csv.utf8)
        }
    }

    private var csv: String {
        var text = "style,requested_fps,pass,block,frame,gpu_ms,clock,ms_since_block_start,thermal_state,low_power,drawable_width,drawable_height,grid_width,grid_height,platform,build,os_version,gpu\n"
        let version = "\(system.majorVersion).\(system.minorVersion).\(system.patchVersion)"
        let gpuName = gpuName.replacingOccurrences(of: "\"", with: "\"\"")
        let deviceColumns = "\(platform),\(build),\(version),\"\(gpuName)\""
        for block in blocks {
            guard let first = block.frames.first else { continue }
            for (index, frame) in block.frames.enumerated() {
                let gpu = frame.gpuDuration.map { String($0 * 1_000) } ?? ""
                let clock = frame.isPresented ? "presentation" : "submission"
                let elapsed = (frame.timestamp - first.timestamp) * 1_000
                let pass = block.reverse ? "reverse" : "forward"
                text += "\(block.style.rawValue),\(block.target),\(pass),\(block.number),\(index + 1),\(gpu),\(clock),\(elapsed),"
                text += "\(block.thermalState.rawValue),\(block.lowPower),\(frame.drawableWidth),\(frame.drawableHeight),"
                text += "\(frame.gridWidth),\(frame.gridHeight),\(deviceColumns)\n"
            }
        }
        return text
    }
}
