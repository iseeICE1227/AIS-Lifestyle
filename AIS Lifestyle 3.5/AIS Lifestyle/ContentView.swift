import SwiftUI
import Charts
import Combine
import WatchConnectivity
import UniformTypeIdentifiers
import UIKit
import CoreML
@preconcurrency import UserNotifications
@preconcurrency import HealthKit

// MARK: - Data Models
nonisolated struct MotionSample: Identifiable, Sendable {
    let id = UUID()
    let time: Double
    let ax: Double
    let ay: Double
    let az: Double
    let gx: Double
    let gy: Double
    let gz: Double
    let predictedActivity: String?
    let modelScore: Double?
    let newPredictionWindow: Bool
}
// Passive records contain only actual independent five-second model results.
// No zero-filled accelerometer/gyroscope values are fabricated.
nonisolated struct PassiveActivityWindow: Sendable {
    let start: Date
    let end: Date
    let brace: String
    let label: String
    let score: Double
    let monitorID: String
}
nonisolated struct ResearchSession: Identifiable, Sendable {
    let id: String
    let date: Date
    let activity: String
    let brace: String
    let simulated: Bool
    let samples: [MotionSample]
    let fileURL: URL
    let supportsPredictionWindows: Bool
    var passiveWindows: [PassiveActivityWindow] = []
    var isPassive: Bool { !passiveWindows.isEmpty }
    var passiveAnalyzed: Double { Double(passiveWindows.count) * 5 }
    var duration: Double {
        if let last = passiveWindows.last { return last.end.timeIntervalSince(date) }
        return samples.last?.time ?? 0
    }
    var frequency: Double {
        guard samples.count > 1,
              let first = samples.first,
              let last = samples.last,
              last.time > first.time else {
            return 0
        }
        return Double(samples.count - 1)
            / (last.time - first.time)
    }
}

// MARK: - Activity Summary

nonisolated struct ActivitySummary: Sendable {
    static let labels = ["Walking", "Jogging", "Stairs", "Sitting", "Standing", "Other"]
    static let windowSeconds = 5.0

    let durations: [String: Double]
    let windowCount: Int
    let recordingSeconds: Double
    let sessionCount: Int
    let legacySessionCount: Int

    init(sessions: [ResearchSession]) {
        // Avoid counting a recording twice if the same CSV was copied twice.
        var seen = Set<String>()
        let unique = sessions.filter { seen.insert($0.id).inserted }
        var result: [String: Double] = [:]
        var count = 0

        for session in unique where session.supportsPredictionWindows {
            if session.isPassive {
                for window in session.passiveWindows {
                    result[window.label, default: 0] += Self.windowSeconds
                    count += 1
                }
                continue
            }
            for sample in session.samples where sample.newPredictionWindow {
                guard let label = sample.predictedActivity,
                      Self.labels.contains(label),
                      let score = sample.modelScore,
                      score.isFinite,
                      (0.0...1.0).contains(score) else { continue }
                result[label, default: 0] += Self.windowSeconds
                count += 1
            }
        }

        durations = result
        windowCount = count
        recordingSeconds = unique.reduce(0.0) { $0 + ($1.isPassive ? $1.passiveAnalyzed : $1.duration) }
        sessionCount = unique.count
        legacySessionCount = unique.filter { !$0.supportsPredictionWindows }.count
    }

    var classifiedSeconds: Double { Double(windowCount) * Self.windowSeconds }
    var sittingSeconds: Double { durations["Sitting", default: 0] }
    var coverage: Double {
        guard recordingSeconds > 0 else { return 0 }
        return min(1.0, classifiedSeconds / recordingSeconds)
    }

    func duration(for label: String) -> Double { durations[label, default: 0] }
}


// MARK: - Data Manager
fileprivate enum WatchLinkState: Equatable {
    case checking, unpaired, needsApp, paired, reachable, unavailable

    var title: String {
        switch self {
        case .checking: return "Checking Apple Watch"
        case .unpaired: return "No paired Apple Watch"
        case .needsApp: return "Install the watch app"
        case .paired: return "Apple Watch paired"
        case .reachable: return "Apple Watch connected"
        case .unavailable: return "Connection unavailable"
        }
    }
    var ready: Bool { self == .paired || self == .reachable }
    var detail: String {
        switch self {
        case .checking: return "Checking automatically…"
        case .unpaired: return "Pair in the iPhone Watch app."
        case .needsApp: return "Install AIS Lifestyle on your watch."
        case .paired: return "Ready for background sync."
        case .reachable: return "Ready to request an update."
        case .unavailable: return "Keep devices near and retry."
        }
    }
}

private nonisolated struct PhoneRecordsSnapshot: Sendable {
    let sessions: [ResearchSession]
    let nights: [NightSummary]
    let braceIntervals: [WatchBraceInterval]
}

class ResearchManager: NSObject,
                       ObservableObject,
                       WCSessionDelegate {
    @Published var sessions: [ResearchSession] = []
    @Published fileprivate private(set) var watchLink: WatchLinkState = .checking
    @Published private(set) var loadingRecords = true
    @Published private(set) var lastWatchReceipt = UserDefaults.standard.object(forKey: "AIS.LastWatchReceipt.v2") as? Date
    var connection: String { watchLink.title }
    private var initialLoadStarted = false
    private var recordsLoaded = false
    private var loadRevision = 0
    @Published var message = ""
    @Published fileprivate private(set) var validationPackets: [ReferenceValidationPacket] = []
    private var lastRefreshRequest: Date?
    @Published fileprivate var nights: [NightSummary] = []
    @Published fileprivate var watchBraceIntervals: [WatchBraceInterval] = []
    private var folder: URL {
        FileManager.default.urls(
            for: .documentDirectory,
            in: .userDomainMask
        )[0]
    }
    private var nightFolder: URL { folder.appendingPathComponent("NightEstimates", isDirectory: true) }
    private var braceEventFolder: URL { folder.appendingPathComponent("WatchBraceEvents", isDirectory: true) }
    private var validationFolder: URL { folder.appendingPathComponent("ActivityValidation", isDirectory: true) }

    private func loadValidation() {
        let files = (try? FileManager.default.contentsOfDirectory(at: validationFolder, includingPropertiesForKeys: nil)) ?? []
        validationPackets = files.filter { $0.pathExtension == "csv" }.compactMap { url in
            guard let data = try? Data(contentsOf: url) else { return nil }
            return ReferenceValidationPacket.parse(data, file: url)
        }
    }
    private func receiveValidation(_ data: Data, fromWatch: Bool) -> Bool {
        guard ReferenceValidationPacket.recognizes(data) else { return false }
        guard let packet = ReferenceValidationPacket.parse(data, file: validationFolder) else {
            message = "Invalid test packet"; return true
        }
        do {
            try FileManager.default.createDirectory(at: validationFolder, withIntermediateDirectories: true)
            let target = validationFolder.appendingPathComponent(packet.id + ".csv")
            if FileManager.default.fileExists(atPath: target.path) {
                guard try Data(contentsOf: target) == data else { message = "Conflicting test packet"; return true }
            } else {
                try data.write(to: target, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            }
            loadValidation()
            if fromWatch { markWatchReceipt() }
        } catch { message = "Could not save activity test" }
        return true
    }
    fileprivate func clearValidation() {
        do {
            if FileManager.default.fileExists(atPath: validationFolder.path) {
                try FileManager.default.removeItem(at: validationFolder)
            }
            loadValidation()
        } catch { message = "Could not delete tests" }
    }

    // Best effort only: a reachable watch can act on a lightweight request.
    // Ordinary background file transfer remains the source of received predictions.
    func requestWatchUpdate(force: Bool = false) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired,
              session.isWatchAppInstalled, session.isReachable else { return }
        if !force, let last = lastRefreshRequest, Date().timeIntervalSince(last) < 120 { return }
        lastRefreshRequest = Date()
        session.sendMessage(["aisRefresh": true], replyHandler: nil, errorHandler: { _ in })
    }

    private nonisolated static func readSpecialRecords(nightFolder: URL, braceEventFolder: URL) -> ([NightSummary], [WatchBraceInterval]) {
        let nightFiles = (try? FileManager.default.contentsOfDirectory(at: nightFolder, includingPropertiesForKeys: nil)) ?? []
        let packets = nightFiles.filter { $0.pathExtension == "csv" }.compactMap { url -> NightPacket? in
            guard let data = try? Data(contentsOf: url) else { return nil }
            return NightPacket.parse(data)
        }
        let braceFiles = (try? FileManager.default.contentsOfDirectory(at: braceEventFolder, includingPropertiesForKeys: nil)) ?? []
        let events = braceFiles.filter { $0.pathExtension == "csv" }.compactMap { url -> WatchBraceEvent? in
            guard let data = try? Data(contentsOf: url) else { return nil }
            return WatchBraceEvent.parse(data)
        }
        return (NightSummary.summarize(packets), WatchBraceInterval.closed(events))
    }

    private func reloadSpecialRecords() {
        let result = Self.readSpecialRecords(nightFolder: nightFolder, braceEventFolder: braceEventFolder)
        nights = result.0
        watchBraceIntervals = result.1
    }

    // Return true for a recognized packet format, including malformed packets
    // (they must never fall through to the activity parser).
    private func receiveSpecialRecord(_ data: Data, fromWatch: Bool = false) -> Bool {
        if receiveValidation(data, fromWatch: fromWatch) { return true }
        let night = data.starts(with: Data(NightPacket.header.utf8))
        let brace = data.starts(with: Data(WatchBraceEvent.header.utf8))
        guard night || brace else { return false }
        let destinationFolder: URL
        let name: String
        if night {
            guard let packet = NightPacket.parse(data) else { message = "Invalid night estimate"; return true }
            destinationFolder = nightFolder
            name = packet.id
        } else {
            guard let event = WatchBraceEvent.parse(data) else { message = "Invalid brace entry"; return true }
            destinationFolder = braceEventFolder
            name = event.id
        }
        do {
            try FileManager.default.createDirectory(at: destinationFolder, withIntermediateDirectories: true)
            let target = destinationFolder.appendingPathComponent(name + ".csv")
            if FileManager.default.fileExists(atPath: target.path) {
                if try Data(contentsOf: target) != data {
                    message = "Conflicting watch packet ignored"
                    return true
                }
            } else {
                try data.write(to: target, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            }
            reloadSpecialRecords()
            if fromWatch { markWatchReceipt() }
        } catch { message = "Unable to save watch update" }
        return true
    }

    fileprivate func deleteNightEstimates() {
        ensureRecordsLoaded()
        do {
            if FileManager.default.fileExists(atPath: nightFolder.path) {
                try FileManager.default.removeItem(at: nightFolder)
            }
            reloadSpecialRecords()
        } catch { message = "Unable to delete sleep estimates" }
    }

    fileprivate func deleteWatchBraceHistory() {
        ensureRecordsLoaded()
        do {
            if FileManager.default.fileExists(atPath: braceEventFolder.path) {
                try FileManager.default.removeItem(at: braceEventFolder)
            }
            reloadSpecialRecords()
        } catch { message = "Unable to delete received brace history" }
    }

    override init() {
        super.init()
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
    }
    var totalSamples: Int {
        sessions.reduce(0) {
            $0 + $1.samples.count
        }
    }
    var totalDuration: Double {
        sessions.reduce(0) {
            $0 + $1.duration
        }
    }
    // Only the initial disk scan runs asynchronously; existing explicit
    // reloads stay synchronous so import/delete/duplicate checks stay ordered.
    @MainActor
    func prepareRecords() async {
        guard !initialLoadStarted, !recordsLoaded else { return }
        initialLoadStarted = true
        let revision = loadRevision
        let directory = folder
        let nightDirectory = nightFolder
        let braceDirectory = braceEventFolder
        let snapshot = await Task.detached(priority: .utility) {
            Self.readRecords(folder: directory, nightFolder: nightDirectory, braceFolder: braceDirectory)
        }.value
        guard revision == loadRevision, !recordsLoaded else { return }
        applyRecords(snapshot)
    }
    private nonisolated static func readRecords(folder: URL, nightFolder: URL, braceFolder: URL) -> PhoneRecordsSnapshot {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let sessions = files.filter { $0.pathExtension == "csv" }
            .compactMap { Self.parseCSV($0) }.sorted { $0.date > $1.date }
        let (nights, intervals) = Self.readSpecialRecords(nightFolder: nightFolder, braceEventFolder: braceFolder)
        return PhoneRecordsSnapshot(sessions: sessions, nights: nights, braceIntervals: intervals)
    }
    private func applyRecords(_ snapshot: PhoneRecordsSnapshot) {
        sessions = snapshot.sessions
        nights = snapshot.nights
        watchBraceIntervals = snapshot.braceIntervals
        loadValidation()
        recordsLoaded = true
        loadingRecords = false
    }
    private func ensureRecordsLoaded() {
        if !recordsLoaded { loadSessions() }
    }
    func loadSessions() {
        loadRevision += 1
        applyRecords(Self.readRecords(folder: folder, nightFolder: nightFolder, braceFolder: braceEventFolder))
    }
    private func acceptSession(_ record: ResearchSession) {
        sessions.append(record)
        sessions.sort { $0.date > $1.date }
    }
    private func markWatchReceipt() {
        let now = Date()
        lastWatchReceipt = now
        UserDefaults.standard.set(now, forKey: "AIS.LastWatchReceipt.v2")
    }
    private nonisolated static func parseCSV(
        _ url: URL
    ) -> ResearchSession? {
        guard let content = try? String(
            contentsOf: url,
            encoding: .utf8
        ) else {
            return nil
        }
        let lines = content.split(
            whereSeparator: \.isNewline
        )
        guard lines.count > 1 else {
            return nil
        }
        let expectedHeader =
            "session_id,timestamp,elapsed_s,activity,brace_status,simulated,ax_g,ay_g,az_g,gx_rad_s,gy_rad_s,gz_rad_s"
        let predictionHeader = expectedHeader + ",predicted_activity,model_score"
        let windowHeader = predictionHeader + ",new_prediction_window"
        let header = String(lines[0])
        if header == "session_id,window_start_epoch_s,window_end_epoch_s,brace_status,predicted_activity,model_score,source,monitor_id" {
            return parsePassiveCSV(url: url, lines: Array(lines.dropFirst()))
        }
        let expectedCount: Int
        if header == expectedHeader {
            expectedCount = 12 // Original sensor CSV
        } else if header == predictionHeader {
            expectedCount = 14 // Predictions without independent-window markers
        } else if header == windowHeader {
            expectedCount = 15 // Predictions with independent-window markers
        } else {
            return nil
        }
        let metadata = lines[1].split(
            separator: ",",
            omittingEmptySubsequences: false
        )
        guard metadata.count == expectedCount,
              metadata[5] == "true" || metadata[5] == "false" else {
            return nil
        }
        let samples = lines.dropFirst().compactMap {
            line -> MotionSample? in
            let f = line.split(
                separator: ",",
                omittingEmptySubsequences: false
            )
            guard f.count == expectedCount,
                  f[0] == metadata[0],
                  f[3] == metadata[3],
                  f[4] == metadata[4],
                  f[5] == metadata[5],
                  let t = Double(f[2]),
                  t >= 0,
                  let ax = Double(f[6]),
                  let ay = Double(f[7]),
                  let az = Double(f[8]),
                  let gx = Double(f[9]),
                  let gy = Double(f[10]),
                  let gz = Double(f[11]),
                  [t, ax, ay, az, gx, gy, gz]
                    .allSatisfy({ $0.isFinite })
            else {
                return nil
            }
            var predictedActivity: String? = nil
            var modelScore: Double? = nil
            var newPredictionWindow = false

            if expectedCount >= 14 {
                let label = String(f[12])
                if ActivitySummary.labels.contains(label),
                   let score = Double(f[13]),
                   score.isFinite,
                   (0.0...1.0).contains(score) {
                    predictedActivity = label
                    modelScore = score
                }
            }

            if expectedCount == 15 {
                guard f[14] == "true" || f[14] == "false" else { return nil }
                newPredictionWindow = f[14] == "true"
                if newPredictionWindow && (predictedActivity == nil || modelScore == nil) {
                    return nil
                }
            }

            return MotionSample(
                time: t,
                ax: ax,
                ay: ay,
                az: az,
                gx: gx,
                gy: gy,
                gz: gz,
                predictedActivity: predictedActivity,
                modelScore: modelScore,
                newPredictionWindow: newPredictionWindow
            )
        }
        guard !samples.isEmpty,
              samples.count == lines.count - 1,
              let date = ISO8601DateFormatter()
                .date(from: String(metadata[1]))
        else {
            return nil
        }
        return ResearchSession(
            id: String(metadata[0]),
            date: date,
            activity: String(metadata[3]),
            brace: String(metadata[4]),
            simulated: metadata[5] == "true",
            samples: samples.sorted {
                $0.time < $1.time
            },
            fileURL: url,
            supportsPredictionWindows: expectedCount == 15
        )
    }
    private nonisolated static func parsePassiveCSV(url: URL, lines: [Substring]) -> ResearchSession? {
        guard !lines.isEmpty, lines.count <= 120 else { return nil }
        var id: String?
        var monitorID: String?
        var windows: [PassiveActivityWindow] = []
        var previousEnd: Double?
        for line in lines {
            let f = line.split(separator: ",", omittingEmptySubsequences: false)
            guard f.count == 8, f[0].hasPrefix("auto-"),
                  f[6] == "WISDM_RF_ACCEL_V1", UUID(uuidString: String(f[7])) != nil,
                  f[0].hasPrefix("auto-" + String(f[7]) + "-"),
                  let a = Double(f[1]), let b = Double(f[2]),
                  a.isFinite, b.isFinite, a > 0, a.truncatingRemainder(dividingBy: 5) == 0,
                  b-a == 5, b <= Date().timeIntervalSince1970 + 300,
                  previousEnd.map({ a >= $0 }) ?? true,
                  ["Wearing", "Not Wearing", "Not specified", "Transition"].contains(String(f[3])),
                  ActivitySummary.labels.contains(String(f[4])), let score = Double(f[5]),
                  score.isFinite, (0...1).contains(score) else { return nil }
            if let id, id != String(f[0]) { return nil }
            if let monitorID, monitorID != String(f[7]) { return nil }
            id = String(f[0])
            monitorID = String(f[7])
            previousEnd = b
            windows.append(PassiveActivityWindow(start: Date(timeIntervalSince1970: a),
                end: Date(timeIntervalSince1970: b), brace: String(f[3]), label: String(f[4]),
                score: score, monitorID: String(f[7])))
        }
        guard let id, let first = windows.first else { return nil }
        return ResearchSession(id: id, date: first.start, activity: "Automatic activity",
                               brace: "Per-window self-report", simulated: false, samples: [],
                               fileURL: url, supportsPredictionWindows: true, passiveWindows: windows)
    }
    // MARK: - CSV Import
    func importCSV(_ url: URL) {
        ensureRecordsLoaded()
        let access =
            url.startAccessingSecurityScopedResource()
        defer {
            if access {
                url.stopAccessingSecurityScopedResource()
            }
        }
        do {
            let data = try Data(contentsOf: url)
            if receiveSpecialRecord(data) { return }
            let destination = folder
                .appendingPathComponent(
                    UUID().uuidString + ".csv"
                )
            try data.write(
                to: destination,
                options: .atomic
            )
            guard let record = Self.parseCSV(destination)
            else {
                try? FileManager.default.removeItem(
                    at: destination
                )
                message = "Invalid CSV format"
                return
            }
            if sessions.contains(where: {
                $0.id == record.id
            }) {
                try? FileManager.default.removeItem(
                    at: destination
                )
                message = "Session already imported"
                return
            }
            acceptSession(record)
            message = "CSV imported successfully"
        } catch {
            message = "Import failed"
        }
    }
    // MARK: - Demo Data
    func createDemoSession() {
        let id = UUID().uuidString
        let date = ISO8601DateFormatter()
            .string(from: Date())
        var rows = [
            "session_id,timestamp,elapsed_s,activity,brace_status,simulated,ax_g,ay_g,az_g,gx_rad_s,gy_rad_s,gz_rad_s"
        ]
        for i in 0..<200 {
            let t = Double(i) / 20.0
            let ax = sin(t * 5) * 0.3
            let ay = cos(t * 5) * 0.2
            let az = 0.9 + sin(t * 3) * 0.1
            let gx = sin(t * 4) * 0.5
            let gy = cos(t * 4) * 0.3
            let gz = sin(t * 2) * 0.2
            rows.append(
                "\(id),\(date),\(t),Walking,Wearing,true,\(ax),\(ay),\(az),\(gx),\(gy),\(gz)"
            )
        }
        let url = folder.appendingPathComponent(
            "\(id).csv"
        )
        do {
            try rows.joined(separator: "\n")
                .write(
                    to: url,
                    atomically: true,
                    encoding: .utf8
                )
            loadSessions()
            message = "Demo session created"
        } catch {
            message = "Unable to create demo"
        }
    }
    func deleteSession(_ record: ResearchSession) {
        do {
            try FileManager.default.removeItem(
                at: record.fileURL
            )
            loadSessions()
            message = "Session deleted"
        } catch {
            message = "Delete failed"
        }
    }
    // MARK: - Watch Connectivity
    nonisolated func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        guard let data = (context["AIS.exerciseLog.v3"] ?? context["AIS.exercises.v1"]) as? Data else { return }
        let echo = context["AIS.logRefresh.v32"] as? String
        let run = context["AIS.logRun.v35"] as? String
        Task { @MainActor in ExerciseStore.shared.receive(data, echo: echo, watchRun: run) }
    }


    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                             replyHandler: @escaping ([String: Any]) -> Void) {
        guard message["AIS.planCheck.v1"] as? Bool == true else { replyHandler([:]); return }
        Task { @MainActor in replyHandler(ExerciseStore.shared.planReply()) }
    }

    func session(
        _ session: WCSession,
        activationDidCompleteWith activationState:
            WCSessionActivationState,
        error: Error?
    ) {
        DispatchQueue.main.async {
            if error != nil {
                self.watchLink = .unavailable
            } else {
                self.updateConnection()
                ExerciseStore.shared.resume()
                self.requestWatchUpdate()
            }
        }
    }
    func updateConnection() {
        guard WCSession.isSupported() else {
            watchLink = .unavailable
            return
        }
        let session = WCSession.default
        guard session.activationState == .activated else {
            watchLink = .checking
            session.activate()
            return
        }
        if !session.isPaired {
            watchLink = .unpaired
        } else if !session.isWatchAppInstalled {
            watchLink = .needsApp
        } else if session.isReachable {
            watchLink = .reachable
        } else {
            watchLink = .paired
        }
    }
    func sessionReachabilityDidChange(
        _ session: WCSession
    ) {
        DispatchQueue.main.async {
            self.updateConnection()
            self.requestWatchUpdate()
        }
    }
    func sessionWatchStateDidChange(
        _ session: WCSession
    ) {
        DispatchQueue.main.async {
            self.updateConnection()
        }
    }
    func sessionDidBecomeInactive(
        _ session: WCSession
    ) {}
    func sessionDidDeactivate(
        _ session: WCSession
    ) {
        session.activate()
    }
    func session(
        _ session: WCSession,
        didReceive file: WCSessionFile
    ) {
        // Copy immediately because the received
        // file is temporary.
        guard let data = try? Data(
            contentsOf: file.fileURL
        ) else {
            return
        }
        DispatchQueue.main.async {
            self.ensureRecordsLoaded()
            if self.receiveSpecialRecord(data, fromWatch: true) { return }
            let destination = self.folder
                .appendingPathComponent(
                    UUID().uuidString + ".csv"
                )
            do {
                try data.write(
                    to: destination,
                    options: .atomic
                )
                guard let record =
                    Self.parseCSV(destination)
                else {
                    try? FileManager.default.removeItem(
                        at: destination
                    )
                    self.message = "Invalid watch data"
                    return
                }
                if self.sessions.contains(where: {
                    $0.id == record.id
                }) {
                    try? FileManager.default.removeItem(
                        at: destination
                    )
                    self.markWatchReceipt()
                    return
                }
                self.acceptSession(record)
                self.markWatchReceipt()
                self.message = "Watch data received"
                let records = self.sessions
                Task { @MainActor in await ActivityPrompt.evaluate(records) }
            } catch {
                self.message = "Transfer save failed"
            }
        }
    }
}

