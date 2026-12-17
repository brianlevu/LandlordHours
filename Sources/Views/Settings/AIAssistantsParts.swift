import SwiftUI

// MARK: - Settings › AI assistants: the parts (redesign 2026-12-16)
//
// The owner picked two anchors: "hero + headline" for signed out (Claude, How We Feel, Todoist) and
// "logo rows with status" for signed in (Mesh, Notion, Craft; Amie for the connected look). This
// file holds the pieces the page is built from: the assistant list, the logo tile, the row, the
// connect sheet (steps and the link live only there) and the connected detail.
//
// Logos (owner decision 2026-12-16): each assistant shows its company's official mark, the
// unmodified file from its own press kit, brand page or product site, in `Assets.xcassets/AssistantLogos`
// (sources and rules: docs/design/third-party-marks.md). A connection no listed assistant owns keeps
// Dormer's drafting tile with its initials. A brand logo is never drawn, recoloured or cropped in code.

/// One assistant the page offers. The name is a brand name, so it is never translated.
struct AssistantKind: Identifiable, Hashable {
    let id: String
    let name: String
    /// Lower-cased words that tie a server connection's label to this assistant.
    let matches: [String]
    /// A monogram tile's ink (a connection no listed assistant owns): the assistant ramp
    /// (AppColors.assistantInk*), each step chosen away from the companies' own colours.
    enum Ink: Hashable, CaseIterable { case deep, steel, sky }

    var tint: Ink {
        Ink.allCases[abs(id.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }) % Ink.allCases.count]
    }

    /// The company's official mark, when the app carries one.
    struct Logo: Hashable {
        /// How the file meets the tile.
        enum Plate: Hashable {
            /// The file is a full-bleed icon with its own background (Claude's square icon); the tile
            /// only rounds its corners.
            case own
            /// A one-colour mark with its clear space built in (the OpenAI Blossom): black file on
            /// white in light, white file on black in dark (`AppColors.assistantLogoPlate`).
            case mono
            /// A close-cropped square file (Grok's grokbot, chosen by the owner 2026-12-16) drawn inset
            /// on a black plate (`AppColors.assistantLogoInkPlate`) with its own rounded corners, so the
            /// clip never cuts the picture and its straight edges sit inside the plate. See `inset`.
            case ink
        }
        /// The image set in `Assets.xcassets`, e.g. "AssistantLogos/claude".
        let asset: String
        let plate: Plate
        /// An edge (`AppColors.assistantLogoEdge`) where the plate meets a card of nearly its own
        /// colour: the Blossom's white and black plates, Grok's black plate on the dark card.
        let edged: Bool
        /// How much the file is enlarged inside the tile (1 = the whole file). The Blossom file carries
        /// more space than OpenAI's published clear-space box (mark = 65% of the box; 49% of the file),
        /// so it is drawn at 1.3: the mark is 64% of the tile, optically level with Claude's spark (72%, open
        /// rays) and Grok's inset square, and the box
        /// (98% of the tile) still holds nothing but the plate.
        var markScale: CGFloat = 1

        /// An `.ink` file's side as a share of the tile: 0.78 leaves 11% of the tile as black margin on
        /// every side (4pt in a 36 row tile, 6pt in the 56 sheet tile), so no part of the file is clipped.
        static let inset: CGFloat = 0.78
    }

    /// How the assistant reaches Dormer.
    enum Method: Hashable {
        /// An MCP connector: the sheet's steps end in pasting the link, and Copy link sends it.
        case link
        /// A personal key made on the Dormer web account page (Muse, spec 5.6): the sheet's button
        /// opens that page. The server's connections list does not report keys yet, so this row
        /// shows only its Connect state.
        case accountKey
    }

    var method: Method { id == "muse" ? .accountKey : .link }

    var logo: Logo? {
        switch id {
        case "claude": return Logo(asset: "AssistantLogos/claude", plate: .own, edged: false)
        case "chatgpt": return Logo(asset: "AssistantLogos/chatgpt", plate: .mono, edged: true, markScale: 1.3)
        case "grok": return Logo(asset: "AssistantLogos/grok", plate: .ink, edged: true)
        // Muse (parked) ships no file: its art stays in AgentScratch, so it falls back to the monogram.
        default: return nil
        }
    }

    static let claude = AssistantKind(id: "claude", name: "Claude", matches: ["claude", "anthropic"])
    static let chatGPT = AssistantKind(id: "chatgpt", name: "ChatGPT", matches: ["chatgpt", "openai"])
    static let grok = AssistantKind(id: "grok", name: "Grok", matches: ["grok", "xai"])
    /// Parked: built 2026-12-16, then left out of `all` ("Drop Muse for now", Brian, 2026-12-16).
    static let muse = AssistantKind(id: "muse", name: "Muse", matches: ["muse"])

    /// The rows in page order. Muse is parked (above) until every account can make a personal key and
    /// the server reports key connections; adding `.muse` here brings its row and sheet back.
    static let all: [AssistantKind] = [.claude, .chatGPT, .grok]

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
            return [CC.t("assistants.step.muse.1", "Open your Dormer account page."),
                    CC.t("assistants.step.muse.2", "Sign in. Make a personal key."),
                    CC.t("assistants.step.muse.3", "Paste the key into Muse.")]
        default:
            return [CC.t("assistants.step.other.1", "In your assistant, open its settings."),
                    CC.t("assistants.step.addPaste", "Add a custom connector. Paste the link."), last]
        }
    }
}

