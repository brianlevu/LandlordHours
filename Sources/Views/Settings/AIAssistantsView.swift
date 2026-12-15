import AuthenticationServices
import SwiftUI

// MARK: - Settings › AI assistants (spec §6.4; Brian's decisions 2026-12-14)
//
// One Settings row opens this page. Signed out: what Dormer keeps, the trust line, and two equal
// sign-in buttons (Apple and Google, each in its own branding). Signed in: the login in use, the
// connected assistants with when each was last used (tap one to disconnect it), "How to connect"
// with a copy button for the assistant link, then sign out and delete.
//
// Words the user never sees (§6.3): connector, MCP, server, token. Built like the other Settings
// pages: `.lhTabScreen` with a back icon, grouped rows with hairlines, the reading column.

struct AIAssistantsView: View {
    @ObservedObject var account: ConnectAccountStore = .shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var pendingDisconnect: ConnectConnection?
    @State private var confirmSignOut = false
    @State private var confirmDelete = false
    @State private var copied = false
    /// The sign-in pair's shared height: grows a little with text size so Google's one-line label
    /// fits, and stays equal for both buttons.
    @ScaledMetric(relativeTo: .body) private var scaledSignIn = LHButton.Metrics.primaryHeight
    @State private var googleHeight: CGFloat = 0
    private var signInHeight: CGFloat { min(scaledSignIn, LHButton.Metrics.primaryHeight * 1.4) }
    private var colors: AdaptiveColors { AdaptiveColors(colorScheme: colorScheme) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: LHMetrics.sectionGap) {
                if account.isSignedIn {
                    signedIn
                } else {
                    signedOut
                }
            }
            .padding(.horizontal, LHMetrics.gutter)
            .padding(.bottom, 24)
            .frame(maxWidth: LHMetrics.readingColumn)
            .frame(maxWidth: .infinity)
        }
        .background(colors.background)
        .lhTabScreen(CC.t("assistants.title", "AI assistants"), back: LHBackAction(identifier: "assistants.back") { dismiss() })
        .hidesAppTabBar()
        .refreshable { await refresh() }
        .task(id: account.isSignedIn) { await refresh() }
        .confirmationDialog(pendingDisconnect.map { CC.f("assistants.disconnect.title", "Disconnect %@?", $0.label) } ?? "",
                            isPresented: Binding(get: { pendingDisconnect != nil }, set: { if !$0 { pendingDisconnect = nil } }),
                            titleVisibility: .visible, presenting: pendingDisconnect) { connection in
            Button(CC.t("assistants.disconnect.confirm", "Disconnect"), role: .destructive) {
                Task { _ = await account.disconnect(connection) }
            }
            Button(CC.t("common.cancel", "Cancel"), role: .cancel) {}
        } message: { connection in
            Text(CC.f("assistants.disconnect.message", "%@ can no longer send activities. Anything it sent that you haven’t confirmed is removed.", connection.label))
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

    // MARK: Signed out

    @ViewBuilder private var signedOut: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(CC.t("assistants.intro", "Tell an AI assistant like Claude what you did. It sends the work to your Inbox, and you confirm it here."))
                .font(.body)
                .foregroundStyle(colors.textPrimary)
            Text(HS.nothingCounts)
                .font(.subheadline)
                .foregroundStyle(colors.textSecondary)
        }
        .accessibilityIdentifier("assistants.intro")

        VStack(alignment: .leading, spacing: 8) {
            LHSectionHeader(CC.t("assistants.keeps.header", "What Dormer keeps"))
            LHRowGroup {
                keepsRow("person.crop.circle", CC.t("assistants.keeps.login", "Your sign-in and its email"))
                LHDivider(leadingInset: LHRow.browseDividerInset)
                keepsRow("tray", CC.t("assistants.keeps.items", "Activities until you confirm them"))
                LHDivider(leadingInset: LHRow.browseDividerInset)
                keepsRow("sum", CC.t("assistants.keeps.totals", "Your hour totals, so an assistant can tell you"))
            }
            trustLine
        }

        VStack(spacing: 12) {
            SignInWithAppleButton(.signIn) { _ in } onCompletion: { _ in }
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
            // Google's own "G" (from the GoogleSignIn SDK resources) on a capsule that matches the Apple button,
            // per Google's branding rules for custom sign-in buttons.
            Button {
                Task { await account.signInWithGoogle() }
            } label: {
                HStack(spacing: 10) {
                    Image("google_g").resizable().scaledToFit().frame(width: 20, height: 20).accessibilityHidden(true)
                    Text(CC.t("assistants.signIn.google", "Sign in with Google"))
                        .font(.body.weight(.semibold))
                        .foregroundStyle(colors.textPrimary)
                        .multilineTextAlignment(.center)
                }
                // The label never truncates: at the largest sizes it wraps, and the Apple button takes
                // the same height so the two stay a pair (spec §3.5: two equal buttons).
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
        }
    }

    private func keepsRow(_ symbol: String, _ title: String) -> some View {
        LHRow.Browse(title: title, systemImage: symbol, tint: .neutral, showsChevron: false, wrapsMeta: true)
    }

    private var trustLine: some View {
        LHFootnote(CC.t("assistants.trust", "The AI company sees your chat, including the hours Dormer shows it."))
            .accessibilityIdentifier("assistants.trust")
    }

    @ViewBuilder private var problemLine: some View {
        if let problem = account.problem {
            Label(problem, systemImage: "exclamationmark.triangle.fill")
                .font(.subheadline)
                .foregroundStyle(colors.cautionText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("assistants.problem")
        }
    }

    // MARK: Signed in

    @ViewBuilder private var signedIn: some View {
        LHRowGroup {
            LHRow.Browse(title: loginTitle, meta: account.loginSummary?.email, systemImage: loginSymbol, tint: .neutral, showsChevron: false)
                .accessibilityIdentifier("assistants.login")
        }

        VStack(alignment: .leading, spacing: 8) {
            LHSectionHeader(CC.t("assistants.connected.header", "Connected assistants"))
            LHRowGroup {
                if account.connections.isEmpty {
                    LHRow.Browse(title: account.connectionsLoaded
                                    ? CC.t("assistants.connected.none", "None yet")
                                    : CC.t("assistants.connected.loading", "Checking…"),
                                 meta: account.connectionsLoaded ? CC.t("assistants.connected.noneMeta", "Follow How to connect below.") : nil,
                                 systemImage: "sparkles", tint: .neutral, showsChevron: false)
                        .accessibilityIdentifier("assistants.connected.none")
                } else {
                    ForEach(Array(account.connections.enumerated()), id: \.element.id) { index, connection in
                        if index > 0 { LHDivider(leadingInset: LHRow.browseDividerInset) }
                        LHRow.Browse(title: connection.label, meta: lastUsed(connection), value: CC.t("assistants.disconnect.value", "Disconnect"),
                                     systemImage: "sparkles", tint: .action, showsChevron: false) {
                            pendingDisconnect = connection
                        }
                        .accessibilityHint(CC.t("assistants.disconnect.hint", "Disconnects this assistant"))
                        .accessibilityIdentifier("assistants.connection.\(index)")
                    }
                }
            }
            trustLine
        }

        howToConnect

        VStack(alignment: .leading, spacing: 8) {
            problemLine
            LHRowGroup {
                LHRow.Browse(title: CC.t("assistants.signOut.row", "Sign out on this iPhone"), systemImage: "rectangle.portrait.and.arrow.right",
                             tint: .neutral, showsChevron: false) { confirmSignOut = true }
                    .accessibilityIdentifier("assistants.signOut")
                LHDivider(leadingInset: LHRow.browseDividerInset)
                LHRow.Browse(title: CC.t("assistants.delete.row", "Delete Dormer account"), systemImage: "trash",
                             tint: .destructive, showsChevron: false) { confirmDelete = true }
                    .accessibilityIdentifier("assistants.delete")
            }
        }
    }

    /// A zero-width space after each "-", "." and "/" so a long link wraps there and never gains a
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

    private var howToConnect: some View {
        VStack(alignment: .leading, spacing: 8) {
            LHSectionHeader(CC.t("assistants.how.header", "How to connect"))
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    step(1, CC.t("assistants.how.step1", "In your assistant, add a custom connector."))
                    step(2, CC.t("assistants.how.step2", "Paste the Dormer link."))
                    step(3, CC.t("assistants.how.step3", "Sign in with the same login you use here."))
                }
                // Breaks only after "-", "." and "/" (zero-width spaces), never with an added hyphen,
                // so the link reads exactly as it must be typed. Copy link sends the plain string.
                Text(verbatim: Self.breakableLink(account.environment.assistantLink, anywhere: typeSize.isAccessibilitySize))
                    .font(.subheadline.monospaced())
                    .foregroundStyle(colors.textSecondary)
                    .accessibilityLabel(Text(verbatim: account.environment.assistantLink))
                    .accessibilityIdentifier("assistants.link")
                Button {
                    UIPasteboard.general.string = account.environment.assistantLink
                    Analytics.assistantLinkCopied()
                    copied = true
                    UIAccessibility.post(notification: .announcement, argument: CC.t("assistants.how.copied", "Link copied"))
                    Task { try? await Task.sleep(for: .seconds(2)); copied = false }
                } label: {
                    Label(copied ? CC.t("assistants.how.copied", "Link copied") : CC.t("assistants.how.copy", "Copy link"),
                          systemImage: copied ? "checkmark" : "doc.on.doc")
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(LHButton.secondary)
                .accessibilityIdentifier("assistants.copyLink")
            }
            .padding(LHMetrics.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(colors.backgroundSecondary, in: RoundedRectangle(cornerRadius: LHMetrics.cardRadius, style: .continuous))
        }
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: "\(n).")
                .font(.body.monospacedDigit())
                .foregroundStyle(colors.textSecondary)
                .accessibilityHidden(true)
            Text(text)
                .font(.body)
                .foregroundStyle(colors.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var loginTitle: String {
        switch account.loginSummary?.provider {
        case .apple: return CC.t("assistants.login.apple", "Signed in with Apple")
        default: return CC.t("assistants.login.google", "Signed in with Google")
        }
    }

    private var loginSymbol: String { account.loginSummary?.provider == .apple ? "apple.logo" : "person.crop.circle" }

    private func lastUsed(_ connection: ConnectConnection) -> String {
        guard let date = connection.lastUsedAt else { return CC.t("assistants.lastUsed.never", "Not used yet") }
        return CC.f("assistants.lastUsed", "Last used %@", date.formatted(.relative(presentation: .named)))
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
