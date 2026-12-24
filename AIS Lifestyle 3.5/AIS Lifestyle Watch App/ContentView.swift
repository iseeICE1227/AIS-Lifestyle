import Foundation
import CoreML
import WatchConnectivity
import SwiftUI
import CoreMotion
import Combine
import WatchKit

struct Recording: Identifiable {
    let id: String
    let date: Date
    let activity: String
    let brace: String
    let samples: Int
    let simulated: Bool
}

class MotionManager: ObservableObject {

    private let inference = LiveActivityInference()

    @Published var predictedActivity = "Waiting"
    @Published var modelScore: Double? = nil
    @Published private(set) var recordedBrace = "Not specified"
    @Published private(set) var sittingSeconds = 0.0
    @Published private(set) var movementSeconds = 0.0
    @Published private(set) var analyzedSeconds = 0.0
    @Published private(set) var longestSitting = 0.0
    @Published private(set) var sittingChanges = 0
    private var lastScoredSensorTime: Double?
    private var lastScoredLabel: String?
    private var sittingRun = 0.0
    private let motion = CMMotionManager()
    private var timer: Timer?
    private var startTime = Date()
    private var rows: [String] = []
    private var sessionID = ""
    private var sessionActivity = ""
    private var sessionBrace = ""

    @Published var ax = 0.0
    @Published var ay = 0.0
    @Published var az = 0.0

    @Published var gx = 0.0
    @Published var gy = 0.0
    @Published var gz = 0.0

    @Published var elapsed = 0.0
    @Published var sampleCount = 0
    @Published var isRecording = false
    @Published var status = "Ready"
    @Published var history: [Recording] = []

    #if targetEnvironment(simulator)
    let isSimulation = true
    #else
    let isSimulation = false
    #endif

    private var folder: URL {
        FileManager.default.urls(
            for: .documentDirectory,
            in: .userDomainMask
        )[0]
    }

    init() {
        loadHistory()
    }

    func start(activity: String, brace: String) {

        guard !isRecording else { return }

        if !isSimulation && !motion.isDeviceMotionAvailable {
            status = "Sensor unavailable"
            return
        }

        sessionID = UUID().uuidString
        sessionActivity = activity
        sessionBrace = brace
        recordedBrace = brace

        startTime = Date()
        elapsed = 0
        sampleCount = 0

        rows = [
            "session_id,timestamp,elapsed_s,activity,brace_status,simulated,ax_g,ay_g,az_g,gx_rad_s,gy_rad_s,gz_rad_s,predicted_activity,model_score,new_prediction_window"
        ]

        isRecording = true
        status = "Recording"
        inference.reset()
        predictedActivity = "Collecting..."
        modelScore = nil
        sittingSeconds = 0
        movementSeconds = 0
        analyzedSeconds = 0
        longestSitting = 0
        sittingChanges = 0
        lastScoredSensorTime = nil
        lastScoredLabel = nil
        sittingRun = 0
        
        if isSimulation {

            timer = Timer.scheduledTimer(
                withTimeInterval: 0.05,
                repeats: true
            ) { [weak self] _ in

                guard let self = self else { return }

                let t = Date().timeIntervalSince(self.startTime)

                self.ax = sin(t * 5) * 0.3
                    + Double.random(in: -0.03...0.03)

                self.ay = cos(t * 5) * 0.2
                    + Double.random(in: -0.03...0.03)

                self.az = 0.9 + sin(t * 3) * 0.1

                self.gx = sin(t * 4) * 0.5
                self.gy = cos(t * 4) * 0.3
                self.gz = sin(t * 2) * 0.2

                self.capture(
                    sensorTime: t
                )
            }

        } else {

            motion.deviceMotionUpdateInterval = 1.0 / 20.0

            motion.startDeviceMotionUpdates(
                to: .main
            ) { [weak self] data, error in

                guard let self = self else { return }

                if error != nil {
                    self.stop()
                    self.status = "Sensor error"
                    return
                }

                guard let data = data else { return }

                self.ax = data.userAcceleration.x + data.gravity.x
                self.ay = data.userAcceleration.y + data.gravity.y
                self.az = data.userAcceleration.z + data.gravity.z

                self.gx = data.rotationRate.x
                self.gy = data.rotationRate.y
                self.gz = data.rotationRate.z

                self.capture(sensorTime: data.timestamp)
            }
        }
    }

    private func capture(sensorTime: TimeInterval) {

        guard isRecording else { return }

        let now = Date()
        elapsed = now.timeIntervalSince(startTime)
        sampleCount += 1
        
        var isNewPredictionWindow = false

        if let prediction = inference.ingest(
            timestamp: sensorTime,
            values: [ax, ay, az, gx, gy, gz]
        ) {
            predictedActivity = prediction.label
            modelScore = prediction.score
            isNewPredictionWindow = prediction.score != nil
            if let score = prediction.score, score.isFinite, (0...1).contains(score) {
                updatePatientInsights(label: prediction.label, time: sensorTime)
            } else {
                // A reset or unscored prediction breaks any sitting spell.
                lastScoredSensorTime = nil
                lastScoredLabel = nil
                sittingRun = 0
            }
        }
    
        let values = [ax, ay, az, gx, gy, gz]
            .map {
                String(
                    format: "%.6f",
                    locale: Locale(identifier: "en_US_POSIX"),
                    $0
                )
            }
            .joined(separator: ",")

        let timestamp = ISO8601DateFormatter().string(from: now)

        let seconds = String(
            format: "%.6f",
            locale: Locale(identifier: "en_US_POSIX"),
            elapsed
        )

        let scoreText = modelScore.map { String(describing: $0) } ?? ""

        rows.append(
            "\(sessionID),\(timestamp),\(seconds),\(sessionActivity),\(sessionBrace),\(isSimulation),\(values),\(predictedActivity),\(scoreText),\(isNewPredictionWindow)"
        )
    }

    // Count each scored, non-overlapping five-second window just once.
    // These are provisional estimates for this recording, not daily wear time.
    private func updatePatientInsights(label: String, time: Double) {
        let allowed = ["Walking", "Jogging", "Stairs", "Sitting", "Standing", "Other"]
        guard allowed.contains(label) else {
            lastScoredSensorTime = nil
            lastScoredLabel = nil
            sittingRun = 0
            return
        }
        let adjacent = lastScoredSensorTime.map { abs(time - $0 - 5.0) <= 0.30 } ?? false
        analyzedSeconds += 5
        if label == "Sitting" {
            sittingSeconds += 5
            sittingRun = adjacent && lastScoredLabel == "Sitting" ? sittingRun + 5 : 5
            longestSitting = max(longestSitting, sittingRun)
        } else {
            if ["Walking", "Jogging", "Stairs"].contains(label) { movementSeconds += 5 }
            if adjacent, lastScoredLabel == "Sitting", ["Walking", "Jogging", "Stairs", "Standing"].contains(label) {
                sittingChanges += 1
            }
            sittingRun = 0
        }
        lastScoredSensorTime = time
        lastScoredLabel = label
    }

    func stop() {

        guard isRecording else { return }

        timer?.invalidate()
        timer = nil

        motion.stopDeviceMotionUpdates()
        isRecording = false

        let filename = "\(sessionID).csv"
        let url = folder.appendingPathComponent(filename)

        do {

            try rows.joined(separator: "\n")
                .write(
                    to: url,
                    atomically: true,
                    encoding: .utf8
                )

            status = "Saved"
            loadHistory()
            WatchFileSync.shared.send(url)
            
        } catch {
            status = "Save failed"
        }
    }

    func loadHistory() {

        let files = (
            try? FileManager.default.contentsOfDirectory(
                at: folder,
                includingPropertiesForKeys: nil
            )
        ) ?? []

        history = files.compactMap { url in

            guard url.pathExtension == "csv",
                  let content = try? String(
                    contentsOf: url,
                    encoding: .utf8
                  )
            else { return nil }

            let lines = content.split(separator: "\n")

            guard lines.count > 1 else { return nil }

            let fields = lines[1].split(
                separator: ",",
                omittingEmptySubsequences: false
            )

            guard [12, 14, 15].contains(fields.count) else { return nil }

            let date = ISO8601DateFormatter()
                .date(from: String(fields[1])) ?? Date()

            return Recording(
                id: String(fields[0]),
                date: date,
                activity: String(fields[3]),
                brace: String(fields[4]),
                samples: lines.count - 1,
                simulated: fields[5] == "true"
            )

        }.sorted { $0.date > $1.date }
    }
}

private struct ManualRecordingView: View {
    @StateObject private var manager = MotionManager()
    @State private var brace = "Not specified"
    @State private var referenceActivity = "Walking"
    @State private var showHistory = false
    #if DEBUG
    @State private var testingTools = false
    #endif
    private let braceOptions = ["Not specified", "Wearing", "Not Wearing"]
    private let activities = ["Walking", "Jogging", "Sitting", "Standing", "Stairs", "Other"]

    private var recordingReference: String {
        #if DEBUG
        if testingTools { return referenceActivity }
        #endif
        return "Not specified"
    }
    private func braceTitle(_ value: String) -> String {
        if value == "Wearing" { return "Brace on" }
        if value == "Not Wearing" { return "Brace off" }
        return "Not specified"
    }
    private func durationText(_ seconds: Double) -> String {
        let rounded = max(0, Int(seconds.rounded()))
        return rounded >= 60 ? String(format: "%d:%02d", rounded / 60, rounded % 60) : "\(rounded) s"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 5) {
                    Image(systemName: "waveform.path").foregroundStyle(.mint)
                    Text("AIS Lifestyle").font(.headline)
                }
                #if targetEnvironment(simulator)
                Label("Simulator · test only", systemImage: "exclamationmark.circle")
                    .font(.caption2).foregroundStyle(.orange)
                #endif
                if !manager.isRecording {
                    Text("Brace for this recording").font(.caption2).foregroundStyle(.secondary)
                    Picker("Brace", selection: $brace) {
                        ForEach(braceOptions, id: \.self) { option in
                            Text(option == "Wearing" ? "Brace on" : option == "Not Wearing" ? "Brace off" : "Not specified")
                                .tag(option)
                        }
                    }
                    .labelsHidden()
                    Text("Optional. You can also log wear in your iPhone diary.")
                        .font(.caption2).foregroundStyle(.secondary)
                    #if DEBUG
                    if testingTools {
                        Text("Reference activity · test").font(.caption2).foregroundStyle(.secondary)
                        Picker("Reference activity", selection: $referenceActivity) {
                            ForEach(activities, id: \.self) { Text($0).tag($0) }
                        }.labelsHidden()
                    }
                    #endif
                } else {
                    Label(braceTitle(manager.recordedBrace), systemImage: "checkmark.circle")
                        .font(.caption2).foregroundStyle(.secondary)
                    Text("Current activity").font(.caption2).foregroundStyle(.secondary)
                    Text(manager.predictedActivity)
                        .font(.title3.bold()).foregroundStyle(.mint)
                }