/// A row of the signed-in list: an assistant with no connection (the "Connect" row), or one of its
/// connections. Every connection gets its own row, so each one can be opened and disconnected.
struct AssistantEntry: Identifiable, Equatable {
    let kind: AssistantKind
    let connection: ConnectConnection?
    /// The row's name: the assistant's name for its first connection; a later one shows its own
    /// label ("Claude Code") when that tells it apart, else "Claude · 2".
    let title: String
    /// 1 for the assistant's first row, 2 for its second connection, and so on.
    let ordinal: Int

    /// The connection's own id, so two connections never share a row identity.
    var id: String { connection?.id ?? "kind." + kind.id }
    var accessibilityID: String { ordinal > 1 ? "assistants.row.\(kind.id).\(ordinal)" : "assistants.row.\(kind.id)" }

    /// The listed assistants in order (one "Connect" row each when unconnected, else one row per
    /// connection), then connections none of them owns, grouped by label.
    static func entries(for connections: [ConnectConnection]) -> [AssistantEntry] {
        var rows: [AssistantEntry] = []
        var claimed: Set<String> = []
        for kind in AssistantKind.all {
            // Each connection is claimed once, by the first kind that owns it, so a label naming two
            // assistants never yields two rows with one id.
            let owned = connections.filter { kind.owns($0) && !claimed.contains($0.id) }
            claimed.formUnion(owned.map(\.id))
            if owned.isEmpty {
                rows.append(AssistantEntry(kind: kind, connection: nil, title: kind.name, ordinal: 1))
            } else {
                rows += group(kind, owned)
            }
        }
        var others: [(kind: AssistantKind, connections: [ConnectConnection])] = []
        for connection in connections where !claimed.contains(connection.id) {
            let key = connection.label.lowercased()
            if let index = others.firstIndex(where: { $0.kind.matches == [key] }) {
                others[index].connections.append(connection)
            } else {
                others.append((AssistantKind.other(connection.label), [connection]))
            }
        }
        for other in others { rows += group(other.kind, other.connections) }
        return rows
    }

    private static func group(_ kind: AssistantKind, _ owned: [ConnectConnection]) -> [AssistantEntry] {
        var used: Set<String> = [kind.name.lowercased()]
        return owned.enumerated().map { index, connection in
            let label = connection.label.trimmingCharacters(in: .whitespacesAndNewlines)
            let title: String
            if index == 0 {
                title = kind.name
            } else if !label.isEmpty, !used.contains(label.lowercased()) {
                title = label
            } else {
                title = "\(kind.name) · \(index + 1)"
            }
            used.insert(title.lowercased())
            return AssistantEntry(kind: kind, connection: connection, title: title, ordinal: index + 1)
        }
    }
}

// MARK: - Logo tile

/// An assistant's tile: 36 in rows (radius 12), 56 in a sheet header and 48 in the detail row (radius 16);
/// the two large tiles grow with Dynamic Type up to 80pt (`largeCap`).
/// With an official mark it is the company's file in a rounded tile, as Raycast, Zapier and Notion
/// list integrations: Claude's square icon with its corners rounded, the Blossom on its white or black
/// plate with the file's built-in clear space kept whole, or Grok's square inset on a black plate.
/// Never tinted, stretched or shadowed. Without one it is Dormer's drafting tile: the assistant ink,
/// a hairline frame inset inside it, and two capitals in SF Pro bold condensed. No drop shadow on
/// either: on the white card it reads as a smudge and breaks the card edge the density check measures.
struct AssistantLogoTile: View {
    let kind: AssistantKind
    var large = false
    /// A large tile (detail row, sheet header) that grows with Dynamic Type, so the text beside it
    /// never dwarfs it at AX.
    var scalesWithText = false
    /// The connect sheet's header tile (56 at default size) rather than the detail row's (48).
    var sheet = false

