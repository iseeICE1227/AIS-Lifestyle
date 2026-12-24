"""Reuse the form's actual filtering, resume, refresh and reveal code with an injected clock."""
from pathlib import Path
import sys
v=Path("AIS Lifestyle/PrivateSpace.swift").read_text()
def take(a,b):
    begin=v.index(a)
    return v[begin:v.index(b,begin)].replace('Date()', 'clock')
parts=take('    private var recent: PrivateDays','    var body: some View')
on=take('        .onChange(of: phase)','        .alert("Delete one')
on=on[on.index(' next in\n')+len(' next in\n'):on.index('\n        }')]
actions=take('    private func reveal()', '    private func persistDraft')
assert 'nextRefresh(at: stamp)' in v and 'Button("Show my check-ins") { reveal() }' in v
code="""import Foundation
@MainActor final class FormState {
    enum Phase {case active,inactive}
    var stamp:Date,clock:Date
    var draftRevision=UUID(),chosen=Set<PersonalContext>()
    var period=true,saved=false
    let store:PrivateSpaceStore
    var discreet=true,clear=false,forget=false,covered=false
    var removingDay:String?
    init(_ s:PrivateSpaceStore,_ d:Date){store=s;stamp=d;clock=d;reload()}
"""+parts+actions+"""
    func change(_ next:Phase, now:Date) {
        clock=now
"""+on+"""
    }
    func deadlineReached() { reload() }
    func show(at date:Date) { clock=date; reveal() }
    var rows:Int {recent.days.count}
}
@main struct Test {
    @MainActor static func main() throws {
        let fm=FileManager.default
        let temp=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {try? fm.removeItem(at:temp)}
        let p=PrivateSpaceStore(root:temp,backupCheck:{ _ in true })
        let now=ISO8601DateFormatter().date(from:"2026-12-23T06:00:00Z")!
        var calendar=Calendar(identifier:.gregorian)
        calendar.timeZone=TimeZone(secondsFromGMT:9*3600)!
        let expiry=calendar.startOfDay(for:now)+604800
        let before=expiry-600,after=expiry+600
        precondition(ExerciseDay.key(before)==ExerciseDay.key(after))
        for k in 0..<3 {
            p.load(at:now)
            var entry=PrivateDays()
            entry.record([.period,.tired],at:now,calendar:calendar)
            precondition(p.persist(entry))
            let screen=FormState(p,before)
            precondition(screen.rows==1 && p.history.nextRefresh(at:before)==expiry)
            if k==0 {
                screen.change(.inactive,now:before)
                screen.change(.active,now:after)
                precondition(screen.covered && screen.rows==0)
                screen.show(at:after)
            } else if k==1 {
                screen.covered=true
                screen.show(at:expiry)
            } else {
                screen.clock=expiry
                precondition(screen.rows==0)
                screen.deadlineReached()
            }
            precondition(!screen.covered && screen.rows==0 && screen.chosen.isEmpty)
            precondition(p.history.days.isEmpty && !fm.fileExists(atPath:temp.appendingPathComponent("PrivateSpace/checkins.json").path))
        }
        print("PASS: original-zone expiry, same-local-day return, exact-boundary reveal and open-form filter. No private rows remained.")
    }
}
"""
Path(sys.argv[1]).write_text(code)
