import Foundation

@main
struct ExerciseTests {
    static func main() throws {
        var checks = 0
        func check(_ condition: Bool, line: Int = #line) {
            precondition(condition, "Failed at ExerciseTests.swift line \(line)")
            checks += 1
        }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = ISO8601DateFormatter().date(from: "2026-12-23T18:00:00Z")!
        let later = now.addingTimeInterval(600)
        let close = now.addingTimeInterval(7200)
        var plan = ExercisePlan()
        check(!plan.active)
        check(ExerciseReview.begin(plan, now: now, hour: 18, calendar: cal) == nil)
        plan.replace(with: 5, at: now, calendar: cal)
        check(plan.target == 5 && plan.revisionDay == nil)
        check(ExerciseReview.begin(plan, now: now-1, hour: 18, calendar: cal) == nil)
        let baseline = ExerciseReview.begin(plan, now: now, hour: 18, calendar: cal)!
        check(baseline.state == .waiting && baseline.due == later && baseline.closes == close)
        check(ExerciseReview.begin(plan, now: close-600, hour: 18, calendar: cal)?.state == .expired)
        var lowered = plan
        lowered.replace(with: 3, at: now+60, calendar: cal)
        check(ExerciseReview.begin(lowered, now: later, hour: 18, calendar: cal)?.state == .heldRevision)
        check(ExerciseReview.begin(lowered, now: now+86400, hour: 18, calendar: cal)?.state == .waiting)
        func scenario(_ at: Date, _ count: Int?, _ allowed: Bool, _ state: ExerciseReview.State,
                      using current: ExercisePlan) {
            var r = baseline
            let alert = r.check(plan: current, count: count, allowed: allowed, now: at, calendar: cal)
            check(r.state == state)
            check(alert == (state == .prompted))
            if state != .waiting {
                check(!r.check(plan: plan, count: 0, allowed: true, now: later+1, calendar: cal))
                check(r.state == state)
            }
        }
        scenario(later-1, 3, true, .waiting, using: plan)
        scenario(later, 3, true, .prompted, using: plan)
        scenario(later, 3, true, .heldRevision, using: lowered)
        scenario(later, 3, false, .blocked, using: plan)
        scenario(later, 5, false, .met, using: plan)
        scenario(later, 6, true, .met, using: plan)
        scenario(later, nil, true, .missing, using: plan)
        scenario(later, 0, true, .prompted, using: plan)
        scenario(close, 3, true, .expired, using: plan)
        scenario(now+86400, 3, true, .expired, using: plan)
        var sameCount = plan
        sameCount.flagRevision(at: now+5, calendar: cal)
        check(sameCount.target == 5 && sameCount.edited > plan.edited)
        scenario(later, 2, true, .heldRevision, using: sameCount)
        var switchedOff = plan
        switchedOff.replace(with: 0, at: later, calendar: cal)
        scenario(later, 1, true, .heldRevision, using: switchedOff)
        var state = ExerciseState()
        state.accept(plan)
        state.review = baseline
        check(state.log.count(now, calendar: cal) == nil)
        state.started = now-620
        check(state.record(at: now, completed: false, brace: .on, comfort: 2, calendar: cal))
        check(state.log.count(now, calendar: cal) == 0)
        check(state.started == nil && state.log.entries.first?.seconds == 620)
        check(!state.record(at: now, completed: true, brace: .on, comfort: 6, calendar: cal))
        for _ in 1...3 { check(state.record(at: now, completed: true, brace: .off, comfort: nil, calendar: cal)) }
        let stale = state.log
        check(stale.count(now, calendar: cal) == 3)
        for _ in 1...2 { check(state.record(at: later, completed: true, brace: .unspecified, comfort: 5, calendar: cal)) }
        let corrected = state.log
        state.accept(stale)
        state.accept(corrected)
        check(state.log == corrected && corrected.entries.count == 6)
        let observed = state.log.count(later, calendar: cal)
        check(!state.review!.check(plan: plan, count: observed, allowed: true, now: later, calendar: cal))
        check(state.review?.state == .met)
        state.accept(lowered)
        state.accept(plan)
        check(state.plan == lowered)
        var deleted = corrected
        deleted.entries.removeAll()
        deleted.touch(later, calendar: cal)
        state.accept(deleted)
        state.accept(stale)
        check(state.log.entries.isEmpty)
        var duplicate = corrected
        duplicate.entries.append(corrected.entries[0])
        duplicate.touch(later+1, calendar: cal)
        state.accept(duplicate)
        check(state.log.entries.isEmpty)
        state.started = now+1
        check(!state.record(at: now, completed: true, brace: .on, comfort: nil, calendar: cal))
        state.started = now-86401
        check(!state.record(at: now, completed: true, brace: .on, comfort: nil, calendar: cal))
        state.started = now
        let payload = try JSONEncoder().encode(state)
        let restored = try JSONDecoder().decode(ExerciseState.self, from: payload)
        check(restored == state && restored.valid)
        var week = corrected
        week.touch(now+6*86400, calendar: cal)
        check(week.entries.count == 6)
        week.touch(now+7*86400, calendar: cal)
        check(week.entries.isEmpty)
        var zone = cal
        zone.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        check(ExerciseDay.key(now, zone) == "2026-12-24")
        check(ExerciseDay.key(now, cal) == "2026-12-23")
        var limit = ExerciseState()
        for _ in 1...160 {
            precondition(limit.record(at: now, completed: true, brace: .unspecified, comfort: 5, calendar: cal))
        }
        check(!limit.record(at: now, completed: true, brace: .on, comfort: nil, calendar: cal))
        check(try JSONEncoder().encode(limit.log).count < 60_000)
        check(ExercisePolicy.step(revised: true, updatedMet: nil) == .withhold)
        check(ExercisePolicy.step(revised: false, updatedMet: nil) == .wait)
        check(ExercisePolicy.step(revised: false, updatedMet: true) == .withhold)
        check(ExercisePolicy.step(revised: false, updatedMet: false) == .propose)
        // A 2.3 payload omits the optional motion field.
        let oldJSON = Data(#"{"edited":0,"entries":[]}"#.utf8)
        var automatic = try JSONDecoder().decode(ExerciseLog.self, from: oldJSON)
        check(automatic.sets.isEmpty && automatic.reps(now, calendar: cal) == nil)
        var first = DetectedSet(id: UUID(), day: ExerciseDay.key(now, cal),
                                name: "Plan A", last: now, reps: 2)
        check(automatic.upsert(first, at: now, calendar: cal))
        check(automatic.count(now, calendar: cal) == nil)
        check(automatic.reps(now, calendar: cal) == 2)
        let oldSet = first
        first.reps = 3
        first.last = now+4
        check(automatic.upsert(first, at: now+4, calendar: cal))
        check(automatic.upsert(first, at: now+4, calendar: cal))
        check(!automatic.upsert(oldSet, at: now+5, calendar: cal))
        check(automatic.sets.count == 1 && automatic.reps(now, calendar: cal) == 3)
        first.reps = 1
        check(!automatic.upsert(first, at: now+6, calendar: cal))
        check(!DetectedSet.allowed(" "))
        check(!DetectedSet.allowed("Name\nSecond line"))
        check(!DetectedSet.allowed(String(repeating: "x", count: 33)))
        let encoded = try JSONEncoder().encode(automatic)
        let phoneCopy = try JSONDecoder().decode(ExerciseLog.self, from: encoded)
        check(phoneCopy.valid && phoneCopy == automatic)
        automatic.deleteSet(first.id, at: now+10)
        check(automatic.sets.isEmpty)
        var oldAuto = phoneCopy
        oldAuto.touch(now+7*86400, calendar: cal)
        check(oldAuto.sets.isEmpty)
        for i in 0..<73 {
            let item = DetectedSet(id: UUID(), day: ExerciseDay.key(now, cal),
                                   name: String(repeating: "X", count: 32), last: now+Double(i), reps: 999)
            precondition(limit.log.upsert(item, at: item.last, calendar: cal))
        }
        check(limit.log.sets.count == 72 && limit.log.entries.count == 160)
        check(try JSONEncoder().encode(limit.log).count < 60_000)
        check(limit.log.count(now, calendar: cal) == 160)
        check(limit.log.reps(now, calendar: cal) == 72*999)
        print("PASS: \(checks) exercise checks")
    }
}
