import SwiftUI
import Foundation

struct MotionCoachView: View {
    @StateObject private var coach = MotionCoach()
    @ObservedObject private var store = ExerciseStore.shared
    @State private var name = ""
    @State private var removePattern: ExercisePattern?
    @State private var choosing = false
    @State private var reviewing: DetectedSet?
    @State private var clear = false
    @Environment(\.scenePhase) private var phase

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if coach.active { live } else { setup }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle(coach.active ? "Tracking" : "Auto count")
        .privacySensitive()
        .accessibilityHidden(phase != .active)
        .overlay {
            if phase != .active {
                Color.black.ignoresSafeArea()
                    .overlay { Image(systemName: "lock.fill").foregroundStyle(.white) }
            }
        }
        .onAppear { coach.reload() }
        .onDisappear { coach.stop() }
        .alert("Forget this pattern?", isPresented: Binding(get: { removePattern != nil }, set: {
            if !$0 { removePattern = nil }
        }), presenting: removePattern) { pattern in
            Button("Forget", role: .destructive) { coach.forget(pattern.id) }
            Button("Cancel", role: .cancel) {}
        } message: { pattern in Text("Remove \(pattern.name) from this Watch. Saved counts stay in history.") }
        .sheet(isPresented: $choosing) {
            NavigationStack {
                List {
                    Text("Only do the selected movement while counting. Similar gestures can still match. Stop before switching.").font(.caption)
                    ForEach(coach.available) { pattern in
                        Button {
                            choosing = false
                            coach.begin(only: pattern.id)
                        } label: {
                            VStack(alignment: .leading) {
                                Text(pattern.name)
                                if pattern.closeMatch == true {
                                    Text("Close match · counts may vary").font(.caption2)
                                }
                            }
                        }
                        .accessibilityHint("Starts automatic counting for this movement only")
                    }
                    Button("Cancel", role: .cancel) { choosing = false }
                }
                .navigationTitle("Count one")
                .accessibilityHidden(phase != .active)
                .overlay {
                    if phase != .active { Color.black.ignoresSafeArea() }
                }
            }
            .privacySensitive()
        }
        .sheet(item: $reviewing) { item in
            NavigationStack { ReviewMotionSet(item: item) }
                .accessibilityHidden(phase != .active)
                .overlay {
                    if phase != .active { Color.black.ignoresSafeArea() }
                }
        }
        .alert("Clear all Watch sets?", isPresented: $clear) {
            Button("Clear", role: .destructive) { store.deleteDetected(nil) }
            Button("Cancel", role: .cancel) {}
        } message: { Text("The phone updates on the next sync. Learned patterns stay on this Watch.") }
    }

    private var live: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let name = coach.teaching {
                Text(name).font(.headline)
                ProgressView(value: Double(coach.examples), total: 3).tint(.mint)
                Text("\(coach.examples) of 3 examples").font(.caption)
            } else {
                if let single = coach.singleName {
                    Text(single).font(.headline).foregroundStyle(.mint)
                        .accessibilityLabel("Counting only " + single)
                }
                if coach.checkMovement {
                    Label("Motion changed", systemImage: "pause.circle")
                    Text("Paused. Count unchanged.").font(.caption)
                } else {
                    Text(coach.paused ? "Paused" : "Estimated reps").font(.caption)
                }
                Text("\(coach.total)").font(.largeTitle.bold())
                    .monospacedDigit().foregroundStyle(.mint)
                    .accessibilityLabel("\(coach.total) estimated reps this recording")
                if let set = coach.current {
                    Text("\(set.name) · \(set.reps) this set").font(.caption)
                }
            }
            Button("Stop now") { coach.stop() }.tint(.orange)
                .accessibilityHint("Ends recording and keeps saved sets")
            if coach.finishing {
                Text("Finishing the current movement…").font(.caption)
            } else if coach.teaching == nil {
                if !coach.paused {
                    Button("Finish set") { coach.finishSet() }
                        .accessibilityHint("Checks the current movement for up to 0.4 seconds, then stops")
                    Text("Allows up to 0.4 seconds for the last movement, then stops.").font(.caption2).foregroundStyle(.secondary)
                }
                if coach.checkMovement {
                    Text("Take your usual rest. No need to repeat a movement.").font(.caption)
                }
                Button {
                    if coach.paused { coach.resumeCounting() } else { coach.pauseCounting() }
                } label: {
                    Label(coach.checkMovement && coach.singleName != nil ? "Resume same" : (coach.paused ? "Resume" : "Pause"),
                          systemImage: coach.paused ? "play.fill" : "pause.fill")
                }.tint(.mint)
                .accessibilityHint(coach.paused ? "Starts a new set after two matches" : "Stops sampling until you resume")
                if coach.available.count > 1 {
                    Button("Stop and switch") {
                        coach.stop()
                        choosing = true
                    }.accessibilityHint("Ends this recording before you choose another movement")
                }
            }
            status
        }
    }

    private var status: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(coach.headline).font(.footnote.bold())
            Text(coach.detail).font(.caption2).foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var setup: some View {
        status
        if let id = coach.latestSavedID, let last = store.state.log.sets.first(where: { $0.id == id }) {
            Button { reviewing = last } label: {
                VStack(alignment: .leading) {
                    Text("Review last set").font(.headline)
                    Text(last.summary).font(.caption)
                }
            }.accessibilityHint("Confirm, correct or remove this estimate")
        }
        if !coach.accessible {
            Button("Retry loading") { coach.reload() }
        } else if !coach.available.isEmpty {
            if coach.combinedAvailable() {
                if coach.available.count == 1, let name = coach.available.first?.name {
                    Text("Only counting " + name).font(.headline)
                    Text("Stop before switching. Similar motion can still count.").font(.caption2)
                }
                Button { coach.begin() } label: {
                    Label("Start counting", systemImage: "play.fill")
                }.tint(.mint)
            } else {
                Text("The Watch can’t reliably separate these patterns. Choose one for this set or use the timer.").font(.caption)
            }
            if coach.available.count > 1 {
                Button("Count one movement") { choosing = true }
            }
        }
        if store.state.log.sets.count >= 72 {
            Text("Only the latest 72 sets are kept. A new set will replace the oldest.")
                .font(.caption2).foregroundStyle(.orange)
        }
        if coach.hasOtherPlacement {
            Text("Some patterns use another wrist or crown setting.").font(.caption2).foregroundStyle(.orange)
        }
        if coach.patterns.count < 6 && coach.accessible {
            Divider()
            Text("Teach a movement").font(.headline)
            Text("Choose a prescribed exercise with a distinct wrist arc. Use three examples from your usual routine. Wait for the tap. Keep your normal pace and rest breaks. Never add repetitions for the Watch.")
                .font(.caption2)
            TextField("Exercise name", text: $name)
            Text("Use a nickname if you prefer. Names sync to the paired phone.").font(.caption2).foregroundStyle(.secondary)
            Button("Learn pattern") {
                let label = name.trimmingCharacters(in: .whitespacesAndNewlines)
                coach.begin(name: label)
                if coach.active { name = "" }
            }.disabled(name.isEmpty)
        }
        Text("Patterns stay on this Watch until you forget them. Two matching cycles start a set. Similar gestures can be mistaken for reps. Holds, breathing and spinal alignment cannot be assessed.")
            .font(.caption2).foregroundStyle(.secondary)
        if !coach.patterns.isEmpty {
            Divider()
            Text("Learned on Watch").font(.headline)
            ForEach(coach.patterns) { pattern in
                Button { removePattern = pattern } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(pattern.name)
                            if pattern.closeMatch == true {
                                Text("Close match · counts may vary").font(.caption2)
                            } else if pattern.variants == nil {
                                Text("Standard matching").font(.caption2)
                            }
                        }
                        Spacer()
                        Image(systemName: "trash").foregroundStyle(.orange)
                    }
                }.accessibilityLabel("Forget \(pattern.name)")
                    .accessibilityValue(pattern.closeMatch == true ? "Close calibration match" : "")
            }
        }
        if !store.state.log.sets.isEmpty {
            Divider()
            Text("Automatic sets").font(.headline)
            ForEach(store.state.log.sets) { set in
                Button { reviewing = set } label: {
                    VStack(alignment: .leading) {
                        Text(set.summary).font(.footnote)
                        Text(set.last.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }.accessibilityHint("Confirm, correct or delete this set")
            }
            Button("Clear Watch sets", role: .destructive) { clear = true }
        }
        if let problem = store.problem { Text(problem).font(.caption2).foregroundStyle(.orange) }
    }
}
