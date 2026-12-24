@main struct Profiles {
    @MainActor static func main() throws {
        let fm=FileManager.default, root=CaptureLab.root
        defer { try? fm.removeItem(at:root) }
        let writer=MotionCoach()
        func names(_ c:MotionCoach) -> String { c.patterns.map(\.name).joined(separator:",") }
        func teach(_ c:MotionCoach,_ name:String,_ angle:Double) {
            c.begin(name:name)
            precondition(c.active)
            CaptureLab.rest()
            for _ in 0..<3 { CaptureLab.cycle(angle) }
            precondition(!c.active && c.patterns.contains{$0.name==name})
        }
        teach(writer,"Reach",0)
        teach(writer,"Lift",90)
        let prior=MotionCoach()
        let first=writer.patterns.first!.id, second=writer.patterns.last!.id
        precondition(names(prior)=="Reach,Lift")
        writer.forget(first)
        precondition(names(MotionCoach())=="Lift")
        print("After first removal (disk)",names(MotionCoach()))
        prior.begin(only:first)
        print("Forgotten pattern available to second controller",prior.active)
        if prior.active {
            CaptureLab.rest(); CaptureLab.cycle(); CaptureLab.cycle()
            print("Estimated reps after deletion",prior.total)
            prior.stop()
        }
        precondition(!prior.active && ExerciseStore.shared.state.log.sets.isEmpty)
        prior.forget(second)
        let reload=MotionCoach()
        print("After second removal (disk)",names(reload),"status",prior.headline)
        precondition(reload.patterns.isEmpty)
        reload.forget(first)
        print("Fresh controller cleanup leaves",MotionCoach().patterns.count)
        let fresh=MotionCoach()
        teach(fresh,"A",0)
        let reloaded=MotionCoach()
        reloaded.forget(fresh.patterns[0].id)
        reloaded.reload()
        precondition(reloaded.patterns.isEmpty)
        teach(reloaded,"B",90)
        precondition(names(MotionCoach())=="B")
        let secondEditor=MotionCoach()
        reloaded.begin()
        precondition(reloaded.active)
        secondEditor.forget(reloaded.patterns[0].id)
        precondition(names(MotionCoach())=="B")
        reloaded.stop()
        secondEditor.forget(reloaded.patterns[0].id)
        precondition(MotionCoach().patterns.isEmpty)
        teach(reloaded,"C",0)
        precondition(names(MotionCoach())=="C")
        let file=root.appendingPathComponent("AIS-MotionPatterns-v1.json")
        reloaded.begin(name:"D")
        CaptureLab.rest()
        CaptureLab.cycle(90); CaptureLab.cycle(90)
        try Data("[]".utf8).write(to:file)
        CaptureLab.cycle(90)
        precondition(!reloaded.active && MotionCoach().patterns.isEmpty)
        try Data([1,2,3]).write(to:file)
        secondEditor.begin(name:"E")
        let payload=try Data(contentsOf:file)
        precondition(!secondEditor.active && !secondEditor.accessible && payload==Data([1,2,3]))
        print("PASS: stale selection, stale deletion, removal during capture, stale teaching and unreadable storage.")
    }
}
