import AuthenticationServices
import SwiftUI

// MARK: - Settings › AI assistants (spec §6.4; Brian's decisions 2026-12-14; redesign 2026-12-16)
//
// One Settings row opens this page. Owner's anchors (2026-12-16): "full of text, no visual design"
// was the verdict on the old page, so it now copies the apps he picked.
//   Signed out — hero + headline (Claude, How We Feel, Todoist): the finished house render, one
//   Fraunces headline, one sub-line, then Continue with Apple and Continue with Google stacked at the
//   bottom with one line of fine print.
//   Signed in — logo rows with status (Mesh, Notion, Craft; Amie for "Connected"): a compact account
//   row, one grouped list of assistants (Claude, ChatGPT, Grok), each "Connected · used 2h ago"
//   in the positive tint or a trailing "Connect" capsule, one privacy line, then Sign out and Delete
//   in their own group. A not-connected row opens the connect sheet (steps and the link live only
//   there); a connected row opens its detail (last use, Disconnect). Parts: `AIAssistantsParts.swift`.
//
// Words the user never sees (§6.3): MCP, server, token. Built on the scaffold like the other
// Settings pages: `.lhTabScreen` with a back icon, grouped rows with hairlines, the reading column.

struct AIAssistantsView: View {
    @ObservedObject var account: ConnectAccountStore = .shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var confirmSignOut = false
    @State private var confirmDelete = false
    @State private var connectKind: AssistantKind?
    @State private var detailID: String?
    /// The visible height of the signed-out page, so the hero and headline sit centred above the
    /// pinned buttons.
    @State private var viewport: CGFloat = 0
    /// The sign-in pair's shared height: grows a little with text size so Google's one-line label
    /// fits, and stays equal for both buttons.
    @ScaledMetric(relativeTo: .body) private var scaledSignIn = LHButton.Metrics.primaryHeight
    @State private var googleHeight: CGFloat = 0
    private var signInHeight: CGFloat { min(scaledSignIn, LHButton.Metrics.primaryHeight * 1.4) }
    private var colors: AdaptiveColors { AdaptiveColors(colorScheme: colorScheme) }
    private var ax: Bool { typeSize.isAccessibilitySize }

