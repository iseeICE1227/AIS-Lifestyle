import SwiftUI
import Foundation

struct SpaceLink: View {
    @ObservedObject private var quiet = QuietCenter.shared
    var body: some View {
        NavigationLink { PrivateSpaceView() } label: {
            HStack(spacing: 14) {
                Image(systemName: "lock.shield").font(.title2).foregroundStyle(.indigo)
                    .frame(width: 44, height: 44).background(.indigo.opacity(0.10), in: Circle())
                VStack(alignment: .leading, spacing: 3) {
                    Text("My space").font(.headline)
                    Text(quiet.policy.paused ? "Reminders paused" : "Private check-in and quiet hours")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
            }
            .padding(14)
            .background(Color.indigo.opacity(0.06), in: RoundedRectangle(cornerRadius: 20))
        }.buttonStyle(.plain)
    }
}

struct PrivateSpaceView: View {
    @ObservedObject private var store = PrivateSpaceStore.shared
    @State private var draftRevision = UUID()
    @ObservedObject private var quiet = QuietCenter.shared
    @AppStorage("AIS.Private.period.enabled") private var period = false
    @AppStorage("AIS.Phone.Discreet") private var discreet = false
    @State private var chosen: Set<PersonalContext> = []
    @State private var stamp = Date()
    @State private var saved = false
    @State private var clear = false
    @State private var covered = false
    @State private var removingDay: String?
    @State private var forget = false
    @Environment(\.scenePhase) private var phase
    @Environment(\.dismiss) private var dismiss