    @Environment(\.colorScheme) private var colorScheme
    @ScaledMetric(relativeTo: .body) private var rowSide: CGFloat = 36
    /// The detail identity row's tile: 48, so the row (48 + 9 above and below = 66pt) stays a value
    /// row of the group (44-68pt, gate rubric D4) with the tile well clear of the card's top edge.
    @ScaledMetric(relativeTo: .title) private var detailSide: CGFloat = 48
    /// The connect sheet's header tile.
    @ScaledMetric(relativeTo: .title) private var sheetSide: CGFloat = 56
    private var colors: AdaptiveColors { AdaptiveColors(colorScheme: colorScheme) }

    /// The largest a large tile grows: 80pt is 240px at 3x, the Grok file's own size, so no file is
    /// ever drawn past its pixels.
    static let largeCap: CGFloat = 80

    /// The tile's side for a given place and scaled metrics (a function so the cap is testable).
    static func side(large: Bool, sheet: Bool, scalesWithText: Bool,
                     row: CGFloat, detail: CGFloat, sheetHeader: CGFloat) -> CGFloat {
        guard large else { return row }
        guard scalesWithText else { return 56 }
        return min(sheet ? sheetHeader : detail, largeCap)
    }

    private var side: CGFloat {
        Self.side(large: large, sheet: sheet, scalesWithText: scalesWithText,
                  row: rowSide, detail: detailSide, sheetHeader: sheetSide)
    }

    /// Two capitals, so Claude and ChatGPT never share a "C": "CL", "CH", "GR". Capitals, because a
    /// lower-case l at tile size reads as a capital I ("CI").
    static func initials(_ name: String) -> String {
        let letters = name.filter { $0.isLetter || $0.isNumber }
        guard !letters.isEmpty else { return "·" }
        return String(letters.prefix(2)).uppercased()
    }

    private var ink: Color {
        switch kind.tint {
        case .deep: return AppColors.assistantInkDeep
        case .steel: return AppColors.assistantInkSteel
        case .sky: return AppColors.assistantInkSky
        }
    }

