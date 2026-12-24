#!/bin/bash
set -eu
e="$(cd "$(dirname "$0")" && pwd)"
export scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
export checks="$scratch"
sed '/^@main struct CoachChecks/,$d' Tests/Regression/Coach.swift > "$scratch/Coach.swift"
cat "$e/End.swift" >> "$scratch/Coach.swift"
echo 'cycles,action,offset_ms,prior,final,incomplete,newRows,detail' > "$e/end.csv"
bash Tests/Regression/coach.sh >> "$e/end.csv"
