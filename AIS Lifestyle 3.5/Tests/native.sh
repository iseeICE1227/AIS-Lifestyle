#!/bin/bash
# Run on the Mac that has the Apple platform SDKs installed.
set -euo pipefail
cd "$(dirname "$0")/.."
if ! xcrun --sdk iphoneos --show-sdk-path >/dev/null 2>&1 || ! xcrun --sdk watchos --show-sdk-path >/dev/null 2>&1; then
    echo "Full Xcode with iOS and watchOS SDKs is required. Check xcode-select -p." >&2
    exit 2
fi
python3 -B Tests/validate.py
project=(-project "AIS Lifestyle.xcodeproj" -scheme "AIS Lifestyle")
result="$(mktemp -d "${AIS_RESULTS:-${TMPDIR:-/tmp}}/AIS35.XXXXXX")"
echo "Local verification results: $result"
xcodebuild -version | tee "$result/version.txt"
xcodebuild -showsdks > "$result/sdks.txt"
for mode in Debug Release; do
    xcodebuild "${project[@]}" -configuration "$mode" -destination "generic/platform=iOS" \
      -resultBundlePath "$result/$mode.xcresult" CODE_SIGNING_ALLOWED=NO build 2>&1 | tee "$result/$mode.log"
done
if [[ -z "${AIS_DESTINATION:-}" ]]; then
    xcodebuild "${project[@]}" -showdestinations
    echo 'Set AIS_DESTINATION to an available iOS Simulator, e.g. platform=iOS Simulator,id=YOUR-UDID, to run XCTest.' >&2
    exit 2
fi
xcodebuild "${project[@]}" -configuration Debug -destination "$AIS_DESTINATION" -only-testing:AISCoreTests \
    -resultBundlePath "$result/Simulator.xcresult" test 2>&1 | tee "$result/Simulator.log"
if [[ -n "${AIS_ARCHIVE:-}" ]]; then
    python3 -B Tests/validate.py "$AIS_ARCHIVE" | tee "$result/Archive.txt"
else
    echo 'Signed archive remains unchecked. Supply AIS_ARCHIVE to inspect it.'
fi
