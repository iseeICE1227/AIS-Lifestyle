#!/bin/bash
set -eu
e="$(cd "$(dirname "$0")" && pwd)"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cp "$e/Intent.swift" "$tmp/Delivery.swift"
sed 's/^for scenario in .*/TZ=UTC "$tmp\/delivery"/' Tests/Regression/delivery.sh > "$tmp/extra.sh"
bash "$tmp/extra.sh"
