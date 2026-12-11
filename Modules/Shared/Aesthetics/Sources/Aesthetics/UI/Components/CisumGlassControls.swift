import SwiftUI

// cisum's switch, slider and segmented control. iOS 26 and later: the system controls, untouched.
// iOS 17-18 with LiquidGlassKit: its glass switch and slider, and a segmented control whose
// selection is a LiquidGlassKit surface. Everywhere else: the plain SwiftUI control.

#if CISUM_LIQUIDGLASSKIT && os(iOS)
import UIKit
import LiquidGlassKit

/// The glass switch as a SwiftUI toggle style. Apply once, high up: `.cisumGlassControls()`.
struct CisumGlassToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack {
            configuration.label
            Spacer(minLength: 12)
            SwitchRepresentable(isOn: configuration.$isOn)
        }
    }

    /// Joins `CisumGlassActivity` so its thumb redraws at the shared rate.
    private final class Control: LiquidGlassSwitch {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let window { CisumGlassActivity.shared.register(self, in: window) }
        }
    }

    private struct SwitchRepresentable: UIViewRepresentable {
        @Binding var isOn: Bool
        @Environment(\.isEnabled) private var isEnabled

        func makeCoordinator() -> Coordinator { Coordinator(self) }

        func makeUIView(context: Context) -> LiquidGlassSwitch {
            let control = Control()
            control.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .valueChanged)
            control.setContentHuggingPriority(.required, for: .horizontal)
            control.setContentCompressionResistancePriority(.required, for: .horizontal)
            return control
        }

        func updateUIView(_ control: LiquidGlassSwitch, context: Context) {
            context.coordinator.parent = self
            control.isEnabled = isEnabled
            if control.isOn != isOn { control.setOn(isOn, animated: true) }
            CisumGlassActivity.throttle(control)
        }

        func sizeThatFits(_ proposal: ProposedViewSize, uiView control: LiquidGlassSwitch, context: Context) -> CGSize? {
            control.intrinsicContentSize
        }

        final class Coordinator: NSObject {
            var parent: SwitchRepresentable
            init(_ parent: SwitchRepresentable) { self.parent = parent }
            @objc func changed(_ control: LiquidGlassSwitch) { parent.isOn = control.isOn }
        }
    }
}
#endif

public extension View {
    /// Glass switches for every `Toggle` below this view, before iOS 26. Later systems keep their own.
    @ViewBuilder
    func cisumGlassControls() -> some View {
        #if CISUM_LIQUIDGLASSKIT && os(iOS)
        if #available(iOS 26, *) { self } else if CisumGlassPolicy.ownGlass { self } else { toggleStyle(CisumGlassToggleStyle()) }
        #else
        self
        #endif
    }
}

/// `Slider`, with a glass thumb before iOS 26 when LiquidGlassKit is in.
public struct CisumSlider<V: BinaryFloatingPoint>: View where V.Stride: BinaryFloatingPoint {
    private let value: Binding<V>
    private let bounds: ClosedRange<V>
    private let step: V?
    private let leading: AnyView?
    private let trailing: AnyView?

    public init(value: Binding<V>, in bounds: ClosedRange<V>, step: V? = nil) {
        self.value = value
        self.bounds = bounds
        self.step = step
        leading = nil
        trailing = nil
    }

    /// Same shape as `Slider(value:in:step:label:minimumValueLabel:maximumValueLabel:)`.
    public init<L: View, Min: View, Max: View>(
        value: Binding<V>, in bounds: ClosedRange<V>, step: V? = nil,
        @ViewBuilder label: () -> L,
        @ViewBuilder minimumValueLabel: () -> Min,
        @ViewBuilder maximumValueLabel: () -> Max
    ) {
        self.value = value
        self.bounds = bounds
        self.step = step
        leading = AnyView(minimumValueLabel())
        trailing = AnyView(maximumValueLabel())
    }

    public var body: some View {
        if leading != nil || trailing != nil {
            HStack(spacing: 8) {
                leading
                control
                trailing
            }
        } else {
            control
        }
    }

