#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
python3 Tests/validate.py
bash Tests/counter.sh
plutil -lint Config/WatchInfo.plist
plutil -lint 'AIS Lifestyle.xcodeproj/project.pbxproj'
for target in "AIS Lifestyle" "AIS Lifestyle Watch App"; do
    swiftc -frontend -parse "$target"/*.swift Shared/*.swift
done
flags=(-swift-version 5 -default-isolation MainActor -enable-upcoming-feature MemberImportVisibility)
swiftc "${flags[@]}" Shared/ExerciseCore.swift Tests/ExerciseTests.swift -o "$tmp/test"
"$tmp/test"
swiftc -O "${flags[@]}" Shared/ExerciseCore.swift Shared/CareCore.swift Tests/CareTests.swift -o "$tmp/care"
"$tmp/care"
swiftc -O "${flags[@]}" Shared/ExerciseCore.swift Research/PolicyAudit.swift -o "$tmp/audit"
"$tmp/audit" "$tmp/actual.csv"
if [[ $# -gt 0 ]]; then
    python3 Tests/compare.py "$tmp/actual.csv" "$1/results/benchmark28.csv"
fi
swiftc -swift-version 5 -O -D CLI_CHECKS Shared/ExerciseCore.swift Shared/CareCore.swift \
    "AIS Lifestyle/PrivateSpaceStore.swift" Tests/ReleaseTests.swift -o "$tmp/release"
"$tmp/release"
