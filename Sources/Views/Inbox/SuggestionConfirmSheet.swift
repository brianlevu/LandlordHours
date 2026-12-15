import SwiftUI

// MARK: - The confirm sheet (standard §1.20 focused sheet, §1.5, §1.8, §1.9; plan package D)
//
// The only place a not-sure, already-logged or hour-less item can be logged. An opaque `.large`
// sheet on `backgroundSecondary` (Brian, 2026-10-23), no house. Header: the 56 category tool, the
// title ("Plumber at Pine Cabin"), "Calendar · Thu Oct 22", one `.icon` close. Then at most one
// notice (not sure / might be logged / needs hours), the hours in an `LHStepper`, `LHRow.Value`
// rows (Property, Category, Date), `LHSegmented` for Me / Spouse, the note in an `LHField`. The
// `.primary` "Log 2h" is pinned (Liquid Glass on iOS 26+) under one `.tertiary` "Not rental work".
// At the free plan's limit the footer says what is locked and offers "Unlock Pro" under one
// `.tertiary` "Keep it in my inbox" (§1.20: one tertiary; "Not work" stays on the row's swipe).
// AX footer policy (owner ruling 2026-10-27): at accessibility sizes only the primary is pinned,
// with a 24pt fade above it; the previewing line leads the scroll and the tertiary choices scroll
// after the content, so nothing is clipped under the bar.

struct SuggestionConfirmSheet: View {
    let suggestion: Suggestion
    @ObservedObject var model: InboxViewModel

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var hours: Double
    @State private var propertyId: UUID?
    @State private var category: ActivityCategory?
    /// Nil until the user picks, for a spouse item with spouse hours off: neither Me nor Spouse is
    /// shown selected, no person is sent and it can't be logged (never logged as Me on its own).
    @State private var participant: Participant?
    @State private var notes: String
    /// The work day. Editable (spec §6.3: every field); never later than today.
    @State private var day: Date
    /// The scroll content runs on under the pinned footer (the footer's hairline shows only then).
    @State private var contentBottom: CGFloat = 0
    @State private var footerTop: CGFloat = .greatestFiniteMagnitude
    private var contentUnderFooter: Bool { contentBottom > footerTop + 1 }
    @State private var showMuteOptions = false
    /// The free plan is full and this item is at a new rental.
    @State private var showRentalPicker = false
    @State private var paywall: ProPaywallRequest?
    @ObservedObject private var subscriptionManager = SubscriptionManager.shared
    private var colors: AdaptiveColors { AdaptiveColors(colorScheme: colorScheme) }

    /// Hours stepper bounds and step (15 minutes).
    static let step = 0.25
    static let maxHours = 24.0

    init(suggestion: Suggestion, model: InboxViewModel) {
        self.suggestion = suggestion
        self.model = model
        let proposed = suggestion.hoursBasis == .none ? 0 : (suggestion.proposedHours ?? 0)
        _hours = State(initialValue: max(0, proposed))
        _propertyId = State(initialValue: suggestion.proposedPropertyId)
        _category = State(initialValue: suggestion.proposedCategory)
        let proposedPerson = suggestion.proposedParticipant ?? .selfParticipant
        _participant = State(initialValue: model.showsSpousePicker || proposedPerson != .spouse ? proposedPerson : nil)
        _notes = State(initialValue: suggestion.kind == .calendar ? suggestion.title : "")
        _day = State(initialValue: suggestion.start)
    }

    private var badges: SuggestionBadges { model.badges(for: suggestion) }

    private var edits: SuggestionEdits {
        let trimmed = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let defaultNotes = suggestion.kind == .calendar ? suggestion.title : ""
        return SuggestionEdits(
            propertyId: propertyId,
            category: category,
            hours: hours > 0 ? hours : nil,
            // Unchanged, the entry keeps the suggestion's own start (a calendar event's time).
            date: Calendar.current.isDate(day, inSameDayAs: suggestion.start)
                ? nil : InboxLogic.confirmDate(picked: day, original: suggestion.start, now: InboxClock.now()),
            participant: !showsWho ? .selfParticipant : participant,
            // Unchanged calendar notes stay nil so the entry keeps 1.x's title match.
            notes: trimmed == defaultNotes ? nil : trimmed
        )
    }

