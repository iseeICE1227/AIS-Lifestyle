@main struct FirstSync {
 @MainActor static func main() throws {
  let tagged=CommandLine.arguments.contains("tagged")
  let fm=FileManager.default
  defer {try? fm.removeItem(at:Lab.root)}
  let start=Lab.now,enc=JSONEncoder(),key="AIS.logRefresh.v32"
  let file=Lab.phone.appendingPathComponent("AISExercises-v1.json")
  let tmp=Lab.phone.appendingPathComponent("original")
  let marker=Lab.phone.appendingPathComponent("AIS-LogIntent-v1.json")
  let watchFile=Lab.watch.appendingPathComponent("AISExercises-v1.json")
  try fm.createDirectory(at:Lab.watch,withIntermediateDirectories:true)
  print("baseline,kind,fault,restart,reply,hadError,oldOnDisk,review,warning,corrected")
  for baseline in ["fresh","plan","emptyRevision","existing"] {
   for kind in ["set","session","correction"] {
    for fault in ["neither","history","receipt","both"] {
     for restart in [false,true] {
      for reply in ["clean","old","edited"] {
       if fm.fileExists(atPath:Lab.phone.path) {try fm.removeItem(at:Lab.phone)}
       try fm.createDirectory(at:Lab.phone,withIntermediateDirectories:true)
       WCSession.default.applicationContext=[:]
       WCSession.default.receivedApplicationContext=[:]
       var phone=PhoneStore()
       func deliver(_ log:ExerciseLog) throws {
        let data=try enc.encode(log)
        phone.receive(data)
        if phone.problem == nil, let echo=WCSession.default.applicationContext[key] as? String {
         phone.receive(data,echo:echo)
        }
       }
       var origin=ExerciseState()
       if baseline=="plan" {phone.setTarget(2)}
       if baseline=="emptyRevision" {origin.log.touch(start)}
       if baseline=="existing" {precondition(origin.record(at:start,completed:false,brace:.off,comfort:nil))}
       if origin.log.changeID != nil {try deliver(origin.log)}
       if baseline=="existing" {confirmSeed(phone, origin.log)}
       precondition(phone.state.log==origin.log)
       let hadFile=fm.fileExists(atPath:file.path)
       precondition(hadFile == (baseline != "fresh"))
       var old=origin
       let id=UUID()
       if kind=="session" {precondition(old.record(at:start+1,completed:true,brace:.on,comfort:3))}
       else {
        let item=DetectedSet(id:id,day:ExerciseDay.key(start),name:"Reach",last:start+1,reps:6)
        precondition(old.log.upsert(item,at:start+1))
       }
       var clean=old
       if kind=="session" {clean.log.entries.removeFirst();clean.log.touch(start+2)}
       else if kind=="correction" {precondition(clean.log.reviewSet(id,reps:2,now:start+2))}
       else {clean.log.deleteSet(id,at:start+2)}
       let blockMain=["history","both"].contains(fault)
       let blockMarker=["receipt","both"].contains(fault)
       if blockMain {
        if hadFile {try fm.moveItem(at:file,to:tmp)}
        try fm.createDirectory(at:file,withIntermediateDirectories:false)
       }
       if blockMarker {try fm.createDirectory(at:marker,withIntermediateDirectories:false)}
       try deliver(clean.log)
       let error=phone.problem != nil
       precondition(error == (blockMain || blockMarker))
       if blockMain {
        try fm.removeItem(at:file)
        if hadFile {try fm.moveItem(at:tmp,to:file)}
       }
       if blockMarker {try fm.removeItem(at:marker)}
       if restart {phone=PhoneStore()}
       phone.resume()
       phone.receive(try enc.encode(old.log))
       phone.retryHistory()
       let echo=WCSession.default.applicationContext[key] as? String
       var branch=reply=="clean" ? clean : old
       if reply=="edited" {precondition(branch.record(at:start+3,completed:false,brace:.off,comfort:nil))}
       try enc.encode(branch).write(to:watchFile)
       let watch=WatchStore()
       WCSession.default.applicationContext=[:]
       watch.receivePhoneContext(nil,refresh:echo)
       if echo==nil {watch.publish()}
       let ctx=WCSession.default.applicationContext
       precondition(ctx[key] as? String == echo)
       let publisher=ctx["AIS.logRun.v35"] as? String
       precondition(publisher != nil)
       phone.receive(ctx["AIS.exerciseLog.v3"] as! Data,echo:ctx[key] as? String,watchRun:tagged ? publisher : nil)
       let disk=fm.fileExists(atPath:file.path) ? try JSONDecoder().decode(ExerciseState.self,from:Data(contentsOf:file)) : ExerciseState()
       precondition(disk.log==phone.state.log)
       let obsolete = kind=="session" ? disk.log.entries.contains(old.log.entries[0]) : disk.log.sets.contains(old.log.sets[0])
       let review=phone.pendingLog != nil
       let warning=phone.syncWarning != nil || phone.problem != nil
       let previous=phone.pendingLog
       var fix=clean.log
       fix.touch(start+10)
       phone.retryHistory()
       phone.receive(try enc.encode(fix),echo:WCSession.default.applicationContext[key] as? String)
       if let previous {precondition(!phone.useReviewedWatchCopy(previous))}
       if let proposed=phone.pendingLog {precondition(proposed.incoming==fix && phone.useReviewedWatchCopy(proposed))}
       let final=try JSONDecoder().decode(ExerciseState.self,from:Data(contentsOf:file))
       let ok=final.log==fix && phone.problem==nil && phone.syncWarning==nil
       print([baseline,kind,fault,String(restart),reply,String(error),String(obsolete),String(review),String(warning),String(ok)].joined(separator:","))
      }
     }
    }
   }
  }
 }
}
