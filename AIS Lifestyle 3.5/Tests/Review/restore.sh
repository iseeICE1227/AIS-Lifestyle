#!/bin/bash
set -eu
e="$(cd "$(dirname "$0")" && pwd)"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cp "$e/Restore.swift" "$tmp/Delivery.swift"
sed 's/^for scenario in .*/for scenario in good-restart durable-restart durable-edit-restart loss-resume loss-restart loss-edit-resume loss-edit-restart; do for gap in 2 257; do TZ=UTC "$tmp\/delivery" "$scenario" "$gap"; done; done/' Tests/Regression/delivery.sh > "$tmp/extra.sh"
bash "$tmp/extra.sh"
