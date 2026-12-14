import SwiftUI

// MARK: - LHMicButton (standard §1.7a)
//
// The one microphone button: a filled `action` circle (44pt, grows with Dynamic Type so the glyph stays
// inside it at AX sizes), `mic.fill` → `stop.fill` while listening, and `textTertiary` ink on the
// `backgroundTertiary` circle when the microphone is off in Settings (no opacity dim, §1.13; it stays
// tappable so the caller can explain). While listening, the caller sets `LHLevelMeter` and
// "Listening" beside it. Used by `LHCaptureField` (Log time's entry) and `LogNoteCard` (review,
// recovery, first run).

struct LHMicButton: View {
    var isListening: Bool
    /// The microphone is off in Settings.
    var denied: Bool
    var micLabel: String
    var stopLabel: String
    var deniedHint: String
    var identifier = "log.mic"
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @ScaledMetric(relativeTo: .body) private var scaledSide: CGFloat = 44
    private var colors: AdaptiveColors { AdaptiveColors(colorScheme: colorScheme) }
    private var side: CGFloat { max(LHMetrics.minTap, scaledSide) }

    var body: some View {
        Button(action: action) {
            Image(systemName: isListening ? "stop.fill" : "mic.fill")
                .font(.body.weight(.semibold))
                .foregroundStyle(denied ? colors.textTertiary : colors.onAction)
                .frame(width: side, height: side)
                .background(denied ? colors.backgroundTertiary : colors.action, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(LHButton.press)
        .accessibilityLabel(isListening ? stopLabel : micLabel)
        .accessibilityHint(denied ? deniedHint : "")
        .accessibilityIdentifier(identifier)
    }
}
