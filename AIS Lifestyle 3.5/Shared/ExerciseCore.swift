import Foundation

// The phone owns the prescription copy. No dose is inferred from motion or a paper example.
nonisolated struct ExercisePlan: Codable, Equatable, Sendable {
    var target = 0
    var edited = Date.distantPast
    var revisionDay: String?
    var active: Bool { target > 0 }
    var valid: Bool { (0...20).contains(target) }

    // A care team can change the exercises without changing their count.
    mutating func flagRevision(at now: Date, calendar: Calendar = .current) {
        guard active else { return }
        revisionDay = ExerciseDay.key(now, calendar)
        edited = max(now, edited.addingTimeInterval(0.001))
    }

    mutating func replace(with count: Int, at now: Date, calendar: Calendar = .current) {
        guard count != target, (0...20).contains(count) else { return }
        if active { revisionDay = ExerciseDay.key(now, calendar) }
        edited = max(now, edited.addingTimeInterval(0.001))
        target = count
    }
}

nonisolated enum ExerciseDay {
    static func key(_ date: Date, _ calendar: Calendar = .current) -> String {
        var civil = Calendar(identifier: .gregorian)
        civil.timeZone = calendar.timeZone
        let c = civil.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
}

nonisolated struct ExerciseEntry: Codable, Identifiable, Equatable, Sendable {
    enum Brace: String, Codable, CaseIterable, Sendable {
        case unspecified = "Unspecified", on = "Brace on", off = "Brace off"
    }
    let id: UUID
    let ended: Date
    let day: String
    let seconds: Int?
    let completed: Bool
    let brace: Brace
    let comfort: Int?

    var valid: Bool {
        (seconds.map { (0...86400).contains($0) } ?? true)
            && (comfort.map { (1...5).contains($0) } ?? true)
            && day.utf8.count == 10
    }

    var details: String {
        var parts = [completed ? "Completed" : "Stopped"]
        if let seconds { parts.append(String(format: "%d:%02d", seconds / 60, seconds % 60)) }
        parts.append(brace.rawValue)
        if let comfort { parts.append("Comfort \(comfort)/5") }
        return parts.joined(separator: " · ")
    }
}

// Sensor matches never set ExerciseEntry.completed. A set and a prescribed
// session are different units. Only summaries are shared with the phone.
nonisolated struct DetectedSet: Codable, Equatable, Sendable, Identifiable {
    let id: UUID
    let day: String
    let name: String
    var last: Date
    var reps: Int
    // Preserve the estimate even after a user corrects or confirms it.
    var reviewedReps: Int? = nil
    var displayedReps: Int { reviewedReps ?? reps }
    var provenance: String {
        guard let reviewedReps else { return "estimated" }
        return reviewedReps == reps ? "confirmed" : "corrected"
    }

    static func allowed(_ name: String) -> Bool {
        let chars = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " -_"))
        return name.utf8.count <= 32 && name.rangeOfCharacter(from: .alphanumerics) != nil
            && name.unicodeScalars.allSatisfy { chars.contains($0) }
    }
    var valid: Bool { Self.allowed(name) && day.utf8.count == 10 && (2...999).contains(reps) && (reviewedReps.map { (1...999).contains($0) } ?? true) }
    var summary: String {
        let unit = displayedReps == 1 ? "rep" : "reps"
        return "\(name) · \(displayedReps) \(unit) (\(provenance))"
    }
}

