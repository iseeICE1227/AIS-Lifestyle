import Foundation
enum Lab {
    static let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    static let phone = root.appendingPathComponent("phone")
    static let watch = root.appendingPathComponent("watch")
    static var now = ISO8601DateFormatter().date(from:"2026-12-23T18:00:00Z")!
    static var phonePolicy = QuietPolicy()
    static var watchPolicy = QuietPolicy()
    static var taps = 0
}
@MainActor final class WCSession {
    static let `default` = WCSession()
    static func isSupported() -> Bool { true }
    enum Activation { case activated }
    let activationState = Activation.activated
    var isReachable = true
    var receivedApplicationContext: [String: Any] = [:]
    var applicationContext: [String: Any] = [:]
    var sent = 0
    var reply: (([String:Any])->Void)?
    func updateApplicationContext(_ v:[String:Any]) throws {applicationContext = v}
    func sendMessage(_ msg:[String:Any],replyHandler:@escaping ([String:Any])->Void,errorHandler:@escaping (Error)->Void) {
        sent += 1
        reply=replyHandler
    }
}
@MainActor final class WKInterfaceDevice {
    static func current()->WKInterfaceDevice { WKInterfaceDevice() }
    enum Haptic {case notification}
    func play(_ type:Haptic) { Lab.taps += 1 }
}

// Fixture setup only. Simulate the user checking the first history, and
// verify it could not affect the saved phone log before confirmation.
@MainActor func confirmSeed(_ phone: PhoneStore, _ expected: ExerciseLog) {
    precondition(phone.state.log == ExerciseLog() && phone.historyNeedsReview)
    guard let offer=phone.pendingLog else {fatalError("Missing first comparison")}
    precondition(offer.firstImport && offer.incoming==expected)
    precondition(phone.useReviewedWatchCopy(offer))
    precondition(!phone.useReviewedWatchCopy(offer) && !phone.historyNeedsReview)
    precondition(phone.state.log==expected)
}

