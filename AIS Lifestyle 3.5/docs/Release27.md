# AIS Lifestyle 2.7 (6) · Engineering review

**Hold participant testing and public release.** This candidate was reconstructed from the 2.6 ZIP and the available edit history when the original Mac working folder became unavailable. It is a new source candidate. No native build, physical Watch, patient records or clinical study are represented in the results. Earlier versioned documents and Audit26.csv are historical.

## Reproduce the evidence

From the extracted project folder, run the following with Bash, Python 3 and a C compiler. The comparison needs the original audited 2.6 ZIP. The paper supplement is optional and is not redistributed.

```bash
python3 -B Tests/validate.py
bash Tests/counter.sh
bash Tests/motion-audit.sh
bash Tests/compare-motion.sh /absolute/path/to/AIS_Lifestyle_2.6_Xcode.zip
```

On the Linux audit host, LeakSanitizer could not run under the process tracer. The audit used ASAN_OPTIONS=detect_leaks=0 for the instrumented command. Address and undefined-behavior checks stayed on. Run leak and resource profiling on the target hardware.

On a Mac with Swift and Xcode, run the full suite. Run the first command without an argument to skip the external benchmark. Set AIS_DESTINATION to an actual available simulator and run native.sh again after listing destinations. Native builds and a signed archive are separate gates.

```bash
bash Tests/verify.sh /absolute/path/to/extracted-supplement
bash Tests/native.sh
AIS_DESTINATION='platform=iOS Simulator,id=SIMULATOR_UDID' bash Tests/native.sh
python3 Tests/validate.py /absolute/path/to/App.xcarchive
```

The Swift regressions are staged and unexecuted here. Core.swift exercises real store code in temporary folders. Pair.swift and fixture.py substitute the phone connection, haptic sink, clock, preferences and storage roots in temporary branches. Summary.swift.in uses the extracted summary function with simulated providers. journal.sh extracts the regular journal store for stale-editor tests. A successful CLI run still requires the hardware and human checks in the register.

## Counting findings

Every calibration example must match its chosen representative within 0.205 distance units and be separated from existing competitors by at least 0.06. Event −4 rejects a failed calibration. Event 7 marks an accepted calibration where adding 0.010 to the distance would disqualify at least one example. This exploratory warning appears when teaching ends. It does not change counting, existing saved templates or the recognition threshold. The 200 ms gap and 22 s pair boundaries use nearest-microsecond comparisons.

The original 41-triplet sweep accepted 21 patterns in 2.7. Each third trajectory replayed four times. The 420-case motion sweep still counted all four repetitions in 139 runs and zero in 281. Angles describe synthetic wrist axes only.

The new development grid varies the third example across 31 axes, five amplitudes and three durations. The second grid shifts the starting axis, first two examples, amplitudes, durations and replay phase across 240 cases. Each example of an accepted triplet is replayed four times in a fresh detector. In 2.6, 419 of 490 accepted triplets replayed fully. In 2.7, 419 of 421 replayed fully. Two misses remain at a 19-degree synthetic offset with 2.5 or 3.5 seconds. Both triggered warnings, as did 26 successful triplets. A regression pass allows the documented two misses. The separate readiness criterion M07 requires zero and remains failed.

These are deterministic development fixtures with shared generator code. They provide no real-world accuracy estimate. A new pattern may also change competition with older patterns whose original examples were not retained. Do not train on extra repetitions. Keep the existing timer and manual options available.

## Privacy, correction and reminders

- My space checks for stale drafts and disk changes. New entries expire at the start of day eight using the calendar at capture. Cleanup occurs on load or entry update. Older rows use their recorded day keys. Future dates are hidden and remain erasable. A wrong forward clock adjustment can still trigger expiry.
- The regular journal checks the current disk contents before replacing them. Check-in and brace drafts track revisions. My space, the journal and exercise logs have separate deletion controls. Test old drafts and partial failures across windows, device lock and relaunch.
- An expired set cannot report a successful correction. Confirmed wear alone appears in dated brace fields. The phone retains the 512 most recently removed exercise IDs it observed to reject re-dated rows. Unseen deletions, older IDs, reinstalls or restored device state remain open recovery risks. These IDs contain no symptoms, counts or names.
- A verified repeat can clear transient sync warnings. Equal-version conflicts need a newer acceptable snapshot. Watch checks start off each process. Switching off works in memory before writing. The review retains its most recent day and checks the local offset and window. Legacy prompted values remain readable as silent status.
- A delayed phone reply may still be stale. The Watch no longer interrupts on an exercise log check. Activity reminders on iPhone now recheck the opt-in after submission. This cannot recall a notification already seen. Verify with real devices, rapid preference changes, denied permissions and both types of reminders.

## Decision gates

Use fictional records until native testing and review are complete. Test Debug and Release, install and upgrade on a pair, confirm model packaging and archive declarations, measure wrist-down gaps, battery and negative activities. Check VoiceOver, large text, one-handed stopping, privacy covers, optional period information, skip, erase and the exact share destination. Confirm backup behavior separately. Do not imply that the separate passive monitoring feature stops with Auto count.

Before any wearer study, arrange oversight, informed choice, withdrawal and safeguards for minors as applicable. Include women and girls within the authorized population without requiring menstrual information. Separate calibration and holdout days, blind observers to predictions, retain estimates before corrections, and report missed singles, false sets per unrelated hour, count error, outages and uncertainty by wearer. The paper benchmark concerns reminder policy only. Require independent review of the exact build before changing the release decision.