    private var cornerRadius: CGFloat { large ? LHMetrics.tileRadius : LHMetrics.innerRadius }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    }

    var body: some View {
        Group {
            if let logo = kind.logo {
                logoTile(logo)
            } else {
                monogramTile
            }
        }
        .accessibilityHidden(true)
    }

    private func logoTile(_ logo: AssistantKind.Logo) -> some View {
        // `.own` and `.mono` fill the tile at the file's own aspect (all are square): only the square
        // icon's corners are cut, and the Blossom's surplus margin beyond OpenAI's clear-space box (see
        // `markScale`). `.ink` draws the file inset with its own concentric corners, so nothing is cut.
        Group {
            if logo.plate == .ink {
                inkTile(logo)
            } else {
                Image(logo.asset)
                    .resizable()
                    .renderingMode(.original)
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: side, height: side)
                    .scaleEffect(logo.markScale)
                    .background(logo.plate == .mono ? AppColors.assistantLogoPlate : Color.clear)
            }
        }
        .clipShape(shape)
        // A plate on a card of nearly its own colour needs its edge drawn.
        .overlay {
            if logo.edged { shape.strokeBorder(AppColors.assistantLogoEdge, lineWidth: LHMetrics.hairline) }
        }
    }

    private func inkTile(_ logo: AssistantKind.Logo) -> some View {
        let inner = side * AssistantKind.Logo.inset
        let margin = (side - inner) / 2
        let innerShape = RoundedRectangle(cornerRadius: max(cornerRadius - margin, 4), style: .continuous)
        return Image(logo.asset)
            .resizable()
            .renderingMode(.original)
            .interpolation(.high)
            .scaledToFit()
            .frame(width: inner, height: inner)
            .clipShape(innerShape)
            .frame(width: side, height: side)
            .background(AppColors.assistantLogoInkPlate)
    }

    private var monogramTile: some View {
        // The drafting frame: concentric with the tile (radius 12 inside 16, 6 inside 12).
        let frame = RoundedRectangle(cornerRadius: large ? LHMetrics.innerRadius : 6, style: .continuous)
        return Text(verbatim: Self.initials(kind.name))
            .font(LHFont.tileMonogram(side: side))
            .foregroundStyle(colors.onAction)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(width: side, height: side)
            .background(ink, in: shape)
            .overlay(frame.strokeBorder(colors.onAction.opacity(0.32), lineWidth: LHMetrics.hairline).padding(large ? 4 : 3.5))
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

    let kind: AssistantKind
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
                AssistantLogoTile(kind: kind)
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
        // The same word as the visible capsule, so VoiceOver and the screen agree.
        case .notConnected: return CC.t("assistants.connect.cta", "Connect")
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
    /// The Dormer web account page, where a personal-key assistant (Muse) gets its key.
    var accountPage: URL? = nil

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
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
                // A personal-key assistant has no link to paste, so it has no link row.
                if kind.method == .link { LHRowGroup {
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
                } }
            }
            .padding(.horizontal, LHMetrics.gutter)
            .padding(.bottom, 16)
        }
        .scrollBounceBehavior(.basedOnSize)
        .lhSheetScreen(CC.f("assistants.connect.title", "Connect %@", kind.name), style: .detail,
                       // 8 above and below the 56 tile: its top clears the grabber by the sheet's 16pt
                       // header inset, and the first card sits a section gap (24) under it.
                       leading: AnyView(AssistantLogoTile(kind: kind, large: true, scalesWithText: true, sheet: true).padding(.vertical, 8)),
                       onClose: { dismiss() }, background: colors.background)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            footerButton
            .padding(.horizontal, LHMetrics.gutter)
            .padding(.vertical, 8)
            // Fill to the bottom edge too, so no step shows through under the button.
            .background(colors.background.ignoresSafeArea(edges: .bottom))
            // At AX the steps scroll under the pinned button: a 24pt fade, not a hard edge (§2).
            .overlay(alignment: .top) {
                if typeSize.isAccessibilitySize {
                    LinearGradient(colors: [colors.background.opacity(0), colors.background],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(height: LHSheet<EmptyView, EmptyView, EmptyView>.footerFadeHeight)
                        .offset(y: -LHSheet<EmptyView, EmptyView, EmptyView>.footerFadeHeight)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
        }
        .background(colors.background.ignoresSafeArea())
        // Tall enough for the steps, the link and the button at the default size; full height at AX.
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.fraction(0.62), .large])
        .presentationDragIndicator(.visible)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("assistants.sheet")
    }

    /// Copy link (an MCP assistant), or Open account page (a personal-key assistant).
    @ViewBuilder private var footerButton: some View {
        if kind.method == .accountKey, let accountPage {
            Button {
                openURL(accountPage)
            } label: {
                Label(CC.t("assistants.openAccount", "Open account page"), systemImage: "safari")
            }
            .buttonStyle(LHButton.primary)
            .accessibilityIdentifier("assistants.openAccount")
        } else {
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
            .accessibilityIdentifier("assistants.copyLink")
        }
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
        // The same name and tile as its row ("Claude", "Claude Code", "Claude · 2").
        let entry = AssistantEntry.entries(for: account.connections).first { $0.connection?.id == connectionID }
        let name = entry?.title ?? connection?.label ?? ""
        ScrollView {
            VStack(alignment: .leading, spacing: LHMetrics.sectionGap) {
                if let connection {
                    LHRowGroup {
                        // Amie's connected pattern: the identity row (tile + "Connected"; "Last used" says when; no label, no
                        // second copy of the name), then the facts as plain value rows on one left edge.
                        if let entry {
                            IdentityRow(kind: entry.kind, status: CC.t("assistants.detail.connected", "Connected"))
                                .accessibilityIdentifier("assistants.detail.identity")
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

/// The first row of the detail group: the assistant's tile, then its status line in the positive
/// colour. A 48pt tile with 9pt above and below = 66pt, so the group's rows stay in the 44-68pt
/// value-row band (gate rubric D4; a 56pt tile in 16pt card padding made an 88pt row that broke it).
/// At AX the tile stacks above the status line, both grow with the text, and the row takes the card
/// padding.
private struct IdentityRow: View {
    let kind: AssistantKind
    let status: String

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize
    private var colors: AdaptiveColors { AdaptiveColors(colorScheme: colorScheme) }

    var body: some View {
        let ax = typeSize.isAccessibilitySize
        let layout = ax ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                        : AnyLayout(HStackLayout(spacing: 12))
        layout {
            AssistantLogoTile(kind: kind, large: true, scalesWithText: true)
            Text(status)
                .font(.body)
                .foregroundStyle(colors.positive)
        }
        .padding(rowInsets(ax: ax))
        .frame(maxWidth: .infinity, minHeight: LHMetrics.rowMinHeight, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func rowInsets(ax: Bool) -> EdgeInsets {
        let side = LHMetrics.cardPadding
        let vertical: CGFloat = ax ? LHMetrics.cardPadding : 9
        return EdgeInsets(top: vertical, leading: side, bottom: vertical, trailing: side)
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
