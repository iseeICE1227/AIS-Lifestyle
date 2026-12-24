# AIS Lifestyle 3.1 · Build 10

**For internal engineering with fictional records only.** The project retains both app targets, their bundle identifiers, the shared scheme, three Core ML files and deployment targets of iOS 26.0 and watchOS 26.0. This is unsigned source. Verify the app on a paired iPhone and Apple Watch before any further release decision.

## What changed since the 3.0 audit

### A02 · Protect a pending deletion

When a newer Watch history requires a decision, the iPhone now records a small checkpoint in its protected exercise store before presenting the comparison. Only its revision time and change ID persist. Proposed exercise records stay in memory. The checkpoint prevents older snapshots from taking precedence over a pending revision, including after relaunch. Equal-time proposals with different identities block replacement until the Watch supplies a newer revision. A new proposal requires a fresh confirmation. The phone hides stale comparison details and reports how many estimated sets would disappear.

| Simulated delivery | 3.0 | 3.1 |
| --- | --- | --- |
| Deletion after 256 edits, then delayed first edit | No set on disk | No set on disk |
| Deletion after 257 edits, then delayed first edit | One stale set, warning cleared | No set on disk, review retained after restart and redelivery |
| Restored branch, deletion before earlier correction | Older count offered for approval | Deletion remains the proposal |
| Two equal-time proposals | No new baseline claim | Neither approved, newer review required |

The receiver retains the existing 512 removed-ID limit and the Watch retains a chain of 256 earlier edits. The guard relies on monotonically increasing revision times from one Watch. A restored clock, a disconnected device, a storage failure or a replacement Watch still requires investigation. Phone history can stay stale while disconnected. If an update is held, reopen the Watch app and use **Retry sync**. Compare the newest visible records before confirming. Keeping the phone copy leaves the issue open. Never use real records to test a downgrade.

### A03 · Remove a private choice without extending retention

Saving a subset of an existing check-in preserves its original expiry, even after changing time zones. An unchanged selection also keeps the same deadline. New choices still require verified backup exclusion. In the simulated UTC+9 to UTC−8 case, removing only period discomfort while keeping tiredness succeeded during a backup warning. The tag was absent after disk reload. The dedicated erase option passed independently. At the original deadline, no entry remained visible.

Period discomfort stays off by default. Users can skip all questions or pause reminders without saving an answer. Private check-ins remain separate from Watch logs and visit summaries. Regular journal text, earlier backups and already shared summaries are separate. Verify actual protection, backup exclusion, screen covers and assistive technology on hardware.

### A01 · Count demonstrated variations within a set

New profiles with stable rotation axes save three small descriptors on Watch. Each describes the direction of rotation, duration and peak excursion of a teaching example. The original template, competing-label checks, signal filters, two-match requirement and stop controls remain in place. The detector does not change its learned profile as it counts.

The ordinary rule checks recent and initial direction at 8.5° and 13°. When that rule would hold a movement, a narrow exception requires the first, previous and current direction checks for that label to match taught examples. A descriptor match requires direction within 0.75°, duration within 8% and peak excursion within 8%. These are experimental Watch-frame parameters. They do not represent a spinal angle. The exception does not expand the recent range. Patterns without reliable rotation metadata use ordinary matching. Existing profiles remain readable and receive no invented teaching examples.

**Upgrade effect.** Earlier patterns retain their old counting behavior. To use the new descriptors with a previously learned movement, a tester can forget that pattern and learn it again during a normal routine. Forgetting a pattern removes the local template and descriptors. Saved sets remain separate. Never add repetitions, shorten rest or change technique to satisfy the detector.

## Measured performance and limits

The comparison compiles the 3.0 detector from the digest-checked archive and the 3.1 source against the same generator. Both accepted 421 of 705 synthetic triplets. Each accepted triplet has six orderings, each played twice in one sequence. The trial stops at the first automatic hold. Each cycle includes 0.68 seconds of rest. The two columns below add either zero or two seconds. Each cell counts complete six-credit sequences out of 2,526.

| Profile and replay | No added rest | Two extra seconds |
| --- | ---: | ---: |
| 3.0 baseline | 1,146 | 1,146 |
| 3.1 reading a 3.0 profile | 1,146 | 1,146 |
| 3.1 newly taught, exact examples | 2,526 | 2,526 |
| New, alternating ±0.5° | 2,526 | 2,526 |
| New, alternating ±1° | 1,146 | 1,146 |
| New, alternating ±3° | 686 | 686 |