                if manager.analyzedSeconds > 0 {
                    Text(manager.isRecording ? "This recording" : "Last recording · " + braceTitle(manager.recordedBrace))
                        .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        resultTile("Sitting", durationText(manager.sittingSeconds), .orange)
                        resultTile("Moving", durationText(manager.movementSeconds), .mint)
                    }
                    Text("Longest sitting: " + durationText(manager.longestSitting))
                        .font(.caption)
                    Text("\(manager.sittingChanges) sitting → moving/standing")
                        .font(.caption2).foregroundStyle(.secondary)
                    Text(durationText(manager.analyzedSeconds) + " analyzed")
                        .font(.caption2).foregroundStyle(.secondary)
                } else if manager.isRecording {
                    Text("Analyzing your motion…").font(.caption).foregroundStyle(.secondary)
                }

                Button {
                    if manager.isRecording { manager.stop() }
                    else { manager.start(activity: recordingReference, brace: brace) }
                } label: {
                    Label(manager.isRecording ? "Finish recording" : "Record activity",
                          systemImage: manager.isRecording ? "stop.fill" : "play.fill")
                        .fontWeight(.semibold).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(manager.isRecording ? .red : .teal)

                if manager.isRecording {
                    Text("If your brace setting changes, finish this recording and start a new one.")
                        .font(.caption2).foregroundStyle(.secondary)
                } else if manager.status == "Saved" {
                    Label("Recording saved", systemImage: "checkmark.circle")
                        .foregroundStyle(.mint).font(.caption)
                    Text("Open the iPhone app to see your brace-aware activity insights after transfer.")
                        .font(.caption2).foregroundStyle(.secondary)
                } else if manager.status != "Ready" {
                    Text(manager.status).font(.caption2).foregroundStyle(.secondary)
                }

                Button {
                    manager.loadHistory()
                    showHistory = true
                } label: {
                    Label("Recordings (\(manager.history.count))", systemImage: "clock.arrow.circlepath")
                        .font(.caption)
                }
                #if DEBUG
                Toggle("Testing tools", isOn: $testingTools)
                    .font(.caption2).disabled(manager.isRecording)
                if testingTools {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Samples: \(manager.sampleCount)")
                        Text("Elapsed: " + durationText(manager.elapsed))
                        if let score = manager.modelScore {
                            Text("Model score: \(Int((score * 100).rounded()))%")
                        }
                        Text(String(format: "Accel: %.2f  %.2f  %.2f", manager.ax, manager.ay, manager.az))
                        Text(String(format: "Gyro: %.2f  %.2f  %.2f", manager.gx, manager.gy, manager.gz))
                    }
                    .font(.caption2).foregroundStyle(.secondary)
                }
                #endif
            }
            .padding(.horizontal, 3)
        }
        .sheet(isPresented: $showHistory) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Recordings").font(.headline)
                    if manager.history.isEmpty {
                        Text("No saved recordings yet").font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach(manager.history) { record in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(record.date.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption.weight(.medium))
                            Text(record.brace == "Wearing" ? "Brace on · selected" :
                                 record.brace == "Not Wearing" ? "Brace off · selected" : "Brace not specified")
                                .font(.caption2).foregroundStyle(.secondary)
                            if record.simulated {
                                Text("Simulator recording").font(.caption2).foregroundStyle(.orange)
                            }
                        }
                        Divider()
                    }
                }.padding()
            }
        }
    }

    private func resultTile(_ title: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).font(.headline).monospacedDigit().foregroundStyle(color)
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
        .padding(8)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 9))
    }
}

#Preview {
    ContentView()
}


final class WatchFileSync: NSObject, WCSessionDelegate {

    static let shared = WatchFileSync()

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        let plan = context["AIS.exercises.v1"] as? Data
        let token = context["AIS.logRefresh.v32"] as? String
        Task { @MainActor in ExerciseStore.shared.receivePhoneContext(plan, refresh: token) }
    }



    private var pendingFiles: [URL] = []
    private var retryInProgress = false
    private let autoSentKey = "AIS.AutoTransferred.v1"

    func retryAutomaticFiles() {
        Task { @MainActor in await self.retryAutomaticFilesNow() }
    }

    @MainActor
    func retryAutomaticFilesNow() async {
        #if !targetEnvironment(simulator)
        guard WCSession.isSupported(), !retryInProgress else { return }
        retryInProgress = true
        defer { retryInProgress = false }
        let files = await Task.detached(priority: .utility) { () -> [URL] in
            guard let dir = try? AutoWindowCSV.folder() else { return [] }
            return ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
                .filter { $0.pathExtension == "csv" }
        }.value
        guard !Task.isCancelled else { return }
        let sent = Set(UserDefaults.standard.stringArray(forKey: autoSentKey) ?? [])
        let outstanding = Set(WCSession.default.outstandingFileTransfers.map { $0.file.fileURL.lastPathComponent })
        var pending = Set(pendingFiles)
        for file in files where !sent.contains(file.lastPathComponent) && !outstanding.contains(file.lastPathComponent) {
            if pending.insert(file).inserted { pendingFiles.append(file) }
        }
        sendPendingFiles()
        #endif
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard message["aisRefresh"] as? Bool == true else { return }
        Task { @MainActor in
            await PassiveActivityMonitor.shared.backgroundRefresh(reschedule: false)
        }
    }

    private override init() {
        super.init()

        #if !targetEnvironment(simulator)
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
        #endif
    }

    func send(_ url: URL) {

        #if targetEnvironment(simulator)

        print("Simulation CSV: \(url.path)")

        #else

        guard WCSession.isSupported() else {
            return
        }

        if !pendingFiles.contains(url) {
            pendingFiles.append(url)
        }

        sendPendingFiles()

        #endif
    }

    private func sendPendingFiles() {

        let session = WCSession.default

        guard session.activationState == .activated,
              session.isCompanionAppInstalled
        else {
            return
        }

        let outstanding = Set(session.outstandingFileTransfers.map { $0.file.fileURL.lastPathComponent })
        let sent = Set(UserDefaults.standard.stringArray(forKey: autoSentKey) ?? [])
        for url in pendingFiles where !outstanding.contains(url.lastPathComponent) &&
            !(url.lastPathComponent.hasPrefix("auto-") && sent.contains(url.lastPathComponent)) {

            session.transferFile(
                url,
                metadata: nil
            )

            print("Transfer queued: \(url.lastPathComponent)")
        }

        pendingFiles.removeAll()
    }

    func session(
        _ session: WCSession,
        activationDidCompleteWith activationState:
            WCSessionActivationState,
        error: Error?
    ) {
        DispatchQueue.main.async {
            if error == nil {
                self.sendPendingFiles()
                ExerciseStore.shared.resume()
                self.retryAutomaticFiles()
            }
        }
    }

    func session(
        _ session: WCSession,
        didFinish fileTransfer: WCSessionFileTransfer,
        error: Error?
    ) {
        if let error = error {
            print("Transfer failed: \(error.localizedDescription)")
        } else {
            let name = fileTransfer.file.fileURL.lastPathComponent
            if name.hasPrefix("auto-") {
                DispatchQueue.main.async {
                    var sent = Set(UserDefaults.standard.stringArray(forKey: self.autoSentKey) ?? [])
                    sent.insert(name)
                    UserDefaults.standard.set(Array(sent), forKey: self.autoSentKey)
                }
            }
            print("Transfer completed")
        }
    }
}
 

struct ActivityPrediction {
    let label: String
    let score: Double?
}

final class LiveActivityInference {

    private var window: [[Double]] = []
    private var previousTime: Double?
    private var previousValues: [Double] = []
    private var nextGridTime = 0.0

    private let interval = 0.05
    private let windowSize = 100

    private lazy var model: MLModel? = {

        guard let url = Bundle.main.url(
            forResource: "ActivityClassifier",
            withExtension: "mlmodelc"
        ) else {
            print("ActivityClassifier not found")
            return nil
        }

        do {

            let configuration = MLModelConfiguration()
            configuration.computeUnits = .cpuOnly

            return try MLModel(
                contentsOf: url,
                configuration: configuration
            )

        } catch {

            print("Model loading failed: \(error)")
            return nil
        }
    }()

    func reset() {

        window.removeAll()
        previousTime = nil
        previousValues.removeAll()
        nextGridTime = 0
    }

    func ingest(
        timestamp: Double,
        values: [Double]
    ) -> ActivityPrediction? {

        guard timestamp.isFinite,
              values.count == 6,
              values.allSatisfy({ $0.isFinite })
        else {
            reset()
            return nil
        }

        guard let lastTime = previousTime,
              timestamp > lastTime,
              timestamp - lastTime <= 0.25
        else {

            reset()

            previousTime = timestamp
            previousValues = values
            nextGridTime = timestamp + interval

            window.append(values)

            return ActivityPrediction(
                label: "Collecting...",
                score: nil
            )
        }

        var prediction: ActivityPrediction?

        // Linear interpolation to 20 Hz

        while nextGridTime <= timestamp {

            let ratio =
                (nextGridTime - lastTime)
                / (timestamp - lastTime)

            let sample = zip(
                previousValues, values
            ).map { pair in

                pair.0 + ratio * (pair.1 - pair.0)
            }

            window.append(sample)

            if window.count == windowSize {

                prediction = classify(window)

                window.removeAll(
                    keepingCapacity: true
                )
            }

            nextGridTime += interval
        }

        previousTime = timestamp
        previousValues = values

        return prediction
    }

    private func classify(
        _ samples: [[Double]]
    ) -> ActivityPrediction {

        guard let model = model else {

            return ActivityPrediction(
                label: "Model unavailable",
                score: nil
            )
        }

        var features: [String: Any] = [:]

        let sensorNames = ["accel", "gyro"]
        let channelNames = ["x", "y", "z", "magnitude"]

        for sensorIndex in 0..<2 {

            let offset = sensorIndex * 3

            var channels: [[Double]] = []

            for axis in 0..<3 {

                channels.append(
                    samples.map { $0[offset + axis] }
                )
            }

            let magnitudes = samples.map { sample in

                let x = sample[offset]
                let y = sample[offset + 1]
                let z = sample[offset + 2]

                return sqrt(x*x + y*y + z*z)
            }

            channels.append(magnitudes)

            for channelIndex in 0..<4 {

                let data = channels[channelIndex]
                let count = Double(data.count)

                let mean = data.reduce(0, +) / count

                let variance = data.reduce(0.0) {
                    $0 + pow($1 - mean, 2)
                } / count

                let minimum = data.min() ?? 0
                let maximum = data.max() ?? 0

                let rms = sqrt(
                    data.reduce(0.0) {
                        $0 + $1 * $1
                    } / count
                )

                let prefix =
                    "\(sensorNames[sensorIndex])_"
                    + channelNames[channelIndex]

                features["\(prefix)_mean"] = mean
                features["\(prefix)_std"] = sqrt(variance)
                features["\(prefix)_min"] = minimum
                features["\(prefix)_max"] = maximum
                features["\(prefix)_rms"] = rms
                features["\(prefix)_range"] =
                    maximum - minimum
            }
        }

        do {

            let input = try MLDictionaryFeatureProvider(
                dictionary: features
            )

            let output = try model.prediction(from: input)

            guard let label = output
                .featureValue(for: "activity")?
                .stringValue,

                let scores = output
                .featureValue(for: "activityProbability")?
                .dictionaryValue

            else {

                return ActivityPrediction(
                    label: "Invalid prediction",
                    score: nil
                )
            }

            let total = scores.values.reduce(0.0) {
                $0 + $1.doubleValue
            }

            let rawScore =
                scores[AnyHashable(label)]?.doubleValue ?? 0

            let normalizedScore: Double? =
                total.isFinite && total > 0
                ? rawScore / total
                : nil

            return ActivityPrediction(
                label: label,
                score: normalizedScore
            )

        } catch {

            print("Prediction error: \(error)")

            return ActivityPrediction(
                label: "Prediction error",
                score: nil
            )
        }
    }
}

