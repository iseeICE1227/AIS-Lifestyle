#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
scratch="$(mktemp -d)"
export scratch
trap 'rm -rf "$scratch"' EXIT
cache="${AIS_TEST_CACHE:-$scratch/cache}"
mkdir -p "$cache"
cache="$(cd "$cache" && pwd)"
export SWIFT_MODULECACHE_PATH="$cache" CLANG_MODULE_CACHE_PATH="$cache"
export checks="$PWD/Tests/Regression"
python3 -B Tests/validate.py
bash Tests/motion-audit.sh
if ! command -v swiftc >/dev/null || ! command -v plutil >/dev/null; then
    echo 'INCOMPLETE: use a Mac with Swift and plutil for the project and Swift checks.' >&2
    exit 2
fi
bash Tests/run.sh "$@"
swiftc Shared/ExerciseCore.swift Shared/CareCore.swift "AIS Lifestyle/PrivateSpaceStore.swift" "$checks/Core.swift" -o "$scratch/core"
TZ=UTC "$scratch/core"
swiftc Shared/ExerciseCore.swift Shared/CareCore.swift "$checks/History.swift" -o "$scratch/history"
TZ=UTC "$scratch/history"
python3 "$checks/retention.py" "$scratch/Retention.swift"
swiftc Shared/ExerciseCore.swift Shared/CareCore.swift "AIS Lifestyle/PrivateSpaceStore.swift" "$scratch/Retention.swift" -o "$scratch/retention"
TZ=America/Los_Angeles "$scratch/retention"
bash "$checks/pair.sh"
bash "$checks/delivery.sh"
bash "$checks/summary.sh"
bash "$checks/journal.sh"
bash "$checks/coach.sh"
bash "$checks/recovery.sh"
bash Tests/Review/check.sh
echo 'CLI checks finished. Native builds and device tests remain separate.'
