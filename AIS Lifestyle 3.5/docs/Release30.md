# AIS Lifestyle 3.0 · Build 9

**Internal testing with fictional records only.** Open AIS Lifestyle.xcodeproj in full Xcode and use the shared AIS Lifestyle scheme. This source update preserves the paired app targets, identifiers, three bundled models and deployment targets of iOS 26.0 and watchOS 26.0. No signed archive is included. The previous version remains available separately.

## Results for the seven findings

| Finding | Change | Verified here | Still open |
|---|---|---|---|
| F01 · multiple patterns | Check the winning pattern against its own reference in every mode | The 574 cases where only the second configuration credited a paused trace fell to zero on the matched grid | Real transitions and novel gestures |
| F02 · dependence on rest | Use the same angular limits across rest durations | Matched inputs now agree between modes. The abrupt-variation challenge lost coverage | Sensitivity and pause burden on actual wearers |
| F03 · expired private data | Filter by current time and reload before reveal and on return. Schedule refresh for expiry or local midnight | The original travel example yielded no expired rows. Exact-boundary and open-form checks passed | Device suspension, lock and backup inspection |
| F04 · capture ownership | Require an exclusive in-memory owner token for motion writes and release. Reject deletion during capture | Second start, stale callback, foreign release, timer overlap and deletion tests passed | Hardware interruption, navigation and runtime expiry |
| F05 · empty Health fields | Skip movement rows when steps, exercise and distance are all absent | All missing and sleep-only fixtures gave no movement preview. Zero remained visible | Health reading is disabled in this configuration |
| F06 · restored deletion | Require continuity of Watch log edits and separately block recently removed IDs | Stale copies and newer diverging copies were held after 512 and 513 removals and on a receiver that first saw an empty log | Physical re-pairing, restore and deliberate replacement |
| F07 · lost correction | Compare divergent copies before adopting a different history | A newer unrelated edit on an older copy left the reviewed count at two and the estimate at six. A stale approval was refused | Confirm understanding and behavior on a real pair |

The three criteria that failed in the 2.9 review now pass the reproduced examples. P03, S03 and S04 remain partial in [Audit30.csv](Audit30.csv) pending device checks. No study or distribution approval is implied.

## Motion comparison

The tests build the original detector from the digest-checked 2.9 ZIP and the candidate from this project. These are synthetic development cases. Counts describe groups of trajectories. They cannot be interpreted as population error rates.

| Outcome | 2.9 | 3.0 |
|---|---:|---:|
| Matched cases with any difference between single and combined modes | 576 / 1,872 | 0 / 1,872 |
| Single mode paused while combined credited A | 574 / 1,728 changed | 0 / 1,728 changed |
| Unwanted credits after an immediate switch | 27 / 138 | 9 / 138 |
| Unwanted credits after two extra seconds | 9 / 138 | 9 / 138 |
| Wrong starts with direction metadata | 37 / 138 | 37 / 138 |
| Wrong starts on profiles without direction metadata | 52 / 138 | 52 / 138 |
| Full sets after abrupt variation with no added rest | 250 / 350 | 150 / 350 |
| Full sets after abrupt variation with two extra seconds | 150 / 350 | 150 / 350 |
| Full groups in the broad start grid with direction metadata | 113 / 420 | 113 / 420 |
| Correct A to C to A sequences | 48 / 48 | 48 / 48 |
| Successful gradual changes to 12 degrees | 48 / 48 | 48 / 48 |

**Tradeoff.** In the 350-case positive challenge the two groups at 9 and 12 degrees lost 100 complete sets under the no-added-rest condition. The tests now explicitly check small changes through 6 degrees in both conditions and print every larger-change result. The previous 2.9 assertion through 12 degrees still runs for the 2.9 comparison. The underlying behavior is more conservative. The new grid separately tests 8-degree variations. The angle values are generated Watch-frame directions, unrelated to spinal angles. The wearer should never shorten a rest, change technique or add repetitions for the counter.