    var body: some View {
        Group {
            if account.isSignedIn {
                signedIn
            } else {
                signedOut
            }
        }
        .background(colors.background)
        .lhTabScreen(CC.t("assistants.title", "AI assistants"), back: LHBackAction(identifier: "assistants.back") { dismiss() })
        .hidesAppTabBar()
        .refreshable { await refresh() }
        .task(id: account.isSignedIn) { await refresh() }
        .sheet(item: $connectKind) { kind in
            AssistantConnectSheet(kind: kind, link: account.environment.assistantLink,
                                  accountPage: account.environment.accountPage)
        }
        .navigationDestination(item: $detailID) { id in
            AssistantDetailView(connectionID: id)
        }
        .confirmationDialog(CC.t("assistants.signOut.title", "Sign out on this iPhone?"), isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button(CC.t("assistants.signOut.confirm", "Sign out"), role: .destructive) { Task { await account.signOut() } }
            Button(CC.t("common.cancel", "Cancel"), role: .cancel) {}
        } message: {
            Text(CC.t("assistants.signOut.message", "Your records and Inbox stay on this iPhone. Activities from assistants stop arriving here."))
        }
        .confirmationDialog(CC.t("assistants.delete.title", "Delete your Dormer account?"), isPresented: $confirmDelete, titleVisibility: .visible) {
            Button(CC.t("assistants.delete.confirm", "Delete account"), role: .destructive) { Task { _ = await account.deleteAccount() } }
            Button(CC.t("common.cancel", "Cancel"), role: .cancel) {}
        } message: {
            Text(CC.t("assistants.delete.message", "This removes your login, every connected assistant, activities you haven’t confirmed and your stored totals. Your records stay on this iPhone and in iCloud. You’ll sign in once more to confirm."))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("assistants.screen")
    }

    private func refresh() async {
        guard account.isSignedIn else { return }
        await account.refreshConnections()
        await AgentInboxCollector.shared.collect(reason: "settings")
    }

    // MARK: Signed out (hero + headline)

    private var signedOut: some View {
        ScrollView {
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                hero
                VStack(spacing: 8) {
                    Text(CC.t("assistants.out.headline", "Log hours from a chat"))
                        .lhDisplayFont(.display)
                        .foregroundStyle(colors.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("assistants.headline")
                    Text(CC.t("assistants.out.sub", "Tell your assistant, then confirm in Inbox."))
                        .font(.body)
                        .foregroundStyle(colors.textSecondary)
                        .accessibilityIdentifier("assistants.intro")
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                Spacer(minLength: 24)
                // At AX the pair is as tall as the copy, so it scrolls with it instead of pinning over it.
                if ax { signInStack.padding(.top, 8) }
            }
            .padding(.horizontal, LHMetrics.gutter)
            .padding(.bottom, ax ? 24 : 0)
            .frame(maxWidth: LHMetrics.readingColumn)
            .frame(maxWidth: .infinity, minHeight: ax ? 0 : max(0, viewport))
        }
        .scrollBounceBehavior(.basedOnSize)
        // The height between the header and the pinned buttons (the proxy's size is already inside
        // both safe-area insets), less the scaffold's top content margin, so the page fills the view
        // without scrolling.
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.height - LHScreenAnatomy.headerToContent
        } action: { height in
            viewport = height
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !ax {
                signInStack
                    .padding(.horizontal, LHMetrics.gutter)
                    .padding(.top, 8)
                    .padding(.bottom, 8)
                    .frame(maxWidth: LHMetrics.readingColumn)
                    .frame(maxWidth: .infinity)
                    .background(colors.background)
            }
        }
    }

    /// The finished house: the brand's one render, shown on the page (never in a card, §H.1).
    private var hero: some View {
        let side = ax ? 180 : min(340, max(180, viewport * 0.48))
        // The frame can be wider than the gutters allow; it is an overlay so it never widens the column.
        return Color.clear
            .frame(height: side)
            .overlay {
                CraftHouseView(stage: .complete, windowsLit: true, side: side, fillsStage: false)
                    .frame(width: side, height: side)
            }
            // The frame has dead margin under the lot; the headline tucks into it.
            .padding(.bottom, -side * 0.06)
            .accessibilityHidden(true)
    }

    private var signInStack: some View {
        VStack(spacing: 12) {
            SignInWithAppleButton(.continue) { _ in } onCompletion: { _ in }
                .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                .frame(height: max(signInHeight, googleHeight))
                .frame(maxWidth: .infinity)
                .clipShape(Capsule())
                // The system button only draws: the tap runs our own request with a nonce.
                .overlay {
                    Color.clear.contentShape(Capsule())
                        .onTapGesture { Task { await account.signInWithApple() } }
                        .accessibilityAddTraits(.isButton)
                }
                .disabled(account.phase != .signedOut)
                .accessibilityIdentifier("assistants.signIn.apple")
            // Google's own "G" (from the GoogleSignIn SDK resources) on a capsule that matches the Apple
            // button, per Google's branding rules for custom sign-in buttons.
            Button {
                Task { await account.signInWithGoogle() }
            } label: {
                HStack(spacing: 10) {
                    Image("google_g").resizable().scaledToFit().frame(width: 20, height: 20).accessibilityHidden(true)
                    Text(CC.t("assistants.continue.google", "Continue with Google"))
                        .font(.body.weight(.semibold))
                        .foregroundStyle(colors.textPrimary)
                        .lineLimit(1)
                        // One line that shrinks to fit, like the system Apple button's label, so the
                        // pair stays one unit at AX sizes.
                        .minimumScaleFactor(0.4)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: signInHeight)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { googleHeight = $0 }
                .background(colors.backgroundSecondary, in: Capsule())
                .overlay(Capsule().strokeBorder(colors.border, lineWidth: 1))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(account.phase != .signedOut)
            .accessibilityIdentifier("assistants.signIn.google")
            if case .signingIn = account.phase {
                ProgressView().accessibilityIdentifier("assistants.signingIn")
            }
            problemLine
            Text(trust)
                .font(.footnote)
                .foregroundStyle(colors.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("assistants.trust")
        }
    }

    /// The one privacy line (spec D12), short enough for one line at the default size.
    private var trust: String { CC.t("assistants.trust.short", "The AI company sees your chat and hours.") }

    @ViewBuilder private var problemLine: some View {
        if let problem = account.problem {
            Label(problem, systemImage: "exclamationmark.triangle.fill")
                .font(.subheadline)
                .foregroundStyle(colors.cautionText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("assistants.problem")
        }
    }

    // MARK: Signed in (logo rows with status)

    private var signedIn: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: LHMetrics.sectionGap) {
                LHRowGroup {
                    AccountRow(provider: account.loginSummary?.provider, line: loginLine)
                        .accessibilityLabel(Text(loginAccessibility))
                        .accessibilityIdentifier("assistants.login")
                }

                VStack(alignment: .leading, spacing: 8) {
                    LHSectionHeader(CC.t("assistants.list.header", "Assistants"))
                    LHRowGroup {
                        let entries = AssistantEntry.entries(for: account.connections)
                        ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                            if index > 0 { LHDivider(leadingInset: LHRow.browseDividerInset) }
                            AssistantRow(kind: entry.kind, name: entry.title, status: status(entry)) {
                                if let connection = entry.connection { detailID = connection.id } else { connectKind = entry.kind }
                            }
                            .accessibilityIdentifier(entry.accessibilityID)
                        }
                    }
                    Label(trust, systemImage: "lock.fill")
                        .font(.footnote)
                        .foregroundStyle(colors.textSecondary)
                        .frame(maxWidth: .infinity)
                        .multilineTextAlignment(.center)
                        .padding(.top, 4)
                        .accessibilityIdentifier("assistants.trust")
                }

                VStack(alignment: .leading, spacing: 8) {
                    problemLine
                    LHRowGroup {
                        LHRow.Browse(title: CC.t("assistants.signOut.row", "Sign out"), systemImage: "rectangle.portrait.and.arrow.right",
                                     tint: .neutral, showsChevron: false) { confirmSignOut = true }
                            .accessibilityIdentifier("assistants.signOut")
                        LHDivider(leadingInset: LHRow.browseDividerInset)
                        LHRow.Browse(title: CC.t("assistants.delete.row", "Delete Dormer account"), systemImage: "trash",
                                     tint: .destructive, showsChevron: false) { confirmDelete = true }
                            .accessibilityIdentifier("assistants.delete")
                    }
                }
            }
            .padding(.horizontal, LHMetrics.gutter)
            .padding(.bottom, 24)
            .frame(maxWidth: LHMetrics.readingColumn)
            .frame(maxWidth: .infinity)
        }
    }