// A whole replacement snapshot, written only by the watch. Edits and deletions
// propagate together, even if the system coalesces multiple transfers.
nonisolated struct ExerciseLog: Codable, Equatable, Sendable {
    var edited = Date.distantPast
    var entries: [ExerciseEntry] = []
    // Absent on 2.3 installations. Old summaries remain decodable.
    private var detected: [DetectedSet]?
    // A recent chain of edit IDs is evidence of continuity across coalesced
    // deliveries. These random IDs have no names, dates or exercise values.
    private(set) var changeID: UUID?
    private var ancestors: [UUID]?
    static let historyLimit = 256

    func follows(_ prior: Self) -> Bool {
        guard let changeID, changeID != prior.changeID else { return false }
        if let previous = prior.changeID { return ancestors?.contains(previous) == true }
        // Migrate a local older copy automatically only when its rows agree.
        return prior == ExerciseLog() || (entries == prior.entries && sets == prior.sets)
    }

    // A common ancestor with the saved phone log is insufficient when a
    // more recent Watch change was seen but could not be saved.
    func containsRevision(_ revision: UUID) -> Bool {
        changeID == revision || ancestors?.contains(revision) == true
    }

    // Identical rows can be reordered or removed without adding information.
    // Compare the full contents so an edit under an existing ID also counts.
    func introducesRecords(comparedWith saved: ExerciseLog) -> Bool {
        entries.contains { !saved.entries.contains($0) } ||
        sets.contains { !saved.sets.contains($0) }
    }

    private var validHistory: Bool {
        guard let ancestors else { return true }
        guard let changeID, ancestors.count <= Self.historyLimit else { return false }
        return !ancestors.contains(changeID) && Set(ancestors).count == ancestors.count
    }
    init() {}
    var sets: [DetectedSet] { detected ?? [] }

    func reps(_ date: Date, calendar: Calendar = .current) -> Int? {
        let key = ExerciseDay.key(date, calendar)
        let count = sets.filter { $0.day == key }.reduce(0) { $0 + $1.displayedReps }
        return count > 0 ? count : nil
    }

    // Replaying the same cumulative update is idempotent.
    mutating func upsert(_ item: DetectedSet, at now: Date, calendar: Calendar = .current) -> Bool {
        guard item.valid, item.day == ExerciseDay.key(now, calendar) else { return false }
        var next = self
        next.touch(now, calendar: calendar)
        var rows = next.sets
        if let old = rows.firstIndex(where: { $0.id == item.id }) {
            guard rows[old].reviewedReps == nil, rows[old].day == item.day, rows[old].name == item.name,
                  rows[old].last <= item.last, rows[old].reps <= item.reps else { return false }
            if rows[old] == item { return true }
            rows.remove(at: old)
        }
        rows.insert(item, at: 0)
        next.detected = Array(rows.prefix(72))
        guard next.valid else { return false }
        self = next
        return true
    }

    mutating func reviewSet(_ id: UUID, reps: Int?, now: Date, calendar: Calendar = .current) -> Bool {
        guard reps.map({ (1...999).contains($0) }) ?? true else { return false }
        var next = self
        next.touch(now, calendar: calendar)
        guard var rows = next.detected, let index = rows.firstIndex(where: { $0.id == id }) else { return false }
        rows[index].reviewedReps = reps
        next.detected = rows
        self = next
        return true
    }

    mutating func deleteSet(_ id: UUID?, at now: Date) {
        detected?.removeAll { id == nil || $0.id == id }
        touch(now)
    }

    func needsPruning(before key: String) -> Bool {
        entries.contains { $0.day < key } || sets.contains { $0.day < key }
    }

    var valid: Bool {
        validHistory && entries.count <= 160 && Set(entries.map(\.id)).count == entries.count
            && entries.allSatisfy(\.valid)
            && sets.count <= 72 && sets.allSatisfy(\.valid) && Set(sets.map(\.id)).count == sets.count
    }

    func on(_ date: Date, calendar: Calendar = .current) -> [ExerciseEntry] {
        let key = ExerciseDay.key(date, calendar)
        return entries.filter { $0.day == key }
    }

    func count(_ date: Date, calendar: Calendar = .current) -> Int? {
        let day = on(date, calendar: calendar)
        return day.isEmpty ? nil : day.filter(\.completed).count
    }

    mutating func touch(_ now: Date, calendar: Calendar = .current) {
        if let changeID {
            var recent = ancestors ?? []
            recent.append(changeID)
            ancestors = Array(recent.suffix(Self.historyLimit))
        }
        changeID = UUID()
        edited = max(now, edited.addingTimeInterval(0.001))
        let first = calendar.date(byAdding: .day, value: -6, to: now) ?? now
        let earliest = ExerciseDay.key(first, calendar)
        entries.removeAll { $0.day < earliest }
        detected?.removeAll { $0.day < earliest }
    }


}

