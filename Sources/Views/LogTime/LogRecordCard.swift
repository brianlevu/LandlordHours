import SwiftUI

// MARK: - Log time v2 "Beam": the entry screen and the record card
//
// Approved design A1 Beam (Brian, 2026-10-27; design/log-time-v2 @ 34ba73de, LogV2R4Beam).
//
//   Entry   one calm screen on the page colour: the white "What did you do?" field with the mic inside,
//           "Log again" rows (each led by the rental's house, D3), "Start a timer", and "Enter details
//           yourself" as the one tertiary.
//   Card    when the note is done (Next, return, focus leaving the field, voice stopping, a "Log
//           again" row, or the manual door) the field grows into ONE white card, the sheet's hero:
//             - the note read back once as a Fraunces sentence with a pencil (the duration phrase
//               dropped; tap it to edit, the card shrinks back into the field),
//             - one footnote naming what was assumed ("Not in your note: You, Today."),
//             - the duration as the hero numeral, the beam, and the 30m · 1h · 2h · 4h presets,
//             - the rental's own house and "Pine Cabin · 59 → 60 of 100h",
//             - rental, work, who and day as quiet menus (they wrap evenly; never one orphan).
//           The note is shown once: the field while typing, the sentence after (H-L2). The field
//           and the card are one surface (`matchedGeometryEffect` "surface"), so there is no
//           crossfade over text.
//   Needs you   only the missing thing asks. No rental: "Which rental?" with the houses, the duration
//           collapsed to its numerals. No time: "0 h 00 m" in the quiet ink, "How long did it take?",
//           and the beam ready. Beam never assumes hours (D1).
//
// The timer's review and a recovered timer keep 2.2's rows (the timer is out of scope); the first
// log with no rentals keeps its name field and rows too.

extension LogTimeSheet {
    /// Log time's own entry (not the timer review, not the first rental, not a care row).
    ///
    /// A care row (2.3 care plan, shipped) keeps the rows it shipped with: How long starts empty and
    /// the person's own-history chips sit under it (`LogDetailRows.careChips`). Beam has no place for
    /// the chips yet, so the care route stays on the rows until that design lands (2.4 merge).
    var usesBeam: Bool {
        if case .care = route { return false }
        return mode == .log && !isFirstRun
    }

    var rentalNeeded: Bool {
        guard !properties.isEmpty else { return false }
        guard let id = form.propertyId else { return true }
        return !properties.contains { $0.id == id }
    }

    var hoursNeeded: Bool { form.hours <= 0 }

    /// The card's one tertiary ("Receipt or photo").
    var receiptShown: Bool { !manual || !form.trimmedNote.isEmpty }
    /// §1.20: below AX the tertiary is pinned above the primary, so it never scrolls under the
    /// footer's fade (gate r3: at XXL and XXXL it faded to 2.6:1). At AX it scrolls with the card.
    var receiptPinned: Bool { receiptShown && !isAX }

    var selectedProperty: RentalProperty? { properties.first { $0.id == form.propertyId } }

    // MARK: Content

    @ViewBuilder var beamContent: some View {
        if cardShown {
            VStack(alignment: .leading, spacing: 16) {
                recordCard
                    .modifier(LogMatched(id: "surface", namespace: beamSpace, enabled: !reduceMotion))
                    .transition(reduceMotion ? .opacity : .identity)
                if receiptShown && !receiptPinned { receiptRow }
            }
        } else {
            entryScreen
        }
    }

    // MARK: Entry

