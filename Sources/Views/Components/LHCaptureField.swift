import SwiftUI

// MARK: - LHCaptureField and LHLevelMeter (standard §1.7a, Log time v2 "Beam")
//
// Promoted from the approved design sandbox (design/log-time-v2 @ 34ba73de, LogV2Components).
//
//   LHCaptureField  the "What did you do?" input: `LHField`'s multi-line metrics (inner radius 12,
//                   padding 16 / 14, placeholder `textTertiary`, focus 1.5pt `action`) at `.title3`,
//                   min 104. On the tinted page it is a white surface (`backgroundSecondary`, a
//                   hairline in dark). The mic sits inside the field: a filled 44pt `action` circle
//                   that grows with Dynamic Type; while listening it is `stop.fill`, the field takes the
//                   `action` stroke, and the level meter and "Listening" sit at its foot.
//   LHLevelMeter    five 3pt capsules, heights bound to the microphone level (a state change, so it
//                   stops the moment the level does); a still glyph under Reduce Motion.
//
// The sheet owns the focus (it takes it on open, gives it up on Done), so the field takes an
// external `FocusState` binding. Strings are passed in by the caller (its own catalog table).

struct LHLevelMeter: View {
    var level: Double
    var tint: Color
    private let weights: [Double] = [0.45, 0.8, 1.0, 0.7, 0.5]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 22

    var body: some View {
        let clamped = min(max(level, 0), 1)
        HStack(alignment: .center, spacing: 3) {
            ForEach(weights.indices, id: \.self) { i in
                Capsule()
                    .fill(tint)
                    .frame(width: 3, height: reduceMotion ? height * weights[i] * 0.6
                                                          : max(4, height * weights[i] * (0.25 + 0.75 * clamped)))
            }
        }
        .frame(height: height)
        .animation(reduceMotion ? nil : AppAnimation.feedback, value: clamped)
        .accessibilityHidden(true)
    }
}

struct LHCaptureField: View {
    struct Labels {
        var field: String
        var listening: String
        var mic: String
        var stop: String
        var micOffHint: String
    }

    let placeholder: String
    @Binding var text: String
    var isListening = false
    var level: Double = 0
    /// The microphone is off in Settings: the mic draws in the disabled ink (no opacity dim, §1.13)
    /// and stays tappable so the sheet can explain.
    var micDenied = false
    var labels: Labels
    var identifier = "log.note"
    var micIdentifier = "log.mic"
    var focus: FocusState<Bool>.Binding
    var onSubmit: () -> Void
    var onMic: () -> Void

    static let minHeight: CGFloat = 104

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The filled mic grows with the text so the glyph stays inside its circle at AX sizes.
    @ScaledMetric(relativeTo: .body) private var micSide: CGFloat = 44
    private var colors: AdaptiveColors { AdaptiveColors(colorScheme: colorScheme) }
    private var lit: Bool { focus.wrappedValue || isListening }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TextField(text: $text, prompt: Text(placeholder).foregroundStyle(colors.textTertiary), axis: .vertical) {
                Text(labels.field)
            }
            .font(.title3)
            .foregroundStyle(colors.textPrimary)
            .tint(colors.action)
            .focused(focus)
            .lineLimit(typeSize.isAccessibilitySize ? 2...12 : 2...6)
            .submitLabel(.next)
            .onChange(of: text) { _, value in
                // Return on the keyboard finishes the note (the field is multi-line for wrapping only).
                guard value.contains("\n") else { return }
                text = value.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
                onSubmit()
            }
            .accessibilityLabel(labels.field)
            .accessibilityIdentifier(identifier)
            Spacer(minLength: 8)
            HStack(alignment: .center, spacing: 10) {
                if isListening {
                    LHLevelMeter(level: level, tint: colors.action)
                    Text(labels.listening).lhWholeWordAtAX(labels.listening)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(colors.action)
                        .accessibilityIdentifier("log.listening")
                }
                Spacer(minLength: 0)
                micButton
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .padding(.top, 14)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, minHeight: Self.minHeight, alignment: .topLeading)
        .background(colors.backgroundSecondary, in: RoundedRectangle(cornerRadius: LHMetrics.innerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: LHMetrics.innerRadius, style: .continuous)
                .strokeBorder(lit ? colors.action : (colorScheme == .dark ? colors.border : .clear),
                              lineWidth: lit ? 1.5 : LHMetrics.hairline)
        )
        .animation(AppAnimation.quick, value: lit)
        .contentShape(Rectangle())
        .onTapGesture { focus.wrappedValue = true }
    }

    private var side: CGFloat { max(LHMetrics.minTap, micSide) }

    private var micButton: some View {
        Button(action: onMic) {
            Image(systemName: isListening ? "stop.fill" : "mic.fill")
                .font(.body.weight(.semibold))
                .foregroundStyle(micDenied ? colors.textTertiary : colors.onAction)
                .frame(width: side, height: side)
                .background(micDenied ? colors.backgroundTertiary : colors.action, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(LHButton.press)
        .accessibilityLabel(isListening ? labels.stop : labels.mic)
        .accessibilityHint(micDenied ? labels.micOffHint : "")
        .accessibilityIdentifier(micIdentifier)
    }
}
