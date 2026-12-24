import Foundation
import CoreMotion
import WatchKit
import Combine

// The recognition template is local to the Watch. Never transmit sensor traces.
nonisolated struct ExercisePattern: Identifiable, Codable, Equatable {
    let id: UUID
    let name: String
    let placement: String
    let features: [Float]
    // Local scalar and flag only. Older Watch records lack both keys.
    var spread: Double? = nil
    var closeMatch: Bool? = nil
    // Maximum turn deviation in radians. Never added to the paired log.
    var turnSpread: Double? = nil
    // Watch-only features for the three original examples, when stable.
    var variants: [Double]? = nil
}

// One serialized writer for all Watch views. Preserve the existing on-disk
// array. A snapshot has a process-local revision and is checked against disk.
@MainActor
private final class PatternLibrary {
    static let shared = PatternLibrary()
    private let file = URL.applicationSupportDirectory.appendingPathComponent("AIS-MotionPatterns-v1.json")
    private(set) var items: [ExercisePattern] = []
    private(set) var revision = UUID()

    func refresh() throws {
        let latest: [ExercisePattern]
        do {
            latest = try JSONDecoder().decode([ExercisePattern].self, from: Data(contentsOf: file))
        } catch CocoaError.fileReadNoSuchFile {
            latest = []
        }
        guard latest.count <= 6, Set(latest.map(\.id)).count == latest.count,
              latest.allSatisfy({ DetectedSet.allowed($0.name) && $0.features.count == Int(ais_width()) })
        else { throw CocoaError(.fileReadCorruptFile) }
        if latest != items {
            items = latest
            revision = UUID()
        }
    }

    func replace(_ next: [ExercisePattern], expected: UUID?) throws {
        try refresh()
        guard revision == expected else { throw CocoaError(.fileWriteUnknown) }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                                               withIntermediateDirectories: true)
        try JSONEncoder().encode(next).write(to: file, options: [.atomic, .completeFileProtection])
        items = next
        revision = UUID()
    }
}

private nonisolated final class CounterHandle {
    let pointer: OpaquePointer
    init?() {
        guard let allocated = ais_create() else { return nil }
        pointer = allocated
    }
    deinit { ais_destroy(pointer) }
}

@MainActor
final class MotionCoach: NSObject, ObservableObject, WKExtendedRuntimeSessionDelegate {
    @Published private(set) var checkMovement = false
    @Published private(set) var latestSavedID: UUID?
    @Published private(set) var singleName: String?
    @Published private(set) var patterns: [ExercisePattern] = []
    @Published private(set) var active = false
    @Published private(set) var paused = false
    private var streamID: UUID?
    private var restBegan: ContinuousClock.Instant?
    private var beganAt: ContinuousClock.Instant = .now
    @Published private(set) var teaching: String?
    @Published private(set) var headline = "Ready"
    @Published private(set) var detail = "Choose a movement from your care plan."
    @Published private(set) var examples = 0
    @Published private(set) var total = 0
    @Published private(set) var current: DetectedSet?
    @Published private(set) var accessible = true

