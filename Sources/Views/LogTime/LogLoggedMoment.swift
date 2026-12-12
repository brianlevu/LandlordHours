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
//   - A tap anywhere skips either one. Reduce Motion: crossfades only.
//   - Today must not play the same change again on return (D6): the sheet marks the house state
//     it showed as seen in Today's reveal ledger (`HouseSeenLedger`).

/// The toast that waits for the moment to end.
struct LogPendingToast {
    let message: String
    let undo: (() -> Void)?
}

extension LogTimeSheet {
    /// Plays the moment for this save, or closes at once when there is none.
    func finishLogged(_ message: String, undo: (() -> Void)?, progress: LogHouseProgress?, rentalID: UUID?) {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        guard usesBeam, let moment = LogMoment.choose(progress: progress), let progress else {
            onClose()
            AppToastCenter.shared.show(message, kind: .success, undo: undo)
            return
        }
        noteFocused = false
        pendingToast = LogPendingToast(message: message, undo: undo)
        momentProgress = progress
        if let rentalID { viewModel.markLogMomentSeen(rentalID: rentalID) }
        UIAccessibility.post(notification: .announcement, argument: message)
        switch moment {
        case .houseMoment:
            withAnimation(reduceMotion ? AppAnimation.reduced : AppAnimation.flow) { playing = .houseMoment }
            Task { @MainActor in
                // The house has grown; now the next stage and the windows.
                try? await Task.sleep(for: .milliseconds(reduceMotion ? 150 : 300))
                momentLit = true
            }
        case .smallWin:
            playing = .smallWin
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(60))
                winCounted = true
            }
        }
        guard !LogSheetDebug.holdsMoment else { return }
        momentTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(moment.duration))
            guard !Task.isCancelled else { return }
            endMoment()
        }
    }

    /// The moment is over (or skipped): close, then the toast with Undo.
    func endMoment() {
        guard let toast = pendingToast else { return }
        pendingToast = nil
        momentTask?.cancel()
        onClose()
        AppToastCenter.shared.show(toast.message, kind: .success, undo: toast.undo)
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
                                        width: min(geo.size.width * 0.78, 340))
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
            .onTapGesture { endMoment() }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityHint(lt("Closes Log time."))
            .accessibilityIdentifier("log.houseMoment")
        } else if playing == .smallWin {
            // The win plays on the card; a tap anywhere skips it.
            Color.clear
                .contentShape(Rectangle())
                .ignoresSafeArea()
                .onTapGesture { endMoment() }
                .accessibilityIdentifier("log.smallWin")
        }
    }
}

extension AppViewModel {
    /// D6: the Log time sheet just showed this rental's house change, so Today must not replay it.
    /// Marks the live state of the rental's page and of "All rentals" as seen (the same figures
    /// Today's hero draws: `TodayFocusList`, `TodayWindowState`).
    func markLogMomentSeen(rentalID: UUID, ledger: HouseSeenLedger = HouseSeenLedger()) {
        let year = Calendar.current.component(.year, from: Date())
        let goal = houseGoal
        let rentals = properties.map {
            TodayFocusList.Rental(id: $0.id, name: $0.name, hours: propertyCountableHours($0.id, goal: goal, year: year))
        }
        for focus in TodayFocusList.make(rentals: rentals, goal: goal.targetHours, allRentalsName: "")
        where focus.rentalID == rentalID || focus.rentalID == nil {
            let lit = TodayWindowState.loggedToday(entries: timeEntries, rentalIDs: focus.rentalIDs, now: InboxClock.now())
            ledger.markSeen(HouseSeenState(stage: focus.stage, lit: lit, hours: focus.hours), focus: focus.id, year: year)
        }
    }
}
