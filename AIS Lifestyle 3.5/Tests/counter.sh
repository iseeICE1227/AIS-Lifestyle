#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
watch="AIS Lifestyle Watch App"
cc -std=c11 -O2 -Wall -Wextra -Werror -pedantic -I"$watch" "$watch/AISCounter.c" Tests/CounterTests.c -lm -o "$tmp/replay"
"$tmp/replay"
