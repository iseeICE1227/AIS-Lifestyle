#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
watch="AIS Lifestyle Watch App"
sed '/^int main(void)/,$d' Tests/CounterTests.c > "$tmp/Generator.h"
flags=(-DBUILD31 -DBUILD30 -DCHECK_CANDIDATE -DWITH_TURN -std=c11 -g -fsanitize=address,undefined -fno-omit-frame-pointer -O1 -I"$watch" -I"$tmp")
if [[ $(uname -s) == Linux ]]; then flags+=(-no-pie); fi
export UBSAN_OPTIONS=halt_on_error=1
for file in Tests/CounterTests.c Tests/Regression/Motion.c Tests/Regression/Transfer.c Tests/Regression/Competition.c Tests/Regression/Switch.c Tests/Regression/Continuity.c Tests/Regression/Variants.c Tests/Regression/Cue.c; do
    cc "${flags[@]}" "$file" "$watch/AISCounter.c" -lm -o "$tmp/replay"
    "$tmp/replay"
done
cc "${flags[@]}" Tests/Regression/Boundary.c -lm -o "$tmp/boundary"
"$tmp/boundary"
cc "${flags[@]}" Tests/Regression/Transitions.c "$watch/AISCounter.c" -lm -o "$tmp/transitions"
"$tmp/transitions"
cc "${flags[@]}" -DCURRENT Tests/Regression/Rotation.c "$watch/AISCounter.c" -lm -o "$tmp/rotation"
"$tmp/rotation" > "$tmp/rotation.csv"
python3 Tests/Regression/RotationCheck.py "$tmp/rotation.csv"

cc "${flags[@]}" Tests/Regression/Mixed.c "$watch/AISCounter.c" -lm -o "$tmp/mix"
"$tmp/mix" > "$tmp/mixed-3.5.csv"
for d in 0.5 1 3; do "$tmp/mix" "$d" > "$tmp/shift-$d.csv"; done
cc "${flags[@]}" -UBUILD31 Tests/Regression/Mixed.c "$watch/AISCounter.c" -lm -o "$tmp/legacy"
"$tmp/legacy" > "$tmp/mixed-legacy.csv"
python3 Tests/Regression/MixedCheck.py "$tmp"
