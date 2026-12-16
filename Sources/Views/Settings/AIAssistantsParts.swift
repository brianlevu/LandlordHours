import SwiftUI

// MARK: - Settings › AI assistants: the parts (redesign 2026-12-16)
//
// The owner picked two anchors: "hero + headline" for signed out (Claude, How We Feel, Todoist) and
// "logo rows with status" for signed in (Mesh, Notion, Craft; Amie for the connected look). This
// file holds the pieces the page is built from: the assistant list, the logo tile, the row, the
// connect sheet (steps and the link live only there) and the connected detail.
//
// Logos: no assistant trademark is in the repo, so every tile is a neutral monogram until the owner
// supplies the real marks. A brand logo is never drawn in code.

/// One assistant the page offers. The name is a brand name, so it is never translated.
struct AssistantKind: Identifiable, Hashable {
    let id: String
    let name: String
    /// Lower-cased words that tie a server connection's label to this assistant.
    let matches: [String]
    /// Two letters for the placeholder tile, so Claude and ChatGPT never share a "C".
    var monogram: String { String(name.prefix(2)) }

    static let claude = AssistantKind(id: "claude", name: "Claude", matches: ["claude", "anthropic"])
    static let chatGPT = AssistantKind(id: "chatgpt", name: "ChatGPT", matches: ["chatgpt", "openai"])
    static let grok = AssistantKind(id: "grok", name: "Grok", matches: ["grok", "xai"])
    static let muse = AssistantKind(id: "muse", name: "Muse", matches: ["muse"])

    /// The rows in page order.
    static let all: [AssistantKind] = [.claude, .chatGPT, .grok, .muse]

    /// A connection whose label names no known assistant still gets a row, under its own label.
    static func other(_ label: String) -> AssistantKind {
        AssistantKind(id: "other." + label.lowercased(), name: label, matches: [label.lowercased()])
    }

    func owns(_ connection: ConnectConnection) -> Bool {
        let label = connection.label.lowercased()
        return matches.contains { label.contains($0) }
    }

    /// The three steps in that assistant's own words.
    var steps: [String] {
        let last = CC.t("assistants.step.signIn", "Sign in as you do here.")
        switch id {
        case "claude":
            return [CC.t("assistants.step.claude.1", "In Claude, open Settings › Connectors."),
                    CC.t("assistants.step.addPaste", "Add a custom connector. Paste the link."), last]
        case "chatgpt":
            return [CC.t("assistants.step.chatgpt.1", "On chatgpt.com, open Settings › Apps."),
                    CC.t("assistants.step.chatgpt.2", "Create an app. Paste the link."), last]
        case "grok":
            return [CC.t("assistants.step.grok.1", "In Grok, open Settings › Connectors."),
                    CC.t("assistants.step.addPaste", "Add a custom connector. Paste the link."), last]
        case "muse":
            return [CC.t("assistants.step.muse.1", "In Muse, open its tools."),
                    CC.t("assistants.step.addPaste", "Add a custom connector. Paste the link."), last]
        default:
            return [CC.t("assistants.step.other.1", "In your assistant, open its settings."),
                    CC.t("assistants.step.addPaste", "Add a custom connector. Paste the link."), last]
        }
    }
}

/// A row of the signed-in list: an assistant, and its connection if there is one.
struct AssistantEntry: Identifiable {
    let kind: AssistantKind
    let connection: ConnectConnection?
    var id: String { kind.id }

    /// The four assistants in order, each with its connection, then any connection none of them owns.
    static func entries(for connections: [ConnectConnection]) -> [AssistantEntry] {
        var rows = AssistantKind.all.map { kind in
            AssistantEntry(kind: kind, connection: connections.first { kind.owns($0) })
        }
        for connection in connections where !AssistantKind.all.contains(where: { $0.owns(connection) }) {
            rows.append(AssistantEntry(kind: .other(connection.label), connection: connection))
        }
        return rows
    }
}

// MARK: - Logo tile

/// The assistant's mark. Until the owner supplies the trademark files, a neutral monogram on the
/// inner surface: 36 in rows (radius 12), 56 in a sheet header (radius 16).
struct AssistantLogoTile: View {
    let name: String
    var large = false

