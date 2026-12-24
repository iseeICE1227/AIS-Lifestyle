#!/bin/bash
set -eu
e="$(cd "$(dirname "$0")" && pwd)"
export scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
export checks="$scratch"
sed '/^@main struct CoachChecks/,$d' Tests/Regression/Coach.swift > "$scratch/Coach.swift"
cat "$e/Stop.swift" >> "$scratch/Coach.swift"
bash Tests/Regression/coach.sh
