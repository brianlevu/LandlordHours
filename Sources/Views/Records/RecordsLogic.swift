import Foundation

// MARK: - Records: pure logic (grouping, totals, source badges, filters)
//
// Kept out of the view so it can be unit-tested without a simulator.

/// Where a record came from, as the Records list labels it.
enum RecordSourceBadge: String, CaseIterable, Equatable {
    case manual
    case timer
    case voice
    case calendarImport
    case suggested
    case receipt
    case location
    case shortcut
    case gmail
    case intent
    case share
    case agent
    case other

    init(entry: TimeEntry) {
        // A confirmed 2.0 suggestion is "Suggested" whatever detector found it.
        if entry.confirmedAt != nil {
            self = .suggested
            return
        }
        switch entry.source {
        case .manual: self = .manual
        case .timer: self = .timer
        case .voice: self = .voice
        case .calendar: self = .calendarImport
        case .receipt: self = .receipt
        case .location: self = .location
        case .shortcut: self = .shortcut
        case .gmail: self = .gmail
        case .intent: self = .intent
        case .share: self = .share
        case .agent: self = .agent
        case .other: self = .other
        }
    }

    var title: String {
        switch self {
        case .manual: return EntrySource.manual.displayName
        case .timer: return EntrySource.timer.displayName
        case .voice: return EntrySource.voice.displayName
        case .calendarImport: return EntrySource.calendar.displayName
        case .suggested: return RR.t("records.source.suggested", "Suggested")
        case .receipt: return EntrySource.receipt.displayName
        case .location: return EntrySource.location.displayName
        case .shortcut: return EntrySource.shortcut.displayName
        case .gmail: return EntrySource.gmail.displayName
        case .intent: return EntrySource.intent.displayName
        case .share: return EntrySource.share.displayName
        case .agent: return EntrySource.agent.displayName
        case .other: return EntrySource.other.displayName
        }
    }

    var symbol: String {
        switch self {
        case .manual: return "pencil"
        case .timer: return "timer"
        case .voice: return "waveform"
        case .calendarImport: return "calendar"
        case .suggested: return "tray.and.arrow.down"
        case .receipt: return "doc.text.viewfinder"
        case .location: return "location"
        case .shortcut: return "square.stack.3d.up"
        case .gmail: return "envelope"
        case .intent: return "mic"
        case .share: return "square.and.arrow.down"
        case .agent: return "sparkles"
        case .other: return "questionmark.circle"
        }
    }

    /// The filter menu lists the sources that can occur, in this order.
    static let filterOrder: [RecordSourceBadge] = [.manual, .timer, .voice, .calendarImport, .suggested, .receipt, .location, .shortcut, .gmail, .intent, .share, .agent, .other]
}

struct RecordsMonthSection: Identifiable, Equatable {
    /// First day of the month.
    let month: Date
    let entries: [TimeEntry]

    var id: Date { month }
    var totalHours: Double { entries.reduce(0) { $0 + $1.hours } }

    static func == (lhs: RecordsMonthSection, rhs: RecordsMonthSection) -> Bool {
        lhs.month == rhs.month && lhs.entries.map(\.id) == rhs.entries.map(\.id)
    }
}

struct RecordsFilter: Equatable {
    var year: Int
    var propertyId: UUID?
    var source: RecordSourceBadge?
    var participant: Participant?
    var searchText: String = ""

    var isNarrowed: Bool {
        propertyId != nil || source != nil || participant != nil
            || !searchText.trimmingCharacters(in: .whitespaces).isEmpty
    }
}

enum RecordsLogic {
    /// The one sentence under the total, so "All logged hours" (which includes a spouse's
    /// entries and non-countable tasks) is never read as the qualification number on Today.
    static func totalLabel(goal: HouseGoal, tracksSpouseJointly: Bool) -> String {
        switch goal {
        case .reps750:
            return RR.t("records.totalLabel.seven50", "All logged hours. The 750h test counts your hours only.")
        case .mp500, .mp100:
            let target = Int(goal.targetHours)
            return tracksSpouseJointly
                ? RR.t("records.totalLabel.together", "All logged hours. The \(target)h test counts you and your spouse.")
                : RR.t("records.totalLabel.solo", "All logged hours. The \(target)h test counts your hours only.")
        }
    }

