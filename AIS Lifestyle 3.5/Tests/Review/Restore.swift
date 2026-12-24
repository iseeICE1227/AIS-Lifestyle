@main struct Restore {
 @MainActor static func main() throws {
  let fm=FileManager.default
  defer {try? fm.removeItem(at:Lab.root)}
  let mode=CommandLine.arguments[1],gap=Int(CommandLine.arguments[2])!
  let start=Lab.now,enc=JSONEncoder(),id=UUID(),key="AIS.logRefresh.v32"
  var phone=PhoneStore.shared
  var origin=ExerciseState()
  precondition(origin.record(at:start,completed:false,brace:.off,comfort:nil))
  let original=try enc.encode(origin.log)
  phone.receive(original)
  phone.receive(original,echo:WCSession.default.applicationContext[key] as? String)
  confirmSeed(phone, origin.log)
  precondition(phone.state.log==origin.log)
  let file=Lab.phone.appendingPathComponent("AISExercises-v1.json")
  let tmp=Lab.phone.appendingPathComponent("other.json")
  var early=origin
  let row=DetectedSet(id:id,day:ExerciseDay.key(start),name:"Reach",last:start+2,reps:2)
  precondition(early.log.upsert(row,at:start+2))
  var latest=early
  for n in 2..<gap {latest.log.touch(start+Double(n)*2)}
  Lab.now=start+Double(gap)*2
  latest.log.deleteSet(id,at:Lab.now)
  let loss = !mode.contains("durable")
  if loss {
    try fm.moveItem(at:file,to:tmp)
    try fm.createDirectory(at:file,withIntermediateDirectories:false)
  }
  phone.receive(try enc.encode(latest.log))
  precondition((phone.problem != nil)==loss)
  if loss {try fm.removeItem(at:file);try fm.moveItem(at:tmp,to:file)}
  if mode.contains("restart") { phone=PhoneStore() }
  phone.resume()
  phone.receive(try enc.encode(early.log))
  precondition(phone.state.log.sets.isEmpty)
  phone.retryHistory()
  let token=WCSession.default.applicationContext[key] as? String
  var restored=early
  if mode.contains("edit") {
    precondition(restored.record(at:Lab.now+3,completed:true,brace:.off,comfort:nil))
  }
  if mode.contains("good") {restored=latest}
  // Emulate the actual Watch refresh publisher after restoring the test copy.
  try fm.createDirectory(at:Lab.watch,withIntermediateDirectories:true)
  try enc.encode(restored).write(to:Lab.watch.appendingPathComponent("AISExercises-v1.json"))
  WCSession.default.applicationContext=[:]
  let watch=WatchStore.shared
  watch.receivePhoneContext(nil,refresh:token)
  if token==nil {watch.publish()}
  let ctx=WCSession.default.applicationContext
  precondition(ctx[key] as? String == token)
  let message=ctx["AIS.exerciseLog.v3"] as! Data
  phone.receive(message,echo:ctx[key] as? String)
  let disk=try JSONDecoder().decode(ExerciseState.self,from:Data(contentsOf:file))
  precondition(disk.log==phone.state.log)
  precondition(disk.log.sets.isEmpty)
  if mode.contains("edit") {precondition(phone.pendingLog?.incoming == restored.log)}
  if !mode.contains("good") {precondition(phone.syncWarning != nil)}
  print(mode,gap,"issued",token != nil,"restoredRows",disk.log.sets.count,"pending",phone.pendingLog != nil,"warning",phone.syncWarning != nil,"problem",phone.problem != nil)

  // A corrected Watch revision must still be able to converge.
  let stale=phone.pendingLog
  var corrected=latest.log
  corrected.touch(Lab.now+10)
  phone.retryHistory()
  let nextID=WCSession.default.applicationContext[key] as? String
  phone.receive(try enc.encode(corrected),echo:nextID)
  if let stale {precondition(!phone.useReviewedWatchCopy(stale))}
  if let proposal=phone.pendingLog {
    precondition(proposal.incoming == corrected && phone.useReviewedWatchCopy(proposal))
  }
  let final=try JSONDecoder().decode(ExerciseState.self,from:Data(contentsOf:file))
  precondition(final.log==corrected && phone.problem==nil && phone.syncWarning==nil)
  let intent=Lab.phone.appendingPathComponent("AIS-LogIntent-v1.json")
  precondition(!fm.fileExists(atPath:intent.path))
 }
}
