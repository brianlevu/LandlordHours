import SwiftUI
import Foundation

// MARK: - Log time v2 "Beam": the record card's rules, kept out of the view so they are unit-tested
//
// Approved design: A1 Beam (Brian, 2026-10-27; design/log-time-v2 @ 34ba73de). Build map:
// AgentScratch/landlordhours/2026-12-12/beam-build-map.md.

/// Owner decisions still open on 2026-12-12. Each is one switch, so a ruling flips it cheaply.
enum LogBeamOptions {
    /// D3: "Log again" is a row group, each row led by the rental's house (Beam). false = the 2.2
    /// one-line "Recent" chip strip.
    static let logAgainAsRows = true
    /// D5: the Log button names the rental ("Log 1h at Pine Cabin", production). false = Beam's "Log 1h".
    static let logButtonNamesRental = true
    /// D7: the 2.3 scaffold's task-sheet header (Fraunces, `.lhSheetScreen`). false = the SF header
    /// the Beam frames drew (`.detail` style).
    static let scaffoldTaskHeader = true
}

// MARK: Read-back

/// The note read back once, as one sentence, with the duration phrase dropped: the numerals say it.
enum LogReadBack {
    private static let number = #"(?:\d+(?:[.,]\d+)?|\d+:\d{2}|a|an|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|a\s+couple(?:\s+of)?|a\s+few|couple(?:\s+of)?|few)"#
    private static let hourWord = #"(?:hours?|hrs?|h)"#
    private static let minuteWord = #"(?:minutes?|mins?|m)"#
    private static let lead = #"(?:(?:for|about|around|roughly|approximately|approx\.?|maybe|took|took\s+me|it\s+took|like|nearly|almost|over|just\s+over|just\s+under|under)\s+)*"#

    /// Every duration phrase the reader understands: "1 hour", "about 2 hours", "1h 30m", "90 minutes",
    /// "half an hour", "an hour and a half", "took about an hour".
    private static var pattern: String {
        let half = #"(?:half\s+an?\s+hour|a\s+half\s+hour|an?\s+hour\s+and\s+a\s+half|"# + number + #"\s+and\s+a\s+half\s+"# + hourWord + ")"
        let hm = number + #"\s*-?\s*"# + hourWord + #"(?:\s*(?:and\s+)?"# + number + #"\s*"# + minuteWord + ")?"
        let m = number + #"\s*-?\s*"# + minuteWord
        return #"(?:,\s*|\s+)?\b"# + lead + "(?:" + half + "|" + hm + "|" + m + #")\b\.?"#
    }

    private static let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])

    /// "fixed the sink at Pine Cabin, 1 hour" → "Fixed the sink at Pine Cabin."
    /// An empty note (or one that was only a duration) reads `fallback` ("Your details.").
    static func sentence(note: String, fallback: String) -> String {
        var text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if let regex {
            let range = NSRange(text.startIndex..., in: text)
            text = regex.stringByReplacingMatches(in: text, range: range, withTemplate: "")
        }
        text = text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: #"\s+([,.;!?])"#, with: "$1", options: .regularExpression)
        text = text.replacingOccurrences(of: #",{2,}"#, with: ",", options: .regularExpression)
        text = text.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: ",;:-–—")))
        // A dangling joiner left where the phrase was ("…at Pine Cabin and").
        for tail in [" and", " for", " about", " took"] where text.lowercased().hasSuffix(tail) {
            text = String(text.dropLast(tail.count)).trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: ",")))
        }
        guard text.rangeOfCharacter(from: .letters) != nil else { return fallback }
        text = text.prefix(1).uppercased() + text.dropFirst()
        if let last = text.last, !".!?".contains(last) { text += "." }
        return text
    }
}

// MARK: The rental's house

/// "Pine Cabin · 59 → 60 of 100h": the rental's countable hours before and after this log, against
/// the house goal, through the one stage function.
struct LogHouseProgress: Equatable {
    let before: Double
    let after: Double
    let goal: Double

