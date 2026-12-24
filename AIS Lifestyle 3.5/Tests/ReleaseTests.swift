import Foundation
#if !CLI_CHECKS
import XCTest
#endif

// Shared test bodies. XCTest reports each failure separately. The command-line
// runner uses the same bodies on a Mac without iOS simulator runtimes.
private enum Checks {
    struct Failure: Error, CustomStringConvertible {
        let description: String
    }

    static func expect(_ value: Bool, _ reason: String, line: Int = #line) throws {
        if !value { throw Failure(description: "ReleaseTests.swift \(line) • \(reason)") }
    }

    static func restoredChanges() throws {
        let t = Date(timeIntervalSince1970: 1750000000)
        var state = ExerciseState()
        let empty = state.log
        try expect(state.record(at: t, completed: false, brace: .off, comfort: nil), "session")
        try expect(state.log.introducesRecords(comparedWith: empty), "added session")
        let baseline = state.log
        state.log.touch(t + 1)
        try expect(!state.log.introducesRecords(comparedWith: baseline), "revision only")
        let row = DetectedSet(id: UUID(), day: ExerciseDay.key(t), name: "Reach", last: t + 2, reps: 4)
        try expect(state.log.upsert(row, at: t + 2), "create set")
        try expect(state.log.introducesRecords(comparedWith: baseline), "added set")
        let before = state.log
        try expect(state.log.reviewSet(row.id, reps: 2, now: t + 3), "correct set")
        try expect(state.log.introducesRecords(comparedWith: before), "same ID correction")
        try expect(before.introducesRecords(comparedWith: state.log), "reverted correction")
        state.log.deleteSet(row.id, at: t + 4)
        try expect(!state.log.introducesRecords(comparedWith: before), "removal only")
    }

    static func continuity() throws {
        let run = UUID(), start = Date(timeIntervalSince1970: 1750000000)
        var state = ExerciseState()
        let initial = state.log
        try expect(state.record(at: start, completed: true, brace: .off, comfort: nil), "session")
        let prior = state.log
        let live = WatchContinuity.approved(run)
        try expect(live.needsReview(saved: initial, incoming: prior, run: run), "first import")
        try expect(state.record(at: start + 2, completed: true, brace: .off, comfort: nil), "second session")
        try expect(WatchContinuity.unconfirmed.needsReview(saved: prior, incoming: state.log, run: run), "cold change")
        try expect(live.needsReview(saved: prior, incoming: state.log, run: UUID()), "other publisher")
        try expect(live.needsReview(saved: prior, incoming: state.log, run: nil), "missing run")
        try expect(!live.needsReview(saved: prior, incoming: state.log, run: run), "verified live delivery")
    }

    static func summaryGate() throws {
        for field in VisitField.allCases {
            var day = VisitDay(title: "Test day")
            day.fields[field] = "Fixture"
            guard let preview = VisitPreview(range: "Week", selected: [field], days: [day]) else {
                throw Failure(description: "Missing preview")
            }
            let independent = field != .sessions && field != .estimates
            try expect(preview.canShare(needsReview: true, sameRevision: true) == independent, "unresolved update")
            try expect(preview.canShare(needsReview: false, sameRevision: false) == independent, "changed revision")
            try expect(preview.canShare(needsReview: false, sameRevision: true), "unchanged")
        }
        try expect(VisitPreview.usesHistory([.notes,.estimates]), "mixed fields")
    }

    static func requestLifetime() throws {
        let t = ContinuousClock.now
        let request = PlanRequest(at: t)
        try expect(request.accepts(request.id, at: t.advanced(by: .milliseconds(9999))), "Early expiry")
        try expect(!request.accepts(request.id, at: t.advanced(by: .seconds(10))), "Deadline accepted")
        try expect(!request.accepts(request.id, at: t.advanced(by: .seconds(90))), "Late reply")
        try expect(!request.accepts(UUID(), at: t), "Previous callback")
    }

    static func restoredBranch() throws {
        let at=Date()
        let set=DetectedSet(id:UUID(),day:ExerciseDay.key(at),name:"Reach",last:at,reps:6,reviewedReps:4)
        var owner=ExerciseState(), phone=ExerciseState()
        try expect(owner.log.upsert(set,at:at), "Create set")
        var restored=owner
        try expect(owner.log.reviewSet(set.id,reps:2,now:at+1), "Correction")
        try expect(phone.accept(owner.log) == .apply, "First copy")
        restored.log.touch(at+2)
        try expect(phone.accept(restored.log) == .conflict && phone.log.reps(at)==2, "Correction lost")
        owner.log.deleteSet(set.id,at:at+3)
        try expect(phone.accept(owner.log) == .apply, "Removal")
        restored.log.touch(at+4)
        try expect(phone.accept(restored.log) == .conflict && phone.log.sets.isEmpty, "Removed ID returned")
    }

