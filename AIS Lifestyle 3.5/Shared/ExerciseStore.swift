import Foundation
import Combine
import WatchConnectivity

@MainActor
final class ExerciseStore: ObservableObject {
    static let shared = ExerciseStore()
    @Published private(set) var state = ExerciseState()
    @Published private(set) var syncStatus = "Waiting for the paired device"
    @Published private(set) var problem: String?
    @Published private(set) var syncWarning: String?
    private func checkSnapshot(_ decision: SnapshotDecision) -> Bool {
        switch decision {
        case .apply: return true
        case .stale: return false
        case .duplicate:
            if state.conflictAt == nil { syncWarning = nil }
            return false
        case .invalid:
            #if os(iOS)
            pendingLog = nil
            #endif
            if state.conflictAt != nil {
                syncWarning = "The latest update could not be verified. Saved records are unchanged. Retry sync."
                return false
            }
            syncWarning = "Invalid update. Saved records are unchanged. Retry sync."
        case .conflict:
            var marked = state
            #if os(watchOS)
            marked.conflictAt = state.plan.edited
            #else
            marked.conflictAt = state.log.edited
            #endif
            if !save(marked) { readable = false }
            syncWarning = "Conflicting updates. Check both devices and make the correction on the original device."
        }
        return false
    }
    private let file = URL.applicationSupportDirectory.appendingPathComponent("AISExercises-v1.json")
    private var readable = false
    private let key = "AIS.exercises.v1" // Phone-owned plan
    private let logKey = "AIS.exerciseLog.v3" // Watch-owned, versioned history

    // A fresh context round trip prevents a delayed packet becoming the
    // first accepted change after a failed write or a process restart.
    private let runKey = "AIS.logRun.v35"
    private let refreshKey = "AIS.logRefresh.v32"
    #if os(iOS)
    private var needsRefresh = true
    private var challenge: String?
    private var newest: ExerciseState.ReviewMark?
    // Write a small intent BEFORE advancing the main file. It contains
    // only revision metadata and a review flag, never names or exercise data.
    private var receiptURL: URL {
        file.deletingLastPathComponent().appendingPathComponent("AIS-LogIntent-v1.json")
    }
    private struct Intent: Codable {
        let mark: ExerciseState.ReviewMark
        let requiresReview: Bool
    }
    private var unfinished: Intent?

    // When both writes fail there may be no local evidence of a newer
    // deletion, including on a phone that has never saved a Watch log.
    private var continuity = WatchContinuity.unconfirmed

    private func restoreIntent() {
        do {
            let data = try Data(contentsOf: receiptURL)
            let receipt = try JSONDecoder().decode(Intent.self, from: data)
            let mark = receipt.mark
            // The main transaction may have completed before cleanup.
            if mark == state.reviewMark || (mark.changeID != nil &&
                state.log.changeID == mark.changeID && state.log.edited == mark.edited) {
                finishIntent()
                return
            }
            unfinished = receipt
            if newest.map({ mark.edited > $0.edited }) ?? true { newest = mark }
            needsRefresh = true
            syncWarning = "A Watch update was interrupted. Open the Watch app and retry sync."
        } catch CocoaError.fileReadNoSuchFile {
            return
        } catch {
            readable = false
            problem = "Cannot verify the previous Watch update. Unlock this phone and retry. Saved history is unchanged."
        }
    }

