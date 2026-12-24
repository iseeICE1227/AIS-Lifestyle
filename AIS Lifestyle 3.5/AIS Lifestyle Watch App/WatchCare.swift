import SwiftUI
import Foundation

struct ReviewMotionSet: View {
    let item: DetectedSet
    @ObservedObject private var store = ExerciseStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var count: Int
    @State private var deleting = false
    @State private var failure = false

    init(item: DetectedSet) {
        self.item = item
        _count = State(initialValue: item.displayedReps)
    }

    var body: some View {
        List {
            Text(item.name).font(.headline)
            Text("Watch estimate · \(item.reps)").font(.caption)
            Stepper("\(count) reps", value: $count, in: 1...999)
            Button(count == item.reps ? "Confirm count" : "Save correction") { save(count) }
                .tint(.mint)
            if item.reviewedReps != nil {
                Button("Use estimate") { save(nil) }
            }
            Text("Two similar wrist movements started this set. The Watch cannot check your form. This count stays separate from your session goal.")
                .font(.caption2).foregroundStyle(.secondary)
            Button("Remove set", role: .destructive) { deleting = true }
            if failure { Text(store.problem ?? "Could not save. Reopen the set and try again.").font(.caption2) }
        }
        .privacySensitive()
        .navigationTitle("Your count")
        .alert("Remove this set?", isPresented: $deleting) {
            Button("Remove", role: .destructive) {
                store.deleteDetected(item.id)
                if !store.state.log.sets.contains(where: { $0.id == item.id }) { dismiss() }
                else { failure = true }
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text("This removes it from both devices after sync.") }
    }
    private func save(_ value: Int?) {
        if store.reviewDetected(item.id, count: value) { dismiss() } else { failure = true }
    }
}

struct WatchSpaceView: View {
    @AppStorage("AIS.Watch.Discreet") private var discreet = false
    var body: some View {
        List {
            Section {
                Toggle("Discreet home", isOn: $discreet)
                Text("Hide the dashboard until you reveal it. It hides again when the Watch goes inactive.")
                    .font(.caption2)
            }
            QuietControls()
        }
        .navigationTitle("My space")
    }
}