// MARK: - Opt-in passive accelerometer monitoring (watchOS)
// CMSensorRecorder owns sampling while the app is suspended. Collection is a
// finite OS request; refreshes are discretionary and not real-time.
// Compact activity and sleep CSVs contain only completed model windows; brace events are separate self-reports.
private nonisolated struct AutoBraceEvent: Codable, Sendable {
    let time: Double
    let setting: String
}
private nonisolated struct AutoCaptureRange: Codable, Sendable {
    let id: String
    let start: Double
    var end: Double
    var cursor: Double
    var braceEvents: [AutoBraceEvent]
    var nightPeriods: [AutoNightPeriod]? = nil
    var dayChunkSeconds: Int? = nil
    var referenceTests: [AutoReferenceTest]? = nil
    var nightAtCursor: AutoNightPeriod? {
        (nightPeriods ?? []).first { cursor >= $0.start && cursor < $0.end }
    }
    var nextChunkEnd: Double {
        var endOfChunk = min(cursor + Double(nightAtCursor == nil ? (dayChunkSeconds ?? 300) : 900), floor(end/5)*5)
        for night in nightPeriods ?? [] {
            for boundary in [night.start,night.end] where boundary > cursor {
                endOfChunk = min(endOfChunk, boundary)
            }
        }
        return endOfChunk
    }
}
private nonisolated struct AutoMonitorPreferences: Codable, Sendable {
    var enabled = false
    var ranges: [AutoCaptureRange] = []
    var wakeHour: Int? = 7
    var endHour: Int? = 21
    var nightTracking: Bool? = false
}
// Explicit, short, researcher-labelled intervals. They never replace model labels.
private nonisolated struct AutoReferenceTest: Codable, Sendable {
    let id: String
    let monitorID: String
    let start: Double
    var end: Double
    let label: String
    var expected: Int {
        let first: Double = (start / 5.0).rounded(.up)
        let last: Double = (end / 5.0).rounded(.down)
        let count: Int = Int(last - first)
        return max(0, count)
    }
}
private nonisolated enum AutoValidationCSV {
    static let referenceHeader = "validation_id,monitor_id,start_epoch_s,end_epoch_s,reference_activity,source"
    static let featureNames = ["x","y","z","magnitude"].flatMap { axis in
        ["mean","std","min","max","rms","range"].map { "accel_" + axis + "_" + $0 }
    }
    static let featureHeader = "validation_id,monitor_id,window_start_epoch_s,window_end_epoch_s,reference_activity,predicted_activity,model_score,source," + featureNames.joined(separator: ",")
    static let source = "WISDM_RF_ACCEL_V1"
    static func writeReference(_ test: AutoReferenceTest) throws -> URL {
        let url = try AutoWindowCSV.folder().appendingPathComponent("auto-validation-ref-" + test.id + ".csv")
        let line = [test.id, test.monitorID, String(Int64(ceil(test.start/5)*5)), String(Int64(floor(test.end/5)*5)), test.label, source].joined(separator: ",")
        try (referenceHeader + "\n" + line).write(to: url, atomically: true, encoding: .utf8)
        return url
    }
    static func writeFeatures(_ rows: [String], rangeID: String, chunkStart: Double) throws -> URL? {
        guard !rows.isEmpty else { return nil }
        let url = try AutoWindowCSV.folder().appendingPathComponent("auto-validation-features-" + rangeID + "-" + String(Int64(chunkStart)) + ".csv")
        if !FileManager.default.fileExists(atPath: url.path) {
            try ([featureHeader] + rows).joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        }
        return url
    }
}
private nonisolated struct AutoWindow: Sendable {
    let start: Double
    let end: Double
    let setting: String
    let label: String
    let score: Double
}
private nonisolated enum AutoWindowCSV {
    static let header = "session_id,window_start_epoch_s,window_end_epoch_s,brace_status,predicted_activity,model_score,source,monitor_id"
    static let source = "WISDM_RF_ACCEL_V1"
    static func folder() throws -> URL {
        let result = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AutomaticActivity", isDirectory: true)
        try FileManager.default.createDirectory(at: result, withIntermediateDirectories: true)
        return result
    }
    static func write(_ windows: [AutoWindow], rangeID: String, chunkStart: Double) throws -> URL? {
        guard !windows.isEmpty else { return nil }
        let id = "auto-" + rangeID + "-" + String(Int64(chunkStart))
        let url = try folder().appendingPathComponent(id + ".csv")
        // A checkpoint can be interrupted between disk save and cursor update.
        // Reuse its immutable file (same deterministic ID) instead of overwriting.
        if FileManager.default.fileExists(atPath: url.path) { return url }
        let rows = windows.map { w in
            [id, String(Int64(w.start)), String(Int64(w.end)), w.setting, w.label,
             String(w.score), source, rangeID].joined(separator: ",")
        }
        try ([header] + rows).joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}

private nonisolated enum AutoBatchProcessor {
    struct Point: Sendable {
        let time: Double
        let x: Double
        let y: Double
        let z: Double
    }
    struct Batch: Sendable {
        let windows: [AutoWindow]
        let sampled: Int
        let possible: Int
        let validationRows: [String]
    }
    static func model() throws -> MLModel {
        guard let url = Bundle.main.url(forResource: "ActivityClassifierAccel", withExtension: "mlmodelc") else {
            throw NSError(domain: "AIS.Auto", code: 1, userInfo: [NSLocalizedDescriptionKey: "Background activity model missing from watch app"])
        }
        let config = MLModelConfiguration()
        config.computeUnits = .cpuOnly
        return try MLModel(contentsOf: url, configuration: config)
    }
    static func readPoints(_ range: AutoCaptureRange, start: Double, end: Double) throws -> [Point] {
        try Task.checkCancellation()
        let recorder = CMSensorRecorder()
        // Query slightly outside the chunk so interpolation can bracket the
        // first grid point, but never read outside the user's authorized range.
        let queryStart = Date(timeIntervalSince1970: max(range.start, start - 0.25))
        let queryEnd = Date(timeIntervalSince1970: min(range.end, end + 0.25))
        guard let list = recorder.accelerometerData(from: queryStart, to: queryEnd) else {
            throw NSError(domain: "AIS.Auto", code: 2, userInfo: [NSLocalizedDescriptionKey: "Watch data not available yet. Reopen to retry."])
        }
        var points: [Point] = []
        var iterator = NSFastEnumerationIterator(list)
        while let object = iterator.next() {
            if Task.isCancelled { throw CancellationError() }
            guard let sample = object as? CMRecordedAccelerometerData else { continue }
            let value = sample.acceleration
            let t = sample.startDate.timeIntervalSince1970
            guard [t, value.x, value.y, value.z].allSatisfy({ $0.isFinite }) else { continue }
            points.append(Point(time: t, x: value.x, y: value.y, z: value.z))
        }
        points.sort { $0.time < $1.time }
        var unique: [Point] = []
        for p in points where unique.last.map({ $0.time < p.time }) ?? true {
            unique.append(p)
        }
        return unique
    }
    static func analyze(_ range: AutoCaptureRange, start: Double, end: Double, model: MLModel) throws -> Batch {
        try Task.checkCancellation()
        let unique = try readPoints(range, start: start, end: end)
        var windows: [AutoWindow] = []
        var validationRows: [String] = []
        var cursor = 0
        var t = start
        var possible = 0
        while t + 5 <= end + 0.000001 {
            try Task.checkCancellation()
            possible += 1
            var xyz: [[Double]] = []
            // 100 samples at 20 Hz. No extrapolation or invented missing samples.
            for k in 0..<100 {
                let target = t + Double(k) * 0.05
                while cursor + 1 < unique.count && unique[cursor+1].time <= target { cursor += 1 }
                guard cursor + 1 < unique.count else { break }
                let a = unique[cursor], b = unique[cursor+1]
                let gap = b.time - a.time
                guard a.time <= target, b.time >= target, gap > 0, gap <= 0.25 else { break }
                let f = (target-a.time)/gap
                xyz.append([a.x + (b.x-a.x)*f, a.y + (b.y-a.y)*f, a.z + (b.z-a.z)*f])
            }
            if xyz.count == 100 {
                let features = featureVector(xyz)
                let prediction = try classify(features, model: model)
                // Save the exact inputs used by the deployed model, only inside an explicit reference test.
                if let test = range.referenceTests?.first(where: { $0.start <= t && t+5 <= $0.end }) {
                    let values = AutoValidationCSV.featureNames.compactMap { features[$0] }
                    guard values.count == 24, values.allSatisfy({ $0.isFinite }) else {
                        throw NSError(domain: "AIS.Auto", code: 5, userInfo: [NSLocalizedDescriptionKey: "Validation feature mismatch"])
                    }
                    let row = [test.id,range.id,String(Int64(t)),String(Int64(t+5)),test.label,
                               prediction.0,String(prediction.1),AutoValidationCSV.source] + values.map { String($0) }
                    validationRows.append(row.joined(separator: ","))
                }
                // Changes during a window are ambiguous; do not assign it to either state.
                var setting = range.braceEvents.last(where: { $0.time <= t })?.setting ?? "Not specified"
                if range.braceEvents.contains(where: { $0.time > t && $0.time < t+5 }) {
                    setting = "Transition"
                }
                windows.append(AutoWindow(start: t, end: t+5, setting: setting,
                                          label: prediction.0, score: prediction.1))
            }
            t += 5
        }
        return Batch(windows: windows, sampled: unique.count, possible: possible, validationRows: validationRows)
    }

    private static func featureVector(_ xyz: [[Double]]) -> [String: Double] {
        var features: [String: Double] = [:]
        let channels = (0..<3).map { axis in xyz.map { $0[axis] } } +
            [xyz.map { sqrt($0[0]*$0[0] + $0[1]*$0[1] + $0[2]*$0[2]) }]
        let names = ["x", "y", "z", "magnitude"]
        for (i, v) in channels.enumerated() {
            let n = Double(v.count)
            let mean = v.reduce(0, +)/n
            let sd = sqrt(v.reduce(0.0) { $0 + pow($1-mean, 2) }/n)
            let low = v.min()!, high = v.max()!
            let rms = sqrt(v.reduce(0.0) { $0 + $1*$1 }/n)
            let prefix = "accel_" + names[i] + "_"
            for (key,val) in [("mean",mean),("std",sd),("min",low),("max",high),("rms",rms),("range",high-low)] {
                features[prefix+key] = val
            }
        }
        return features
    }

    private static func classify(_ features: [String: Double], model: MLModel) throws -> (String, Double) {
        let result = try model.prediction(from: MLDictionaryFeatureProvider(dictionary: features.mapValues { NSNumber(value: $0) }))
        let allowed = ["Walking","Jogging","Stairs","Sitting","Standing","Other"]
        guard let label = result.featureValue(for: "activity")?.stringValue, allowed.contains(label),
              let scores = result.featureValue(for: "activityProbability")?.dictionaryValue else {
            throw NSError(domain: "AIS.Auto", code: 3, userInfo: [NSLocalizedDescriptionKey: "Unexpected background model outputs"])
        }
        let total = scores.values.reduce(0.0) { $0 + $1.doubleValue }
        guard let raw = scores[AnyHashable(label)]?.doubleValue,
              total.isFinite, total > 0, raw.isFinite, raw >= 0, raw <= total else {
            throw NSError(domain: "AIS.Auto", code: 4, userInfo: [NSLocalizedDescriptionKey: "Invalid model score"])
        }
        return (label, raw/total)
    }
}

// One serialized worker caches the unchanged Core ML model between batches.
// No MLModel is shared across actors or sent back to the UI.
private actor AutoActivityWorker {
    static let shared = AutoActivityWorker()
    private var cachedModel: MLModel?
    func analyze(_ range: AutoCaptureRange, start: Double, end: Double) throws -> AutoBatchProcessor.Batch {
        try Task.checkCancellation()
        let model: MLModel
        if let cachedModel { model = cachedModel }
        else {
            model = try AutoBatchProcessor.model()
            cachedModel = model
        }
        return try AutoBatchProcessor.analyze(range, start: start, end: end, model: model)
    }
}

// MARK: - Opt-in scheduled night estimates (30-second independent epochs)
private nonisolated struct AutoNightPeriod: Codable, Sendable, Equatable {
    let start: Double
    let end: Double

    static func schedule(around date: Date, wake: Int, bed: Int) -> [AutoNightPeriod] {
        guard bed - wake < 24 else { return [] }
        let cal = Calendar.current
        let today = cal.startOfDay(for: date)
        return (-1...2).compactMap { offset -> AutoNightPeriod? in
            guard let day = cal.date(byAdding: .day, value: offset, to: today),
                  let next = cal.date(byAdding: .day, value: 1, to: day),
                  let start = bed == 24 ? next : cal.date(bySettingHour: bed, minute: 0, second: 0, of: day),
                  let end = cal.date(bySettingHour: wake, minute: 0, second: 0, of: next),
                  end > start else { return nil }
            return AutoNightPeriod(start: start.timeIntervalSince1970, end: end.timeIntervalSince1970)
        }
    }
}

// Status events are self-reports, independent of motion classification.
private nonisolated enum AutoBraceCSV {
    static let header = "event_id,monitor_id,event_epoch_s,brace_status,authorized_until_epoch_s,source"
    static func write(range: AutoCaptureRange, at time: Double, setting: String) throws -> URL {
        let id = UUID().uuidString
        let url = try AutoWindowCSV.folder().appendingPathComponent("auto-brace-" + id + ".csv")
        let row = [id, range.id, String(time), setting, String(range.end), "BRACE_SELF_REPORT_V1"].joined(separator: ",")
        try (header + "\n" + row).write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}

private nonisolated struct AutoSleepWindow: Sendable {
    let start: Double
    let period: AutoNightPeriod
    let brace: String
    let state: String
}

private nonisolated enum AutoSleepCSV {
    static let header = "session_id,epoch_start_epoch_s,epoch_end_epoch_s,night_start_epoch_s,night_end_epoch_s,brace_status,predicted_sleep,source"
    static let source = "SLEEP_ACCEL_RF_V1"
    static func write(_ windows: [AutoSleepWindow], rangeID: String, chunkStart: Double) throws -> URL? {
        guard !windows.isEmpty else { return nil }
        let id = "auto-night-" + rangeID + "-" + String(Int64(chunkStart))
        let url = try AutoWindowCSV.folder().appendingPathComponent(id + ".csv")
        if FileManager.default.fileExists(atPath: url.path) { return url }
        let rows = windows.map { w in
            [id, String(Int64(w.start)), String(Int64(w.start+30)),
             String(Int64(w.period.start)), String(Int64(w.period.end)),
             w.brace, w.state, source].joined(separator: ",")
        }
        try ([header] + rows).joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}

// Exact feature definitions of the existing iPhone SleepClassifier (36 inputs).
private nonisolated enum AutoSleepEngine {
    typealias Point = SIMD4<Double>
    static func describe(_ values: [Double], _ prefix: String, into output: inout [String: Double]) {
        let n = Double(values.count)
        let mean = values.reduce(0, +) / n
        var minimum = values[0], maximum = values[0]
        var variance = 0.0, squares = 0.0
        for x in values {
            minimum = min(minimum, x)
            maximum = max(maximum, x)
            variance += (x - mean) * (x - mean)
            squares += x * x
        }
        output[prefix + "_mean"] = mean
        output[prefix + "_std"] = sqrt(variance / n)
        output[prefix + "_min"] = minimum
        output[prefix + "_max"] = maximum
        output[prefix + "_rms"] = sqrt(squares / n)
        output[prefix + "_range"] = maximum - minimum
    }

    static func features(_ samples: [Point], start: Double, cursor: inout Int) -> [String: Double]? {
        var x = [Double](), y = [Double](), z = [Double]()
        var magnitude = [Double](), deviation = [Double](), delta = [Double]()
        var previousIndex: Int?
        for k in 0..<600 {
            let t = start + Double(k) / 20.0
            while cursor + 1 < samples.count && samples[cursor + 1][0] <= t {
                cursor += 1
            }
            let left = samples[cursor]
            guard left[0] <= t else { return nil }
            if let last = previousIndex, cursor > last {
                for j in (last + 1)...cursor {
                    if samples[j][0] - samples[j - 1][0] > 0.5 { return nil }
                }
            }
            previousIndex = cursor
            var point = left
            if t > left[0] {
                guard cursor + 1 < samples.count else { return nil }
                let right = samples[cursor + 1]
                let gap = right[0] - left[0]
                guard gap > 0, gap <= 0.5 else { return nil }
                let weight = (t - left[0]) / gap
                for axis in 1...3 {
                    point[axis] += weight * (right[axis] - left[axis])
                }
            }
            let a = point[1], b = point[2], c = point[3]
            if k > 0 {
                let dx = a - x[k - 1], dy = b - y[k - 1], dz = c - z[k - 1]
                delta.append(sqrt(dx * dx + dy * dy + dz * dz))
            }
            x.append(a)
            y.append(b)
            z.append(c)
            let length = sqrt(a * a + b * b + c * c)
            magnitude.append(length)
            deviation.append(abs(length - 1.0))
        }
        var output: [String: Double] = [:]
        describe(x, "ax", into: &output)
        describe(y, "ay", into: &output)
        describe(z, "az", into: &output)
        describe(magnitude, "magnitude", into: &output)
        describe(deviation, "deviation", into: &output)
        describe(delta, "delta", into: &output)
        return output
    }

    static func analyze(_ range: AutoCaptureRange, start: Double, end: Double, period: AutoNightPeriod) throws -> (windows: [AutoSleepWindow], sampled: Int, possible: Int) {
        let aligned = ceil(max(start, period.start)/30)*30
        let possible = max(0, Int(floor((min(end, period.end)-aligned)/30)))
        guard possible > 0 else { return ([], 0, 0) }
        guard let url = Bundle.main.url(forResource: "SleepClassifier", withExtension: "mlmodelc") else {
            throw NSError(domain: "AIS.Sleep", code: 1, userInfo: [NSLocalizedDescriptionKey: "Sleep model missing from watch app"])
        }
        let config = MLModelConfiguration()
        config.computeUnits = .cpuOnly
        let model = try MLModel(contentsOf: url, configuration: config)
        let names = Set(model.modelDescription.inputDescriptionsByName.keys)
        let raw = try AutoBatchProcessor.readPoints(range, start: start, end: end)
        let samples = raw.map { Point($0.time, $0.x, $0.y, $0.z) }
        guard !samples.isEmpty else { return ([], 0, possible) }
        var cursor = 0
        var windows: [AutoSleepWindow] = []
        for i in 0..<possible {
            try Task.checkCancellation()
            let t = aligned + Double(i)*30
            guard let f = features(samples, start: t, cursor: &cursor) else { continue }
            guard f.count == 36, Set(f.keys) == names, f.values.allSatisfy({ $0.isFinite }) else {
                throw NSError(domain: "AIS.Sleep", code: 2, userInfo: [NSLocalizedDescriptionKey: "Sleep model inputs do not match"])
            }
            let input = try MLDictionaryFeatureProvider(dictionary: f.mapValues { NSNumber(value: $0) })
            let output = try model.prediction(from: input)
            guard let state = output.featureValue(for: "sleepState")?.stringValue,
                  ["Sleep", "Wake"].contains(state) else {
                throw NSError(domain: "AIS.Sleep", code: 3, userInfo: [NSLocalizedDescriptionKey: "Unexpected sleep model output"])
            }
            var brace = range.braceEvents.last(where: { $0.time <= t })?.setting ?? "Not specified"
            if range.braceEvents.contains(where: { $0.time > t && $0.time < t+30 }) { brace = "Transition" }
            windows.append(AutoSleepWindow(start: t, period: period, brace: brace, state: state))
        }
        return (windows, samples.count, possible)
    }
}

private nonisolated struct WatchNightTotals: Sendable {
    let start: Double
    let end: Double
    let analyzed: Double
    let sleep: Double
    static func latest(in directory: URL) -> WatchNightTotals? {
        guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return nil }
        var records: [Double: (start: Double, end: Double, sleep: Bool)] = [:]
        var conflicts = Set<Double>()
        let now = Date().timeIntervalSince1970
        for file in files where file.lastPathComponent.hasPrefix("auto-night-") && file.pathExtension == "csv" {
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
            let lines = text.split(whereSeparator: \.isNewline)
            guard lines.first.map(String.init) == AutoSleepCSV.header else { continue }
            for line in lines.dropFirst() {
                let f = line.split(separator: ",", omittingEmptySubsequences: false)
                guard f.count == 8, f[7] == AutoSleepCSV.source,
                      let a = Double(f[1]), let b = Double(f[2]),
                      let s = Double(f[3]), let e = Double(f[4]),
                      [a,b,s,e].allSatisfy({ $0.isFinite }),
                      b-a == 30, a.truncatingRemainder(dividingBy: 30) == 0, a >= s, b <= e, e <= now, e-s > 0,
                      e-s <= 25*3600, ["Sleep","Wake"].contains(String(f[6])) else { continue }
                let next = (start: s, end: e, sleep: f[6] == "Sleep")
                if let previous = records[a], previous != next { conflicts.insert(a) }
                else { records[a] = next }
            }
        }
        let valid = records.filter { !conflicts.contains($0.key) }.map { $0.value }
        guard let last = valid.max(by: { $0.end < $1.end }) else { return nil }
        let selected = valid.filter { $0.start == last.start && $0.end == last.end }
        return WatchNightTotals(start: last.start, end: last.end, analyzed: Double(selected.count)*30,
                                sleep: Double(selected.filter { $0.sleep }.count)*30)
    }
}

private nonisolated struct WatchSummarySnapshot: Sendable {
    var analyzed = 0.0
    var sitting = 0.0
    var moving = 0.0
    var standing = 0.0
    var other = 0.0
    var lastActivity: String?
    var lastAnalyzed: Date?
    var braceSitting = 0.0
    var braceMoving = 0.0
    var braceAnalyzed = 0.0
    var latestNight: WatchNightTotals?

    static func read() -> WatchSummarySnapshot {
        var result = WatchSummarySnapshot()
        guard let folder = try? AutoWindowCSV.folder(),
              let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return result }
        result.latestNight = WatchNightTotals.latest(in: folder)
        let day = Calendar.current.startOfDay(for: Date()).timeIntervalSince1970
        var seen = Set<Int64>()
        for url in files where url.pathExtension == "csv" {
            let name = url.deletingPathExtension().lastPathComponent
            guard name.hasPrefix("auto-"), !name.hasPrefix("auto-night-"),
                  !name.hasPrefix("auto-brace-"), !name.hasPrefix("auto-validation-") else { continue }
            if let part = name.split(separator: "-").last, let chunk = Double(part), chunk < day-300 { continue }
            guard let contents = try? String(contentsOf: url, encoding: .utf8) else { continue }
            let lines = contents.split(whereSeparator: \.isNewline)
            guard lines.first.map(String.init) == AutoWindowCSV.header else { continue }
            for line in lines.dropFirst() {
                let f = line.split(separator: ",", omittingEmptySubsequences: false)
                guard f.count == 8, let a = Double(f[1]), let b = Double(f[2]),
                      b > day, b-a == 5, seen.insert(Int64(a)).inserted else { continue }
                let count = b-max(a,day)
                result.analyzed += count
                if f[4] == "Sitting" { result.sitting += count }
                if ["Walking","Jogging","Stairs"].contains(String(f[4])) { result.moving += count }
                if f[4] == "Standing" { result.standing += count }
                if f[4] == "Other" { result.other += count }
                if f[3] == "Wearing" {
                    result.braceAnalyzed += count
                    if f[4] == "Sitting" { result.braceSitting += count }
                    if ["Walking","Jogging","Stairs"].contains(String(f[4])) { result.braceMoving += count }
                }
                let d = Date(timeIntervalSince1970: b)
                if result.lastAnalyzed.map({ $0 < d }) ?? true {
                    result.lastAnalyzed = d
                    result.lastActivity = String(f[4])
                }
            }
        }
        return result
    }
}

@MainActor
private final class PassiveActivityMonitor: ObservableObject {
    static let shared = PassiveActivityMonitor()
    static let refreshID = "AIS.AutoRefresh.v2"
    @Published private(set) var backgroundStatus = "Not scheduled"
    @Published private(set) var lastBackgroundRun: Date? = UserDefaults.standard.object(forKey: "AIS.LastBackgroundRun.v2") as? Date
    @Published private(set) var referenceDraft: AutoReferenceTest?
    @Published private(set) var referenceMessage = ""
    @Published private(set) var enabled = false
    @Published private(set) var scheduleEnd: Date?
    @Published private(set) var status = "Monitoring off"
    @Published private(set) var brace = "Not specified"
    @Published private(set) var loadingSummary = true
    @Published private(set) var analyzed = 0.0
    @Published private(set) var sitting = 0.0
    @Published private(set) var moving = 0.0
    @Published private(set) var standing = 0.0
    @Published private(set) var other = 0.0
    @Published private(set) var lastActivity: String?
    @Published private(set) var lastAnalyzed: Date?
    @Published private(set) var busy = false
    @Published private(set) var lastBatchSamples = 0
    @Published private(set) var lastBatchWindows = 0
    @Published private(set) var lastBatchPossible = 0
    @Published private(set) var wakeHour = 7
    @Published private(set) var endHour = 21
    @Published private(set) var nightTracking = false
    @Published private(set) var latestNight: WatchNightTotals? = nil
    @Published private(set) var braceSitting = 0.0
    @Published private(set) var braceMoving = 0.0
    @Published private(set) var braceAnalyzed = 0.0
    var sleepModelAvailable: Bool {
        Bundle.main.url(forResource: "SleepClassifier", withExtension: "mlmodelc") != nil
    }
    var hasNightHours: Bool { endHour - wakeHour < 24 }
    // This is the configured schedule, not an inference that someone is asleep.
    var isPlannedNightNow: Bool {
        guard enabled, nightTracking else { return false }
        let now = Date().timeIntervalSince1970
        guard let active = saved.ranges.last(where: { $0.end > now }) else { return false }
        return (active.nightPeriods ?? []).contains { now >= $0.start && now < $0.end }
    }
    func setNightTracking(_ enabled: Bool) {
        guard !self.enabled, !busy, !enabled || (sleepModelAvailable && hasNightHours) else { return }
        saved.nightTracking = enabled
        nightTracking = enabled
        persist()
    }
    private var saved = AutoMonitorPreferences()
    private let storageKey = "AIS.PassiveMonitor.v1"
    private var summaryTask: Task<Void, Never>?
    private var summaryNeedsRefresh = false
    private var serviceTask: Task<Void, Never>?
    private var generation = UUID()
    private var foreground = false
    private var backgroundAccess = false
    private var refreshRequestedAt: Date?
    private var failedQueryStart: Double?
    private var failedAttempts = 0
    private let maxRequest = 12.0 * 3600
    private let delay = 4.0 * 60
    var available: Bool {
        #if targetEnvironment(simulator)
        return false
        #else
        return CMSensorRecorder.isAccelerometerRecordingAvailable()
        #endif
    }
    var modelAvailable: Bool {
        Bundle.main.url(forResource: "ActivityClassifierAccel", withExtension: "mlmodelc") != nil
    }
    init() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(AutoMonitorPreferences.self, from: data) {
            saved = decoded
        }
        enabled = saved.enabled
        wakeHour = saved.wakeHour ?? 7
        endHour = saved.endHour ?? 21
        nightTracking = saved.nightTracking ?? false
        updateSchedule()
        if enabled { status = "Waiting for saved motion" }
    }
    private func scheduleBackgroundRefresh(force: Bool = false) {
        #if !targetEnvironment(simulator)
        guard saved.enabled else { return }
        if !force, let date = refreshRequestedAt, date > Date() { return }
        let now = Date()
        let epoch = now.timeIntervalSince1970
        let pending = saved.ranges.contains { $0.end > epoch-3*86400 && $0.cursor+5 <= $0.end }
        var preferred = now.addingTimeInterval(15*60)
        // Outside recording hours with no backlog, allow the watch to sleep
        // until the next planned wake instead of refreshing every 15 minutes.
        if !nightTracking, !pending, remainingAwakeTime(at: now) == 0,
           let wake = Calendar.current.nextDate(after: now, matching: DateComponents(hour: wakeHour, minute: 0),
                                                matchingPolicy: .nextTime) {
            preferred = max(preferred, wake)
        }
        refreshRequestedAt = preferred
        WKApplication.shared().scheduleBackgroundRefresh(withPreferredDate: preferred,
            userInfo: Self.refreshID as NSString) { [weak self] error in
            let message = error?.localizedDescription
            Task { @MainActor in
                guard let self, self.enabled else { return }
                if let message {
                    self.refreshRequestedAt = nil
                    self.backgroundStatus = "Refresh not scheduled: " + message
                } else {
                    self.backgroundStatus = "Automatic refresh requested"
                }
            }
        }
        #endif
    }
    // The system grants a short, discretionary execution window. Await the
    // bounded checkpoint loop and respect cancellation; no exact interval is promised.
    func backgroundRefresh(reschedule: Bool = true) async {
        guard saved.enabled, !Task.isCancelled else { return }
        if reschedule {
            lastBackgroundRun = Date()
            UserDefaults.standard.set(lastBackgroundRun, forKey: "AIS.LastBackgroundRun.v2")
            scheduleBackgroundRefresh(force: true)
        }
        guard !backgroundAccess else { return }
        backgroundAccess = true
        defer { backgroundAccess = false }
        _ = WatchFileSync.shared
        await WatchFileSync.shared.retryAutomaticFilesNow()
        guard !Task.isCancelled, serviceTask == nil else { return }
        // Process as many complete chunks as the available execution window
        // permits (bounded to avoid unbounded catch-up on a background wake).
        service(maxBatches: 12)
        if let job = serviceTask {
            await withTaskCancellationHandler(operation: { await job.value },
                                              onCancel: { job.cancel() })
        }
    }

    var canStartReference: Bool {
        let now = Date().timeIntervalSince1970
        return enabled && !isPlannedNightNow && saved.ranges.contains { $0.end > now + 180 }
    }
    func startReference(_ label: String) {
        guard ["Sitting","Standing","Walking"].contains(label), referenceDraft == nil, canStartReference,
              let range = saved.ranges.last(where: { $0.end > Date().timeIntervalSince1970 + 180 }) else {
            referenceMessage = "Start daytime monitoring first."
            return
        }
        let now = Date().timeIntervalSince1970
        // Do not label a planned night or a very near schedule transition as daytime.
        guard !(range.nightPeriods ?? []).contains(where: { $0.start < now+180 && $0.end > now }) else {
            referenceMessage = "Choose a daytime test period."
            return
        }
        referenceDraft = AutoReferenceTest(id: UUID().uuidString, monitorID: range.id, start: now, end: now, label: label)
        referenceMessage = ""
    }
    func cancelReference() {
        referenceDraft = nil
        referenceMessage = "Test discarded."
    }
    func finishReference() {
        guard let draft = referenceDraft else { return }
        let now = Date().timeIntervalSince1970
        let seconds = now-draft.start
        guard seconds >= 60 else { referenceMessage = "Keep the activity for at least 1 minute."; return }
        guard seconds <= 180, let i = saved.ranges.firstIndex(where: { $0.id == draft.monitorID && $0.end >= now }),
              saved.ranges[i].cursor <= ceil(draft.start/5)*5 else {
            cancelReference()
            referenceMessage = "Test expired or already processed. Start a new one."
            return
        }
        // Avoid contaminating the labelled features with taps on the watch at start/end.
        let test = AutoReferenceTest(id: draft.id, monitorID: draft.monitorID,
                                     start: draft.start+5, end: now-5, label: draft.label)
        do {
            let url = try AutoValidationCSV.writeReference(test)
            saved.ranges[i].referenceTests = (saved.ranges[i].referenceTests ?? []) + [test]
            persist()
            referenceDraft = nil
            referenceMessage = "Test saved. " + String(test.expected) + " possible windows. Results appear on iPhone after analysis."
            WatchFileSync.shared.send(url)
        } catch { referenceMessage = "Unable to save test. Try again." }
    }
    private func persist() {
        if let data = try? JSONEncoder().encode(saved) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
        enabled = saved.enabled
        updateSchedule()
    }
    private func updateSchedule() {
        let now = Date().timeIntervalSince1970
        if let active = saved.ranges.last(where: { $0.end > now }) {
            scheduleEnd = Date(timeIntervalSince1970: active.end)
            brace = active.braceEvents.last?.setting ?? "Not specified"
        } else {
            scheduleEnd = nil
            if enabled { brace = "Not specified" }
        }
    }
    func setBrace(_ value: String) {
        guard ["Wearing","Not Wearing","Not specified"].contains(value) else { return }
        let now = Date().timeIntervalSince1970
        guard value != brace else { return }
        if let i = saved.ranges.lastIndex(where: { $0.end > now }) {
            brace = value
            saved.ranges[i].braceEvents.append(AutoBraceEvent(time: now, setting: value))
            persist()
            do {
                WatchFileSync.shared.send(try AutoBraceCSV.write(range: saved.ranges[i], at: now, setting: value))
            } catch {
                status = "Brace state saved locally; diary sync unavailable"
            }
        }
    }
    func setHours(start: Int, end: Int) {
        guard !enabled, (0...23).contains(start), (1...24).contains(end), start < end else { return }
        wakeHour = start
        endHour = end
        saved.wakeHour = start
        saved.endHour = end
        if !hasNightHours {
            nightTracking = false
            saved.nightTracking = false
        }
        persist()
    }
    private func remainingAwakeTime(at date: Date) -> Double {
        let cal = Calendar.current
        let day = cal.startOfDay(for: date)
        guard let start = cal.date(bySettingHour: wakeHour, minute: 0, second: 0, of: day) else { return 0 }
        let end = endHour == 24 ? cal.date(byAdding: .day, value: 1, to: day) :
            cal.date(bySettingHour: endHour, minute: 0, second: 0, of: day)
        guard let end, date >= start, date < end else { return 0 }
        return end.timeIntervalSince(date)
    }
    func enableMonitoring() {
        guard available, modelAvailable else {
            status = available ? "Add the 3-axis model to the watch app." : "Requires a supported physical Apple Watch."
            return
        }
        guard !nightTracking || sleepModelAvailable else {
            status = "Install SleepClassifier or turn night tracking off."
            return
        }
        let permission = CMSensorRecorder.authorizationStatus()
        guard permission != .denied, permission != .restricted else {
            status = "Motion permission unavailable. Check watch privacy settings."
            return
        }
        saved.enabled = true
        persist()
        scheduleBackgroundRefresh(force: true)
        service()
    }
    // The API cannot cancel a previously issued OS sensor request immediately.
    // Stop analysis, discard unprocessed ranges, and never renew while disabled.
    func disableMonitoring() {
        generation = UUID()
        serviceTask?.cancel()
        // Keep the outstanding task reference until its defer finishes.
        let now = Date().timeIntervalSince1970
        if let active = saved.ranges.last(where: { $0.end > now }),
           active.braceEvents.last?.setting == "Wearing",
           let url = try? AutoBraceCSV.write(range: active, at: now, setting: "Not specified") {
            WatchFileSync.shared.send(url)
        }
        saved.enabled = false
        saved.ranges = []
        referenceDraft = nil
        refreshRequestedAt = nil
        backgroundStatus = "Off"
        persist()
        status = "Monitoring off · unprocessed data discarded"
    }
    func scene(active: Bool) {
        guard foreground != active else { return }
        foreground = active
        if active {
            scheduleBackgroundRefresh()
            // Let the dashboard render before requesting transfers or ML work.
            Task { [weak self] in
                await Task.yield()
                guard let self, self.foreground else { return }
                self.updateToday()
                WatchFileSync.shared.retryAutomaticFiles()
                self.service()
            }
        }
    }
    func refreshAndSync() {
        updateToday()
        WatchFileSync.shared.retryAutomaticFiles()
        service()
    }
    func service(maxBatches: Int? = nil) {
        guard (foreground || backgroundAccess), saved.enabled, serviceTask == nil, available, modelAvailable else { return }
        let permission = CMSensorRecorder.authorizationStatus()
        if permission == .denied || permission == .restricted {
            disableMonitoring()
            status = "Motion access denied. Enable permissions first."
            return
        }
        if !foreground && permission != .authorized { return }
        let now = Date().timeIntervalSince1970
        // Sensor retention is limited; never silently count expired data as sitting.
        saved.ranges.removeAll { $0.end < now - 3*86400 }
        for i in saved.ranges.indices {
            saved.ranges[i].cursor = max(saved.ranges[i].cursor, ceil((now-3*86400)/5)*5)
        }
        saved.ranges.removeAll { $0.cursor+5 > $0.end && $0.end < now }
        let nightAllowed = nightTracking && sleepModelAvailable && hasNightHours
        let remaining = remainingAwakeTime(at: Date(timeIntervalSince1970: now))
        let requestDuration = nightAllowed ? maxRequest : min(maxRequest, remaining)
        // When reopened near bedtime, extend an existing authorized request
        // to the scheduled wake time if it can fit inside the next 12 hours.
        // Keep the original range and cursor: no duplicate epoch accounting.
        if nightAllowed, let i = saved.ranges.lastIndex(where: { $0.end > now }),
           let night = saved.ranges[i].nightPeriods?.first(where: {
               $0.end > now && $0.start <= now + 7200 && $0.end-now <= maxRequest
           }), night.end > saved.ranges[i].end + 5 {
            CMSensorRecorder().recordAccelerometer(forDuration: night.end-now)
            saved.ranges[i].end = night.end
        }
        if !saved.ranges.contains(where: { $0.end > now }), requestDuration >= 10 {
            // Only while the app runs within the user's configured awake hours.
            // New request has unknown brace status until user reconfirms it.
            let start = now
            let end = start + requestDuration
            let cursor = nightAllowed ? ceil(start/30)*30 : ceil(start/5)*5
            let statusAtStart = "Not specified"
            saved.ranges.append(AutoCaptureRange(id: UUID().uuidString, start: start, end: end,
                                                 cursor: cursor, braceEvents: [
                                                    AutoBraceEvent(time: start, setting: statusAtStart)],
                                                 nightPeriods: nightAllowed
                                                    ? AutoNightPeriod.schedule(around: Date(timeIntervalSince1970: now),
                                                                               wake: wakeHour, bed: endHour)
                                                    : nil, dayChunkSeconds: 120))
            CMSensorRecorder().recordAccelerometer(forDuration: requestDuration)
        }
        persist()
        let token = generation
        busy = true
        serviceTask = Task { [weak self] in
            guard let self else { return }
            defer {
                self.busy = false
                self.serviceTask = nil
                if self.foreground { self.updateToday() }
                self.updateSchedule()
                if self.enabled && self.status == "Analyzing saved motion…" {
                    self.status = "Waiting for the next update"
                }
            }
            var processed = 0
            while (self.foreground || self.backgroundAccess), self.saved.enabled, token == self.generation, !Task.isCancelled {
                if let maxBatches, processed >= maxBatches { break }
                let cutoff = floor((Date().timeIntervalSince1970 - self.delay)/5)*5
                guard let range = self.saved.ranges.first(where: {
                    let chunkEnd = $0.nextChunkEnd
                    return chunkEnd > $0.cursor && chunkEnd <= cutoff
                }) else {
                    self.status = self.scheduleEnd == nil
                        ? "Waiting for your next monitoring period"
                        : "Waiting for saved motion · analysis is delayed"
                    break
                }
                let end = range.nextChunkEnd
                let start = range.cursor
                // A small file per chunk, even when many hours accumulated.
                self.status = "Analyzing saved motion…"
                do {
                    let night = range.nightAtCursor
                    if let night {
                        let worker = Task.detached(priority: .utility) {
                            try AutoSleepEngine.analyze(range, start: start, end: end, period: night)
                        }
                        let batch = try await withTaskCancellationHandler(operation: {
                            try await worker.value
                        }, onCancel: { worker.cancel() })
                        guard token == self.generation, self.saved.enabled, !Task.isCancelled else { break }
                        self.lastBatchSamples = batch.sampled
                        self.lastBatchWindows = batch.windows.count
                        self.lastBatchPossible = batch.possible
                        guard !batch.windows.isEmpty else {
                            throw NSError(domain: "AIS.Auto", code: 2, userInfo: [NSLocalizedDescriptionKey:
                                "No valid sleep windows yet. Reopen to retry."])
                        }
                        if let url = try AutoSleepCSV.write(batch.windows, rangeID: range.id, chunkStart: start) {
                            WatchFileSync.shared.send(url)
                        }
                        #if DEBUG
                        print("NIGHT_BATCH: valid epochs \(batch.windows.count)/\(batch.possible)")
                        #endif
                        self.status = batch.windows.isEmpty ? "No complete sleep intervals" : "Sleep estimates saved for iPhone"
                    } else {
                        let worker = Task.detached(priority: .utility) {
                            try await AutoActivityWorker.shared.analyze(range, start: start, end: end)
                        }
                        let batch = try await withTaskCancellationHandler(operation: {
                            try await worker.value
                        }, onCancel: { worker.cancel() })
                        guard token == self.generation, self.saved.enabled, !Task.isCancelled else { break }
                        self.lastBatchSamples = batch.sampled
                        self.lastBatchWindows = batch.windows.count
                        self.lastBatchPossible = batch.possible
                        guard !batch.windows.isEmpty else {
                            throw NSError(domain: "AIS.Auto", code: 2, userInfo: [NSLocalizedDescriptionKey:
                                "No valid activity windows yet. Reopen to retry."])
                        }
                        // Store labelled model inputs before advancing the checkpoint.
                        if let validation = try AutoValidationCSV.writeFeatures(batch.validationRows, rangeID: range.id, chunkStart: start) {
                            WatchFileSync.shared.send(validation)
                        }
                        if let url = try AutoWindowCSV.write(batch.windows, rangeID: range.id, chunkStart: start) {
                            WatchFileSync.shared.send(url)
                        }
                        #if DEBUG
                        print("AUTO_BATCH: raw samples \(batch.sampled), valid windows \(batch.windows.count)/\(batch.possible)")
                        #endif
                        self.status = batch.windows.isEmpty ? "No complete activity intervals" : "Activity results saved for iPhone"
                    }
                    if let i = self.saved.ranges.firstIndex(where: { $0.id == range.id }) {
                        self.saved.ranges[i].cursor = end
                    }
                    processed += 1
                    self.failedQueryStart = nil
                    self.failedAttempts = 0
                    self.persist()
                } catch {
                    guard token == self.generation, self.saved.enabled, !Task.isCancelled else { break }
                    // Nil retrieval can be delayed, missing, or unavailable. Retry rather
                    // than fabricating a result or treating it as inactive behavior.
                    let ns = error as NSError
                    if ns.domain == "AIS.Auto", ns.code == 2 {
                        if self.failedQueryStart == start { self.failedAttempts += 1 }
                        else { self.failedQueryStart = start; self.failedAttempts = 1 }
                        // After repeated attempts and a long wait, record the interval as
                        // unavailable (no prediction rows) and allow newer data to proceed.
                        if self.failedAttempts >= 3 && Date().timeIntervalSince1970-end > 1800,
                           let i = self.saved.ranges.firstIndex(where: { $0.id == range.id }) {
                            self.saved.ranges[i].cursor = end
                            processed += 1
                            self.persist()
                            self.status = "Missing sensor interval skipped"
                            continue
                        }
                    }
                    self.status = error.localizedDescription
                    break
                }
            }
        }
    }
    private func updateToday() {
        if summaryTask != nil {
            summaryNeedsRefresh = true
            return
        }
        summaryTask = Task { [weak self] in
            guard let self else { return }
            repeat {
                self.summaryNeedsRefresh = false
                let result = await Task.detached(priority: .utility) {
                    WatchSummarySnapshot.read()
                }.value
                self.analyzed = result.analyzed
                self.sitting = result.sitting
                self.moving = result.moving
                self.standing = result.standing
                self.other = result.other
                self.lastActivity = result.lastActivity
                self.lastAnalyzed = result.lastAnalyzed
                self.braceSitting = result.braceSitting
                self.braceMoving = result.braceMoving
                self.braceAnalyzed = result.braceAnalyzed
                self.latestNight = result.latestNight
                self.loadingSummary = false
            } while self.summaryNeedsRefresh && !Task.isCancelled
            self.summaryTask = nil
        }
    }

}