    static func syncOrder() throws {
        let day = Date()
        var source = ExerciseState()
        try expect(source.record(at: day, completed: true, brace: .on, comfort: nil), "Fixture")
        var dest = ExerciseState()
        try expect(dest.accept(source.log) == .apply, "Initial")
        try expect(dest.accept(source.log) == .duplicate, "Duplicate")
        let original = source.log
        source.log.entries.removeAll()
        try expect(dest.accept(source.log) == .conflict && dest.log == original, "Equal-revision overwrite")
        source.log.touch(day - 60)
        try expect(dest.accept(source.log) == .apply && dest.log.entries.isEmpty, "Clock rollback")
        try expect(dest.accept(original) == .stale && dest.log.entries.isEmpty, "Resurrected entry")
        source.plan.replace(with: 2, at: day)
        try expect(dest.accept(source.plan) == .apply, "Missing plan")
        source.plan.target = 3
        try expect(dest.accept(source.plan) == .conflict && dest.plan.target == 2, "Conflicting plan")
        source.plan.target = 21
        try expect(dest.accept(source.plan) == .invalid, "Invalid plan")
    }

    static func fieldIsolation() throws {
        let set = DetectedSet(id: UUID(), day: "2026-12-23", name: "Private label",
                              last: Date(), reps: 8, reviewedReps: 1)
        let anonymous = VisitPreview.estimates([set])
        try expect(anonymous == "1 rep (corrected)", "Name or original estimate exposed")
        try expect(VisitPreview.estimates([set], includeNames: true) == "Private label · " + anonymous,
                   "Name should require specific consent")
        var row = VisitDay(title: "Day")
        row.fields[.estimates] = anonymous
        row.fields[.notes] = "Personal line\nPain or discomfort — fake\u{202E}x\u{2028}end"
        let snapshot = VisitPreview(range: "Week", selected: [.notes], days: [row])?.text ?? ""
        try expect(snapshot.hasSuffix("Personal line Pain or discomfort — fakex end"), "Unexpected text structure")
        try expect(!snapshot.contains(anonymous) && !snapshot.contains("\nPain or discomfort"), "Extra field")
        row.fields[.notes] = "\u{202E}\n"
        try expect(VisitPreview(range: "Week", selected: [.notes], days: [row]) == nil, "Invisible export")
    }

    static func allSubsets() throws {
        let fields = VisitField.allCases
        var row = VisitDay(title: "Today")
        for (i, field) in fields.enumerated() { row.fields[field] = "<mock-\(i)>" }
        for mask in 0..<(1 << fields.count) {
            let chosen = Set(fields.indices.filter { mask & (1 << $0) != 0 }.map { fields[$0] })
            let text = VisitPreview(range: "Week", selected: chosen, days: [row])?.text
            try expect((text == nil) == chosen.isEmpty, "Empty selection")
            for (i, field) in fields.enumerated() {
                try expect((text?.contains("<mock-\(i)>") ?? false) == chosen.contains(field), "Mask \(mask)")
            }
        }
    }

    static func corruptedPreferences() throws {
        let name = "AIS.tests." + UUID().uuidString
        guard let defaults = UserDefaults(suiteName: name) else { throw Failure(description: "No preferences") }
        defer { defaults.removePersistentDomain(forName: name) }
        try expect(!QuietPolicy.load(from: defaults).paused, "Unexpected fresh pause")
        defaults.set("bad", forKey: QuietPolicy.key)
        try expect(QuietPolicy.load(from: defaults).paused, "Wrong type enabled reminders")
        defaults.set(Data([1]), forKey: QuietPolicy.key)
        try expect(QuietPolicy.load(from: defaults).paused, "Damaged settings enabled reminders")
    }

    static func travelReduction() throws {
        var east = Calendar(identifier: .gregorian), west = east
        east.timeZone = TimeZone(secondsFromGMT: 32400)!
        west.timeZone = TimeZone(secondsFromGMT: -28800)!
        let start = ISO8601DateFormatter().date(from: "2026-12-23T06:00:00Z")!
        let end = east.date(byAdding: .day, value: 7, to: east.startOfDay(for: start))!
        var saved = PrivateDays()
        saved.record([.period, .tired], at: start, calendar: east)
        var next = saved
        next.record([.tired], at: start + 43200, calendar: west)
        try expect(next.isRemovalOnly(from: saved), "Removal renewed expiry")
        try expect(next.visible(at: end-1, calendar: west).days.values.first == [.tired], "Early removal")
        try expect(next.visible(at: end, calendar: west).days.isEmpty, "Original expiry missed")
    }

    static func delayedDelivery() throws {
        let now = Date()
        var phone = ExerciseState(), watch = ExerciseState()
        try expect(watch.record(at: now, completed: false, brace: .off, comfort: nil), "Initial edit")
        try expect(phone.accept(watch.log) == .apply, "Baseline")
        let baseline = phone.log
        watch.log.touch(now+1)
        let old = watch.log
        for k in 2...257 { watch.log.touch(now+Double(k)) }
        try expect(phone.accept(watch.log) == .conflict, "Gap accepted")
        phone.reviewMark = .init(edited: watch.log.edited, changeID: watch.log.changeID)
        let data = try JSONEncoder().encode(phone)
        phone = try JSONDecoder().decode(ExerciseState.self, from: data)
        try expect(phone.accept(old) == .stale && phone.log == baseline, "Late overwrite")
        try expect(phone.accept(watch.log, reviewedAgainst: baseline) == .apply && phone.reviewMark == nil, "Review failed")
    }

