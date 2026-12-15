import Combine
import Foundation

// MARK: - Totals summary for `check_hours` (spec §4.4)
//
// The app is the only place hours are worked out (`TaxQualificationEngine`). It sends the server a
// small summary: per person REPS hours and flags, and the material participation result, for this
// tax year and last. Property names and hours only: no entries, notes or addresses. The server
// stores it and never recomputes.

struct ConnectSummary: Encodable, Equatable {
    struct PersonHours: Encodable, Equatable {
        var person: String
        var repsHours: Double
        var meets750: Bool
        var moreThanHalf: String

        enum CodingKeys: String, CodingKey {
            case person, repsHours, meets750 = "meets_750", moreThanHalf
        }
    }
    struct Counted: Encodable, Equatable {
        var scope: String
        var name: String?
        var type: String?
        var hours: Double
    }
    struct PropertyHours: Encodable, Equatable {
        var name: String
        var type: String
        var hours: Double
        var counted: Bool
    }
    struct Material: Encodable, Equatable {
        var groupingElection: Bool
        var counted: Counted
        var meets500: Bool
        var meets100: Bool
        var test3OtherPersonAnswer: Bool?
        var properties: [PropertyHours]

        enum CodingKeys: String, CodingKey {
            case groupingElection, counted, meets500 = "meets_500", meets100 = "meets_100"
            case test3OtherPersonAnswer = "test3_other_person_answer", properties
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(groupingElection, forKey: .groupingElection)
            try c.encode(counted, forKey: .counted)
            try c.encode(meets500, forKey: .meets500)
            try c.encode(meets100, forKey: .meets100)
            // Always present: null means "not answered".
            try c.encode(test3OtherPersonAnswer, forKey: .test3OtherPersonAnswer)
            try c.encode(properties, forKey: .properties)
        }
    }
    struct Year: Encodable, Equatable {
        var taxYear: Int
        var people: [PersonHours]
        var materialParticipation: Material
    }

    var schema = 1
    var computedAt: String
    var timeZone: String
    var currentTaxYear: Int
    var spouseTracking: Bool
    var repsPerson: String
    var inboxWaiting: Int
    var years: [Year]

    enum CodingKeys: String, CodingKey {
        case schema, computedAt, timeZone, currentTaxYear, spouseTracking, repsPerson, inboxWaiting, years
    }
}

/// Everything the summary reads, gathered so the builder is a pure function (unit-tested against
/// the engine's own output).
struct ConnectSummaryInput {
    var entries: [TimeEntry]
    var properties: [RentalProperty]
    var spouseTracking: Bool
    var groupingElection: Bool
    var nonREWorkHours: Double
    var repsParticipant: Participant
    var noOneParticipatedMore: (Int) -> Bool?
    var inboxWaiting: Int
    var now: Date
    var calendar: Calendar = .current
}

enum ConnectSummaryBuilder {
    static func build(_ input: ConnectSummaryInput) -> ConnectSummary {
        let calendar = input.calendar
        let year = calendar.component(.year, from: input.now)
        let people: [Participant] = input.spouseTracking ? [.selfParticipant, .spouse] : [.selfParticipant]
        let years = [year, year - 1].map { taxYear -> ConnectSummary.Year in
            let rows = people.map { person -> ConnectSummary.PersonHours in
                let reps = TaxQualificationEngine.repsStatus(entries: input.entries, participant: person, year: taxYear,
                                                             nonRealEstateHours: input.nonREWorkHours)
                // The app keeps one other-work-hours number with no person and no year, so the
                // more-than-half check is only sent for the REPS person in the current year.
                let half: String
                if taxYear == year && person == input.repsParticipant {
                    switch reps.moreThanHalfStatus {
                    case .met: half = "met"
                    case .notMet: half = "not_met"
                    case .notEntered: half = "not_entered"
                    }
                } else {
                    half = "not_entered"
                }
                return .init(person: person == .spouse ? "spouse" : "self", repsHours: round2(reps.realEstateHours),
                             meets750: reps.meets750HourTest, moreThanHalf: half)
            }
            let answer = input.noOneParticipatedMore(taxYear)
            let overview = TaxQualificationEngine.materialParticipationOverview(
                entries: input.entries, properties: input.properties, year: taxYear,
                groupingElection: input.groupingElection, noOneParticipatedMore: answer)
            let countedIds = Set(TaxQualificationEngine.countedProperties(input.properties).map(\.id))
            let counted: ConnectSummary.Counted
            if input.groupingElection {
                counted = .init(scope: "all_rentals", name: nil, type: nil, hours: round2(overview.ownerAndSpouseHours))
            } else {
                let property = input.properties.first { $0.id == overview.propertyId }
                counted = .init(scope: "property", name: property.map { name($0) }, type: property.map { type($0) },
                                hours: round2(overview.ownerAndSpouseHours))
            }
            let properties = input.properties.map { property -> ConnectSummary.PropertyHours in
                let status = TaxQualificationEngine.materialParticipationStatus(
                    entries: input.entries, year: taxYear, propertyId: property.id, groupingElection: false)
                return .init(name: name(property), type: type(property), hours: round2(status.ownerAndSpouseHours),
                             counted: input.groupingElection || countedIds.contains(property.id))
            }
            return .init(taxYear: taxYear, people: rows,
                         materialParticipation: .init(groupingElection: input.groupingElection, counted: counted,
                                                      meets500: overview.meets500HourTest, meets100: overview.meets100HourTest,
                                                      test3OtherPersonAnswer: answer, properties: Array(properties.prefix(500))))
        }
        return ConnectSummary(
            computedAt: ConnectAPI.iso.string(from: input.now),
            timeZone: calendar.timeZone.identifier,
            currentTaxYear: year,
            spouseTracking: input.spouseTracking,
            repsPerson: input.repsParticipant == .spouse ? "spouse" : "self",
            inboxWaiting: max(0, input.inboxWaiting),
            years: years
        )
    }

