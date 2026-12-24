import SwiftUI
import Foundation
import Combine

@MainActor
final class QuietCenter: ObservableObject {
    static let shared = QuietCenter()
    @Published private(set) var policy = QuietPolicy.load()
    @Published var status: String?
    func update(_ value: QuietPolicy) {
        guard value.valid, let data = try? JSONEncoder().encode(value) else { return }
        UserDefaults.standard.set(data, forKey: QuietPolicy.key)
        policy = value
        #if os(watchOS)
        ExerciseStore.shared.evaluate()
        #elseif os(iOS)
        RoutineSchedule.shared.reconcile()
        #endif
    }

    func flag(_ key: WritableKeyPath<QuietPolicy,Bool>) -> Binding<Bool> {
        Binding(get: { self.policy[keyPath: key] }, set: { enabled in
            var next = self.policy
            next[keyPath: key] = enabled
            self.update(next)
        })
    }

    func hour(_ key: WritableKeyPath<QuietPolicy,Int>) -> Binding<Int> {
        Binding(get: { self.policy[keyPath: key] / 60 }, set: { h in
            var next = self.policy
            next[keyPath: key] = h * 60
            self.update(next)
        })
    }
}

struct QuietControls: View {
    @ObservedObject private var center = QuietCenter.shared
    var body: some View {
        Section {
            Toggle("Pause reminders", isOn: center.flag(\.paused))
            Toggle("Daily quiet hours", isOn: center.flag(\.scheduled))
            if center.policy.scheduled {
                hour("From", \.start)
                hour("Until", \.end)
                if center.policy.start == center.policy.end {
                    Text("Equal times silence the whole day.").font(.footnote)
                }
            }
            if let message = center.status { Text(message).font(.footnote).foregroundStyle(.secondary) }
        } header: {
            Text("My quiet time")
        } footer: {
            #if os(watchOS)
            Text("Pause silent log checks on this Watch. Training taps stay on. For phone alerts, use My space on iPhone.")
            #else
            Text("Silences routine and activity reminders and blocks Watch log checks when the Watch asks this phone. Quiet hours repeat daily. Resume when you choose.")
            #endif
        }
    }
    private func hour(_ title: String, _ key: WritableKeyPath<QuietPolicy,Int>) -> some View {
        Picker(title, selection: center.hour(key)) {
            ForEach(0..<24, id: \.self) { h in Text(String(format: "%02d:00", h)).tag(h) }
        }
    }
}
