import SwiftUI
import Foundation

struct ExercisePhoneCard: View {
    @ObservedObject private var store = ExerciseStore.shared
    var body: some View {
        NavigationLink {
            ExercisePhoneView()
        } label: {
            TimelineView(.everyMinute) { context in
                let plan = store.state.plan
                let count = store.state.log.count(context.date)
                HStack(spacing: 14) {
                    ZStack {
                        Circle().stroke(Color.teal.opacity(0.14), lineWidth: 5)
                        if let count, plan.active, !store.historyNeedsReview {
                            Circle().trim(from: 0, to: min(1, CGFloat(count) / CGFloat(plan.target)))
                                .stroke(Color.teal, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                        }
                        Image(systemName: "figure.pilates").font(.title2).foregroundStyle(.teal)
                    }
                    .frame(width: 48, height: 48).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Scoliosis exercises").font(.headline)
                        if store.historyNeedsReview {
                            Label("Watch update needs review", systemImage: "arrow.triangle.2.circlepath")
                                .font(.subheadline.weight(.medium))
                        } else {
                            Text(count.map { "\($0) completed today" } ?? "No confirmed sessions today")
                                .font(.subheadline)
                            if let reps = store.state.log.reps(context.date) {
                                Text("\(reps) Watch reps").font(.subheadline.weight(.medium)).foregroundStyle(.teal)
                            }
                        }
                        Text(plan.active ? "Daily target · \(plan.target)" : "Add your care team’s target")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                }
                .padding(16)
                .background(Color.teal.opacity(0.09), in: RoundedRectangle(cornerRadius: 18))
            }
        }
        .buttonStyle(.plain)
    }
}

struct ExercisePhoneView: View {
    @ObservedObject private var store = ExerciseStore.shared
    @State private var target = 0
    @State private var confirm = false
    @State private var markRevision = false
    private var plan: ExercisePlan { store.state.plan }
    private var log: ExerciseLog { store.state.log }

