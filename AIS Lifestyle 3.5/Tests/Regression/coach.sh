set -eu
watch="AIS Lifestyle Watch App"
python3 - "$scratch" <<'PY'
import sys
from pathlib import Path
out=Path(sys.argv[1])
for path in [Path("Shared/ExerciseStore.swift"), Path("AIS Lifestyle Watch App/MotionCoach.swift")]:
    source=path.read_text()
    for module in ["WatchConnectivity","WatchKit","CoreMotion"]:
        source=source.replace('import '+module+'\n','')
    assert 'URL.applicationSupportDirectory' in source
    source=source.replace('URL.applicationSupportDirectory','CaptureLab.root')
    source=source.replace('os(watchOS)','true').replace('os(iOS)','false')
    source=source.replace('QuietPolicy.load()', 'QuietPolicy()')
    (out/path.name).write_text(source)
PY
cc -std=c11 -c "$watch/AISCounter.c" -o "$scratch/AISCounter.o"
swiftc -swift-version 5 -default-isolation MainActor -enable-upcoming-feature MemberImportVisibility \
  -import-objc-header "$watch/AISCounter.h" Shared/CareCore.swift Shared/ExerciseCore.swift \
  "$scratch/ExerciseStore.swift" "$scratch/MotionCoach.swift" "$checks/Coach.swift" "$scratch/AISCounter.o" -o "$scratch/coach"
TZ=UTC "$scratch/coach"
