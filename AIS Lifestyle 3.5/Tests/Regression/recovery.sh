#!/bin/bash
set -euo pipefail
e="$(cd "$(dirname "$0")" && pwd)"
export scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
export checks="$scratch"
export SWIFT_MODULECACHE_PATH="${SWIFT_MODULECACHE_PATH:-$scratch/cache}" CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-$scratch/cache}"
sed '/^@main struct CoachChecks/,$d' Tests/Regression/Coach.swift > "$scratch/Coach.swift"
cat "$e/Profiles.swift" >> "$scratch/Coach.swift"
bash Tests/Regression/coach.sh
cp "$e/Recovery.swift" "$scratch/Delivery.swift"
sed 's/^for scenario in .*/for scenario in ok2 ok257 loss2 loss257 loss2restart loss257restart; do TZ=UTC "$tmp\/delivery" "$scenario"; done/' Tests/Regression/delivery.sh > "$scratch/recovery.sh"
bash "$scratch/recovery.sh"
swiftc -swift-version 5 Shared/ExerciseCore.swift Shared/CareCore.swift "AIS Lifestyle/PrivateSpaceStore.swift" "$e/CalendarPrivacy.swift" -o "$scratch/privacy"
TZ=UTC "$scratch/privacy"