    private static func name(_ property: RentalProperty) -> String {
        let trimmed = property.name.trimmingCharacters(in: .whitespacesAndNewlines)
        // The server caps names at 120 UTF-16 units (zod `.max`), not 120 characters.
        var name = trimmed.isEmpty ? "Rental" : trimmed
        while name.utf16.count > 120 { name.removeLast() }
        return name
    }

    private static func type(_ property: RentalProperty) -> String { property.propertyType == .str ? "str" : "ltr" }

    /// Hours to 0.01, as the engine's figures are compared in acceptance (spec §9 phase 2 item 7).
    static func round2(_ value: Double) -> Double { (value * 100).rounded() / 100 }
}

/// Sends the summary when signed in: after sign-in, after collect or resolve, on foreground and a
/// few seconds after records change. Only after this session's iCloud pull (or with iCloud off), so
/// a device that was offline for days never overwrites newer totals (spec §4.4).
@MainActor
final class ConnectSummaryPusher {
    static let shared = ConnectSummaryPusher()

    private var lastSent: ConnectSummary?
    private var cancellables: Set<AnyCancellable> = []
    private var pending: Task<Void, Never>?

    /// Starts watching records. Called once at launch.
    func start() {
        guard cancellables.isEmpty else { return }
        let model = AppModelHost.shared.viewModel
        model.$timeEntries.map { _ in () }
            .merge(with: model.$properties.map { _ in () })
            .dropFirst(2)
            .debounce(for: .seconds(4), scheduler: RunLoop.main)
            .sink { [weak self] in Task { await self?.push(reason: "records") } }
            .store(in: &cancellables)
    }

    var canPush: Bool {
        let sync = AppModelHost.shared.viewModel.syncService
        return sync.initialSyncCompletedFor != nil || sync.lastSyncDate != nil || !sync.accountAvailable
    }

    func currentSummary(now: Date = Date()) -> ConnectSummary {
        let model = AppModelHost.shared.viewModel
        let tax = TaxProfileManager.shared
        return ConnectSummaryBuilder.build(ConnectSummaryInput(
            entries: model.timeEntries,
            properties: model.properties,
            spouseTracking: tax.spouseTracking,
            groupingElection: tax.groupingElection,
            nonREWorkHours: tax.nonREWorkHours,
            repsParticipant: GoalManager.shared.repsParticipant,
            noOneParticipatedMore: { tax.noOneParticipatedMore(forYear: $0) },
            inboxWaiting: AppModelHost.shared.suggestionStore?.pending.count ?? 0,
            now: now))
    }

    func push(reason: String) async {
        let account = ConnectAccountStore.shared
        guard account.isSignedIn, canPush else { return }
        let summary = currentSummary()
        var comparable = summary
        comparable.computedAt = ""
        if lastSent == comparable, reason != "sign-in" { return }
        do {
            let _: ConnectIgnored = try await account.authorized("PUT", "/v1/app/summary", body: summary)
            lastSent = comparable
        } catch {
            connectLogger.info("Summary not sent (\(reason, privacy: .public))")
        }
    }
}
