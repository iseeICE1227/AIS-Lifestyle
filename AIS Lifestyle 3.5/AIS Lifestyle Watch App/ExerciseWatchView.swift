import SwiftUI
import Foundation

struct ExerciseWatchLink: View {
    @ObservedObject private var store = ExerciseStore.shared

    var body: some View {
        NavigationLink {
            ExerciseWatchView()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "figure.pilates").foregroundStyle(.mint)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Exercises").font(.headline)
                    if let start = store.state.started {
                        Text(start, style: .timer).monospacedDigit().foregroundStyle(.mint)
                    } else {
                        TimelineView(.everyMinute) { context in
                            Text(progress(store.state, context.date)).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
            .padding(8)
            .background(Color.mint.opacity(0.13), in: RoundedRectangle(cornerRadius: 15))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private func progress(_ state: ExerciseState, _ date: Date) -> String {
    let number = state.log.count(date)
    if state.plan.active {
        let label = number.map { String($0) } ?? "–"
        return "\(label) / \(state.plan.target) logged"
    }
    return number.map { "\($0) completed" } ?? "Log a session"
}

private struct ExerciseWatchView: View {
    @ObservedObject private var store = ExerciseStore.shared
    @State private var recording = false
    @State private var ended = Date()
    @State private var discard = false
    @State private var clear = false
    private var state: ExerciseState { store.state }

    var body: some View {
        List {
            Section {
                NavigationLink { MotionCoachView() } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Label("Auto count", systemImage: "waveform.path.ecg").foregroundStyle(.mint)
                        TimelineView(.everyMinute) { context in
                            Text(state.log.reps(context.date).map { "\($0) Watch reps today" } ?? "Learn or recognize a movement")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }.disabled(state.started != nil)
                if state.started != nil { Text("Finish the timer to use Auto count.").font(.caption2) }
            }
            Section("Today") {
                TimelineView(.everyMinute) { context in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(progress(state, context.date)).font(.headline)
                        if let count = state.log.count(context.date), state.plan.active {
                            ProgressView(value: min(1, Double(count) / Double(state.plan.target))).tint(.mint)
                        }
                        if !state.plan.active { Text("Set a daily plan on iPhone.").font(.caption2) }
                    }
                }
                if let start = state.started {
                    Text(start, style: .timer).font(.title2.monospacedDigit()).foregroundStyle(.mint)
                    Button("Finish & log") { ended = Date(); recording = true }.tint(.mint)
                    Button("Discard timer", role: .destructive) { discard = true }
                } else {
                    Button { store.startTimer() } label: { Label("Start timer", systemImage: "timer") }
                        .tint(.mint)
                    Button { ended = Date(); recording = true } label: { Label("Log session", systemImage: "plus.circle") }
                }
                if let warning = store.syncWarning { Text(warning).foregroundStyle(.orange) }
                if let problem = store.problem { Text(problem).foregroundStyle(.orange).font(.caption2) }
            }
            Section("Log check") {
                Text("See a status here without a tap or alert. This turns off when the app relaunches.").font(.caption2)
                Toggle("Silent log check", isOn: Binding(get: { store.checksEnabled }, set: {
                    store.configure(allowed: $0, hour: state.hour)
                }))
                if store.checksEnabled {
                    Picker("Start hour", selection: Binding(get: { state.hour }, set: {
                        store.configure(allowed: true, hour: $0)
                    })) {
                        ForEach(0...21, id: \.self) { hour in
                            Text(String(format: "%02d:00", hour)).tag(hour)
                        }
                    }
                    if state.review?.day == ExerciseDay.key(Date()) {
                        Text("Time changes apply tomorrow.").font(.caption2).foregroundStyle(.secondary)
                    }
                    if let review = state.review, review.day == ExerciseDay.key(Date()) {
                        VStack(alignment: .leading) {
                            Text(store.pendingMessage ?? review.status)
                            if review.state == .waiting && review.due < review.closes {
                                Text("Recheck from " + review.due.formatted(date: .omitted, time: .shortened))
                            }
                        }.font(.caption2)
                    }
                    Text("Open the app during the two-hour window. After 10 minutes it checks the iPhone plan while active. The result reflects the last reply and may be out of date.")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            Section("Recent sessions") {
                if state.log.entries.isEmpty { Text("No entries yet").font(.caption) }
                ForEach(state.log.entries) { entry in
                    NavigationLink {
                        ExerciseDetailView(entry: entry)
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(entry.ended.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption2).foregroundStyle(.secondary)
                            Text(entry.details).font(.caption)
                        }
                    }
                }
                if !state.log.entries.isEmpty {
                    Button("Clear manual log", role: .destructive) { clear = true }
                }
            }
            Section {
                Button("Sync with iPhone") { store.resume(); store.evaluate() }
                Text(store.syncStatus).font(.caption2)
                Text("For prescribed scoliosis exercises. Motion estimates are separate from confirmed sessions. Neither verifies technique or measures spinal curvature.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Exercises")
        .sheet(isPresented: $recording) { ExerciseResultView(ended: ended) }
        .alert("Discard timer?", isPresented: $discard) {
            Button("Discard", role: .destructive) { store.discardTimer() }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Clear exercise log?", isPresented: $clear) {
            Button("Clear", role: .destructive) { store.remove(nil) }
            Button("Cancel", role: .cancel) {}
        } message: { Text("The paired phone will also clear these entries on the next sync.") }
    }
}

private struct ExerciseDetailView: View {
    let entry: ExerciseEntry
    @Environment(\.dismiss) private var dismiss
    @State private var confirm = false
    @ObservedObject private var store = ExerciseStore.shared

    var body: some View {
        List {
            Text(entry.day)
            Text(entry.details)
            Button("Delete entry", role: .destructive) { confirm = true }
            if let problem = store.problem { Text(problem).font(.caption2) }
        }
        .navigationTitle("Session")
        .alert("Delete this entry?", isPresented: $confirm) {
            Button("Delete", role: .destructive) {
                store.remove(entry.id)
                if !store.state.log.entries.contains(where: { $0.id == entry.id }) { dismiss() }
            }
            Button("Cancel", role: .cancel) {}
        }
    }
}

private struct ExerciseResultView: View {
    let ended: Date
    @ObservedObject private var store = ExerciseStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var brace = ExerciseEntry.Brace.unspecified
    @State private var comfort = 0
    @State private var saved = false

    var body: some View {
        NavigationStack {
            List {
                Picker("Brace", selection: $brace) {
                    ForEach(ExerciseEntry.Brace.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                Picker("Comfort", selection: $comfort) {
                    Text("Skip").tag(0)
                    ForEach(1...5, id: \.self) { Text("\($0) / 5").tag($0) }
                }
                Text("1 = low · 5 = high").font(.caption2)
                Button("Completed") { finish(true) }.tint(.mint)
                Button("Stopped early") { finish(false) }
                if let problem = store.problem { Text(problem).foregroundStyle(.orange).font(.caption2) }
            }
            .navigationTitle("Save session")
        }
    }

    private func finish(_ completed: Bool) {
        guard !saved else { return }
        if store.finish(at: ended, completed: completed, brace: brace,
                        comfort: comfort == 0 ? nil : comfort) {
            saved = true
            dismiss()
        }
    }
}
