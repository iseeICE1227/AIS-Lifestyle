import Foundation
class WCSession {
 static let `default` = WCSession()
 static func isSupported() -> Bool { true }
 enum Activation { case activated }
 let activationState = Activation.activated
 let isReachable = true
 var receivedApplicationContext: [String: Any] = [:]
 var applicationContext: [String: Any] = [:]
 func updateApplicationContext(_ v:[String:Any]) throws {applicationContext = v}
 func sendMessage(_ msg: [String:Any], replyHandler: @escaping ([String:Any])->Void, errorHandler: @escaping (Error)->Void) {}
}
class WKInterfaceDevice {
 static func current()->WKInterfaceDevice { WKInterfaceDevice() }
 enum Haptic {case notification, click, success}
 var wristLocation: Side { .left }
 var crownOrientation: Side { .left }
 enum Side: Int { case left }
 func play(_ type:Haptic) {}
}

nonisolated class WKExtendedRuntimeSession: @unchecked Sendable {
    weak var delegate: WKExtendedRuntimeSessionDelegate?
    func start() {}
    func invalidate() {}
    enum State { case running }
    var state: State { .running }
}
nonisolated enum WKExtendedRuntimeSessionInvalidationReason { case error }
nonisolated protocol WKExtendedRuntimeSessionDelegate: AnyObject {
    func extendedRuntimeSessionDidStart(_ session: WKExtendedRuntimeSession)
    func extendedRuntimeSessionWillExpire(_ session: WKExtendedRuntimeSession)
    func extendedRuntimeSession(_ session: WKExtendedRuntimeSession, didInvalidateWith reason: WKExtendedRuntimeSessionInvalidationReason, error: Error?)
}
nonisolated struct CMDeviceMotion {
    struct Vector { var x,y,z: Double }
    let gravity, userAcceleration, rotationRate: Vector
    let timestamp: Double
}
@MainActor final class CMMotionManager {
 typealias Callback = @Sendable (CMDeviceMotion?, Error?) -> Void
 static var callback: Callback?
 var isDeviceMotionAvailable = true
 var deviceMotionUpdateInterval: Double = 0
 func startDeviceMotionUpdates(to queue: OperationQueue, withHandler handler: @escaping @Sendable (CMDeviceMotion?,Error?)->Void) { Self.callback = handler }
 func stopDeviceMotionUpdates() { Self.callback = nil }
}

@MainActor enum CaptureLab {
    static let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    static var t=0.0
    static func sample(_ q: Double, _ speed: Double, axis:Double = 0) {
        t += 0.04
        let motion=CMDeviceMotion(gravity: .init(x:sin(q)*cos(axis),y:sin(q)*sin(axis),z:-cos(q)),
             userAcceleration:.init(x:0.015*speed,y:0,z:0),
             rotationRate:.init(x:speed*sin(axis),y:-speed*cos(axis),z:0), timestamp:t)
        CMMotionManager.callback?(motion,nil)
    }
    static func rest(_ n:Int=110) { for _ in 0..<n { sample(0,0) } }
    static func cycle(_ angle: Double = 0) {
        for i in 0...75 {
            let x=Double(i)*2*Double.pi/75
            sample((1-cos(x))/2,Double.pi*sin(x)/3, axis:angle * Double.pi / 180)
        }
        rest(18)
    }
}