    private let library = PatternLibrary.shared
    private var patternRevision: UUID?
    private let motion = CMMotionManager()
    private var handle: CounterHandle?
    private var candidates: [ExercisePattern] = []
    private var token: UUID?
    private var runtime: WKExtendedRuntimeSession?
    private var watchdog: Task<Void, Never>?
    @Published private(set) var finishing = false
    @Published private(set) var incompleteEnd = false
    private var finishTask: Task<Void, Never>?
    private var finishDeadline: ContinuousClock.Instant?
    private var lastMotionTime: Double?
    private var finishSampleLimit: Double?
    private var lastFrame = Date()
    private var started = Date()
    private var lastHit = Date()
    private var anchorTime: Double?
    private var firstReady = false
    private var lastStatus: Int32 = -100
    private var captureDay = ""
    private var capturePlacement = ""
    private var placement: String {
        let device = WKInterfaceDevice.current()
        return "\(device.wristLocation.rawValue)-\(device.crownOrientation.rawValue)"
    }
    var available: [ExercisePattern] { patterns.filter { $0.placement == placement } }
    private func loadProfile(_ pattern: ExercisePattern, into engine: OpaquePointer) -> Bool {
        pattern.features.withUnsafeBufferPointer { values in
            if let variants = pattern.variants {
                guard variants.count == Int(ais_variant_width()),
                      let spread = pattern.spread, let turn = pattern.turnSpread else { return false }
                return variants.withUnsafeBufferPointer {
                    ais_import_variants(engine, values.baseAddress, Int32(values.count), spread,
                                        turn, $0.baseAddress, Int32($0.count)) == 1
                }
            }
            if let turn = pattern.turnSpread {
                guard let spread = pattern.spread else { return false }
                return ais_import_turn(engine, values.baseAddress, Int32(values.count), spread, turn) == 1
            }
            if let spread = pattern.spread {
                return ais_import_profile(engine, values.baseAddress, Int32(values.count), spread) == 1
            }
            return ais_import(engine, values.baseAddress, Int32(values.count)) == 1
        }
    }
    func combinedAvailable() -> Bool {
        let list = available
        guard !list.isEmpty, let probe = CounterHandle() else { return false }
        return list.allSatisfy { loadProfile($0, into: probe.pointer) } && ais_has_overlap(probe.pointer) == 0
    }
    var hasOtherPlacement: Bool { available.count != patterns.count }

    override init() {
        super.init()
        reload()
    }

    func reload() {
        guard !active else { return }
        do {
            try library.refresh()
            patterns = library.items
            patternRevision = library.revision
            accessible = true
        } catch {
            accessible = false
            patternRevision = nil
            patterns = []
            headline = "Patterns unavailable"
            detail = "Unlock the Watch and retry. Existing patterns were left unchanged."
        }
    }

    private func write(_ values: [ExercisePattern]) -> Bool {
        guard accessible else { return false }
        do {
            try library.replace(values, expected: patternRevision)
            patterns = library.items
            patternRevision = library.revision
            return true
        } catch { return false }
    }

    func forget(_ id: UUID) {
        guard !active, !ExerciseStore.shared.sensing else {
            headline = "Stop Auto count first"
            detail = "No patterns were removed."
            return
        }
        reload()
        guard accessible else { return }
        guard patterns.contains(where: { $0.id == id }) else {
            headline = "Pattern already removed"
            return
        }
        if write(patterns.filter { $0.id != id }) {
            headline = "Pattern removed"
            detail = "Earlier estimated sets are unchanged."
        } else {
            reload()
            headline = "Could not remove pattern"
            detail = "Check the current list, storage and Watch lock."
        }
    }