    var stageBefore: CraftStage { CraftStage.stage(hours: before, goal: goal) }
    var stageAfter: CraftStage { CraftStage.stage(hours: after, goal: goal) }
    /// This log moves the house to another stage.
    var crossesStage: Bool { stageBefore != stageAfter }

    /// Whole hours, never rounded in the user's favour.
    var beforeWhole: Int { Int(before.rounded(.down)) }
    var afterWhole: Int { Int(after.rounded(.down)) }
    var goalWhole: Int { Int(goal.rounded()) }

    /// The hours this log would add to the rental's house: only work that counts, only the year the
    /// house measures, only the person the goal counts (REPS: the professional; material
    /// participation: the owner, plus the spouse when tracked jointly).
    static func countedHours(hours: Double, category: ActivityCategory?, participant: Participant, date: Date,
                             goal: HouseGoal, repsParticipant: Participant, spouseJointly: Bool,
                             year: Int, calendar: Calendar = .current) -> Double {
        // Nothing counts until a countable kind of work is chosen.
        guard hours > 0, let category, category.countsForREPS, calendar.component(.year, from: date) == year else { return 0 }
        switch goal {
        case .reps750: return participant == repsParticipant ? hours : 0
        case .mp500, .mp100: return participant == .selfParticipant || spouseJointly ? hours : 0
        }
    }

    /// The line under the house's stage, for a log that crosses into `stage`.
    static func stageLine(_ stage: CraftStage) -> String? {
        switch stage {
        case .started: return nil
        case .frame70: return lt("More framing goes up.")
        case .framing: return lt("The frame is finished.")
        case .half: return lt("The roof goes on.")
        case .complete: return lt("The house is finished.")
        }
    }
}

// MARK: After Log

/// What plays between Log and the toast.
enum LogMoment: Equatable {
    /// No stage crossed: about 1 s on the card. The hours count up ("59 → 60 of 100h"), one timber
    /// piece slides in, a tap skips it.
    case smallWin
    /// The log crosses a stage: the house grows from its spot in the card, the next stage fades in,
    /// the windows light, the Fraunces line, then the sheet closes (≤ 2.5 s).
    case houseMoment

    static let smallWinDuration: Double = 1.0
    /// Grow 0.30, stage 0.25, windows 0.40 after 0.25, then the hold: 1.9 s in all (≤ 2.5).
    static let houseMomentDuration: Double = 1.9

    /// The moment for a save, or nil when there is no house to show it on (no rental, or the work
    /// doesn't count toward the house).
    static func choose(progress: LogHouseProgress?) -> LogMoment? {
        guard let progress, progress.after > progress.before else { return nil }
        return progress.crossesStage ? .houseMoment : .smallWin
    }

    var duration: Double { self == .houseMoment ? Self.houseMomentDuration : Self.smallWinDuration }
}

// MARK: The footnote

/// "Not in your note: You, Today." One line naming everything the card assumed.
enum LogFootnote {
    enum Lead: Equatable { case notInNote, filledForYou }

    static func line(lead: Lead, parts: [String]) -> String? {
        guard !parts.isEmpty else { return nil }
        // A plain list, as the card reads it ("You, Today"), not a sentence ("You and Today").
        let list = parts.joined(separator: lt(", "))
        switch lead {
        case .notInNote: return lt("Not in your note: \(list).")
        case .filledForYou: return lt("Filled in for you: \(list).")
        }
    }
}

// MARK: D6: what the sheet showed, Today does not replay

/// The seen-ledger contract for the moment after Log (coordinator r2, Brian's D6 "no double
/// celebration"): Today must not replay a change the sheet fully showed, and must still play anything
/// the user did not see.
struct LogSeenMark: Equatable {
    /// How the moment ended.
    enum Ending: Equatable {
        /// It ran to its end state.
        case completed
        /// A tap skipped it. It counts only once the end state was lit (conductor r3).
        case skipped
        /// The sheet was swiped away before the end state.
        case dismissed
        /// The app went to the background mid-moment.
        case backgrounded
    }

