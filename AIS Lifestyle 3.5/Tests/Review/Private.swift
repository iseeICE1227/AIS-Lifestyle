import Foundation
@main struct PrivateCases {
 @MainActor static func main() throws {
  let fm=FileManager.default,root=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer {try? fm.removeItem(at:root)}
  let t=ISO8601DateFormatter().date(from:"2026-12-23T06:00:00Z")!
  var a=Calendar(identifier:.gregorian),b=a
  a.timeZone=TimeZone(secondsFromGMT:32400)!
  b.timeZone=TimeZone(secondsFromGMT:-28800)!
  let same=t+43200, key=ExerciseDay.key(t,a)
  let later=a.date(byAdding:.day,value:7,to:a.startOfDay(for:t))!
  let all=PersonalContext.allCases
  precondition(all.count==8 && key==ExerciseDay.key(same,b))
  let seed=PrivateSpaceStore(root:root,backupCheck:{_ in true})
  let blocked=PrivateSpaceStore(root:root,backupCheck:{_ in false})
  var n=0,k=0,stale=0
  for mask in 0..<256 {
   let keep=Set(all.enumerated().compactMap{(mask & (1 << $0.offset)) != 0 ? $0.element:nil})
   seed.load(at:t)
   var full=PrivateDays()
   full.record(Set(all),at:t,calendar:a)
   precondition(seed.persist(full))
   blocked.load(at:same)
   var next=blocked.history
   next.record(keep,at:same,calendar:b)
   precondition(blocked.persist(next))
   blocked.load(at:same)
   precondition((blocked.history.days[key] ?? [])==keep)
   if mask != 255 {
    precondition(!seed.persist(full))
    precondition(!blocked.persist(full));stale+=1
   }
   blocked.load(at:later-1)
   precondition((blocked.history.days[key] ?? [])==keep)
   blocked.load(at:later)
   precondition(blocked.history.days.isEmpty);n+=1
   seed.load(at:t)
   var original=PrivateDays()
   original.record(keep,at:t,calendar:a)
   original.record([.period,.tired],at:t-86400,calendar:a)
   original.record([.period],at:t-172800,calendar:a)
   precondition(seed.persist(original))
   blocked.load(at:t)
   var erased=blocked.history
   erased.erasePeriod()
   precondition(blocked.persist(erased))
   blocked.load(at:t)
   precondition((blocked.history.days[key] ?? [])==keep.subtracting([.period]))
   precondition(blocked.history.days[ExerciseDay.key(t-86400,a)]==[.tired])
   precondition(blocked.history.days[ExerciseDay.key(t-172800,a)]==nil)
   precondition(!blocked.history.days.values.contains(where:{$0.contains(.period)}));k+=1
  }
  print("Retained subsets and deadline",n,"stale and unverified additions refused",stale,"multi-day period erasure",k)
 }
}
