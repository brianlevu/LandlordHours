import SwiftUI

// MARK: - LHSegmented (standard §1.8) and LHStepper (§1.9)
//
// Segmented: one struct replaces BPSegmentedPicker, LogWhoPicker and the confirm sheet's picker.
// Capsule track `backgroundTertiary`, height 36, 2–3 segments (more → `LHRow.Value`), labels
// `.subheadline.semibold`; the selected thumb is filled `action` with `onAction` ink (8.5:1 light,
// 9.1:1 dark against the track: non-text contrast >= 3:1); every segment's laid-out frame is >= 44pt
// tall (the 32pt pill plus `tapPad` each side, the track drawn 4pt inside it), so its hit area and its
// accessibility frame are the same real 44pt box (no negative padding, nothing outside the parent); motion `segmentSlide` (0.25 spring, labels crossfade
// 0.15; crossfade only under Reduce Motion); `.selection` haptic; min segment width 64.
//
// Stepper: one struct replaces LogHoursStepper and the confirm sheet's stepper. Two `LHButton.icon`
// (`minus`, `plus`) flank the value in `.title2.rounded.semibold` tabular, value column 100pt (fits
// "12h 30m" ≈ 94). Step 15m; long-press repeats every 0.12 s after 0.4 s; `.selection` per step;
// min 0, max 24h.

struct LHSegmented<Value: Hashable>: View {
    struct Option: Identifiable {
        let value: Value
        let label: String
        var id: Value { value }
        init(_ value: Value, _ label: String) {
            self.value = value
            self.label = label
        }
    }

    let options: [Option]
    /// Nil: no segment is selected yet (a choice the user must make, e.g. who did a spouse item when
    /// spouse hours are off). No thumb is drawn until they pick.
    @Binding var selection: Value?
    var accessibilityLabel: String? = nil

    @Namespace private var thumb
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private var colors: AdaptiveColors { AdaptiveColors(colorScheme: colorScheme) }

    static var height: CGFloat { 36 }
    static var minSegmentWidth: CGFloat { 64 }
    /// Room above and below each segment's 32pt pill, so the segment is 44pt tall to touch.
    static var tapPad: CGFloat { max(0, (LHMetrics.minTap - pillHeight) / 2) }
    /// The visible pill (the selected thumb): the 36pt track less 2pt each side.
    static var pillHeight: CGFloat { height - 4 }

    init(_ options: [Option], selection: Binding<Value>, accessibilityLabel: String? = nil) {
        self.init(options, optionalSelection: Binding(get: { selection.wrappedValue },
                                                      set: { if let value = $0 { selection.wrappedValue = value } }),
                  accessibilityLabel: accessibilityLabel)
    }

