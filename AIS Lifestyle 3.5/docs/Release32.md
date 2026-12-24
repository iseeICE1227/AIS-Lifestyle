# AIS Lifestyle 3.2 · Build 11

**Decision on 23 December 2026 — internal engineering with fictional records only.** This unsigned Xcode project preserves the iPhone and Watch identifiers, iOS 26.0 and watchOS 26.0 targets, shared scheme and three original Core ML models. Full Xcode was unavailable on the build host. Native builds, XCTest on a simulator, signed installation, paired operation and wearer evaluation remain open.

## Upgrading from 3.1

Update both apps and open them together. The first history update after launch or a failed phone save may take longer. The Watch can still record offline. If the iPhone reports a wait, open **Scoliosis exercises → Paired Apple Watch → Retry sync**. Compare both copies before replacing a history. Retain the phone copy whenever the discrepancy is unclear. A 3.1 peer cannot answer the new refresh request.

Start Auto count explicitly. Learn movements using three examples from the existing routine. After two matching cycles the Watch saves the first two together and updates the estimate as you continue. Stop before changing exercises in single-movement mode. Leave missed movements uncounted or correct the estimate later. Do not repeat a movement to make the display agree. The Watch estimates repeated wrist motion. It cannot verify scoliosis-specific technique, static holds, breathing, session completion or a change in spinal curvature.

## Changes from the 3.1 audit

**D01 · Delayed history after a failed write.** The iPhone asks the Watch to republish its current exercise log with a matching request ID. A retry replaces the request ID. The phone checks the newest revision seen during recovery and applies the existing deletion and review rules. A response alone cannot approve a divergent copy. This depends on the Watch retaining an authoritative history. The in-memory revision check disappears on restart, so freshness then depends on a new Watch reply. Test restored devices and re-pairing separately.

The failure harness interrupts the phone write, restores writable storage, delivers an earlier set and inspects the phone file before retry. All four combinations of two or 257 edits and resume or relaunch kept zero stale sets on disk and retained a warning. Both histories converged after redelivery and any required review. Ordinary delivery, 256 versus 257 edits, duplicates and stale approvals are separate controls. These tests simulate transport and storage.

**D02 · Stale Watch screens.** Watch views share a serialized pattern store. Starting and forgetting reread the saved list. Writes require the current revision, and removal is blocked during capture. In the two-controller test the older screen could no longer start the forgotten Reach pattern, save its two reps or restore it when deleting Lift. Stale teaching and unreadable storage were also tested. Forgetting leaves existing set history intact.

**D03 · Variation within a set.** A saved example can still match within 0.75° if the larger relative error in duration or peak excursion is at most 8%. Between 0.75° and 2°, the same error limit applies. At least one other taught direction must differ by more than 8.5°. Each such alternative must have at least 10% error and trail by at least six percentage points. The ordinary turn guards remain. A 3.1 pattern with the three example descriptors can use this change immediately. Older patterns without them retain their previous behavior. The eight new cue tests include opposite directions and contradictory timing.

### Six-cycle replays

Of 705 synthetic teaching attempts, 421 were accepted. Each accepted trio generated six orders, repeated twice within each sequence, giving 2,526 sequences per condition. A complete sequence credited all six cycles without a hold. A hold ends that replay. Zero-credit and held sequences may overlap. These are development tests on generated signals, with no independent wearer labels.

| Perturbation, no added rest | 3.1 complete | 3.2 complete | 3.2 held | 3.2 zero credits |
|---|---:|---:|---:|---:|
| Exact taught examples | 2,526 | 2,526 | 0 | 0 |
| One offset up to ±2° per sequence | 1,606 | 2,262 | 240 | 158 |
| New offset up to ±1° per cycle | 1,513 | 2,282 | 243 | 103 |
| New offset up to ±2° per cycle | 1,184 | 2,111 | 387 | 203 |
| ±2° plus size and duration up to ±4% each | 1,189 | 2,011 | 462 | 216 |
| Size and duration up to ±4% only | 2,526 | 2,526 | 0 | 0 |

Combined variation improved from 47.1% to 79.6% on the audited inputs. All 822 newly complete sequences came without losing a previously complete sequence. The [five further seeds](Evidence32/joint-repeat.csv) produced 2,004–2,039 complete sequences on 3.2 versus 1,150–1,176 on 3.1. These trials reuse the same calibration grid. They cannot establish real-world accuracy.

**Remaining errors.** Alternating ±1° gave 2,106 complete sequences with no added rest and 2,108 with two extra seconds. At ±3° only 686 completed in either case. Of 204 competing pairs, 92 were declined. All 336 accepted replay groups passed. In the separate hard single-movement challenge drawn from declined pairs, both builds still credited 9 of 138 unwanted switches and started incorrectly in 37 of 138 trials with direction information, or 52 without it. Similar movements can fool the counter. Measure errors on independent recordings before changing these thresholds.

**D04 · Optional private entries.** The expanded tests cover 147 calendar boundaries including 167-, 168- and 169-hour intervals. All eight choices persisted, including one unchanged selection, while backup verification was unavailable, all eight additions were blocked, and seven stale saves were rejected. An unreadable file remained intact. Period discomfort remains optional and off by default. Its removal should preserve unrelated choices and the original expiry. Verify real storage, backups, screen covers, VoiceOver, cancellation and withdrawal on hardware.

**D05 · Test reporting.** The register now counts ten shared release checks. They ran through the command line. See [native preflight](Evidence32/Native.txt) for the missing SDKs. The paper comparison covers reminder settings and margins only. It supplies no recognition validation.

## Reproduce and decide

Run from the extracted project root before opening it in Xcode. The optional paper folder must contain results/benchmark28.csv. The comparison requires the original 3.1 archive and checks its digest first.

```sh
shasum -a 256 -c docs/SHA256SUMS.txt
bash Tests/verify.sh
bash Tests/verify.sh /absolute/path/to/paper
bash Tests/compare-motion.sh /absolute/path/AIS_Lifestyle_3.1_Xcode.zip /tmp/ais32-replays
```

With full Xcode, substitute the available simulator ID and the signed archive path.

```sh
AIS_DESTINATION='platform=iOS Simulator,id=YOUR-UDID' bash Tests/native.sh
python3 Tests/validate.py /absolute/path/to/AIS.xcarchive
```

Review [CLI results](Evidence32/CLI.txt), [detector comparison](Evidence32/Comparison.txt), [42 controls](Audit32.csv) and the [paired-device protocol](Device32.md). Treat the 3.1 notes and earlier evidence as historical. The two earlier failed controls are partial pending hardware evidence. Keep participant use and distribution on hold pending independent review, privacy and usability checks, native verification and evaluation on unseen wearers and days.
