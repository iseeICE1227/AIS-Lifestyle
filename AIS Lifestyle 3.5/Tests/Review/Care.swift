@main struct CareAudit {
 @MainActor static func main() throws {
  let fm=FileManager.default,start=Lab.now,enc=JSONEncoder(),key="AIS.logRefresh.v32"
  defer {try? fm.removeItem(at:Lab.root)}
  print("restart,case,automatic,review,oldPresent,converged")
  for restart in [false,true] {
   for mode in ["newSet","newSession","correct","remove","removeAndAdd","growing"] {
    if fm.fileExists(atPath:Lab.phone.path){try fm.removeItem(at:Lab.phone)}
    WCSession.default.applicationContext=[:]
    var phone=PhoneStore()
    func send(_ log:ExerciseLog) throws {
     phone.retryHistory()
     phone.receive(try enc.encode(log),echo:WCSession.default.applicationContext[key] as? String)
    }
    let old=DetectedSet(id:UUID(),day:ExerciseDay.key(start),name:"Reach",last:start,reps:6)
    var next=ExerciseState()
    precondition(next.log.upsert(old,at:start))
    // The first import must be explicitly reviewed.
    try send(next.log)
    confirmSeed(phone, next.log)
    precondition(phone.state.log==next.log)
    if restart {phone=PhoneStore(); try send(next.log)}
    let id=UUID()
    if mode.hasPrefix("remove") {next.log.deleteSet(old.id,at:start+1)}
    if mode=="correct" {precondition(next.log.reviewSet(old.id,reps:2,now:start+2))}
    if mode=="newSession" {precondition(next.record(at:start+2,completed:true,brace:.off,comfort:nil))}
    if ["newSet","removeAndAdd","growing"].contains(mode) {
      precondition(next.log.upsert(DetectedSet(id:id,day:old.day,name:"Reach",last:start+2,reps:2),at:start+2))
    }
    try send(next.log)
    if mode=="growing" {
     let early=phone.pendingLog
     for n in 3...6 {
      let now=start+Double(n)
      precondition(next.log.upsert(DetectedSet(id:id,day:old.day,name:"Reach",last:now,reps:n),at:now))
      try send(next.log)
     }
     if let early {precondition(!phone.useReviewedWatchCopy(early))}
    }
    let file=Lab.phone.appendingPathComponent("AISExercises-v1.json")
    let disk=try JSONDecoder().decode(ExerciseState.self,from:Data(contentsOf:file))
    precondition(disk.log==phone.state.log)
    let auto=disk.log==next.log
    let review=phone.pendingLog
    if let review {precondition(review.incoming==next.log && phone.useReviewedWatchCopy(review))}
    let final=try JSONDecoder().decode(ExerciseState.self,from:Data(contentsOf:file))
    precondition(final.log==next.log)
    print([String(restart),mode,String(auto),String(review != nil),String(disk.log.sets.contains(old)),String(final.log==next.log)].joined(separator:","))
   }
  }
  let out=URL(fileURLWithPath:CommandLine.arguments[1])
  var result="origin,date,hours,hiddenWest,otherKept,periodErased,staleBlocked,expired\n"
  for zone in ["America/Los_Angeles","Europe/London","Australia/Lord_Howe","Asia/Shanghai","Pacific/Auckland","Pacific/Kiritimati"] {
   var c=Calendar(identifier:.gregorian)
   c.timeZone=TimeZone(identifier:zone)!
   var west=c;west.timeZone=TimeZone(secondsFromGMT:-11*3600)!
   for (m,d) in [(3,5),(3,26),(4,2),(9,24),(10,1),(10,22),(10,29),(12,20)] {
    let stamp=c.date(from:DateComponents(year:2026,month:m,day:d,hour:1))!
    let end=c.date(byAdding:.day,value:7,to:c.startOfDay(for:stamp))!
    let day=ExerciseDay.key(stamp,c)
    let root=Lab.root.appendingPathComponent(UUID().uuidString)
    let a=PrivateSpaceStore(root:root,backupCheck:{_ in true})
    let b=PrivateSpaceStore(root:root,backupCheck:{_ in false})
    a.load(at:stamp)
    var saved=PrivateDays()
    saved.record([.period,.tired,.body],at:stamp,calendar:c)
    precondition(a.persist(saved))
    b.load(at:stamp)
    let hidden=b.history.visible(at:stamp,calendar:west).days.isEmpty
    precondition(hidden == (day>ExerciseDay.key(stamp,west)))
    var reduced=b.history
    reduced.erasePeriod()
    precondition(b.persist(reduced))
    b.load(at:stamp)
    let erased=b.history.days[day]?.contains(.period)==false
    var changed=saved
    changed.record([.period,.body],at:stamp,calendar:c)
    let blocked = !a.persist(changed)
    b.load(at:end-1)
    let kept=b.history.days[day]==[.tired,.body]
    b.load(at:end)
    let expired=b.history.days.isEmpty && !fm.fileExists(atPath:root.appendingPathComponent("PrivateSpace/checkins.json").path)
    precondition(erased && blocked && kept && expired)
    result += [zone,day,String(end.timeIntervalSince(c.startOfDay(for:stamp))/3600),String(hidden),String(kept),String(erased),String(blocked),String(expired)].joined(separator:",")+"\n"
   }
  }
  try result.write(to:out,atomically:true,encoding:.utf8)
 }
}
