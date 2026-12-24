#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
xcodebuild -project "AIS Lifestyle.xcodeproj" -scheme "AIS Lifestyle" \
  -configuration Debug -destination "generic/platform=iOS" \
  CODE_SIGNING_ALLOWED=NO build