    /// A picker that may start with nothing selected.
    init(_ options: [Option], optionalSelection: Binding<Value?>, accessibilityLabel: String? = nil) {
        precondition((2...3).contains(options.count), "LHSegmented takes 2–3 segments; use LHRow.Value for more")
        self.options = options
        self._selection = optionalSelection
        self.accessibilityLabel = accessibilityLabel
    }

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            stacked
        } else {
            pill
        }
    }

    /// At accessibility sizes the capsule cannot hold the labels whole (they truncated to "Au…"), so the
    /// choice becomes option rows in one grouped container, each at least 44pt tall, with a trailing
    /// checkmark on the selected row (§1.24's option rows). Same selection, same traits, same labels.
    private var stacked: some View {
        VStack(spacing: 0) {
            ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                let selected = option.value == selection
                Button {
                    guard !selected else { return }
                    withAnimation(reduceMotion ? AppAnimation.quick : AppAnimation.standard) { selection = option.value }
                } label: {
                    HStack(spacing: 12) {
                        Text(option.label)
                            .font(.body)
                            .foregroundStyle(colors.textPrimary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if selected {
                            Image(systemName: "checkmark")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(colors.action)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .frame(minHeight: LHMetrics.minTap)
                    // Full bleed, like a selected cell in Settings: a plain rectangle edge to edge (the
                    // `ShapeStyle` background drew a rounded inset chip inside a List row on iOS 27).
                    .background { Rectangle().fill(selected ? colors.primarySurface : Color.clear) }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
                // A hairline next to the selected row would cut a notch into its tint: hide it, as a list
                // hides the separators around a highlighted cell.
                if index < options.count - 1 {
                    LHDivider(leadingInset: 16)
                        .opacity(selected || options[index + 1].value == selection ? 0 : 1)
                }
            }
        }
        .background(colors.backgroundTertiary, in: RoundedRectangle(cornerRadius: LHMetrics.innerRadius, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: LHMetrics.innerRadius, style: .continuous))
        .sensoryFeedback(.selection, trigger: selection)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(accessibilityLabel ?? "")
    }

    private var pill: some View {
        HStack(spacing: 0) {
            ForEach(options) { option in
                let selected = option.value == selection
                Button {
                    guard !selected else { return }
                    withAnimation(reduceMotion ? AppAnimation.quick : AppAnimation.segmentSlide) { selection = option.value }
                } label: {
                    Text(option.label)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(selected ? colors.onAction : colors.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .padding(.horizontal, 10)
                        .frame(maxWidth: .infinity, minHeight: Self.pillHeight)
                        .frame(minWidth: Self.minSegmentWidth)
                        .background {
                            if selected {
                                Capsule()
                                    .fill(colors.action)
                                    .matchedGeometryEffect(id: "thumb", in: thumb)
                            }
                        }
                        // The segment is laid out 44pt tall: the pill plus `tapPad` above and below.
                        .padding(.vertical, Self.tapPad)
                        .contentShape(Rectangle())
                        .animation(AppAnimation.quick, value: selected)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 2)
        // The track is 2pt outside the pill (36 for a 32pt pill), inside the 44pt row.
        .background {
            Capsule().fill(colors.backgroundTertiary).padding(.vertical, Self.tapPad - 2)
        }
        .sensoryFeedback(.selection, trigger: selection)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(accessibilityLabel ?? "")
    }
}

// MARK: - LHStepper

struct LHStepper: View {
    @Binding var hours: Double
    var step: Double = 0.25
    var range: ClosedRange<Double> = 0...24
    var label: String

    @State private var repeatTask: Task<Void, Never>?
    @State private var repeated = false
    @Environment(\.colorScheme) private var colorScheme
    @ScaledMetric(relativeTo: .title2) private var valueColumn: CGFloat = 100
    private var colors: AdaptiveColors { AdaptiveColors(colorScheme: colorScheme) }

    static let repeatDelay: Double = 0.4
    static let repeatInterval: Double = 0.12

    init(hours: Binding<Double>, step: Double = 0.25, range: ClosedRange<Double> = 0...24, label: String) {
        self._hours = hours
        self.step = step
        self.range = range
        self.label = label
    }

    /// The next value one step up or down, snapped to the step and clamped to the range.
    static func stepped(_ value: Double, by delta: Double, step: Double, range: ClosedRange<Double>) -> Double {
        guard step > 0 else { return min(max(value, range.lowerBound), range.upperBound) }
        let snapped = ((value + delta) / step).rounded() * step
        return min(max(snapped, range.lowerBound), range.upperBound)
    }

    private func apply(_ direction: Double) {
        hours = Self.stepped(hours, by: direction * step, step: step, range: range)
    }

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // At AX sizes the scaled value column and the two 44+ buttons no longer fit one row of a
        // phone: the value goes above the buttons.
        if typeSize.isAccessibilitySize {
            VStack(spacing: 8) {
                valueText
                HStack(spacing: 24) { lessButton; moreButton }
            }
            .modifier(StepperAccessibility(stepper: self))
        } else {
            HStack(spacing: 12) { lessButton; valueText.frame(width: valueColumn); moreButton }
                .modifier(StepperAccessibility(stepper: self))
        }
    }

    private var lessButton: some View {
        stepButton("minus", direction: -1, enabled: hours > range.lowerBound,
                   label: String(localized: "stepper.less", defaultValue: "Less", table: "Foundations"))
    }

    private var moreButton: some View {
        stepButton("plus", direction: 1, enabled: hours < range.upperBound,
                   label: String(localized: "stepper.more", defaultValue: "More", table: "Foundations"))
    }

    private var valueText: some View {
            Text(LHFormat.hours(hours))
                .font(.title2.weight(.semibold))
                .fontDesign(.rounded)
                .monospacedDigit()
                .foregroundStyle(colors.textPrimary)
                .contentTransition(.numericText(value: hours))
                .animation(AppAnimation.standard, value: hours)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
    }

    fileprivate func applyStep(_ direction: Double) { apply(direction) }

    private func stepButton(_ symbol: String, direction: Double, enabled: Bool, label: String) -> some View {
        Button {
            // A long press that already repeated does not add one more step on release.
            if repeated { repeated = false } else { apply(direction) }
        } label: {
            Image(systemName: symbol)
        }
        .buttonStyle(LHButton.icon)
        .disabled(!enabled)
        .accessibilityLabel(label)
        .onLongPressGesture(minimumDuration: Self.repeatDelay, maximumDistance: 20, perform: {}) { pressing in
            repeatTask?.cancel()
            guard pressing else { return }
            repeatTask = Task { @MainActor in
                try? await Task.sleep(for: .seconds(Self.repeatDelay))
                while !Task.isCancelled {
                    repeated = true
                    apply(direction)
                    try? await Task.sleep(for: .seconds(Self.repeatInterval))
                }
            }
        }
    }
}

private struct StepperAccessibility: ViewModifier {
    let stepper: LHStepper
    func body(content: Content) -> some View {
        content
            .sensoryFeedback(.selection, trigger: stepper.hours)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(stepper.label)
            .accessibilityValue(LHFormat.spokenHours(stepper.hours))
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: stepper.applyStep(1)
                case .decrement: stepper.applyStep(-1)
                @unknown default: break
                }
            }
    }
}
