> See [the 3.5 release review](Release35.md) for current recognition behavior and tests. Earlier notes below are historical.


> Historical 2.4 recognition design. See [2.6 changes](Release26.md) for pause and resume. See [2.5 changes](Care25.md) for correction controls, sharing and current checks.

# Automatic exercise recognition

## What the Watch learns

The included activity classifiers label ordinary activity. They have no scoliosis-specific exercise classes. Auto count uses a separate personalized recognizer. An exercise label comes from the wearer, who demonstrates an existing prescribed movement. There is no universal library of Schroth movements. A movement must be repeatable and distinguishable from other actions using only the worn wrist.

The detector learns a template from three accepted cycles. The wearer should keep their normal technique. If a usual exercise has no clear wrist excursion and return, use the existing manual log. Do not change the exercise or add repetitions for the detector. It cannot observe breathing technique, the opposite arm, vertebral rotation, spinal alignment or adherence.

## How a set is recorded

1. The Watch requests a physical-therapy extended runtime session and samples Core Motion device motion at a requested 25 Hz. Capture is explicitly started and is independent of the existing passive activity monitor. The Watch can end the runtime session.
2. The first three seconds allow time to settle. A stable reference requires about 0.48 seconds of quiet motion. A click marks readiness. The detector filters gravity, rotation rate and user acceleration. It looks for an excursion followed by at least 0.23 seconds near the starting orientation. Each complete cycle must last 1–14 seconds. Cycles with very small orientation changes, excessively irregular paths, implausible readings or large timestamp gaps are rejected.
3. Each accepted cycle is resampled to 32 phases. A constrained dynamic time warping comparison uses nine channels plus duration and initial orientation. The representative training example minimizes total distance to the other examples. A duplicate pattern or inconsistent example is rejected. Matching uses only templates learned with the same Watch wrist and crown settings.
4. For a candidate to count, its best distance must be at most 0.205 with a gap of at least 0.06 to the next match. These are engineering thresholds on a distance scale. They have no calibrated probability interpretation. They have not been tuned against patient measurements.
5. Two consecutive matches of the same pattern within 22 seconds start a set and credit both repetitions. A rejected cycle, sensor interruption, new label or longer interval breaks the sequence. Further accepted repetitions update that set in place using its ID. A single unconfirmed match is discarded on stop. A matching unrelated gesture repeated twice can still cause a false count.
6. Capture ends on Stop, leaving the screen, a system interruption, a change in Watch placement settings, the local date changing, ten seconds without sensor callbacks, two minutes without an accepted example or counted repetition, or the 30-minute cap. Sensor delivery while the wrist is down must be checked on real hardware.

## Privacy and upgrade behavior

- Templates contain resampled motion features. They stay in a protected Watch file until individually removed. The rolling sensor buffer stays in memory. This feature does not export raw signals or activate the original manual research recorder.
- Exercise summaries include a user-entered name, ID, date, latest match time and estimated count. The existing paired app channel transports snapshots. Successful local saves are retained if the paired phone is offline. Check both devices after reconnecting.
- The optional detected field permits old 2.3 exercise logs to load without migration. Update both targets together. The existing manual count and reminder input are unchanged. Sensor-only days remain unknown for confirmed sessions. Only the opt-in exercise section of the visit summary includes these estimates.
- If the prescription changes, review the saved patterns and remove those no longer relevant. Pattern recognition does not authorize an exercise.

## Verification and remaining work

The production C implementation was compiled using GCC with C11, strict warnings and the same header used by the Watch bridge. Run the independent replay from the project root.

    bash Tests/counter.sh

The replay learned two synthetic trajectories in different planes, then counted 50 cycles of each across a 100-cycle sequence with varying duration, magnitude and timestamp jitter. Additional checks cover single events, settling, long pauses, small and partial arcs, reverse direction, rapid movements, stillness, continuous arm swing, invalid timestamps, sensor gaps, ambiguous matches, mixed training examples and duplicate patterns. The tests also passed AddressSanitizer and UndefinedBehaviorSanitizer with leak detection disabled because this host cannot run LeakSanitizer. The synthetic generators use simplified signals. Their results cannot estimate sensitivity or precision in patients.

This version was prepared on Linux without Swift or Apple SDKs. The new Swift tests for migration, idempotence, deletion, retention, packet size and separation of manual counts are included but unexecuted. In a macOS environment with Xcode 26 or newer, run the following commands.

    bash Tests/run.sh
    bash Tests/build.sh

The first script includes the C replay, property-list checks, Swift parsing, log tests and prior policy audit. The second requests an unsigned iOS build including the embedded Watch app. For device tests, configure signing for both targets.

## Paired-device check

- Verify the Watch target includes AISCounter.c and the bridging header. Confirm the built Watch Info.plist contains WKBackgroundModes with physical-therapy and the motion purpose string. Confirm both targets still open with an existing 2.3 log.
- Deny motion permission and verify no counts are created. Enable permission. Verify idle timeout, Stop, navigation away, wrist-down capture, and system interruptions. Check that stale callbacks do not add reps after stopping.
- With an approved routine and appropriate consent, compare separate calibration and test sessions against observer-labeled movement, start and end times, and rep counts. Use only exercises already prescribed. Include non-exercise tasks with similar wrist motion. Test both watch placements with separate training.
- Report first-match delay, missed and extra repetitions per set, exercise label confusion, absolute count error, false detections per hour of unrelated activity, and missing sensor time. Stratify by movement and wearer. Avoid presenting synthetic test performance as clinical validation.
- Test offline capture, reconnect, repeated snapshot delivery, mistaken-set deletion and clearing on the paired phone. Confirm that a sensor-only day shows estimated reps and no confirmed session. Verify that the visit summary excludes exercises by default.

## References

- [Apple Core Motion device motion](https://developer.apple.com/documentation/coremotion/cmdevicemotion)
- [Apple extended runtime sessions](https://developer.apple.com/documentation/watchkit/using-extended-runtime-sessions)
- [Apple Watch background modes](https://developer.apple.com/documentation/bundleresources/information-property-list/wkbackgroundmodes)
- [Johns Hopkins Medicine on individualized Schroth therapy](https://www.hopkinsmedicine.org/health/conditions-and-diseases/scoliosis/schroth-method-for-scoliosis)