// MARK: - Separately stored labelled activity validation packets
fileprivate nonisolated struct ReferenceValidationPacket: Identifiable, Sendable {
    struct Reference: Sendable {
        let id: String
        let monitor: String
        let start: Double
        let end: Double
        let label: String
        var expected: Int { Int((end-start)/5) }
    }
    struct Window: Equatable, Sendable {
        let testID: String
        let monitor: String
        let start: Double
        let end: Double
        let reference: String
        let prediction: String
        let score: Double
    }
    let id: String
    let fileURL: URL
    let reference: Reference?
    let windows: [Window]
    static let source = "WISDM_RF_ACCEL_V1"
    static let referenceHeader = "validation_id,monitor_id,start_epoch_s,end_epoch_s,reference_activity,source"
    static let featureNames = ["x","y","z","magnitude"].flatMap { axis in
        ["mean","std","min","max","rms","range"].map { "accel_" + axis + "_" + $0 }
    }
    static let featureHeader = "validation_id,monitor_id,window_start_epoch_s,window_end_epoch_s,reference_activity,predicted_activity,model_score,source," + featureNames.joined(separator: ",")
    static func recognizes(_ data: Data) -> Bool {
        data.starts(with: Data("validation_id,monitor_id,".utf8))
    }
    static func parse(_ data: Data, file: URL) -> Self? {
        guard data.count <= 250_000, let text = String(data: data, encoding: .utf8) else { return nil }
        let lines = text.split(whereSeparator: \.isNewline)
        guard let header = lines.first else { return nil }
        let references = ["Sitting","Standing","Walking"]
        func validTime(_ value: Double) -> Bool {
            value.isFinite && value > 0 && value <= Date().timeIntervalSince1970 + 300 &&
                value.truncatingRemainder(dividingBy: 5) == 0
        }
        if header == referenceHeader {
            guard lines.count == 2 else { return nil }
            let f = lines[1].split(separator: ",", omittingEmptySubsequences: false)
            guard f.count == 6, UUID(uuidString: String(f[0])) != nil, UUID(uuidString: String(f[1])) != nil,
                  let a = Double(f[2]), let b = Double(f[3]), validTime(a), validTime(b), b-a >= 40, b-a <= 170,
                  references.contains(String(f[4])), f[5] == source else { return nil }
            let ref = Reference(id: String(f[0]), monitor: String(f[1]), start: a, end: b, label: String(f[4]))
            return Self(id: "reference-" + ref.id, fileURL: file, reference: ref, windows: [])
        }
        guard header == featureHeader, (2...121).contains(lines.count) else { return nil }
        var result: [Window] = []
        var monitorID: String?
        var previousEnd: Double?
        for line in lines.dropFirst() {
            let f = line.split(separator: ",", omittingEmptySubsequences: false)
            guard f.count == 32, UUID(uuidString: String(f[0])) != nil, UUID(uuidString: String(f[1])) != nil,
                  let a = Double(f[2]), let b = Double(f[3]), validTime(a), validTime(b), b-a == 5,
                  previousEnd.map({ a >= $0 }) ?? true,
                  monitorID.map({ $0 == String(f[1]) }) ?? true,
                  references.contains(String(f[4])), ActivitySummary.labels.contains(String(f[5])),
                  let score = Double(f[6]), score.isFinite, (0...1).contains(score), f[7] == source,
                  f.dropFirst(8).allSatisfy({ Double($0)?.isFinite == true }) else { return nil }
            monitorID = String(f[1])
            previousEnd = b
            result.append(Window(testID: String(f[0]), monitor: String(f[1]), start: a, end: b,
                                 reference: String(f[4]), prediction: String(f[5]), score: score))
        }
        guard let first = result.first else { return nil }
        return Self(id: "features-" + first.monitor + "-" + String(Int64(first.start)), fileURL: file,
                    reference: nil, windows: result)
    }
}

// MARK: - Night estimates and watch-reported brace diary
// Both formats are independent of activity CSVs. Missing time is never a label.
fileprivate nonisolated struct NightEpoch: Hashable, Sendable {
    let start: Int64
    let nightStart: Int64
    let nightEnd: Int64
    let brace: String
    let state: String
}

fileprivate nonisolated struct NightPacket: Sendable {
    static let header = "session_id,epoch_start_epoch_s,epoch_end_epoch_s,night_start_epoch_s,night_end_epoch_s,brace_status,predicted_sleep,source"
    let id: String
    let epochs: [NightEpoch]

    static func parse(_ data: Data) -> NightPacket? {
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        let lines = text.split(whereSeparator: \.isNewline)
        guard lines.count > 1, lines.count <= 121, lines.first.map(String.init) == header else { return nil }
        var id: String?
        var previous: Int64?
        var epochs: [NightEpoch] = []
        let now = Date().timeIntervalSince1970
        for row in lines.dropFirst() {
            let f = row.split(separator: ",", omittingEmptySubsequences: false)
            guard f.count == 8, f[0].hasPrefix("auto-night-"), f[7] == "SLEEP_ACCEL_RF_V1",
                  let a = Int64(f[1]), let b = Int64(f[2]), let s = Int64(f[3]), let e = Int64(f[4]),
                  s > 0, a >= s, b <= e, e > s, Double(e) <= now+26*3600,
                  e-s <= 25*3600, b >= a, b-a == 30, a % 30 == 0,
                  Double(b) <= now + 300, previous.map({ a >= $0 }) ?? true,
                  ["Wearing","Not Wearing","Not specified","Transition"].contains(String(f[5])),
                  ["Sleep","Wake"].contains(String(f[6])) else { return nil }
            let packetID = String(f[0])
            let parts = packetID.split(separator: "-")
            guard parts.count == 8,
                  UUID(uuidString: parts[2...6].joined(separator: "-")) != nil,
                  let chunk = Int64(parts[7]), chunk > 0, a >= chunk, a-chunk < 900 else { return nil }
            if let id, id != packetID { return nil }
            if let first = epochs.first, first.nightStart != s || first.nightEnd != e { return nil }
            id = packetID
            previous = b
            epochs.append(NightEpoch(start: a, nightStart: s, nightEnd: e, brace: String(f[5]), state: String(f[6])))
        }
        guard let id else { return nil }
        return NightPacket(id: id, epochs: epochs)
    }
}

fileprivate nonisolated struct NightSummary: Identifiable, Sendable {
    let epochs: [NightEpoch]
    let nightStart: Int64
    let nightEnd: Int64
    var id: String { "\(nightStart)-\(nightEnd)" }
    var start: Date { Date(timeIntervalSince1970: Double(nightStart)) }
    var end: Date { Date(timeIntervalSince1970: Double(nightEnd)) }
    var planned: Double { Double(nightEnd-nightStart) }
    var analyzed: Double { Double(epochs.count)*30 }
    var sleep: Double { Double(epochs.filter { $0.state == "Sleep" }.count)*30 }
    var awake: Double { analyzed-sleep }
    var missing: Double { max(0, planned-analyzed) }
    var complete: Bool { end <= Date() }
    func analyzed(brace: String) -> Double { Double(epochs.filter { $0.brace == brace }.count)*30 }
    func sleep(brace: String) -> Double { Double(epochs.filter { $0.brace == brace && $0.state == "Sleep" }.count)*30 }

    static func summarize(_ packets: [NightPacket]) -> [NightSummary] {
        var byEpoch: [Int64: NightEpoch] = [:]
        var conflicts = Set<Int64>()
        for item in packets.flatMap(\.epochs) {
            if let old = byEpoch[item.start], old != item { conflicts.insert(item.start) }
            else { byEpoch[item.start] = item }
        }
        let valid = byEpoch.filter { !conflicts.contains($0.key) }.map { $0.value }
        return Dictionary(grouping: valid) { "\($0.nightStart)-\($0.nightEnd)" }.values.compactMap { values -> NightSummary? in
            guard let first = values.first else { return nil }
            return NightSummary(epochs: values.sorted { $0.start < $1.start },
                                nightStart: first.nightStart, nightEnd: first.nightEnd)
        }.sorted { $0.nightEnd > $1.nightEnd }
    }
}

fileprivate nonisolated struct WatchBraceEvent: Sendable {
    static let header = "event_id,monitor_id,event_epoch_s,brace_status,authorized_until_epoch_s,source"
    let id: String
    let monitorID: String
    let time: Date
    let setting: String
    let limit: Date

    static func parse(_ data: Data) -> WatchBraceEvent? {
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        let lines = text.split(whereSeparator: \.isNewline)
        guard lines.count == 2, lines.first.map(String.init) == header else { return nil }
        let f = lines[1].split(separator: ",", omittingEmptySubsequences: false)
        guard f.count == 6, UUID(uuidString: String(f[0])) != nil, UUID(uuidString: String(f[1])) != nil,
              let t = Double(f[2]), let end = Double(f[4]), t.isFinite, end.isFinite,
              t > 0, end >= t, end-t <= 12*3600+1, t <= Date().timeIntervalSince1970+300,
              ["Wearing","Not Wearing","Not specified"].contains(String(f[3])), f[5] == "BRACE_SELF_REPORT_V1" else { return nil }
        return WatchBraceEvent(id: String(f[0]), monitorID: String(f[1]), time: Date(timeIntervalSince1970: t),
                               setting: String(f[3]), limit: Date(timeIntervalSince1970: end))
    }
}
fileprivate nonisolated struct WatchBraceInterval: Identifiable, Sendable {
    let id: String
    let start: Date
    let end: Date
    var seconds: Double { end.timeIntervalSince(start) }

    static func closed(_ events: [WatchBraceEvent]) -> [WatchBraceInterval] {
        var seen = Set<String>()
        let unique = events.filter { seen.insert($0.id).inserted }
        var intervals: [WatchBraceInterval] = []
        for group in Dictionary(grouping: unique, by: \.monitorID).values {
            let ordered = group.sorted { $0.time < $1.time }
            guard ordered.count > 1 else { continue }
            for i in 0..<(ordered.count-1) {
                let a = ordered[i], b = ordered[i+1]
                // Do not assume wear after the authorization expires, after
                // an unclosed event, or from a conflicting duplicate timestamp.
                guard a.setting == "Wearing", b.setting != "Wearing",
                      b.time > a.time, b.time <= a.limit, b.time <= Date(),
                      (i == 0 || ordered[i-1].time < a.time),
                      (i+2 == ordered.count || ordered[i+2].time > b.time) else { continue }
                intervals.append(WatchBraceInterval(id: a.id, start: a.time, end: b.time))
            }
        }
        let sorted = intervals.sorted { $0.start < $1.start }
        return sorted.enumerated().compactMap { i, item in
            let overlaps = sorted.enumerated().contains { j, other in
                i != j && item.start < other.end && item.end > other.start
            }
            return overlaps ? nil : item
        }.reversed().map { $0 }
    }
}

private struct NightInsightCard: View {
    let report: NightSummary?
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Sleep & your brace", systemImage: "moon.stars.fill")
                .font(.headline).foregroundStyle(.indigo)
            if let report {
                Text(report.end.formatted(date: .abbreviated, time: .omitted) + (report.complete ? " · Night estimate" : " · In progress"))
                    .font(.caption).foregroundStyle(.secondary)
                Text(lifestyleTime(report.sleep))
                    .font(.system(.largeTitle, design: .rounded).bold()).monospacedDigit()
                Text("Estimated asleep in recorded periods").font(.subheadline).foregroundStyle(.secondary)
                GeometryReader { proxy in
                    HStack(spacing: 0) {
                        Rectangle().fill(Color.indigo).frame(width: proxy.size.width * CGFloat(report.sleep/report.planned))
                        Rectangle().fill(Color.orange).frame(width: proxy.size.width * CGFloat(report.awake/report.planned))
                        Rectangle().fill(Color.gray.opacity(0.18))
                    }
                }.frame(height: 12).clipShape(Capsule())
                HStack {
                    Label(lifestyleTime(report.awake) + " awake", systemImage: "circle.fill").foregroundStyle(.orange)
                    Spacer()
                    Text(lifestyleTime(report.missing) + " not analyzed").foregroundStyle(.secondary)
                }.font(.caption)
                Text(lifestyleTime(report.analyzed) + " / " + lifestyleTime(report.planned) + " planned hours analyzed")
                    .font(.caption.weight(.medium))
                if report.analyzed(brace: "Wearing") > 0 || report.analyzed(brace: "Not Wearing") > 0 {
                    Divider()
                    braceRow("With brace", setting: "Wearing", report: report)
                    braceRow("Without brace", setting: "Not Wearing", report: report)
                }
            } else {
                Text("No night estimate yet").font(.title3.bold())
                Text("Enable Night in watch Schedule. Reopen at bedtime and waking.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Text("Motion estimate, not sleep quality. Quiet wake or an unworn watch can look like sleep. Brace: self-reported.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }
    private func braceRow(_ title: String, setting: String, report: NightSummary) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.subheadline.weight(.semibold))
            if report.analyzed(brace: setting) > 0 {
                Text(lifestyleTime(report.sleep(brace: setting)) + " estimated sleep · " + lifestyleTime(report.analyzed(brace: setting)) + " analyzed")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text("No known brace status for this context").font(.caption).foregroundStyle(.secondary)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct NightHistoryView: View {
    @ObservedObject var manager: ResearchManager
    @State private var confirmDelete = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if manager.nights.isEmpty { NightInsightCard(report: nil) }
                ForEach(manager.nights) { NightInsightCard(report: $0) }
                if !manager.nights.isEmpty {
                    Button("Delete received night estimates", role: .destructive) { confirmDelete = true }
                        .font(.subheadline)
                }
                NavigationLink("Analyze a previously saved motion recording") {
                    RestAnalysisView(manager: manager, demo: false)
                }.font(.subheadline)
            }.padding()
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Sleep estimates")
        .refreshable { manager.loadSessions() }
        .confirmationDialog("Delete night estimates from this iPhone?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete received estimates", role: .destructive) { manager.deleteNightEstimates() }
        } message: {
            Text("This removes automatic night estimates on the iPhone. Original watch data and separately saved manual sleep estimates remain.")
        }
    }
}

// MARK: - Optional model-based feedback (delayed after watch sync)
// Threshold is a personal reminder preference, not a clinical target.
@MainActor
private enum ActivityPrompt {
    nonisolated static let enabledKey = "AISLifestyle.ActivityPrompt.enabled"
    nonisolated static let minutesKey = "AISLifestyle.ActivityPrompt.minutes"
    private static let sentKey = "AISLifestyle.ActivityPrompt.lastSent"
    private static let lastRunKey = "AISLifestyle.ActivityPrompt.lastRun"
    private static var pending = false
    nonisolated static let id = "AISLifestyle.ActivityPrompt.recentSitting"

    static func evaluate(_ sessions: [ResearchSession]) async {
        let defaults = UserDefaults.standard
        guard !QuietPolicy.load().blocks(), defaults.bool(forKey: enabledKey), !pending else { return }
        pending = true
        defer { pending = false }
        let minutes = defaults.integer(forKey: minutesKey)
        let threshold = [30,45,60,90].contains(minutes) ? minutes : 45
        let now = Date()
        let recent = sessions.filter { $0.isPassive && !$0.simulated }.flatMap(\.passiveWindows)
            .filter { $0.end <= now && $0.end > now.addingTimeInterval(-3*3600) }
        var byTime: [Date: PassiveActivityWindow] = [:]
        var conflicts = Set<Date>()
        for window in recent {
            if let old = byTime[window.start],
               old.label != window.label || old.monitorID != window.monitorID { conflicts.insert(window.start) }
            else { byTime[window.start] = window }
        }
        let sorted = byTime.filter { !conflicts.contains($0.key) }.map { $0.value }.sorted { $0.end > $1.end }
        guard let latest = sorted.first, latest.label == "Sitting", latest.score >= 0.60,
              now.timeIntervalSince(latest.end) <= 20*60,
              now.timeIntervalSince1970 - defaults.double(forKey: sentKey) >= 90*60 else { return }
        var start = latest.start
        for window in sorted.dropFirst() {
            guard window.end == start, window.label == "Sitting", window.score >= 0.60, window.monitorID == latest.monitorID else { break }
            start = window.start
        }
        guard latest.end.timeIntervalSince(start) >= Double(threshold)*60 else { return }
        let run = latest.monitorID + "-" + String(Int64(start.timeIntervalSince1970))
        guard defaults.string(forKey: lastRunKey) != run else { return }
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard !QuietPolicy.load().blocks(), defaults.bool(forKey: enabledKey), settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
        let content = UNMutableNotificationContent()
        content.title = "A moment for your routine"
        content.body = "A moment for yourself, whenever it suits you."
        content.sound = .default
        do {
            try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
            if QuietPolicy.load().blocks() || !defaults.bool(forKey: enabledKey) {
                center.removePendingNotificationRequests(withIdentifiers: [id])
                center.removeDeliveredNotifications(withIdentifiers: [id])
                return
            }
            defaults.set(now.timeIntervalSince1970, forKey: sentKey)
            defaults.set(run, forKey: lastRunKey)
        } catch { }
    }
}

private struct ActivityPromptSettings: View {
    @AppStorage(ActivityPrompt.enabledKey) private var enabled = false
    @AppStorage(ActivityPrompt.minutesKey) private var minutes = 45
    @State private var permissionMessage = ""
    @State private var busy = false
    var body: some View {
        Section("Activity-based reminders") {
            Toggle("Long sitting check-in", isOn: Binding(get: { enabled }, set: { requested in
                if !requested {
                    enabled = false
                    UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [ActivityPrompt.id])
                    UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [ActivityPrompt.id])
                } else {
                    busy = true
                    Task { @MainActor in
                        defer { busy = false }
                        do {
                            let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
                            enabled = granted
                            permissionMessage = granted ? "" : "Notifications are off in iPhone Settings."
                        } catch { permissionMessage = "Unable to enable notifications." }
                    }
                }
            })).disabled(busy)
            if enabled {
                Picker("My sitting interval", selection: $minutes) {
                    ForEach([30,45,60,90], id: \.self) { Text("\($0) min").tag($0) }
                }
            }
            Text("Uses delayed sitting estimates with model score ≥0.60. May miss sitting; not live alerts. Choose your own interval.")
                .font(.caption).foregroundStyle(.secondary)
            if !permissionMessage.isEmpty { Text(permissionMessage).font(.caption).foregroundStyle(.secondary) }
        }
    }
}

private struct RoutineInsightCard: View {
    let summary: BraceAwareDaySummary
    @AppStorage(ActivityPrompt.minutesKey) private var minutes = 45
    var body: some View {
        let threshold = [30,45,60,90].contains(minutes) ? minutes : 45
        VStack(alignment: .leading, spacing: 10) {
            Label("Your routine insight", systemImage: "lightbulb.fill").font(.headline).foregroundStyle(.teal)
            if summary.overall.analyzed == 0 {
                Text("Insights will appear after your watch syncs.").font(.subheadline).foregroundStyle(.secondary)
            } else if summary.wearing.longestSitting >= Double(threshold)*60 {
                Text("Long sitting with your brace").font(.title3.bold())
                Text("Longest brace-on sitting: " + lifestyleTime(summary.wearing.longestSitting) + ". Note any discomfort for your next visit.")
                    .font(.subheadline)
            } else if summary.overall.longestSitting >= Double(threshold)*60 {
                Text("A long sitting spell was detected").font(.title3.bold())
                Text("Longest estimated spell: " + lifestyleTime(summary.overall.longestSitting) + ". Plan breaks that fit your school day and care plan.")
                    .font(.subheadline)
            } else if summary.wearing.analyzed == 0 && summary.notWearing.analyzed > 0 {
                Text("Brace-off activity recorded").font(.title3.bold())
                Text("Log when you put your brace on to compare routines. No change to your prescribed wear schedule is suggested.")
                    .font(.subheadline)
            } else if summary.wearing.analyzed == 0 {
                Text("Add your brace status").font(.title3.bold())
                Text("Use My brace on the watch so activity can be linked to wear.")
                    .font(.subheadline)
            } else {
                Text("Compare your daily routines").font(.title3.bold())
                Text("Add a comfort check-in and review several days of trends. Activity estimates alone cannot assess your brace treatment.")
                    .font(.subheadline)
            }
            NavigationLink { ReminderSettingsView() } label: {
                Label("Personalize reminders", systemImage: "bell")
                    .font(.subheadline.weight(.semibold))
            }
        }.padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }
}

// MARK: - Main App Interface
struct ContentView: View {
    @StateObject private var manager = ResearchManager()
    @ObservedObject private var journal = PatientJournalStore.shared
    @StateObject private var automatic = AutomaticHealthStore()
    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedTab = "Today"
    @AppStorage("AISLifestyleInternalToolsV1") private var internalToolsPreference = false
    @AppStorage("AISLifestyleDemoMode") private var demoPreference = false