    @ViewBuilder private var control: some View {
        #if CISUM_LIQUIDGLASSKIT && os(iOS)
        if #available(iOS 26, *) { system } else if CisumGlassPolicy.ownGlass { system } else {
            GlassSlider(value: value, bounds: bounds, step: step)
        }
        #else
        system
        #endif
    }

    @ViewBuilder private var system: some View {
        if let step { Slider(value: value, in: bounds, step: V.Stride(step)) } else { Slider(value: value, in: bounds) }
    }

    #if CISUM_LIQUIDGLASSKIT && os(iOS)
    private final class Control: LiquidGlassSlider {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let window { CisumGlassActivity.shared.register(self, in: window) }
        }
    }

    private struct GlassSlider: UIViewRepresentable {
        let value: Binding<V>
        let bounds: ClosedRange<V>
        let step: V?
        @Environment(\.isEnabled) private var isEnabled

        func makeCoordinator() -> Coordinator { Coordinator(self) }

        func makeUIView(context: Context) -> LiquidGlassSlider {
            let control = Control()
            control.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .valueChanged)
            return control
        }

        func updateUIView(_ control: LiquidGlassSlider, context: Context) {
            context.coordinator.parent = self
            control.isEnabled = isEnabled
            control.minimumValue = Float(bounds.lowerBound)
            control.maximumValue = Float(bounds.upperBound)
            let wanted = Float(value.wrappedValue)
            if abs(control.value - wanted) > .ulpOfOne { control.value = wanted }
            CisumGlassActivity.throttle(control)
        }

        func sizeThatFits(_ proposal: ProposedViewSize, uiView control: LiquidGlassSlider, context: Context) -> CGSize? {
            control.sizeThatFits(CGSize(width: proposal.width ?? 200, height: proposal.height ?? 0))
        }

        final class Coordinator: NSObject {
            var parent: GlassSlider
            init(_ parent: GlassSlider) { self.parent = parent }

            @objc func changed(_ control: LiquidGlassSlider) {
                var next = V(control.value)
                if let step = parent.step, step > 0 {
                    let origin = parent.bounds.lowerBound
                    next = origin + ((next - origin) / step).rounded() * step
                }
                next = min(max(next, parent.bounds.lowerBound), parent.bounds.upperBound)
                if next != parent.value.wrappedValue { parent.value.wrappedValue = next }
            }
        }
    }
    #endif
}

/// A segmented control whose selection is a glass capsule. Before iOS 26 with LiquidGlassKit that
/// capsule is LiquidGlassKit; otherwise it is `CisumGlassSurface` (the system's on iOS 26).
public struct CisumGlassSegmented<Value: Hashable>: View {
    private let options: [Value]
    private let title: (Value) -> String
    @Binding private var selection: Value
    @Namespace private var namespace

    public init(selection: Binding<Value>, options: [Value], title: @escaping (Value) -> String) {
        _selection = selection
        self.options = options
        self.title = title
    }

    public var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { option in
                Button {
                    withAnimation(.snappy) { selection = option }
                } label: {
                    Text(title(option))
                        .font(.subheadline.weight(selection == option ? .semibold : .regular))
                        .foregroundStyle(selection == option ? Color.white : Color.white.opacity(0.7))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .background {
                            if selection == option {
                                selectionBackground
                                    .matchedGeometryEffect(id: "selection", in: namespace)
                            }
                        }
                        .contentShape(Capsule(style: .continuous))
                }
                .buttonStyle(.cisumPlain)
                .accessibilityAddTraits(selection == option ? .isSelected : [])
            }
        }
        .padding(3)
        .background { track }
    }

    #if os(macOS)
    // The track is the shell's glass; glass can't sample glass, so the selection is a light fill on it.
    private var track: some View { MacGlassSurface(in: Capsule(style: .continuous)) }
    private var selectionBackground: some View { Capsule(style: .continuous).fill(Color.white.opacity(0.16)) }
    #else
    private var track: some View { Capsule(style: .continuous).fill(Color.white.opacity(0.08)) }
    private var selectionBackground: some View { CisumGlassSurface(in: Capsule(style: .continuous)) }
    #endif
}