    private func stageIntent(_ mark: ExerciseState.ReviewMark, requiresReview: Bool = false) -> Bool {
        let receipt = Intent(mark: mark, requiresReview: requiresReview)
        unfinished = receipt
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try JSONEncoder().encode(receipt).write(to: receiptURL, options: [.atomic, .completeFileProtection])
            return true
        } catch {
            // Use an explicit review checkpoint if only the receipt path failed.
            var fallback = state
            fallback.conflictAt = state.log.edited
            fallback.reviewMark = mark
            _ = save(fallback)
            pendingLog = nil
            problem = "The Watch update could not be protected. Check storage and retry sync."
            return false
        }
    }

    private func finishIntent() {
        unfinished = nil
        // Cleanup is idempotent. A remaining receipt is compared on launch.
        try? FileManager.default.removeItem(at: receiptURL)
    }

    private func observe(_ log: ExerciseLog) {
        guard log.valid, let change = log.changeID else { return }
        if let floor = newest {
            if log.edited < floor.edited { return }
            if log.edited == floor.edited {
                if floor.changeID != change { newest = .init(edited: log.edited, changeID: nil) }
                return
            }
        }
        newest = .init(edited: log.edited, changeID: change)
    }
    private func requestHistory(after log: ExerciseLog? = nil, retry: Bool = false) {
        if let log { observe(log) }
        continuity = .unconfirmed
        needsRefresh = true
        pendingLog = nil
        if retry || challenge == nil { challenge = UUID().uuidString }
        syncWarning = "Waiting for the latest history. Open both 3.5 apps and retry sync. Your saved records are unchanged."
        publish()
    }
    private func canReceive(_ log: ExerciseLog, echo: String?) -> Bool {
        guard needsRefresh else { return true }
        guard log.valid, log.changeID != nil else {
            syncWarning = "Watch history unavailable. Update both apps to 3.5 and retry sync."
            return false
        }
        if challenge == nil {
            requestHistory(after: log)
            return false
        }
        if let floor = newest {
            if log.edited < floor.edited ||
                (log.edited == floor.edited && (floor.changeID == nil || floor.changeID != log.changeID)) {
                if log.edited < floor.edited && echo == challenge {
                    syncWarning = "This Watch copy predates an interrupted update. Your phone history is unchanged. Check the Watch and make a newer correction there."
                }
                if log.edited == floor.edited {
                    observe(log)
                    syncWarning = "Conflicting Watch revisions. Check the Watch history and make a newer correction there."
                }
                return false
            }
        }
        guard let token = challenge, echo == token else {
            observe(log)
            return false
        }
        // An echo proves the Watch republished its local copy. It cannot
        // authorize a divergent history or override known removed IDs.
        guard log.edited >= state.log.edited else {
            syncWarning = "Older Watch history received. Check both devices and retry sync."
            return false
        }
        challenge = nil
        needsRefresh = false
        newest = nil
        syncStatus = "Watch reply received"
        return true
    }
    #else
    // A relaunch (including restoration of a Watch backup) starts a new run.
    private let publisherRun = UUID()
    private var refreshEcho: String?
    func receivePhoneContext(_ plan: Data?, refresh: String?) {
        if let plan { receive(plan) }
        if let refresh, UUID(uuidString: refresh) != nil {
            refreshEcho = refresh
            publish()
        }
    }
    #endif

    private init() { load() }

    private func load() {
        do {
            let restored = try JSONDecoder().decode(ExerciseState.self, from: Data(contentsOf: file))
            guard restored.valid else { throw CocoaError(.fileReadCorruptFile) }
            state = restored
            state.allowed = false
            #if os(iOS)
            // A failed disk write can leave no durable evidence. Request a
            // current snapshot before advancing a restored phone history.
            needsRefresh = true
            continuity = .unconfirmed
            if let mark = restored.reviewMark, newest == nil { newest = mark }
            #endif
            if restored.reviewMark != nil {
                syncWarning = "Watch history needs review. Reopen the Watch app to request its latest copy."
            } else if restored.conflictAt != nil {
                syncWarning = "Conflicting updates. A newer revision is required."
            }
            readable = true
            problem = nil
        } catch CocoaError.fileReadNoSuchFile {
            readable = true
            problem = nil
        } catch {
            readable = false
            problem = "Exercise data unavailable. Unlock this device and reopen the app."
        }
        #if os(iOS)
        if readable { restoreIntent() }
        #endif
    }

    @discardableResult
    private func save(_ next: ExerciseState) -> Bool {
        guard readable, next.valid else { return false }
        if next == state { return true }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(next)
            try data.write(to: file, options: [.atomic, .completeFileProtection])
            state = next
            problem = nil
            return true
        } catch {
            problem = "Unable to save. Unlock the device, check storage and try again."
            return false
        }
    }

    // Exercise messages share the app's existing WCSession delegate. The two
    // independent latest-state snapshots never replace the motion CSV queue.
    func resume() {
        if !readable { load() }
        guard readable, WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        #if os(iOS)
        let context = session.receivedApplicationContext
        if needsRefresh && challenge == nil && (state.log.changeID != nil || state.reviewMark != nil || unfinished != nil) { requestHistory() }
        if let packet = (context[logKey] ?? context[key]) as? Data {
            receive(packet, echo: context[refreshKey] as? String, watchRun: context[runKey] as? String)
        }
        #elseif os(watchOS)
        let context = session.receivedApplicationContext
        if let token = context[refreshKey] as? String, UUID(uuidString: token) != nil { refreshEcho = token }
        if let packet = context[key] as? Data { receive(packet) }
        var next = state
        let today = Date()
        let first = Calendar.current.date(byAdding: .day, value: -6, to: today) ?? today
        if next.log.needsPruning(before: ExerciseDay.key(first)) ||
            (next.log.changeID == nil && next.log.edited != .distantPast) {
            next.log.touch(today)
            save(next)
        }
        #endif
        publish()
    }

    func receive(_ data: Data, echo: String? = nil, watchRun: String? = nil) {
        guard readable else { return }
        guard data.count < 60_000 else { _ = checkSnapshot(.invalid); return }
        var next = state
        #if os(watchOS)
        guard let plan = try? JSONDecoder().decode(ExercisePlan.self, from: data) else {
            _ = checkSnapshot(.invalid)
            return
        }
        let outcome = next.accept(plan)
        if outcome == .conflict || outcome == .invalid {
            request = nil
            pendingMessage = "Plan unverified"
        }
        guard checkSnapshot(outcome) else { return }
        if next.plan != state.plan {
            pendingMessage = nil
            request = nil
        }
        #else
        guard let log = try? JSONDecoder().decode(ExerciseLog.self, from: data) else {
            _ = checkSnapshot(.invalid)
            return
        }
        let freshReply = needsRefresh
        guard canReceive(log, echo: echo) else { return }
        let run = watchRun.flatMap { UUID(uuidString: $0) }
        var outcome = next.accept(log)
        // Only a challenge response that exactly matches the versioned local
        // copy can anchor live updates. A newer timestamp or echo alone cannot.
        if freshReply, outcome == .duplicate, log == state.log, log.changeID != nil,
           let run, unfinished == nil, state.conflictAt == nil, state.reviewMark == nil {
            continuity = .approved(run)
        }
        if outcome == .apply, continuity.needsReview(saved: state.log, incoming: log, run: run) {
            outcome = .conflict
        }
        if outcome == .apply, let interrupted = unfinished,
           interrupted.requiresReview || interrupted.mark.changeID.map({ log.containsRevision($0) }) != true {
            // A fresh reply may have come from a restored Watch branch.
            // Persist the proposal for review instead of silently replacing.
            outcome = .conflict
        }
        if outcome == .conflict {
            continuity = .unconfirmed
            // Persist the newest unresolved revision before offering it. A
            // newer divergent branch still requires an explicit choice.
            var marked = state
            marked.conflictAt = state.log.edited
            if log.changeID != nil && log.edited > state.log.edited {
                let prior = state.reviewMark
                let tied = prior?.edited == log.edited &&
                    (prior?.changeID != log.changeID ||
                     (pendingLog != nil && pendingLog?.incoming != log))
                marked.reviewMark = .init(edited: log.edited, changeID: tied ? nil : log.changeID)
            }
            if let mark = marked.reviewMark, mark != state.reviewMark, !stageIntent(mark, requiresReview: true) {
                requestHistory(after: log, retry: true)
                return
            }
            guard save(marked) else {
                requestHistory(after: log, retry: true)
                return
            }
            if unfinished != nil && state.reviewMark == unfinished?.mark { finishIntent() }
            var trial = state
            if trial.accept(log, reviewedAgainst: state.log) == .apply {
                if pendingLog?.incoming != log || pendingLog?.baseline != state.log || pendingLog?.run != run {
                    pendingLog = LogComparison(baseline: state.log, incoming: log, run: run)
                }
                syncWarning = state.log.changeID == nil
                    ? "Check your first Watch history before saving it here. Your Watch keeps counting."
                    : "Your phone shows the last saved copy. Check the proposed Watch changes before updating."
            } else {
                pendingLog = nil
                syncWarning = log.changeID == nil
                    ? "Update the Watch app to 3.5 and reopen it to sync. Your phone history is unchanged."
                    : "A deleted record or conflicting revision was received. Check the Watch and correct its log before retrying."
            }
            return
        }
        guard checkSnapshot(outcome) else { return }
        guard stageIntent(.init(edited: log.edited, changeID: log.changeID)) else {
            requestHistory(after: log, retry: true)
            return
        }
        #endif
        next.conflictAt = nil
        if save(next) {
            #if os(iOS)
            finishIntent()
            pendingLog = nil
            #endif
            syncWarning = nil
        } else {
            #if os(iOS)
            requestHistory(after: log, retry: true)
            #endif
        }
    }

    func publish() {
        guard readable, WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else {
            syncStatus = "Waiting for connection"
            return
        }
        do {
            #if os(watchOS)
            guard state.log.changeID != nil, state.log.edited != .distantPast else { return }
            let packet = try JSONEncoder().encode(state.log)
            #else
            guard state.plan.edited != .distantPast || challenge != nil else { return }
            let packet = try JSONEncoder().encode(state.plan)
            #endif
            guard packet.count < 60_000 else { throw CocoaError(.fileWriteOutOfSpace) }
            var context = session.applicationContext
            #if os(watchOS)
            context.removeValue(forKey: key)
            context[logKey] = packet
            context[refreshKey] = refreshEcho
            context[runKey] = publisherRun.uuidString
            #else
            if state.plan.edited != .distantPast { context[key] = packet }
            context[refreshKey] = challenge
            #endif
            try session.updateApplicationContext(context)
            #if os(iOS)
            syncStatus = challenge == nil ? "Sync requested" : "Watch refresh requested"
            #else
            syncStatus = "Saved · sync requested"
            #endif
        } catch {
            syncStatus = "Sync unavailable · retry when paired"
        }
    }

    #if os(iOS)
    func retryHistory() {
        if !readable { load() }
        guard readable else { return }
        if needsRefresh {
            requestHistory(retry: true)
        } else {
            resume()
        }
    }

    // A proposed replacement is transient. No automatic merge or export.
    struct LogComparison: Identifiable {
        let id = UUID()
        let baseline: ExerciseLog
        let incoming: ExerciseLog
        let run: UUID?
        var firstImport: Bool { baseline.changeID == nil && baseline.entries.isEmpty && baseline.sets.isEmpty }
    }
    @Published private(set) var pendingLog: LogComparison?
    var historyNeedsReview: Bool {
        pendingLog != nil || state.reviewMark != nil || state.conflictAt != nil || unfinished != nil || !readable
    }

    @discardableResult
    func useReviewedWatchCopy(_ comparison: LogComparison) -> Bool {
        guard readable, let pendingLog, comparison.id == pendingLog.id,
              comparison.baseline == state.log else { return false }
        var next = state
        guard next.accept(pendingLog.incoming, reviewedAgainst: comparison.baseline) == .apply else { return false }
        next.conflictAt = nil
        guard save(next) else {
            requestHistory(after: pendingLog.incoming, retry: true)
            return false
        }
        // The user compared this exact revision, and it is now durable.
        continuity = .approved(pendingLog.run)
        finishIntent()
        self.pendingLog = nil
        syncWarning = nil
        return true
    }

    func setTarget(_ number: Int) {
        var next = state
        next.plan.replace(with: number, at: Date())
        if save(next) { publish() }
    }

    func markRevision() {
        var next = state
        next.plan.flagRevision(at: Date())
        if save(next) { publish() }
    }

    func planReply() -> [String: Any] {
        if QuietPolicy.load().blocks() { return ["AIS.quiet.v1": true] }
        guard readable, let data = try? JSONEncoder().encode(state.plan) else { return [:] }
        return [key: data]
    }
    #endif

    #if os(watchOS)
    // Only the owner may write estimates or relinquish the motion stream.
    // The lease survives a deliberate pause. Nothing persists across launches.
    private var captureOwner: UUID?
    var sensing: Bool { captureOwner != nil }
    func claimCapture(_ id: UUID) -> Bool {
        guard readable, captureOwner == nil, state.started == nil else { return false }
        captureOwner = id
        request = nil
        pendingMessage = nil
        return true
    }

    func releaseCapture(_ id: UUID) {
        if captureOwner == id { captureOwner = nil }
    }

    // A fresh process needs a fresh opt-in. Revocation never waits for I/O.
    @Published private(set) var checksEnabled = false

    func saveDetected(_ set: DetectedSet, at now: Date, owner: UUID) -> Bool {
        guard owner == captureOwner, state.started == nil else { return false }
        var next = state
        guard next.log.upsert(set, at: now), save(next) else { return false }
        publish()
        return true
    }

    func reviewDetected(_ id: UUID, count: Int?) -> Bool {
        var next = state
        guard !sensing else { return false }
        guard next.log.reviewSet(id, reps: count, now: Date()) else {
            problem = "This set expired or is no longer available. Your change was not saved."
            return false
        }
        guard save(next) else { return false }
        publish()
        return true
    }

    func deleteDetected(_ id: UUID?) {
        guard !sensing else {
            problem = "Stop Auto count before removing a set."
            return
        }
        var next = state
        next.log.deleteSet(id, at: Date())
        if save(next) { publish() }
    }

    @Published private(set) var pendingMessage: String?
    private var foreground = false
    private var request: PlanRequest?

    func startTimer() {
        guard !sensing, state.started == nil else { return }
        request = nil
        pendingMessage = nil
        var next = state
        next.started = Date()
        save(next)
    }

    func discardTimer() {
        var next = state
        next.started = nil
        save(next)
    }

    func finish(at end: Date, completed: Bool, brace: ExerciseEntry.Brace, comfort: Int?) -> Bool {
        var next = state
        guard next.record(at: end, completed: completed, brace: brace, comfort: comfort) else {
            problem = "Check the timer (maximum 24 hours) or the seven-day log limit of 160 entries."
            return false
        }
        // Sync ordering reflects commit time even if the result sheet stayed open.
        next.log.touch(Date())
        guard save(next) else { return false }
        publish()
        return true
    }

    func remove(_ id: UUID?) {
        var next = state
        next.log.entries.removeAll { id == nil || $0.id == id }
        next.log.touch(Date())
        if save(next) { publish() }
    }

    func configure(allowed: Bool, hour: Int) {
        checksEnabled = false
        request = nil
        pendingMessage = nil
        var next = state
        next.allowed = false
        next.hour = hour
        if !allowed, next.review?.state == .waiting { next.review?.state = .blocked }
        if save(next) {
            checksEnabled = allowed
            if allowed { evaluate() }
        }
    }

    func scene(active: Bool) {
        foreground = active
        if active { resume(); evaluate() }
        else { request = nil; pendingMessage = nil }
    }

    func evaluate() { evaluate(now: Date()) }

    func evaluate(now: Date) {
        if QuietPolicy.load().blocks(at: now) {
            request = nil
            pendingMessage = "Quiet mode is on"
            return
        }
        guard foreground, readable, checksEnabled, state.plan.active else { return }
        let day = ExerciseDay.key(now)
        // Keep the most recent day across earlier times and calendar rollback.
        if let last = state.review?.day, day < last {
            request = nil
            pendingMessage = "Check paused after a date change"
            return
        }
        if state.review?.day != day {
            request = nil
            pendingMessage = nil
            guard let fresh = ExerciseReview.begin(state.plan, now: now, hour: state.hour) else { return }
            var next = state
            next.review = fresh
            guard save(next) else { return }
        }
        guard var review = state.review, review.state == .waiting else { pendingMessage = nil; return }
        if !review.inWindow(now) {
            request = nil
            var next = state
            review.state = .expired
            next.review = review
            pendingMessage = nil
            save(next)
            return
        }
        guard now >= review.due, !sensing, state.started == nil, request == nil else { return }
        // A cached plan can be stale. Reconfirm its version with the phone
        // before evaluating the delayed record. Never queue a future alert.
        guard WCSession.isSupported(), WCSession.default.activationState == .activated,
              WCSession.default.isReachable else {
            pendingMessage = "Waiting for iPhone to confirm the plan"
            return
        }
        let attempt = PlanRequest()
        let token = attempt.id
        request = attempt
        pendingMessage = "Checking the plan…"
        WCSession.default.sendMessage(["AIS.planCheck.v1": true], replyHandler: { reply in
            let packet = reply["AIS.exercises.v1"] as? Data
            let quiet = reply["AIS.quiet.v1"] as? Bool == true
            Task { @MainActor in self.resolve(token, packet: packet, quiet: quiet) }
        }, errorHandler: { _ in
            Task { @MainActor in self.resolve(token, packet: nil) }
        })
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(10))
            if request?.id == token { resolve(token, packet: nil) }
        }
    }

    private func resolve(_ token: UUID, packet: Data?, quiet: Bool = false) {
        guard let attempt = request, attempt.id == token else { return }
        request = nil
        pendingMessage = nil
        guard attempt.accepts(token) else {
            pendingMessage = "Confirmation expired. Waiting for iPhone."
            return
        }
        if quiet || QuietPolicy.load().blocks() {
            pendingMessage = "Log checks are paused"
            return
        }
        guard foreground, readable, checksEnabled, !sensing, state.started == nil, var review = state.review, review.state == .waiting else { return }
        guard let packet, packet.count < 60_000,
              let plan = try? JSONDecoder().decode(ExercisePlan.self, from: packet) else {
            pendingMessage = "Plan unverified · will retry while active"
            return
        }
        var next = state
        let decision = next.accept(plan)
        guard decision == .apply || (decision == .duplicate && state.conflictAt == nil) else {
            _ = checkSnapshot(decision)
            pendingMessage = "Plan unverified · will retry while active"
            return
        }
        let now = Date()
        // A phone reply is a snapshot. There is no interruption on delivery.
        _ = review.check(plan: plan, count: next.log.count(now),
                         allowed: checksEnabled, now: now)
        next.review = review
        next.conflictAt = nil
        guard save(next) else { return }
        syncWarning = nil
    }
    #endif
}