    private var internalTools: Bool {
        #if DEBUG
        return internalToolsPreference
        #else
        return false
        #endif
    }

    // Even if the device previously ran a demo, release builds always use real data.
    private var selectedSource: Binding<Bool> {
        Binding(get: { internalTools && demoPreference },
                set: { if internalTools { demoPreference = $0 } })
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            TodayView(manager: manager, journal: journal, demoMode: selectedSource,
                      selectedTab: $selectedTab, showInternalTools: internalTools)
                .tabItem { Label("Today", systemImage: "house") }
                .tag("Today")
            LifestyleTrendsView(manager: manager, journal: journal, demoMode: selectedSource, showInternalTools: internalTools)
                .tabItem { Label("Trends", systemImage: "chart.bar") }
                .tag("Trends")
            PatientJournalView(journal: journal, manager: manager)
                .tabItem { Label("Journal", systemImage: "book.closed") }
                .tag("Journal")
            SettingsView(manager: manager, journal: journal,
                         internalTools: $internalToolsPreference, demoMode: $demoPreference)
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag("Settings")
        }
        .tint(.teal)
        .environmentObject(automatic)
        .environmentObject(manager)
        .accessibilityHidden(scenePhase != .active)
        .overlay {
            if scenePhase != .active {
                Color(uiColor: .systemBackground).ignoresSafeArea()
                    .overlay { Image(systemName: "lock.shield").font(.largeTitle).foregroundStyle(.secondary) }
            }
        }
        .task {
            manager.updateConnection()
            manager.requestWatchUpdate()
            if QuietPolicy.load().scheduled || QuietPolicy.load().paused {
                RoutineSchedule.shared.reconcile()
            }
            await manager.prepareRecords()
            await automatic.refresh()
            await ActivityPrompt.evaluate(manager.sessions)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                manager.updateConnection()
                ExerciseStore.shared.resume()
                manager.requestWatchUpdate()
                Task { await automatic.refresh(); await ActivityPrompt.evaluate(manager.sessions) }
            }
        }
    }
}

// MARK: - Patient-facing daily summaries
private func lifestyleTime(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds >= 0 else { return "—" }
    if seconds == 0 { return "0 min" }
    if seconds < 60 { return "<1 min" }
    let minutes = Int(seconds / 60)
    if minutes < 60 { return "\(minutes) min" }
    let remainder = minutes % 60
    return remainder == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(remainder) min"
}

struct DailyLifestyleSummary: Identifiable {
    let date: Date
    let recordedSeconds: Double
    let durations: [String: Double]
    var id: Date { date }
    var classifiedSeconds: Double { durations.values.reduce(0, +) }
    var movementSeconds: Double {
        durations["Walking", default: 0] + durations["Jogging", default: 0] +
        durations["Stairs", default: 0]
    }
    var sittingSeconds: Double { durations["Sitting", default: 0] }
    var hasPredictions: Bool { classifiedSeconds > 0 }
    var coverage: Double {
        recordedSeconds > 0 ? min(1, classifiedSeconds / recordedSeconds) : 0
    }

    init(date: Date, sessions: [ResearchSession], calendar: Calendar = .current) {
        let start = calendar.startOfDay(for: date)
        let end = calendar.date(byAdding: .day, value: 1, to: start)
            ?? start.addingTimeInterval(86400)
        self.date = start
        var intervals: [(Date, Date)] = []
        var seen = Set<String>()
        for session in sessions where seen.insert(session.id).inserted {
            if session.isPassive {
                for w in session.passiveWindows {
                    let a = max(start, w.start), b = min(end, w.end)
                    if b > a { intervals.append((a,b)) }
                }
            } else if let first = session.samples.first {
                let sessionStart = session.date.addingTimeInterval(-first.time)
                let a = max(start, sessionStart), b = min(end, sessionStart.addingTimeInterval(session.duration))
                if b > a { intervals.append((a,b)) }
            }
        }
        intervals.sort { $0.0 < $1.0 }
        var recorded = 0.0
        var lastEnd: Date?
        for (a,b) in intervals {
            let effectiveStart = max(a, lastEnd ?? a)
            if b > effectiveStart { recorded += b.timeIntervalSince(effectiveStart) }
            lastEnd = max(lastEnd ?? b, b)
        }
        recordedSeconds = recorded
        durations = BraceAwareDaySummary(date: date, sessions: sessions, calendar: calendar).overall.durations
    }
}

private struct LifestyleSourcePicker: View {
    @Binding var demoMode: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Data source", selection: $demoMode) {
                Text("My data").tag(false)
                Text("Demo").tag(true)
            }
            .pickerStyle(.segmented)
            if demoMode {
                Label("Demo preview — not your real activity", systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
    }
}

private struct LifestyleMetricCard: View {
    let title: String
    let value: String
    let detail: String
    let icon: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(tint)
                .frame(width: 38, height: 38)
                .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
            Text(title)
                .font(.subheadline.weight(.medium))
            Text(value)
                .font(.title2.bold())
                .monospacedDigit()
                .minimumScaleFactor(0.7)
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 142, alignment: .topLeading)
        .padding(15)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
    }
}

// MARK: - Brace-aware activity analysis from our independent ML prediction windows
// Brace is the session setting supplied by the wearer, NOT a sensor prediction.
// Never interpret recorded context time as total daily wear time.
private enum BraceRecordingContext: String, CaseIterable {
    case wearing, notWearing, unspecified
    init(setting: String) {
        switch setting.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "wearing", "with brace": self = .wearing
        case "not wearing", "without brace": self = .notWearing
        default: self = .unspecified
        }
    }
    var title: String {
        switch self {
        case .wearing: return "Brace on"
        case .notWearing: return "Brace off"
        case .unspecified: return "Not specified"
        }
    }
}

private struct BraceContextMetrics {
    var durations: [String: Double] = [:]
    var longestSitting: Double = 0
    var transitionsFromSitting = 0
    var lowerScoreSeconds = 0.0
    var analyzed: Double { durations.values.reduce(0, +) }
    var sitting: Double { durations["Sitting", default: 0] }
    var movement: Double {
        durations["Walking", default: 0] + durations["Jogging", default: 0] + durations["Stairs", default: 0]
    }
    var sittingShare: Double? { analyzed > 0 ? sitting / analyzed : nil }
    var movementShare: Double? { analyzed > 0 ? movement / analyzed : nil }
}

private struct BraceAwareDaySummary {
    private struct Window {
        let sessionID: String
        let marker: Int
        let context: BraceRecordingContext
        let label: String
        let start: Date
        let end: Date
        let canFollowPrevious: Bool
        let score: Double
    }
    let date: Date
    private(set) var overall = BraceContextMetrics()
    private(set) var groups: [BraceRecordingContext: BraceContextMetrics] = [:]
    private(set) var skippedOverlappingWindows = 0
    private(set) var conflictingBraceWindows = 0
    var wearing: BraceContextMetrics { groups[.wearing] ?? BraceContextMetrics() }
    var notWearing: BraceContextMetrics { groups[.notWearing] ?? BraceContextMetrics() }
    var unknown: BraceContextMetrics { groups[.unspecified] ?? BraceContextMetrics() }

    init(date: Date, sessions: [ResearchSession], confirmedWear: [BraceWearEntry] = [],
         calendar: Calendar = .current) {
        let dayStart = calendar.startOfDay(for: date)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86400)
        self.date = dayStart
        var seen = Set<String>()
        var candidates: [Window] = []
        let movingLabels = Set(["Walking", "Jogging", "Stairs", "Standing"])
        // Only completed manual diary intervals can provide positive wear evidence.
        // No entry (or an active timer) does not imply that the brace was off.
        let diary = confirmedWear.filter { $0.end > dayStart && $0.start < dayEnd }
            .sorted { $0.start < $1.start }
        func attributedContext(_ setting: BraceRecordingContext, from a: Date, to b: Date) -> (BraceRecordingContext, Bool) {
            var coveredUntil = a
            var overlaps = false
            for record in diary {
                if record.end <= a { continue }
                if record.start >= b { break }
                overlaps = true
                if record.start <= coveredUntil {
                    coveredUntil = max(coveredUntil, min(record.end, b))
                }
            }
            if setting == .notWearing && overlaps { return (.unspecified, true) }
            if setting == .unspecified && coveredUntil >= b { return (.wearing, false) }
            return (setting, false)
        }

        for session in sessions {
            guard seen.insert(session.id).inserted, session.supportsPredictionWindows else { continue }
            // Explicit old manual research tests are separate from daily lifestyle summaries.
            if !session.isPassive && !session.simulated && ActivitySummary.labels.contains(session.activity) { continue }
            if session.isPassive {
                for w in session.passiveWindows {
                    let a = max(dayStart, w.start), b = min(dayEnd, w.end)
                    guard b > a else { continue }
                    let context: (BraceRecordingContext, Bool) = w.brace == "Transition"
                        ? (.unspecified, true) : attributedContext(BraceRecordingContext(setting: w.brace), from: a, to: b)
                    if context.1 { conflictingBraceWindows += 1 }
                    // The absolute 5s grid provides continuity across separately
                    // transferred chunks of the same authorized collection period.
                    candidates.append(Window(sessionID: "passive-" + w.monitorID,
                         marker: Int(w.start.timeIntervalSince1970 / 5), context: context.0,
                         label: w.label, start: a, end: b, canFollowPrevious: true, score: w.score))
                }
                continue
            }
            guard let first = session.samples.first else { continue }
            let sessionStart = session.date.addingTimeInterval(-first.time)
            guard sessionStart < dayEnd, sessionStart.addingTimeInterval(session.duration) > dayStart else { continue }
            let context = BraceRecordingContext(setting: session.brace)
            var previousRaw: Double?
            var previousMarker: Double?
            var gapSinceMarker = false
            var markerIndex = 0

            for sample in session.samples {
                if let previousRaw {
                    let gap = sample.time - previousRaw
                    // Physical sensor inference resets on missing samples. Elapsed-time
                    // gaps in exported rows provide an additional conservative check.
                    if gap <= 0 || gap > 0.30 { gapSinceMarker = true }
                }
                previousRaw = sample.time
                guard sample.newPredictionWindow else { continue }
                markerIndex += 1
                let canFollow: Bool
                if let previousMarker {
                    let delta = sample.time - previousMarker
                    canFollow = !gapSinceMarker && abs(delta - ActivitySummary.windowSeconds) <= 0.30
                } else {
                    canFollow = false
                }
                previousMarker = sample.time
                gapSinceMarker = false

                guard let label = sample.predictedActivity, ActivitySummary.labels.contains(label),
                      let score = sample.modelScore, score.isFinite, (0...1).contains(score) else { continue }
                let windowEnd = sessionStart.addingTimeInterval(sample.time)
                let windowStart = windowEnd.addingTimeInterval(-ActivitySummary.windowSeconds)
                let a = max(dayStart, max(session.date, windowStart))
                let b = min(dayEnd, windowEnd)
                guard b > a else { continue }
                let attributed = attributedContext(context, from: a, to: b)
                if attributed.1 { conflictingBraceWindows += 1 }
                candidates.append(Window(sessionID: session.id, marker: markerIndex, context: attributed.0, label: label,
                                         start: a, end: b, canFollowPrevious: canFollow, score: score))
            }
        }

        // Preserve chronological order. Distinct overlapping sessions cannot both
        // contribute to the same instant, especially if brace settings conflict.
        // Small endpoint jitter within one session is clipped, not double counted.
        candidates.sort {
            if $0.start == $1.start {
                if $0.end == $1.end { return $0.sessionID < $1.sessionID }
                return $0.end < $1.end
            }
            return $0.start < $1.start
        }
        var previous: Window?
        var sittingRun = 0.0
        var groupSittingRun = 0.0
        for candidate in candidates {
            var start = candidate.start
            if let prior = previous, start < prior.end {
                let overlap = prior.end.timeIntervalSince(start)
                guard prior.sessionID == candidate.sessionID && overlap <= 0.30 else {
                    skippedOverlappingWindows += 1
                    continue
                }
                start = prior.end
            }
            let span = candidate.end.timeIntervalSince(start)
            guard span > 0 else { continue }
            let adjacent: Bool
            if let prior = previous {
                adjacent = candidate.sessionID == prior.sessionID &&
                    candidate.marker == prior.marker + 1 && candidate.canFollowPrevious &&
                    abs(start.timeIntervalSince(prior.end)) <= 0.30
            } else { adjacent = false }

            var group = groups[candidate.context] ?? BraceContextMetrics()
            overall.durations[candidate.label, default: 0] += span
            group.durations[candidate.label, default: 0] += span
            // A descriptive model-score threshold only; not calibrated confidence.
            if candidate.score < 0.60 {
                overall.lowerScoreSeconds += span
                group.lowerScoreSeconds += span
            }
            if candidate.label == "Sitting" {
                sittingRun = adjacent && previous?.label == "Sitting" ? sittingRun + span : span
                overall.longestSitting = max(overall.longestSitting, sittingRun)
                groupSittingRun = adjacent && previous?.label == "Sitting" && previous?.context == candidate.context
                    ? groupSittingRun + span : span
                group.longestSitting = max(group.longestSitting, groupSittingRun)
            } else {
                if adjacent, previous?.label == "Sitting", movingLabels.contains(candidate.label) {
                    overall.transitionsFromSitting += 1
                    if previous?.context == candidate.context { group.transitionsFromSitting += 1 }
                }
                sittingRun = 0
                groupSittingRun = 0
            }
            groups[candidate.context] = group
            previous = candidate
        }
    }
}

private func contextTime(_ value: Double, in metrics: BraceContextMetrics) -> String {
    metrics.analyzed > 0 ? lifestyleTime(value) : "—"
}
private func contextPercent(_ value: Double?) -> String {
    value.map { ($0 * 100).formatted(.number.precision(.fractionLength(0))) + "%" } ?? "—"
}

