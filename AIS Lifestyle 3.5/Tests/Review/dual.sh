#!/bin/bash
set -eu
e="$(cd "$(dirname "$0")" && pwd)"
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
python3 "$e/dual.py" "$dir"
bash "$dir/run.sh" > "$e/dual.csv"
