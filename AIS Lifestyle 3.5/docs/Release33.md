# AIS Lifestyle 3.3 · Build 12

24 December 2026 · Internal engineering candidate for iPhone and Apple Watch

Use fictional data on a dedicated pair. This is an unsigned Xcode source project. Both app targets keep their existing bundle identifiers, 26.0 deployment targets and three original Core ML model files. Install both apps together. The [device checklist](Device33.md) includes the 3.2 upgrade path. Retain a separate copy of the older build until migration is verified.

## What the wearer controls

Start Auto count explicitly and teach a movement with three examples from the existing routine. The Watch automatically saves two consecutive matches together and updates the estimate as a set continues. Keep normal pacing and rest. Similar gestures may still count. Stop before changing exercise in single-movement mode. The app cannot establish technique, posture, a change in spinal curvature or a completed care-plan session.

| Action | Watch behavior |
|---|---|
| Stop now | Stops sampling immediately. An unconfirmed last movement may be missing. The Watch distinguishes this from a complete saved count. |
| Finish set | If a movement is already in progress, accepts up to 400 ms of additional sensor samples to evaluate the return. It ends earlier on a decision. Stop now remains available. No movement in progress means immediate stop. |
| Review last set | Confirm, adjust or remove a saved estimate. If the first pair never completed there is no saved set to correct. Leaving it unlogged is fine. No extra repetitions are needed. |
| Retry sync on iPhone | Requests the latest Watch copy. Compare histories identifies sets that might return or disappear. Leaving comparison keeps the phone copy. Check the Watch first if records are unexpected. |

## Changes tested against the 3.2 review

### E01 · Recovery after an interrupted history write

The iPhone first records the pending edit time, revision ID and whether review is required. The small atomic file uses complete file protection and contains no names, movements, check-ins or counts. A current Watch reply must also account for the interrupted change. An older reply stays on hold. A new branch without the change can require explicit comparison. A later unrelated edit alone cannot resolve the outstanding receipt. Successful commits clear it. If cleanup was interrupted, the next launch compares it with the committed state.

The original 14-case review program ran unchanged against the new stores. Silent returns went from six to zero. The extended harness then sent a correction and checked durable convergence in all 14 cases, rejecting superseded approvals. It also tested another write failure during comparison, a genuine successor, interrupted cleanup, unreadable metadata and a blocked receipt path. The four original failed-write controls still pass.

**Limits.** The main file provides a fallback review checkpoint if the receipt alone cannot be saved. If neither location can be written, the app reports failure and retains the in-memory hold. A restart can lose evidence that was never persisted. Restoration of both devices to older copies, deletion of local data, real WatchConnectivity scheduling and complete disk exhaustion require separate evaluation. Do not rely on this build for an authoritative record.

### E02 · A steady set followed by a direction change

When the preceding three uninterrupted turns for the same label agree within 4° of one another, the directional exception requires a match within 0.75° of a taught example. Other runs retain the 3.2 size and duration checks for the wider exception. Original score, competition and two-match rules still apply. A hold requires two fresh matches after resuming.

| Synthetic test | 3.2 | 3.3 |
|---|---:|---:|
| Exact six-cycle sequences, each rest condition | 2,526 / 2,526 | 2,526 / 2,526 |
| Complete sequences with direction up to ±2° and size and duration up to ±4% | 2,011 / 2,526 | 2,011 / 2,526 |
| Nearby continuation credited after four central cycles, each rest condition | 448 / 2,464 | 338 / 2,464 |
| Same test restricted to 1° or 2° offsets | 152 / 896 | 42 / 896 |
| Nearby movement credited in isolation | 1,844 / 2,464 | 1,844 / 2,464 |
| Unwanted switches in the original difficult single-label grid | 9 / 138 | 9 / 138 |
| Wrong starts on that grid with direction information | 37 / 138 | 37 / 138 |

The 110 withheld continuations can prevent an overcount after a switch or miss a genuine variation. The nearby movements were deliberately difficult to separate. None qualified for joint teaching. These trials lack independent intent labels. The two rest conditions reuse the same inputs. Five additional variation seeds yielded 2,004–2,039 complete sequences per build. The development grid cannot estimate accuracy on people.

### E03 · Last movement and immediate cancellation

On clean Swift controller traces, Finish set saved the expected two or six repetitions at all five tested end intervals, including an immediate request followed by real samples from the simulated return. Stop now saved zero of two or five of six at 0 and 80 ms and reported the uncertain ending. It saved the complete count at the three longer intervals. A single match, immediate cancellation, missing callbacks, a late sample and a half-cycle generated no extra count. The deadline applies to both the monotonic clock and the sample timestamps. Actual Watch timing and accessibility remain unverified.

The C replay in rest.csv varies the end of the input stream. Its immediate cutoff still misses the final return. Finish set uses upcoming samples only with the wearer's express choice. It cannot recover a movement after sensing has stopped. The tests do not establish a recommended waiting time.

### E04 · Optional private entries

All 256 retained subsets and 256 multi-day period erasures passed, including preservation of unrelated tags. Stale saves and unverified additions were refused in 255 reduced subsets. Period discomfort is optional and disabled by default. These simulations cannot verify screen covers, actual backup exclusion, accessible cancellation, comfort or privacy on a shared device.

## Reproduce the checks

Run these commands from the extracted project root. The first command verifies the untouched source before Xcode creates local files. The optional supplement directory must contain results/benchmark28.csv.

```sh
shasum -a 256 -c docs/SHA256SUMS.txt
bash Tests/verify.sh
bash Tests/verify.sh /absolute/path/to/supplement
bash Tests/compare-motion.sh /absolute/path/AIS_Lifestyle_3.2_Xcode.zip /tmp/ais33-replay
```

The comparison requires the digest-verified 3.2 archive. The [CLI log](Evidence33/CLI.txt) includes the additional restoration, finish and privacy tests. The [comparison log](Evidence33/Comparison.txt) reports the generated motion tests. The 4,608 reminder settings and 2,250 signed margins relate to a separate reminder-policy experiment. The growth group had zero robust settings. Neither result measures exercise recognition.

### E05 · Native verification still open

The [native preflight](Evidence33/Native.txt) exited 2 because full Xcode and platform SDKs were unavailable. On the Xcode Mac, substitute a listed iPhone simulator ID. Optionally set AIS_ARCHIVE to an existing signed .xcarchive and AIS_RESULTS to an existing local folder. Keep build logs and result bundles private.

```sh
xcodebuild -project "AIS Lifestyle.xcodeproj" -scheme "AIS Lifestyle" -showdestinations
AIS_DESTINATION='platform=iOS Simulator,id=YOUR-UDID' bash Tests/native.sh
python3 Tests/validate.py /absolute/path/to/AIS.xcarchive
```

The native script captures Debug and Release build logs and simulator XCTest results. Verify signing, model loading, companion installation, background operation, battery, data protection, quiet hours and sharing on a dedicated pair. The [42 controls](Audit33.csv) keep S03 and S04 partial until hardware verification. Keep participant trials, external TestFlight and public release on hold pending independent review and validation on unseen wearers and days. Earlier release notes and evidence directories are historical.
