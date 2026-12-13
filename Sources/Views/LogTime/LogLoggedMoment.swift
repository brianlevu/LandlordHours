import SwiftUI

// MARK: - Log time v2 "Beam": after Log, before the toast
//
// Brian's decision (2026-10-27, restated 2026-12-12) and the round-4 critic's fix 6:
//   - A log that does NOT cross a stage gets a small win of about 1 s on the card: the hours count up
//     ("59 → 60 of 100h"), one timber piece slides in, and the Log button says "Logged 1h".
//   - A log that crosses a stage gets the full house moment: the house grows from its spot in the
//     card (one matched move, no crossfade at the start) to 78% of the width (≤ 340pt), the next
//     stage fades in (`stageFade`), the windows light (`windows` 0.40, after 0.25 s), and the Fraunces
//     line "Logged 1h at Pine Cabin." with the stage line under it. It holds, then the sheet closes
//     and the toast shows (1.9 s in all, ≤ 2.5 s).
//   - A tap anywhere skips either one (it counts as seen: the end state is on screen).
//   - Reduce Motion: the sheet plays no moment; it closes with the toast and Today plays its own
//     quiet change (coordinator r2 D6 contract).
//   - Today must not replay what the sheet fully showed (D6): only when the moment reaches its end
//     state (or is skipped by a tap) is the rental's page marked seen in `HouseSeenLedger`. A swipe
//     away mid-moment or backgrounding marks nothing, so Today plays it. Undo reverts the mark.
//   - The toast (with Undo) always shows, however the moment ends.

/// The toast that waits for the moment to end.
struct LogPendingToast {
    let message: String
    let undo: (() -> Void)?
}

extension LogTimeSheet {
    /// Plays the moment for this save, or closes at once when there is none.
    func finishLogged(_ message: String, undo: (() -> Void)?, progress: LogHouseProgress?, rentalID: UUID?) {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        guard usesBeam, !reduceMotion, let moment = LogMoment.choose(progress: progress), let progress else {
            onClose()
            AppToastCenter.shared.show(message, kind: .success, undo: undo)
            return
        }
        noteFocused = false
        pendingToast = LogPendingToast(message: message, undo: undo)
        momentProgress = progress
        momentRentalID = rentalID
        UIAccessibility.post(notification: .announcement, argument: message)
        switch moment {
        case .houseMoment:
            withAnimation(AppAnimation.flow) { playing = .houseMoment }
            Task { @MainActor in
                // The house has grown; now the next stage and the windows.
                try? await Task.sleep(for: .milliseconds(300))
                guard !LogSheetDebug.holdsFirstBeat else { return }
                momentLit = true
                momentEndLit = true
            }
        case .smallWin:
            playing = .smallWin
            // The complete stage cuts the porch roof off the still while its piece is in the air: start
            // the drop on the next frame, so the roofless house never shows as a beat of its own.
            let lead = progress.stageBefore == .complete ? 16 : 60
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(lead))
                guard !LogSheetDebug.holdsFirstBeat else { return }
                winCounted = true
                // The piece lands on the 0.30 s flow; its shadow settles 0.15 + 0.15 s after.
                try? await Task.sleep(for: .milliseconds(300))
                momentEndLit = true
            }
        }
        guard !LogSheetDebug.holdsMoment else { return }
        momentTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(moment.duration))
            guard !Task.isCancelled else { return }
            endMoment(.completed)
        }
    }

    /// The moment is over: completed, skipped by a tap, swiped away or backgrounded. The toast with
    /// Undo always shows; the rental's page is marked seen only when the end state was on screen.
    func endMoment(_ ending: LogSeenMark.Ending) {
        guard let toast = pendingToast else { return }
        pendingToast = nil
        momentTask?.cancel()
        var undo = toast.undo
        if LogSeenMark.shouldMark(ending, momentShown: true, endStateLit: momentEndLit), let id = momentRentalID,
           let mark = viewModel.markLogMomentSeen(rentalID: id) {
            let entryUndo = undo
            undo = {
                entryUndo?()
                mark.revert(ledger: HouseSeenLedger())
            }
        }
        if ending != .dismissed { onClose() }
        AppToastCenter.shared.show(toast.message, kind: .success, undo: undo)
    }

    /// The full house moment over the sheet.
    @ViewBuilder var momentLayer: some View {
        if playing == .houseMoment, let progress = momentProgress {
            ZStack {
                colors.background
                    .ignoresSafeArea()
                    .transition(.opacity)
                GeometryReader { geo in
                    VStack(spacing: 16) {
                        Spacer(minLength: 0)
                        LHHouseReadback(before: progress.stageBefore, after: progress.stageAfter, celebrating: momentLit,
                                        // The art fills ~0.86 of this width: 0.92 puts the house at
                                        // ~36% of the window's height on iPhone 17 Pro (§1.30 band).
                                        width: min(geo.size.width * 0.92, 372))
                            .modifier(LogMatched(id: "house", namespace: beamSpace, enabled: !reduceMotion))
                            .transition(reduceMotion ? .opacity : .identity)
                        VStack(spacing: 6) {
                            Text(lt("Logged \(LogTimeFormat.hours(form.hours)) at \(selectedProperty?.name ?? "")."))
                                .font(LHFont.fraunces(.title))
                                .foregroundStyle(colors.textPrimary)
                            if let line = LogHouseProgress.stageLine(progress.stageAfter) {
                                Text(line)
                                    .font(.body)
                                    .foregroundStyle(colors.textSecondary)
                            }
                        }
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, LHMetrics.gutter)
                        .opacity(momentLit ? 1 : 0)
                        .animation(reduceMotion ? AppAnimation.reduced : AppAnimation.reveal, value: momentLit)
                        Spacer(minLength: 0)
                        Spacer(minLength: 0)
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { endMoment(.skipped) }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityHint(lt("Closes Log time."))
            .accessibilityIdentifier("log.houseMoment")
        } else if playing == .smallWin {
            // The win plays on the card; a tap anywhere skips it.
            Color.clear
                .contentShape(Rectangle())
                .ignoresSafeArea()
                .onTapGesture { endMoment(.skipped) }
                .accessibilityIdentifier("log.smallWin")
        }
    }
}

extension AppViewModel {
    /// D6: the Log time sheet fully showed this rental's house change, so Today must not replay it.
    /// Marks the live state of the rental's own page only (the one the sheet showed; never "All
    /// rentals"), with the figures Today's hero draws (`TodayFocusList`, `TodayWindowState`).
    /// Returns the mark so Undo can revert it.
    @discardableResult
    func markLogMomentSeen(rentalID: UUID, ledger: HouseSeenLedger = HouseSeenLedger()) -> LogSeenMark? {
        let year = Calendar.current.component(.year, from: Date())
        let goal = houseGoal
        let rentals = properties.map {
            TodayFocusList.Rental(id: $0.id, name: $0.name, hours: propertyCountableHours($0.id, goal: goal, year: year))
        }
        guard let focus = TodayFocusList.make(rentals: rentals, goal: goal.targetHours, allRentalsName: "")
            .first(where: { $0.rentalID == rentalID }) else { return nil }
        let lit = TodayWindowState.loggedToday(entries: timeEntries, rentalIDs: focus.rentalIDs, now: InboxClock.now())
        return LogSeenMark.mark(HouseSeenState(stage: focus.stage, lit: lit, hours: focus.hours),
                                focus: focus.id, year: year, ledger: ledger)
    }
}