    /// Row title: the note's first line, or the category when there is no note.
    /// A leading "Property name:" is dropped, since the property has its own line.
    static func title(for entry: TimeEntry, propertyName: String? = nil) -> String {
        var firstLine = entry.notes
            .split(whereSeparator: \.isNewline)
            .first
            .map { String($0).trimmingCharacters(in: .whitespaces) } ?? ""
        if let propertyName, !propertyName.isEmpty,
           firstLine.lowercased().hasPrefix(propertyName.lowercased() + ":") {
            firstLine = String(firstLine.dropFirst(propertyName.count + 1)).trimmingCharacters(in: .whitespaces)
        }
        guard !firstLine.isEmpty else { return entry.category.inboxLabel }
        return firstLine.prefix(1).uppercased() + firstLine.dropFirst()
    }

    /// The row's one meta line: the date, a flag when the hours do not follow the usual count
    /// ("Spouse", "Doesn't count"), then the rental. Flags sit before the rental so a long rental
    /// name is what truncates, never the flag.
    static func meta(for entry: TimeEntry, propertyName: String) -> String {
        let date = entry.date.formatted(.dateTime.month(.abbreviated).day())
        var parts = [date]
        if entry.participant == .spouse { parts.append(RR.t("records.flag.spouse", "Spouse")) }
        if !entry.countsForREPS { parts.append(RR.t("records.flag.doesntCount", "Doesn\u{2019}t count")) }
        parts.append(propertyName)
        return parts.joined(separator: RR.t("records.metaSeparator", " \u{00B7} "))
    }

    /// "October 2026 · 41h 30m": the month header with its total.
    static func monthHeader(_ month: Date, hours: Double) -> String {
        let name = month.formatted(.dateTime.month(.wide).year())
        let total = LHFormat.hours(hours)
        return RR.t("records.monthHeader", "\(name)\u{00A0}\u{00B7} \(total)")
    }

    /// VoiceOver for a row: title, rental, hours, date, source, then the flags.
    static func spokenRow(_ entry: TimeEntry, propertyName: String) -> String {
        var parts = [
            title(for: entry, propertyName: propertyName),
            propertyName,
            LHFormat.spokenHours(entry.hours),
            entry.date.formatted(.dateTime.month(.wide).day()),
            RecordSourceBadge(entry: entry).title
        ]
        if entry.participant == .spouse { parts.append(RR.t("records.flag.spouse", "Spouse")) }
        if !entry.countsForREPS { parts.append(RR.t("records.flag.doesntCount.spoken", "Doesn\u{2019}t count toward your goal")) }
        return parts.joined(separator: ", ")
    }

    static func filtered(
        _ entries: [TimeEntry],
        filter: RecordsFilter,
        propertyName: (UUID) -> String?,
        calendar: Calendar = .current
    ) -> [TimeEntry] {
        let query = filter.searchText.trimmingCharacters(in: .whitespaces)
        return entries
            .filter { calendar.component(.year, from: $0.date) == filter.year }
            .filter { filter.propertyId == nil || $0.propertyId == filter.propertyId }
            .filter { filter.participant == nil || $0.participant == filter.participant }
            .filter { filter.source == nil || RecordSourceBadge(entry: $0) == filter.source }
            .filter { entry in
                guard !query.isEmpty else { return true }
                let haystack = [entry.notes, entry.category.inboxLabel, entry.category.rawValue, propertyName(entry.propertyId) ?? ""]
                return haystack.contains { $0.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
            }
            .sorted { lhs, rhs in
                lhs.date == rhs.date ? lhs.createdAt > rhs.createdAt : lhs.date > rhs.date
            }
    }

    /// Newest month first; entries newest first inside each month.
    static func monthSections(_ entries: [TimeEntry], calendar: Calendar = .current) -> [RecordsMonthSection] {
        let grouped = Dictionary(grouping: entries) { entry -> Date in
            calendar.date(from: calendar.dateComponents([.year, .month], from: entry.date)) ?? entry.date
        }
        return grouped.keys.sorted(by: >).map { month in
            RecordsMonthSection(
                month: month,
                entries: (grouped[month] ?? []).sorted { $0.date == $1.date ? $0.createdAt > $1.createdAt : $0.date > $1.date }
            )
        }
    }

    /// Years the picker offers: every year with records, plus the current year.
    static func availableYears(_ entries: [TimeEntry], now: Date = Date(), calendar: Calendar = .current) -> [Int] {
        var years = Set(entries.map { calendar.component(.year, from: $0.date) })
        years.insert(calendar.component(.year, from: now))
        return years.sorted(by: >)
    }
}