    private var missing: Set<CaptureConfirmField> { model.missingFields(suggestion, edits: edits) }

    /// Me / Spouse shows with spouse tracking on, and for a spouse item with it off: that item
    /// stays Spouse (and can't be logged) until the user picks. Never moved to Me silently.
    private var showsWho: Bool { model.showsSpousePicker || suggestion.proposedParticipant == .spouse }

    /// Free plan full, item at a new rental, and the user hasn't said it was at their rental.
    private var atLimit: Bool { model.needsNewRental(suggestion) && !model.properties.contains { $0.id == propertyId } }
    private var limitedToPicker: Bool { model.needsNewRental(suggestion) }
    private var propertyName: String? { model.properties.first(where: { $0.id == propertyId })?.name }
    private var ax: Bool { dynamicTypeSize.isAccessibilitySize }
    /// 0 at rest, 1 once the content has scrolled under the header.
    @State private var topFade: CGFloat = 0
    /// The pinned header's height (the scroll view runs under it).
    @State private var headerInset: CGFloat = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // At accessibility sizes the free plan's previewing line leads the scroll; the
                // unlock stays pinned and the back-out scrolls after the content (§1.20 AX policy).
                if ax && atLimit { limitExplanation }
                notice
                hoursBlock
                valueRows
                // At AX the reason the primary is off scrolls with the body, directly above the
                // picker it is about (pinned, it and the primary hid Me / Spouse at AX3).
                if ax && !atLimit && showsWho { missingLine }
                if showsWho { whoBlock }
                if ax && !atLimit && !showsWho { missingLine }
                // One line: the note is a few words, and a 104pt field around one line is 50% empty (D4).
                LHField(confirmText(.notePlaceholder), text: $notes, multiline: false,
                        accessibilityLabel: confirmText(.noteLabel), identifier: "confirm.notes")
                muteAction
                // Below AX the footnote sits in the footer, a standard gap under its hairline.
                if ax { nothingCountsLine }
                if ax { axScrollingChoices }
            }
            .padding(.horizontal, LHMetrics.gutter)
            .padding(.bottom, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { contentBottom = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        // Content that scrolls up under the pinned header dissolves into it instead of being cut flat (the
        // stepper's circles showed as crescents). The scroll view runs under the header, so the mask starts
        // at the header's bottom edge; its fade is 0 at rest, so the first block is never dimmed.
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, offset in
            topFade = min(max(offset / 12, 0), 1)
        }
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { headerInset = $0 }
        .mask {
            VStack(spacing: 0) {
                // No hidden band at AX: the opaque header leaves with the content, so nothing reads
                // through it. A band there (r1, r2a) collapsed the scroll view to 0pt when the header
                // and the pinned footer left it a short window, and the body never drew (M7).
                Color.clear.frame(height: ax ? 0 : headerInset)
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                    .frame(height: 28 * topFade)
                Color.black
            }
            .ignoresSafeArea(edges: .top)
        }
        // Screen anatomy: a sheet about one item, led by its 56pt tool (§H.5). The scaffold pins the
        // header below AX and scrolls it away at AX sizes, so the field and the primary keep the room.
        .lhSheetScreen(InboxFormat.rowTitle(suggestion, propertyName: propertyName),
                       subtitle: subtitle,
                       style: .detail,
                       leading: AnyView(CategoryToolTile(category: category, size: 56)),
                       // No line cap at any size (§S8): the title wraps, and a user's sentence is
                       // read whole in the header (r2's XXL cap cut it to "…" and repeated it below).
                       titleLines: .max,
                       onClose: { dismiss() },
                       background: colors.backgroundSecondary)
        .safeAreaInset(edge: .bottom, spacing: 0) { footer }
        .background(colors.backgroundSecondary)
        .lhSheetPresentation(.focused)
        .confirmationDialog(confirmText(.muteTitle), isPresented: $showMuteOptions, titleVisibility: .visible) {
            if let rule = InboxLogic.muteRule(forTitleOf: suggestion) {
                Button(String(localized: "confirm.mute.named", defaultValue: "Events named \u{201C}\(suggestion.title)\u{201D}", table: "Inbox")) { mute(rule) }
            }
            if let rule = InboxLogic.muteRule(forCalendarOf: suggestion) {
                Button(confirmText(.muteCalendar)) { mute(rule) }
            }
            Button(confirmText(.cancel), role: .cancel) {}
        } message: {
            Text(confirmText(.muteMessage))
        }
        .sheet(isPresented: $showRentalPicker) {
            LimitRentalPicker(
                properties: model.properties,
                selected: propertyId,
                onPick: { id in propertyId = id; showRentalPicker = false },
                onUnlock: { showRentalPicker = false; DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { openPaywall() } }
            )
            // Accessibility sizes open full height so the locked row's "Unlock Pro" is reachable.
            .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .proPaywall($paywall)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("confirm.sheet")
    }

    // MARK: Free plan at its limit

    /// The paywall about adding a rental. After a purchase the sheet closes and Add Property
    /// opens; the item stays in the inbox, ready to log at the new rental.
    private func openPaywall() {
        paywall = model.paywallForNewRental(onUnlocked: { [model] in
            model.waitList.remove(suggestion.sourceKey)
            dismiss()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                NotificationCenter.default.post(name: .switchToPropertiesAndOpenAddProperty, object: nil)
            }
        })
    }

    // MARK: Notice

    /// At most one: the most important thing to know before logging.
    @ViewBuilder private var notice: some View {
        if badges.mightAlreadyBeLogged {
            ConfirmNotice(symbol: "exclamationmark.circle", tone: .informational,
                          title: confirmText(.mightTitle), message: confirmText(.mightBody))
                .accessibilityIdentifier("confirm.mightAlreadyBeLogged")
        } else if badges.notSure {
            ConfirmNotice(symbol: "questionmark.circle", tone: .caution,
                          title: confirmText(.notSureTitle), message: confirmText(.notSureBody))
                .accessibilityIdentifier("confirm.notSure")
        }
        // No "needs hours" notice: the hours field's own prompt is the one ask (r3; the sheet asked
        // four times).
    }

    // MARK: Hours

    private var hoursBlock: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(confirmText(.hoursLabel))
                .font(.subheadline)
                .foregroundStyle(colors.textSecondary)
            HStack {
                Spacer(minLength: 0)
                LHStepper(hours: $hours, step: Self.step, range: 0...Self.maxHours, label: confirmText(.hoursA11y))
                    .accessibilityIdentifier("confirm.hours.value")
                Spacer(minLength: 0)
            }
            if !badges.needsHours, let scheduled = scheduleSentence {
                Text(scheduled)
                    .font(.footnote)
                    .foregroundStyle(colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var scheduleSentence: String? {
        guard suggestion.proposedHours != nil, let end = suggestion.end else { return nil }
        return String(localized: "confirm.schedule",
                      defaultValue: "Your calendar had this from \(InboxFormat.clockTime(suggestion.start)) to \(InboxFormat.clockTime(end)). Change it if the work ran long or short.",
                      table: "Inbox")
    }

    // MARK: Values

    private var valueRows: some View {
        VStack(spacing: 8) {
            if limitedToPicker {
                LHRow.Value(confirmText(.property), value: propertyName ?? confirmText(.choose)) { showRentalPicker = true }
                    .accessibilityIdentifier("confirm.property")
            } else {
                Menu {
                    ForEach(model.properties) { property in
                        Button(property.name) { propertyId = property.id }
                    }
                } label: {
                    LHRow.Value(confirmText(.property), value: propertyName ?? confirmText(.choose), accessory: .menu)
                }
                .modifier(GuessOutline(isGuess: isGuess(.property)))
                .accessibilityIdentifier("confirm.property")
            }
            Menu {
                ForEach(ActivityCategory.allCases, id: \.self) { option in
                    Button {
                        category = option
                    } label: {
                        Label(option.inboxLabel, image: "bp_tool_\(option.blueprintToolName)_36")
                    }
                }
            } label: {
                LHRow.Value(confirmText(.category), value: category?.inboxLabel ?? confirmText(.choose), accessory: .menu)
            }
            .modifier(GuessOutline(isGuess: isGuess(.category)))
            .accessibilityIdentifier("confirm.category")
            dateRow
            if isGuess(.property) || isGuess(.category) {
                Text(String(localized: "confirm.guess", defaultValue: "Dormer filled in the outlined details. Check them before you log.", table: "Inbox"))
                    .font(.footnote)
                    .foregroundStyle(colors.cautionText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("confirm.guessLine")
            }
        }
    }

    /// An assistant's item where Dormer chose this value as a best guess, still unchanged: outlined
    /// in caution, as Log time outlines a guessed value (Brian, 2026-12-14).
    private func isGuess(_ field: Suggestion.GuessedField) -> Bool {
        guard suggestion.guessedFields?.contains(field) == true else { return false }
        switch field {
        case .property: return propertyId != nil && propertyId == suggestion.proposedPropertyId
        case .category: return category != nil && category == suggestion.proposedCategory
        }
    }

    /// The work day as a value row with the system date picker (the Records edit sheet's control),
    /// limited to today and earlier.
    private var dateRow: some View {
        let layout = ax ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(alignment: .center, spacing: 8))
        return layout {
            if ax {
                // The same label style as the Property and Category rows (`LHRow.Value`).
                Text(confirmText(.date))
                    .font(.body)
                    .foregroundStyle(colors.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                DatePicker(confirmText(.date), selection: $day, in: ...InboxClock.now(), displayedComponents: .date)
                    .labelsHidden()
                    .tint(colors.action)
            } else {
                DatePicker(confirmText(.date), selection: $day, in: ...InboxClock.now(), displayedComponents: .date)
                    .tint(colors.action)
                    .foregroundStyle(colors.textPrimary)
            }
        }
        .padding(.horizontal, LHMetrics.cardPadding)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: LHMetrics.rowMinHeight, alignment: .leading)
        .background(colors.backgroundTertiary, in: RoundedRectangle(cornerRadius: LHMetrics.innerRadius, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("confirm.date")
    }

    /// "Calendar · Thu, Oct 22". A user-sent item has one source line instead: "From Siri · Oct 16,
    /// 3:00 PM" (the Date row carries the work day). The header shows a `String` verbatim, so a later
    /// agent's label is never looked up as a key.
    private var subtitle: String {
        if suggestion.kind.isUserSent { return InboxFormat.sentFromLine(suggestion) }
        return String(localized: "confirm.subtitle", defaultValue: "\(InboxFormat.kindLabel(suggestion.kind)) · \(InboxFormat.longDay(suggestion.start))", table: "Inbox")
    }

    private var whoBlock: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(confirmText(.who))
                .font(.subheadline)
                .foregroundStyle(colors.textSecondary)
            LHSegmented(
                [.init(Participant.selfParticipant, confirmText(.me)), .init(Participant.spouse, confirmText(.spouse))],
                optionalSelection: $participant,
                accessibilityLabel: confirmText(.who)
            )
            .accessibilityIdentifier("confirm.who")
        }
    }

    // MARK: Footer

    /// Below AX: the footnote, the previewing line or the missing reason, the one tertiary, then the
    /// primary; the hairline shows only while content runs on under it. At AX only the primary is
    /// pinned (§1.20 AX policy), with the 24pt fade above it; its reason line and the tertiary
    /// scroll with the body.
    @ViewBuilder private var footer: some View {
        VStack(spacing: 4) {
            if atLimit {
                if !ax { limitExplanation; keepButton }
                unlockButton
            } else {
                if !ax { nothingCountsLine.padding(.bottom, 4) }
                if !ax { missingLine }
                if !ax { notWorkSheetButton }
                logButton
            }
        }
        .padding(.horizontal, LHMetrics.gutter)
        .padding(.top, 8)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { footerTop = $0 }
        .background(
            colors.backgroundSecondary
                .overlay(alignment: .top) {
                    if !ax && contentUnderFooter { Rectangle().fill(colors.border).frame(height: LHMetrics.hairline) }
                }
                .ignoresSafeArea(edges: .bottom)
        )
        .overlay(alignment: .top) {
            if ax {
                LinearGradient(colors: [colors.backgroundSecondary.opacity(0), colors.backgroundSecondary],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: LHSheet<EmptyView, EmptyView, EmptyView>.footerFadeHeight)
                    .offset(y: -LHSheet<EmptyView, EmptyView, EmptyView>.footerFadeHeight)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }

    /// AX only: the choices that are pinned below AX scroll with the body, after the content.
    @ViewBuilder private var axScrollingChoices: some View {
        VStack(spacing: 4) {
            if atLimit {
                keepButton
            } else {
                notWorkSheetButton
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var limitExplanation: some View {
        VStack(spacing: 2) {
            Text(InboxProLimit.sheetLine)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(colors.textPrimary)
            Text(ProGate.keepsLine(.inboxLimit, firstPropertyName: model.properties.first?.name))
                .font(.footnote)
                .foregroundStyle(colors.textSecondary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("confirm.limitLine")
        .onAppear { Analytics.lockPreviewShown(entry: .inboxLimit) }
    }

    private var unlockButton: some View {
        UnlockProButton(entry: .inboxLimit, title: confirmText(.unlockRental), fullWidth: true, action: openPaywall)
            .accessibilityIdentifier("confirm.unlockPro")
    }

    private var keepButton: some View {
        Button(confirmText(.keep)) {
            model.keepForPro(suggestion)
            dismiss()
        }
        .buttonStyle(LHButton.tertiary)
        .accessibilityIdentifier("confirm.keepForPro")
    }

    @ViewBuilder private var missingLine: some View {
        if let reason = missingReason {
            Text(reason)
                .font(.footnote)
                .foregroundStyle(colors.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("confirm.missing")
        }
    }

    private var notWorkSheetButton: some View {
        Button(confirmText(.notWork)) {
            model.dismiss(suggestion)
            dismiss()
        }
        .buttonStyle(LHButton.destructiveTertiary)
        .accessibilityIdentifier("confirm.dismiss")
    }

    private var logButton: some View {
        Button {
            let result = model.log(suggestion, edits: edits)
            if result.entryId != nil {
                dismiss()
            } else if case .needsInput(let missing) = result, missing.contains(.plan) {
                openPaywall()
            }
        } label: {
            Text(hours > 0
                 ? String(localized: "confirm.log.hours", defaultValue: "Log \(InboxFormat.hours(hours))", table: "Inbox")
                 : String(localized: "confirm.log", defaultValue: "Log", table: "Inbox"))
                .contentTransition(.numericText(value: hours))
        }
        .buttonStyle(LHButton.primaryGlass)
        .disabled(!missing.isEmpty)
        .accessibilityIdentifier("confirm.log")
    }

    @ViewBuilder private var muteAction: some View {
        if InboxLogic.muteRule(forTitleOf: suggestion) != nil || InboxLogic.muteRule(forCalendarOf: suggestion) != nil {
            Button(confirmText(.muteTitle)) { showMuteOptions = true }
                .buttonStyle(LHButton.tertiary)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("confirm.mute")
        }
    }

    private var nothingCountsLine: some View {
        Text(confirmText(.nothingCounts))
            .font(.footnote)
            .foregroundStyle(colors.textSecondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .accessibilityIdentifier("confirm.nothingCounts")
    }

    private var missingReason: String? {
        let missing = missing
        guard !missing.isEmpty else { return nil }
        var parts: [String] = []
        // A disabled Log always has its reason (r4 ruling). Missing hours are asked for here, once;
        // the hours field's label is a plain "Hours", not a second question.
        if missing.contains(.hours) { parts.append(confirmText(.partHours)) }
        if missing.contains(.property) { parts.append(model.properties.isEmpty ? confirmText(.partPropertyAdd) : confirmText(.partProperty)) }
        if missing.contains(.category) { parts.append(confirmText(.partCategory)) }
        let person = missing.contains(.person) ? confirmText(.partPerson) : nil
        guard !parts.isEmpty else { return person }
        let add = String(localized: "confirm.missing", defaultValue: "Add \(ListFormatter.localizedString(byJoining: parts)) to log this.", table: "Inbox")
        guard let person else { return add }
        return String(localized: "confirm.missing.andPerson", defaultValue: "\(add) \(person)", table: "Inbox",
                      comment: "Two sentences: what to add, then the spouse-hours line")
    }

    private func mute(_ rule: CaptureMuteRule) {
        model.mute(suggestion, rule: rule)
        dismiss()
    }
}

// MARK: - Notice

/// One line of "know this before you log it": a glyph in the intent ink, a `.subheadline.semibold`
/// title in `textPrimary` (intent inks fail AA as small text on their own wash), and one sentence.
/// Inner surface (radius 12) on the intent's wash.
private struct ConfirmNotice: View {
    enum Tone { case caution, informational }

    let symbol: String
    let tone: Tone
    let title: String
    let message: String

    @Environment(\.colorScheme) private var colorScheme
    private var colors: AdaptiveColors { AdaptiveColors(colorScheme: colorScheme) }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.body)
                .foregroundStyle(tone == .caution ? colors.caution : colors.informational)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(colors.textPrimary)
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(LHMetrics.cardPadding)
        .background(tone == .caution ? colors.cautionSurface : colors.informationalSurface,
                    in: RoundedRectangle(cornerRadius: LHMetrics.innerRadius, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Strings

private enum ConfirmText {
    case notePlaceholder, noteLabel, muteTitle, muteCalendar, cancel, muteMessage
    case mightTitle, mightBody, notSureTitle, notSureBody
    case hoursLabel, hoursA11y, property, category, date, choose, who, me, spouse
    case unlockRental, keep, notWork, nothingCounts, partHours, partProperty, partPropertyAdd, partCategory, partPerson
}

private func confirmText(_ key: ConfirmText) -> String {
    switch key {
    case .notePlaceholder: return String(localized: "confirm.note.placeholder", defaultValue: "Add a note (optional)", table: "Inbox")
    case .noteLabel: return String(localized: "confirm.note.label", defaultValue: "Notes", table: "Inbox")
    case .muteTitle: return String(localized: "confirm.mute", defaultValue: "Don’t suggest events like this", table: "Inbox")
    case .muteCalendar: return String(localized: "confirm.mute.calendar", defaultValue: "Everything from this calendar", table: "Inbox")
    case .cancel: return String(localized: "confirm.cancel", defaultValue: "Cancel", table: "Inbox")
    case .muteMessage: return String(localized: "confirm.mute.message", defaultValue: "We stop suggesting them. Hours you already logged stay.", table: "Inbox")
    case .mightTitle: return String(localized: "confirm.might.title", defaultValue: "Might already be logged", table: "Inbox")
    case .mightBody: return String(localized: "confirm.might.body", defaultValue: "You have hours around this time. Check Records so it isn’t counted twice.", table: "Inbox")
    case .notSureTitle: return String(localized: "confirm.notSure.title", defaultValue: "Not sure this is rental work", table: "Inbox")
    case .notSureBody: return String(localized: "confirm.notSure.body", defaultValue: "Log it only if it was work on a rental.", table: "Inbox")
    case .hoursLabel: return String(localized: "confirm.hours.label", defaultValue: "Hours", table: "Inbox")
    case .hoursA11y: return String(localized: "confirm.hours.a11y", defaultValue: "Hours", table: "Inbox")
    case .property: return String(localized: "confirm.property", defaultValue: "Property", table: "Inbox")
    case .category: return String(localized: "confirm.category", defaultValue: "Category", table: "Inbox")
    case .date: return String(localized: "confirm.date", defaultValue: "Date", table: "Inbox")
    case .choose: return String(localized: "confirm.choose", defaultValue: "Choose", table: "Inbox")
    case .who: return String(localized: "confirm.who", defaultValue: "Who did the work", table: "Inbox")
    case .me: return String(localized: "confirm.me", defaultValue: "Me", table: "Inbox")
    case .spouse: return String(localized: "confirm.spouse", defaultValue: "Spouse", table: "Inbox")
    case .unlockRental: return String(localized: "confirm.unlockRental", defaultValue: "Unlock Pro to add a rental", table: "Inbox")
    case .keep: return String(localized: "confirm.keep", defaultValue: "Keep it in my inbox", table: "Inbox")
    case .notWork: return String(localized: "inbox.row.notWork", defaultValue: "Not rental work", table: "Inbox")
    case .nothingCounts: return String(localized: "confirm.nothingCounts", defaultValue: "Nothing counts until you log it.", table: "Inbox")
    case .partHours: return String(localized: "confirm.part.hours", defaultValue: "how long you worked", table: "Inbox",
                                   comment: "Fills 'Add %@ to log this.': Add how long you worked to log this.")
    case .partProperty: return String(localized: "confirm.part.property", defaultValue: "a property", table: "Inbox")
    case .partPropertyAdd: return String(localized: "confirm.part.propertyAdd", defaultValue: "a property (add one in Rentals)", table: "Inbox")
    case .partCategory: return String(localized: "confirm.part.category", defaultValue: "a category", table: "Inbox")
    case .partPerson: return String(localized: "confirm.part.person", defaultValue: "Spouse hours are off. Pick Me, or turn them on in Settings.", table: "Inbox")
    }
}

// MARK: - Which rental?

/// "Which rental?" while the free plan is full: the user's rental, then the `.row` lock for a new
/// one. Picking the rental they have logs it there; "Unlock Pro" opens the paywall.
struct LimitRentalPicker: View {
    let properties: [RentalProperty]
    let selected: UUID?
    var onPick: (UUID) -> Void
    var onUnlock: () -> Void
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss
    private var colors: AdaptiveColors { AdaptiveColors(colorScheme: colorScheme) }

    var body: some View {
        LHSheet(String(localized: "limitPicker.title", defaultValue: "Which rental?", table: "Inbox"), onClose: { dismiss() }) {
            LHRowGroup {
                ForEach(properties) { property in
                    Button { onPick(property.id) } label: {
                        LHRow.Browse(title: property.name, meta: property.address.isEmpty ? nil : property.address,
                                     showsChevron: false, leading: { LHRowGlyph(systemImage: "house", tint: .action) })
                            .overlay(alignment: .trailing) {
                                if property.id == selected {
                                    Image(systemName: "checkmark")
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(colors.action)
                                        .padding(.trailing, 16)
                                        .accessibilityHidden(true)
                                }
                            }
                    }
                    .buttonStyle(LHButton.press)
                    .accessibilityAddTraits(property.id == selected ? .isSelected : [])
                    .accessibilityIdentifier("limitPicker.property")
                    LHDivider(leadingInset: LHRow.browseDividerInset)
                }
                LockedPreview(
                    size: .row,
                    entry: .inboxLimit,
                    line: ProGate.lockLine(.inboxLimit),
                    keeps: ProGate.keepsLine(.inboxLimit, firstPropertyName: properties.first?.name),
                    onUnlock: onUnlock
                ) {
                    HStack(spacing: 12) {
                        Image(systemName: "plus")
                            .font(.body)
                            .foregroundStyle(colors.textSecondary)
                            .frame(width: 36, height: 36)
                            .background(colors.backgroundTertiary, in: RoundedRectangle(cornerRadius: LHMetrics.innerRadius, style: .continuous))
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(String(localized: "limitPicker.new", defaultValue: "Add a new rental", table: "Inbox"))
                                .font(.body)
                                .foregroundStyle(colors.textPrimary)
                            Text(String(localized: "limitPicker.newMeta", defaultValue: "From your calendar", table: "Inbox"))
                                .font(.subheadline)
                                .foregroundStyle(colors.textSecondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(LHRow.insets)
                    .frame(minHeight: LHMetrics.rowMinHeight)
                }
            }
        }
        .background(colors.backgroundSecondary)
        .accessibilityIdentifier("limitPicker")
    }
}

/// The caution outline Log time uses for a guessed value (`LogDetailRows` "caution ring").
private struct GuessOutline: ViewModifier {
    let isGuess: Bool
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .overlay {
                if isGuess {
                    RoundedRectangle(cornerRadius: LHMetrics.innerRadius, style: .continuous)
                        .strokeBorder(AdaptiveColors(colorScheme: colorScheme).caution, lineWidth: 1.5)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .accessibilityHint(isGuess ? String(localized: "confirm.guess.hint", defaultValue: "Best guess. Check it.", table: "Inbox") : "")
    }
}
