import SwiftUI

// MARK: - Log time parts kept from 2.0: the timer card, the voice intro flag

/// The running timer, on the sheet: the clock is the hero numeral (like the Clock app's timer), with
/// the rental above it and what it is for under it, centred and bare (no card around a hero, §1.10).
/// The Stop button is the sheet's one `.primary`, pinned at the foot (`timer.stop`). The clock reads
/// the rental's name the way the Live Activity does.
struct LiveTimerCard: View {
    let property: RentalProperty?
    let category: ActivityCategory
    let start: Date

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize
    private var colors: AdaptiveColors { AdaptiveColors(colorScheme: colorScheme) }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let elapsed = min(context.date.timeIntervalSince(start), TimerReviewMath.cap)
            VStack(alignment: .center, spacing: 8) {
                Text(property?.name ?? lt("Timer"))
                    .font(.headline)
                    .foregroundStyle(colors.textPrimary)
                    .multilineTextAlignment(.center)
                    // D7: two lines below AX; at AX the name wraps as far as it needs.
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                Text(LogTimeFormat.clock(elapsed))
                    .lhHeroNumberFont()
                    .foregroundStyle(colors.textPrimary)
                    .contentTransition(.numericText(countsDown: false))
                    .animation(LogSheetDebug.state == nil ? AppAnimation.standard : nil, value: Int(elapsed))
                    .accessibilityLabel(lt("Running for \(LHFormat.spokenHours(elapsed / 3600))"))
                    .accessibilityIdentifier("timer.clock")
                Text(lt("\(category.inboxLabel) \u{00B7}\u{00A0}started \(LogTimeFormat.clockTime(start))"))
                    .font(.subheadline)
                    .foregroundStyle(colors.textSecondary)
                    .multilineTextAlignment(.center)
            }
            // D9: 16 inside the block.
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("timer.card")
    }
}

/// "Talk like you'd tell a friend" shows once, before the system asks.
enum LogVoiceIntro {
    private static var key: String { UserScope.key("LandlordHours.voiceIntroSeen") }
    static var seen: Bool { UserDefaults.standard.bool(forKey: key) }
    static func markSeen() { UserDefaults.standard.set(true, forKey: key) }
}

extension AppViewModel {
    /// Stops the running timer into a draft the review (and Today's draft card) can log.
    /// The draft is stored before the timer ends, so nothing is lost if the app dies here.
    @discardableResult
    func stopTimerIntoDraft(now: Date = Date()) -> StoppedTimerDraft? {
        guard isTimerRunning, let start = timerStartTime, let propertyId = timerPropertyId else { return nil }
        let draft = StoppedTimerDraft(elapsed: now.timeIntervalSince(start), propertyId: propertyId, category: timerCategory,
                                      startDate: start, participant: .selfParticipant, notes: "")
        StoppedTimerDraftStore.save(draft)
        cancelTimer()
        return draft
    }
}