@main struct CoachChecks {
    @MainActor static func main() throws {
        let root=CaptureLab.root, fm=FileManager.default
        defer { try? fm.removeItem(at:root) }
        let store=ExerciseStore.shared
        let teacher=MotionCoach()
        teacher.begin(name:"Reach")
        CaptureLab.rest()
        for _ in 0..<3 { CaptureLab.cycle() }
        precondition(!teacher.active && store.state.log.sets.isEmpty)
        let stored=MotionCoach()
        precondition(stored.available.count==1 && stored.available[0].spread != nil)
        let original=stored.available[0]
        precondition(original.turnSpread != nil && original.variants?.count == 15)
        let file=root.appendingPathComponent("AIS-MotionPatterns-v1.json")
        // Older JSON has neither spread nor closeMatch. Mix it with an
        // overlapping template to test the safe, non-destructive fallback.
        let legacy=ExercisePattern(id:UUID(),name:"Older",placement:original.placement,features:original.features)
        try JSONEncoder().encode([original,legacy]).write(to:file)
        stored.reload()
        precondition(stored.available.count==2 && !stored.combinedAvailable())
        stored.begin()
        precondition(!stored.active && !store.sensing)
        stored.begin(only:legacy.id)
        precondition(stored.active && stored.singleName=="Older")
        let late=CMMotionManager.callback
        CaptureLab.rest(); CaptureLab.cycle()
        precondition(store.state.log.sets.isEmpty)
        stored.pauseCounting()
        precondition(stored.paused && CMMotionManager.callback==nil)
        stored.resumeCounting()
        late?(nil,nil)
        precondition(stored.active)
        CaptureLab.rest(); CaptureLab.cycle()
        precondition(stored.total==0)
        CaptureLab.cycle()
        let id=store.state.log.sets.first?.id
        precondition(id != nil && stored.total==2)
        CaptureLab.cycle()
        precondition(stored.total==3 && store.state.log.sets.count==1 && store.state.log.sets.first?.id==id)
        let other=MotionCoach()
        other.begin(only: legacy.id)
        precondition(!other.active && stored.active && store.sensing)
        other.stop()
        let foreign=UUID()
        store.releaseCapture(foreign)
        store.startTimer()
        precondition(store.sensing && store.state.started == nil)
        let item=store.state.log.sets[0]
        precondition(!store.saveDetected(item,at:Date(),owner:foreign))
        store.deleteDetected(id)
        store.deleteDetected(nil)
        precondition(store.state.log.sets==[item])
        print("PASS: no second owner, foreign release, timer, foreign write or deletion during capture.")
        let stale=CMMotionManager.callback
        CaptureLab.cycle(15)
        precondition(stored.paused && stored.checkMovement && stored.total==3)
        precondition(stored.latestSavedID==id && CMMotionManager.callback==nil)
        CaptureLab.cycle(15)
        precondition(stored.total==3)
        stored.resumeCounting()
        stale?(nil,nil)
        precondition(stored.active && !stored.paused && !stored.checkMovement)
        CaptureLab.rest(); CaptureLab.cycle()
        precondition(stored.total==3)
        stored.stop()
        precondition(!store.sensing && CMMotionManager.callback==nil && stored.singleName==nil)
        let saved=try JSONDecoder().decode(ExerciseState.self,from:Data(contentsOf:root.appendingPathComponent("AISExercises-v1.json")))
        precondition(saved.log.sets[0].name=="Older" && saved.log.sets[0].reps==3 && saved.log.entries.isEmpty)
        stored.forget(legacy.id)
        let reloaded=MotionCoach()
        precondition(reloaded.combinedAvailable() && reloaded.available.count==1 && reloaded.available[0].id==original.id)
        reloaded.begin()
        precondition(reloaded.singleName=="Reach")
        CaptureLab.rest(); CaptureLab.cycle(15)
        precondition(reloaded.checkMovement && reloaded.paused && reloaded.total==0)
        reloaded.resumeCounting()
        CaptureLab.rest(); CaptureLab.cycle(); CaptureLab.cycle()
        precondition(reloaded.total==2 && store.state.log.sets.count==2 && reloaded.latestSavedID != id)
        let savedID=reloaded.latestSavedID
        let oldStream=CMMotionManager.callback
        reloaded.stop()
        store.deleteDetected(savedID)
        oldStream?(nil,nil)
        precondition(!store.state.log.sets.contains { $0.id==savedID })
        precondition(!store.sensing && reloaded.latestSavedID != nil)
        reloaded.begin(name:"Lift")
        CaptureLab.rest()
        for _ in 0..<3 { CaptureLab.cycle(90) }
        precondition(reloaded.available.count==2 && reloaded.combinedAvailable())
        reloaded.begin()
        precondition(reloaded.active && reloaded.singleName==nil)
        CaptureLab.rest()
        for angle in [0.0,90.0,0.0] {
            CaptureLab.cycle(angle); CaptureLab.cycle(angle)
        }
        precondition(reloaded.total==6 && !reloaded.paused)
        CaptureLab.cycle(12)
        precondition(reloaded.paused && reloaded.checkMovement && reloaded.total==6)
        let contender=MotionCoach()
        contender.begin()
        precondition(!contender.active && store.sensing)
        reloaded.stop()
        store.startTimer()
        precondition(store.state.started != nil && !store.sensing)
        contender.begin()
        precondition(!contender.active)
        store.discardTimer()
        contender.begin(name:"Arc")
        CaptureLab.rest()
        for a in [45.0,45.0,57.0] { CaptureLab.cycle(a) }
        let learned=MotionCoach()
        precondition(learned.available.count==3)
        let arc=learned.available.first { $0.name=="Arc" }!
        learned.begin(only:arc.id)
        CaptureLab.rest()
        for a in [45.0,57.0,45.0,45.0,57.0,45.0] { CaptureLab.cycle(a) }
        precondition(learned.total==6 && !learned.paused)
        learned.stop()
        print("PASS: taught variants survived Watch model reload and mixed six-cycle replay.")
        print("PASS: paired controller accepted A-B-A, held direction change, retained pause ownership and released timer.")
        print("PASS: fresh and legacy single-label guards, auto-pause, stale stream, explicit resume and review ID.")
        print("PASS: Swift to C training, overlap, legacy selection, pause, stale callback, 2+1 same-ID count, disk, stop and forget.")
    }
}
