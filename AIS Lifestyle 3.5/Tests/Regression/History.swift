import Foundation
@main struct History {
    static func main() throws {
        let now = ISO8601DateFormatter().date(from:"2026-12-23T06:00:00Z")!
        let item=DetectedSet(id:UUID(),day:ExerciseDay.key(now),name:"Fictional",last:now,reps:6,reviewedReps:4)
        var watch=ExerciseState(),phone=ExerciseState()
        precondition(watch.log.upsert(item,at:now))
        precondition(phone.accept(watch.log) == .apply)
        let backup=watch
        watch.log.deleteSet(item.id,at:now+1)
        let empty=watch.log
        precondition(phone.accept(empty) == .apply)
        var newer=backup
        precondition(newer.record(at:now+7000,completed:false,brace:.off,comfort:nil))
        precondition(phone.accept(backup.log) == .stale)
        precondition(phone.accept(newer.log) == .conflict && phone.log.sets.isEmpty)
        precondition(phone.accept(newer.log,reviewedAgainst:phone.log) == .conflict)
        var missed=ExerciseState()
        precondition(missed.accept(empty) == .apply)
        precondition(missed.accept(newer.log) == .conflict && missed.log.sets.isEmpty)
        print("PASS: after a deletion, stale originals and newer restored branches stayed out, including a receiver first seeing empty history.")
        // Keep original deletion plus 511 further removed IDs. Persist receiver
        // before testing a later edit from the saved old Watch state.
        var seconds=2.0
        for j in 0..<512 {
            let t=now+seconds
            let next=DetectedSet(id:UUID(),day:ExerciseDay.key(t),name:"Example",last:t,reps:3)
            precondition(watch.log.upsert(next,at:t))
            precondition(phone.accept(watch.log) == .apply)
            watch.log.deleteSet(next.id,at:t+1)
            precondition(phone.accept(watch.log) == .apply)
            if j>=510 {
                var copy=try JSONDecoder().decode(ExerciseState.self,from:JSONEncoder().encode(phone))
                precondition(copy.accept(newer.log) == .conflict && copy.log.sets.isEmpty)
                print("PASS: after",j+2,"removals and receiver reload, restored copy held.")
            }
            seconds+=2
        }
        var corrected=backup
        precondition(corrected.log.reviewSet(item.id,reps:2,now:now+50))
        var synced=ExerciseState()
        precondition(synced.accept(corrected.log) == .apply)
        precondition(synced.accept(newer.log) == .conflict)
        precondition(synced.log.reps(now)==2 && synced.log.sets.first?.reps==6)
        print("PASS: reviewed count stayed at 2 and original estimate stayed at 6.")
        var lag=ExerciseState(), writer=backup
        precondition(lag.accept(writer.log) == .apply)
        let earlier=lag.log
        for i in 1...ExerciseLog.historyLimit { writer.log.touch(now+Double(i)) }
        var edge=lag
        precondition(edge.accept(writer.log) == .apply)
        writer.log.touch(now+999)
        precondition(lag.accept(writer.log) == .conflict && lag.log==earlier)
        precondition(lag.accept(writer.log,reviewedAgainst:edge.log) == .conflict)
        precondition(lag.accept(writer.log,reviewedAgainst:earlier) == .apply)
        print("PASS: coalesced 256 edits accepted, 257 held until review against the exact baseline.")
        var cap=ExerciseState()
        for k in 0..<160 {
            cap.started=now-80000
            precondition(cap.record(at:now,completed:true,brace:.unspecified,comfort:5))
            if k<72 {
                let row=DetectedSet(id:UUID(),day:ExerciseDay.key(now),name:String(repeating:"Z",count:32),last:now,reps:999,reviewedReps:998)
                precondition(cap.log.upsert(row,at:now))
            }
        }
        for _ in 0..<300 {cap.log.touch(now)}
        let packet=try JSONEncoder().encode(cap.log)
        precondition(packet.count<60000)
        let roundTrip=try JSONDecoder().decode(ExerciseLog.self,from:packet)
        precondition(roundTrip.valid && roundTrip==cap.log)
        print("PASS: 160 entries, 72 reviewed sets and 256 previous edits fit in",packet.count,"bytes.")
    }
}