These are correlated development cases. A successful replay does not establish accuracy on people. The decline at ±1° is substantial. At two extra seconds a wider 2° candidate increased unwanted switch credits from 9 to 10 of 138, so it was excluded. Both released source candidates had 37 wrong starts and 9 unwanted switch credits in 138 hard trials with direction data. Legacy profiles without those data had 52 wrong starts. No mistaken starts or switch credits occurred in the 168 admitted trials. Both detectors declined 92 of 204 competing pairs and completed all 336 admitted replay groups. The two modes agreed on all 1,872 paired inputs. Abrupt changes with one-direction training still completed only 150 of 350 groups per rest condition.

The counter estimates repeated wrist movement during a user-started session. It cannot verify an exercise prescription, silent holds, breathing, torso correction, technique or clinical effect. A single movement may never be logged. The reminder-policy comparison reproduced 4,608 settings and 2,250 signed margins. It evaluates a separate research question.

## Reproduce from the extracted project root

```bash
shasum -a 256 -c docs/SHA256SUMS.txt
bash Tests/verify.sh
bash Tests/compare-motion.sh /absolute/path/AIS_Lifestyle_3.0_Xcode.zip /tmp/ais31-comparison
```

The first two commands require only this package and a Mac with the command-line toolchain and Python 3. Pass the original supplement directory to Tests/verify.sh for the optional 2,250-margin comparison. The last command needs the original 3.0 ZIP with SHA-256 90143c6f19e2afcef330dcb746943a2e3d0497ddef6a10d669fce2c7fe6169ee. The C motion suite includes AddressSanitizer and UndefinedBehaviorSanitizer. The controller and delivery tests use the app logic with simulated Apple services. ReleaseTests.swift contains ten shared checks, including travel reduction and delayed delivery.

See the [command-line run](Evidence31/CLI.txt), [motion comparison](Evidence31/Comparison.txt), [native preflight](Evidence31/Native.txt), [42 controls](Audit31.csv) and [paired-device checklist](Device31.md). Each mixed CSV records the teaching grid, offset, size, duration, warning, extra rest, order, first hold, credited count and rejections. Order IDs 0–5 represent ABC, ACB, BAC, BCA, CAB and CBA. Zero in the hold column means no hold.

## Native verification

The available Mac had Command Line Tools only. Native preflight exited 2 before compilation. With full Xcode selected, use the shared scheme and choose an available iPhone simulator. Run the following commands with the actual simulator ID and signed archive path.

```bash
xcodebuild -project 'AIS Lifestyle.xcodeproj' -scheme 'AIS Lifestyle' -showdestinations
AIS_DESTINATION='platform=iOS Simulator,id=YOUR-UDID' bash Tests/native.sh
python3 Tests/validate.py /absolute/path/to/your.xcarchive
```

Check the signed archive and both privacy reports, then verify a clean installation and a 3.0 upgrade on dedicated paired devices. Native builds, simulator XCTest, physical Watch operation, human evaluation and distribution approval are still open.

### Exploratory tolerance check

[ExploratorySwitch.txt](Evidence31/ExploratorySwitch.txt) records the separate widened-rule development trial. For a local reproduction, use the following from the project root. This is an intentionally rejected alternative. The widened detector fails the assertion at two extra seconds before reaching the final immediate-switch condition. The failure in this log is expected. The packaged detector passed the stricter nine-trial ceiling at both intervals. This separate diagnostic is excluded from the normal test run and leaves the app source unchanged.

```bash
workdir=$(mktemp -d)
watch="AIS Lifestyle Watch App"
sed '/^int main(void)/,$d' Tests/CounterTests.c > "$workdir/Generator.h"
sed 's/<=0.75\*3.141/<=2.0*3.141/' "$watch/AISCounter.c" > "$workdir/Wider.c"
cc -DBUILD31 -DCHECK_CANDIDATE -DWITH_TURN -std=c11 -O2 -I"$watch" -I"$workdir" Tests/Regression/Switch.c "$workdir/Wider.c" -lm -o "$workdir/wider"
"$workdir/wider"
```