    func begin(name: String? = nil, only selectedID: UUID? = nil) {
        guard !active else { return }
        let previous = patternRevision
        reload()
        guard accessible else { return }
        if name == nil && selectedID == nil && previous != patternRevision {
            headline = "Pattern list changed"
            detail = "Check the list before starting."
            return
        }
        guard ExerciseStore.shared.state.started == nil else {
            headline = "Timer is running"
            detail = "Finish the manual timer first."
            return
        }
        if let name {
            guard DetectedSet.allowed(name), patterns.count < 6,
                  !patterns.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) else {
                headline = "Choose another name"
                detail = "Use a unique short name with letters, numbers, spaces or hyphens."
                return
            }
        } else if available.isEmpty {
            headline = "Teach a movement first"
            detail = "Use the same wrist and crown settings each time."
            return
        }
        guard motion.isDeviceMotionAvailable, let engine = CounterHandle() else {
            headline = "Motion unavailable"
            detail = "A physical Apple Watch with device motion is required."
            return
        }
        let selected = available.filter { selectedID == nil || $0.id == selectedID }
        guard selectedID == nil || (name == nil && selected.count == 1) else {
            headline = "Pattern unavailable"
            detail = "Check your wrist and crown settings."
            return
        }
        for pattern in selected {
            guard loadProfile(pattern, into: engine.pointer) else {
                headline = "Invalid pattern"
                detail = "Remove and teach \(pattern.name) again."
                return
            }
        }
        guard ais_has_overlap(engine.pointer) == 0 else {
            headline = "Patterns overlap"
            detail = "Choose one for this set. Your other patterns stay saved."
            return
        }
        let capture = UUID()
        guard ExerciseStore.shared.claimCapture(capture) else {
            headline = "Recording unavailable"
            detail = "End any other recording or timer, then check that the Watch is unlocked."
            return
        }
        candidates = selected
        singleName = name == nil && selected.count == 1 ? selected.first?.name : nil
        checkMovement = false
        latestSavedID = nil
        incompleteEnd = false
        lastMotionTime = nil
        if name != nil { ais_teach(engine.pointer) }
        handle = engine
        teaching = name
        examples = 0
        total = 0
        current = nil
        lastStatus = -100
        firstReady = false
        anchorTime = nil
        paused = false
        restBegan = nil
        beganAt = .now
        started = Date()
        lastHit = started
        lastFrame = started
        captureDay = ExerciseDay.key(started)
        capturePlacement = placement
        token = capture
        active = true
        headline = "Get ready"
        detail = "Rest in the starting position until the tap."
        let session = WKExtendedRuntimeSession()
        runtime = session
        session.delegate = self
        session.start()
        startStream()
        watchdog = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self, self.token == capture else { return }
                let now = Date()
                if self.placement != self.capturePlacement {
                    self.stop("Watch placement changed", "Use a pattern learned on this wrist and crown setting.")
                } else if self.beganAt.duration(to: .now) >= .seconds(1800) || ExerciseDay.key(now) != self.captureDay {
                    self.stop("Capture ended", "Accepted sets are already saved.")
                } else if let rest = self.restBegan {
                    if rest.duration(to: .now) >= .seconds(120) { self.stop("Rest break ended") }
                } else if now.timeIntervalSince(self.lastFrame) > 10 {
                    self.stop("Motion interrupted", "Check motion permission and try again.")
                } else if now.timeIntervalSince(self.lastHit) > 120 {
                    self.stop("Auto count ended", "No accepted movement for two minutes.")
                }
            }
        }
    }

    private func startStream() {
        let stream = UUID()
        streamID = stream
        motion.deviceMotionUpdateInterval = 1.0 / 25
        motion.startDeviceMotionUpdates(to: .main) { [weak self] sample, error in
            // The main queue serializes events with Stop, navigation and phone updates.
            MainActor.assumeIsolated {
                guard let self, self.streamID == stream, self.active, !self.paused else { return }
                guard error == nil, let sample else {
                    self.stop("Motion unavailable", "Check Motion & Fitness access on the Watch.")
                    return
                }
                self.consume(sample)
            }
        }
    }

    // Independently requested by the wearer. Only an in-progress cycle may
    // settle. Never extrapolate a sample, lower a threshold or start a cycle.
    func finishSet() {
        guard active, !paused, teaching == nil, !finishing, let capture = token else { return }
        guard lastStatus == 2, let t = lastMotionTime else { stop(); return }
        finishing = true
        let limit = ContinuousClock.now.advanced(by: .milliseconds(400))
        finishDeadline = limit
        finishSampleLimit = t + 0.400
        headline = "Finishing set"
        detail = "Checking the last movement. Stop now ends sensing immediately."
        finishTask = Task { @MainActor [weak self] in
            do { try await ContinuousClock().sleep(until: limit) } catch { return }
            guard let self, self.token == capture, self.finishing else { return }
            self.stop()
        }
    }

    func pauseCounting() {
        if finishing { stop(); return }
        guard active, !paused, teaching == nil, let handle else { return }
        paused = true
        restBegan = .now
        streamID = nil
        motion.stopDeviceMotionUpdates()
        ais_break_set(handle.pointer)
        current = nil
        headline = "Paused"
        detail = "Saved counts stay. After two minutes this recording will end. Start again whenever you like."
    }

    func resumeCounting() {
        guard active, paused, let restBegan else { return }
        let now = Date()
        guard restBegan.duration(to: .now) < .seconds(120),
              beganAt.duration(to: .now) < .seconds(1800),
              placement == capturePlacement, ExerciseDay.key(now) == captureDay else {
            stop("Recording ended", "Your saved counts are unchanged.")
            return
        }
        self.restBegan = nil
        checkMovement = false
        paused = false
        lastHit = now
        lastFrame = now
        anchorTime = nil
        lastStatus = -100
        firstReady = false
        headline = "Get ready"
        detail = "Wait for the tap. New sets start with two matching movements."
        startStream()
    }

    private func consume(_ sample: CMDeviceMotion) {
        guard let handle else { return }
        let now = Date()
        guard capturePlacement == placement,
              beganAt.duration(to: .now) < .seconds(1800), now.timeIntervalSince(lastFrame) <= 10 else {
            stop("Capture interrupted", "Check the Watch fit and restart when ready. Saved sets are unchanged.")
            return
        }
        lastFrame = now
        guard ExerciseDay.key(now) == captureDay else {
            stop("New day", "Start another recording for today.")
            return
        }
        let t = sample.timestamp
        if finishing {
            guard let deadline = finishDeadline, let limit = finishSampleLimit,
                  ContinuousClock.now < deadline, t <= limit else { stop(); return }
        }
        lastMotionTime = t
        if anchorTime == nil { anchorTime = t }
        guard t - (anchorTime ?? t) >= 3 else { return }
        let g = sample.gravity, r = sample.rotationRate, a = sample.userAcceleration
        let engine = handle.pointer
        let event = ais_feed(engine, t, g.x, g.y, g.z, r.x, r.y, r.z, a.x, a.y, a.z)
        if finishing && event != 2 && event != 6 {
            // Preserve the incomplete ending. A tentative match or a rejected
            // cycle does not create an estimate and cannot initiate a new set.
            stop()
            return
        }
        if event == lastStatus && (0...2).contains(event) { return }
        lastStatus = event
        switch event {
        case 0:
            headline = "Hold still briefly"
        case 1:
            if !firstReady {
                firstReady = true
                WKInterfaceDevice.current().play(.click)
                detail = "Return to the start and pause briefly after each repetition."
            }
            headline = teaching == nil ? "Listening for movement" : "Ready to learn"
        case 2:
            headline = "Tracking movement"
        case 3:
            examples = Int(ais_examples(engine))
            lastHit = now
            detail = "Example \(examples) of 3 captured."
        case 4, 7:
            guard let name = teaching else { return }
            var features = [Float](repeating: 0, count: Int(ais_width()))
            let ok = features.withUnsafeMutableBufferPointer {
                ais_export(engine, $0.baseAddress, Int32($0.count))
            }
            let turn = ais_turn_spread(engine)
            var variants = [Double](repeating: 0, count: Int(ais_variant_width()))
            let captured = variants.withUnsafeMutableBufferPointer {
                ais_export_variants(engine, $0.baseAddress, Int32($0.count)) == 1
            }
            let model = ExercisePattern(id: UUID(), name: name, placement: capturePlacement,
                                        features: features, spread: ais_spread(engine), closeMatch: event == 7,
                                        turnSpread: turn >= 0 ? turn : nil, variants: captured ? variants : nil)
            guard ok == 1, let probe = CounterHandle(), loadProfile(model, into: probe.pointer), write(patterns + [model]) else {
                stop("Pattern not saved", "Check the current list and Watch storage.")
                reload()
                return
            }
            if event == 7 {
                stop("Pattern saved", "This match was close to the limit. Counts may be missed. You can use the timer without repeating the movement.")
            } else {
                stop("Learned \(name)", "Tap Start counting for automatic recognition.")
            }
            WKInterfaceDevice.current().play(.success)
        case 5:
            headline = "Possible match"
            current = nil
            detail = "One possible match. Waiting for a second."
        case 6:
            let index = Int(ais_label(engine))
            guard candidates.indices.contains(index) else { return }
            let name = candidates[index].name
            let addition = Int(ais_increment(engine))
            var set = DetectedSet(id: UUID(), day: captureDay, name: name, last: now, reps: addition)
            if addition == 1, let prior = current, prior.name == name, prior.reps < 999 {
                set = prior
                set.last = now
                set.reps += 1
            }
            guard library.revision == patternRevision else {
                stop("Patterns changed", "Review the list. Earlier saved counts are unchanged.")
                reload()
                return
            }
            guard let token, ExerciseStore.shared.saveDetected(set, at: now, owner: token) else {
                stop("Could not save set", "Check Watch storage. Earlier saved counts are unchanged.")
                return
            }
            lastHit = now
            current = set
            latestSavedID = set.id
            total += addition
            if finishing { stop(); return }
            detail = "Saved on Watch. You can rest or stop at any time."
        case -5:
            pauseCounting()
            checkMovement = true
            headline = "Count paused"
            detail = singleName == nil
                ? "The movement was unclear. Counts are saved. Resume when ready or stop to choose a pattern. No need to repeat it."
                : "The movement was unclear. Resume for the same exercise or stop to switch. No need to repeat it."
            WKInterfaceDevice.current().play(.click)
        case -4:
            stop("Pattern not saved", "The Watch could not reliably match all three examples. You can use the timer. No extra repetitions are needed.")
        case -3:
            stop("Movements too similar", "The Watch could mix these up. The new pattern was not saved. You can use the timer.")
        case -2:
            current = nil
            firstReady = false
            detail = "Signal interrupted. Rest at the start for a new tap."
        default:
            current = nil
            detail = teaching == nil ? "No clear match. Count unchanged." : "Example skipped. Use the same start and a short pause."
        }
    }

    func stop(_ title: String = "Stopped", _ message: String? = nil) {
        guard active, let capture = token else { return }
        incompleteEnd = message == nil && teaching == nil && !paused && (lastStatus == 2 || lastStatus == 5)
        finishTask?.cancel()
        finishTask = nil
        finishing = false
        finishDeadline = nil
        finishSampleLimit = nil
        token = nil
        streamID = nil
        paused = false
        restBegan = nil
        motion.stopDeviceMotionUpdates()
        watchdog?.cancel()
        watchdog = nil
        let old = runtime
        runtime = nil
        if old?.state == .running { old?.invalidate() }
        handle = nil
        candidates = []
        singleName = nil
        checkMovement = false
        active = false
        ExerciseStore.shared.releaseCapture(capture)
        headline = incompleteEnd ? "Last movement unconfirmed" : title
        if incompleteEnd {
            detail = total == 0
                ? "No set saved. Two complete matches are needed. You can leave it here. No need to repeat."
                : "\(total) estimated reps saved. You can review your count or leave it as it is. No need to repeat."
        } else if teaching == nil && message == nil && total == 0 {
            headline = "No set saved"
            detail = "Two matches are needed to save a set. You can stop here. No need to repeat."
        } else {
            detail = message ?? (teaching == nil ? "\(total) estimated reps saved automatically." : "No example was logged as exercise.")
        }
        teaching = nil
    }

    nonisolated func extendedRuntimeSessionDidStart(_ session: WKExtendedRuntimeSession) {
        Task { @MainActor in
            if self.runtime !== session && session.state == .running { session.invalidate() }
        }
    }

    nonisolated func extendedRuntimeSessionWillExpire(_ session: WKExtendedRuntimeSession) {
        let id = ObjectIdentifier(session)
        Task { @MainActor in
            if let live = self.runtime, ObjectIdentifier(live) == id {
                self.stop("Watch time limit", "Start a new session to continue.")
            }
        }
    }

    nonisolated func extendedRuntimeSession(_ session: WKExtendedRuntimeSession,
                                           didInvalidateWith reason: WKExtendedRuntimeSessionInvalidationReason,
                                           error: Error?) {
        let id = ObjectIdentifier(session)
        Task { @MainActor in
            if let live = self.runtime, ObjectIdentifier(live) == id {
                self.stop("Watch session ended", "Open Auto count and try again. Earlier saved sets are unchanged.")
            }
        }
    }
}
