// Run the production Watch publisher, then drive both iPhone delivery paths.
@main struct LiveSync {
 @MainActor static func main() throws {
  let fm=FileManager.default, t=Lab.now, enc=JSONEncoder(), session=WCSession.default
  defer {try? fm.removeItem(at:Lab.root)}
  let key="AIS.logRefresh.v32", runKey="AIS.logRun.v35", dataKey="AIS.exerciseLog.v3"
  let path=Lab.watch.appendingPathComponent("AISExercises-v1.json")
  let disk=Lab.phone.appendingPathComponent("AISExercises-v1.json")
  print("path,contact,change,review,automatic,finalMatch")
  for route in ["callback","resume"] {
   for contact in ["same","newProcess","missing","invalid","unmatched","staleEcho"] {
    for change in ["newSet","newSession","correct","remove","removeAndAdd","growing"] {
     if fm.fileExists(atPath:Lab.root.path) {try fm.removeItem(at:Lab.root)}
     try fm.createDirectory(at:Lab.watch,withIntermediateDirectories:true)
     session.applicationContext=[:];session.receivedApplicationContext=[:]
     var initial=ExerciseState()
     let old=DetectedSet(id:UUID(),day:ExerciseDay.key(t),name:"Reach",last:t,reps:6)
     precondition(initial.log.upsert(old,at:t))
     try enc.encode(initial).write(to:path)
     var phone=PhoneStore(), watch=WatchStore()
     func dispatch(_ context:[String:Any]) {
      if route=="resume" {
       session.receivedApplicationContext=context
       phone.resume()
       session.receivedApplicationContext=[:]
      } else {
       phone.receive(context[dataKey] as! Data,echo:context[key] as? String,watchRun:context[runKey] as? String)
      }
     }
     phone.retryHistory()
     watch.receivePhoneContext(nil,refresh:session.applicationContext[key] as? String)
     let first=session.applicationContext
     let run=first[runKey] as! String
     precondition(UUID(uuidString:run) != nil)
     dispatch(first)
     let unconfirmed=try JSONDecoder().decode(ExerciseState.self,from:Data(contentsOf:disk))
     precondition(unconfirmed.log==ExerciseLog() && unconfirmed.reviewMark != nil)
     confirmSeed(phone,initial.log)
     phone=PhoneStore()
     phone.retryHistory()
     let nonce=session.applicationContext[key] as! String
     precondition(nonce != first[key] as? String)
     watch.receivePhoneContext(nil,refresh:nonce)
     if contact=="staleEcho" {dispatch(first)}
     if contact != "unmatched" && contact != "staleEcho" {
      var reply=session.applicationContext
      if contact=="missing" {reply.removeValue(forKey:runKey)}
      if contact=="invalid" {reply[runKey]="unknown"}
      dispatch(reply)
     }
     if contact=="newProcess" {
      watch=WatchStore()
      watch.receivePhoneContext(nil,refresh:nonce)
      precondition(session.applicationContext[runKey] as? String != run)
     }
     Lab.now=t+1
     if change.hasPrefix("remove") {watch.deleteDetected(old.id)}
     if change=="correct" {precondition(watch.reviewDetected(old.id,count:2))}
     if change=="newSession" {precondition(watch.finish(at:Lab.now,completed:true,brace:.on,comfort:nil))}
     var early:PhoneStore.LogComparison?
     if ["newSet","removeAndAdd","growing"].contains(change) {
      let owner=UUID(),id=UUID()
      precondition(watch.claimCapture(owner))
      let end=change=="growing" ? 6 : 2
      for n in 2...end {
       Lab.now=t+Double(n)
       let item=DetectedSet(id:id,day:old.day,name:"Reach",last:Lab.now,reps:n)
       precondition(watch.saveDetected(item,at:Lab.now,owner:owner))
       if n<end {
        dispatch(session.applicationContext)
        if n==2 {early=phone.pendingLog}
       }
      }
      watch.releaseCapture(owner)
     }
     dispatch(session.applicationContext)
     if let early {precondition(!phone.useReviewedWatchCopy(early))}
     let saved=try JSONDecoder().decode(ExerciseState.self,from:Data(contentsOf:disk))
     let review=phone.pendingLog != nil
     let expected=contact != "same" && change != "remove"
     precondition(saved.log==phone.state.log && review==expected && phone.historyNeedsReview==expected,
        "Unexpected decision for \(route) \(contact) \(change)")
     if expected {
      precondition(saved.log==initial.log)
      precondition(phone.useReviewedWatchCopy(phone.pendingLog!))
     }
     let final=try JSONDecoder().decode(ExerciseState.self,from:Data(contentsOf:disk))
     precondition(final.log==watch.state.log && !phone.historyNeedsReview)
     print([route,contact,change,String(review),String(saved.log==watch.state.log),String(final.log==watch.state.log)].joined(separator:","))
     Lab.now=t
    }
   }
  }
 }
}