    /// Only a moment that reached its end state, and was shown at all (never under Reduce Motion,
    /// where the sheet plays none), counts as seen. A tap skip counts only when the end state had
    /// already rendered (`endStateLit`); a skip in the first beat leaves Today to replay it.
    static func shouldMark(_ ending: Ending, momentShown: Bool, endStateLit: Bool) -> Bool {
        guard momentShown else { return false }
        switch ending {
        case .completed: return true
        case .skipped: return endStateLit
        case .dismissed, .backgrounded: return false
        }
    }

    let focus: String
    let year: Int
    /// What the ledger held before, so Undo can put it back.
    let previous: HouseSeenState?

    /// Marks `state` seen for the one focus the sheet showed (the rental), never "All rentals".
    @discardableResult
    static func mark(_ state: HouseSeenState, focus: String, year: Int, ledger: HouseSeenLedger) -> LogSeenMark {
        let previous = ledger.seen(focus: focus, year: year)
        ledger.markSeen(state, focus: focus, year: year)
        return LogSeenMark(focus: focus, year: year, previous: previous)
    }

    /// Undo: the page goes back to what it was before the mark.
    func revert(ledger: HouseSeenLedger) {
        if let previous { ledger.markSeen(previous, focus: focus, year: year) } else { ledger.forget(focus: focus, year: year) }
    }
}

// MARK: The record's description (r2 ruling)

enum LogBeamDescription {
    /// Beam never saves model-written text the user has not seen: only a description the user wrote
    /// (none in Beam's card today) is kept; otherwise nothing. The note itself is saved as the notes.
    static func toSave(_ form: LogForm) -> String? {
        form.provenance(.description) == .user ? form.descriptionToSave : nil
    }
}

// MARK: Auto-fill gate

enum LogReadGate {
    /// Whether the note is read to fill the card. "Enter details yourself" turns auto-fill off for
    /// the entry: nothing the user types afterwards fills a field.
    static func reads(_ trimmedNote: String, isLog: Bool, manual: Bool) -> Bool {
        trimmedNote.count >= 6 && isLog && !manual
    }
}

// MARK: Rental tiles


enum LogTileFit {
    /// A tile name may shrink this far, and no further, before the row drops to two tiles.
    static let minimumScale: CGFloat = 0.8
    static let spacing: CGFloat = 8
    static let padding: CGFloat = 6

    /// Whether every name fits two lines of a three-to-a-row tile at `minimumScale` (gate r2: tiles in
    /// a row share one height, at most two lines below AX, no truncation; a short last row's tile
    /// spans the row's empty cells, 6207a190). `width` 0 (not measured yet) = fits.
    static func fitsThree(_ names: [String], width: CGFloat, size: DynamicTypeSize) -> Bool {
        fits(names, perRow: 3, width: width, size: size)
    }

    /// Tiles per row: 3 below AX and 2 at AX (round 4), dropping to 2, then 1, until every name fits
    /// its lines (2 below AX, 4 at AX) at `minimumScale`.
    static func perRow(_ names: [String], width: CGFloat, size: DynamicTypeSize) -> Int {
        let start = size.isAccessibilitySize ? 2 : 3
        return (1...start).reversed().first { fits(names, perRow: $0, width: width, size: size) } ?? 1
    }

    static func fits(_ names: [String], perRow: Int, width: CGFloat, size: DynamicTypeSize) -> Bool {
        guard width > 0 else { return true }
        let n = CGFloat(perRow)
        let text = (width - spacing * (n - 1)) / n - padding * 2
        let base = UIFont.preferredFont(forTextStyle: .footnote, compatibleWith: UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(size)))
        let font = UIFont.systemFont(ofSize: base.pointSize * minimumScale, weight: .semibold)
        let maxLines = size.isAccessibilitySize ? 4 : 2
        return names.allSatisfy { lines($0, font: font, width: text) <= maxLines }
    }

    static func lines(_ name: String, font: UIFont, width: CGFloat) -> Int {
        let rect = (name as NSString).boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                                                   options: [.usesLineFragmentOrigin], attributes: [.font: font], context: nil)
        return Int((rect.height / font.lineHeight).rounded(.up))
    }
}
