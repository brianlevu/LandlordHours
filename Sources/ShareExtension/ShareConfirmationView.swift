import SwiftUI

// MARK: - Share confirmation (design standard tokens only; light and dark)
//
// One card at content height (not a full-screen page): it sits at the bottom of a clear view, so
// the sheet is as tall as the card. An SF Symbol, one line saying what happened, one line saying what is
// next, the shared words (verbatim, untrusted), and one capsule "Done". Gutter 20, card padding
// 16, card radius 20, inner radius 12. Colours are `BrandHex` tokens resolved per appearance.

private enum ShareInk {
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
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 12) {
                content
                Button(action: onDone) {
                    Text(ShareCopy.done)
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .foregroundStyle(ShareInk.onAction)
                        .background(ShareInk.action, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(state.phase == .reading)
                .padding(.top, 4)
                .accessibilityIdentifier("share.done")
            }
            .padding(16)
            .background(ShareInk.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(ShareInk.border, lineWidth: 1))
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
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
            header(symbol: "exclamationmark.circle", tint: ShareInk.caution, title: ShareCopy.failedTitle, body: ShareCopy.failedBody)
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