    private func status(_ entry: AssistantEntry) -> AssistantRow.Status {
        if let connection = entry.connection { return .connected(lastUsed: connection.lastUsedAt) }
        return account.connectionsLoaded ? .notConnected : .checking
    }

    /// Also used for the sign-in email. A zero-width space after each "-", "." and "/" so a long link wraps there and never gains a
    /// hyphen. At accessibility sizes a part can be wider than the screen, so it may wrap after any
    /// character instead (still with no added hyphen).
    static func breakableLink(_ link: String, anywhere: Bool = false) -> String {
        var out = ""
        for ch in link {
            out.append(ch)
            if anywhere || ch == "-" || ch == "." || ch == "/" { out.append("\u{200B}") }
        }
        return out
    }

    /// The account row: the email alone (the tile names the provider), or the provider when there is none.
    private var loginLine: String {
        guard let email = account.loginSummary?.email else { return loginTitle }
        return Self.breakableLink(email, anywhere: ax)
    }

    private var loginAccessibility: String {
        [loginTitle, account.loginSummary?.email].compactMap { $0 }.joined(separator: ", ")
    }

    private var loginTitle: String {
        switch account.loginSummary?.provider {
        case .apple: return CC.t("assistants.login.apple", "Signed in with Apple")
        default: return CC.t("assistants.login.google", "Signed in with Google")
        }
    }
}


// MARK: - Strings (table "Connect", `Sources/Resources/Strings/Connect.xcstrings`)

/// Pull-to-refresh on the Inbox collects an assistant's items, only while signed in, so the Inbox
/// of someone who never signed in behaves as before.
struct AgentPullToCollect: ViewModifier {
    @ObservedObject private var account = ConnectAccountStore.shared
    let reload: () -> Void

    init(reload: @escaping () -> Void) { self.reload = reload }

    func body(content: Content) -> some View {
        if account.isSignedIn {
            content.refreshable {
                await AgentInboxCollector.shared.collect(reason: "pull")
                reload()
            }
        } else {
            content
        }
    }
}

enum CC {
    static let table = "Connect"

    static func t(_ key: StaticString, _ value: String.LocalizationValue) -> String {
        String(localized: key, defaultValue: value, table: table)
    }

    static func f(_ key: StaticString, _ format: String.LocalizationValue, _ args: CVarArg...) -> String {
        String(format: String(localized: key, defaultValue: format, table: table), arguments: args)
    }
}

enum ConnectCopy {
    /// A failure in the user's words. Server codes from dormer-connect `errors.ts` and `service.ts`.
    static func problem(for error: Error) -> String {
        guard let error = error as? ConnectAPIError else {
            return CC.t("assistants.problem.generic", "That didn’t work. Try again.")
        }
        switch error.code {
        case "offline": return CC.t("assistants.problem.offline", "You’re offline. Try again when you’re connected.")
        case "different_records":
            return CC.t("assistants.problem.differentRecords", "This login is already used with other Dormer records. Sign in with another login.")
        case "records_have_account":
            return CC.t("assistants.problem.recordsHaveAccount", "These records are connected to another login. Sign in with that one.")
        case "apple_revoke_failed":
            return CC.t("assistants.problem.appleRevoke", "Apple didn’t confirm the sign-out, so nothing was deleted. Try again.")
        case "not_configured":
            return CC.t("assistants.problem.unavailable", "This sign-in isn’t available right now. Try the other one.")
        default:
            return CC.t("assistants.problem.generic", "That didn’t work. Try again.")
        }
    }
}
