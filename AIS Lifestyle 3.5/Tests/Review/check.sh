#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cp Tests/Review/* "$out"/
bash "$out/restore.sh" > "$out/restore.txt"
cat "$out/restore.txt"
python3 "$out/evaluate.py"
bash "$out/intent.sh"
bash "$out/stop.sh"
bash "$out/private.sh"
bash "$out/dual.sh"
bash "$out/end.sh"
python3 "$out/analyze.py"
bash "$out/first.sh"
bash "$out/care.sh"
bash "$out/live.sh"
python3 "$out/continuity.py"
if [[ -n "${1:-}" ]]; then
    mkdir -p "$1"
    cp "$out"/{dual,end,first,tagged,routine,live,privacy}.csv "$1/"
fi
