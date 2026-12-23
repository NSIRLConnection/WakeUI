import SwiftUI
import WakeUI

/// A fictional shop. The form accepts only two short sample codes, keeps
/// them in memory and never puts the user's entries into a preview or export.
struct CheckoutScene: View {
    private enum Phase { case ready, processing, receipt }
    private enum Field { case card, code }

    @Environment(\.showcaseCinematic) private var cinematic
    @Environment(\.showcasePaused) private var paused
    @Environment(\.showcaseExporting) private var exporting
    @Environment(\.dynamicTypeSize) private var textSize
    @FocusState private var focus: Field?
    @AccessibilityFocusState private var announceReceipt: Bool
    @State private var card = ""
    @State private var code = ""
    @State private var gift = false
    @State private var invalid: Field?
    @State private var cardErrors = 0
    @State private var codeErrors = 0
    @State private var completions = 0
    @State private var order = Phase.ready
    @State private var preview = Phase.ready

    private let palette = FluidPalette([0.19,0.26,0.70], [0.10,0.75,1.00],
                                       [0.44,0.96,0.78], [0.11,0.22,0.63])
    private let accent = Color(red: 0.57, green: 1, blue: 0.86)
    private var phase: Phase { cinematic && !exporting ? preview : order }
    private var total: String { gift ? "$28.00" : "$24.00" }

