import SwiftUI

/// Keep controls below the field in portrait and beside it in compact height.
struct TactileFrame<Stage: View, Controls: View>: View {
    @Environment(\.showcaseCinematic) private var cinematic
    @ViewBuilder var stage: (CGSize) -> Stage
    @ViewBuilder var controls: () -> Controls

    var body: some View {
        GeometryReader { proxy in
            let side = proxy.size.width >= 530 && proxy.size.height < 460
            let layout = side
                ? AnyLayout(HStackLayout(spacing: 0))
                : AnyLayout(VStackLayout(spacing: 0))
            layout {
                GeometryReader { field in
                    stage(field.size)
                        .frame(width: field.size.width, height: field.size.height)
                }
                .clipped()
                if !cinematic {
                    controls()
                        .font(.subheadline.weight(.medium))
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .dynamicTypeSize(...DynamicTypeSize.xLarge)
                        .padding(.horizontal, side ? 10 : 20)
                        .padding(.vertical, side ? 2 : 12)
                        .frame(maxWidth: side ? min(316, proxy.size.width * 0.46) : 560)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .padding(.top, cinematic ? 0 : 54)
    }
}

struct TactileSlider: View {
    let name: String
    let value: String
    @Binding var selection: Double
    let range: ClosedRange<Double>
    let step: Double

    var body: some View {
        HStack(spacing: 12) {
            Text(name)
                .frame(width: 76, alignment: .leading)
                .lineLimit(1)
                .minimumScaleFactor(0.72)
                .accessibilityHidden(true)
            Slider(value: $selection, in: range, step: step)
                .accessibilityLabel(name)
                .accessibilityValue(value)
            Text(value)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 54, alignment: .trailing)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .accessibilityHidden(true)
        }
    }
}
