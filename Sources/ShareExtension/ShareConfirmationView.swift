import SwiftUI

// MARK: - Share confirmation (design standard tokens only; light and dark)
//
// A full-height page on the canvas token (iOS gives a share extension a full-height sheet): one card
// at the top with an SF Symbol, one line saying what happened, one line saying what is next and the
// shared words (verbatim, untrusted); the one capsule "Done" pinned at the foot. Gutter 20, card
// padding 16, card radius 20, inner radius 12. Colours are `BrandHex` tokens resolved per appearance.

private enum ShareInk {
    static let canvas = Color.brandDynamic(light: BrandHex.canvas, dark: BrandHex.darkCanvas)
    static let destructive = Color.brandDynamic(light: BrandHex.destructive, dark: BrandHex.darkDestructive)
    static let border = Color.brandDynamic(light: BrandHex.border, dark: BrandHex.darkBorder)
    static let card = Color.brandDynamic(light: BrandHex.card, dark: BrandHex.darkCard)
    static let inner = Color.brandDynamic(light: BrandHex.tertiary, dark: BrandHex.darkTertiary)
    static let textPrimary = Color.brandDynamic(light: BrandHex.textPrimary, dark: BrandHex.darkTextPrimary)
    static let textSecondary = Color.brandDynamic(light: BrandHex.textSecondary, dark: BrandHex.darkTextSecondary)
    static let action = Color.brandDynamic(light: BrandHex.brand, dark: BrandHex.darkAction)
    static let onAction = Color.brandDynamic(light: BrandHex.card, dark: BrandHex.darkOnAction)
    static let informational = Color.brandDynamic(light: BrandHex.informational, dark: BrandHex.darkInformational)
    static let caution = Color.brandDynamic(light: BrandHex.caution, dark: BrandHex.darkCaution)
}

struct ShareConfirmationView: View {
    @ObservedObject var state: ShareState
    var onDone: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                content
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ShareInk.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(ShareInk.border, lineWidth: 1))
            .padding(.top, 24)
            Spacer(minLength: 24)
            Button(action: onDone) {
                Text(ShareCopy.done)
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .foregroundStyle(ShareInk.onAction)
                    .background(ShareInk.action, in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(state.phase == .reading)
            .accessibilityIdentifier("share.done")
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(ShareInk.canvas.ignoresSafeArea())
    }

    @ViewBuilder private var content: some View {
        switch state.phase {
        case .reading:
            ProgressView()
                .frame(maxWidth: .infinity, minHeight: 64)
                .accessibilityLabel(Text(ShareCopy.reading))
        case .sent(let text):
            header(symbol: "tray.and.arrow.down.fill", tint: ShareInk.informational, title: ShareCopy.sentTitle, body: ShareCopy.sentBody)
            Text(verbatim: text)
                .font(.subheadline)
                .foregroundStyle(ShareInk.textPrimary)
                .lineLimit(4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(ShareInk.inner, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityIdentifier("share.text")
        case .nothingToSend:
            header(symbol: "text.badge.xmark", tint: ShareInk.caution, title: ShareCopy.emptyTitle, body: ShareCopy.emptyBody)
        case .failed:
            header(symbol: "exclamationmark.circle", tint: ShareInk.destructive, title: ShareCopy.failedTitle, body: ShareCopy.failedBody)
        }
    }

    private func header(symbol: String, tint: Color, title: String, body: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(ShareInk.textPrimary)
                Text(body)
                    .font(.subheadline)
                    .foregroundStyle(ShareInk.textSecondary)
            }
            // Both lines wrap in full at every size (r4): in this HStack the body was measured one line
            // short at XXL ("…confirm it in…", 271.7x23pt) and the card's text sat off-centre.
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("share.message")
    }
}

enum ShareCopy {
    static var reading: String { String(localized: "share.reading", defaultValue: "Reading what you shared", table: "Share") }
    static var sentTitle: String { String(localized: "share.sent.title", defaultValue: "Sent to your Inbox", table: "Share") }
    static var sentBody: String { String(localized: "share.sent.body", defaultValue: "It counts after you confirm it in Dormer.", table: "Share") }
    static var emptyTitle: String { String(localized: "share.empty.title", defaultValue: "Nothing to send", table: "Share") }
    static var emptyBody: String { String(localized: "share.empty.body", defaultValue: "Share some text, like a note about rental work.", table: "Share") }
    static var failedTitle: String { String(localized: "share.failed.title", defaultValue: "Couldn’t send this", table: "Share") }
    static var failedBody: String { String(localized: "share.failed.body", defaultValue: "Open Dormer, then try again.", table: "Share") }
    static var done: String { String(localized: "share.done", defaultValue: "Done", table: "Share") }
}