    var body: some View {
        GeometryReader { geo in
            let compact = geo.size.height < 525 && !textSize.isAccessibilitySize
            // A number pad shortens a portrait window too. Keep both fields
            // together below the print until two full columns fit.
            let wide = compact && geo.size.width >= 540
            let top: CGFloat = cinematic ? 12 : 56
            FluidContainer(configuration: .init(palette: palette, speed: 92, turbulence: 0.36,
                                               direction: .up, framesPerSecond: 30,
                                               respectsReduceMotion: false, style: .silk),
                           isPaused: paused) {
                DailyShade(top: 0.8, bottom: 0.7)
                ScrollView(showsIndicators: false) {
                    VStack(spacing: compact ? 10 : 18) {
                        if !compact { masthead }
                        if phase == .receipt {
                            receipt(compact: compact)
                                .transition(.fluidReveal)
                        } else {
                            form(compact: compact, wide: wide)
                                .disabled(phase == .processing)
                                .transition(.opacity)
                        }
                        payButton
                        Text("Sample checkout • No payment is collected")
                            .font(.footnote.weight(.medium))
                            .multilineTextAlignment(.center)
                            .shadow(color: .black, radius: 3)
                    }
                    .padding(.vertical, compact ? 6 : 22)
                    .frame(maxWidth: compact ? 580 : 420, minHeight: max(0, geo.size.height - top - 12))
                    .padding(.horizontal, 22)
                    .frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.interactively)
                .padding(.top, top)
                .allowsHitTesting(!cinematic)
            }
        }
        .onChange(of: cinematic) {
            focus = nil
            preview = .ready
        }
        .task(id: order == .processing && !cinematic) {
            guard order == .processing && !cinematic else { return }
            do { try await Task.sleep(for: .seconds(1.25)) } catch { return }
            guard !Task.isCancelled else { return }
            complete(previewing: false)
        }
        .task(id: cinematic && !paused && !exporting) {
            guard cinematic && !paused && !exporting else { return }
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(0.55))
                    guard !Task.isCancelled else { return }
                    preview = .processing
                    try await Task.sleep(for: .seconds(0.85))
                    guard !Task.isCancelled else { return }
                    complete(previewing: true)
                    try await Task.sleep(for: .seconds(3.1))
                    guard !Task.isCancelled else { return }
                    preview = .ready
                } catch { return }
            }
        }
    }

    private var masthead: some View {
        Label("Tidepool Press", systemImage: "water.waves")
            .font(.system(.title2, design: .serif, weight: .semibold))
            .multilineTextAlignment(.center)
            .shadow(color: .black, radius: 5)
            .accessibilityAddTraits(.isHeader)
    }

    private func form(compact: Bool, wide: Bool) -> some View {
        let layout = wide ? AnyLayout(HStackLayout(spacing: 22)) : AnyLayout(VStackLayout(spacing: compact ? 8 : 16))
        return layout {
            VStack(spacing: 14) {
                item(compact: compact)
                Toggle(isOn: $gift) {
                    Text("Gift wrap (+$4)")
                        .font(.subheadline.weight(.medium))
                }
                .tint(.teal)
                .accessibilityIdentifier("checkoutGift")
            }
            if !compact { Divider().overlay(.white.opacity(0.16)) }
            VStack(alignment: .leading, spacing: 8) {
                Text("Demo card").font(.headline)
                let fields = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8))
                                                         : AnyLayout(HStackLayout(spacing: 10))
                fields {
                    entry(.card, label: "Last 4 digits", value: $card, limit: 4)
                        .fluidPulse(.repel, trigger: cardErrors, strength: 2.5, radius: 74)
                    entry(.code, label: "Code", value: $code, limit: 3)
                        .fluidPulse(.repel, trigger: codeErrors, strength: 2.5, radius: 74)
                }
                if let invalid, !cinematic {
                    Label(invalid == .card ? "Enter 4242 for this sample." : "Enter 123 for this sample.",
                          systemImage: "exclamationmark.circle")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color(red: 1, green: 0.73, blue: 0.64))
                        .accessibilityIdentifier("checkoutError")
                }
                if !cinematic {
                    Button {
                        card = "4242"
                        code = "123"
                        invalid = nil
                        focus = nil
                    } label: {
                        Label("Use 4242 and 123", systemImage: "creditcard.fill")
                            .font(.subheadline.weight(.semibold))
                            .frame(minHeight: 40)
                    }
                    .buttonStyle(.plain).foregroundStyle(accent)
                    .accessibilityLabel("Use sample card 4242 and code 123")
                    .accessibilityIdentifier("checkoutSample")
                }
            }
        }
        .padding(compact ? 12 : 20)
        .background(.black.opacity(0.73), in: RoundedRectangle(cornerRadius: 26))
        .overlay(RoundedRectangle(cornerRadius: 26).strokeBorder(.white.opacity(0.25)))
    }

    private func item(compact: Bool) -> some View {
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                                                 : AnyLayout(HStackLayout(spacing: 14))
        return layout {
            TidalPrint()
                .frame(width: compact ? 52 : 78, height: compact ? 66 : 100)
                .padding(5).background(.white)
                .fluidObstacle(.roundedRectangle(cornerRadius: 0))
                .rotationEffect(.degrees(-5))
                .shadow(color: .black.opacity(0.42), radius: 6, y: 5)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text("Tidal Study № 7")
                    .font(.system(.title3, design: .serif, weight: .semibold))
                Text("Art print · 8 × 10 in").font(.subheadline)
                Text("$24.00").font(.headline.monospacedDigit())
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
    }

    private func entry(_ field: Field, label: String, value: Binding<String>, limit: Int) -> some View {
        let sample = field == .card ? "4242" : "123"
        return VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.subheadline)
            TextField(label, text: cinematic ? .constant(sample) : value, prompt: Text(sample))
                .keyboardType(.numberPad)
                .font(.body.monospacedDigit().weight(.medium))
                .focused($focus, equals: field)
                .tint(accent)
                .padding(.horizontal, 12)
                .frame(minHeight: 46)
                .background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(invalid == field && !cinematic ? .orange :
                                    (focus == field ? accent : .white.opacity(0.26))))
                .onChange(of: value.wrappedValue) {
                    let digits = value.wrappedValue.filter(\.isNumber).prefix(limit)
                    value.wrappedValue = String(digits)
                    if invalid == field { invalid = nil }
                }
                .accessibilityLabel(label)
                .accessibilityIdentifier(field == .card ? "checkoutCard" : "checkoutCode")
        }
    }

    private var payButton: some View {
        Button {
            focus = nil
            if order == .receipt {
                order = .ready
                card = ""
                code = ""
                gift = false
            } else if card != "4242" {
                invalid = .card
                cardErrors += 1
                AccessibilityNotification.Announcement("Enter 4242 for this sample.").post()
            } else if code != "123" {
                invalid = .code
                codeErrors += 1
                AccessibilityNotification.Announcement("Enter 123 for this sample.").post()
            } else {
                invalid = nil
                order = .processing
            }
        } label: {
            Group {
                switch phase {
                case .ready: Text("Pay \(total)")
                case .processing: Label("Processing…", systemImage: "hourglass")
                case .receipt: Text("Start again")
                }
            }
            .font(.headline)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 12).padding(.vertical, 14)
            .frame(maxWidth: .infinity, minHeight: 52)
            .foregroundStyle(.black)
            .background(accent, in: RoundedRectangle(cornerRadius: 17))
        }
        .buttonStyle(.plain)
        .disabled(phase == .processing)
        .accessibilityIdentifier("checkoutPay")
        .fluidAttractor(strength: phase == .processing ? 3.5 : 0)
        .fluidPulse(.vortex, trigger: completions, strength: 3.4, radius: 125)
    }

    private func complete(previewing: Bool) {
        completions += 1
        withAnimation(paused ? nil : .easeInOut(duration: 0.72)) {
            if previewing { preview = .receipt }
            else { order = .receipt }
        }
    }

    private func receipt(compact: Bool) -> some View {
        VStack(spacing: compact ? 8 : 20) {
            if !compact { Image(systemName: "checkmark.seal.fill").font(.system(size: 46)) }
            Text("Order complete")
                .font(.system(.title, design: .serif, weight: .semibold))
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("checkoutReceipt")
                .accessibilityFocused($announceReceipt)
                .onAppear { if !cinematic { announceReceipt = true } }
            Divider()
            item(compact: compact)
            if gift { LabeledContent("Gift wrap", value: "$4.00") }
            Divider()
            LabeledContent("Sample total", value: total)
                .font(.headline.monospacedDigit())
        }
        .padding(compact ? 12 : 26)
        .foregroundStyle(Color(red: 0.02, green: 0.16, blue: 0.24))
        .background(Color(red: 0.97, green: 0.96, blue: 0.91), in: RoundedRectangle(cornerRadius: 22))
        .environment(\.colorScheme, .light)
    }
}

