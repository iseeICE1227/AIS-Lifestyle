set -eu
python3 - "$scratch" <<'PY'
from pathlib import Path
import sys
s=Path("AIS Lifestyle/ContentView.swift").read_text()
a=s.index("private func journalDayKey(")
b=s.index("private struct JournalErrorView:",a)
Path(sys.argv[1],"Journal.swift").write_text("import Foundation\nimport Combine\n"+s[a:b])
PY
cat >> "$scratch/Journal.swift" <<'SWIFT'
@main struct JournalChecks {
    @MainActor static func main() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at:root) }
        let a = PatientJournalStore(base:root)
        let now = Date()
        let before = a.revision
        precondition(a.saveCheckIn(PatientCheckIn(note:"fictional"),for:now))
        precondition(!a.stillCurrent(before))
        precondition(a.saveWear(start:now-180,end:now-60,replacing:nil,finishTimer:false))
        let id = a.data.wear[0].id
        let b = PatientJournalStore(base:root)
        precondition(b.clearJournal())
        precondition(!a.setPrescribedMinutes(600))
        let c = PatientJournalStore(base:root)
        precondition(c.checkIn(for:now)==nil && c.data.wear.isEmpty)
        precondition(!c.saveWear(start:now-180,end:now-60,replacing:id,finishTimer:false))
        print("PASS: regular journal stale save and stale brace edit")
    }
}
SWIFT
swiftc -parse-as-library "$scratch/Journal.swift" -o "$scratch/journal"
"$scratch/journal"