@main struct Pair {
    @MainActor static func main() async throws {
        let id=CommandLine.arguments[1],fm=FileManager.default
        defer { try? fm.removeItem(at:Lab.root) }
        let open=Lab.now
        Lab.now=open-86400
        if id=="legacy" {
            var legacy = ExerciseState()
            legacy.allowed = true
            try fm.createDirectory(at:Lab.watch,withIntermediateDirectories:true)
            try JSONEncoder().encode(legacy).write(to:Lab.watch.appendingPathComponent("AISExercises-v1.json"))
        }
        let phone=PhoneStore.shared, watch=WatchStore.shared
        if id=="legacy" {
            precondition(!watch.checksEnabled && !watch.state.allowed)
            print("PASS: legacy consent is off on relaunch.")
            return
        }
        if id=="fresh-sync" {
            let session=WCSession.default
            let key="AIS.exerciseLog.v3", refresh="AIS.logRefresh.v32"
            precondition(watch.finish(at:open,completed:true,brace:.off,comfort:nil))
            let data=session.applicationContext[key] as! Data
            session.applicationContext=["other":"preserved"]
            phone.receive(data)
            let first=session.applicationContext[refresh] as! String
            precondition(phone.state.log.entries.isEmpty && session.applicationContext["other"] as? String=="preserved")
            phone.retryHistory()
            let latest=session.applicationContext[refresh] as! String
            precondition(first != latest)
            session.applicationContext=[:]
            watch.receivePhoneContext(nil,refresh:first)
            phone.receive(session.applicationContext[key] as! Data,echo:session.applicationContext[refresh] as? String)
            precondition(phone.state.log.entries.isEmpty)
            watch.receivePhoneContext(nil,refresh:latest)
            let response=session.applicationContext
            phone.receive(response[key] as! Data,echo:response[refresh] as? String)
            confirmSeed(phone, watch.state.log)
            precondition(phone.state.log == watch.state.log && phone.syncWarning == nil)
            print("PASS: fresh context, replaced request, stale echo refusal and Watch-to-phone confirmation with no plan.")
            return
        }
        if id=="restore" {
            var writer = ExerciseState()
            let one = DetectedSet(id:UUID(), day:ExerciseDay.key(open),name:"Practice",last:open,reps:6,reviewedReps:4)
            precondition(writer.log.upsert(one,at:open))
            var rollback = writer
            precondition(writer.log.reviewSet(one.id,reps:2,now:open+50))
            phone.receive(try JSONEncoder().encode(writer.log))
            precondition(phone.state.log == ExerciseLog())
            phone.receive(try JSONEncoder().encode(writer.log), echo:WCSession.default.applicationContext["AIS.logRefresh.v32"] as? String)
            confirmSeed(phone, writer.log)
            precondition(phone.state.log.reps(open)==2)
            precondition(rollback.record(at:open+200,completed:false,brace:.off,comfort:nil))
            phone.receive(try JSONEncoder().encode(rollback.log))
            guard let first=phone.pendingLog else { fatalError("No review offered") }
            precondition(phone.state.log.reps(open)==2 && phone.syncWarning != nil)
            precondition(rollback.log.reviewSet(one.id,reps:3,now:open+201))
            phone.receive(try JSONEncoder().encode(rollback.log))
            precondition(!phone.useReviewedWatchCopy(first) && phone.state.log.reps(open)==2)
            let superseded=phone.pendingLog!
            phone.receive(Data([0x01]))
            precondition(phone.pendingLog==nil && !phone.useReviewedWatchCopy(superseded))
            phone.receive(try JSONEncoder().encode(rollback.log))
            guard let latest=phone.pendingLog else { fatalError("Missing current review") }
            precondition(phone.useReviewedWatchCopy(latest))
            precondition(phone.state.log.reps(open)==3 && phone.pendingLog==nil && phone.syncWarning==nil)
            precondition(!phone.useReviewedWatchCopy(latest))
            let saved=try JSONDecoder().decode(ExerciseState.self,from:Data(contentsOf:Lab.phone.appendingPathComponent("AISExercises-v1.json")))
            precondition(saved.log==rollback.log && saved.conflictAt==nil)
            print("PASS: conflicting Watch copy held, stale confirmation refused, latest explicit decision saved once.")
            return
        }
        if id=="upgrade" {
            var writer=ExerciseState()
            precondition(writer.record(at:open,completed:true,brace:.off,comfort:3))
            var fields=try JSONSerialization.jsonObject(with:JSONEncoder().encode(writer.log)) as! [String:Any]
            fields.removeValue(forKey:"changeID")
            fields.removeValue(forKey:"ancestors")
            let old=try JSONSerialization.data(withJSONObject:fields)
            let legacy=try JSONDecoder().decode(ExerciseLog.self,from:old)
            precondition(legacy.valid && legacy.changeID==nil)
            phone.receive(old)
            precondition(phone.state.log.entries.isEmpty && phone.syncWarning != nil && phone.pendingLog==nil)
            var migrated=ExerciseState()
            migrated.log=legacy
            var new=legacy
            new.touch(open+2)
            precondition(migrated.accept(new) == .apply)
            phone.receive(try JSONEncoder().encode(new))
            precondition(phone.state.log == ExerciseLog())
            phone.receive(try JSONEncoder().encode(new), echo:WCSession.default.applicationContext["AIS.logRefresh.v32"] as? String)
            confirmSeed(phone, new)
            precondition(phone.state.log==new && phone.syncWarning==nil)
            let session=WCSession.default
            session.applicationContext=["AIS.exercises.v1":old,"unrelated":"keep"]
            precondition(watch.finish(at:open,completed:true,brace:.off,comfort:nil))
            precondition(session.applicationContext["AIS.exerciseLog.v3"] is Data)
            precondition(session.applicationContext["AIS.exercises.v1"]==nil && session.applicationContext["unrelated"] as? String=="keep")
            print("PASS: older rows readable, unversioned changes held, matching migration and split message keys.")
            return
        }
        phone.setTarget(2)
        let packet=try JSONEncoder().encode(phone.state.plan)
        if id=="size" {
            for n in [60000,59999] {
                watch.receive(packet+Data(repeating: 32,count:n-packet.count))
                precondition((watch.syncWarning != nil) == (n == 60000))
                print("bytes",n,"target",watch.state.plan.target,"warning",watch.syncWarning != nil)
            }
            return
        }
        watch.receive(packet)
        if id=="bad-context" {
            watch.receive(Data([0x01]))
            precondition(watch.syncWarning != nil)
        }
        if id=="conflict" {
            var clash=phone.state.plan
            clash.target=3
            watch.receive(try JSONEncoder().encode(clash))
            watch.receive(packet)
            precondition(watch.syncWarning != nil && watch.state.plan.target==2)
        }
        Lab.now=open
        if id != "missing" {
            precondition(watch.finish(at:open,completed:true,brace:.unspecified,comfort:nil))
        }
        if id=="met" {
            precondition(watch.finish(at:open,completed:true,brace:.unspecified,comfort:nil))
        }
        watch.configure(allowed:true,hour:18)
        watch.scene(active:true)
        let wc=WCSession.default
        Lab.now=open+599
        watch.evaluate()
        precondition(wc.reply==nil)
        Lab.now=open+600
        if id=="offline" { wc.isReachable=false }
        if id=="pause-before" { Lab.phonePolicy.paused=true }
        if id=="write-failure" {
            try fm.moveItem(at:Lab.watch,to:Lab.root.appendingPathComponent("held"))
            try Data([1]).write(to:Lab.watch)
            watch.configure(allowed:false,hour:18)
            precondition(watch.problem != nil && !watch.checksEnabled)
            print("opt-out attempted, write failure shown",watch.problem != nil,"still allowed",watch.checksEnabled)
            try fm.removeItem(at:Lab.watch)
            try fm.moveItem(at:Lab.root.appendingPathComponent("held"),to:Lab.watch)
        }
        watch.evaluate()
        let cached=phone.planReply()
        if id=="pause-in-flight" { Lab.phonePolicy.paused=true }
        if id=="edited-in-flight" || id=="edited-before" { phone.markRevision() }
        if id=="pause-watch" { Lab.watchPolicy.paused=true }
        if id=="off" { watch.configure(allowed:false,hour:18) }
        if id=="leave" { watch.scene(active:false) }
        if id=="timer" { watch.startTimer() }
        if id=="motion" { precondition(watch.claimCapture(UUID())) }
        if id=="closed" { Lab.now=open+7200 }
        if id=="late" { try await Task.sleep(for:.milliseconds(10100)) }
        let reply = id=="edited-before" ? phone.planReply() : cached
        wc.reply?(reply)
        try await Task.sleep(for:.milliseconds(35))
        wc.reply?(reply)
        try await Task.sleep(for:.milliseconds(35))
        if id=="rollback" {
            for shift:Double in [86400,1800] {
                Lab.now=open+shift
                _=watch.finish(at:Lab.now,completed:false,brace:.off,comfort:nil)
                watch.evaluate()
                Lab.now=Lab.now+600
                watch.evaluate()
                wc.reply?(phone.planReply())
                try await Task.sleep(for:.milliseconds(50))
                print("rollback offset seconds",shift,"current local day",ExerciseDay.key(Lab.now),"cumulative tap calls",Lab.taps)
            }
        }
        if id=="bad-context" {
            precondition(watch.syncWarning == nil && watch.state.review?.state == .prompted)
            watch.receive(packet)
            watch.evaluate()
            wc.reply?(phone.planReply())
            try await Task.sleep(for:.milliseconds(50))
            print("after two valid replies and same-version context, warning persists",watch.syncWarning != nil)
        }
        precondition(Lab.taps == 0)
        if id=="positive" { precondition(wc.sent==1 && watch.state.review?.state == .prompted) }
        if id=="rollback" { precondition(wc.sent==2 && watch.state.review?.day=="2026-12-24") }
        if id=="write-failure" || id=="offline" { precondition(wc.sent==0) }
        if id=="missing" { precondition(watch.state.review?.state == .missing) }
        if id=="met" { precondition(watch.state.review?.state == .met) }
        if id=="conflict" {
            precondition(watch.syncWarning != nil && watch.state.review?.state != .prompted)
            phone.markRevision()
            watch.receive(try JSONEncoder().encode(phone.state.plan))
            precondition(watch.syncWarning == nil && watch.state.conflictAt == nil)
        }
        if !["positive","rollback","bad-context","pause-in-flight","edited-in-flight"].contains(id) {
            precondition(watch.state.review?.state != .prompted)
        }
        print("PASS",id,"requests",wc.sent,"tap calls",Lab.taps,"status",watch.state.review?.status ?? "none")
    }
}
