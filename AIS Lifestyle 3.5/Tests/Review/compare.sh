#!/bin/bash
set -eu
e="$(cd "$(dirname "$0")" && pwd)"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
sed '/^int main(void)/,$d' Tests/CounterTests.c > "$tmp/Generator.h"
for version in 3.4 3.5; do
 if [[ $version == 3.4 ]]; then
  test "$(shasum -a 256 "$1"|cut -d' ' -f1)" = ceb9c29daa59fcd7c5b495ce4dfa4555de4088ba756d5d0f4aca95c4f920e9e3
  unzip -jq "$1" 'AIS Lifestyle/AIS Lifestyle Watch App/AISCounter.*' -d "$tmp"
  src="$tmp"
 else src='AIS Lifestyle Watch App'; fi
 cc -std=c11 -O2 -I"$tmp" -I"$src" "$e/neighbors.c" "$src/AISCounter.c" -lm -o "$tmp/adjacent"
 "$tmp/adjacent" > "$e/near-$version.csv"
done