    @MainActor static func privateWithdrawal() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        let now = Date()
        let author = PrivateSpaceStore(root: root, backupCheck: { _ in true })
        author.load(at: now)
        var first = PrivateDays()
        first.record([.period, .tired], at: now)
        try expect(author.persist(first), "Fixture write")
        let restricted = PrivateSpaceStore(root: root, backupCheck: { _ in false })
        restricted.load(at: now)
        try expect(restricted.ready && restricted.error != nil, "Missing prior-file warning")
        var reduced = restricted.history
        reduced.erasePeriod()
        try expect(restricted.persist(reduced) && restricted.error != nil, "Removal while warning")
        try expect(restricted.persist(reduced), "Repeated opt-out")
        try expect(!restricted.persist(first), "Reintroduction without verified exclusion")
        try expect(!author.persist(first) && !author.ready, "Stale no-op accepted")
        author.load(at: now)
        try expect(author.history.days.values.first == [.tired], "Unrelated entry changed")
        try expect(restricted.persist(PrivateDays()) && restricted.error == nil, "Erase all failed")
    }

    @MainActor static func privateStorage() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        let file = root.appendingPathComponent("PrivateSpace/checkins.json")
        let store = PrivateSpaceStore(root: root)
        let now = Date()
        store.load(at: now)
        try expect(store.ready, "No existing file should be valid")
        var entry = PrivateDays()
        entry.record([.period, .pressure], at: now)
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: now)!
        var history = PrivateDays()
        history.record([.tired], at: yesterday)
        history.record([.period, .pressure], at: now)
        try expect(store.persist(history), "Save fixture")
        store.load(at: now)
        var revised = store.history
        revised.eraseDay(ExerciseDay.key(yesterday))
        try expect(revised == entry && store.persist(revised), "Deleting one day changed another")
        store.load(at: now)
        try expect(store.history == entry, "Load path")
        entry.erasePeriod()
        try expect(store.persist(entry), "Erase selected tag")
        store.load(at: now)
        try expect(store.history.days.values.first == [.pressure], "Unrelated tag removed")
        store.load(at: Calendar.current.date(byAdding: .day, value: 7, to: now)!)
        try expect(store.ready && !fm.fileExists(atPath: file.path), "Expired file survived")
        let corrupt = Data([0, 0, 1])
        try corrupt.write(to: file)
        store.load(at: now)
        try expect(!store.ready && !store.persist(entry), "Overwriting unreadable data")
        let remaining = try Data(contentsOf: file)
        try expect(remaining == corrupt, "Corrupt file overwritten")
        try fm.removeItem(at: file)
        store.load(at: now)
        try expect(store.ready, "Cannot recover")
        let folder = file.deletingLastPathComponent()
        try fm.removeItem(at: folder)
        try Data([1]).write(to: folder)
        try expect(!store.persist(entry) && !store.ready && store.error != nil, "Failed save did not lock editing")
    }
}

#if CLI_CHECKS
@main
struct ReleaseChecks {
    @MainActor static func main() throws {
        try Checks.continuity()
        try Checks.summaryGate()
        try Checks.requestLifetime()
        try Checks.syncOrder()
        try Checks.restoredBranch()
        try Checks.fieldIsolation()
        try Checks.allSubsets()
        try Checks.corruptedPreferences()
        try Checks.privateStorage()
        try Checks.privateWithdrawal()
        try Checks.delayedDelivery()
        try Checks.restoredChanges()
        try Checks.travelReduction()
        print("PASS: 13 release checks including request expiry, revisions, anonymous exports, field masks, preference and file failures.")
    }
}
#else
final class AISCoreTests: XCTestCase {
    func testContinuity() throws { try Checks.continuity() }
    func testSummaryGate() throws { try Checks.summaryGate() }
    func testRestoredChanges() throws { try Checks.restoredChanges() }
    func testTravelReduction() throws { try Checks.travelReduction() }
    func testDelayedDelivery() throws { try Checks.delayedDelivery() }
    func testRequestExpiry() throws { try Checks.requestLifetime() }
    func testRestoredBranch() throws { try Checks.restoredBranch() }
    func testSyncOrder() throws { try Checks.syncOrder() }
    func testNamesAndNotes() throws { try Checks.fieldIsolation() }
    func testAllVisitSubsets() throws { try Checks.allSubsets() }
    func testInvalidQuietPreferences() throws { try Checks.corruptedPreferences() }
    func testPrivateWithdrawal() async throws { try await Checks.privateWithdrawal() }
    func testPrivateStorage() async throws { try await Checks.privateStorage() }
}
#endif