    var entryScreen: some View {
        VStack(alignment: .leading, spacing: LHMetrics.sectionGap) {
            VStack(alignment: .leading, spacing: 8) {
                captureField
                    .modifier(LogMatched(id: "surface", namespace: beamSpace, enabled: !reduceMotion))
                    .transition(reduceMotion ? .opacity : .identity)
                if showVoiceIntro { voiceIntro.transition(arrive) }
                if voice.permissionDenied { deniedLine }
                if form.note.isEmpty && !isListening && !showVoiceIntro {
                    Text(lt("Try \u{201C}fixed the sink at Pine Cabin, 1 hour\u{201D}"))
                        .font(.footnote)
                        .foregroundStyle(colors.textSecondary)
                        .padding(.horizontal, 4)
                        .accessibilityIdentifier("log.hint")
                }
            }
            if !isListening && !showVoiceIntro {
                VStack(alignment: .leading, spacing: LHMetrics.sectionGap) {
                    if !recents.isEmpty {
                        if LogBeamOptions.logAgainAsRows { logAgainRows } else { recentsView }
                    }
                    LHRowGroup {
                        LHRow.Browse(title: lt("Start a timer"), meta: lt("Log it when you stop"), systemImage: "timer",
                                     action: openTimer)
                            .accessibilityHint(lt("Starts a timer instead of logging time you already did."))
                            .accessibilityIdentifier("log.startTimer")
                    }
                    // At AX sizes the sheet pins only its primary; the door scrolls with the body (§1.20).
                    if isAX && form.note.isEmpty { enterDetailsButton.frame(maxWidth: .infinity) }
                }
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    var captureField: some View {
        LHCaptureField(
            placeholder: lt("What did you do?"),
            text: $form.note,
            isListening: isListening,
            level: voice.inputLevel,
            micDenied: voice.permissionDenied,
            labels: .init(field: lt("Note"), listening: lt("Listening"), mic: lt("Say it instead"),
                          stop: lt("Stop listening"), micOffHint: lt("Microphone is off in Settings")),
            focus: $noteFocused,
            onSubmit: submitNote,
            onMic: micTapped
        )
    }

    /// "Log again": the user's own recent (rental, kind, hours), each led by that rental's house.
    var logAgainRows: some View {
        VStack(alignment: .leading, spacing: LHMetrics.headerToContent) {
            LHSectionHeader(lt("Log again"))
            LHRowGroup {
                ForEach(Array(recents.prefix(2).enumerated()), id: \.element.id) { index, recent in
                    if index > 0 { LHDivider(leadingInset: 72) }
                    LHRow.Browse(title: recentTitle(recent), value: LogTimeFormat.hours(recent.hours),
                                 action: { useRecent(recent) }) {
                        LHThumb.row(houseStage(recent.propertyId), lit: litToday(recent.propertyId))
                    }
                    .accessibilityLabel(lt("\(recentTitle(recent)), \(LHFormat.spokenHours(recent.hours))"))
                    .accessibilityIdentifier("log.recent")
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("log.recents")
    }

    func recentTitle(_ recent: LogRecent) -> String {
        let name = properties.first { $0.id == recent.propertyId }?.name ?? ""
        return lt("\(recent.category.inboxLabel) at \(name)")
    }

    // MARK: The house figures

    var houseGoal: HouseGoal { viewModel.houseGoal }
    var houseYear: Int { Calendar.current.component(.year, from: Date()) }

    func houseHours(_ id: UUID) -> Double { viewModel.propertyCountableHours(id, goal: houseGoal, year: houseYear) }

    func houseStage(_ id: UUID) -> CraftStage { CraftStage.stage(hours: houseHours(id), goal: houseGoal.targetHours) }

    func litToday(_ id: UUID) -> Bool {
        TodayWindowState.loggedToday(entries: viewModel.timeEntries, rentalIDs: [id], now: InboxClock.now())
    }

    /// What this log would do to the rental's house, before it is saved.
    var cardProgress: LogHouseProgress? {
        guard let id = form.propertyId, !rentalNeeded else { return nil }
        let before = houseHours(id)
        let added = LogHouseProgress.countedHours(hours: form.hours, category: form.category,
                                                  participant: form.participantToSave(spouseTracking: spouseTracking),
                                                  date: form.date, goal: houseGoal,
                                                  repsParticipant: GoalManager.shared.repsParticipant,
                                                  spouseJointly: viewModel.tracksSpouseJointly, year: houseYear)
        return LogHouseProgress(before: before, after: before + added, goal: houseGoal.targetHours)
    }

    // MARK: The record card

    var recordCard: some View {
        VStack(spacing: 8) {
            readBack
            footnoteLine
            if showsFreeLine {
                Text(lt("Free covers one rental. Your hours here stay free."))
                    .font(.footnote)
                    .foregroundStyle(colors.textSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("log.freeLine")
            }
            if rentalNeeded { rentalQuestion.id("log.block.rental") }
            durationBlock.id("log.block.hours")
            houseRow
            menuRow
            if !form.countsTowardHours, let category = form.category { notCountedNote(category) }
        }
        .padding(LHMetrics.cardPadding)
        .frame(maxWidth: .infinity)
        .background(colors.backgroundSecondary, in: RoundedRectangle(cornerRadius: LHMetrics.cardRadius, style: .continuous))
        .overlay {
            if colorScheme == .dark {
                RoundedRectangle(cornerRadius: LHMetrics.cardRadius, style: .continuous)
                    .strokeBorder(colors.border, lineWidth: LHMetrics.hairline)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("log.card")
    }

    var readBackSentence: String {
        if form.trimmedNote.isEmpty, let recent = usedRecent { return lt("\(recentTitle(recent)).") }
        return LogReadBack.sentence(note: form.note, fallback: lt("Your details."))
    }

    /// The note, once: read back in Fraunces, the pencil kept on the last word's line (a no-break
    /// space glues them; critic fix 4). Tap to edit: the card shrinks back into the field.
    var readBack: some View {
        let sentence = readBackSentence
        return Button(action: editNote) {
            (Text(sentence)
                .font(LHFont.fraunces(.title))
                .tracking(-0.3)
                .foregroundStyle(colors.textPrimary)
             + Text(verbatim: "\u{00A0}\u{00A0}")
                .font(LHFont.fraunces(.title))
             + Text(Image(systemName: "pencil"))
                .font(.title3)
                .foregroundStyle(colors.textSecondary))
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(LHButton.press)
        .accessibilityLabel(sentence)
        .accessibilityHint(lt("Edits your note."))
        .accessibilityIdentifier("log.readback")
    }

    /// While Apple's model reads: "Reading your note". Otherwise the one footnote.
    @ViewBuilder var footnoteLine: some View {
        if isReading {
            HStack(spacing: 6) {
                LogSparkle(reading: true)
                Text(lt("Reading your note"))
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(colors.textSecondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("log.reading")
        } else if let line = footnoteText {
            Text(line)
                .font(.footnote)
                .foregroundStyle(colors.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("log.footnote")
        }
    }

    /// Everything the card shows that the note didn't say, in one line.
    var footnoteText: String? {
        var parts: [String] = []
        if let property = selectedProperty, !rentalNeeded, form.provenance(.property) == .defaultValue {
            if properties.count == 1 {
                parts.append(lt("\(property.name) (your only rental)"))
            } else {
                parts.append(form.propertyIsRemembered ? lt("\(property.name) (last used)") : property.name)
            }
        }
        if let category = form.category, form.provenance(.category) == .remembered {
            parts.append(lt("\(category.inboxLabel) (last used)"))
        }
        if showsWho, form.provenance(.participant) == .defaultValue {
            parts.append(form.participant == .spouse ? lt("Your spouse") : lt("You"))
        }
        if form.provenance(.date) == .defaultValue {
            parts.append(LogTimeFormat.dayWord(form.date))
        }
        let lead: LogFootnote.Lead = manual || form.trimmedNote.isEmpty ? .filledForYou : .notInNote
        return LogFootnote.line(lead: lead, parts: parts)
    }

    /// The free plan is full: say that logging stays free (the rental menu carries the lock).
    var showsFreeLine: Bool { !viewModel.canAddProperty() && !SubscriptionManager.shared.isPro }

    // MARK: Which rental?

    var rentalChoices: [RentalProperty] {
        let ordered = propertiesByRecency
        guard mentioned.count >= 2 else { return ordered }
        let ids = Set(mentioned.map(\.id))
        return mentioned + ordered.filter { !ids.contains($0.id) }
    }

    var rentalQuestion: some View {
        let choices = rentalChoices
        // One row of houses (two at AX); the rest sit in "Another rental".
        let shown = Array(choices.prefix(isAX ? 4 : 3))
        // Three to a row (round 4; two at AX); fewer when a name would not fit its lines at a readable size.
        let perRow = LogTileFit.perRow(shown.map(\.name), width: questionWidth, size: dynamicTypeSize)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(lt("Which rental?")).font(.headline).foregroundStyle(colors.textPrimary)
                LHTag(lt("Needs you"), tone: .caution)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            if mentioned.count >= 2, let hint = form.propertyHint {
                Text(hint)
                    .font(.footnote)
                    .foregroundStyle(colors.textSecondary)
                    .accessibilityIdentifier("log.propertyHint")
            }
            Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                ForEach(Array(stride(from: 0, to: shown.count, by: perRow)), id: \.self) { start in
                    GridRow(alignment: .top) {
                        let end = min(start + perRow, shown.count)
                        ForEach(start..<end, id: \.self) { index in
                            // A short last row's final tile takes the row's empty cells, so no blank
                            // band sits beside it (density D4).
                            rentalTile(shown[index], index: index)
                                .gridCellColumns(index == end - 1 ? perRow - (end - start) + 1 : 1)
                        }
                    }
                }
            }
            if choices.count > shown.count {
                Menu {
                    ForEach(choices.dropFirst(shown.count)) { property in
                        rentalMenuButton(property)
                    }
                } label: {
                    menuLabel(lt("Another rental"))
                }
                .accessibilityIdentifier("log.pick.property.more")
            }
            freeRentalNote(for: choices)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { questionWidth = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("log.rentalQuestion")
    }

    /// The rental tiles' label lines: 2 below AX (where three sit in a row), 4 at AX (two in a row).
    var tileLines: Int { isAX ? 4 : 2 }

    /// 2.3 view-only rentals (free plan): a tap opens the paywall, and after a purchase the rental is
    /// picked. A rental the plan can log at is picked at once.
    func choose(property id: UUID) {
        if viewModel.canLog(at: id) { pick(property: id); return }
        paywall = ProPaywallRequest(context: ProGate.context(for: .logPicker), entry: .logPicker,
                                    onUnlocked: { pick(property: id) })
    }

    /// The 2.3 picker's line under a view-only rental: which rental the free plan logs at.
    @ViewBuilder func freeRentalNote(for shown: [RentalProperty]) -> some View {
        if let free = viewModel.freeRentalName, shown.contains(where: { !viewModel.canLog(at: $0.id) }) {
            Text(String(localized: "picker.locked.meta", defaultValue: "Free plan logs at \(free)", table: "Pricing"))
                .font(.footnote)
                .foregroundStyle(colors.textSecondary)
                .accessibilityIdentifier("log.pick.freeRentalNote")
        }
    }

    /// A rental in a Beam menu: view-only ones carry the lock and open the paywall.
    @ViewBuilder func rentalMenuButton(_ property: RentalProperty) -> some View {
        if viewModel.canLog(at: property.id) {
            Button(property.name) { pick(property: property.id) }
        } else {
            Button { choose(property: property.id) } label: { Label(property.name, systemImage: "lock") }
                .accessibilityValue(String(localized: "picker.locked.value", defaultValue: "View only", table: "Pricing"))
        }
    }

    func rentalTile(_ property: RentalProperty, index: Int) -> some View {
        let locked = !viewModel.canLog(at: property.id)
        return Button { choose(property: property.id) } label: {
            VStack(spacing: 4) {
                RentalTileHouse(stage: houseStage(property.id), lit: false)
                    .frame(width: 64)
                    .accessibilityHidden(true)
                    .overlay(alignment: .topTrailing) {
                        if locked {
                            Image(systemName: "lock.fill")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(colors.textSecondary)
                                .accessibilityHidden(true)
                        }
                    }
                // Every tile reserves the same label block (2 lines, 4 at AX), so the row's tiles are
                // one height whatever the names; a long name shrinks to fit before it truncates.
                Text(property.name)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(colors.textPrimary)
                    .multilineTextAlignment(.center)
                    .lineLimit(tileLines, reservesSpace: true)
                    .minimumScaleFactor(LogTileFit.minimumScale)
                    .allowsTightening(true)
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, alignment: .top)
            .background(colors.backgroundTertiary, in: RoundedRectangle(cornerRadius: LHMetrics.innerRadius, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: LHMetrics.innerRadius, style: .continuous))
        }
        .buttonStyle(LHButton.press)
        .accessibilityLabel(property.name)
        .accessibilityValue(locked ? String(localized: "picker.locked.value", defaultValue: "View only", table: "Pricing") : "")
        .accessibilityIdentifier("log.pick.property.\(index)")
    }

    // MARK: Duration

    var durationBlock: some View {
        VStack(spacing: 4) {
            if hoursNeeded && !rentalNeeded {
                HStack(spacing: 8) {
                    Text(lt("How long did it take?")).font(.headline).foregroundStyle(colors.textPrimary)
                    LHTag(lt("Needs you"), tone: .caution)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("log.hoursQuestion")
            }
            // Fraunces at 84 carries a tall line box; trim it so the numeral sits on the ruler.
            LHDurationNumerals(hours: hoursNeeded ? nil : form.hours, size: rentalNeeded ? 56 : 84,
                               notSetLabel: lt("Time not set"), spokenValue: LHFormat.spokenHours(form.hours))
                .padding(.vertical, isAX ? -8 : (rentalNeeded ? -10 : -14))
                .accessibilityIdentifier("log.numerals")
            if !rentalNeeded {
                LHDurationBeam(hours: max(0, form.hours), label: lt("How long"),
                               spokenValue: hoursNeeded ? lt("Not set") : LHFormat.spokenHours(form.hours),
                               onChange: setBeamHours, onDragEnded: beamDragEnded)
                    // Critic fix 5: at AX the numerals and the ruler get air between them.
                    .padding(.top, isAX ? 16 : 0)
                    .accessibilityIdentifier("log.beam")
                presets
            }
        }
        .frame(maxWidth: .infinity)
    }

    var presets: some View {
        let chips = ForEach([0.5, 1, 2, 4], id: \.self) { (value: Double) in
            let title = LogTimeFormat.hours(value)
            LHChip(title, isSelected: !hoursNeeded && abs(form.hours - value) < 0.01) { setPreset(value) }
                .accessibilityLabel(LHFormat.spokenHours(value))
                .accessibilityIdentifier("log.chip.\(title.replacingOccurrences(of: " ", with: ""))")
        }
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { chips }
            LogChipFlow(spacing: 8) { chips }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("log.presets")
    }

    // MARK: The house

    var houseWidth: CGFloat { isAX ? 120 : 132 }

    @ViewBuilder var houseRow: some View {
        // Once Log is tapped the saved entry is already counted: keep the figures the moment started
        // from (through the card's exit too, so "46 → 47" never flips to "47 → 48" as it fades).
        if let progress = momentProgress ?? cardProgress, let property = selectedProperty {
            let layout = isAX ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
            layout {
                cardHouse(progress)
                if !hoursNeeded {
                    progressText(progress, name: property.name)
                        .font(.subheadline)
                        .foregroundStyle(colors.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("log.progress")
                }
            }
            .frame(maxWidth: .infinity, alignment: hoursNeeded ? .center : .leading)
            .padding(.top, 4)
        }
    }

    /// The card's house. While the house moment plays it has left for the full sheet; its spot holds.
    @ViewBuilder func cardHouse(_ progress: LogHouseProgress) -> some View {
        if playing == .houseMoment {
            Color.clear.frame(width: houseWidth, height: houseWidth * RentalTileHouse.heightRatio)
        } else {
            LHHouseReadback(before: progress.stageBefore, after: progress.stageAfter, celebrating: false, width: houseWidth)
                // The complete stage's roof is cut from the still while the porch roof is in the air.
                .environment(\.houseCut, playing == .smallWin && !reduceMotion && !LogSheetDebug.cutsWholeHouse ? (winCounted ? 0 : 1) : nil)
                #if DEBUG
                .modifier(LogWholeHouseCut(active: LogSheetDebug.cutsWholeHouse && playing == .smallWin && progress.stageBefore == .complete,
                                           landed: winCounted, width: houseWidth))
                #endif
                .modifier(LogMatched(id: "house", namespace: beamSpace, enabled: !reduceMotion))
                .overlay {
                    // The small win: one piece of this house slides into its place (§1.30).
                    if playing == .smallWin {
                        RentalTilePiece(stage: progress.stageBefore, landed: winCounted)
                            .frame(width: houseWidth)
                            .brightness(colorScheme == .dark ? LHHouseReadback.cardNightLift : 0)
                    }
                }
                .accessibilityIdentifier("log.house")
        }
    }

    /// "Pine Cabin · 59 → 60 of 100h. The roof goes on." During the small win the number counts up:
    /// "Pine Cabin · 60 of 100h".
    func progressText(_ progress: LogHouseProgress, name: String) -> some View {
        let before = String(progress.beforeWhole), after = String(progress.afterWhole), goal = String(progress.goalWhole)
        let text: String
        if playing == .smallWin {
            text = lt("\(name) \u{00B7} \(winCounted ? after : before) of \(goal)h")
        } else if progress.crossesStage, let line = LogHouseProgress.stageLine(progress.stageAfter) {
            text = lt("\(name) \u{00B7} \(before) \u{2192} \(after) of \(goal)h. \(line)")
        } else {
            text = lt("\(name) \u{00B7} \(before) \u{2192} \(after) of \(goal)h.")
        }
        return Text(text)
            .contentTransition(.numericText(value: Double(winCounted ? progress.afterWhole : progress.beforeWhole)))
            .animation(reduceMotion ? nil : AppAnimation.count, value: winCounted)
    }

    // MARK: Menus: rental · work · who · day

    var menuRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            LHDivider().padding(.bottom, 4)
            LogEvenFlow(spacing: 16, lineSpacing: 0) {
                if !rentalNeeded, let property = selectedProperty {
                    Menu {
                        ForEach(propertiesByRecency) { item in
                            rentalMenuButton(item)
                        }
                        if viewModel.canAddProperty() {
                            Button {
                                onClose()
                                NotificationCenter.default.post(name: .switchToPropertiesAndOpenAddProperty, object: nil)
                            } label: { Label(lt("Add a rental"), systemImage: "plus") }
                        } else {
                            Button(action: openPaywall) { Label(lt("Add a rental \u{00B7} Pro"), systemImage: "lock.fill") }
                        }
                    } label: { menuLabel(property.name) }
                    .accessibilityLabel(lt("Rental, \(property.name)"))
                    .accessibilityIdentifier("log.property")
                }
                Button { picker = .category } label: {
                    menuLabel(form.category?.inboxLabel ?? lt("Kind of work"), needed: form.category == nil)
                }
                .accessibilityLabel(lt("Kind of work, \(form.category?.inboxLabel ?? lt("not chosen"))"))
                .accessibilityIdentifier("log.category")
                if showsWho {
                    let who = form.participant == .spouse ? lt("Your spouse") : lt("You")
                    Menu {
                        Button(lt("You")) { set(participant: .selfParticipant) }
                        Button(lt("Your spouse")) { set(participant: .spouse) }
                    } label: { menuLabel(who) }
                    .accessibilityLabel(lt("Who, \(who)"))
                    .accessibilityIdentifier("log.who")
                }
                Menu {
                    Button(lt("Today")) { set(date: LogForm.merge(day: Date(), timeOf: form.date)) }
                    Button(lt("Yesterday")) {
                        set(date: LogForm.merge(day: Calendar.current.date(byAdding: .day, value: -1, to: Date()) ?? Date(), timeOf: form.date))
                    }
                    Button(lt("Another day\u{2026}")) { picker = .day }
                } label: { menuLabel(LogTimeFormat.dayWord(form.date)) }
                .accessibilityLabel(lt("Date, \(LogTimeFormat.dateRow(form.date))"))
                .accessibilityIdentifier("log.date")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    func menuLabel(_ title: String, needed: Bool = false) -> some View {
        HStack(spacing: 4) {
            Text(title).multilineTextAlignment(.leading)
            Image(systemName: "chevron.down").font(.caption.weight(.semibold)).accessibilityHidden(true)
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(needed ? colors.cautionText : colors.action)
        .frame(minHeight: LHMetrics.minTap)
        .contentShape(Rectangle())
    }

    // MARK: Actions

    /// The note is done: the field grows into the card and the note is read at once.
    func submitNote() {
        guard usesBeam, !cardShown else { return }
        let text = form.trimmedNote
        noteFocused = false
        guard text.count >= 3 else { return }
        readNote(delay: 0, source: usedVoice ? .voice : .note)
        showCard()
    }

    func showCard() {
        guard !cardShown else { return }
        Analytics.logCardShown(manual: manual, voice: usedVoice)
        withAnimation(reduceMotion ? AppAnimation.reduced : AppAnimation.flow) { cardShown = true }
        UIAccessibility.post(notification: .screenChanged, argument: nil)
    }

    /// The pencil: the card shrinks back into the field, the keyboard comes up.
    func editNote() {
        withAnimation(reduceMotion ? AppAnimation.reduced : AppAnimation.flow) { cardShown = false }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(320))
            noteFocused = true
        }
    }

    /// Focus left the field with a note in it (keyboard Done, a scroll): the card, as for Next.
    func noteFocusChanged(_ focused: Bool) {
        guard usesBeam, !focused, !cardShown else { return }
        Task { @MainActor in
            // Starting the mic, the voice intro, the manual door or a recent take the focus on purpose.
            try? await Task.sleep(for: .milliseconds(150))
            guard !noteFocused, !cardShown, !isListening, !showVoiceIntro, mode == .log,
                  form.trimmedNote.count >= 6 else { return }
            submitNote()
        }
    }

    func setBeamHours(_ hours: Double) {
        form.setHours(hours)
        edited(.hours)
    }

    func beamDragEnded(_ hours: Double) {
        beamDrags += 1
        Analytics.logDurationControl(control: "beam", drags: beamDrags, finalStep: hours)
    }

    func setPreset(_ hours: Double) {
        withAnimation(reduceMotion ? AppAnimation.reduced : AppAnimation.standard) { form.setHours(hours) }
        stepTick += 1
        edited(.hours)
        Analytics.logDurationControl(control: "preset", drags: beamDrags, finalStep: hours)
    }

    func set(participant: Participant) {
        withMotion { form.setParticipant(participant) }
        edited(.participant)
    }
}

// MARK: - Layout and helpers

/// `matchedGeometryEffect`, off under Reduce Motion (crossfades only).
struct LogMatched: ViewModifier {
    let id: String
    let namespace: Namespace.ID
    var enabled = true

    func body(content: Content) -> some View {
        if enabled { content.matchedGeometryEffect(id: id, in: namespace) } else { content }
    }
}

/// The card's menu row (critic fix 3): all on one line when they fit; otherwise the fewest lines,
/// with the items shared out so the lines are as even as they can be. "Today ⌄" never sits alone
/// under a full line.
struct LogEvenFlow: Layout {
    var spacing: CGFloat = 16
    var lineSpacing: CGFloat = 0

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let lines = Self.lines(widths: subviews.map { min($0.sizeThatFits(.unspecified).width, width) }, width: width, spacing: spacing)
        var height: CGFloat = 0
        var maxWidth: CGFloat = 0
        for (i, line) in lines.enumerated() {
            let sizes = line.map { subviews[$0].sizeThatFits(ProposedViewSize(width: min(subviews[$0].sizeThatFits(.unspecified).width, width), height: nil)) }
            height += (sizes.map(\.height).max() ?? 0) + (i > 0 ? lineSpacing : 0)
            maxWidth = max(maxWidth, sizes.map(\.width).reduce(0, +) + spacing * CGFloat(max(0, line.count - 1)))
        }
        return CGSize(width: width.isFinite ? width : maxWidth, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let width = bounds.width
        let lines = Self.lines(widths: subviews.map { min($0.sizeThatFits(.unspecified).width, width) }, width: width, spacing: spacing)
        var y = bounds.minY
        for line in lines {
            var x = bounds.minX
            let sizes = line.map { subviews[$0].sizeThatFits(ProposedViewSize(width: min(subviews[$0].sizeThatFits(.unspecified).width, width), height: nil)) }
            let lineHeight = sizes.map(\.height).max() ?? 0
            for (k, index) in line.enumerated() {
                subviews[index].place(at: CGPoint(x: x, y: y + (lineHeight - sizes[k].height) / 2),
                                      proposal: ProposedViewSize(width: sizes[k].width, height: sizes[k].height))
                x += sizes[k].width + spacing
            }
            y += lineHeight + lineSpacing
        }
    }

    /// Splits `widths` (in order) into the fewest lines that fit `width`, choosing the split whose
    /// longest line is shortest (so the lines are as even as possible).
    static func lines(widths: [CGFloat], width: CGFloat, spacing: CGFloat) -> [[Int]] {
        let n = widths.count
        guard n > 0 else { return [] }
        func lineWidth(_ a: Int, _ b: Int) -> CGFloat { widths[a..<b].reduce(0, +) + spacing * CGFloat(b - a - 1) }
        // The fewest lines (greedy).
        var count = 1, run: CGFloat = 0
        for (i, w) in widths.enumerated() {
            let next = i == 0 || run == 0 ? w : run + spacing + w
            if next > width && run > 0 { count += 1; run = w } else { run = next }
        }
        guard count > 1 else { return [Array(0..<n)] }
        // Among the splits into `count` lines that fit, the one whose longest line is shortest.
        var best: (worst: CGFloat, breaks: [Int])?
        func search(start: Int, left: Int, breaks: [Int], worst: CGFloat) {
            if left == 1 {
                let w = lineWidth(start, n)
                guard w <= width || n - start == 1 else { return }
                let total = max(worst, w)
                if best == nil || total < best!.worst - 0.5 { best = (total, breaks) }
                return
            }
            guard start < n - left + 1 else { return }
            for end in (start + 1)...(n - left + 1) {
                let w = lineWidth(start, end)
                if w > width && end - start > 1 { break }
                search(start: end, left: left - 1, breaks: breaks + [end], worst: max(worst, w))
            }
        }
        search(start: 0, left: count, breaks: [], worst: 0)
        guard let breaks = best?.breaks else {
            return widths.indices.map { [$0] }
        }
        var out: [[Int]] = []
        var start = 0
        for end in breaks + [n] {
            out.append(Array(start..<end))
            start = end
        }
        return out
    }
}