    var body: some View {
        List {
            if store.historyNeedsReview {
                Section("Watch history") {
                    if let comparison = store.pendingLog {
                        NavigationLink {
                            WatchHistoryReview(comparison: comparison)
                        } label: {
                            Label(comparison.firstImport ? "Review first Watch history" : "Compare histories",
                                  systemImage: "list.bullet.rectangle")
                        }
                        Text(comparison.firstImport
                             ? "Check for old entries and missing corrections before importing. You can decide later."
                             : "The totals below show the last saved phone copy. New Watch changes are waiting.")
                            .font(.footnote)
                    } else {
                        Text("Watch updates are on hold. Open both apps and retry sync to check the latest copy.")
                            .font(.footnote)
                        Button("Retry Watch sync") { store.retryHistory() }
                    }
                }
            }
            Section {
                LabeledContent("Current daily target", value: plan.active ? "\(plan.target)" : "Off")
                Stepper(value: $target, in: 0...20) {
                    Text(target == 0 ? "No target" : "Sessions per day · \(target)")
                }
                Button(target == 0 ? "Turn off plan" : "Save daily target") { confirm = true }
                    .disabled(target == plan.target)
                if plan.active && target == plan.target && plan.revisionDay != ExerciseDay.key(Date()) {
                    Button("My exercises changed today") { markRevision = true }
                }
                if plan.revisionDay == ExerciseDay.key(Date()) {
                    Label("Plan changed. Check the latest plan on your Watch.", systemImage: "bell.slash")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            } header: { Text("My exercise plan") } footer: {
                Text("Copy only the daily session count agreed with your care team. Use zero to turn off the plan. Changes apply today. You can still log sessions without a target.")
            }
            Section {
                TimelineView(.everyMinute) { context in
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach((0..<7).reversed(), id: \.self) { offset in
                            if let date = Calendar.current.date(byAdding: .day, value: -offset, to: context.date) {
                                dayRow(date)
                            }
                        }
                    }.padding(.vertical, 6)
                }
            } header: { Text("Seven days · completed sessions") } footer: {
                Text("A dash means no self-report was received. Zero means a stopped session was recorded without a completion. Sessions use the Watch date when you finish or tap Log session.")
            }
            Section {
                if log.sets.isEmpty {
                    Label("Open Exercises → Auto count on your Watch to teach a movement.", systemImage: "applewatch")
                } else {
                    ForEach(log.sets) { set in
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(set.name).font(.headline)
                                Text(set.last.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            VStack(alignment: .trailing) {
                                Text("\(set.displayedReps) reps").monospacedDigit().foregroundStyle(.teal)
                                Text(set.provenance.capitalized).font(.caption2).foregroundStyle(.secondary)
                                if set.displayedReps != set.reps {
                                    Text("Original estimate · \(set.reps)").font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            } header: { Text("Watch sets") } footer: {
                Text("Matching wrist movements can include unrelated gestures. Repetitions do not verify technique or count toward the daily session target. Confirm, correct or remove a set in Auto count on your Watch.")
            }
            Section("Self-reported sessions") {
                if log.entries.isEmpty { Text("No self-reported sessions.") }
                ForEach(log.entries) { entry in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.ended.formatted(date: .abbreviated, time: .shortened)).font(.subheadline.bold())
                        Text(entry.details).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            Section("Paired Apple Watch") {
                if log.edited != .distantPast {
                    LabeledContent("Last Watch edit", value: log.edited.formatted(date: .abbreviated, time: .shortened))
                }
                Text(store.syncStatus).font(.footnote).foregroundStyle(.secondary)
                Button("Retry sync") { store.retryHistory() }
                if let warning = store.syncWarning { Text(warning).foregroundStyle(.orange) }
                if let problem = store.problem { Text(problem).foregroundStyle(.orange) }
                Text("Use Exercises on your Watch to correct entries and opt in to a silent status check. The last reply may predate a plan edit. The app never sends a message to your care team.")
                Text("Self-reports and elapsed time cannot verify exercise quality, brace wear or curve progression.")
            }.font(.subheadline)
        }
        .navigationTitle("Scoliosis exercises")
        .onAppear { target = plan.target }
        .alert("Mark a plan change?", isPresented: $markRevision) {
            Button("Confirm change") { store.markRevision() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Keep the daily count and mark today’s plan as revised. Use this when the exercises in your plan change.")
        }
        .alert("Confirm your plan", isPresented: $confirm) {
            Button("Save") { store.setTarget(target) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(target == 0 ? "Turn off the daily target and future log checks?" :
                 "Does your current plan specify \(target) exercise sessions per day?")
        }
    }

    private func dayRow(_ date: Date) -> some View {
        let count = log.count(date)
        let maximum = max(1, Dictionary(grouping: log.entries.filter(\.completed), by: \.day).values.map(\.count).max() ?? 1)
        return HStack {
            Text(date, format: .dateTime.weekday(.abbreviated).day()).frame(minWidth: 65, alignment: .leading)
            if let count {
                ProgressView(value: Double(count), total: Double(maximum)).tint(.teal).accessibilityHidden(true)
            } else { Spacer() }
            Text(count.map(String.init) ?? "—").monospacedDigit().frame(minWidth: 24, alignment: .trailing)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
        .accessibilityValue(count.map { "\($0) completed" } ?? "No entry received")
    }
}


private struct WatchHistoryReview: View {
    let comparison: ExerciseStore.LogComparison
    @ObservedObject private var store = ExerciseStore.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var confirm = false
    @State private var failed = false

    private func records(_ log: ExerciseLog, title: String) -> some View {
        Section {
            Text("Last edit " + log.edited.formatted(date: .abbreviated, time: .standard))
            Text("\(log.entries.count) sessions · \(log.sets.count) estimated sets").font(.subheadline)
            ForEach(log.sets) { item in
                VStack(alignment: .leading) {
                    Text(item.summary)
                    Text("\(item.day) · Original estimate \(item.reps)").font(.caption)
                }
            }
            ForEach(log.entries) { entry in
                Text(entry.day + " · " + entry.details)
            }
        } header: { Text(title) }
    }

    var body: some View {
        List {
            if store.pendingLog?.id == comparison.id && !failed {
                Section {
                    Text("Check both histories against your Watch. If a correction is missing, correct the Watch first and retry sync.")
                    Text(comparison.firstImport
                         ? "This phone has no previous Watch history to check against. Import only records you recognize."
                         : "Check for records you removed earlier. Choosing Later leaves the saved phone copy unchanged.")
                        .font(.footnote)
                    let savedSessions = Set(comparison.baseline.entries.map(\.id))
                    let watchSessions = Set(comparison.incoming.entries.map(\.id))
                    let newSessions = watchSessions.subtracting(savedSessions).count
                    let lostSessions = savedSessions.subtracting(watchSessions).count
                    if newSessions + lostSessions > 0 {
                        Text("Sessions added \(newSessions) · removed \(lostSessions)").font(.headline)
                    }
                    let incomingIDs = Set(comparison.incoming.sets.map(\.id))
                    let savedIDs = Set(comparison.baseline.sets.map(\.id))
                    let added = incomingIDs.subtracting(savedIDs).count
                    if added > 0 {
                        Text("The Watch copy adds \(added) estimated sets. Check for previously removed records before replacing.").font(.headline)
                    }
                    let edits = comparison.incoming.sets.filter {
                        savedIDs.contains($0.id) && !comparison.baseline.sets.contains($0)
                    }.count
                    if edits > 0 {
                        Text("Estimated sets with changes \(edits)").font(.headline)
                    }
                    let missing = comparison.baseline.sets.filter { !incomingIDs.contains($0.id) }.count
                    if missing > 0 {
                        Text("Estimated sets that would leave this phone: \(missing)").font(.headline)
                    }
                    Text("Going back keeps this phone’s copy. You can compare again later.").font(.footnote)
                }
                if !comparison.firstImport {
                    records(comparison.baseline, title: "Saved on this phone")
                }
                records(comparison.incoming, title: "Proposed Watch copy")
                if comparison.firstImport {
                    Button("Import reviewed history") {
                        if store.useReviewedWatchCopy(comparison) { dismiss() }
                        else { failed = true }
                    }
                } else {
                    Button("Replace phone history", role: .destructive) { confirm = true }
                }
            } else {
                Text("The comparison changed or could not be saved. Go back and retry sync.")
            }
            Button("Later") { dismiss() }
        }
        .onChange(of: store.pendingLog?.id) { _, next in
            if next != comparison.id { confirm = false }
        }
        .navigationTitle("Compare histories")
        .privacySensitive()
        .accessibilityHidden(phase != .active)
        .overlay {
            if phase != .active { Color.black.ignoresSafeArea() }
        }
        .onChange(of: phase) { _, next in if next != .active { confirm = false } }
        .alert("Replace exercise history on this phone?", isPresented: $confirm) {
            Button("Replace history", role: .destructive) {
                if store.useReviewedWatchCopy(comparison) { dismiss() }
                else { failed = true }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The Watch copy will replace all sessions and sets on this phone. Earlier corrections can be lost or removed records can return. Your plan and private check-ins stay unchanged.")
        }
    }
}
