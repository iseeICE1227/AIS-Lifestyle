import Foundation

// Minute resolution, local civil time. The end is exclusive. Equal endpoints
// mean the whole day so a temporary picker edit never opens a closed window.
nonisolated struct QuietPolicy: Codable, Equatable, Sendable {
    var paused = false
    var scheduled = false
    var start = 8 * 60
    var end = 16 * 60
    var valid: Bool { (0..<1440).contains(start) && (0..<1440).contains(end) }
    static let key = "AIS.Care.Quiet.v1"

    func blocks(_ minute: Int) -> Bool {
        if paused || !valid || !(0..<1440).contains(minute) { return true }
        guard scheduled else { return false }
        if start == end { return true }
        return start < end ? minute >= start && minute < end : minute >= start || minute < end
    }

    func blocks(at date: Date = Date(), calendar: Calendar = .current) -> Bool {
        blocks(calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date))
    }

    static func load(from defaults: UserDefaults = .standard) -> Self {
        guard defaults.object(forKey: key) != nil else { return Self() }
        guard let data = defaults.data(forKey: key) else { return Self(paused: true) }
        guard let value = try? JSONDecoder().decode(Self.self, from: data), value.valid else {
            return Self(paused: true)
        }
        return value
    }
}

nonisolated enum VisitField: String, CaseIterable, Hashable, Sendable {
    case sessions = "Reported exercise counts"
    case estimates = "Watch repetition counts"
    case brace = "Confirmed brace wear"
    case activity = "Activity estimates"
    case sleep = "Sleep estimates"
    case comfort = "Comfort ratings"
    case energy = "Energy"
    case mood = "Mood"
    case pain = "Pain or discomfort"
    case contexts = "Check-in context"
    case notes = "Written journal notes"
    case health = "Apple Health movement"
    case healthSleep = "Apple Health sleep"
}

nonisolated struct VisitDay: Sendable {
    let title: String
    var fields: [VisitField: String] = [:]
}

