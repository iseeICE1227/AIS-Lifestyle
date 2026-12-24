import Combine
import Foundation

@MainActor
final class PrivateSpaceStore: ObservableObject {
    static let shared = PrivateSpaceStore()
    @Published private(set) var revision = UUID()
    @Published private(set) var history = PrivateDays()
    @Published private(set) var error: String?
    @Published private(set) var ready = false
    private let backupNotice = "This phone could not verify backup exclusion. You can remove entries or retry. New information will only be saved after verification."
    private let folder: URL
    // CLI fixtures can exercise the failure path even without an iOS container.
    private let backupCheck: ((URL) throws -> Bool)?
    init(root: URL = .applicationSupportDirectory, backupCheck: ((URL) throws -> Bool)? = nil) {
        self.backupCheck = backupCheck
        folder = root.appendingPathComponent("PrivateSpace", isDirectory: true)
    }
    private var file: URL { folder.appendingPathComponent("checkins.json") }

    func load(at now: Date = Date()) {
        revision = UUID()
        ready = false
        history = PrivateDays()
        do {
            let saved = try read()
            var next = saved
            next.prune(at: now)
            if next != saved { try write(next, replacing: saved) }
            // Check earlier installations even when pruning did not write.
            history = next
            error = next.days.isEmpty || (try? exclude(folder)) == true ? nil : backupNotice
            ready = true
        } catch {
            self.error = "Your private entries could not be opened. Unlock this phone and try again."
        }
    }

    private func read() throws -> PrivateDays {
        do { return try JSONDecoder().decode(PrivateDays.self, from: Data(contentsOf: file)) }
        catch CocoaError.fileReadNoSuchFile { return PrivateDays() }
    }

    // Serial within this app. A deleted file cannot be restored by another editor.
    @discardableResult
    func persist(_ next: PrivateDays) -> Bool {
        guard ready else { return false }
        do {
            guard try read() == history else {
                ready = false
                history = PrivateDays()
                revision = UUID()
                error = "Your entries changed elsewhere. Reload before editing."
                return false
            }
            // Turning off an unused tag must succeed even if backup metadata
            // is unavailable. The stale-disk check still runs before this.
            if next == history { return true }
            let verified: Bool
            do {
                verified = try write(next, replacing: history)
            } catch StoreIssue.backup {
                error = "Could not verify backup exclusion. Your saved choices have not changed. You can still remove choices or delete an entry."
                return false
            }
            revision = UUID()
            history = next
            error = verified ? nil : backupNotice
            return true
        } catch {
            ready = false
            revision = UUID()
            history = PrivateDays()
            self.error = "Unable to save. Unlock the phone, check storage and retry before editing."
            return false
        }
    }

    private enum StoreIssue: Error { case backup }

    private func exclude(_ folder: URL) throws -> Bool {
        if let backupCheck { return try backupCheck(folder) }
        var directory = folder
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
        #if os(iOS)
        // A fresh resource lookup avoids reading the value from our own URL cache.
        let fresh = URL(fileURLWithPath: folder.path, isDirectory: true)
        return try fresh.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true
        #else
        // Temporary macOS test directories do not model iPhone backup behavior.
        return true
        #endif
    }

    @discardableResult
    private func write(_ next: PrivateDays, replacing prior: PrivateDays) throws -> Bool {
        if next.days.isEmpty {
            do { try FileManager.default.removeItem(at: file) }
            catch CocoaError.fileNoSuchFile { /* Already empty. */ }
            catch CocoaError.fileReadNoSuchFile { /* Already empty. */ }
            return true
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Unavailable metadata must not prevent removal of a tag or an old day.
        let reduction = next.isRemovalOnly(from: prior)
        let verified = (try? exclude(folder)) == true
        guard verified || reduction else { throw StoreIssue.backup }
        try JSONEncoder().encode(next).write(to: file, options: [.atomic, .completeFileProtection])
        return verified
    }
}
