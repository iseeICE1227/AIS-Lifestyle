# AIS Lifestyle 2.9 · Build 8

**Internal engineering only.** Use fictional records. The project targets iOS 26.0 and watchOS 26.0. Open AIS Lifestyle.xcodeproj and select the shared AIS Lifestyle scheme. See [the main guide](../README.md) for signing and device setup. The ZIP contains source. Native builds, installation and physical performance remain unverified.

## What changed for the wearer

A person names a movement, teaches three examples, then starts Auto count. Eligible combinations still support automatic label selection. A single loaded pattern now displays its name even when it is the only pattern saved. After a possible direction change the Watch pauses, gives one short cue and keeps prior estimates. The skipped cycle is never backfilled. Stop is above Resume. Stop and switch ends the old stream before choosing another pattern. Resume same starts a fresh set after two matching cycles. A pause ends after two minutes. Review last set opens the correction and deletion controls.

Stop before changing movements. A similar wrist gesture can still look like the selected exercise. Estimates stay separate from care-plan completion. No extra repetitions are required. Static holds, breathing, spinal alignment, exercise quality and clinical outcomes cannot be inferred here.

## What the comparison found

The baseline replay CSV matches the saved 2.8 readiness evidence byte for byte. The table counts groups, with four alternate cycles per switch. The last three rows are positive controls. Larger counts there are better.

| Synthetic condition | 2.8 | 2.9 existing pattern | 2.9 new pattern |
|---|---:|---:|---:|
| Wrong credits after a switch, two seconds added rest | 52 / 138 | 9 / 138 | 9 / 138 |
| Wrong credits after a switch, no added rest | 52 / 138 | 27 / 138 | 27 / 138 |
| Wrong credits when the alternate movement starts first | 52 / 138 | 52 / 138 | 37 / 138 |
| Wrong credits following a switch from a compatible pair, two seconds added rest | 0 / 168 | 0 / 168 | 0 / 168 |
| Selected movement replayed in isolation, all four counted | 306 / 306 | 306 / 306 | 306 / 306 |
| Combined mode, complete groups among accepted pairs | 336 / 336 | 336 / 336 | 336 / 336 |
| Broad start variation grid, all four counted | 139 / 420 | 139 / 420 | 113 / 420 |

The 138 challenges come from 92 pair configurations declined for combined recognition. Only the first profile is active. The other movement need never have been saved. The replay begins with four correct cycles and then changes movement without Stop. Nine configurations still produced extra credits after the added rest. The standard generator already includes about 0.68 seconds of settling after a cycle. “No added rest” preserves that pause. The isolated wrong-start test begins with the alternate gesture on a fresh detector.

Each build declined 92 of 204 combinations. The 112 accepted pairs generated 336 two-label groups. The separate calibration grids admitted 421 of 705 triplets. Every admitted example counted correctly when repeated in isolation. These development grids reuse synthetic movements. Results are regression evidence and cannot establish real-world accuracy.

### Missed counts matter

Continuity.c treats a direction change as variation in the same movement. It varies size, speed and direction after two correct repetitions, then supplies two further cycles. With no additional rest 2.9 counted all four in 250 of 350 trials. After two extra seconds it counted all four in 150 of 350. Check the per-angle breakdown in [Comparison.txt](Evidence29/Comparison.txt). In the broad grid the initial guard on new calibrations lost 26 complete groups. The direction limits are provisional. Do not ask users to change their normal movement or shorten rest to satisfy the detector.

## How it works

1. The existing time-warped distance limit of 0.205, runner-up separation of 0.06, pair admission and two-match rule are retained. This change applies only when one pattern is loaded, including recordings started with a single saved pattern.
2. The recognizer sums rotation-rate vectors for the first half of the resampled cycle and subtracts those of the return. It normalizes the result if the vector magnitude reaches 0.5 in scaled units and at least 65% of the summed magnitudes. A weak or complex arc falls back to ordinary matching. This is a Watch-frame direction.
3. New calibrations with usable turns in all three examples store the largest angular deviation from the chosen template as an optional local scalar in radians. Existing profiles keep their original first-match behavior. No template migration, new paired fields or new raw recording files are needed.
4. A single-label run compares eligible turns to its first stable match. The provisional limit is 13 degrees at entry and during continuous motion. It tightens to 8 degrees when the previous streak broke or the gap from the last match to the new trace is at least 1.5 seconds. New profiles also compare against the template using the greater of this limit and the observed training spread plus 3 degrees. These parameters were selected using the synthetic grids.
5. A mismatch returns -5 and prevents further credits until reset. The Watch ends the stream, clears pending motion and displays the pause. A new stream has its own callback identity. A previous stream cannot add to the next set. Explicit resume discards the prior transient reference and requires a new pair.

## Privacy and data control

My space checks isolation from backup on opening existing data. Failure keeps a warning visible and blocks additions. Erasing an unused tag is a no-op after a stale-file check. Removing a tag retains unrelated entries. The cover hides the form and its accessibility elements. Anyone with an unlocked phone may intentionally reveal the form. The cover provides discretion only. Existing backups, previously shared files and the regular journal are separate. The optional period tag remains off by default, excluded from paired summaries and never used for recognition.

## Reproduce on a Mac

From the extracted project directory run the following commands. Omit the supplement argument to skip the external reminder-policy comparison. That comparison is separate from motion recognition. The comparison script checks the SHA-256 of the original 2.8 archive before reading its detector and generator.

```bash
shasum -a 256 -c docs/SHA256SUMS.txt
bash Tests/verify.sh /absolute/path/to/extracted-supplement
bash Tests/compare-motion.sh /absolute/path/to/AIS_Lifestyle_2.8_Xcode.zip /tmp/ais29-replays
bash Tests/native.sh
AIS_DESTINATION='platform=iOS Simulator,id=YOUR-UDID' bash Tests/native.sh
python3 Tests/validate.py /absolute/path/to/Your.xcarchive
```

[CLI.txt](Evidence29/CLI.txt) includes sanitizer runs, seven shared test bodies and simulated Watch callbacks. [Native.txt](Evidence29/Native.txt) records the local SDK prerequisite failure. The comparison CSVs contain the original two-second condition. Order 0 teaches the fixed-angle pattern first. Order 1 teaches the varying pattern first. Groups 0, 1 and 2 are the base, varied and fixed-angle trajectories. Intended equals 1 for the selected pattern. Credits is its isolated replay count. Before_switch records the first four credits and after_switch records additional credits. Minus one marks an inapplicable switch. The other conditions are in the text logs. Use [Audit29.csv](Audit29.csv) for the current control register. Earlier reports remain historical.

## Release gates

- Build, sign, archive and upgrade from 2.8 on a dedicated pair. Exercise permission denial, motion loss, wrist-down capture, lock, background, runtime expiry, battery and delayed callbacks. Check Stop and the choice of a new label on the smallest Watch with large text and VoiceOver.
- Verify backup exclusion on the iPhone, cancellation of private dialogs, hidden and revealed screens, period-tag opt-out, stale drafts, deletion, preview and actual share output. Check offline edits and reconnect. The 512-ID history and stale in-flight plan replies remain limitations.
- Before recruitment obtain independent review and establish consent, withdrawal, privacy and age safeguards. Freeze the study protocol. Compare independently labeled wearers and days, preserving original estimates, false sets per unrelated hour, missed repetitions, auto-pauses and correction burden. Test optional choices privately with women and girls within the approved scope. Require separate release sign-off.