private struct PassiveCoverageCard: View {
    let sessions: [ResearchSession]
    let date: Date
    let lastReceived: Date?
    var body: some View {
        let start = Calendar.current.startOfDay(for: date)
        let end = Calendar.current.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86400)
        let intervals = sessions.filter { $0.isPassive && !$0.simulated }.flatMap(\.passiveWindows)
            .filter { $0.end > start && $0.start < end }
        let uniqueStarts = Set(intervals.map(\.start))
        let seconds = uniqueStarts.reduce(0.0) { total, a in
            total + max(0, min(end, a.addingTimeInterval(5)).timeIntervalSince(max(start, a)))
        }
        VStack(alignment: .leading, spacing: 7) {
            Label("Watch activity", systemImage: "applewatch")
                .font(.headline).foregroundStyle(.teal)
            Text(seconds > 0 ? lifestyleTime(seconds) + " analyzed today" : "Waiting for today's results")
                .font(.title3.weight(.semibold))
            if let last = intervals.map(\.end).max() {
                Text("Motion analyzed through " + last.formatted(date: .omitted, time: .shortened))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let lastReceived {
                Text("Last watch file: " + lastReceived.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Text("Updates automatically when the system allows. Missing intervals remain unknown.")
                .font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}

private struct AISActivityInsightsCard: View {
    let summary: BraceAwareDaySummary
    var body: some View {
        let metrics = summary.overall
        VStack(alignment: .leading, spacing: 12) {
            Label("Daily activity", systemImage: "chart.bar.xaxis")
                .font(.headline).foregroundStyle(.teal)
            if metrics.analyzed > 0 {
                HStack(spacing: 9) {
                    tile("Est. sitting", metrics.sitting, .orange, "chair.lounge")
                    tile("Active movement", metrics.movement, .teal, "figure.walk")
                }
                let remaining = max(0, metrics.analyzed - metrics.sitting - metrics.movement)
                GeometryReader { proxy in
                    HStack(spacing: 0) {
                        Rectangle().fill(.orange).frame(width: proxy.size.width * CGFloat(metrics.sitting/metrics.analyzed))
                        Rectangle().fill(.teal).frame(width: proxy.size.width * CGFloat(metrics.movement/metrics.analyzed))
                        Rectangle().fill(Color.secondary.opacity(0.25))
                    }
                }.frame(height: 9).clipShape(Capsule())
                    .accessibilityLabel("Distribution of model estimates")
                LabeledContent("Standing / other estimate", value: lifestyleTime(remaining))
                    .font(.subheadline)
                DisclosureGroup("Details & reliability") {
                    VStack(alignment: .leading, spacing: 8) {
                        LabeledContent("Longest estimated sitting", value: lifestyleTime(metrics.longestSitting))
                        LabeledContent("Estimated activity transitions", value: String(metrics.transitionsFromSitting))
                        LabeledContent("Standing estimate", value: lifestyleTime(metrics.durations["Standing", default: 0]))
                        LabeledContent("Other estimate", value: lifestyleTime(metrics.durations["Other", default: 0]))
                        LabeledContent("Lower-score predictions", value: contextPercent(metrics.lowerScoreSeconds/metrics.analyzed))
                        Text("Model scores below 0.60 are flagged for review, not a calibrated accuracy measure. Transitions and spells use adjacent 5-second model estimates.")
                            .font(.caption).foregroundStyle(.secondary)
                        if summary.skippedOverlappingWindows > 0 {
                            Text("Overlapping intervals excluded.").font(.caption).foregroundStyle(.secondary)
                        }
                    }.font(.subheadline).padding(.top, 8)
                }.font(.subheadline)
                Text("Based on " + lifestyleTime(metrics.analyzed) + " analyzed, not the whole day. Wrist motion can confuse sitting and standing.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text("Waiting for activity estimates from your watch.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
    }
    private func tile(_ title: String, _ value: Double, _ tint: Color, _ icon: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon).font(.caption.weight(.medium)).foregroundStyle(tint)
            Text(lifestyleTime(value)).font(.title2.bold()).monospacedDigit().minimumScaleFactor(0.7)
        }.frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .padding(12).background(tint.opacity(0.09), in: RoundedRectangle(cornerRadius: 14))
    }
}

private struct BraceContextInsightsCard: View {
    let summary: BraceAwareDaySummary
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Label("Life with your brace", systemImage: "figure.stand")
                .font(.headline)
                .foregroundStyle(.indigo)
            if summary.wearing.analyzed > 0 {
                HStack(spacing: 10) {
                    metric("Est. sitting with brace", contextTime(summary.wearing.sitting, in: summary.wearing), .orange)
                    metric("Active with brace", contextTime(summary.wearing.movement, in: summary.wearing), .teal)
                }
                LabeledContent("Brace-on activity analyzed", value: lifestyleTime(summary.wearing.analyzed))
                    .font(.subheadline)
            } else {
                Text("No brace-on activity analyzed yet.").font(.subheadline.weight(.medium))
                Text("Log wear with My brace on your watch.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if summary.wearing.analyzed > 0 || summary.notWearing.analyzed > 0 {
                Divider()
                Text("Brace on & off").font(.subheadline.weight(.semibold))
                comparison(.wearing, metrics: summary.wearing)
                comparison(.notWearing, metrics: summary.notWearing)
            }
            if summary.unknown.analyzed > 0 {
                Text("Brace status not specified: " + lifestyleTime(summary.unknown.analyzed) + " analyzed.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if summary.conflictingBraceWindows > 0 {
                Text("Conflicting or changing brace status is unknown.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Text("Self-reported brace. Analyzed time only; coverage varies.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(16)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
    }
    private func metric(_ title: String, _ value: String, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(value).font(.title2.bold()).monospacedDigit().foregroundStyle(tint)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 76, alignment: .topLeading)
        .background(tint.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
    }

    private func comparison(_ context: BraceRecordingContext, metrics: BraceContextMetrics) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(context.title).font(.subheadline.weight(.medium))
                Spacer()
                Text(metrics.analyzed > 0 ? lifestyleTime(metrics.analyzed) + " analyzed" : "No analyzed data")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if metrics.analyzed > 0 {
                GeometryReader { proxy in
                    let total = metrics.analyzed
                    HStack(spacing: 0) {
                        Rectangle().fill(Color.orange)
                            .frame(width: proxy.size.width * CGFloat(metrics.sitting / total))
                        Rectangle().fill(Color.teal)
                            .frame(width: proxy.size.width * CGFloat(metrics.movement / total))
                        Rectangle().fill(Color.gray.opacity(0.2))
                    }
                }
                .frame(height: 9)
                .clipShape(Capsule())
                HStack(spacing: 12) {
                    Text("Est. sitting " + lifestyleTime(metrics.sitting)).foregroundStyle(.orange)
                    Text("Active " + lifestyleTime(metrics.movement)).foregroundStyle(.teal)
                }
                .font(.caption)
                Text("Remainder: standing / other").font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}

private struct BraceContextWeekCard: View {
    let today: Date
    let sessions: [ResearchSession]
    let confirmedWear: [BraceWearEntry]
    private var dates: [Date] {
        (0..<7).reversed().compactMap { Calendar.current.date(byAdding: .day, value: -$0, to: today) }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Activity while wearing a brace", systemImage: "figure.walk")
                .font(.headline).foregroundStyle(.indigo)
            ForEach(dates, id: \.self) { day in
                let summary = BraceAwareDaySummary(date: day, sessions: sessions, confirmedWear: confirmedWear)
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                            .font(.subheadline.weight(.medium))
                        Spacer()
                        Text(summary.wearing.analyzed > 0 ? lifestyleTime(summary.wearing.analyzed) + " analyzed" : "No brace-on data")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if summary.wearing.analyzed > 0 {
                        HStack {
                            Label(contextTime(summary.wearing.sitting, in: summary.wearing), systemImage: "chair.lounge")
                                .foregroundStyle(.orange)
                            Spacer()
                            Label(contextTime(summary.wearing.movement, in: summary.wearing), systemImage: "figure.walk")
                                .foregroundStyle(.teal)
                        }
                        .font(.subheadline)
                        Text("Longest sitting spell: " + contextTime(summary.wearing.longestSitting, in: summary.wearing))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                if day != dates.last { Divider() }
            }
            Text("Brace status: watch or confirmed diary. Missing days are not zero.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(16)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }
}

// MARK: - Read-only Apple Health integration
// This source is independent of our WISDM/Sleep-Accel models.
// Apple Health may include Watch, iPhone, other devices or manually entered values.
private nonisolated struct AutomaticHealthDay: Sendable {
    var steps: Double? = nil
    var exerciseMinutes: Double? = nil
    var distanceMeters: Double? = nil
    var sleepSeconds: Double? = nil
    var hasAny: Bool { steps != nil || exerciseMinutes != nil || distanceMeters != nil || sleepSeconds != nil }
}

private nonisolated struct HealthSleepInterval: Sendable {
    let start: Date
    let end: Date
}

// Union of asleep intervals within a reporting window; overlapping stages or sources
// cannot increase total time twice. Awake/in-bed samples alone are not sleep.
private nonisolated enum AppleHealthRead {
    static func sleepTotal(_ intervals: [HealthSleepInterval], start: Date, end: Date) -> Double? {
        guard end > start else { return nil }
        let clipped = intervals.compactMap { interval -> HealthSleepInterval? in
            let a = max(interval.start, start)
            let b = min(interval.end, end)
            return b > a ? HealthSleepInterval(start: a, end: b) : nil
        }.sorted { $0.start < $1.start }
        guard let first = clipped.first else { return nil }
        var mergedStart = first.start
        var mergedEnd = first.end
        var total: Double = 0
        for interval in clipped.dropFirst() {
            if interval.start <= mergedEnd {
                mergedEnd = max(mergedEnd, interval.end)
            } else {
                total += mergedEnd.timeIntervalSince(mergedStart)
                mergedStart = interval.start
                mergedEnd = interval.end
            }
        }
        total += mergedEnd.timeIntervalSince(mergedStart)
        return total
    }

    // Collection queries let HealthKit aggregate across its sources. No summation
    // of the independent source totals, which can count the same movement twice.
    static func dailyTotals(store: HKHealthStore, type: HKQuantityType,
                            unit: HKUnit, start: Date, end: Date) async throws -> [Date: Double] {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<[Date: Double], Error>) in
            let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: [])
            var components = DateComponents()
            components.day = 1
            let query = HKStatisticsCollectionQuery(quantityType: type, quantitySamplePredicate: predicate,
                options: .cumulativeSum, anchorDate: start, intervalComponents: components)
            query.initialResultsHandler = { _, collection, error in
                if let error {
                    let e = error as NSError
                    if e.domain == HKErrorDomain && e.code == HKError.Code.errorNoData.rawValue {
                        continuation.resume(returning: [:])
                    } else {
                        continuation.resume(throwing: error)
                    }
                    return
                }
                var values: [Date: Double] = [:]
                collection?.enumerateStatistics(from: start, to: end) { statistic, _ in
                    if let quantity = statistic.sumQuantity() {
                        let value = quantity.doubleValue(for: unit)
                        if value.isFinite && value >= 0 { values[statistic.startDate] = value }
                    }
                }
                continuation.resume(returning: values)
            }
            store.execute(query)
        }
    }

    static func sleepIntervals(store: HKHealthStore, type: HKCategoryType,
                               start: Date, end: Date) async throws -> [HealthSleepInterval] {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<[HealthSleepInterval], Error>) in
            let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: [])
            let query = HKSampleQuery(sampleType: type, predicate: predicate,
                                      limit: HKObjectQueryNoLimit, sortDescriptors: nil) { _, samples, error in
                if let error {
                    let e = error as NSError
                    if e.domain == HKErrorDomain && e.code == HKError.Code.errorNoData.rawValue {
                        continuation.resume(returning: [])
                    } else {
                        continuation.resume(throwing: error)
                    }
                    return
                }
                let asleepValues: Set<Int> = [
                    HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue,
                    HKCategoryValueSleepAnalysis.asleepCore.rawValue,
                    HKCategoryValueSleepAnalysis.asleepDeep.rawValue,
                    HKCategoryValueSleepAnalysis.asleepREM.rawValue
                ]
                let intervals = (samples as? [HKCategorySample] ?? []).compactMap { sample -> HealthSleepInterval? in
                    guard asleepValues.contains(sample.value), sample.endDate > sample.startDate else { return nil }
                    return HealthSleepInterval(start: sample.startDate, end: sample.endDate)
                }
                continuation.resume(returning: intervals)
            }
            store.execute(query)
        }
    }
}

@MainActor
private final class AutomaticHealthStore: ObservableObject {
    @Published private(set) var enabled = UserDefaults.standard.bool(forKey: "AISLifestyleReadAppleHealthV1")
    @Published private(set) var busy = false
    @Published private(set) var days: [Date: AutomaticHealthDay] = [:]
    @Published private(set) var refreshedAt: Date?
    @Published private(set) var message = ""
    private let store = HKHealthStore()
    private var generation = UUID()

    var deviceSupportsHealth: Bool { HKHealthStore.isHealthDataAvailable() }
    private var usageTextConfigured: Bool {
        guard let text = Bundle.main.object(forInfoDictionaryKey: "NSHealthShareUsageDescription") as? String else { return false }
        return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    var anyData: Bool { days.values.contains { $0.hasAny } }
    func day(_ date: Date) -> AutomaticHealthDay? { days[Calendar.current.startOfDay(for: date)] }

    func requestAccess() async {
        guard !busy else { return }
        guard deviceSupportsHealth else {
            message = "Apple Health is not available on this device."
            return
        }
        guard usageTextConfigured else {
            message = "Apple Health access has not been configured in this build."
            return
        }
        guard let steps = HKObjectType.quantityType(forIdentifier: .stepCount),
              let exercise = HKObjectType.quantityType(forIdentifier: .appleExerciseTime),
              let distance = HKObjectType.quantityType(forIdentifier: .distanceWalkingRunning),
              let sleep = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) else {
            message = "The requested Health data types are unavailable."
            return
        }
        busy = true
        let token = UUID()
        generation = token
        let readTypes: Set<HKObjectType> = [steps, exercise, distance, sleep]
        do {
            // The app never writes to Apple Health.
            // Success means the request finished, NOT that read access was granted.
            try await store.requestAuthorization(toShare: [], read: readTypes)
            guard token == generation else { return }
            enabled = true
            UserDefaults.standard.set(true, forKey: "AISLifestyleReadAppleHealthV1")
            busy = false
            await refresh()
        } catch {
            guard token == generation else { return }
            busy = false
            message = "Could not request Health access. Check the app's Health settings and try again."
        }
    }

    func disconnect() {
        generation = UUID()
        busy = false
        enabled = false
        UserDefaults.standard.set(false, forKey: "AISLifestyleReadAppleHealthV1")
        days = [:]
        refreshedAt = nil
        message = "Automatic readings are off in AIS Lifestyle."
    }

    func refresh() async {
        guard enabled, !busy else { return }
        guard deviceSupportsHealth, usageTextConfigured else {
            days = [:]
            refreshedAt = nil
            message = "Apple Health is unavailable or not configured for this build."
            return
        }
        busy = true
        let token = UUID()
        generation = token
        let now = Date()
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let start = calendar.date(byAdding: .day, value: -6, to: today) ?? today
        let dates = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
        var updated = Dictionary(uniqueKeysWithValues: dates.map { ($0, AutomaticHealthDay()) })
        var failures = 0

        let metrics: [(HKQuantityTypeIdentifier, HKUnit, WritableKeyPath<AutomaticHealthDay, Double?>)] = [
            (.stepCount, .count(), \.steps),
            (.appleExerciseTime, .minute(), \.exerciseMinutes),
            (.distanceWalkingRunning, .meter(), \.distanceMeters)
        ]
        for (identifier, unit, field) in metrics {
            guard token == generation && enabled else { return }
            guard let type = HKObjectType.quantityType(forIdentifier: identifier) else { failures += 1; continue }
            do {
                let values = try await AppleHealthRead.dailyTotals(store: store, type: type, unit: unit, start: start, end: now)
                for date in dates {
                    // Prefer calendar day comparison rather than relying on exact
                    // timestamps for daily boundaries returned by HealthKit.
                    let value = values.first(where: { calendar.isDate($0.key, inSameDayAs: date) })?.value
                    var entry = updated[date] ?? AutomaticHealthDay()
                    entry[keyPath: field] = value
                    updated[date] = entry
                }
            } catch { failures += 1 }
        }
        if let sleepType = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) {
            // Define each sleep day as the prior noon to its own noon (local time).
            // Clip the current day at now. This includes any naps in that window.
            let prior = calendar.date(byAdding: .day, value: -1, to: start) ?? start
            let firstNoon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: prior) ?? prior
            do {
                let intervals = try await AppleHealthRead.sleepIntervals(store: store, type: sleepType, start: firstNoon, end: now)
                for date in dates {
                    let previous = calendar.date(byAdding: .day, value: -1, to: date) ?? date
                    let a = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: previous) ?? previous
                    let b = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: date) ?? date
                    var entry = updated[date] ?? AutomaticHealthDay()
                    entry.sleepSeconds = AppleHealthRead.sleepTotal(intervals, start: a, end: min(b, now))
                    updated[date] = entry
                }
            } catch { failures += 1 }
        } else { failures += 1 }

        guard token == generation && enabled else { return }
        days = updated
        refreshedAt = Date()
        busy = false
        if failures > 0 {
            message = "Some Health data could not be read. Missing values remain blank. You can refresh or check permissions."
        } else if !anyData {
            message = "No Health records are available to read yet. Check that activity or sleep is recorded and sharing is allowed."
        } else {
            message = ""
        }
    }
}

private func healthSteps(_ value: Double?) -> String {
    value.map { $0.formatted(.number.precision(.fractionLength(0))) } ?? "—"
}
private func healthExercise(_ value: Double?) -> String {
    value.map { lifestyleTime($0 * 60) } ?? "—"
}
private func healthDistance(_ value: Double?) -> String {
    value.map { ($0 / 1000).formatted(.number.precision(.fractionLength(1))) + " km" } ?? "—"
}

private struct HealthConnectionView: View {
    @EnvironmentObject private var automatic: AutomaticHealthStore
    var body: some View {
        Form {
            Section {
                Label("Automatic activity & sleep", systemImage: "heart.text.clipboard")
                    .font(.headline)
                Text("Read steps, exercise, distance and sleep from Apple Health.")
                Text("Data may come from your Apple Watch, iPhone, another app, or manual entries in Apple Health.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                if automatic.enabled {
                    Label("Automatic reading is on", systemImage: "checkmark.circle")
                        .foregroundStyle(.teal)
                    Button("Refresh now") { Task { await automatic.refresh() } }.disabled(automatic.busy)
                    Button("Review Health access") { Task { await automatic.requestAccess() } }.disabled(automatic.busy)
                    Button("Stop reading Apple Health", role: .destructive) { automatic.disconnect() }
                } else {
                    Button {
                        Task { await automatic.requestAccess() }
                    } label: {
                        Label("Connect Apple Health", systemImage: "heart.fill")
                    }
                    .disabled(automatic.busy || !automatic.deviceSupportsHealth)
                }
                if automatic.busy { ProgressView("Reading Health data…") }
                if let date = automatic.refreshedAt {
                    Text("Last checked " + date.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption).foregroundStyle(.secondary)
                }
                if !automatic.message.isEmpty {
                    Text(automatic.message).font(.footnote).foregroundStyle(.secondary)
                }
                if !automatic.deviceSupportsHealth {
                    Text("HealthKit is not available on this device. Try the iPhone that your watch uses.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            } footer: {
                Text("No data? Check sharing in Health. Individual denied read permissions are not visible to this app.")
            }
            Section("Your privacy") {
                Text("Read-only access. This app refreshes recent summaries when you open it or choose Refresh. Health summaries are held in memory, not copied into your diary or sent automatically. Stopping access here clears the displayed summaries; you can revoke system permissions in Apple Health.")
                Text("Sleep is time recorded as asleep from the previous noon to this day's noon, or to the present time if earlier. Overlapping asleep samples are merged; conflicting records may differ from Apple's Sleep view.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Apple Health")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct AutomaticTodayCard: View {
    @EnvironmentObject private var automatic: AutomaticHealthStore
    let today: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "heart.circle.fill").font(.title2).foregroundStyle(.teal)
                Text("Automatic activity & sleep").font(.headline)
                Spacer()
                NavigationLink { HealthConnectionView() } label: {
                    Text(automatic.enabled ? "Manage" : "Connect")
                        .font(.subheadline.weight(.semibold))
                }
            }
            if automatic.enabled {
                let day = automatic.day(today)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    automaticMetric("Steps today", value: healthSteps(day?.steps), symbol: "figure.walk", tint: .teal)
                    automaticMetric("Exercise today", value: healthExercise(day?.exerciseMinutes), symbol: "figure.run", tint: .orange)
                    automaticMetric("Sleep recorded", value: day?.sleepSeconds.map(lifestyleTime) ?? "—", symbol: "moon.stars.fill", tint: .indigo)
                    automaticMetric("Walking & running distance", value: healthDistance(day?.distanceMeters), symbol: "map", tint: .blue)
                }
                Text("From Apple Health · sleep day ends at noon. No data is shown as —.")
                    .font(.caption).foregroundStyle(.secondary)
                if automatic.busy { ProgressView("Updating…").font(.caption) }
                if !automatic.message.isEmpty { Text(automatic.message).font(.caption).foregroundStyle(.secondary) }
                if let refreshed = automatic.refreshedAt {
                    Text("Checked " + refreshed.formatted(date: .omitted, time: .shortened))
                        .font(.caption2).foregroundStyle(.secondary)
                }
            } else {
                Text("Connect Apple Health for daily activity and sleep summaries.")
                    .font(.subheadline).foregroundStyle(.secondary)
                NavigationLink { HealthConnectionView() } label: {
                    Label("Set up automatic readings", systemImage: "heart.fill")
                        .frame(maxWidth: .infinity, minHeight: 34)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(16)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
    }
    private func automaticMetric(_ title: String, value: String, symbol: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: symbol).foregroundStyle(tint)
            Text(value).font(.title2.bold()).monospacedDigit().minimumScaleFactor(0.65)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 90, alignment: .topLeading)
        .padding(12)
        .background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
    }
}

private struct AutomaticWeekCard: View {
    @EnvironmentObject private var automatic: AutomaticHealthStore
    let today: Date
    let sleepOnly: Bool
    private var dates: [Date] {
        (0..<7).reversed().compactMap { Calendar.current.date(byAdding: .day, value: -$0, to: today) }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(sleepOnly ? "Sleep · Apple Health" : "Activity · Apple Health",
                      systemImage: sleepOnly ? "moon.stars.fill" : "figure.walk")
                    .font(.headline)
                Spacer()
                NavigationLink { HealthConnectionView() } label: { Text(automatic.enabled ? "Manage" : "Connect").font(.caption) }
            }
            if automatic.enabled {
                if automatic.busy { ProgressView("Updating…") }
                ForEach(dates, id: \.self) { date in
                    let info = automatic.day(date)
                    HStack(alignment: .top) {
                        Text(date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                            .font(.subheadline)
                        Spacer()
                        if sleepOnly {
                            Text(info?.sleepSeconds.map(lifestyleTime) ?? "—")
                                .font(.subheadline.weight(.medium)).monospacedDigit()
                        } else {
                            VStack(alignment: .trailing, spacing: 4) {
                                Text(info?.steps.map { healthSteps($0) + " steps" } ?? "— steps")
                                    .font(.subheadline.weight(.medium))
                                Text("Exercise " + healthExercise(info?.exerciseMinutes) + " · " + healthDistance(info?.distanceMeters))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    if date != dates.last { Divider() }
                }
                Text(sleepOnly ? "Asleep time logged during each noon-to-noon sleep day. Missing records are not zero."
                     : "Daily values are read from Apple Health. Exercise minutes are not our model's movement or sitting time.")
                    .font(.caption).foregroundStyle(.secondary)
                if !automatic.message.isEmpty { Text(automatic.message).font(.caption).foregroundStyle(.secondary) }
            } else {
                Text("Connect Apple Health for automatic summaries.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }
}

// MARK: - Patient journal (manual entries, separate from motion data)
private func journalDayKey(_ date: Date) -> String {
    let p = Calendar.current.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", p.year ?? 0, p.month ?? 0, p.day ?? 0)
}

private struct PatientCheckIn: Codable {
    var comfort: Int? = nil
    var energy: Int? = nil
    var mood: Int? = nil
    var pain: Int? = nil
    var contexts: [String] = []
    var note = ""
    var hasContent: Bool {
        comfort != nil || energy != nil || mood != nil || pain != nil ||
        !contexts.isEmpty || !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

private struct BraceWearEntry: Codable, Identifiable {
    let id: UUID
    let start: Date
    let end: Date
    var seconds: Double { max(0, end.timeIntervalSince(start)) }
}

private struct PatientJournalData: Codable {
    var braceEnabled = false
    var prescribedMinutes: Int?
    var activeBraceStart: Date?
    var wear: [BraceWearEntry] = []
    var checkIns: [String: PatientCheckIn] = [:]
}

@MainActor
private final class PatientJournalStore: ObservableObject {
    static let shared = PatientJournalStore()
    private(set) var revision = UUID()
    private var savedBytes: Data?
    func stillCurrent(_ draft: UUID) -> Bool {
        guard draft == revision else {
            errorMessage = "Your journal changed. Close this form and reopen the entry."
            return false
        }
        return true
    }
    @Published private(set) var data = PatientJournalData()
    @Published private(set) var errorMessage: String?
    private var writable = true
    private let url: URL

    init(base: URL = .applicationSupportDirectory) {
        url = base.appendingPathComponent("AISLifestyle", isDirectory: true)
            .appendingPathComponent("PatientJournalV1.json")
        do {
            if let bytes = try readBytes() {
                data = try JSONDecoder().decode(PatientJournalData.self, from: bytes)
                savedBytes = bytes
            }
        } catch {
            writable = false
            errorMessage = "Your journal could not be opened. Restart the app after unlocking your phone."
        }
    }
    private func readBytes() throws -> Data? {
        do { return try Data(contentsOf: url) }
        catch CocoaError.fileReadNoSuchFile { return nil }
    }

    @discardableResult
    private func commit(_ next: PatientJournalData) -> Bool {
        guard writable else { return false }
        do {
            guard try readBytes() == savedBytes else {
                writable = false
                data = PatientJournalData()
                savedBytes = nil
                revision = UUID()
                errorMessage = "The journal changed outside this editor. Reopen the app before editing."
                return false
            }
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            let bytes = try JSONEncoder().encode(next)
            try bytes.write(to: url, options: [.atomic, .completeFileProtection])
            savedBytes = bytes
            revision = UUID()
            data = next
            errorMessage = nil
            return true
        } catch {
            errorMessage = "Unable to save your journal. Your previous entries are unchanged."
            return false
        }
    }

    func checkIn(for date: Date) -> PatientCheckIn? { data.checkIns[journalDayKey(date)] }

    @discardableResult
    func saveCheckIn(_ entry: PatientCheckIn?, for date: Date) -> Bool {
        var next = data
        next.checkIns[journalDayKey(date)] = entry
        return commit(next)
    }

    @discardableResult
    func setBraceEnabled(_ enabled: Bool) -> Bool {
        guard enabled || data.activeBraceStart == nil else {
            errorMessage = "Finish or discard your active timer before hiding the brace diary."
            return false
        }
        var next = data
        next.braceEnabled = enabled
        return commit(next)
    }

    @discardableResult
    func setPrescribedMinutes(_ minutes: Int) -> Bool {
        guard (0...1440).contains(minutes) else { return false }
        var next = data
        next.prescribedMinutes = minutes > 0 ? minutes : nil
        return commit(next)
    }

    @discardableResult
    func startWear(at now: Date = Date()) -> Bool {
        guard data.activeBraceStart == nil else { return false }
        guard !data.wear.contains(where: { $0.start <= now && $0.end > now }) else {
            errorMessage = "A wear entry already covers this time."
            return false
        }
        var next = data
        next.braceEnabled = true
        next.activeBraceStart = now
        return commit(next)
    }

    @discardableResult
    func discardTimer() -> Bool {
        var next = data
        next.activeBraceStart = nil
        return commit(next)
    }

    @discardableResult
    func saveWear(start: Date, end: Date, replacing id: UUID?, finishTimer: Bool) -> Bool {
        guard end > start, end <= Date() else {
            errorMessage = "Choose a start before the end, with both times in the past."
            return false
        }
        guard !finishTimer || data.activeBraceStart != nil else {
            errorMessage = "This timer is no longer active."
            return false
        }
        guard !data.wear.contains(where: { $0.id != id && start < $0.end && end > $0.start }) else {
            errorMessage = "This time overlaps an existing wear entry. Edit that entry instead."
            return false
        }
        if !finishTimer, let active = data.activeBraceStart, end > active {
            errorMessage = "Finish the current timer before recording overlapping time."
            return false
        }
        var next = data
        if let id {
            guard next.wear.contains(where: { $0.id == id }) else {
                errorMessage = "This entry was removed. Reopen the diary."
                return false
            }
            next.wear.removeAll { $0.id == id }
        }
        next.wear.append(BraceWearEntry(id: id ?? UUID(), start: start, end: end))
        next.braceEnabled = true
        if finishTimer { next.activeBraceStart = nil }
        return commit(next)
    }

    @discardableResult
    func removeWear(_ id: UUID) -> Bool {
        var next = data
        next.wear.removeAll { $0.id == id }
        return commit(next)
    }

    // Count only user-confirmed wear intervals, splitting at local midnight.
    // Absence of an entry is unknown, not evidence of non-wear.
    func confirmedWear(on date: Date) -> Double? {
        let cal = Calendar.current
        let start = cal.startOfDay(for: date)
        let end = cal.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86400)
        let overlaps = data.wear.map { max(0, min($0.end, end).timeIntervalSince(max($0.start, start))) }
        let seconds = overlaps.reduce(0, +)
        return seconds > 0 ? seconds : nil
    }

    @discardableResult
    func clearJournal() -> Bool { commit(PatientJournalData()) }
}

private struct JournalErrorView: View {
    @ObservedObject var journal: PatientJournalStore
    var body: some View {
        if let message = journal.errorMessage {
            Label(message, systemImage: "exclamationmark.circle")
                .font(.footnote)
                .foregroundStyle(.orange)
        }
    }
}

private struct PatientCheckInSheet: View {
    @State private var draftRevision: UUID
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var journal: PatientJournalStore
    let day: Date
    @State private var entry: PatientCheckIn
    @State private var confirmDelete = false

    private let contextOptions = ["During class", "Studying", "Walking", "Exercise",
                                  "Wearing my brace", "Trying to sleep", "Social activities", "Other"]

    init(journal: PatientJournalStore, day: Date) {
        _draftRevision = State(initialValue: journal.revision)
        self.journal = journal
        self.day = day
        _entry = State(initialValue: journal.checkIn(for: day) ?? PatientCheckIn())
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(day.formatted(date: .complete, time: .omitted))
                        .font(.subheadline).foregroundStyle(.secondary)
                    Text("How did you feel?")
                        .font(.title2.bold())
                    Text("Answer any of these, or just leave yourself a note.")
                        .foregroundStyle(.secondary)
                }
                Section("How you felt") {
                    scale("Comfort", low: "Uncomfortable", high: "Comfortable", value: $entry.comfort)
                    scale("Energy", low: "Low", high: "High", value: $entry.energy)
                    scale("Mood", low: "Low", high: "Good", value: $entry.mood)
                    Picker("Pain or discomfort", selection: $entry.pain) {
                        Text("Not recorded").tag(Optional<Int>.none)
                        ForEach(0...10, id: \.self) { n in
                            Text(n == 0 ? "0 · None" : n == 10 ? "10 · Worst" : String(n))
                                .tag(Optional(n))
                        }
                    }
                }
                Section("What was happening? (optional)") {
                    ForEach(contextOptions, id: \.self) { name in
                        Button {
                            if entry.contexts.contains(name) { entry.contexts.removeAll { $0 == name } }
                            else { entry.contexts.append(name) }
                        } label: {
                            HStack {
                                Text(name).foregroundStyle(.primary)
                                Spacer()
                                if entry.contexts.contains(name) {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.teal)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(entry.contexts.contains(name) ? .isSelected : [])
                    }
                }
                Section {
                    TextField("What felt difficult or helped today?", text: $entry.note, axis: .vertical)
                        .lineLimit(3...6)
                    if entry.note.count > 2000 {
                        Text("Please keep your note to 2,000 characters or fewer.")
                            .font(.caption).foregroundStyle(.orange)
                    }
                    Text("These notes can help you remember questions for your next care visit.")
                        .font(.caption).foregroundStyle(.secondary)
                } header: { Text("Private note (optional)") }
                JournalErrorView(journal: journal)
                Section {
                    Button {
                        var saved = entry
                        saved.note = saved.note.trimmingCharacters(in: .whitespacesAndNewlines)
                        if journal.stillCurrent(draftRevision), journal.saveCheckIn(saved, for: day) { dismiss() }
                    } label: {
                        Label("Save check-in", systemImage: "checkmark")
                            .frame(maxWidth: .infinity)
                    }
                    .disabled(!entry.hasContent || entry.note.count > 2000)
                    if journal.checkIn(for: day) != nil {
                        Button("Delete this check-in", role: .destructive) { confirmDelete = true }
                    }
                } footer: {
                    Text("This is your personal diary, not a clinical quality-of-life score.")
                }
            }
            .navigationTitle("Daily check-in")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .confirmationDialog("Delete this check-in?", isPresented: $confirmDelete,
                                titleVisibility: .visible) {
                Button("Delete check-in", role: .destructive) {
                    if journal.stillCurrent(draftRevision), journal.saveCheckIn(nil, for: day) { dismiss() }
                }
            }
        }
        .tint(.teal)
    }

    private func scale(_ title: String, low: String, high: String, value: Binding<Int?>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.subheadline.weight(.semibold))
                Spacer()
                if value.wrappedValue != nil {
                    Button("Clear") { value.wrappedValue = nil }
                        .font(.caption).buttonStyle(.borderless)
                }
            }
            HStack(spacing: 6) {
                ForEach(1...5, id: \.self) { n in
                    Button {
                        value.wrappedValue = n
                    } label: {
                        Text(String(n)).font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .foregroundStyle(value.wrappedValue == n ? Color.white : Color.primary)
                            .background(value.wrappedValue == n ? Color.teal : Color(uiColor: .systemGray5),
                                        in: RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("\(title) \(n) of 5")
                    .accessibilityAddTraits(value.wrappedValue == n ? .isSelected : [])
                }
            }
            HStack {
                Text(low)
                Spacer()
                Text(high)
            }.font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}

private struct BraceDraft: Identifiable {
    let id = UUID()
    let existingID: UUID?
    let finishTimer: Bool
    let start: Date
    let end: Date
}

private struct BraceEntrySheet: View {
    @State private var draftRevision: UUID
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var journal: PatientJournalStore
    let draft: BraceDraft
    @State private var started: Date
    @State private var ended: Date
    @State private var confirmDelete = false

    init(journal: PatientJournalStore, draft: BraceDraft) {
        _draftRevision = State(initialValue: journal.revision)
        self.journal = journal
        self.draft = draft
        _started = State(initialValue: draft.start)
        _ended = State(initialValue: draft.end)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Confirm the time you actually wore your brace. You can correct it before saving.")
                        .font(.subheadline)
                    DatePicker("Put on", selection: $started, in: ...Date(), displayedComponents: [.date, .hourAndMinute])
                    DatePicker("Took off", selection: $ended, in: ...Date(), displayedComponents: [.date, .hourAndMinute])
                    LabeledContent("Wear time", value: ended > started ? lifestyleTime(ended.timeIntervalSince(started)) : "—")
                } footer: {
                    Text("Only saved entries count. This is a manual diary, not automatic detection.")
                }
                JournalErrorView(journal: journal)
                Section {
                    Button("Save wear time") {
                        if journal.stillCurrent(draftRevision), journal.saveWear(start: started, end: ended, replacing: draft.existingID,
                                            finishTimer: draft.finishTimer) { dismiss() }
                    }.disabled(ended <= started)
                    if draft.existingID != nil {
                        Button("Delete entry", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .navigationTitle(draft.existingID == nil ? "Log brace wear" : "Edit brace wear")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .confirmationDialog("Delete this wear entry?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete entry", role: .destructive) {
                    if let id = draft.existingID, journal.stillCurrent(draftRevision), journal.removeWear(id) { dismiss() }
                }
            }
        }
        .tint(.teal)
    }
}

private struct BraceTodayCard: View {
    @ObservedObject var journal: PatientJournalStore
    @State private var draft: BraceDraft?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "clock.badge.checkmark").font(.title2).foregroundStyle(.indigo)
                Text("Brace diary").font(.headline)
                Spacer()
                NavigationLink {
                    BraceDiaryView(journal: journal)
                } label: {
                    Text(journal.data.braceEnabled ? "Details" : "Set up")
                        .font(.subheadline.weight(.semibold))
                }
            }
            if journal.data.braceEnabled {
                TimelineView(.periodic(from: Date(), by: 60)) { context in
                    let saved = journal.confirmedWear(on: context.date)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(saved.map(lifestyleTime) ?? "Not logged yet")
                            .font(.title2.bold()).monospacedDigit()
                        Text("Confirmed wear today")
                            .font(.caption).foregroundStyle(.secondary)
                        if let target = journal.data.prescribedMinutes {
                            ProgressView(value: min(1.0, (saved ?? 0) / (Double(target) * 60)))
                                .tint(.indigo)
                            Text("Your care team's target: " + lifestyleTime(Double(target) * 60))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        if let start = journal.data.activeBraceStart {
                            Label("Timer: " + lifestyleTime(max(0, context.date.timeIntervalSince(start))) + " · not saved yet",
                                  systemImage: "timer")
                                .font(.subheadline).foregroundStyle(.indigo)
                        }
                    }
                }
                Button {
                    if let start = journal.data.activeBraceStart {
                        draft = BraceDraft(existingID: nil, finishTimer: true, start: start, end: Date())
                    } else {
                        journal.startWear()
                    }
                } label: {
                    Label(journal.data.activeBraceStart == nil ? "Start wear timer" : "Finish & confirm",
                          systemImage: journal.data.activeBraceStart == nil ? "play.fill" : "checkmark")
                        .frame(maxWidth: .infinity, minHeight: 34)
                }
                .buttonStyle(.borderedProminent)
                .tint(.indigo)
                if journal.data.activeBraceStart == nil {
                    Button("Log earlier wear") {
                        let now = Date()
                        draft = BraceDraft(existingID: nil, finishTimer: false,
                                           start: now, end: now)
                    }
                    .font(.subheadline)
                }
                Text("Missing entries do not mean you did not wear your brace.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text("If you wear a brace, keep track of your own wear time and review it before appointments.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            JournalErrorView(journal: journal)
        }
        .padding(16)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
        .sheet(item: $draft) { BraceEntrySheet(journal: journal, draft: $0) }
    }
}

private struct BraceDiaryView: View {
    @ObservedObject var journal: PatientJournalStore
    @EnvironmentObject private var manager: ResearchManager
    @State private var draft: BraceDraft?
    @State private var discard = false

    var body: some View {
        List {
            Section {
                Toggle("Quick brace logging on Today", isOn: Binding(
                    get: { journal.data.braceEnabled },
                    set: { journal.setBraceEnabled($0) }
                ))
                Picker("Daily wear target", selection: Binding(
                    get: { journal.data.prescribedMinutes ?? 0 },
                    set: { journal.setPrescribedMinutes($0) }
                )) {
                    Text("Not set").tag(0)
                    ForEach(1...48, id: \.self) { step in
                        Text(lifestyleTime(Double(step * 30) * 60)).tag(step * 30)
                    }
                }
            } footer: {
                Text("Enter your prescribed target only. The app does not change it.")
            }
            if !manager.watchBraceIntervals.isEmpty {
                Section {
                    ForEach(manager.watchBraceIntervals.filter { item in
                        !journal.data.wear.contains { $0.start < item.end && $0.end > item.start }
                    }.prefix(30)) { item in
                        Button {
                            draft = BraceDraft(existingID: nil, finishTimer: false, start: item.start, end: item.end)
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(lifestyleTime(item.seconds)).font(.headline).foregroundStyle(.primary)
                                Text(item.start.formatted(date: .abbreviated, time: .shortened)
                                     + " – " + item.end.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption).foregroundStyle(.secondary)
                                Text("Review & confirm").font(.caption.weight(.semibold)).foregroundStyle(.teal)
                            }
                        }
                    }
                } header: {
                    Text("From your watch")
                } footer: {
                    Text("Review and confirm watch entries. Incomplete/expired intervals do not count.")
                }
            }
            Section("Wear entries") {
                if let start = journal.data.activeBraceStart {
                    Text("Timer started " + start.formatted(date: .abbreviated, time: .shortened))
                        .font(.subheadline)
                    Button("Finish & confirm") {
                        draft = BraceDraft(existingID: nil, finishTimer: true, start: start, end: Date())
                    }
                    Button("Discard timer", role: .destructive) { discard = true }
                } else {
                    Button {
                        journal.startWear()
                    } label: { Label("Start wear timer", systemImage: "play.circle") }
                    Button {
                        let now = Date()
                        draft = BraceDraft(existingID: nil, finishTimer: false,
                                           start: now, end: now)
                    } label: { Label("Log earlier wear", systemImage: "plus.circle") }
                }
                if journal.data.wear.isEmpty {
                    Text("No confirmed wear entries yet.").foregroundStyle(.secondary)
                }
                ForEach(journal.data.wear.sorted { $0.start > $1.start }) { item in
                    Button {
                        draft = BraceDraft(existingID: item.id, finishTimer: false, start: item.start, end: item.end)
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(lifestyleTime(item.seconds)).font(.headline).foregroundStyle(.primary)
                            Text(item.start.formatted(date: .abbreviated, time: .shortened)
                                 + " – " + item.end.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Section {
                ForEach(0..<7, id: \.self) { offset in
                    let date = Calendar.current.date(byAdding: .day, value: -offset, to: Date()) ?? Date()
                    LabeledContent(date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()),
                                   value: journal.confirmedWear(on: date).map(lifestyleTime) ?? "Not logged")
                }
            } header: { Text("Last 7 days · confirmed wear") }
            Section {
                Text("Wear entries are self-reported. The watch does not verify whether your brace is on.")
                    .font(.footnote).foregroundStyle(.secondary)
                Link("Learn about bracing · Scoliosis Research Society",
                     destination: URL(string: "https://www.srs.org/Patients/Diagnosis-And-Treatment/Bracing")!)
            }
            JournalErrorView(journal: journal)
        }
        .navigationTitle("Brace diary")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $draft) { BraceEntrySheet(journal: journal, draft: $0) }
        .confirmationDialog("Discard the running timer?", isPresented: $discard, titleVisibility: .visible) {
            Button("Discard unsaved time", role: .destructive) { journal.discardTimer() }
        }
    }
}

private struct CheckInHistoryView: View {
    @ObservedObject var journal: PatientJournalStore
    @State private var selectedDate = Date()
    @State private var edit = false
    var body: some View {
        Form {
            Section("Choose a day") {
                DatePicker("Date", selection: $selectedDate, in: ...Date(), displayedComponents: .date)
                Button(journal.checkIn(for: selectedDate) == nil ? "Add check-in" : "Edit check-in") {
                    edit = true
                }
                if let entry = journal.checkIn(for: selectedDate) {
                    if let score = entry.comfort { LabeledContent("Comfort", value: "\(score)/5") }
                    if let score = entry.energy { LabeledContent("Energy", value: "\(score)/5") }
                    if let score = entry.mood { LabeledContent("Mood", value: "\(score)/5") }
                    if let score = entry.pain { LabeledContent("Pain", value: "\(score)/10") }
                    if !entry.contexts.isEmpty { Text(entry.contexts.joined(separator: " · ")).font(.subheadline) }
                    if !entry.note.isEmpty { Text(entry.note).font(.subheadline) }
                } else {
                    Text("No check-in for this day.").foregroundStyle(.secondary)
                }
            }
            Section("Last 7 days") {
                ForEach(0..<7, id: \.self) { offset in
                    let day = Calendar.current.date(byAdding: .day, value: -offset, to: Date()) ?? Date()
                    Button {
                        selectedDate = day
                    } label: {
                        HStack {
                            Text(day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                                .foregroundStyle(.primary)
                            Spacer()
                            if let item = journal.checkIn(for: day) {
                                if let score = item.comfort {
                                    Text("Comfort \(score)/5").font(.caption).foregroundStyle(.secondary)
                                } else {
                                    Text("Saved").font(.caption).foregroundStyle(.secondary)
                                }
                            } else {
                                Text("Not logged").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("How you felt")
        .sheet(isPresented: $edit) { PatientCheckInSheet(journal: journal, day: selectedDate) }
    }
}

private struct CareSummaryView: View {
    @ObservedObject var journal: PatientJournalStore
    @ObservedObject var manager: ResearchManager
    @EnvironmentObject private var automatic: AutomaticHealthStore
    @ObservedObject private var exercises = ExerciseStore.shared
    @AppStorage("AISLifestyleSleepReportsV1") private var sleepJSON = "[]"
    @State private var selected: Set<VisitField> = []
    @State private var includeNames = false
    @Environment(\.scenePhase) private var visibility

    private func resetFields() {
        selected.removeAll()
        includeNames = false
    }
    @State private var endDate = Date()
    @State private var preview: VisitPreview?
    @State private var previewRevision: UUID?
    private var historyBlocked: Bool {
        exercises.historyNeedsReview && VisitPreview.usesHistory(selected)
    }
    @State private var empty = false

    private func assemble() -> VisitPreview? {
        let calendar = Calendar.current
        let real = manager.sessions.filter { !$0.simulated }
        let rests = SavedRestReport.decode(sleepJSON).filter { !$0.simulated && $0.analyzedSeconds > 0 }
        let start = calendar.date(byAdding: .day, value: -6, to: endDate) ?? endDate
        var days = [VisitDay]()
        for offset in (0..<7).reversed() {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: endDate) else { continue }
            var row = VisitDay(title: day.formatted(date: .abbreviated, time: .omitted))
            if selected.contains(.sessions), let count = exercises.state.log.count(day) {
                let stopped = exercises.state.log.on(day).filter { !$0.completed }.count
                row.fields[.sessions] = "\(count) completed, \(stopped) stopped early"
            }
            if selected.contains(.estimates) {
                let sets = exercises.state.log.sets.filter { $0.day == ExerciseDay.key(day) }
                row.fields[.estimates] = VisitPreview.estimates(sets, includeNames: includeNames)
            }
            if selected.contains(.brace) {
                if let time = journal.confirmedWear(on: day) {
                    row.fields[.brace] = lifestyleTime(time)
                }
            }
            if selected.contains(.activity) {
                let activity = DailyLifestyleSummary(date: day, sessions: real)
                if activity.classifiedSeconds > 0 {
                    row.fields[.activity] = "Analyzed " + lifestyleTime(activity.classifiedSeconds)
                        + ", movement " + lifestyleTime(activity.movementSeconds)
                        + ", sitting " + lifestyleTime(activity.sittingSeconds)
                }
            }
            if selected.contains(.sleep) {
                if let night = manager.nights.first(where: { calendar.isDate($0.end, inSameDayAs: day) && $0.complete }) {
                    row.fields[.sleep] = lifestyleTime(night.sleep) + " asleep in " + lifestyleTime(night.analyzed) + " analyzed"
                } else if let rest = rests.filter({ calendar.isDate($0.recordingEnd, inSameDayAs: day) })
                    .max(by: { $0.recordingEnd < $1.recordingEnd }) {
                    row.fields[.sleep] = lifestyleTime(rest.estimatedSleep) + " asleep in " + lifestyleTime(rest.analyzedSeconds) + " analyzed"
                }
            }
            if automatic.enabled, let auto = automatic.day(day) {
                if selected.contains(.health),
                   auto.steps != nil || auto.exerciseMinutes != nil || auto.distanceMeters != nil {
                    row.fields[.health] = "Steps " + healthSteps(auto.steps) + ", exercise "
                        + healthExercise(auto.exerciseMinutes) + ", distance " + healthDistance(auto.distanceMeters)
                }
                if selected.contains(.healthSleep), let seconds = auto.sleepSeconds {
                    row.fields[.healthSleep] = lifestyleTime(seconds) + " asleep (noon to noon)"
                }
            }
            if let entry = journal.checkIn(for: day) {
                if selected.contains(.comfort), let n = entry.comfort { row.fields[.comfort] = "\(n)/5" }
                if selected.contains(.energy), let n = entry.energy { row.fields[.energy] = "\(n)/5" }
                if selected.contains(.mood), let n = entry.mood { row.fields[.mood] = "\(n)/5" }
                if selected.contains(.pain), let n = entry.pain { row.fields[.pain] = "\(n)/10" }
                if selected.contains(.contexts) { row.fields[.contexts] = entry.contexts.joined(separator: ", ") }
                if selected.contains(.notes) { row.fields[.notes] = entry.note }
            }
            days.append(row)
        }
        let range = start.formatted(date: .abbreviated, time: .omitted) + " – " + endDate.formatted(date: .abbreviated, time: .omitted)
        return VisitPreview(range: range, selected: selected, days: days)
    }

    private func controls(_ fields: [VisitField]) -> some View {
        ForEach(fields, id: \.self) { field in
            Toggle(field.rawValue, isOn: Binding(get: { selected.contains(field) }, set: { on in
                if on { selected.insert(field) } else {
                    selected.remove(field)
                    if field == .estimates { includeNames = false }
                }
            }))
        }
    }

    var body: some View {
        Form {
            Section {
                DatePicker("Week ending", selection: $endDate, in: ...Date(), displayedComponents: .date)
                Text("Choose what this person needs. Nothing is preselected. Private entries in My space are always excluded.")
                    .font(.subheadline)
            }
            if exercises.historyNeedsReview {
                Section("Watch update pending") {
                    NavigationLink("Review Watch history") { ExercisePhoneView() }
                    Text("Review the update before sharing exercise counts, or turn off both exercise count options to share other fields.")
                }
            } else if let warning = exercises.syncWarning {
                Section {
                    Text(warning).foregroundStyle(.orange)
                    Text("Exercise entries may be out of date. Review your Watch before sharing.")
                }
            }
            Section("Routine") {
                controls([.sessions, .estimates])
                if selected.contains(.estimates) {
                    Toggle("Include movement names", isOn: $includeNames)
                    Text("Counts show whether you reviewed them. Names stay hidden unless you turn them on.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                controls([.brace, .activity, .sleep])
            }
            Section {
                controls([.comfort, .energy, .mood, .pain, .contexts, .notes])
            } header: { Text("Regular journal") } footer: {
                Text("Movement names, journal context and written notes may reveal personal details. Review the text before you share.")
            }
            if automatic.enabled { Section("Apple Health") { controls([.health, .healthSleep]) } }
            Section {
                Button {
                    guard !historyBlocked else { return }
                    previewRevision = exercises.state.log.changeID
                    preview = assemble()
                    empty = preview == nil
                } label: {
                    Label("Preview selected data (\(selected.count))", systemImage: "doc.text.magnifyingglass")
                }.disabled(selected.isEmpty || historyBlocked)
                Button("Clear selections") { resetFields() }.disabled(selected.isEmpty)
            }
        }
        .navigationTitle("Visit summary")
        .alert("No entries to show", isPresented: $empty) {
            Button("OK") {}
        } message: { Text("Try another week or choose a different category.") }
        .sheet(item: $preview, onDismiss: { resetFields() }) { snapshot in
            NavigationStack {
                List {
                    if snapshot.canShare(needsReview: exercises.historyNeedsReview,
                                         sameRevision: previewRevision == exercises.state.log.changeID) {
                        Section("Exactly what will be shared") {
                            Text(snapshot.text).font(.footnote).textSelection(.enabled)
                        }
                        Section {
                            ShareLink(item: snapshot.text) { Label("Share this text", systemImage: "square.and.arrow.up") }
                        } footer: {
                            Text("Choose the recipient in the share sheet. Copies already shared cannot be recalled here.")
                        }
                    } else {
                        Text("Watch history changed or needs review. Close this preview and check the latest copy before sharing.")
                    }
                }
                .navigationTitle("Review first")
                .toolbar { Button("Close") { preview = nil } }
            }
            .privacySensitive()
            .accessibilityHidden(visibility != .active)
            .overlay {
                if visibility != .active {
                    Color.white.ignoresSafeArea()
                        .overlay { Image(systemName: "lock.shield").foregroundStyle(.gray) }
                }
            }
        }
    }
}

private struct PatientJournalView: View {
    @ObservedObject var journal: PatientJournalStore
    @ObservedObject var manager: ResearchManager

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink { ExercisePhoneView() } label: {
                        journalRow("Scoliosis exercises", detail: "My plan and Watch sessions", icon: "figure.pilates", tint: .teal)
                    }
                    NavigationLink { CheckInHistoryView(journal: journal) } label: {
                        journalRow("How you felt", detail: "Comfort, energy, mood and daily notes", icon: "heart.text.square", tint: .pink)
                    }
                    NavigationLink { BraceDiaryView(journal: journal) } label: {
                        journalRow("Brace diary", detail: "Review and correct your wear time", icon: "clock.badge.checkmark", tint: .indigo)
                    }
                    NavigationLink { NightHistoryView(manager: manager) } label: {
                        journalRow("Sleep & your brace", detail: "Night estimates and recorded brace context", icon: "moon.stars.fill", tint: .indigo)
                    }
                }
                Section("For your next appointment") {
                    NavigationLink { CareSummaryView(journal: journal, manager: manager) } label: {
                        journalRow("Visit summary", detail: "Review seven days and share if you choose", icon: "doc.text", tint: .teal)
                    }
                }
                Section {
                    NavigationLink { HealthConnectionView() } label: {
                        Label("Apple Health readings", systemImage: "heart.circle")
                    }
                    NavigationLink { ReminderSettingsView() } label: {
                        Label("My reminders", systemImage: "bell")
                    }
                    NavigationLink { LifestyleGuidanceView() } label: {
                        Label("Everyday guidance", systemImage: "book")
                    }
                }
                JournalErrorView(journal: journal)
            }
            .navigationTitle("My journal")
        }
    }

    private func journalRow(_ title: String, detail: String, icon: String, tint: Color) -> some View {
        HStack(spacing: 13) {
            Image(systemName: icon)
                .font(.title2).foregroundStyle(tint)
                .frame(width: 42, height: 42)
                .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Optional daily reminders (iPhone notifications)
private enum DailyReminderKind: String, CaseIterable, Hashable {
    case checkIn, brace, breakTime, windDown

    var identifier: String { "AISLifestyle.reminder.v1." + rawValue }
    var title: String {
        switch self {
        case .checkIn: return "Daily check-in"
        case .brace: return "Review brace diary"
        case .breakTime: return "Study break"
        case .windDown: return "Wind-down routine"
        }
    }
    var defaultHour: Int {
        switch self {
        case .checkIn: return 20
        case .brace: return 21
        case .breakTime: return 16
        case .windDown: return 22
        }
    }
    var notificationBody: String {
        switch self {
        case .checkIn: return "Take a moment to check in with yourself."
        case .brace: return "Review your personal diary when convenient."
        case .breakTime: return "Time for the break you planned."
        case .windDown: return "A gentle reminder for your evening routine."
        }
    }
}

// Store the preferred times separately from the pending OS requests.
// This lets a change to quiet hours restore only the reminders the user enabled.
@MainActor
final class RoutineSchedule {
    static let shared = RoutineSchedule()
    private let key = "AIS.RoutineTimes.v25"
    private var revision = 0
    private var worker: Task<Void,Never>?
    private let center = UNUserNotificationCenter.current()

    func times() async -> [String:Int] {
        if let stored = UserDefaults.standard.dictionary(forKey: key) as? [String:Int] { return stored }
        let pending = await center.pendingNotificationRequests()
        if let stored = UserDefaults.standard.dictionary(forKey: key) as? [String:Int] { return stored }
        var migrated = [String:Int]()
        for kind in DailyReminderKind.allCases {
            guard let item = pending.first(where: { $0.identifier == kind.identifier }),
                  let trigger = item.trigger as? UNCalendarNotificationTrigger,
                  let h = trigger.dateComponents.hour, let m = trigger.dateComponents.minute else { continue }
            migrated[kind.rawValue] = h*60+m
        }
        UserDefaults.standard.set(migrated, forKey: key)
        return migrated
    }

    func replace(_ times: [String:Int]) async {
        UserDefaults.standard.set(times, forKey: key)
        reconcile()
        await worker?.value
    }

    func reconcile() {
        revision += 1
        let ticket = revision
        let previous = worker
        let policy = QuietPolicy.load()
        if policy.blocks() {
            let ids = DailyReminderKind.allCases.map(\.identifier) + [ActivityPrompt.id]
            center.removeDeliveredNotifications(withIdentifiers: ids)
            center.removePendingNotificationRequests(withIdentifiers: [ActivityPrompt.id])
        }
        QuietCenter.shared.status = "Updating reminders…"
        worker = Task { @MainActor in
            await previous?.value
            let times = await self.times()
            guard revision == ticket else { return }
            let ids = DailyReminderKind.allCases.map(\.identifier)
            center.removePendingNotificationRequests(withIdentifiers: ids)
            var blocked = 0
            var failures = 0
            for kind in DailyReminderKind.allCases {
                guard revision == ticket else { return }
                guard let minute = times[kind.rawValue] else { continue }
                if policy.blocks(minute) { blocked += 1; continue }
                let trigger = UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: minute / 60, minute: minute % 60), repeats: true)
                let content = UNMutableNotificationContent()
                content.title = "Your routine"
                content.body = kind.notificationBody
                content.sound = .default
                do { try await center.add(UNNotificationRequest(identifier: kind.identifier, content: content, trigger: trigger)) }
                catch { failures += 1 }
            }
            guard revision == ticket else { return }
            QuietCenter.shared.status = failures > 0 ? "Some reminders could not be scheduled. Check notification settings." :
                (policy.paused ? "Paused until you turn this off." : (blocked > 0 ? "\(blocked) daily reminder(s) fall in quiet hours and are muted." : nil))
        }
    }
}

private struct ReminderDraft {
    var enabled: Bool
    var time: Date
}

private struct ReminderSettingsView: View {
    @State private var drafts: [DailyReminderKind: ReminderDraft] = [:]
    @State private var status = ""
    @State private var busy = true
    @State private var dirty = false

    private func defaultDraft(_ kind: DailyReminderKind) -> ReminderDraft {
        ReminderDraft(enabled: false, time: Calendar.current.date(bySettingHour: kind.defaultHour, minute: 0, second: 0, of: Date()) ?? Date())
    }

    private func enabledBinding(_ kind: DailyReminderKind) -> Binding<Bool> {
        Binding(get: { drafts[kind]?.enabled ?? false }, set: { value in
            var next = drafts[kind] ?? defaultDraft(kind)
            next.enabled = value
            drafts[kind] = next
            dirty = true
        })
    }

    private func timeBinding(_ kind: DailyReminderKind) -> Binding<Date> {
        Binding(get: { drafts[kind]?.time ?? defaultDraft(kind).time }, set: { value in
            var next = drafts[kind] ?? defaultDraft(kind)
            next.time = value
            drafts[kind] = next
            dirty = true
        })
    }

    var body: some View {
        Form {
            QuietControls()
            ActivityPromptSettings()
            Section {
                Text("Optional reminders for your routine. Not posture monitoring or treatment advice.")
                    .font(.subheadline)
                ForEach(DailyReminderKind.allCases, id: \.self) { kind in
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle(kind.title, isOn: enabledBinding(kind))
                        if drafts[kind]?.enabled == true {
                            DatePicker("Every day at", selection: timeBinding(kind), displayedComponents: .hourAndMinute)
                                .font(.subheadline)
                        }
                    }
                }
            }
            .disabled(busy)
            Section {
                Button {
                    Task { await applyReminders() }
                } label: {
                    Label("Save reminders", systemImage: "bell.badge")
                }
                .disabled(busy || !dirty)
                if busy { ProgressView() }
                if !status.isEmpty { Text(status).font(.footnote).foregroundStyle(.secondary) }
                Button("Refresh saved reminders") { Task { await reload() } }
                    .disabled(busy)
                Button("Open iPhone notification settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
            } footer: {
                Text("Private, neutral lock-screen text. Notifications need permission; Focus may delay them.")
            }
        }
        .navigationTitle("My reminders")
        .navigationBarTitleDisplayMode(.inline)
        .task { await reload() }
    }

    @MainActor
    private func loadPending() async {
        let saved = await RoutineSchedule.shared.times()
        var loaded: [DailyReminderKind: ReminderDraft] = [:]
        for kind in DailyReminderKind.allCases {
            var value = defaultDraft(kind)
            if let minuteOfDay = saved[kind.rawValue] {
                let hour = minuteOfDay / 60, minute = minuteOfDay % 60
                value.enabled = true
                value.time = Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) ?? value.time
            }
            loaded[kind] = value
        }
        drafts = loaded
        dirty = false
    }

    @MainActor
    private func reload() async {
        busy = true
        await loadPending()
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        status = settings.authorizationStatus == .denied
            ? "Notifications are disabled in iPhone Settings."
            : "These are your saved times. Quiet hours take priority."
        busy = false
    }

    @MainActor
    private func applyReminders() async {
        busy = true
        defer { busy = false }
        let center = UNUserNotificationCenter.current()
        let requested = drafts
        var times = [String:Int]()
        for (kind, draft) in requested where draft.enabled {
            let parts = Calendar.current.dateComponents([.hour,.minute], from: draft.time)
            times[kind.rawValue] = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        }
        if times.isEmpty {
            await RoutineSchedule.shared.replace([:])
            await loadPending()
            status = "Daily reminders are off."
            return
        }
        do {
            let settings = await center.notificationSettings()
            if settings.authorizationStatus == .notDetermined {
                guard try await center.requestAuthorization(options: [.alert, .sound]) else {
                    status = "Notification permission was not granted. You can change it in iPhone Settings."
                    return
                }
            } else if settings.authorizationStatus == .denied {
                status = "Enable notifications in iPhone Settings, then save again."
                return
            }
            await RoutineSchedule.shared.replace(times)
            await loadPending()
            status = QuietCenter.shared.status ?? "Saved. Quiet hours take priority."
        } catch {
            status = "Unable to set reminders. Please check notification settings and try again."
        }
    }
}

private struct PatientRecordingsView: View {
    @ObservedObject var manager: ResearchManager
    @State private var deleting: ResearchSession?
    @State private var deletionStatus: String?
    var body: some View {
        List {
            Section {
                let records = manager.sessions.filter { !$0.simulated }
                if records.isEmpty {
                    Text("No personal recordings yet.").foregroundStyle(.secondary)
                }
                ForEach(records) { record in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(record.date.formatted(date: .abbreviated, time: .shortened)).font(.headline)
                        Text(record.isPassive ? lifestyleTime(record.passiveAnalyzed) + " automatically analyzed" : lifestyleTime(record.duration) + " recorded")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    .swipeActions {
                        Button("Delete", role: .destructive) { deleting = record }
                    }
                }
            } footer: {
                Text("Deleting a recording will not remove separately saved sleep summaries.")
            }
            if let deletionStatus { Text(deletionStatus).font(.footnote).foregroundStyle(.secondary) }
        }
        .navigationTitle("My recordings")
        .confirmationDialog("Delete this recording?", isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        ), titleVisibility: .visible, presenting: deleting) { record in
            Button("Delete recording", role: .destructive) {
                manager.deleteSession(record)
                deletionStatus = manager.message == "Session deleted" ? "Recording deleted." : "Unable to delete the recording."
                deleting = nil
            }
        } message: { _ in Text("This removes the local copy of the recording.") }
    }
}

// MARK: - Sleep analysis (V1.2, iPhone only)
// Use one explicitly selected recording per analysis. No automatic daytime inference.
// The first sample anchors the 20 Hz grid. Each 30 s epoch contains t=0...29.95.
// Results can be saved explicitly. The original recordings are left untouched.
private nonisolated struct RestReport: Sendable {
    let states: [String]
    let span: Double
    var asleep: Int { states.filter { $0 == "Sleep" }.count }
    var awake: Int { states.filter { $0 == "Wake" }.count }
    var valid: Int { asleep + awake }
    var missed: Int { states.count - valid }
    var leftover: Double { max(0, span - Double(states.count) * 30) }
}

private nonisolated enum RestEngine {
    typealias Point = SIMD4<Double>   // elapsed seconds, ax, ay, az, in g

    static func failure(_ reason: String) -> NSError {
        NSError(domain: "AISLifestyle.Rest", code: 1,
                userInfo: [NSLocalizedDescriptionKey: reason])
    }

    static func demo() -> [Point] {
        var samples: [Point] = []
        for index in 0..<2400 {
            // A gap halfway through epoch 3 must invalidate that epoch alone.
            if (1500..<1520).contains(index) { continue }
            let t = Double(index) / 20
            let a: Double = (30..<60).contains(t) ? 0.19 : 0.006
            samples.append(Point(t, a * sin(7 * t), a * cos(4 * t), 0.99 + a * sin(9 * t)))
        }
        return samples
    }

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

    static func run(_ raw: [Point]) throws -> RestReport {
        guard let url = Bundle.main.url(forResource: "SleepClassifier", withExtension: "mlmodelc") else {
            throw failure("SleepClassifier is missing. Add SleepClassifier.mlmodel to the AIS Lifestyle iPhone target and rebuild.")
        }
        let model = try MLModel(contentsOf: url, configuration: MLModelConfiguration())
        var samples: [Point] = []
        samples.reserveCapacity(raw.count)
        for p in raw {
            guard p[0].isFinite, p[1].isFinite, p[2].isFinite, p[3].isFinite else {
                throw failure("This recording contains invalid sensor values.")
            }
            if let last = samples.last {
                if p[0] < last[0] { throw failure("The timestamps are out of order.") }
                if p[0] == last[0] { continue }
            }
            samples.append(p)
        }
        guard let first = samples.first, let last = samples.last else {
            throw failure("No samples in this recording.")
        }
        let span = last[0] - first[0]
        guard span >= 29.95 else {
            throw failure("Too short. Select a recording with at least 30 seconds of continuous motion data.")
        }
        guard span < 172800 else { throw failure("Please select one recording shorter than 48 hours.") }
        let count = Int(floor((span + 0.05 + 1e-9) / 30.0))
        var states: [String] = []
        var cursor = 0
        let names = Set(model.modelDescription.inputDescriptionsByName.keys)
        for index in 0..<count {
            try Task.checkCancellation()
            let start = first[0] + Double(index) * 30
            guard let f = features(samples, start: start, cursor: &cursor) else {
                states.append("Gap")
                continue
            }
            guard f.count == 36, Set(f.keys) == names, f.values.allSatisfy({ $0.isFinite }) else {
                throw failure("The 36 accelerometer features do not match this model. Check the model version and input data.")
            }
            let input = try MLDictionaryFeatureProvider(dictionary: f.mapValues { NSNumber(value: $0) })
            let prediction = try model.prediction(from: input)
            guard let label = prediction.featureValue(for: "sleepState")?.stringValue,
                  label == "Sleep" || label == "Wake" else {
                throw failure("Expected a Sleep or Wake prediction from sleepState.")
            }
            states.append(label)
        }
        return RestReport(states: states, span: span)
    }
}

// Store summary estimates, not motion samples or clinical diagnoses.
// One saved report per source recording; a new analysis replaces the old summary.
private struct SavedRestReport: Codable, Identifiable {
    let id: String
    let simulated: Bool
    let source: String
    let recordingEnd: Date
    let savedAt: Date
    let sleepEpochs: Int
    let wakeEpochs: Int
    let gapEpochs: Int
    let partialSeconds: Double

    var estimatedSleep: Double { Double(sleepEpochs) * 30 }
    var analyzedSeconds: Double { Double(sleepEpochs + wakeEpochs) * 30 }
    var excludedSeconds: Double { Double(gapEpochs) * 30 + partialSeconds }

    static func decode(_ json: String) -> [SavedRestReport] {
        guard let data = json.data(using: .utf8),
              let reports = try? JSONDecoder().decode([SavedRestReport].self, from: data)
        else { return [] }
        return reports
    }

    static func encode(_ reports: [SavedRestReport]) -> String? {
        guard let data = try? JSONEncoder().encode(reports) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

private struct RestAnalysisView: View {
    @ObservedObject var manager: ResearchManager
    let demo: Bool
    @State private var result: RestReport?
    @State private var selected: ResearchSession?
    @State private var isWorking = false
    @State private var source = ""
    @State private var problem: String?
    @State private var worker: Task<RestReport, Error>?
    @State private var runID = UUID()
    @AppStorage("AISLifestyleSleepReportsV1") private var sleepJSON = "[]"
    @State private var sourceID = ""
    @State private var recordingEnd = Date()
    @State private var savedMessage: String?

    private var history: [SavedRestReport] {
        SavedRestReport.decode(sleepJSON)
            .filter { $0.simulated == demo }
            .sorted { $0.recordingEnd > $1.recordingEnd }
    }

    private var recordings: [ResearchSession] {
        manager.sessions.filter { $0.simulated == demo && !$0.isPassive }
    }

    var body: some View {
        List {
            Section {
                Label(demo ? "Demo · simulated data" : "My data · selected recording",
                      systemImage: "moon.stars.fill")
                    .font(.headline)
                    .foregroundStyle(.indigo)
                Text(demo
                     ? "Try the model with a built-in signal or a saved demo. The result is for testing only."
                     : "Choose a recording made while you were trying to sleep. The model estimates sleep and wake time from wrist movement.")
                    .font(.subheadline)
                if demo {
                    Button {
                        run(samples: RestEngine.demo(), title: "Built-in demo · 2 min",
                            id: "demo-builtin-" + String(Int(Calendar.current.startOfDay(for: Date()).timeIntervalSince1970)),
                            end: Date())
                    } label: {
                        Label("Run demo", systemImage: "play.circle.fill")
                    }
                    .disabled(isWorking)
                }
            } footer: {
                Text("Only raw motion recordings can be selected here. Automatic activity summaries are not sleep recordings. Original files are unchanged.")
            }

            if isWorking {
                Section { ProgressView("Analyzing motion…") }
            }
            if let problem {
                Section("Analysis unavailable") { Text(problem).foregroundStyle(.secondary) }
            }
            if let result { reportSection(result) }

            if !history.isEmpty {
                Section {
                    ForEach(history) { item in
                        VStack(alignment: .leading, spacing: 7) {
                            Text(item.recordingEnd.formatted(date: .abbreviated, time: .shortened))
                                .font(.headline)
                            Text(item.source)
                                .font(.caption).foregroundStyle(.secondary)
                            LabeledContent("Estimated sleep", value: lifestyleTime(item.estimatedSleep))
                                .foregroundStyle(.indigo)
                            LabeledContent("Time analyzed", value: lifestyleTime(item.analyzedSeconds))
                            if item.excludedSeconds >= 0.1 {
                                LabeledContent("Time excluded", value: lifestyleTime(item.excludedSeconds))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .onDelete { offsets in
                        let ids = Set(offsets.map { history[$0].id })
                        let remaining = SavedRestReport.decode(sleepJSON).filter { !ids.contains($0.id) }
                        if let json = SavedRestReport.encode(remaining) {
                            sleepJSON = json
                            savedMessage = nil
                        }
                    }
                } header: {
                    Text(demo ? "Saved demo estimates" : "Saved sleep estimates")
                } footer: {
                    Text("Swipe left on a report to remove its summary. This does not delete the recording.")
                }
            }

            Section {
                if recordings.isEmpty {
                    Text(demo ? "No saved demo recordings." : "No watch recordings found yet. Record on your watch and wait for it to transfer.")
                        .foregroundStyle(.secondary)
                }
                ForEach(recordings) { record in
                    Button {
                        selected = record
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(record.date.formatted(date: .abbreviated, time: .shortened))
                                .font(.headline)
                            Text(lifestyleTime(record.duration) + " recorded")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .disabled(isWorking)
                }
            } header: {
                Text(demo ? "Saved demos" : "Choose a sleep recording")
            } footer: {
                Text("Choose the entire resting period, including time spent awake. Do not use regular daytime activities. A partial final interval is excluded.")
            }
        }
        .navigationTitle("Sleep estimate")
        .navigationBarTitleDisplayMode(.inline)
        .alert(demo ? "Test this demo?" : "Use as a sleep recording?",
               isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } }),
               presenting: selected) { record in
            Button("Analyze") {
                let points = record.samples.map { SIMD4<Double>($0.time, $0.ax, $0.ay, $0.az) }
                let span = max(0, (record.samples.last?.time ?? 0) - (record.samples.first?.time ?? 0))
                run(samples: points, title: record.date.formatted(date: .abbreviated, time: .shortened),
                    id: (demo ? "demo-" : "real-") + record.id,
                    end: record.date.addingTimeInterval(span))
                selected = nil
            }
            Button("Cancel", role: .cancel) { selected = nil }
        } message: { record in
            Text(demo ? "This tests the software with simulated motion." :
                 "Confirm that this " + lifestyleTime(record.duration) + " recording was made while you were trying to sleep.")
        }
        .onDisappear {
            runID = UUID()
            worker?.cancel()
            worker = nil
            isWorking = false
        }
    }

    private func reportSection(_ report: RestReport) -> some View {
        Section {
            Text(source).font(.subheadline).foregroundStyle(.secondary)
            if report.valid > 0 {
                LabeledContent("Estimated sleep", value: lifestyleTime(Double(report.asleep) * 30))
                    .font(.headline).foregroundStyle(.indigo)
                LabeledContent("Estimated awake", value: lifestyleTime(Double(report.awake) * 30))
                LabeledContent("Time analyzed", value: lifestyleTime(Double(report.valid) * 30))
                if report.missed > 0 {
                    LabeledContent("Skipped for gaps", value: lifestyleTime(Double(report.missed) * 30))
                }
                if report.leftover >= 0.1 {
                    LabeledContent("Partial interval", value: String(format: "%.1f s", report.leftover))
                }
            } else {
                Text("No complete intervals had enough continuous data. Try a different recording.")
            }
            if demo && source == "Built-in demo · 2 min" {
                Text(report.valid == 3 && report.missed == 1
                     ? "Demo passed · 3 intervals analyzed, 1 skipped"
                     : "Unexpected result. Check the model and sampling logic.")
                    .font(.callout.bold())
            }
            if report.valid > 0 {
                Button {
                    save(report)
                } label: {
                    Label(demo ? "Save demo report" : "Save sleep estimate",
                          systemImage: "square.and.arrow.down")
                }
                if let savedMessage {
                    Label(savedMessage, systemImage: "info.circle")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        } header: {
            Text(demo ? "Demo result" : "Recording estimate")
        } footer: {
            Text("Each analyzed interval is 30 seconds. Quiet wakefulness can be mistaken for sleep. Missing intervals do not count as either sleep or wake. Research prototype only.")
        }
    }

    private func save(_ report: RestReport) {
        guard report.valid > 0, !sourceID.isEmpty else { return }
        let entry = SavedRestReport(id: sourceID, simulated: demo, source: source,
                                    recordingEnd: recordingEnd, savedAt: Date(),
                                    sleepEpochs: report.asleep, wakeEpochs: report.awake,
                                    gapEpochs: report.missed, partialSeconds: report.leftover)
        var reports = SavedRestReport.decode(sleepJSON)
        reports.removeAll { $0.id == entry.id }
        reports.append(entry)
        if let json = SavedRestReport.encode(reports) {
            sleepJSON = json
            savedMessage = "Saved. View it on Today or in your saved estimates."
        } else {
            savedMessage = "Unable to save this estimate."
        }
    }

    @MainActor
    private func run(samples: [SIMD4<Double>], title: String, id: String, end: Date) {
        guard !isWorking else { return }
        let token = UUID()
        runID = token
        isWorking = true
        problem = nil
        result = nil
        source = title
        sourceID = id
        recordingEnd = end
        savedMessage = nil
        let job = Task.detached(priority: .userInitiated) {
            try RestEngine.run(samples)
        }
        worker = job
        Task { @MainActor in
            do {
                let report = try await job.value
                guard token == runID else { return }
                result = report
            } catch {
                guard token == runID else { return }
                problem = error.localizedDescription
            }
            isWorking = false
            worker = nil
        }
    }
}

// MARK: - Patient Today
private struct TodayView: View {
    @ObservedObject var manager: ResearchManager
    @ObservedObject var journal: PatientJournalStore
    @EnvironmentObject private var automatic: AutomaticHealthStore
    @Binding var demoMode: Bool
    @Binding var selectedTab: String
    let showInternalTools: Bool
    @State private var showCheckIn = false
    @AppStorage("AIS.Phone.Discreet") private var discreet = false
    @Environment(\.scenePhase) private var phase
    @State private var revealed = false
    @State private var today = Date()

    private var braceAware: BraceAwareDaySummary {
        BraceAwareDaySummary(date: today, sessions: manager.sessions.filter { $0.simulated == demoMode },
                             confirmedWear: demoMode ? [] : journal.data.wear)
    }

    private var watchReady: Bool { manager.watchLink.ready }

    var body: some View {
        let insights = braceAware
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    header
                    if manager.loadingRecords {
                        ProgressView("Loading saved records…").font(.caption)
                    }
                    #if DEBUG
                    if showInternalTools {
                        LifestyleSourcePicker(demoMode: $demoMode)
                    }
                    #endif
                    if !demoMode {
                        SpaceLink()
                        if discreet && !revealed {
                            Button { revealed = true } label: {
                                Label("Show today’s details", systemImage: "eye").frame(maxWidth: .infinity).padding(10)
                            }.buttonStyle(.bordered)
                        } else {
                            if discreet { Button("Hide details") { revealed = false } }
                            ExercisePhoneCard()
                            if !watchReady && insights.overall.analyzed == 0 { watchCard }
                            PassiveCoverageCard(sessions: manager.sessions, date: today, lastReceived: manager.lastWatchReceipt)
                            AISActivityInsightsCard(summary: insights)
                            if insights.overall.analyzed > 0 { RoutineInsightCard(summary: insights) }
                            checkInCard
                            BraceContextInsightsCard(summary: insights)
                            if let night = manager.nights.first(where: { $0.complete }) ?? manager.nights.first {
                                NavigationLink { NightHistoryView(manager: manager) } label: {
                                    NightInsightCard(report: night)
                                        .foregroundStyle(.primary)
                                }.buttonStyle(.plain)
                            } else {
                                NavigationLink { NightHistoryView(manager: manager) } label: {
                                    HStack {
                                        Label("Sleep & your brace", systemImage: "moon.stars.fill")
                                            .font(.headline).foregroundStyle(.indigo)
                                        Spacer()
                                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                                    }.padding(16)
                                        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
                                }.buttonStyle(.plain)
                            }
                            if journal.data.braceEnabled {
                                BraceTodayCard(journal: journal)
                            } else {
                                NavigationLink {
                                    BraceDiaryView(journal: journal)
                                } label: {
                                    HStack {
                                        Label("Set up brace diary", systemImage: "clock.badge.checkmark")
                                            .font(.subheadline.weight(.medium))
                                        Spacer()
                                        Image(systemName: "chevron.right").font(.caption)
                                    }
                                    .padding(14)
                                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
                                }
                            }
                            if manager.watchBraceIntervals.contains(where: { item in
                                !journal.data.wear.contains(where: { $0.start < item.end && $0.end > item.start })
                            }) {
                                NavigationLink { BraceDiaryView(journal: journal) } label: {
                                    HStack {
                                        Label("Review watch brace entries", systemImage: "checklist")
                                            .font(.subheadline.weight(.semibold))
                                        Spacer()
                                        Image(systemName: "chevron.right").font(.caption)
                                    }.padding(14)
                                        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
                                }.buttonStyle(.plain)
                            }
                            if watchReady || insights.overall.analyzed > 0 { watchCard }
                            everydayCard(insights)
                        }
                    } else {
                        BraceContextInsightsCard(summary: insights)
                        AISActivityInsightsCard(summary: insights)
                        watchCard
                    }
                }
                .padding()
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("AIS Lifestyle")
            .navigationBarTitleDisplayMode(.inline)
            .refreshable {
                today = Date()
                manager.loadSessions()
                manager.updateConnection()
                manager.requestWatchUpdate(force: true)
                if !demoMode { await automatic.refresh() }
            }
            .onAppear { today = Date() }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                today = Date()
            }
            .sheet(isPresented: $showCheckIn) { PatientCheckInSheet(journal: journal, day: today) }
            .onChange(of: phase) { _, value in if value != .active { revealed = false } }
            .onChange(of: discreet) { _, _ in revealed = false }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(today.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                .font(.subheadline).foregroundStyle(.secondary)
            Text(demoMode ? "Activity preview" : "Your day")
                .font(.title.bold())
        }
    }

    private var checkInCard: some View {
        let entry = journal.checkIn(for: today)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "heart.text.square.fill")
                    .font(.title2).foregroundStyle(.pink)
                    .frame(width: 44, height: 44)
                    .background(Color.pink.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                VStack(alignment: .leading, spacing: 4) {
                    Text(entry?.comfort == nil ? "How do you feel?" : "Today's check-in")
                        .font(.headline)
                    Text(entry?.comfort == nil ? "Optional check-in" : "Saved in your private journal.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            if let entry {
                HStack(spacing: 8) {
                    if let score = entry.comfort { miniScore("Comfort", score) }
                    if let score = entry.energy { miniScore("Energy", score) }
                    if let score = entry.mood { miniScore("Mood", score) }
                }
                if let pain = entry.pain {
                    Text("Pain or discomfort: \(pain)/10")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                if let comfort = entry.comfort, comfort <= 2 {
                    Text("You marked comfort as low. You can add context for your next care visit.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            if entry?.comfort == nil {
                HStack(spacing: 8) {
                    quickComfort("Good", score: 5, icon: "face.smiling")
                    quickComfort("Okay", score: 3, icon: "minus.circle")
                    quickComfort("Difficult", score: 1, icon: "heart.text.square")
                }
            }
            Button {
                showCheckIn = true
            } label: {
                Label(entry == nil ? "Add details (optional)" : "Edit or add details", systemImage: "square.and.pencil")
                    .font(.subheadline)
                    .frame(maxWidth: .infinity, minHeight: 28)
            }
            .buttonStyle(.bordered)
            .tint(.teal)
            JournalErrorView(journal: journal)
        }
        .padding(16)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
    }

    private func quickComfort(_ label: String, score: Int, icon: String) -> some View {
        Button {
            var saved = journal.checkIn(for: today) ?? PatientCheckIn()
            saved.comfort = score
            journal.saveCheckIn(saved, for: today)
        } label: {
            VStack(spacing: 5) {
                Image(systemName: icon).font(.title2).foregroundStyle(.teal)
                Text(label).font(.caption.weight(.medium)).foregroundStyle(.primary)
            }
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(Color.teal.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Comfort: " + label)
    }

    private func miniScore(_ title: String, _ score: Int) -> some View {
        VStack(spacing: 4) {
            Text("\(score)/5").font(.headline).monospacedDigit()
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(Color.pink.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
    }

    private var watchCard: some View {
        NavigationLink {
            WatchSetupView(manager: manager)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "applewatch").font(.title2).foregroundStyle(.teal)
                    .frame(width: 42, height: 42)
                    .background(Color.teal.opacity(0.12), in: RoundedRectangle(cornerRadius: 13))
                VStack(alignment: .leading, spacing: 4) {
                    Text(watchReady ? manager.connection : "Connect Apple Watch")
                        .font(.headline).foregroundStyle(.primary)
                    Text(manager.watchLink.detail)
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
            }
            .padding(14)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain)
    }

    private func everydayCard(_ insights: BraceAwareDaySummary) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("For your routine").font(.headline)
            if insights.wearing.analyzed > 0 && insights.wearing.longestSitting > 0 {
                Text("Log any discomfort and discuss concerns with your care team.")
                    .font(.subheadline).foregroundStyle(.secondary)
            } else if insights.overall.analyzed == 0 {
                Text("Start monitoring on your watch. Updates may be delayed.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            NavigationLink {
                ReminderSettingsView()
            } label: {
                HStack {
                    Label("My reminders", systemImage: "bell")
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption.bold())
                }
            }
            Divider()
            NavigationLink {
                LifestyleGuidanceView()
            } label: {
                HStack {
                    Label("Lifestyle guidance", systemImage: "book")
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption.bold())
                }
            }
        }
        .padding(16)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }
}

// MARK: - General guidance (not computed from sensor predictions)
private struct LifestyleGuidanceView: View {
    var body: some View {
        List {
            Section {
                Text("General guidance. Follow your care plan; partial recordings cannot verify guideline targets.")
                    .font(.subheadline)
            }
            Section("Movement") {
                Text("WHO: ages 5–17, average 60 min/day of moderate-to-vigorous activity across the week. Follow your clinician’s instructions.")
                Link("WHO physical activity guidelines",
                     destination: URL(string: "https://iris.who.int/bitstream/handle/10665/336656/9789240015128-eng.pdf")!)
                Text("The movement estimate in this app does not measure exercise intensity.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Sitting") {
                Text("Limit recreational screen time. Estimated sitting is not total sedentary time.")
                Link("WHO sedentary behaviour guidelines",
                     destination: URL(string: "https://iris.who.int/bitstream/handle/10665/336656/9789240015128-eng.pdf")!)
            }
            Section("Rest") {
                Text("Ages 13–18: 8–10 hours of sleep per 24 hours. Keep a regular routine.")
                Link("CDC · Sleep and health",
                     destination: URL(string: "https://www.cdc.gov/healthy-schools/sleep/")!)
                Text("Motion estimates may confuse quiet wake with sleep; not sleep quality or diagnosis.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("School and everyday life") {
                Text("Use check-ins to recall your routine. Discuss difficulties with your care team or a trusted adult.")
                Text("Choose study-break reminders. Diary entries are optional.")
            }
            Section("Research behind your insights") {
                Link("AIS activity and sedentary time (Chopra et al., 2020)",
                     destination: URL(string: "https://doi.org/10.1371/journal.pone.0238181")!)
                Link("AIS movement behaviors and quality of life (Sun et al., 2024)",
                     destination: URL(string: "https://doi.org/10.1186/s12889-024-19753-7")!)
                Text("Research informs tracking; your estimates do not establish causes.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Living with scoliosis") {
                Text("Follow your clinician’s activity and brace instructions. Discuss pain or concerns with your care team.")
                Link("Scoliosis Research Society · Bracing",
                     destination: URL(string: "https://www.srs.org/Patients/Diagnosis-And-Treatment/Bracing")!)
                Link("Scoliosis Research Society · Living with scoliosis",
                     destination: URL(string: "https://www.srs.org/Patients/Diagnosis-And-Treatment/Living-with-Scoliosis")!)
            }
        }
        .navigationTitle("Lifestyle guidance")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// Patient-facing wellbeing trends; missing days remain explicitly missing.
private struct PatientWeekOverview: View {
    @ObservedObject var journal: PatientJournalStore
    @EnvironmentObject private var manager: ResearchManager
    let today: Date
    @AppStorage("AISLifestyleSleepReportsV1") private var sleepJSON = "[]"

    private var dates: [Date] {
        (0..<7).reversed().compactMap { Calendar.current.date(byAdding: .day, value: -$0, to: today) }
    }
    private var rests: [SavedRestReport] {
        SavedRestReport.decode(sleepJSON).filter { !$0.simulated && $0.analyzedSeconds > 0 }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Your wellbeing this week").font(.title2.bold())
            Text("Review what you recorded and how you felt. There is no overall health score.")
                .font(.subheadline).foregroundStyle(.secondary)
            feelingCard
            pairedRoutineCard
            if journal.data.braceEnabled || !journal.data.wear.isEmpty { braceCard }
            restCard
        }
    }
    private var feelingCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("How you felt", systemImage: "heart.text.square")
                .font(.headline).foregroundStyle(.pink)
            if !dates.contains(where: { journal.checkIn(for: $0) != nil }) {
                Text("No check-ins this week. Add one in Today or Journal when you feel ready.")
                    .font(.subheadline).foregroundStyle(.secondary)
            } else {
                ForEach(dates, id: \.self) { date in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                            .font(.subheadline.weight(.semibold))
                        if let entry = journal.checkIn(for: date) {
                            HStack(spacing: 6) {
                                weekScore("Comfort", entry.comfort, 5)
                                weekScore("Energy", entry.energy, 5)
                                weekScore("Mood", entry.mood, 5)
                                weekScore("Pain", entry.pain, 10)
                            }
                            if !entry.contexts.isEmpty || !entry.note.isEmpty {
                                Text("Notes in Journal").font(.caption2).foregroundStyle(.secondary)
                            }
                        } else {
                            Text("Not logged").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    if date != dates.last { Divider() }
                }
            }
        }
        .padding(16)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }
    private var pairedRoutineCard: some View {
        let real = manager.sessions.filter { !$0.simulated }
        let rows = dates.compactMap { day -> (date: Date, comfort: Int, activity: BraceContextMetrics, night: NightSummary?)? in
            guard let comfort = journal.checkIn(for: day)?.comfort else { return nil }
            let summary = BraceAwareDaySummary(date: day, sessions: real, confirmedWear: journal.data.wear)
            guard summary.wearing.analyzed > 0 else { return nil }
            let night = manager.nights.first { $0.complete && Calendar.current.isDate($0.end, inSameDayAs: day) }
            return (day, comfort, summary.wearing, night)
        }
        return VStack(alignment: .leading, spacing: 12) {
            Label("Comfort & brace activity", systemImage: "heart.text.square")
                .font(.headline).foregroundStyle(.purple)
            if rows.isEmpty {
                Text("When you have both a comfort check-in and brace-on activity for a day, they will appear together here.")
                    .font(.subheadline).foregroundStyle(.secondary)
            } else {
                ForEach(rows.indices, id: \.self) { index in
                    let row = rows[index]
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(row.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Text("Comfort \(row.comfort)/5").font(.subheadline.weight(.medium)).foregroundStyle(.pink)
                        }
                        LabeledContent("Brace-on sitting", value: lifestyleTime(row.activity.sitting))
                            .font(.subheadline)
                        Text(lifestyleTime(row.activity.analyzed) + " of brace-on activity analyzed")
                            .font(.caption).foregroundStyle(.secondary)
                        if let night = row.night {
                            Text("Night estimate: " + lifestyleTime(night.sleep) + " / " + lifestyleTime(night.analyzed) + " analyzed")
                                .font(.caption).foregroundStyle(.indigo)
                        }
                    }
                    if index != rows.count-1 { Divider() }
                }
            }
            Text("Review patterns for your visit. Coverage varies; these records do not show causes.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(16)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }

    private func weekScore(_ name: String, _ score: Int?, _ range: Int) -> some View {
        VStack(spacing: 4) {
            Text(score.map { "\($0)/\(range)" } ?? "—").font(.subheadline.weight(.semibold)).monospacedDigit()
            Text(name).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 7)
        .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 8))
    }
    private var braceCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Brace wear", systemImage: "clock.badge.checkmark")
                .font(.headline).foregroundStyle(.indigo)
            ForEach(dates, id: \.self) { date in
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                            .font(.subheadline)
                        Spacer()
                        Text(journal.confirmedWear(on: date).map(lifestyleTime) ?? "Not logged")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    if let seconds = journal.confirmedWear(on: date) {
                        let calendar = Calendar.current
                        let span = calendar.dateInterval(of: .day, for: date)?.duration ?? 86400
                        ProgressView(value: min(1, seconds / span))
                            .tint(.indigo)
                            .accessibilityLabel("Confirmed fraction of the day")
                    }
                }
            }
            Text("Confirmed wear only. Unlogged time is unknown; not a treatment score.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(16)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }
    private var restCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Sleep · in-app model", systemImage: "moon.stars.fill")
                .font(.headline).foregroundStyle(.indigo)
            ForEach(dates, id: \.self) { date in
                let automaticNight = manager.nights.first { Calendar.current.isDate($0.end, inSameDayAs: date) && $0.complete }
                let report = rests.filter { Calendar.current.isDate($0.recordingEnd, inSameDayAs: date) }
                    .max { $0.recordingEnd < $1.recordingEnd }
                HStack(alignment: .top) {
                    Text(date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                        .font(.subheadline)
                    Spacer()
                    if let automaticNight {
                        VStack(alignment: .trailing, spacing: 3) {
                            Text(lifestyleTime(automaticNight.sleep)).font(.subheadline.weight(.medium))
                            Text(lifestyleTime(automaticNight.analyzed) + " / " + lifestyleTime(automaticNight.planned) + " analyzed")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    } else if let report {
                        VStack(alignment: .trailing, spacing: 3) {
                            Text(lifestyleTime(report.estimatedSleep)).font(.subheadline.weight(.medium))
                            Text(lifestyleTime(report.analyzedSeconds) + " analyzed")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    } else {
                        Text("No estimate").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Text("Automatic or manual estimates. Missing time is not sleep.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(16)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }
}

// MARK: - Seven day trends
private struct LifestyleTrendsView: View {
    @ObservedObject var manager: ResearchManager
    @ObservedObject var journal: PatientJournalStore
    @EnvironmentObject private var automatic: AutomaticHealthStore
    @Binding var demoMode: Bool
    let showInternalTools: Bool
    @State private var today = Date()
    @State private var movementTab = true
    @State private var showHealthSupplement = false

    private var days: [DailyLifestyleSummary] {
        let calendar = Calendar.current
        let selected = manager.sessions.filter { $0.simulated == demoMode }
        return (0..<7).reversed().compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
            return DailyLifestyleSummary(date: date, sessions: selected, calendar: calendar)
        }
    }

    var body: some View {
        let recentDays = days
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    #if DEBUG
                    if showInternalTools { LifestyleSourcePicker(demoMode: $demoMode) }
                    #endif
                    if !demoMode {
                        Picker("Trend type", selection: $movementTab) {
                            Text("Wellbeing").tag(false)
                            Text("Brace & activity").tag(true)
                        }
                        .pickerStyle(.segmented)
                    }
                    if !demoMode && !movementTab {
                        PatientWeekOverview(journal: journal, today: today)
                        if automatic.enabled {
                            DisclosureGroup("Supplementary Apple Health", isExpanded: $showHealthSupplement) {
                                AutomaticWeekCard(today: today, sleepOnly: true)
                            }
                        }
                    } else {
                        BraceContextWeekCard(today: today, sessions: manager.sessions.filter { $0.simulated == demoMode },
                                             confirmedWear: demoMode ? [] : journal.data.wear)
                        activityWeek(recentDays)
                        if !demoMode && automatic.enabled {
                            DisclosureGroup("Supplementary Apple Health", isExpanded: $showHealthSupplement) {
                                AutomaticWeekCard(today: today, sleepOnly: false)
                            }
                        }
                    }
                }
                .padding()
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Trends")
            .refreshable {
                today = Date()
                manager.loadSessions()
                if !demoMode { await automatic.refresh() }
            }
            .onAppear { today = Date() }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                today = Date()
            }
        }
    }

    private func activityWeek(_ recentDays: [DailyLifestyleSummary]) -> some View {
        VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Activity from our motion model").font(.title2.bold())
                        Text("Compare the activity detected during your watch recordings.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    if recentDays.contains(where: { $0.hasPredictions }) {
                        HStack(spacing: 12) {
                            LifestyleMetricCard(
                                title: "Movement detected",
                                value: lifestyleTime(recentDays.reduce(0) { $0 + $1.movementSeconds }),
                                detail: "Walking, jogging and stairs",
                                icon: "figure.walk",
                                tint: .teal
                            )
                            LifestyleMetricCard(
                                title: "Sitting detected",
                                value: lifestyleTime(recentDays.reduce(0) { $0 + $1.sittingSeconds }),
                                detail: "Estimated recorded sitting",
                                icon: "chair.lounge",
                                tint: .orange
                            )
                        }
                    } else {
                        Text("No completed activity predictions in this period yet.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        Text("Day by day").font(.headline)
                        ForEach(recentDays) { day in
                            VStack(alignment: .leading, spacing: 7) {
                                HStack {
                                    Text(day.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                                        .font(.subheadline.weight(.medium))
                                    Spacer()
                                    Text(day.recordedSeconds > 0 ? lifestyleTime(day.recordedSeconds) + " recorded" : "No recordings")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                if day.hasPredictions {
                                    HStack {
                                        Label(lifestyleTime(day.movementSeconds), systemImage: "figure.walk")
                                            .foregroundStyle(.teal)
                                        Spacer()
                                        Label(lifestyleTime(day.sittingSeconds), systemImage: "chair.lounge")
                                            .foregroundStyle(.orange)
                                    }
                                    .font(.subheadline)
                                    GeometryReader { proxy in
                                        let classified = day.classifiedSeconds
                                        HStack(spacing: 0) {
                                            Rectangle().fill(Color.teal)
                                                .frame(width: proxy.size.width * CGFloat(day.movementSeconds / classified))
                                            Rectangle().fill(Color.orange)
                                                .frame(width: proxy.size.width * CGFloat(day.sittingSeconds / classified))
                                            Rectangle().fill(Color.gray.opacity(0.25))
                                        }
                                    }
                                    .frame(height: 8)
                                    .clipShape(Capsule())
                                    Text("Recognized: " + lifestyleTime(day.classifiedSeconds))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                } else if day.recordedSeconds > 0 {
                                    Text("Activity not classified")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            if day.id != recentDays.last?.id { Divider() }
                        }
                        HStack(spacing: 14) {
                            Label("Movement", systemImage: "circle.fill").foregroundStyle(.teal)
                            Label("Sitting", systemImage: "circle.fill").foregroundStyle(.orange)
                            Label("Other / standing", systemImage: "circle.fill").foregroundStyle(.secondary)
                        }
                        .font(.caption2)
                        .padding(.top, 4)
                        Text("Recognized activity only, not the whole day. Missing ≠ zero.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding()
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
        }
    }
}

// MARK: - Research
struct ResearchRootView: View {
    @ObservedObject var manager: ResearchManager

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink {
                        DashboardView(manager: manager)
                    } label: {
                        Label("Research dashboard", systemImage: "square.grid.2x2")
                    }
                    NavigationLink {
                        SessionsView(manager: manager)
                    } label: {
                        Label("Recording history", systemImage: "waveform.path")
                    }
                } header: {
                    Text("Data analysis")
                } footer: {
                    Text("Inspect sensor signals, model windows and CSV recordings. Simulated data remains separate from real-world evidence.")
                }
                Section("Saved data") {
                    LabeledContent("Recordings", value: String(manager.sessions.count))
                    LabeledContent("Sensor samples", value: String(manager.totalSamples))
                    Button("Refresh saved recordings") {
                        manager.loadSessions()
                    }
                    Button("Create simulated recording") {
                        manager.createDemoSession()
                    }
                    if !manager.message.isEmpty {
                        Text(manager.message).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Research")
        }
    }
}

// MARK: - Dashboard
struct DashboardView: View {
    @ObservedObject var manager: ResearchManager
    // Simulation selected initially for the current simulator testing workflow.
    @State private var showSimulated = true

    private var activitySummary: ActivitySummary {
        ActivitySummary(sessions: manager.sessions.filter {
            $0.simulated == showSimulated && !$0.isPassive
        })
    }
    private let columns = [
        GridItem(.flexible()),
        GridItem(.flexible())
    ]
    var body: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Research Dashboard")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Label(
                            manager.connection,
                            systemImage: "applewatch"
                        )
                        .font(.subheadline)
                        .foregroundStyle(.teal)
                    }
                    .frame(
                        maxWidth: .infinity,
                        alignment: .leading
                    )
                    .padding()
                    .background(
                        Color.teal.opacity(0.10),
                        in: RoundedRectangle(
                            cornerRadius: 18
                        )
                    )
                    LazyVGrid(columns: columns, spacing: 12) {
                        statCard(
                            "Sessions",
                            "\(manager.sessions.count)",
                            "folder"
                        )
                        statCard(
                            "Total Samples",
                            "\(manager.totalSamples)",
                            "waveform"
                        )
                        statCard(
                            "Recording Time",
                            String(
                                format: "%.1f s",
                                manager.totalDuration
                            ),
                            "clock"
                        )
                        statCard(
                            "Target Rate",
                            "20 Hz",
                            "speedometer"
                        )
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Activity Monitoring")
                            .font(.headline)
                        Picker("Data source", selection: $showSimulated) {
                            Text("Real").tag(false)
                            Text("Simulated").tag(true)
                        }
                        .pickerStyle(.segmented)
                        ActivitySummaryView(summary: activitySummary, simulated: showSimulated)
                    }
                    if let latest = manager.sessions.first {
                        Text("Latest Recording")
                            .font(.headline)
                        VStack(alignment: .leading) {
                            HStack {
                                Text("Reference: " + latest.activity)
                                    .font(.headline)
                                Spacer()
                                if latest.simulated {
                                    Text("SIMULATED")
                                        .font(.caption2)
                                        .foregroundStyle(.orange)
                                }
                            }
                            Text(latest.brace)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            MotionChart(
                                samples: latest.samples,
                                gyroscope: false
                            )
                            .frame(height: 180)
                            NavigationLink {
                                SessionDetailView(
                                    record: latest
                                )
                            } label: {
                                Label(
                                    "View Full Analysis",
                                    systemImage: "arrow.right"
                                )
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                        }
                        .padding()
                        .background(
                            Color(uiColor:
                                .secondarySystemGroupedBackground
                            ),
                            in: RoundedRectangle(
                                cornerRadius: 18
                            )
                        )
                    } else {
                        ContentUnavailableView(
                            "No Recordings",
                            systemImage: "waveform",
                            description: Text(
                                "Import a CSV or create a demo session to explore the dashboard."
                            )
                        )
                    }
                    Button {
                        manager.createDemoSession()
                    } label: {
                        Label(
                            "Create Demo Session",
                            systemImage: "plus.circle"
                        )
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    Text(manager.message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding()
            }
            .background(
                Color(uiColor: .systemGroupedBackground)
            )
            .navigationTitle("Research Dashboard")
    }
    private func statCard(
        _ title: String,
        _ value: String,
        _ icon: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(.teal)
            Text(value)
                .font(.title2.bold())
                .monospacedDigit()
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(
            maxWidth: .infinity,
            alignment: .leading
        )
        .padding()
        .background(
            Color(uiColor:
                .secondarySystemGroupedBackground
            ),
            in: RoundedRectangle(cornerRadius: 16)
        )
    }
}

// MARK: - Activity Monitoring UI

struct ActivitySummaryView: View {
    let summary: ActivitySummary
    let simulated: Bool

    private func durationText(_ seconds: Double) -> String {
        if seconds >= 60 {
            return String(format: "%.1f min", seconds / 60.0)
        }
        return String(format: "%.1f s", seconds)
    }

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 14) {
                if simulated {
                    Label("Simulation data only", systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }

                if summary.sessionCount == 0 {
                    Text("No recordings for this data source.")
                        .foregroundStyle(.secondary)
                        .font(.subheadline)
                } else {
                    LabeledContent("Recorded time", value: durationText(summary.recordingSeconds))
                    LabeledContent("Predicted sitting", value: summary.windowCount > 0 ? durationText(summary.sittingSeconds) : "—")
                    LabeledContent("Classified time", value: durationText(summary.classifiedSeconds))
                    LabeledContent("Independent windows", value: String(summary.windowCount))

                    VStack(alignment: .leading, spacing: 5) {
                        LabeledContent("Classification coverage",
                                       value: String(format: "%.1f%%", summary.coverage * 100))
                        ProgressView(value: summary.coverage)
                            .tint(.teal)
                    }

                    Divider()

                    if summary.windowCount == 0 {
                        Text("No completed prediction windows. Record a new session using the updated watch app.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Estimated activity distribution")
                            .font(.subheadline.bold())

                        ForEach(ActivitySummary.labels, id: \.self) { label in
                            VStack(spacing: 4) {
                                LabeledContent(label, value: durationText(summary.duration(for: label)))
                                ProgressView(value: summary.duration(for: label) / summary.classifiedSeconds)
                                    .tint(label == "Sitting" ? Color.orange : Color.teal)
                            }
                            .font(.subheadline)
                        }
                    }

                    if summary.legacySessionCount > 0 {
                        Text("\(summary.legacySessionCount) older recording(s) have no independent-window markers; their time is included in recorded time only.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Text("One completed window represents approximately 5 seconds. Coverage is estimated classified time divided by recorded time. Predicted sitting is not a clinical measure of sedentary behaviour.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .monospacedDigit()
        }
    }
}


// MARK: - Motion Chart
struct MotionChart: View {
    let samples: [MotionSample]
    let gyroscope: Bool
    var body: some View {
        Chart {
            ForEach(samples) { sample in
                LineMark(
                    x: .value("Time", sample.time),
                    y: .value(
                        "X",
                        gyroscope ? sample.gx : sample.ax
                    )
                )
                .foregroundStyle(by: .value("Axis", "X"))
                LineMark(
                    x: .value("Time", sample.time),
                    y: .value(
                        "Y",
                        gyroscope ? sample.gy : sample.ay
                    )
                )
                .foregroundStyle(by: .value("Axis", "Y"))
                LineMark(
                    x: .value("Time", sample.time),
                    y: .value(
                        "Z",
                        gyroscope ? sample.gz : sample.az
                    )
                )
                .foregroundStyle(by: .value("Axis", "Z"))
            }
        }
        .chartForegroundStyleScale([
            "X": Color.red,
            "Y": Color.green,
            "Z": Color.blue
        ])
        .chartXAxisLabel("Time (s)")
        .chartYAxisLabel(
            gyroscope ? "rad/s" : "g"
        )
    }
}

// MARK: - Sessions
struct SessionsView: View {
    @ObservedObject var manager: ResearchManager
    @State private var filter = "All"
    private var filteredSessions: [ResearchSession] {
        switch filter {
        case "Real":
            return manager.sessions.filter {
                !$0.simulated
            }
        case "Simulated":
            return manager.sessions.filter {
                $0.simulated
            }
        default:
            return manager.sessions
        }
    }
    var body: some View {
            VStack {
                Picker("Data Type", selection: $filter) {
                    Text("All").tag("All")
                    Text("Real").tag("Real")
                    Text("Simulated").tag("Simulated")
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                List {
                    ForEach(filteredSessions) { record in
                        NavigationLink {
                            SessionDetailView(
                                record: record
                            )
                        } label: {
                            HStack(spacing: 14) {
                                Image(
                                    systemName: "waveform"
                                )
                                .foregroundStyle(.teal)
                                .font(.title2)
                                VStack(
                                    alignment: .leading,
                                    spacing: 5
                                ) {
                                    Text(record.activity)
                                        .font(.headline)
                                    Text(record.brace)
                                        .font(.subheadline)
                                    Text(
                                        record.isPassive ? "\(record.passiveWindows.count) windows · 3-axis model" : "\(record.samples.count) samples"
                                    )
                                    .font(.caption)
                                    .foregroundStyle(
                                        .secondary
                                    )
                                    Text(
                                        record.date.formatted(
                                            date: .abbreviated,
                                            time: .shortened
                                        )
                                    )
                                    .font(.caption2)
                                    .foregroundStyle(
                                        .secondary
                                    )
                                }
                                Spacer()
                                Text(
                                    record.simulated
                                    ? "Demo"
                                    : "Real"
                                )
                                .font(.caption)
                                .foregroundStyle(
                                    record.simulated
                                    ? Color.orange
                                    : Color.green
                                )
                            }
                            .padding(.vertical, 4)
                        }
                    }
                    .onDelete { offsets in
                        let records = offsets.map {
                            filteredSessions[$0]
                        }
                        for record in records {
                            manager.deleteSession(record)
                        }
                    }
                }
            }
            .navigationTitle("Sessions")
    }
}

// MARK: - Session Analysis
struct SessionDetailView: View {
    let record: ResearchSession
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                GroupBox("Session Information") {
                    VStack(spacing: 12) {
                        infoRow(record.isPassive ? "Analysis type" : "Reference Activity", record.activity)
                        infoRow("Brace Status", record.brace)
                        infoRow(
                            "Data Source",
                            record.simulated
                            ? "Simulated"
                            : "Real Sensor"
                        )
                        if record.isPassive {
                            infoRow("Source model", "3-axis acceleration")
                            infoRow("Valid 5s windows", String(record.passiveWindows.count))
                            infoRow("Analyzed duration", lifestyleTime(record.passiveAnalyzed))
                        } else {
                        infoRow(
                            "Samples",
                            "\(record.samples.count)"
                        )
                        infoRow(
                            "Duration",
                            String(
                                format: "%.2f s",
                                record.duration
                            )
                        )
                        infoRow(
                            "Actual Sampling Rate",
                            String(
                                format: "%.2f Hz",
                                record.frequency
                            )
                        )
                        }
                    }
                }
                if record.simulated {
                    Label(
                        "Simulation data — not for research validation",
                        systemImage: "info.circle"
                    )
                    .font(.caption)
                    .foregroundStyle(.orange)
                }
                Text("Activity Recognition")
                    .font(.headline)
                if record.isPassive {
                    let summary = ActivitySummary(sessions: [record])
                    GroupBox("Analyzed activity") {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(ActivitySummary.labels, id: \.self) { label in
                                LabeledContent(label, value: lifestyleTime(summary.duration(for: label)))
                            }
                            Text("Valid windows only. Time without usable sensor data is excluded.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                } else {
                    ActivitySummaryView(summary: ActivitySummary(sessions: [record]), simulated: record.simulated)
                }
                if record.isPassive {
                    Text("Automatic summaries contain predictions and their timestamps, not raw sensor streams. Export CSV for the individual model windows and recorded brace context.")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                GroupBox("Accelerometer") {
                    MotionChart(
                        samples: record.samples,
                        gyroscope: false
                    )
                    .frame(height: 220)
                }
                GroupBox("Gyroscope") {
                    MotionChart(
                        samples: record.samples,
                        gyroscope: true
                    )
                    .frame(height: 220)
                }
                }
                ShareLink(item: record.fileURL) {
                    Label(
                        "Export CSV",
                        systemImage: "square.and.arrow.up"
                    )
                    .frame(maxWidth: .infinity)
                    .padding(6)
                }
                .buttonStyle(.borderedProminent)
                .tint(.teal)
                Text("Session ID")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(record.id)
                    .font(.caption2)
                    .textSelection(.enabled)
            }
            .padding()
        }
        .navigationTitle("Session Analysis")
        .navigationBarTitleDisplayMode(.inline)
    }
    private func infoRow(
        _ label: String,
        _ value: String
    ) -> some View {
        HStack {
            Text(label)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .fontWeight(.medium)
        }
        .font(.subheadline)
    }
}

// MARK: - Patient settings
private struct WatchSetupView: View {
    @ObservedObject var manager: ResearchManager

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: "applewatch")
                        .font(.title2).foregroundStyle(.teal)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(manager.connection).font(.headline)
                        Text(manager.watchLink.detail)
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if manager.watchLink.ready {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                            .accessibilityHidden(true)
                    } else if manager.watchLink == .checking {
                        ProgressView()
                    }
                }
                if let last = manager.lastWatchReceipt {
                    LabeledContent("Last received", value: last.formatted(date: .abbreviated, time: .shortened))
                        .font(.subheadline)
                }
                Button("Check connection") { manager.updateConnection() }
                Button("Request watch update") { manager.requestWatchUpdate(force: true) }
                    .disabled(manager.watchLink != .reachable)
            }
            Section("Get started") {
                step("Pair your watch", note: "Use the iPhone Watch app.", complete: manager.watchLink.ready || manager.watchLink == .needsApp, icon: "applewatch")
                step("Install AIS Lifestyle", note: "In Watch → My Watch, install the app if needed.", complete: manager.watchLink.ready, icon: "arrow.down.circle")
                step("Start monitoring", note: "Open AIS Lifestyle on your watch. Tap Monitor, then Enable.", complete: false, icon: "waveform.path")
                step("Automatic updates", note: "Open either app to catch up. Use Refresh now on the watch only if needed.", complete: false, icon: "arrow.clockwise")
            }
            Section("If data is missing") {
                Text("Keep Bluetooth and Wi-Fi on. Open both apps. Background transfers may take time.")
                    .font(.subheadline)
                Text("A paired watch can sync even when it is not immediately reachable. Activity results are delayed.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Apple Watch")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { manager.updateConnection() }
    }
    private func step(_ title: String, note: String, complete: Bool, icon: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: complete ? "checkmark.circle.fill" : icon)
                .foregroundStyle(complete ? Color.green : Color.teal)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(note).font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(complete ? "Done" : "")
    }
}

private struct SettingsView: View {
    @ObservedObject var manager: ResearchManager
    @ObservedObject var journal: PatientJournalStore
    @Binding var internalTools: Bool
    @Binding var demoMode: Bool
    @State private var showImporter = false
    @State private var confirmClear = false
    @State private var confirmBraceHistoryClear = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Apple Watch") {
                    NavigationLink { WatchSetupView(manager: manager) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Label(manager.connection, systemImage: "applewatch")
                            Text(manager.watchLink.detail).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Button("Check connection") { manager.updateConnection() }
                }
                Section("Supplementary data") {
                    NavigationLink { HealthConnectionView() } label: {
                        Label("Apple Health", systemImage: "heart.circle")
                    }
                }
                Section("Make it yours") {
                    NavigationLink { PrivateSpaceView() } label: { Label("My space", systemImage: "lock.shield") }
                    NavigationLink { ReminderSettingsView() } label: { Label("My reminders", systemImage: "bell") }
                    NavigationLink { BraceDiaryView(journal: journal) } label: { Label("Brace diary", systemImage: "clock.badge.checkmark") }
                    NavigationLink { LifestyleGuidanceView() } label: { Label("Lifestyle guidance", systemImage: "book") }
                }
                Section("Your data") {
                    NavigationLink { PatientRecordingsView(manager: manager) } label: {
                        Label("My watch recordings", systemImage: "applewatch")
                    }
                    NavigationLink { CareSummaryView(journal: journal, manager: manager) } label: {
                        Label("Visit summary", systemImage: "doc.text")
                    }
                    NavigationLink { ActivityValidationView(manager: manager) } label: {
                        Label("Activity tests", systemImage: "checkmark.circle")
                    }
                    NavigationLink { NightHistoryView(manager: manager) } label: {
                        Label("Manage sleep estimates", systemImage: "moon.stars")
                    }
                    Button("Clear received watch brace history", role: .destructive) { confirmBraceHistoryClear = true }
                    Button("Clear manual journal", role: .destructive) { confirmClear = true }
                    Text("Journal stays on this device. Share summaries yourself. Clearing it keeps recordings and reminders.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                JournalErrorView(journal: journal)
                Section("About") {
                    LabeledContent("App", value: "AIS Lifestyle")
                    LabeledContent("Version", value: "2.8")
                    Text("Experimental tool. Not for diagnosis, progression or treatment decisions.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                #if DEBUG
                Section {
                    Toggle("Internal testing tools", isOn: $internalTools)
                    if internalTools {
                        Toggle("View simulated sensor data", isOn: $demoMode)
                        NavigationLink { DashboardView(manager: manager) } label: {
                            Label("Research dashboard", systemImage: "testtube.2")
                        }
                        NavigationLink { SessionsView(manager: manager) } label: {
                            Label("Research recordings", systemImage: "waveform.path")
                        }
                        Button("Import CSV") { showImporter = true }
                        Button("Create simulated recording") { manager.createDemoSession() }
                        if !manager.message.isEmpty {
                            Text(manager.message).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                } header: { Text("Developer testing") } footer: {
                    Text("Debug builds only. Simulated sensor data stays separate from the patient journal and visit summary.")
                }
                #endif
            }
            .navigationTitle("Settings")
            .confirmationDialog("Clear received watch brace entries?", isPresented: $confirmBraceHistoryClear, titleVisibility: .visible) {
                Button("Clear received entries", role: .destructive) { manager.deleteWatchBraceHistory() }
            } message: {
                Text("Confirmed diary entries and activity recordings remain. This does not remove original watch data.")
            }
            .confirmationDialog("Clear your manual journal?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Clear check-ins and brace entries", role: .destructive) { journal.clearJournal() }
            } message: {
                Text("This clears the manual brace timer and target. My space check-ins, Watch exercise logs, recordings, sleep estimates and reminders stay separate.")
            }
            #if DEBUG
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.commaSeparatedText], allowsMultipleSelection: false) { result in
                switch result {
                case .success(let urls):
                    if let url = urls.first { manager.importCSV(url) }
                case .failure:
                    manager.message = "Import cancelled or failed"
                }
            }
            #endif
        }
    }
}

#Preview {
    ContentView()
}


// MARK: - Self-labelled tests (research evidence, not daily summary)
private struct ActivityValidationView: View {
    @ObservedObject var manager: ResearchManager
    @State private var confirmDelete = false
    private var refs: [ReferenceValidationPacket.Reference] {
        manager.validationPackets.compactMap(\.reference).sorted { $0.start > $1.start }
    }
    var body: some View {
        List {
            Section {
                Text("On your watch, open Help & status → Activity test. Choose sitting, standing or walking, maintain it for 1–3 minutes and tap Finish. Results appear after analysis.")
                    .font(.subheadline)
                Text("Self-labelled test windows only. First and last 5 seconds and missing windows are excluded. Model outputs are not corrected.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Reference tests") {
                if refs.isEmpty {
                    Text("No completed tests received yet.").foregroundStyle(.secondary)
                }
                ForEach(refs, id: \.id) { ref in
                    let result = resultFor(ref)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(ref.label).font(.headline)
                            Spacer()
                            Text(Date(timeIntervalSince1970: ref.start).formatted(date: .abbreviated, time: .shortened))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Text("\(result.count) of \(ref.expected) eligible windows analyzed")
                            .font(.subheadline)
                        if !result.isEmpty {
                            let matched = result.filter { $0.prediction == ref.label }.count
                            Text("\(matched)/\(result.count) matched your reference")
                                .font(.title3.bold()).foregroundStyle(.teal)
                            ForEach(ActivitySummary.labels, id: \.self) { label in
                                let count = result.filter { $0.prediction == label }.count
                                if count > 0 {
                                    LabeledContent(label, value: "\(count) windows")
                                        .font(.caption)
                                }
                            }
                        } else {
                            Text("Waiting for valid feature windows; no accuracy result yet.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }.padding(.vertical, 4)
                }
            }
            Section("Research export") {
                if !manager.validationPackets.isEmpty {
                    ShareLink(items: manager.validationPackets.map(\.fileURL)) {
                        Label("Export labelled CSV files", systemImage: "square.and.arrow.up")
                    }
                    Text("Includes reference intervals, 24 accelerometer model inputs, original predictions, scores and timestamps. Split by participant/session before evaluating a retrained model.")
                        .font(.caption).foregroundStyle(.secondary)
                    Button("Clear received tests", role: .destructive) { confirmDelete = true }
                } else {
                    Text("Saved tests can be exported here.").font(.caption).foregroundStyle(.secondary)
                }
            }
        }.navigationTitle("Activity tests")
            .confirmationDialog("Clear iPhone test files?", isPresented: $confirmDelete) {
                Button("Clear received tests", role: .destructive) { manager.clearValidation() }
            } message: { Text("This does not remove the watch's original files or daily activity records.") }
    }

    private func resultFor(_ ref: ReferenceValidationPacket.Reference) -> [ReferenceValidationPacket.Window] {
        let windows = manager.validationPackets.flatMap(\.windows).filter {
            $0.testID == ref.id && $0.monitor == ref.monitor && $0.reference == ref.label &&
                $0.start >= ref.start && $0.end <= ref.end
        }
        var byStart: [Double: ReferenceValidationPacket.Window] = [:]
        var conflicts = Set<Double>()
        for window in windows {
            if let old = byStart[window.start], old != window { conflicts.insert(window.start) }
            else { byStart[window.start] = window }
        }
        return byStart.filter { !conflicts.contains($0.key) }.map(\.value)
    }
}
