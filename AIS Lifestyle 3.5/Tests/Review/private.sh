#!/bin/bash
set -eu
e="$(cd "$(dirname "$0")" && pwd)"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
swiftc -swift-version 5 Shared/ExerciseCore.swift Shared/CareCore.swift "AIS Lifestyle/PrivateSpaceStore.swift" "$e/Private.swift" -o "$tmp/check"
TZ=UTC "$tmp/check"