/// A little screen print with stacked waves, drawn at the size of the card.
private struct TidalPrint: View {
    var body: some View {
        Canvas { ctx, size in
            ctx.scaleBy(x: size.width / 80, y: size.height / 100)
            ctx.fill(Path(CGRect(x: 0, y: 0, width: 80, height: 100)), with: .color(.orange.opacity(0.34)))
            ctx.fill(Path(ellipseIn: CGRect(x: 29, y: 12, width: 40, height: 40)),
                     with: .color(Color(red: 0.96, green: 0.29, blue: 0.19)))
            let colors: [Color] = [.cyan, .teal, .blue, .indigo, Color(red: 0.05, green: 0.16, blue: 0.30)]
            for (i, color) in colors.enumerated() {
                let y = CGFloat(i) * 12 + 38
                var wave = Path()
                wave.move(to: CGPoint(x: 0, y: y))
                wave.addCurve(to: CGPoint(x: 80, y: y + 5), control1: CGPoint(x: 34, y: y - 19),
                              control2: CGPoint(x: 51, y: y + 23))
                wave.addLine(to: CGPoint(x: 80, y: 100))
                wave.addLine(to: CGPoint(x: 0, y: 100))
                wave.closeSubpath()
                ctx.fill(wave, with: .color(color))
            }
        }
    }
}
