import Foundation

@main struct CoreProbes {
    @MainActor static func main() throws {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = ISO8601DateFormatter().date(from: "2026-12-23T18:00:00Z")!
        let key = ExerciseDay.key(now,c)
        let prior = now-86400
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: base) }
        let a = PrivateSpaceStore(root: base)
        let b = PrivateSpaceStore(root: base)
        a.load(at: now)
        var original = PrivateDays()
        original.record([.period, .tired], at: prior, calendar:c)
        original.record([.comfortable], at: now, calendar:c)
        precondition(a.persist(original))
        let file = base.appendingPathComponent("PrivateSpace/checkins.json")
        let flags = try file.deletingLastPathComponent().resourceValues(forKeys: [.isExcludedFromBackupKey])
        print("macOS temporary folder backup exclusion:",flags.isExcludedFromBackup as Any)
        b.load(at: now)
        var redacted = b.history
        redacted.erasePeriod()
        precondition(b.persist(redacted))
        let verifier = PrivateSpaceStore(root: base)
        verifier.load(at: now)
        print("after period erase: period present", verifier.history.days.values.contains { $0.contains(.period) })
        var pending = a.history
        pending.record([.pressure], at: now, calendar:c)
        precondition(!a.persist(pending) && !a.ready)
        verifier.load(at: now)
        print("after stale same-day save from A: prior period present",verifier.history.days.values.contains { $0.contains(.period) })
        precondition(!verifier.history.days.values.contains { $0.contains(.period) })
        a.load(at: now)
        b.load(at:now)
        precondition(b.persist(PrivateDays()))
        print("after erase all: file exists",fm.fileExists(atPath:file.path))
        var another = a.history
        another.eraseDay(key)
        precondition(!a.persist(another) && !a.ready)
        verifier.load(at: now)
        print("after stale delete today: prior private days restored",verifier.history.days.count)
        precondition(verifier.history.days.isEmpty)
        let backupRoot = base.appendingPathComponent("blocked-backup")
        let locked = PrivateSpaceStore(root: backupRoot, backupCheck: { _ in false })
        locked.load(at: now)
        precondition(!locked.persist(original) && locked.ready && locked.error != nil)
        let seeded = PrivateSpaceStore(root: backupRoot, backupCheck: { _ in true })
        seeded.load(at: now)
        precondition(seeded.persist(original))
        locked.load(at: now)
        precondition(locked.ready && locked.error != nil && locked.history == original)
        var less = locked.history
        less.erasePeriod()
        precondition(locked.persist(less) && locked.error != nil)
        let existing = backupRoot.appendingPathComponent("PrivateSpace/checkins.json")
        let priorBytes = try Data(contentsOf: existing)
        var optOut=locked.history
        optOut.erasePeriod()
        precondition(locked.persist(optOut) && locked.error != nil)
        let nextBytes = try Data(contentsOf: existing)
        precondition(nextBytes == priorBytes && !optOut.days.values.contains { $0.contains(.period) })
        print("PASS: prior-file backup warning, deletion with warning and no-write opt-out.")
        precondition(!locked.persist(original))
        precondition(locked.persist(PrivateDays()) && locked.error == nil)
        seeded.load(at: now)
        precondition(seeded.ready && seeded.history.days.isEmpty)
        print("PASS: injected backup failure blocked new data and allowed tag removal and erase-all.")
        var tokyo=c, west=c
        tokyo.timeZone = TimeZone(secondsFromGMT:9*3600)!
        west.timeZone = TimeZone(secondsFromGMT:-8*3600)!
        var crossing = PrivateDays()
        crossing.record([.pressure],at:now,calendar:tokyo)
        print("east day",ExerciseDay.key(now,tokyo),"entries",crossing.days.count)
        crossing.prune(at:now+3600,calendar:west)
        print("west day after one hour",ExerciseDay.key(now+3600,west),"entries",crossing.days.count)
        precondition(crossing.days.count == 1 && crossing.visible(at:now+3600,calendar:west).days.isEmpty)
        precondition(crossing.visible(at:now+86400,calendar:west).days.count == 1)
        crossing.prune(at:now+86400*7,calendar:west)
        precondition(crossing.days.isEmpty)
        var state=ExerciseState()
        let item=DetectedSet(id:UUID(),day:key,name:"Reach",last:now,reps:7)
        precondition(state.log.upsert(item,at:now,calendar:c))
        print("sensor only manual count",state.log.count(now,calendar:c) as Any)
        let ok=state.log.reviewSet(item.id,reps:1,now:now+7*86400,calendar:c)
        print("expired correction success",ok,"sets retained",state.log.sets.count)
        precondition(!ok && state.log.sets.first?.reviewedReps == nil)
        var limit=ExerciseState()
        for i in 0..<160 {
            limit.started=now-86400
            precondition(limit.record(at:now,completed:false,brace:.unspecified,comfort:5,calendar:c))
            if i<73 {
                var next=DetectedSet(id: UUID(),day:key,name:String(repeating:"a",count:32),last:now,reps:999)
                next.reviewedReps=998
                precondition(limit.log.upsert(next,at:now,calendar:c))
            }
        }
        print("capacity",limit.log.entries.count,limit.log.sets.count,"bytes",try JSONEncoder().encode(limit.log).count,"extra entry",limit.record(at:now,completed:true,brace:.on,comfort:1,calendar:c))
        var model = ExercisePlan()
        model.replace(with:2,at:prior,calendar:c)
        var review=ExerciseReview.begin(model, now:now,hour:18,calendar:c)!
        var moved=c
        moved.timeZone=TimeZone(secondsFromGMT:-3*3600)!
        print("opened 18:00 UTC, new local hour",moved.component(.hour,from:now+600),"prompt allowed",review.check(plan:model,count:1,allowed:true,now:now+600,calendar:moved))
        precondition(review.state == .expired)
        var origin = ExerciseState(), receiver = ExerciseState()
        precondition(origin.record(at: now,completed:true,brace:.on,comfort:nil,calendar:c))
        precondition(origin.log.upsert(item,at:now,calendar:c))
        var old=origin.log
        precondition(receiver.accept(old) == .apply)
        origin.log.entries.removeAll()
        origin.log.deleteSet(item.id,at:now+2)
        precondition(receiver.accept(origin.log) == .apply)
        precondition(receiver.accept(old) == .stale)
        let stored = try JSONEncoder().encode(receiver)
        receiver = try JSONDecoder().decode(ExerciseState.self,from:stored)
        old.touch(now+3,calendar:c)
        precondition(receiver.accept(old) == .conflict && receiver.log.entries.isEmpty && receiver.log.sets.isEmpty)
        print("PASS: stale editor, removal, travel, expiry, correction and zone change.")
    }
}
