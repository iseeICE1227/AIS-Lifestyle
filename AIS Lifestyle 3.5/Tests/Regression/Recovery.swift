@main struct Recovery {
  @MainActor static func main() throws {
    let fm=FileManager.default
    defer { try? fm.removeItem(at:Lab.root) }
    let now=Lab.now, id=UUID(), enc=JSONEncoder()
    let mode=CommandLine.arguments[1]
    let edits=mode.contains("257") ? 257 : 2
    let failed=mode.contains("loss")
    var phone=PhoneStore.shared
    var watch=ExerciseState()
    precondition(watch.record(at:now,completed:false,brace:.off,comfort:nil))
    phone.receive(try enc.encode(watch.log))
    precondition(phone.state.log == ExerciseLog())
    phone.receive(try enc.encode(watch.log), echo:WCSession.default.applicationContext["AIS.logRefresh.v32"] as? String)
    confirmSeed(phone, watch.log)
    let file=Lab.phone.appendingPathComponent("AISExercises-v1.json")
    let copy=Lab.phone.appendingPathComponent("staged.json")
    var early=watch.log
    for k in 1..<edits {
        let t=now+Double(k*3)
        let row=DetectedSet(id:id,day:ExerciseDay.key(t),name:"Reach",last:t,reps:k+1)
        precondition(watch.log.upsert(row,at:t))
        if k==1 {early=watch.log}
    }
    Lab.now=now+Double(edits*3)
    watch.log.deleteSet(id,at:Lab.now)
    let latest=watch.log
    precondition(latest.sets.isEmpty && latest.follows(early))
    if failed {
        try fm.moveItem(at:file,to:copy)
        try fm.createDirectory(at:file,withIntermediateDirectories:false)
    }
    phone.receive(try enc.encode(latest))
    let error=phone.problem != nil
    precondition(error==failed)
    if failed {
        try fm.removeItem(at:file)
        try fm.moveItem(at:copy,to:file)
    }
    if mode.contains("restart") {phone=PhoneStore()}
    else if failed {phone.resume()}
    phone.receive(try enc.encode(early))
    let disk=try JSONDecoder().decode(ExerciseState.self,from:Data(contentsOf:file))
    print(mode,"reported write failure",error,"delayed sets on disk",disk.log.sets.count,"review",phone.pendingLog != nil,"notice",phone.problem != nil || phone.syncWarning != nil)
    precondition(disk.log.sets.isEmpty && phone.state.log.sets.isEmpty)
    if failed {
        precondition(phone.syncWarning != nil && phone.pendingLog == nil)
        let token=WCSession.default.applicationContext["AIS.logRefresh.v32"] as! String
        phone.receive(try enc.encode(early),echo:UUID().uuidString)
        precondition(phone.state.log.sets.isEmpty && phone.syncWarning != nil)
        if !mode.contains("restart") {
            phone.receive(try enc.encode(early),echo:token)
            precondition(phone.state.log.sets.isEmpty && phone.syncWarning != nil)
        }
        phone.receive(try enc.encode(latest),echo:token)
    } else { phone.receive(try enc.encode(latest)) }
    if edits==257 {
        precondition(phone.pendingLog?.incoming == latest)
        precondition(phone.useReviewedWatchCopy(phone.pendingLog!))
    }
    precondition(phone.state.log==latest && phone.syncWarning==nil)
    print(mode,"resend final deletion, phone sets",phone.state.log.sets.count,"watch sets",latest.sets.count)
  }
}
