@main struct EndChecks {
 @MainActor static func main() async throws {
  let root=CaptureLab.root
  defer { try? FileManager.default.removeItem(at:root) }
  let store=ExerciseStore.shared, teacher=MotionCoach()
  teacher.begin(name:"Reach"); CaptureLab.rest()
  for _ in 0..<3 { CaptureLab.cycle() }
  for n in [1,2,6] {
   for scheme in ["now","finish","cancel"] {
    for offset in [-10,-8,-6,-4,-2,0,2,4,6,12,17] {
     let coach=MotionCoach()
     let prior=store.state.log.sets.count
     coach.begin()
     CaptureLab.rest()
     for _ in 1..<n {CaptureLab.cycle()}
     func sample(_ i:Int) {
      if i>75 { CaptureLab.rest(1); return }
      let x=Double(i)*2*Double.pi/75
      CaptureLab.sample((1-cos(x))/2,Double.pi*sin(x)/3)
     }
     for i in 0...75+offset {sample(i)}
     let before=coach.total
     if scheme=="now" {coach.stop()}
     else {
      coach.finishSet()
      if scheme=="cancel" {coach.stop()}
     }
     for i in (76+offset)...105 {sample(i)}
     precondition(!coach.active && !store.sensing && coach.total<=n)
     if scheme != "finish" {precondition(coach.total==before)}
     if n==1 {precondition(coach.total==0 && prior==store.state.log.sets.count)}
     print([String(n),scheme,String(offset*40),String(before),String(coach.total),String(coach.incompleteEnd),String(store.state.log.sets.count-prior),coach.detail.replacingOccurrences(of:",",with:" ")].joined(separator:","))
    }
   }
  }
 }
}
