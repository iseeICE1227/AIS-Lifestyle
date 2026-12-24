@main struct Runner {
 @MainActor static func main() throws {
   defer { try? FileManager.default.removeItem(at:Lab.root) }
   let mode=CommandLine.arguments[1], now=Lab.now
   if mode=="travel" || mode=="sameZone" {
     var east=Calendar(identifier:.gregorian),west=east
     east.timeZone=TimeZone(secondsFromGMT:9*3600)!
     west.timeZone=TimeZone(secondsFromGMT:(mode=="travel" ? -8 : 9)*3600)!
     let start=now-12*3600, edit=mode=="travel" ? now : start+1800
     precondition(ExerciseDay.key(start,east)==ExerciseDay.key(edit,west))
     let seed=PrivateSpaceStore(root:Lab.phone,backupCheck:{_ in true})
     seed.load(at:start)
     var first=seed.history
     first.record([.period,.tired],at:start,calendar:east)
     precondition(seed.persist(first))
     let locked=PrivateSpaceStore(root:Lab.phone,backupCheck:{_ in false})
     locked.load(at:edit)
     var reduced=locked.history
     reduced.record([.tired],at:edit,calendar:west)
     let saved=locked.persist(reduced)
     locked.load(at:edit)
     precondition(saved && locked.history.days.values.first == [.tired])
     precondition(!locked.persist(first))
     print(mode,"backup unverified, save reduction",saved,"period after reload",locked.history.days.values.contains{$0.contains(.period)})
     var erase=locked.history
     erase.erasePeriod()
     precondition(locked.persist(erase))
     locked.load(at:edit)
     precondition(locked.history.days.count==1 && locked.history.days.values.first==[.tired])
     print(mode,"explicit erasePeriod retained only tired after reload")
     return
   }
   var phone=PhoneStore.shared
   let id=UUID(), encoder=JSONEncoder()
   let item=DetectedSet(id:id,day:ExerciseDay.key(now),name:"Reach",last:now,reps:6,reviewedReps:4)
   if mode=="gap256" || mode=="gap257" {
     var watch=ExerciseState()
     precondition(watch.record(at:now,completed:false,brace:.off,comfort:nil))
     let initial=watch.log
     phone.receive(try encoder.encode(initial))
     precondition(phone.state.log == ExerciseLog())
     phone.receive(try encoder.encode(initial), echo:WCSession.default.applicationContext["AIS.logRefresh.v32"] as? String)
     confirmSeed(phone, initial)
     let edits=mode=="gap256" ? 256 : 257
     var earlier=watch.log
     for k in 1..<edits {
       let at=now+Double(k*3)
       let row=DetectedSet(id:id,day:ExerciseDay.key(at),name:"Reach",last:at,reps:k+1,reviewedReps:nil)
       precondition(watch.log.upsert(row,at:at))
       if k==1 { earlier=watch.log }
     }
     Lab.now=now+Double(edits*3)
     watch.log.deleteSet(id,at:Lab.now)
     let latest=watch.log
     precondition(latest.follows(earlier) && earlier.follows(initial) && latest.sets.isEmpty)
     phone.receive(try encoder.encode(latest))
     print(mode,"deletion follows initial",latest.follows(initial),"pending",phone.pendingLog != nil,"phone sets",phone.state.log.sets.count)
     if edits == 257 {
        precondition(phone.pendingLog?.incoming == latest)
        phone = PhoneStore()
        precondition(phone.pendingLog == nil && phone.syncWarning != nil)
        phone.receive(try encoder.encode(earlier))
        precondition(phone.state.log == initial && phone.syncWarning != nil)
        let token = WCSession.default.applicationContext["AIS.logRefresh.v32"] as! String
        phone.receive(try encoder.encode(latest),echo:token)
        precondition(phone.pendingLog?.incoming == latest)
     }
     phone.receive(try encoder.encode(earlier))
     print(mode,"delayed predecessor without approval, pending",phone.pendingLog != nil,"warning",phone.syncWarning != nil,"phone sets",phone.state.log.sets.count)
     let file=Lab.phone.appendingPathComponent("AISExercises-v1.json")
     let persisted=try JSONDecoder().decode(ExerciseState.self,from:Data(contentsOf:file))
     precondition(persisted.log==phone.state.log && persisted.log.sets.isEmpty)
     if edits == 257 {
        precondition(phone.syncWarning != nil && phone.pendingLog?.incoming == latest)
        let held = phone.pendingLog!
        phone.receive(try encoder.encode(initial))
        phone.receive(try encoder.encode(latest))
        precondition(phone.useReviewedWatchCopy(held) && phone.state.reviewMark == nil)
     }
     print(mode,"on disk before retry, sets",persisted.log.sets.count)
     phone.receive(try encoder.encode(latest))
     print(mode,"resend deletion, phone sets",phone.state.log.sets.count)
     return
   }
   var a=ExerciseState()
   precondition(a.log.upsert(item,at:now))
   var b=a
   precondition(a.log.reviewSet(id,reps:2,now:now+10))
   phone.receive(try encoder.encode(a.log))
   precondition(phone.state.log == ExerciseLog())
   phone.receive(try encoder.encode(a.log), echo:WCSession.default.applicationContext["AIS.logRefresh.v32"] as? String)
   confirmSeed(phone, a.log)
   precondition(phone.state.log.reps(now)==2)
   if mode=="normal" { b=a }
   precondition(b.record(at:now+20,completed:false,brace:.off,comfort:nil))
   let b1=b.log
   b.log.deleteSet(id,at:now+30)
   let b2=b.log
   precondition(b2.sets.isEmpty && b2.follows(b1))
   Lab.now=now+40
   if mode=="normal" {
     for packet in [b2,b1,b2] {phone.receive(try encoder.encode(packet))}
     precondition(phone.state.log.sets.isEmpty && phone.pendingLog==nil)
     print("normal ordered lineage B2 B1 B2 retained deletion")
     return
   }
   if mode=="tie" {
     var other = b1
     other.touch(now+30)
     precondition(other.edited == b2.edited)
     phone.receive(try encoder.encode(b2))
     let prior = phone.pendingLog!
     phone.receive(try encoder.encode(other))
     precondition(!phone.useReviewedWatchCopy(prior) && phone.pendingLog == nil)
     phone = PhoneStore()
     for packet in [b1,b2,other] { phone.receive(try encoder.encode(packet)) }
     precondition(phone.state.log == a.log && phone.pendingLog == nil && phone.syncWarning != nil)
     var later = b2
     later.touch(now+50)
     phone.resume()
     let token = WCSession.default.applicationContext["AIS.logRefresh.v32"] as! String
     phone.receive(try encoder.encode(later),echo:token)
     precondition(phone.useReviewedWatchCopy(phone.pendingLog!) && phone.state.log == later)
     print("PASS: tied proposals blocked across relaunch until newer review.")
     return
   }
   for packet in (mode=="forward" ? [b1,b2] : [b2,b1]) {
      phone.receive(try encoder.encode(packet))
      precondition(phone.state.log.reps(now)==2)
      print(mode,"packet sets",packet.sets.count,"proposed sets",phone.pendingLog!.incoming.sets.count,"committed reps",phone.state.log.reps(now) as Any)
   }
   precondition(phone.pendingLog?.incoming == b2)
   let accepted=phone.useReviewedWatchCopy(phone.pendingLog!)
   precondition(accepted && phone.state.log == b2 && phone.syncWarning == nil)
   print(mode,"explicit approval",accepted,"sets",phone.state.log.sets.count,"reps",phone.state.log.reps(now) as Any)
   phone.receive(try encoder.encode(b2))
   print(mode,"after resending B2 sets",phone.state.log.sets.count)
 }
}