nonisolated struct VisitPreview: Identifiable, Sendable {
    let id = UUID()
    let text: String
    let includesExerciseHistory: Bool

    static func usesHistory(_ fields: Set<VisitField>) -> Bool {
        fields.contains(.sessions) || fields.contains(.estimates)
    }

    func canShare(needsReview: Bool, sameRevision: Bool) -> Bool {
        !includesExerciseHistory || (!needsReview && sameRevision)
    }

    // Keep each field on a single line, even for pasted multi-line journal text.
    // Strip directional overrides so a value cannot visually reorder its label.
    static func inline(_ raw: String) -> String {
        var text = ""
        for scalar in raw.unicodeScalars {
            switch scalar.value {
            case 0x202A...0x202E, 0x2066...0x2069: continue
            case 0...31, 127...159, 0x2028, 0x2029: text.append(" ")
            default: text.unicodeScalars.append(scalar)
            }
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func estimates(_ sets: [DetectedSet], includeNames: Bool = false) -> String {
        sets.map { item in
            let count = String(item.displayedReps)
            let unit = item.displayedReps == 1 ? "rep" : "reps"
            let prefix = includeNames ? item.name + " · " : ""
            return prefix + count + " " + unit + " (" + item.provenance + ")"
        }.joined(separator: ", ")
    }

    init?(range: String, selected: Set<VisitField>, days: [VisitDay]) {
        guard !selected.isEmpty else { return nil }
        includesExerciseHistory = Self.usesHistory(selected)
        var lines = ["Personal visit summary", range,
                     "Missing entries are unknown. Sensor estimates are unverified."]
        var found = false
        for day in days {
            var group = [String]()
            for field in VisitField.allCases where selected.contains(field) {
                guard let value = day.fields[field].map(Self.inline),
                      !value.isEmpty else { continue }
                group.append(field.rawValue + " — " + value)
            }
            if !group.isEmpty {
                found = true
                lines.append("")
                lines.append(day.title)
                lines.append(contentsOf: group)
            }
        }
        guard found else { return nil }
        text = lines.joined(separator: "\n")
    }
}

// Personal context has no path into VisitDay, exercise snapshots or plan messages.
nonisolated enum PersonalContext: String, Codable, CaseIterable, Hashable, Sendable {
    case comfortable = "Comfortable"
    case tired = "Low energy"
    case pressure = "Brace pressure"
    case heat = "Feeling too warm"
    case overwhelmed = "Overwhelmed"
    case school = "School or social pressure"
    case body = "Body image concerns"
    case period = "Period discomfort"
}
nonisolated struct PrivateDays: Codable, Equatable, Sendable {
    private(set) var days: [String: Set<PersonalContext>] = [:]
    // Absolute expiry is calculated on the calendar used at save time.
    // Older files decode without this optional map.
    private var expiry: [String: Date]?
    init() {}
    mutating func record(_ values: Set<PersonalContext>, at date: Date, calendar: Calendar = .current) {
        let key = ExerciseDay.key(date, calendar)
        if values.isEmpty { eraseDay(key) }
        else {
            // A removal or an unchanged save must never renew the remaining tags.
            // Preserve the original deadline (including the legacy nil case).
            if days[key].map({ values.isSubset(of: $0) }) != true {
                if expiry == nil { expiry = [:] }
                expiry?[key] = calendar.date(byAdding: .day, value: 7, to: calendar.startOfDay(for: date))
            }
            days[key] = values
        }
        prune(at: date, calendar: calendar)
    }
    // The expiry instant belongs to the original time zone. The next local
    // midnight also matters for older entries and days hidden during travel.
    func nextRefresh(at now: Date, calendar: Calendar = .current) -> Date {
        let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))
            ?? now.addingTimeInterval(60)
        return min(midnight, expiry?.values.min() ?? midnight)
    }
    mutating func prune(at date: Date, calendar: Calendar = .current) {
        let first = ExerciseDay.key(calendar.date(byAdding: .day, value: -6, to: date) ?? date, calendar)
        for key in Array(days.keys) {
            if let end = expiry?[key] {
                if date >= end { eraseDay(key) }
            } else if key < first { eraseDay(key) }
        }
    }
    func isRemovalOnly(from prior: Self) -> Bool {
        guard days != prior.days else { return false }
        return days.allSatisfy { key, tags in
            guard let old = prior.days[key], tags.isSubset(of: old) else { return false }
            return expiry?[key] == prior.expiry?[key]
        }
    }
    func visible(at now: Date, calendar: Calendar = .current) -> Self {
        var copy = self
        copy.prune(at: now, calendar: calendar)
        for key in Array(copy.days.keys) where key > ExerciseDay.key(now, calendar) {
            copy.eraseDay(key)
        }
        return copy
    }
    mutating func eraseDay(_ key: String) {
        days.removeValue(forKey: key)
        expiry?.removeValue(forKey: key)
        if expiry?.isEmpty == true { expiry = nil }
    }
    mutating func erasePeriod() {
        for key in Array(days.keys) {
            days[key]?.remove(.period)
            if days[key]?.isEmpty == true { eraseDay(key) }
        }
    }
    var suggestion: String {
        let contexts = days.values
        let pressure = contexts.filter { $0.contains(.pressure) || $0.contains(.heat) }.count
        if pressure > 0 {
            return "You noted brace pressure or heat on \(pressure) of \(days.count) saved days. You can bring this up at your next visit."
        }
        if contexts.contains(where: { !$0.isDisjoint(with: [.overwhelmed, .tired, .school, .period, .body]) }) {
            return "Would fewer interruptions help today? You can pause reminders without changing your plan."
        }
        return days.isEmpty ? "You can skip this, or record what mattered today." :
            "You saved a private check-in on \(days.count) in your recent history. Days without entries stay unknown."
    }
}
