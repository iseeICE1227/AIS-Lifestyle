#!/bin/bash
set -euo pipefail
e="$(cd "$(dirname "$0")" && pwd)"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export SWIFT_MODULECACHE_PATH="${SWIFT_MODULECACHE_PATH:-$tmp/cache}" CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-$tmp/cache}"
python3 Tests/Regression/fixture.py "$tmp"
for role in Phone Watch; do
 sed 's/private init() { load() }/init() { load() }/' "$tmp/$role.swift" > "$tmp/$role.lab.swift"
done
sed '/^@main struct Pair/,$d' Tests/Regression/Pair.swift > "$tmp/Runner.swift"
cat "$e/First.swift" >> "$tmp/Runner.swift"
swiftc -swift-version 5 -default-isolation MainActor -enable-upcoming-feature MemberImportVisibility Shared/CareCore.swift Shared/ExerciseCore.swift 'AIS Lifestyle/PrivateSpaceStore.swift' "$tmp/Watch.lab.swift" "$tmp/Phone.lab.swift" "$tmp/Runner.swift" -o "$tmp/test"
TZ=UTC "$tmp/test" > "$e/first.csv"
TZ=UTC "$tmp/test" tagged > "$e/tagged.csv"
