set -eu
python3 - "$checks" "$scratch" <<'PY'
from pathlib import Path
import sys
s=Path("AIS Lifestyle/ContentView.swift").read_text()
a=s.index('    private func assemble() -> VisitPreview?')
b=s.index('    private func controls(',a)
template=(Path(sys.argv[1])/'Summary.swift.in').read_text()
(Path(sys.argv[2])/'Summary.swift').write_text(template.replace('    // ASSEMBLE',s[a:b]))
PY
swiftc -O Shared/ExerciseCore.swift Shared/CareCore.swift "$scratch/Summary.swift" -o "$scratch/summary"
TZ=UTC "$scratch/summary"
