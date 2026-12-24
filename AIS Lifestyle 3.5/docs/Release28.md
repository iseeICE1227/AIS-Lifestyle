# AIS Lifestyle 2.8 (7) · Engineering review

**Use fictional data for internal testing. Hold participant testing and distribution.** This source package builds on the verified 2.7 archive. The command-line suite uses the actual Swift core and C detector. Simulated hardware callbacks do not establish performance on people. There is no signed app in the ZIP.

## Start in Xcode

Extract the entire folder. Open AIS Lifestyle.xcodeproj and select the shared AIS Lifestyle scheme. Both deployment targets are 26.0. Use a full Xcode installation with both SDKs. Verify signing teams, IDs, capabilities, motion access and the Watch companion association before installing. For upgrade tests, keep the same identifiers and a test pair with fictional data. Keep the three bundled models, the configuration folder and the C bridging header in place.

## What a wearer will see

Learn a distinct, repeated wrist movement already included in the person's routine. Wait for a tap, return to the starting position and pause between examples. Three examples teach a template without adding exercise credit. Start counting explicitly. The first two matching cycles are recorded together, then repetitions update the same set. A pause discards a partial match. Stop ends recording and keeps previously saved sets. A count remains an estimate until reviewed. It never marks a care-plan session complete.

When compatible patterns are present, Start counting recognizes them automatically. When patterns are hard to distinguish, Count one movement lets the wearer select a saved pattern without deleting others. Stop before switching. This option limits the labels available to the detector. It cannot determine the user's intent. Similar gestures can still register. Keep the timer available and never ask for extra repetitions to satisfy a device.

## Comparison with 2.7

| Deterministic test | 2.7 | 2.8 |
| --- | ---: | ---: |
| Calibration triplets accepted, of 705 | 421 | 421 |
| Accepted triplets replaying all three examples | 419 | 421 |
| Accepted triplets with a missed example | 2 | 0 |
| Neighboring pattern combinations declined, of 204 | 48 | 92 |
| Combined replay groups attempted | 468 | 336 |
| Fully credited groups | 360 | 336 |
| Incomplete or ambiguous groups | 102 | 0 |
| Wrong-label groups | 6 | 0 |
| Single-cycle credits during paired-pattern test | 0 | 0 |
| Four cycles credited in the separate 420-case variation sweep | 139 | 139 |

The 465-case development grid and 240-case second grid vary synthetic wrist axes, duration, amplitude and noise phase. Each accepted triplet is replayed four times per example. The two original misses occurred at a 19-degree generated wrist axis offset with durations of 2.5 and 3.5 seconds. These cases informed development. The results are regression evidence only.

The competing-pattern fixture uses 17 separations, two directions, three durations and two teaching orders. A declined pair never enters replay. Three four-cycle groups run for each remaining pair. This version declines 44 more pairs. It sacrifices some combined-mode coverage to reduce mistaken labels. The fixture does not establish zero errors on real movements. The 420-case variation sweep still misses all four repetitions in 281 cases. Unseen gestures, fit changes, breathing exercises, static holds, technique, spinal alignment and clinical outcomes remain outside validated claims.

## Implementation boundaries

1. Keep the original three-example medoid and all admission gates. If a narrow pass would fail with an extra 0.010 distance units, blend its normalized phase samples with the triplet mean at 75% and 25%. Preserve start orientation and duration. Require every example to pass again with the extra margin. Reject the new pattern if this fails. Existing patterns are never silently retrained.
2. The live DTW maximum stays 0.205, with a 0.06 runner-up gap. The detector saves the largest example-to-template distance and a close-match flag locally with the learned pattern. No new raw trace archive or paired-device fields are added. A previous template without spread metadata uses the conservative 0.205 maximum.
3. Compare both template directions against the larger of 0.23 and twice the larger spread plus 0.07. This is an engineering heuristic. It offers no mathematical guarantee for new movements. Combined counting abstains if a loaded pair fails. An overlapping new profile is declined. Existing patterns remain available individually.
4. The iPhone checks folder backup exclusion before accepting new My space content. An injected failure blocks additions without blocking deletion. Earlier files, system backups and physical iPhone behavior still require inspection. Erasing My space leaves the regular journal, exercise history and previously shared copies separate.
5. Silent log checks remain opt-in per launch. In-flight plan replies can be stale. The phone's removed-ID history is limited to 512 observed IDs. Test missed deletions and recovered devices. The motion recorder and optional passive monitoring have separate controls.

## Reproduce

Run from the extracted project directory on a Mac with Swift, Clang and Python 3. Supply the original supplement directory containing results/benchmark28.csv to repeat the external policy comparison. Omit the argument if unavailable. Only the optional comparison is skipped.

```bash
shasum -a 256 -c docs/SHA256SUMS.txt
bash Tests/verify.sh /absolute/path/to/extracted-supplement
bash Tests/compare-motion.sh /absolute/path/to/AIS_Lifestyle_2.7_Xcode.zip
bash Tests/native.sh
AIS_DESTINATION='platform=iOS Simulator,id=YOUR-UDID' bash Tests/native.sh
python3 Tests/validate.py /absolute/path/to/Your.xcarchive
```

The CLI compares the policy simulation separately from exercise detection. The paper's simulated settings do not validate wrist recognition. The simulator and CLI cannot establish on-wrist accuracy. Tests/Regression/Coach.swift uses temporary storage, simulated Core Motion, runtime and connection objects, and the actual Watch controller, Swift store and compiled detector. Pair.swift instead uses an injected clock and an ordered connection to test timing. Journal and summary probes extract the current functions and bind fictional data. Earlier versioned registers, reports and docs/Evidence are historical. Use docs/Evidence28 and docs/Audit28.csv for build 7.

## Before broader use

- Complete native Debug and Release builds, simulator XCTest, signed archive checks and upgrade on a real pair. Verify the iPhone backup exclusion flag, restart, notifications, deletion, share previews and recovery after interrupted sync.
- On the smallest target Watch test wrist-down capture, placement changes, battery, interrupted sessions, single-pattern selection, VoiceOver, large text, one-handed stop and false matches during daily activities.
- Before any study, obtain appropriate review, consent, withdrawal procedures and safeguards for minors. Test optional, dated period information, refusal and deletion with the intended population. Avoid requiring symptom entry or inferring gender. Freeze evaluation by wearer and day, keep original estimates before corrections, and report outages, false sets per unrelated hour, count error, missed singletons and uncertainty per wearer. A new independent release decision is required.
