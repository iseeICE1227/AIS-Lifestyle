import Foundation
@main struct PrivateAudit {
    @MainActor static func main() throws {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {try? FileManager.default.removeItem(at:root)}
        let zones=["Pacific/Kiritimati","Asia/Tokyo","America/Los_Angeles","America/New_York","Europe/London","Asia/Kathmandu","Pacific/Pago_Pago"]
        var tests=0
        var elapsed=Set<Int>()
        let clock=ISO8601DateFormatter()
        for z in zones {
            var cal=Calendar(identifier:.gregorian)
            cal.timeZone=TimeZone(identifier:z)!
            for stamp in ["2026-03-06T12:00:00Z","2026-10-29T12:00:00Z","2026-12-23T06:00:00Z"] {
                let now=clock.date(from:stamp)!
                let start=cal.startOfDay(for:now)
                let end=cal.date(byAdding:.day,value:7,to:start)!
                elapsed.insert(Int(end.timeIntervalSince(start)/3600))
                let key=ExerciseDay.key(now,cal)
                var original=PrivateDays()
                original.record([.period,.body,.tired],at:now,calendar:cal)
                for d in zones {
                    var other=cal
                    other.timeZone=TimeZone(identifier:d)!
                    precondition(original.visible(at:end,calendar:other).days.isEmpty)
                    precondition(original.visible(at:end-1,calendar:other).days.count==1)
                    if ExerciseDay.key(now,other)<key {
                        precondition(original.visible(at:now,calendar:other).days.isEmpty)
                    }
                    tests+=1
                }
            }
        }
        print("Boundary checks",tests,"elapsed hours",elapsed.sorted())
        let t=clock.date(from:"2026-12-23T06:00:00Z")!
        var a=Calendar(identifier:.gregorian), b=a
        a.timeZone=TimeZone(secondsFromGMT:9*3600)!
        b.timeZone=TimeZone(secondsFromGMT:-8*3600)!
        let id=ExerciseDay.key(t,a)
        let seed=PrivateSpaceStore(root:root,backupCheck:{_ in true})
        let locked=PrivateSpaceStore(root:root,backupCheck:{_ in false})
        seed.load(at:t)
        var full=PrivateDays()
        full.record([.tired,.period,.body],at:t,calendar:a)
        for bits in 0..<8 {
            seed.load(at:t)
            precondition(seed.persist(full))
            locked.load(at:t+43200)
            var change=locked.history
            let keep=Set([PersonalContext.tired,.period,.body].enumerated().compactMap{(bits & (1 << $0.offset)) != 0 ? $0.element:nil})
            change.record(keep,at:t+43200,calendar:b)
            precondition(locked.persist(change))
            locked.load(at:t+43200)
            precondition((locked.history.days[id] ?? [])==keep)
            var add=locked.history
            add.record(keep.union([.pressure]),at:t+43200,calendar:b)
            precondition(!locked.persist(add))
            if bits != 7 {precondition(!seed.persist(full))}
            let end=a.date(byAdding:.day,value:7,to:a.startOfDay(for:t))!
            locked.load(at:end)
            precondition(locked.history.days.isEmpty)
        }
        print("Unverified backup: 8/8 choices persisted, 8/8 additions blocked, 7/7 stale saves blocked, original deadlines preserved")
        seed.load(at:t)
        precondition(seed.persist(full))
        let path=root.appendingPathComponent("PrivateSpace/checkins.json")
        try Data([1,2,3]).write(to:path)
        locked.load(at:t)
        let data=try Data(contentsOf:path)
        precondition(!locked.ready && !locked.persist(PrivateDays()) && data==Data([1,2,3]))
        print("Unreadable fixture remained locked and intact")
    }
}
