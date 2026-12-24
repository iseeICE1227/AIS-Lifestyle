#!/bin/bash
# Compare only the audited 3.4 detector with the new candidate.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/prior"
python3 - "${1:?Supply the absolute path to the 3.4 Xcode ZIP}" "$tmp/prior" <<'PY'
from pathlib import Path
import zipfile,sys,hashlib
source,folder=map(Path,sys.argv[1:])
expected='ceb9c29daa59fcd7c5b495ce4dfa4555de4088ba756d5d0f4aca95c4f920e9e3'
if hashlib.sha256(source.read_bytes()).hexdigest()!=expected: raise SystemExit("Select the audited 3.4 ZIP")
with zipfile.ZipFile(source) as z:
    for f in ['AISCounter.h','AISCounter.c']:
        (folder/f).write_bytes(z.read('AIS Lifestyle/AIS Lifestyle Watch App/'+f))
    if z.read("AIS Lifestyle/Tests/CounterTests.c")!=Path("Tests/CounterTests.c").read_bytes():
        raise SystemExit("Sample generator changed")
PY
sed '/^int main(void)/,$d' Tests/CounterTests.c > "$tmp/Generator.h"
for version in 3.4 3.5; do
    if [[ "$version" == 3.4 ]]; then src="$tmp/prior"; else src='AIS Lifestyle Watch App'; fi
    echo "Detector $version"
    flags=(-DBUILD30 -DCHECK_CANDIDATE -DWITH_TURN -std=c11 -O2 -I"$src" -I"$tmp")
    flags+=(-DBUILD31)
    for test in Transfer Competition Switch Continuity Transitions; do
        cc "${flags[@]}" "$src/AISCounter.c" "Tests/Regression/$test.c" -lm -o "$tmp/test"
        "$tmp/test"
        if [[ "$test" == Switch && -n "${2:-}" ]]; then
            mkdir -p "$2"
            "$tmp/test" old > "$2/switch-$version-existing.csv"
            "$tmp/test" new > "$2/switch-$version-new.csv"
        fi
    done
    cc "${flags[@]}" Tests/Regression/Mixed.c "$src/AISCounter.c" -lm -o "$tmp/mix"
    "$tmp/mix" > "$tmp/mixed-$version.csv"
    if [[ $version == 3.5 ]]; then
        for d in 0.5 1 3; do "$tmp/mix" "$d" > "$tmp/shift-$d.csv"; done
        cc "${flags[@]}" -UBUILD31 Tests/Regression/Mixed.c "$src/AISCounter.c" -lm -o "$tmp/legacy"
        "$tmp/legacy" > "$tmp/mixed-legacy.csv"
    fi
    cc "${flags[@]}" -DCURRENT "$src/AISCounter.c" Tests/Regression/Rotation.c -lm -o "$tmp/rotation"
    "$tmp/rotation" > "$tmp/rotation-$version.csv"
    if [[ -n "${2:-}" ]]; then cp "$tmp/rotation-$version.csv" "$2/"; fi
done
python3 Tests/Regression/RotationCheck.py "$tmp/rotation-3.5.csv" "$tmp/rotation-3.4.csv"

python3 Tests/Regression/MixedCheck.py "$tmp"
if [[ -n "${2:-}" ]]; then cp "$tmp"/mixed-*.csv "$tmp"/shift-*.csv "$2/"; fi

python3 Tests/Regression/Variation.py "$tmp" "$tmp/prior"
if [[ -n "${2:-}" ]]; then cp "$tmp"/joint-repeat.csv "$tmp"/varied-*.csv "$2/"; fi

cp Tests/Review/{compare.sh,neighbors.c,rest.py,score.py} "$tmp"/
bash "$tmp/compare.sh" "$1" 2> "$tmp/declined.txt"
python3 "$tmp/score.py"
python3 "$tmp/rest.py"
if [[ -n "${2:-}" ]]; then cp "$tmp"/near-*.csv "$tmp"/rest.csv "$tmp"/declined.txt "$2/"; fi

python3 Tests/Review/steady.py "$1" "$tmp"
python3 "Tests/Review/size probe.py" "$tmp" "$tmp/prior"
if [[ -n "${2:-}" ]]; then cp "$tmp"/steady.csv "$tmp"/size-probe.csv "$2/"; fi

python3 Tests/Review/vary.py "$1" "$tmp"
if [[ -n "${2:-}" ]]; then cp "$tmp"/vary.csv "$2/"; fi