// Same indexing as coupling.py and agent.py in the CHIL supplement.
// The branch does not see permission. Only the delivery gate sees it.
nonisolated enum ExercisePolicy {
    enum Step: Equatable { case withhold, propose, wait }
    static let p0 = 30
    static func step(plan: Int = p0, revised: Bool, updatedMet: Bool?) -> Step {
        guard (0..<42).contains(plan) else { return .withhold }
        let branch = plan < 6 ? plan : (revised ? (plan - 6) % 6 : (plan - 6) / 6)
        if branch < 2 { return branch == 1 ? .propose : .withhold }
        guard let met = updatedMet else { return .wait }
        let bit = met ? (branch - 2) % 2 : (branch - 2) / 2
        return bit == 1 ? .propose : .withhold
    }
}

nonisolated struct ExerciseReview: Codable, Equatable, Sendable {
    enum State: String, Codable, Sendable {
        case waiting = "Waiting for a log update"
        case heldRevision = "Plan changed · no prompt today"
        case met = "Target logged · no prompt"
        case missing = "No session data · no prompt"
        case expired = "No time left for a recheck"
        case blocked = "Permission off · prompt blocked"
        case prompted = "Log check requested"
    }

    let day: String
    let planEdited: Date
    let due: Date
    let closes: Date
    var state: State
    // Absent in old files. Expire an old pending check conservatively.
    var startHour: Int?
    var utcOffset: Int?

    func inWindow(_ now: Date, calendar: Calendar = .current) -> Bool {
        guard let startHour, (0...21).contains(startHour),
              utcOffset == calendar.timeZone.secondsFromGMT(for: now),
              day == ExerciseDay.key(now, calendar), now < closes else { return false }
        let hour = calendar.component(.hour, from: now)
        return hour >= startHour && hour < startHour + 2
    }
    var status: String {
        switch state {
        case .prompted: return "Below target at last check"
        case .heldRevision: return "Plan changed today"
        case .met: return "Target logged at last check"
        case .missing: return "No session data at last check"
        case .blocked: return "Check turned off"
        default: return state.rawValue
        }
    }

    // Review only in a user-selected two-hour window, capped at local midnight.
    static func begin(_ plan: ExercisePlan, now: Date, hour: Int,
                      calendar: Calendar = .current) -> Self? {
        guard plan.valid, plan.active, (0...21).contains(hour),
              let open = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: now),
              let next = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)),
              now >= open, calendar.component(.hour, from: open) == hour else { return nil }
        let day = ExerciseDay.key(now, calendar)
        let close = min(open.addingTimeInterval(7200), next)
        let step = ExercisePolicy.step(revised: plan.revisionDay == day, updatedMet: nil)
        return Self(day: day, planEdited: plan.edited, due: now.addingTimeInterval(600),
                    closes: close, state: now.addingTimeInterval(600) >= close ? .expired : (step == .wait ? .waiting : .heldRevision),
                    startHour: hour, utcOffset: calendar.timeZone.secondsFromGMT(for: now))
    }

    // Re-read the latest manual record after waiting. Mark terminal before
    // recording a silent result. The legacy prompted raw value stays decodable.
    mutating func check(plan: ExercisePlan, count: Int?, allowed: Bool,
                        now: Date, calendar: Calendar = .current) -> Bool {
        guard state == .waiting else { return false }
        guard inWindow(now, calendar: calendar) else { state = .expired; return false }
        guard plan.valid, plan.active, plan.edited == planEdited, plan.revisionDay != day else {
            state = .heldRevision
            return false
        }
        guard now >= due else { return false }
        guard let count, count >= 0 else { state = .missing; return false }
        let proposal = ExercisePolicy.step(revised: false, updatedMet: count >= plan.target)
        guard proposal == .propose else { state = .met; return false }
        guard allowed else { state = .blocked; return false }
        state = .prompted
        return true
    }
}

// One outstanding live check. The token rejects late callbacks from earlier
// attempts, and a continuous clock still expires while the process is suspended.
nonisolated struct PlanRequest: Sendable {
    let id = UUID()
    let start: ContinuousClock.Instant
    init(at time: ContinuousClock.Instant = .now) { start = time }
    func accepts(_ token: UUID, at now: ContinuousClock.Instant = .now) -> Bool {
        id == token && now >= start && now < start.advanced(by: .seconds(10))
    }
}

nonisolated enum SnapshotDecision: Equatable {
    case apply, duplicate, stale, conflict, invalid

    static func decide<T: Equatable>(_ incoming: T, current: T, edited: KeyPath<T, Date>,
                                     valid: KeyPath<T, Bool>) -> Self {
        guard incoming[keyPath: valid] else { return .invalid }
        if incoming == current { return .duplicate }
        let a = incoming[keyPath: edited], b = current[keyPath: edited]
        if a == b { return .conflict }
        return a > b ? .apply : .stale
    }
}

