#!/bin/bash
set -eu
e="$(cd "$(dirname "$0")" && pwd)"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export SWIFT_MODULECACHE_PATH="${SWIFT_MODULECACHE_PATH:-$tmp/cache}" CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-$tmp/cache}"
python3 Tests/Regression/fixture.py "$tmp"
sed 's/private init() { load() }/init() { load() }/' "$tmp/Phone.swift" > "$tmp/Restart.swift"
sed '/^@main struct Pair/,$d' Tests/Regression/Pair.swift > "$tmp/Runner.swift"
cat "$e/Delivery.swift" >> "$tmp/Runner.swift"
swiftc -swift-version 5 -default-isolation MainActor -enable-upcoming-feature MemberImportVisibility Shared/CareCore.swift Shared/ExerciseCore.swift 'AIS Lifestyle/PrivateSpaceStore.swift' "$tmp/Watch.swift" "$tmp/Restart.swift" "$tmp/Runner.swift" -o "$tmp/delivery"
for scenario in normal tie forward reverse gap256 gap257 sameZone travel; do TZ=UTC "$tmp/delivery" "$scenario"; done