    private var recent: PrivateDays { store.history.visible(at: Date()) }
    private var key: String { ExerciseDay.key(stamp) }
    var body: some View {
        Form {
            Section {
                Label("Private check-in", systemImage: "lock.fill").foregroundStyle(.indigo)
                Text("These optional entries stay out of visit summaries and Watch sync. They never change your care plan. You can skip any question.")
                Button("Hide check-ins now") { covered = true }
                Toggle("Discreet Today screen", isOn: $discreet)
                Text("Hide the dashboard until you choose to show it. My space also stays covered when you return from another app. Anyone with your unlocked phone can tap to reveal it.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            QuietControls()
            Section {
                ForEach(PersonalContext.allCases.filter { period || $0 != .period }, id: \.self) { value in
                    Button {
                        if !chosen.insert(value).inserted { chosen.remove(value) }
                        saved = false
                    } label: {
                        HStack {
                            Text(value.rawValue).foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: chosen.contains(value) ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(chosen.contains(value) ? Color.indigo : Color.secondary)
                        }.contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(chosen.contains(value) ? .isSelected : [])
                }
                if !chosen.isDisjoint(with: [.tired, .overwhelmed, .school, .body, .period]) && !quiet.policy.paused {
                    Button("Pause reminders without saving") { quiet.update(pausedPolicy) }
                }
                Button("Save for today") { commit(chosen) }.disabled(chosen.isEmpty)
                Button("Skip and close") { dismiss() }
                if saved && store.ready { Label("Saved on this phone", systemImage: "checkmark.circle").foregroundStyle(.teal) }
            } header: { Text("What mattered today?") } footer: {
                Text("Select any that fit. Removing a choice keeps the original expiry. Adding a choice replaces today’s entry. New entries expire after seven calendar days in the time zone where you saved them. My space checks expiry while open and before showing saved entries.")
            }.disabled(!store.ready)
            if let error = store.error {
                Section { Text(error); Button("Retry") { reload() } }
            }
            if store.ready {
                Section("Recent check-ins") {
                    if recent.days.count < store.history.days.count {
                        Text("Some dates are ahead of your local calendar. They stay hidden until that date. Erase all also removes hidden entries.").font(.footnote)
                    }
                    Text(recent.suggestion)
                    ForEach(recent.days.keys.sorted(by: >), id: \.self) { day in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(day == key ? "Today" : day).font(.caption).foregroundStyle(.secondary)
                                Spacer()
                                Button(role: .destructive) { removingDay = day } label: {
                                    Image(systemName: "trash").frame(width: 44, height: 44)
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("Delete private entry for " + day)
                            }
                            Text((recent.days[day] ?? []).map(\.rawValue).sorted().joined(separator: " · "))
                        }
                    }
                }
            }
            Section {
                Toggle("Offer period discomfort as a choice", isOn: Binding(get: { period }, set: { enabled in
                    if enabled { period = true } else { forget = true }
                }))
                Text("The tag is saved with your check-in date. There is no cycle prediction. Turning this off lets you erase earlier period entries.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("Erase all private check-ins", role: .destructive) { clear = true }
                    .disabled(store.history.days.isEmpty)
            } header: { Text("Your choices") }.disabled(!store.ready)
        }
        .navigationTitle("My space")
        .privacySensitive()
        .disabled(covered || phase != .active)
        .accessibilityHidden(covered || phase != .active)
        .overlay {
            if phase != .active || covered {
                ZStack {
                    Color.black.ignoresSafeArea()
                    if phase == .active {
                        VStack(spacing: 18) {
                            Image(systemName: "eye.slash").font(.title)
                            Button("Show my check-ins") { reveal() }
                                .buttonStyle(.borderedProminent)
                            Button("Close") { dismiss() }.foregroundStyle(.white)
                        }
                        .foregroundStyle(.white)
                    }
                }
            }
        }
        .onAppear { reload() }
        .task(id: store.revision) {
            guard store.ready else { return }
            let deadline = store.history.nextRefresh(at: stamp)
            while !Task.isCancelled {
                let wait = deadline.timeIntervalSinceNow
                if wait <= 0 || ExerciseDay.key(Date()) != key {
                    reload()
                    return
                }
                do { try await Task.sleep(for: .seconds(min(wait, 60))) }
                catch { return }
            }
        }
        .onChange(of: store.revision) { _, value in
            if value != draftRevision {
                stamp = Date()
                refreshDraft()
                removingDay = nil
                clear = false
                forget = false
            }
        }
        .onChange(of: period) { _, enabled in
            if !enabled { chosen.remove(.period) }
        }
        .onChange(of: store.ready) { _, ready in
            if !ready { chosen = []; saved = false }
        }
        .onChange(of: phase) { _, next in
            if next != .active {
                removingDay = nil
                clear = false
                forget = false
                if discreet { covered = true }
            }
            if next == .active { reload() }
        }
        .alert("Delete one private entry?", isPresented: Binding(
            get: { removingDay != nil },
            set: { if !$0 { removingDay = nil } }
        ), presenting: removingDay) { day in
            Button("Delete", role: .destructive) {
                var next = store.history
                next.eraseDay(day)
                _ = persistDraft(next)
            }
            Button("Cancel", role: .cancel) {}
        } message: { day in
            Text("Remove the private check-in for " + day + ". Other days and your regular journal will stay.")
        }
        .alert("Erase private check-ins?", isPresented: $clear) {
            Button("Erase", role: .destructive) {
                _ = persistDraft(PrivateDays())
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Your exercise log and regular journal stay unchanged.") }
        .alert("Turn off and erase period entries?", isPresented: $forget) {
            Button("Turn off and erase", role: .destructive) {
                var next = store.history
                next.erasePeriod()
                if persistDraft(next) { period = false }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var pausedPolicy: QuietPolicy {
        var p = quiet.policy
        p.paused = true
        return p
    }
    private func reveal() {
        reload()
        covered = false
    }
    private func reload() {
        let now = Date()
        let before = store.history
        let retainDraft = draftRevision == store.revision && store.ready && key == ExerciseDay.key(now)
        stamp = now
        store.load(at: now)
        if retainDraft && store.ready && before == store.history {
            draftRevision = store.revision
        } else {
            refreshDraft()
            removingDay = nil
            clear = false
            forget = false
        }
    }
    private func refreshDraft() {
        draftRevision = store.revision
        chosen = recent.days[key] ?? []
        if !period { chosen.remove(.period) }
        saved = false
    }
    private func persistDraft(_ next: PrivateDays) -> Bool {
        guard draftRevision == store.revision else { refreshDraft(); return false }
        let success = store.persist(next)
        refreshDraft()
        return success
    }
    private func commit(_ values: Set<PersonalContext>) {
        let now = Date()
        guard ExerciseDay.key(now) == key, now < store.history.nextRefresh(at: stamp) else {
            reload()
            return
        }
        var selected = values
        if !period { selected.remove(.period) }
        guard !selected.isEmpty else { return }
        stamp = now
        var next = store.history
        next.record(selected, at: now)
        if persistDraft(next) { saved = true }
    }
}