Both builds accepted 421 of 705 teaching triplets and correctly replayed the three examples of each in isolation. Both declined 92 of 204 competing pairs and fully credited all 336 replay groups for admitted pairs. The 138 hard switches come from declined combinations, with only one label active and no Stop action. The broader matched test uses 1,872 identical traces in two configurations. Each starts with three A cycles followed by three variants. A second eligible pattern C is 90 degrees away. Its presence should not change A credit on these particular traces. Every new result is recorded in [Comparison.txt](Evidence30/Comparison.txt).

## Design and limitations

- The initial turn and a recent turn are held separately for up to six labels. Every candidate still has to pass ordinary matching. The absolute reference bounds drift at 13 degrees. An abrupt change beyond 8.5 degrees from the recent reference pauses before credit. On a continuing match, the normalized mean uses 75% prior direction and 25% current direction. A trial at 9.5 degrees let 12 of the 138 difficult switches through with extra rest. The chosen 8.5-degree setting retained nine. The thresholds need independent testing.
- The first usable direction is also checked against the trained template when direction metadata exists. Weak or complex arcs can lack a reliable direction and fall back to ordinary matching. Pause and Stop clear transient references. Signal timing and the existing two-match window still apply. An explicit resume begins a new set.
- Starting a recording, including teaching, reserves Auto count. During a pause the same owner retains it. The timer remains separate. Motion examples and estimates never mark a care-plan session complete. Static holds, breathing, technique, curve progression and prescribed completion cannot be established from a wrist match.
- Private data remain separate from summaries and the Watch exercise log. Optional period discomfort stays off by default. The open form observes the earlier of original-zone expiry and local midnight, with periodic checks for clock changes. If the app is suspended, physical file cleanup can wait until reactivation. The screen cover can be lifted by anyone who has the unlocked device. Previous backups, sent text and the ordinary journal remain separate.

## Upgrade and recovery

Install both apps together. The Watch publishes its history using AIS.exerciseLog.v3. The phone still publishes the plan using AIS.exercises.v1. The log adds a per-edit UUID and up to 256 preceding IDs. A new empty installation has no old state to compare. A matching old history can upgrade automatically. A nonmatching, unversioned update cannot silently overwrite phone records. Earlier Watch profiles do not require retraining.

Up to 256 intermediate edit links can establish continuity, including coalesced deliveries. Each touch can generate an edit ID, so an edit is not equivalent to a completed set. More distant histories require review. A separate 512-ID list prevents automatic reuse of recently removed records. With 160 manual entries, 72 reviewed sets and a full chain the tested encoded log was 45,189 bytes. The existing packet cutoff remains below 60,000 bytes.

A held version is transient and excluded from the received log and its exports. **Compare histories** presents the saved and incoming copies. **Keep phone history** closes the page without accepting the proposal. **Replace phone history** requires confirmation against the same local copy and latest pending comparison. This is whole-history replacement. It does not merge edits or recover an old phone correction on the Watch. Check both devices first. A known removed ID blocks adoption until the Watch is corrected. A phone with no prior history, a simultaneous restore of both devices or an explicit replacement cannot guarantee recovery of unseen deletions. No claim of tamper resistance is made.

## Reproduce

From the extracted project directory on a Mac run the following commands. The paper supplement argument is optional. Without it the external reminder comparison is skipped. The paper comparison has no bearing on exercise accuracy.

```bash
shasum -a 256 -c docs/SHA256SUMS.txt
bash Tests/verify.sh /absolute/path/to/extracted-supplement
bash Tests/compare-motion.sh /absolute/path/to/AIS_Lifestyle_2.9_Xcode.zip /tmp/ais30-replays
bash Tests/native.sh
AIS_DESTINATION='platform=iOS Simulator,id=YOUR-UDID' bash Tests/native.sh
python3 Tests/validate.py /absolute/path/to/Your.xcarchive
```

[CLI.txt](Evidence30/CLI.txt) includes eight shared test bodies run on the command line, the controller with stand-in Apple frameworks and extracted view logic with synthetic data. It does not compile the app against iOS or watchOS. [Native.txt](Evidence30/Native.txt) records the SDK prerequisite failure. Follow [Device30.md](Device30.md) for the remaining checks. Previous reports and registers describe earlier builds.
