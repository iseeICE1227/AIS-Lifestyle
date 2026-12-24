@main struct StopChecks {
 @MainActor static func main() async throws {
  let root=CaptureLab.root
  defer { try? FileManager.default.removeItem(at:root) }
  let store=ExerciseStore.shared, teacher=MotionCoach()
  teacher.begin(name:"Reach"); CaptureLab.rest()
  for _ in 0..<3 {CaptureLab.cycle()}
  precondition(!teacher.active && store.state.log.sets.isEmpty)
  for count in [2,6] {
   for tail in [0,2,4,5,17] {
    let c=MotionCoach()
    let before=store.state.log.sets.count
    c.begin(); CaptureLab.rest()
    for _ in 1..<count {CaptureLab.cycle()}
    for i in 0...75 {
     let x=Double(i)*2*Double.pi/75
     CaptureLab.sample((1-cos(x))/2,Double.pi*sin(x)/3)
    }
    CaptureLab.rest(tail)
    let last=c.headline
    c.stop()
    let now=store.state.log.sets.count
    let saved=now>before ? store.state.log.sets.first!.reps : 0
    precondition(!c.active && saved==c.total && !store.sensing)
    precondition(c.incompleteEnd == (tail < 4))
    if c.incompleteEnd {precondition(c.detail.contains("No need to repeat"))}
    print("cycles",count,"end_ms",tail*40,"saved",saved,"prior UI",last,"stop text",c.detail)
   }
  }
 
  func run(_ cycles:Int) -> MotionCoach {
   let c=MotionCoach()
   c.begin(); CaptureLab.rest()
   for _ in 1..<cycles {CaptureLab.cycle()}
   for i in 0...75 {
    let x=Double(i)*2*Double.pi/75
    CaptureLab.sample((1-cos(x))/2,Double.pi*sin(x)/3)
   }
   return c
  }
  for count in [2,6] {
   for tail in [0,2,4,5,17] {
    let c=run(count)
    CaptureLab.rest(tail)
    c.finishSet()
    CaptureLab.rest(12)
    precondition(!c.active && !store.sensing && !c.incompleteEnd && c.total==count)
    precondition(store.state.log.sets.first?.reps==count)
    print("Finish set",count,"end_ms",tail*40,"saved",c.total)
   }
  }
  let single=run(1)
  single.finishSet();CaptureLab.rest(12)
  precondition(!single.active && single.total==0 && single.incompleteEnd)
  let immediate=run(2)
  immediate.finishSet()
  precondition(immediate.finishing)
  immediate.stop()
  CaptureLab.rest(12)
  precondition(!immediate.active && !immediate.finishing && immediate.total==0)
  let stall=run(2)
  stall.finishSet()
  try await Task.sleep(for:.milliseconds(550))
  precondition(!stall.active && stall.total==0 && !store.sensing)
  let gap=run(2)
  gap.finishSet()
  CaptureLab.t += 0.5; CaptureLab.rest(12)
  precondition(!gap.active && gap.total==0 && !store.sensing)
  let incomplete=MotionCoach()
  incomplete.begin(); CaptureLab.rest();CaptureLab.cycle()
  for i in 0...37 {
    let x=Double(i)*2*Double.pi/75
    CaptureLab.sample((1-cos(x))/2,Double.pi*sin(x)/3)
  }
  incomplete.finishSet()
  for _ in 0..<15 {CaptureLab.sample(1,0)}
  precondition(!incomplete.active && incomplete.total==0 && !store.sensing)
  print("PASS: single match, immediate cancellation, missing samples, late sample and half-cycle saved no new reps.")
 }
}