// MARK: - Patient-facing watch interface

// V1.9: compact watch dashboard and schedule. Keep full-size tap targets.
// Core Motion, ML, persistence and CSV/sync are unchanged.
private struct WatchPanel<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(Color.white.opacity(0.075), in: RoundedRectangle(cornerRadius: 15))
    }
}

private struct WatchAction: View {
    let title: String
    let icon: String
    var tint: Color = .teal
    var prominent = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.footnote.weight(.semibold))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(prominent ? Color.black : tint)
                .background(prominent ? tint : tint.opacity(0.15),
                            in: RoundedRectangle(cornerRadius: 13))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct WatchSectionLink: View {
    let title: String
    let subtitle: String
    let icon: String
    var tint: Color = .teal

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.primary)
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .padding(.horizontal, 8)
        .background(Color.white.opacity(0.075), in: RoundedRectangle(cornerRadius: 12))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private func watchHourText(_ hour: Int) -> String {
    String(format: "%02d:00", hour)
}

// Patient-facing durations: no second-level false precision.
private func watchDurationText(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds >= 0 else { return "—" }
    if seconds == 0 { return "0 min" }
    if seconds < 60 { return "<1 min" }
    let minutes = Int(seconds / 60)
    if minutes < 60 { return "\(minutes) min" }
    let remainder = minutes % 60
    return remainder == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(remainder) min"
}