// Phone-only, transient. Never make continuity a property of the backup.
// A run identifies an in-memory publisher. It is not a user or device ID.
nonisolated enum WatchContinuity: Equatable, Sendable {
    case unconfirmed
    case approved(UUID?)

    func needsReview(saved: ExerciseLog, incoming: ExerciseLog, run: UUID?) -> Bool {
        guard incoming.introducesRecords(comparedWith: saved) else { return false }
        guard saved.changeID != nil, case .approved(let prior) = self else { return true }
        return prior != run
    }
}

nonisolated struct ExerciseState: Codable, Equatable, Sendable {
    var plan = ExercisePlan()
    var log = ExerciseLog()
    var started: Date?
    // Old snapshots remain readable. A stored Boolean cannot authorize a check.
    var allowed = false
    var conflictAt: Date?
    private var removedIDs: [UUID]?
    // Phone-only checkpoint. Never store a second copy of the proposed records.
    nonisolated struct ReviewMark: Codable, Equatable, Sendable {
        let edited: Date
        let changeID: UUID? // nil means equal-time branches need a newer revision
    }
    var reviewMark: ReviewMark?
    init() {}
    var hour = 18
    var review: ExerciseReview?
    var valid: Bool { plan.valid && log.valid && (0...21).contains(hour) }

    mutating func record(at now: Date, completed: Bool, brace: ExerciseEntry.Brace,
                         comfort: Int?, calendar: Calendar = .current) -> Bool {
        let elapsed = started.map { now.timeIntervalSince($0) }
        guard elapsed.map({ (0...86400).contains($0) }) ?? true else { return false }
        let entry = ExerciseEntry(id: UUID(), ended: now, day: ExerciseDay.key(now, calendar),
                                  seconds: elapsed.map { Int($0) }, completed: completed,
                                  brace: brace, comfort: comfort)
        guard entry.valid else { return false }
        var next = log
        next.touch(now, calendar: calendar)
        next.entries.insert(entry, at: 0)
        guard next.valid else { return false }
        log = next
        started = nil
        return true
    }

    @discardableResult
    mutating func accept(_ incoming: ExercisePlan) -> SnapshotDecision {
        let result = SnapshotDecision.decide(incoming, current: plan, edited: \.edited, valid: \.valid)
        if result == .apply {
            plan = incoming
            if review?.state == .waiting { review?.state = .heldRevision }
        }
        return result
    }
    @discardableResult
    mutating func accept(_ incoming: ExerciseLog, reviewedAgainst baseline: ExerciseLog? = nil) -> SnapshotDecision {
        // A delayed predecessor must not bypass an unresolved newer deletion,
        // even after restart or an invalid packet cleared the transient comparison.
        if let mark = reviewMark {
            guard incoming.valid else { return .invalid }
            if incoming.edited < mark.edited { return .stale }
            if incoming.edited == mark.edited &&
                (mark.changeID == nil || mark.changeID != incoming.changeID) { return .conflict }
            guard baseline == log else { return .conflict }
        }
        let result = SnapshotDecision.decide(incoming, current: log, edited: \.edited, valid: \.valid)
        if result == .apply {
            // A newer timestamp alone cannot authorize a restored branch.
            // A person may explicitly adopt a reviewed copy only while the
            // exact local history they compared is still current.
            guard incoming.changeID != nil, incoming.changeID != log.changeID,
                  incoming.follows(log) || baseline == log else { return .conflict }
            // Receiver only. Keep a bounded list of removed IDs without names,
            // dates or counts. None of these IDs are sent back to the Watch.
            let live = Set(incoming.entries.map(\.id) + incoming.sets.map(\.id))
            var removed = removedIDs ?? []
            guard live.isDisjoint(with: removed) else { return .conflict }
            let prior = log.entries.map(\.id) + log.sets.map(\.id)
            removed.append(contentsOf: prior.filter { !live.contains($0) })
            removedIDs = removed.isEmpty ? nil : Array(removed.suffix(512))
            reviewMark = nil
            log = incoming
        }
        return result
    }
}
