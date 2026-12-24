import Foundation

@main
struct CareTests {
    static func main() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let today = ISO8601DateFormatter().date(from: "2026-12-23T12:00:00Z")!
        var quiet = QuietPolicy()
        for minute in 0..<1440 { precondition(!quiet.blocks(minute)) }
        quiet.scheduled = true
        for minute in 0..<1440 { precondition(quiet.blocks(minute) == (480..<960).contains(minute)) }
        quiet.start = 22*60
        quiet.end = 7*60
        for minute in 0..<1440 {
            precondition(quiet.blocks(minute) == (minute < 420 || minute >= 1320))
        }
        quiet.paused = true
        for minute in 0..<1440 { precondition(quiet.blocks(minute)) }
        quiet.paused = false
        quiet.end = quiet.start
        precondition(quiet.blocks(at: today, calendar: calendar))
        quiet.end = -1
        precondition(!quiet.valid && quiet.blocks(300))
        print("PASS: full-day quiet windows, overnight boundaries, pause and invalid inputs")

        var privateDays = PrivateDays()
        for n in 0..<10 {
            privateDays.record([.period,.tired], at: today + Double(n)*86400, calendar: calendar)
        }
        precondition(privateDays.days.count == 7)
        privateDays.erasePeriod()
        precondition(privateDays.days.values.allSatisfy { $0 == [.tired] })
        let last = today + 9*86400
        privateDays.record([.period], at: last, calendar: calendar)
        privateDays.erasePeriod()
        precondition(privateDays.days.count == 6)
        privateDays.record([.pressure], at: last, calendar: calendar)
        precondition(privateDays.suggestion.contains("1 of 7"))
        let json = try JSONEncoder().encode(privateDays)
        let roundTrip = try JSONDecoder().decode(PrivateDays.self, from: json)
        precondition(roundTrip == privateDays)
        privateDays.prune(at: last + 7*86400, calendar: calendar)
        precondition(privateDays.days.isEmpty)
        print("PASS: optional context, deletion, retention and private summary")

        var row = VisitDay(title: "Dec 23")
        let fields = VisitField.allCases
        for (index, field) in fields.enumerated() { row.fields[field] = "<value-\(index)>" }
        let combinations = 1 << fields.count
        for mask in 0..<combinations {
            let choices = Set(fields.indices.filter { mask & (1 << $0) != 0 }.map { fields[$0] })
            let snapshot = VisitPreview(range: "This week", selected: choices, days: [row])
            precondition((snapshot == nil) == choices.isEmpty)
            for (index,field) in fields.enumerated() {
                let shown = snapshot?.text.contains("<value-\(index)>") ?? false
                precondition(shown == choices.contains(field))
            }
        }
        let preview = VisitPreview(range: "Today", selected: [.notes], days: [row])!
        row.fields[.notes] = "late change"
        precondition(!preview.text.contains("late change"))
        precondition(VisitPreview(range: "No entries", selected: [.mood], days: []) == nil)
        print("PASS: \(combinations) sharing combinations and fixed preview")

        var log = ExerciseLog()
        let set = DetectedSet(id: UUID(), day: ExerciseDay.key(today, calendar), name: "Reach", last: today, reps: 5)
        precondition(log.upsert(set, at: today, calendar: calendar))
        precondition(log.reviewSet(set.id, reps: 5, now: today, calendar: calendar))
        precondition(log.sets[0].provenance == "confirmed")
        precondition(log.reviewSet(set.id, reps: 1, now: today, calendar: calendar))
        precondition(log.sets[0].provenance == "corrected" && log.sets[0].reps == 5)
        precondition(!log.reviewSet(set.id, reps: 0, now: today, calendar: calendar))
        precondition(!log.upsert(set, at: today, calendar: calendar))
        precondition(log.reps(today, calendar: calendar) == 1 && log.count(today, calendar: calendar) == nil)
        let bytes = try JSONEncoder().encode(log)
        let copy = try JSONDecoder().decode(ExerciseLog.self, from: bytes)
        precondition(copy == log)
        precondition(log.reviewSet(set.id, reps: nil, now: today, calendar: calendar))
        precondition(log.reps(today, calendar: calendar) == 5)
        precondition(log.sets[0].provenance == "estimated")
        let old = Data(#"{"edited":0,"entries":[],"detected":[{"id":"00000000-0000-0000-0000-000000000001","day":"2026-12-23","name":"Reach","last":0,"reps":5}]}"#.utf8)
        let migrated = try JSONDecoder().decode(ExerciseLog.self, from: old)
        precondition(migrated.valid && migrated.sets[0].reviewedReps == nil)
        print("PASS: 2.4 migration, corrections, confirmation, undo, snapshot and goal separation")
    }
}
