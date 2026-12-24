@main struct IntentTests {
 @MainActor static func main() throws {
  let fm=FileManager.default, start=Lab.now
  defer {try? fm.removeItem(at:Lab.root)}
  let file=Lab.phone.appendingPathComponent("AISExercises-v1.json")
  let receipt=Lab.phone.appendingPathComponent("AIS-LogIntent-v1.json")
  let backup=Lab.phone.appendingPathComponent("baseline.json")
  let enc=JSONEncoder()
  let key="AIS.logRefresh.v32"
  var phone=PhoneStore.shared
  func refresh(_ log:ExerciseLog) throws {
   phone.retryHistory()
   phone.receive(try enc.encode(log),echo:WCSession.default.applicationContext[key] as? String)
  }
  func interrupt() throws {
   try fm.moveItem(at:file,to:backup)
   try fm.createDirectory(at:file,withIntermediateDirectories:false)
  }
  func recover() throws {
   try fm.removeItem(at:file)
   try fm.moveItem(at:backup,to:file)
   phone=PhoneStore()
  }
  var origin=ExerciseState()
  precondition(origin.record(at:start,completed:false,brace:.off,comfort:nil))
  try refresh(origin.log)
  confirmSeed(phone, origin.log)
  precondition(phone.state.log==origin.log)
  var early=origin
  let id=UUID()
  let row=DetectedSet(id:id,day:ExerciseDay.key(start),name:"Reach",last:start+1,reps:2)
  precondition(early.log.upsert(row,at:start+1))
  var latest=early.log
  latest.deleteSet(id,at:start+2)
  try interrupt()
  phone.receive(try enc.encode(latest))
  let data=try Data(contentsOf:receipt)
  let obj=try JSONSerialization.jsonObject(with:data) as! [String:Any]
  let mark=obj["mark"] as! [String:Any]
  precondition(Set(obj.keys)==["mark","requiresReview"] && Set(mark.keys)==["changeID","edited"])
  try recover()
  var branch=early
  precondition(branch.record(at:start+3,completed:true,brace:.off,comfort:nil))
  try interrupt()
  try refresh(branch.log)
  precondition(phone.state.log.sets.isEmpty && phone.problem != nil)
  try recover()
  try refresh(branch.log)
  precondition(phone.pendingLog?.incoming==branch.log && phone.state.log.sets.isEmpty)
  let stale=phone.pendingLog!
  latest.touch(start+4)
  try refresh(latest)
  precondition(!phone.useReviewedWatchCopy(stale))
  precondition(phone.useReviewedWatchCopy(phone.pendingLog!) && phone.state.log==latest)
  precondition(!fm.fileExists(atPath:receipt.path))
  print("PASS: interrupted branch review survived a second failure. Stale approval refused. Receipt contained only revision metadata.")
  var next=latest
  next.touch(start+5)
  try interrupt()
  phone.receive(try enc.encode(next))
  let pending=try Data(contentsOf:receipt)
  try recover()
  next.touch(start+6)
  try refresh(next)
  precondition(phone.state.log==next && phone.pendingLog==nil)
  try interrupt()
  next.touch(start+7)
  phone.receive(try enc.encode(next))
  let exact=try Data(contentsOf:receipt)
  try recover()
  try refresh(next)
  try exact.write(to:receipt)
  phone=PhoneStore()
  precondition(phone.state.log==next && !fm.fileExists(atPath:receipt.path))
  print("PASS: true successor advanced automatically. Post-commit receipt cleanup is idempotent.")
  try Data(pending.prefix(3)).write(to:receipt)
  phone=PhoneStore()
  var later=next
  later.touch(start+8)
  try refresh(later)
  let intact=try Data(contentsOf:receipt)
  precondition(phone.state.log==next && phone.problem != nil && intact==pending.prefix(3))
  try fm.removeItem(at:receipt)
  try refresh(later)
  precondition(phone.state.log==later && phone.problem==nil)
  print("PASS: unreadable intent blocked replacement until the storage issue was resolved.")
  try fm.createDirectory(at:receipt,withIntermediateDirectories:false)
  var proposed=later
  proposed.touch(start+9)
  phone.receive(try enc.encode(proposed))
  precondition(phone.problem != nil && phone.state.log==later && phone.state.reviewMark?.changeID==proposed.changeID)
  try fm.removeItem(at:receipt)
  phone=PhoneStore()
  try refresh(proposed)
  precondition(phone.pendingLog?.incoming==proposed && phone.state.log==later)
  precondition(phone.useReviewedWatchCopy(phone.pendingLog!) && phone.state.log==proposed)
  print("PASS: blocked receipt path forced a durable comparison checkpoint in the main store.")

  // A duplicate reply and a metadata-only revision must not unlock a branch.
  phone=PhoneStore()
  try refresh(proposed)
  var newer=proposed
  newer.touch(start+10)
  try refresh(newer)
  precondition(phone.state.log==newer && phone.pendingLog==nil)
  var changed=phone.state
  precondition(changed.record(at:start+11,completed:true,brace:.off,comfort:nil))
  try refresh(changed.log)
  precondition(phone.pendingLog?.incoming==changed.log && phone.state.log==newer)
  let firstOffer=phone.pendingLog!
  phone=PhoneStore()
  try refresh(changed.log)
  precondition(!phone.useReviewedWatchCopy(firstOffer))
  precondition(phone.useReviewedWatchCopy(phone.pendingLog!))
  var live=changed.log
  let addition=DetectedSet(id:UUID(),day:ExerciseDay.key(start),name:"Reach",last:start+12,reps:4)
  precondition(live.upsert(addition,at:start+12))
  try refresh(live)
  precondition(phone.state.log==live && phone.pendingLog==nil)
  phone=PhoneStore()
  var revision=live
  precondition(revision.reviewSet(addition.id,reps:3,now:start+13))
  try refresh(revision)
  precondition(phone.state.log==live && phone.pendingLog?.incoming==revision)
  precondition(phone.useReviewedWatchCopy(phone.pendingLog!))
  phone=PhoneStore()
  revision.deleteSet(addition.id,at:start+14)
  try refresh(revision)
  precondition(phone.state.log==revision && phone.pendingLog==nil)
  print("PASS: launch protection survived duplicate, metadata change and restart. Reviewed edits resumed live sync. Pure deletion propagated.")
 }
}