// Called by the watch App scene (see WatchAppEntry_V2_2.swift).
@MainActor
enum AISWatchBackground {
    static func run() async { await PassiveActivityMonitor.shared.backgroundRefresh() }
}

struct ContentView: View {
    @StateObject private var monitor = PassiveActivityMonitor.shared
    @ObservedObject private var exercises = ExerciseStore.shared
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("AIS.Watch.Discreet") private var discreet = false
    @State private var revealed = false
    @State private var confirmEnable = false
    @State private var confirmDisable = false
    private let timer = Timer.publish(every: 60, on: .main, in: .common).autoconnect()

    private var canMonitor: Bool {
        monitor.available && monitor.modelAvailable
    }

    private var hasCurrentRequest: Bool {
        monitor.enabled && (monitor.scheduleEnd.map { $0 > Date() } ?? false)
    }

    private var braceTitle: String {
        guard hasCurrentRequest else { return "Not recorded" }
        switch monitor.brace {
        case "Wearing": return "Brace on"
        case "Not Wearing": return "Brace off"
        default: return "Not set"
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    NavigationLink { WatchSpaceView() } label: {
                        WatchSectionLink(title: "My space", subtitle: "Privacy and quiet time", icon: "lock.shield", tint: .mint)
                    }.buttonStyle(.plain)
                    if discreet && !revealed {
                        Button { revealed = true } label: { Label("Show details", systemImage: "eye") }
                    } else if discreet {
                        Button("Hide details") { revealed = false }
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        ExerciseWatchLink()
                        monitoringPanel
                        bracePanel
                        resultsPanel
                        if monitor.nightTracking || monitor.latestNight != nil { nightPanel }
                        scheduleLink
                        NavigationLink {
                            WatchMonitoringHelpView(monitor: monitor)
                        } label: {
                            WatchSectionLink(title: "Help & status",
                                             subtitle: "",
                                             icon: "questionmark.circle",
                                             tint: .secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    .frame(height: discreet && !revealed ? 0 : nil)
                    .clipped()
                    .opacity(discreet && !revealed ? 0 : 1)
                    .allowsHitTesting(!discreet || revealed)
                    .accessibilityHidden(discreet && !revealed)
                }
                .padding(.horizontal, 3)
                .padding(.bottom, 8)
            }
            .navigationTitle("AIS Lifestyle")
            .alert("Enable monitoring?", isPresented: $confirmEnable) {
                Button("Enable") { monitor.enableMonitoring() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(monitor.nightTracking
                    ? "Record day & planned night motion. Auto refresh is system-managed. Stop if you remove the watch or change sleep hours; review at bedtime/waking."
                    : "Record daytime wrist motion. Auto refresh is system-managed. Stop if you remove the watch or sleep.")
            }
            .alert("Turn off monitoring?", isPresented: $confirmDisable) {
                Button("Turn off", role: .destructive) { monitor.disableMonitoring() }
                Button("Keep on", role: .cancel) {}
            } message: {
                Text("Unprocessed data is lost. Saved results stay. The current sensor request may run until expiry.")
            }
        }
        .accessibilityHidden(discreet && scenePhase != .active)
        .overlay {
            if discreet && scenePhase != .active {
                Color.black.ignoresSafeArea()
                    .overlay { Image(systemName: "lock.shield").foregroundStyle(.secondary) }
            }
        }
        // Keep passive processing active while navigating to child pages.
        .onAppear {
            _ = WatchFileSync.shared
            monitor.scene(active: scenePhase == .active)
            exercises.scene(active: scenePhase == .active)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { revealed = false }
            monitor.scene(active: phase == .active)
            exercises.scene(active: phase == .active)
        }
        .onChange(of: discreet) { _, _ in revealed = false }
        .onReceive(timer) { _ in monitor.service(); exercises.evaluate() }

    }

    private var scheduleLink: some View {
        NavigationLink {
            WatchScheduleView(monitor: monitor)
        } label: {
            WatchSectionLink(title: "Schedule",
                             subtitle: watchHourText(monitor.wakeHour) + " – " + watchHourText(monitor.endHour),
                             icon: "clock")
        }
        .buttonStyle(.plain)
    }

    private var monitoringPanel: some View {
        WatchPanel {
            if monitor.enabled || canMonitor {
                Button {
                    if monitor.enabled { confirmDisable = true }
                    else { confirmEnable = true }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "waveform.path")
                            .foregroundStyle(.teal)
                            .accessibilityHidden(true)
                        Text("Monitor")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.primary)
                        Spacer(minLength: 0)
                        Text(monitor.enabled ? (hasCurrentRequest ? "On" : "Waiting") : "Off")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(monitor.enabled ? (hasCurrentRequest ? Color.mint : Color.orange) : Color.secondary)
                        Image(systemName: monitor.enabled ? "stop.circle" : "play.circle.fill")
                            .foregroundStyle(monitor.enabled ? Color.orange : Color.mint)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Monitoring: " + (monitor.enabled ? (hasCurrentRequest ? "On" : "Waiting") : "Off"))
                .accessibilityHint(monitor.enabled ? "Turn monitoring off" : "Enable monitoring")
                if monitor.enabled {
                    if monitor.busy {
                        HStack(spacing: 4) {
                            ProgressView().controlSize(.small)
                            Text("Updating…").font(.caption2)
                        }
                        .foregroundStyle(.secondary)
                    } else if !hasCurrentRequest {
                        Text(monitor.nightTracking ? "Waiting for next request" : "Waiting for awake hours")
                            .font(.caption2).foregroundStyle(.orange)
                    }
                } else if monitor.status != "Monitoring off" && monitor.status != "Monitoring off · unprocessed data discarded" {
                    Text(monitor.status).font(.caption2).foregroundStyle(.orange)
                }
            } else {
                Label("Monitor off", systemImage: "waveform.path")
                    .font(.footnote.weight(.semibold)).foregroundStyle(.teal)
                Text(monitor.available ? "Activity model missing" : "Needs physical Apple Watch")
                    .font(.caption2).foregroundStyle(.orange)
            }
        }
    }

    private var bracePanel: some View {
        WatchPanel {
            HStack(spacing: 4) {
                Label("My brace", systemImage: "figure.stand")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.purple)
                Spacer(minLength: 0)
                Text(braceTitle)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(hasCurrentRequest && monitor.brace == "Wearing" ? Color.mint : Color.secondary)
            }
            .accessibilityElement(children: .combine)
            if hasCurrentRequest {
                HStack(spacing: 5) {
                    if monitor.brace == "Wearing" {
                        braceButton("Brace off", value: "Not Wearing", tint: .purple)
                        braceButton("Clear", value: "Not specified", tint: .secondary)
                    } else if monitor.brace == "Not Wearing" {
                        braceButton("Brace on", value: "Wearing", tint: .purple)
                        braceButton("Clear", value: "Not specified", tint: .secondary)
                    } else {
                        braceButton("Brace on", value: "Wearing", tint: .purple)
                        braceButton("Brace off", value: "Not Wearing", tint: .secondary)
                    }
                }
            } else {
                Text(monitor.enabled ? "Waiting for recording" : "Start monitor to log")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    private func braceButton(_ title: String, value: String, tint: Color) -> some View {
        Button {
            monitor.setBrace(value)
        } label: {
            Text(title)
                .font(.footnote.weight(.semibold))
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 44)
                .padding(.horizontal, 2)
                .foregroundStyle(tint)
                .background(tint.opacity(0.16), in: RoundedRectangle(cornerRadius: 9))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(value == "Not specified" ? "Clear recorded brace status" : "Record brace change now")
    }

    private var resultsPanel: some View {
        WatchPanel {
            Label("Today · estimates", systemImage: "chart.bar.xaxis")
                .font(.footnote.weight(.semibold)).foregroundStyle(.teal)
            metric("Est. sitting", systemImage: "chair.lounge",
                   value: monitor.analyzed > 0 ? watchDurationText(monitor.sitting) : "—",
                   tint: .orange)
            metric("Active", systemImage: "figure.walk",
                   value: monitor.analyzed > 0 ? watchDurationText(monitor.moving) : "—",
                   tint: .mint)
            if monitor.standing > 0 {
                metric("Standing", systemImage: "figure.stand", value: watchDurationText(monitor.standing), tint: .blue)
            }
            if monitor.other > 0 {
                metric("Other", systemImage: "ellipsis.circle", value: watchDurationText(monitor.other), tint: .secondary)
            }
            Text(monitor.loadingSummary ? "Loading…" : (monitor.analyzed > 0 ? watchDurationText(monitor.analyzed) + " analyzed" : (monitor.enabled ? "Waiting for estimates" : "No data yet")))
                .font(.caption2).foregroundStyle(.secondary)
            if let last = monitor.lastAnalyzed, let label = monitor.lastActivity {
                Text("Last est.: " + label + " · " + last.formatted(date: .omitted, time: .shortened))
                    .font(.caption2).foregroundStyle(.secondary)
            }
            if monitor.isPlannedNightNow {
                Text("Planned night: sleep estimates")
                    .font(.caption2).foregroundStyle(.purple)
            }
            if monitor.enabled && canMonitor {
                WatchAction(title: monitor.busy ? "Updating…" : "Refresh now",
                            icon: "arrow.clockwise", tint: .teal) {
                    monitor.refreshAndSync()
                }
                .disabled(monitor.busy)
                .opacity(monitor.busy ? 0.6 : 1)
            }
            if monitor.braceAnalyzed > 0 {
                Divider()
                Text("With brace · self-reported")
                    .font(.caption2.weight(.semibold)).foregroundStyle(.purple)
                metric("Sitting", systemImage: "chair.lounge", value: watchDurationText(monitor.braceSitting), tint: .orange)
                metric("Moving", systemImage: "figure.walk", value: watchDurationText(monitor.braceMoving), tint: .mint)
                Text(watchDurationText(monitor.braceAnalyzed) + " analyzed")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    private var nightPanel: some View {
        WatchPanel {
            HStack(spacing: 4) {
                Label("Sleep estimate", systemImage: "moon.stars.fill")
                    .font(.footnote.weight(.semibold)).foregroundStyle(.purple)
                Spacer(minLength: 0)
                Text(monitor.latestNight.map { watchDurationText($0.sleep) } ?? "—")
                    .font(.footnote.weight(.semibold)).monospacedDigit()
            }
            if let night = monitor.latestNight {
                Text(Date(timeIntervalSince1970: night.end).formatted(date: .abbreviated, time: .omitted))
                    .font(.caption2).foregroundStyle(.secondary)
                Text(watchDurationText(night.analyzed) + " of " + watchDurationText(night.end-night.start) + " analyzed")
                    .font(.caption2).foregroundStyle(.secondary)
            } else {
                Text("No night data yet")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    private func metric(_ name: String, systemImage: String, value: String, tint: Color) -> some View {
        HStack(spacing: 4) {
            Label(name, systemImage: systemImage)
                .font(.footnote)
                .foregroundStyle(.primary)
            Spacer(minLength: 0)
            Text(value)
                .font(.footnote.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .accessibilityLabel(value == "—" ? "Not available" : value)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct WatchScheduleView: View {
    @ObservedObject var monitor: PassiveActivityMonitor
    @State private var confirmNight = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                WatchPanel {
                    NavigationLink {
                        WatchHourEditor(title: "Wake time",
                                        initialHour: monitor.wakeHour,
                                        allowed: 0...(monitor.endHour - 1)) { selected in
                            monitor.setHours(start: selected, end: monitor.endHour)
                        }
                    } label: {
                        timeRow(title: "Wake", hour: monitor.wakeHour, icon: "sunrise.fill", tint: .orange)
                    }
                    .buttonStyle(.plain)
                    .disabled(monitor.enabled)
                    Divider()
                    NavigationLink {
                        WatchHourEditor(title: "Bedtime",
                                        initialHour: monitor.endHour,
                                        allowed: (monitor.wakeHour + 1)...24) { selected in
                            monitor.setHours(start: monitor.wakeHour, end: selected)
                        }
                    } label: {
                        timeRow(title: "Bedtime", hour: monitor.endHour, icon: "moon.stars.fill", tint: .purple)
                    }
                    .buttonStyle(.plain)
                    .disabled(monitor.enabled)
                }
                WatchPanel {
                    Button {
                        if monitor.nightTracking { monitor.setNightTracking(false) }
                        else { confirmNight = true }
                    } label: {
                        HStack(spacing: 4) {
                            Label("Night", systemImage: "moon.stars.fill")
                                .font(.footnote.weight(.semibold)).foregroundStyle(.purple)
                            Spacer(minLength: 0)
                            Text(monitor.nightTracking ? "On" : "Off")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(monitor.nightTracking ? Color.mint : Color.secondary)
                            Image(systemName: monitor.enabled || monitor.busy ? "lock.fill" : "chevron.right")
                                .font(.caption2).foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(monitor.enabled || monitor.busy || !monitor.sleepModelAvailable || !monitor.hasNightHours)
                    .accessibilityLabel("Night monitoring: " + (monitor.nightTracking ? "On" : "Off"))
                    .accessibilityHint(monitor.nightTracking ? "Turn night monitoring off" : "Enable night monitoring")
                    if !monitor.sleepModelAvailable {
                        Text("Sleep model missing").font(.caption2).foregroundStyle(.orange)
                    } else if !monitor.hasNightHours {
                        Text("Set a rest period").font(.caption2).foregroundStyle(.orange)
                    }
                }
                if monitor.enabled || monitor.busy {
                    Text("Refresh, then stop to edit.")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 3)
            .padding(.bottom, 6)
        }
        .navigationTitle("Schedule")
        .alert("Enable night tracking?", isPresented: $confirmNight) {
            Button("Enable") { monitor.setNightTracking(true) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Estimates sleep in planned hours. Wear the watch and stop if removed. Quiet wakefulness can look like sleep.")
        }
    }

    private func timeRow(title: String, hour: Int, icon: String, tint: Color) -> some View {
        HStack(spacing: 4) {
            Label(title, systemImage: icon)
                .font(.footnote.weight(.medium))
                .foregroundStyle(tint)
            Spacer(minLength: 0)
            Text(watchHourText(hour))
                .font(.headline.monospacedDigit())
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Image(systemName: monitor.enabled ? "lock.fill" : "chevron.right")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct WatchHourEditor: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let allowed: ClosedRange<Int>
    let onSave: (Int) -> Void
    @State private var hour: Int

    init(title: String, initialHour: Int, allowed: ClosedRange<Int>, onSave: @escaping (Int) -> Void) {
        self.title = title
        self.allowed = allowed
        self.onSave = onSave
        _hour = State(initialValue: initialHour)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                Text(watchHourText(hour))
                    .font(.system(size: 28, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 15))
                    .accessibilityLabel(hour == 24 ? "Midnight, end of day" : watchHourText(hour))

                HStack(spacing: 5) {
                    hourButton(icon: "minus", label: "One hour earlier", delta: -1)
                    hourButton(icon: "plus", label: "One hour later", delta: 1)
                }

                WatchAction(title: "Save", icon: "checkmark", tint: .mint, prominent: true) {
                    onSave(hour)
                    dismiss()
                }
            }
            .padding(.horizontal, 3)
            .padding(.bottom, 6)
        }
        .navigationTitle(title)
    }

    private func hourButton(icon: String, label: String, delta: Int) -> some View {
        let isAllowed = allowed.contains(hour + delta)
        return Button {
            if isAllowed { hour += delta }
        } label: {
            Image(systemName: icon)
                .font(.headline.weight(.semibold))
                .foregroundStyle(Color.mint)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 13))
                .contentShape(Rectangle())
                .opacity(isAllowed ? 1 : 0.35)
        }
        .buttonStyle(.plain)
        .disabled(!isAllowed)
        .accessibilityLabel(label)
    }
}

private struct WatchMonitoringHelpView: View {
    @ObservedObject var monitor: PassiveActivityMonitor
    #if DEBUG
    @State private var showResearchTools = false
    #endif

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                WatchPanel {
                    Text("Device status").font(.headline)
                    if !monitor.available {
                        Text("Physical Apple Watch required.")
                            .foregroundStyle(.orange)
                    } else if !monitor.modelAvailable {
                        Text("Activity model missing.")
                            .foregroundStyle(.orange)
                    } else {
                        Text(monitor.status)
                        Text(monitor.backgroundStatus)
                            .foregroundStyle(.secondary)
                        if let last = monitor.lastBackgroundRun {
                            Text("Auto refresh ran " + last.formatted(date: .omitted, time: .shortened))
                        }
                        if let end = monitor.scheduleEnd, end > Date() {
                            Text("Requested until " + end.formatted(date: .omitted, time: .shortened))
                        }
                        if let last = monitor.lastAnalyzed {
                            Text("Analyzed through " + last.formatted(date: .omitted, time: .shortened))
                        }
                        if monitor.lastBatchPossible > 0 {
                            Text("Latest batch: \(monitor.lastBatchWindows)/\(monitor.lastBatchPossible) valid windows")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
                NavigationLink {
                    WatchReferenceTestView(monitor: monitor)
                } label: {
                    WatchSectionLink(title: "Activity test", subtitle: "Sit · stand · walk", icon: "checkmark.circle")
                }.buttonStyle(.plain)
                WatchPanel {
                    Text("Your routine").font(.headline)
                    Text("Auto refresh when watchOS allows. Reopen to catch up if needed.")
                    Text("Stop if removed, sleeping with Night off, or sleep hours change.")
                    Text("My brace: log changes. Reconfirm each new recording period.")
                    Text("Night is optional; planned hours only. Refresh before editing schedule.")
                }
                WatchPanel {
                    Text("About your results").font(.headline)
                    Text("Delayed estimates, analyzed time only. Last is not your current posture.")
                    Text("Moving = walking, jogging, stairs. Standing and other are separate.")
                    Text("Wrist motion may confuse sitting and standing. Sleep/watch wear not verified; brace is self-reported.")
                    Text("More details on iPhone.")
                    WatchAction(title: "Sync to iPhone", icon: "arrow.clockwise") { monitor.refreshAndSync() }
                }
                #if DEBUG
                Toggle("Developer tools", isOn: $showResearchTools)
                    .font(.caption)
                if showResearchTools {
                WatchPanel {
                    Text("Developer only").font(.headline)
                    if monitor.lastBatchPossible > 0 {
                        Text("\(monitor.lastBatchSamples) raw samples; \(monitor.lastBatchWindows)/\(monitor.lastBatchPossible) windows")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    NavigationLink {
                        ManualRecordingView()
                    } label: {
                        WatchSectionLink(title: "Manual test", subtitle: "Research recording", icon: "waveform.path")
                    }
                    .buttonStyle(.plain)
                    .disabled(monitor.enabled || monitor.busy)
                }
                }
                #endif
            }
            .font(.caption)
            .padding(.horizontal, 3)
            .padding(.bottom, 8)
        }
        .navigationTitle("Help")
    }
}


// MARK: - Reference activity test (opt-in; no replacement of predictions)
private struct WatchReferenceTestView: View {
    @ObservedObject var monitor: PassiveActivityMonitor
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 7) {
                if let draft = monitor.referenceDraft {
                    WatchPanel {
                        Text(draft.label).font(.headline).foregroundStyle(.teal)
                        TimelineView(.periodic(from: Date(), by: 1)) { context in
                            let elapsed = max(0, Int(context.date.timeIntervalSince1970-draft.start))
                            Text(String(format: "%d:%02d", elapsed/60, elapsed%60))
                                .font(.title2.monospacedDigit().bold())
                            Text(elapsed >= 60 ? "Finish before 3:00" : "Continue for 1 min")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                        WatchAction(title: "Finish", icon: "checkmark", tint: .teal) { monitor.finishReference() }
                        Button("Discard test", role: .destructive) { monitor.cancelReference() }
                            .font(.caption)
                    }
                } else {
                    WatchPanel {
                        Text("Reference test").font(.headline)
                        Text("Choose your actual activity. Keep it for 1–3 min, then finish.")
                            .font(.caption2).foregroundStyle(.secondary)
                        ForEach(["Sitting","Standing","Walking"], id: \.self) { label in
                            WatchAction(title: label, icon: label == "Sitting" ? "chair.lounge" : (label == "Standing" ? "figure.stand" : "figure.walk"), tint: .teal) {
                                monitor.startReference(label)
                            }.disabled(!monitor.canStartReference)
                        }
                        if !monitor.canStartReference {
                            Text("Needs an active daytime recording.").font(.caption2).foregroundStyle(.orange)
                        }
                    }
                }
                if !monitor.referenceMessage.isEmpty {
                    Text(monitor.referenceMessage).font(.caption)
                }
                Text("First and last 5 s excluded. Results: iPhone Settings → Activity tests.")
                    .font(.caption2).foregroundStyle(.secondary)
            }.padding(.horizontal, 3)
        }.navigationTitle("Activity test")
    }
}