    @Environment(\.colorScheme) private var colorScheme
    @ScaledMetric(relativeTo: .body) private var rowSide: CGFloat = 36
    private var colors: AdaptiveColors { AdaptiveColors(colorScheme: colorScheme) }
    private var side: CGFloat { large ? 56 : rowSide }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: large ? LHMetrics.tileRadius : LHMetrics.innerRadius, style: .continuous)
        Text(verbatim: String(name.prefix(2)))
            .font(large ? .title3.weight(.semibold) : .subheadline.weight(.semibold))
            .fontDesign(.rounded)
            .foregroundStyle(colors.textPrimary)
            .frame(width: side, height: side)
            .background(colors.backgroundTertiary, in: shape)
            .overlay(shape.strokeBorder(colors.border, lineWidth: LHMetrics.hairline))
            .accessibilityHidden(true)
    }
}

/// The sign-in provider's glyph in the same 36 tile: Apple's symbol, or Google's own "G".
struct ProviderTile: View {
    let provider: ConnectProvider?

    @Environment(\.colorScheme) private var colorScheme
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 36
    private var colors: AdaptiveColors { AdaptiveColors(colorScheme: colorScheme) }

    var body: some View {
        Group {
            if provider == .google {
                Image("google_g").resizable().scaledToFit().frame(width: side * 0.5, height: side * 0.5)
            } else {
                Image(systemName: "apple.logo").font(.body).foregroundStyle(colors.textPrimary)
            }
        }
        .frame(width: side, height: side)
        .background(colors.backgroundTertiary, in: RoundedRectangle(cornerRadius: LHMetrics.innerRadius, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// The compact account row: the provider's tile and the email. The email wraps at its break points
/// (never cut short), so a long relay address stays whole at every text size.
struct AccountRow: View {
    let provider: ConnectProvider?
    let line: String

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize
    private var colors: AdaptiveColors { AdaptiveColors(colorScheme: colorScheme) }

    var body: some View {
        // At AX the tile is left out so the email has the full row width and the card stays under a
        // fifth of the screen (D6); VoiceOver still names the provider.
        HStack(spacing: 12) {
            if !typeSize.isAccessibilitySize { ProviderTile(provider: provider) }
            Text(verbatim: line)
                .font(.body)
                .foregroundStyle(colors.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(LHRow.insets)
        .frame(minHeight: LHMetrics.rowMinHeight)
        .accessibilityElement(children: .ignore)
    }
}

// MARK: - Row

/// One assistant in the list: logo tile, name, and either "Connected · used 2h ago" in the positive
/// tint (Amie) or a trailing "Connect" capsule (Notion, Craft). The whole row is the one target; the
/// capsule is a label, not a second button (standard: no button inside a row).
struct AssistantRow: View {
    enum Status: Equatable {
        case connected(lastUsed: Date?)
        case notConnected
        case checking
    }

    let name: String
    let status: Status
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize
    private var colors: AdaptiveColors { AdaptiveColors(colorScheme: colorScheme) }
    private var ax: Bool { typeSize.isAccessibilitySize }

    var body: some View {
        Button(action: action) {
            // At AX the tile sits above the name, so "Connected" never breaks inside the word.
            let layout = ax ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
            layout {
                AssistantLogoTile(name: name)
                VStack(alignment: .leading, spacing: ax ? 6 : 2) {
                    Text(verbatim: name)
                        .font(.body)
                        .foregroundStyle(colors.textPrimary)
                    if case .connected(let date) = status {
                        Text(Self.connectedLine(date))
                            .font(.subheadline)
                            .foregroundStyle(colors.positive)
                            .lineLimit(ax ? nil : 1)
                    }
                    // At AX the capsule drops under the name so the name keeps the width.
                    if ax, status == .notConnected { capsule }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !ax {
                    switch status {
                    case .connected: LHChevron()
                    case .notConnected: capsule
                    case .checking: ProgressView().accessibilityHidden(true)
                    }
                }
            }
            .padding(LHRow.insets)
            .frame(minHeight: LHMetrics.rowTargetHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(LHButton.press)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: name))
        .accessibilityValue(accessibilityValue)
        .accessibilityAddTraits(.isButton)
    }

    private var capsule: some View {
        Text(CC.t("assistants.connect.cta", "Connect"))
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(colors.action)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(colors.actionSurface, in: Capsule())
    }

    private var accessibilityValue: String {
        switch status {
        case .connected(let date): return Self.connectedLine(date)
        case .notConnected: return CC.t("assistants.status.notConnected", "Not connected")
        case .checking: return CC.t("assistants.connected.loading", "Checking…")
        }
    }

    /// "Connected · used 2h ago", or "Connected · not used yet".
    static func connectedLine(_ lastUsed: Date?, now: Date = .now) -> String {
        guard let lastUsed else { return CC.t("assistants.status.unused", "Connected · not used yet") }
        return CC.f("assistants.status.used", "Connected · used %@", ago(lastUsed, now: now))
    }

    /// "2h ago", "3d ago": the abbreviated relative style, so the status stays on one line.
    static func ago(_ date: Date, now: Date = .now) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        formatter.dateTimeStyle = .numeric
        return formatter.localizedString(for: min(date, now), relativeTo: now)
    }
}

// MARK: - Connect sheet

/// A not-connected assistant: its three steps and the Copy link button. The long link appears only
/// here, never on the main page.
struct AssistantConnectSheet: View {
    let kind: AssistantKind
    let link: String

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false
    @ScaledMetric(relativeTo: .body) private var numberSide: CGFloat = 36
    private var colors: AdaptiveColors { AdaptiveColors(colorScheme: colorScheme) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: LHMetrics.sectionGap) {
                LHRowGroup {
                    ForEach(Array(kind.steps.enumerated()), id: \.offset) { index, step in
                        if index > 0 { LHDivider(leadingInset: LHRow.browseDividerInset) }
                        HStack(alignment: typeSize.isAccessibilitySize ? .top : .center, spacing: 12) {
                            Text(verbatim: "\(index + 1)")
                                .font(.body.weight(.semibold))
                                .fontDesign(.rounded)
                                .monospacedDigit()
                                .foregroundStyle(colors.action)
                                .frame(width: numberSide, height: numberSide)
                                .background(colors.actionSurface, in: Circle())
                                .accessibilityHidden(true)
                            Text(step)
                                .font(.body)
                                .foregroundStyle(colors.textPrimary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(LHRow.insets)
                        .frame(minHeight: LHMetrics.rowTargetHeight)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("assistants.sheet.step.\(index)")
                    }
                }

                // The link as its own row. It breaks only after "-", "." and "/", never with an added
                // hyphen, so it reads exactly as it must be typed. Copy link sends the plain string.
                LHRowGroup {
                    HStack(alignment: typeSize.isAccessibilitySize ? .top : .center, spacing: 12) {
                        LHRowGlyph(systemImage: "link", tint: .neutral)
                        Text(verbatim: AIAssistantsView.breakableLink(link, anywhere: typeSize.isAccessibilitySize))
                            .font(.footnote.monospaced())
                            .foregroundStyle(colors.textSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(LHRow.insets)
                    .frame(minHeight: LHMetrics.rowTargetHeight)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: link))
                    .accessibilityIdentifier("assistants.link")
                }
            }
            .padding(.horizontal, LHMetrics.gutter)
            .padding(.bottom, 16)
        }
        .scrollBounceBehavior(.basedOnSize)
        .lhSheetScreen(CC.f("assistants.connect.title", "Connect %@", kind.name), style: .detail,
                       leading: AnyView(AssistantLogoTile(name: kind.name, large: true)),
                       onClose: { dismiss() }, background: colors.background)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button {
                UIPasteboard.general.string = link
                Analytics.assistantLinkCopied()
                copied = true
                UIAccessibility.post(notification: .announcement, argument: CC.t("assistants.how.copied", "Link copied"))
                Task { try? await Task.sleep(for: .seconds(2)); copied = false }
            } label: {
                Label(copied ? CC.t("assistants.how.copied", "Link copied") : CC.t("assistants.how.copy", "Copy link"),
                      systemImage: copied ? "checkmark" : "doc.on.doc")
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(LHButton.primary)
            .padding(.horizontal, LHMetrics.gutter)
            .padding(.vertical, 8)
            .background(colors.background)
            .accessibilityIdentifier("assistants.copyLink")
        }
        .background(colors.background.ignoresSafeArea())
        // Tall enough for the steps, the link and the button at the default size; full height at AX.
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.fraction(0.62), .large])
        .presentationDragIndicator(.visible)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("assistants.sheet")
    }
}

// MARK: - Connected detail

/// A connected assistant: when it was connected and last used, and Disconnect.
struct AssistantDetailView: View {
    let connectionID: String
    @ObservedObject var account: ConnectAccountStore = .shared

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDisconnect = false
    private var colors: AdaptiveColors { AdaptiveColors(colorScheme: colorScheme) }
    private var connection: ConnectConnection? { account.connections.first { $0.id == connectionID } }

    var body: some View {
        let name = connection?.label ?? ""
        ScrollView {
            VStack(alignment: .leading, spacing: LHMetrics.sectionGap) {
                if let connection {
                    LHRowGroup {
                        DetailRow(label: CC.t("assistants.detail.status", "Status")) {
                            Label(CC.t("assistants.detail.connected", "Connected"), systemImage: "checkmark.circle.fill")
                                .foregroundStyle(colors.positive)
                        }
                        LHDivider(leadingInset: LHRow.insets.leading)
                        DetailRow(label: CC.t("assistants.detail.lastUsed", "Last used")) {
                            Text(connection.lastUsedAt.map { $0.formatted(.relative(presentation: .named)) }
                                 ?? CC.t("assistants.lastUsed.never", "Not used yet"))
                                .foregroundStyle(colors.textSecondary)
                        }
                        .accessibilityIdentifier("assistants.detail.lastUsed")
                        LHDivider(leadingInset: LHRow.insets.leading)
                        DetailRow(label: CC.t("assistants.detail.since", "Connected on")) {
                            Text(connection.connectedAt.formatted(.dateTime.month(.abbreviated).day().year()))
                                .foregroundStyle(colors.textSecondary)
                        }
                    }
                    LHRowGroup {
                        LHRow.Browse(title: CC.t("assistants.disconnect.confirm", "Disconnect"), systemImage: "xmark",
                                     tint: .destructive, showsChevron: false) { confirmDisconnect = true }
                            .accessibilityIdentifier("assistants.detail.disconnect")
                    }
                }
            }
            .padding(.horizontal, LHMetrics.gutter)
            .padding(.bottom, 24)
            .frame(maxWidth: LHMetrics.readingColumn)
            .frame(maxWidth: .infinity)
        }
        .background(colors.background)
        .lhDetailScreen(name, back: LHBackAction(label: CC.t("assistants.title", "AI assistants"),
                                                 identifier: "assistants.detail.back") { dismiss() })
        .hidesAppTabBar()
        .confirmationDialog(CC.f("assistants.disconnect.title", "Disconnect %@?", name), isPresented: $confirmDisconnect,
                            titleVisibility: .visible) {
            Button(CC.t("assistants.disconnect.confirm", "Disconnect"), role: .destructive) {
                guard let connection else { return }
                Task { if await account.disconnect(connection) { dismiss() } }
            }
            Button(CC.t("common.cancel", "Cancel"), role: .cancel) {}
        } message: {
            Text(CC.f("assistants.disconnect.message", "%@ can no longer send activities. Anything it sent that you haven’t confirmed is removed.", name))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("assistants.detail")
    }
}

/// A label and its value inside a row group (the value trails; at AX it drops under the label).
private struct DetailRow<Value: View>: View {
    let label: String
    @ViewBuilder var value: Value

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize
    private var colors: AdaptiveColors { AdaptiveColors(colorScheme: colorScheme) }

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                                                  : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Text(label)
                .foregroundStyle(colors.textPrimary)
            if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
            value
        }
        .font(.body)
        .padding(LHRow.insets)
        .frame(maxWidth: .infinity, minHeight: LHMetrics.rowMinHeight, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
