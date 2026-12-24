# AIS Lifestyle 3.5 · Build 14

24 December 2026 • iPhone and Apple Watch • Internal engineering candidate

Use fictional records on a dedicated test pair. This is unsigned Xcode source. Both targets retain their 26.0 deployment settings and existing identifiers. The Watch counter and all three Core ML files are unchanged. Install both apps together and retain the older build separately until the upgrade is verified.

## First import and automatic updates

A new phone has no reliable way to tell whether a Watch backup predates an unsaved deletion. Version 3.5 holds the first nonempty history for review. The phone stores revision metadata and keeps the proposal in memory. It does not count the proposed records. The Watch continues saving estimates locally.

| What you see | What to do | Effect |
|---|---|---|
| Review first Watch history | Compare sessions, movement names and corrected counts with your Watch. Import only the copy you recognize. | The exact reviewed revision becomes the phone history. |
| Later | Leave the comparison. | The phone keeps its saved history. You can review again without repeating any exercise. |
| Compare histories | Check additions, removals and corrections. Correct the Watch first if needed. | Existing phone records change only after confirmation for that proposal. A newer proposal invalidates the old action. |
| Watch update pending | Review the copy or deselect both count categories in Visit summary. | Other chosen fields can still be shared. An outdated count preview must be rebuilt. |

After a phone restart, an exact match between a freshly requested Watch revision and the saved phone history allows automatic updates from that same Watch app run. The app creates a random identifier in memory for each Watch store instance. It travels in the paired application context alongside the log. It carries no name, symptom or movement data. It is a continuity hint, not proof of identity. No persistent user identifier was added.

A changed first reply, interrupted write, unrelated revision or known removal still invokes the existing recovery checks. A valid removal-only descendant may apply without approval. If an older app sends no run identifier, the phone requires review for the first changed records after a restart. After explicit review, compatible live changes can resume. A restored Watch may still contain an old record that a person could approve. The phone cannot reconstruct a deletion for which neither write succeeded.

The saved history keeps up to 256 ancestor revisions and 512 removed identifiers. The Watch retains the newest 72 estimated sets and up to 160 manual entries over its rolling week. While a comparison waits, the Watch may advance beyond an earlier proposal. Check the latest version before approval.

## Evidence against the 3.4 audit

| Check | Result on the command line |
|---|---|
| First-sync recovery | 0 obsolete writes in [288 cases](Evidence35/first.csv), down from 12. All 12 previous failures required review. All cases reached a later correction after any needed approval. |
| Same recovery matrix with the new run identifier | 0 obsolete writes in [288 replays](Evidence35/tagged.csv). This repeats the same conditions. |
| Earlier recovery suites | 0 silent returns in 14 restored-copy cases and [48 storage cases](Evidence35/dual.csv). |
| Routine changes | Without a run identifier, five of six changes after phone restart required review. With a verified matching run, all six synced automatically through each of the two delivery paths. |
| Uncertain delivery | [72 publisher scenarios](Evidence35/live.csv) included 50 held additions or edits, 10 permitted removals and 12 automatic updates after an exact match. All reached the expected final state. |
| Private choices | [48 calendar cases](Evidence35/privacy.csv) preserved unrelated choices and rejected stale saves. The 256 subset and 256 multi-day period-erasure cases also passed. Hardware backup and protection checks remain open. |
| Visit summary | Shared tests cover all 13 field types, unresolved history, changed revisions and an unchanged preview. Actual rendering and system share-sheet behavior remain unverified. |
| Motion | [30,312 paired sequences](Evidence35/vary.csv) produced identical results in both builds, with 22,599 fully credited follow-up pairs. The separate ending tests retained 17 of 22 full totals for Finish set and 8 of 22 for Stop now. |

The first-sync grid combines four phone states, three record changes, four storage conditions, two restart conditions and three Watch replies. The harness uses temporary directories to obstruct writes. In tests that start with a previously saved history, the setup now approves the seed copy before injecting faults. Fresh and plan-only cases receive no setup approval. The test inspects the phone file before allowing any correction. The later corrected copy may still require a review. Test counts do not measure field failure rates.

Counting is limited to learned, repeated movements that are distinguishable at the wrist. Similar activities can still count. The difficult single-pattern fixture retained 37 incorrect starts and 9 unwanted switches in 138 trials. No new wearer accuracy, clinical benefit or posture claim follows from the replays.

## Verify this copy

In the unzipped project directory run the following commands before opening Xcode. The full comparison needs the original 3.4 ZIP. If that file has a different name, use its actual path. The script checks its digest.

```sh
shasum -a 256 -c docs/SHA256SUMS.txt
bash Tests/verify.sh
results="$(mktemp -d)"
bash Tests/Review/check.sh "$results"
bash Tests/compare-motion.sh "/absolute/path/AIS_Lifestyle_3.4_Xcode.zip" "$results"
```

The [CLI log](Evidence35/CLI.txt) includes the additional reminder-policy comparison using the paper supplement directory as the optional argument to Tests/verify.sh. The 4,608 settings and 2,250 margins concern that policy only. The [motion log](Evidence35/Comparison.txt) compares the previous ZIP with SHA-256 `ceb9c29daa59fcd7c5b495ce4dfa4555de4088ba756d5d0f4aca95c4f920e9e3`. See the [review log](Evidence35/Review.txt) for the delivery cases.

## Xcode and device decision

The [native check](Evidence35/Native.txt) stopped at SDK preflight with exit 2 because full Xcode was unavailable. Open **AIS Lifestyle.xcodeproj**, select the shared **AIS Lifestyle** scheme and set signing for both apps. Run the following on a Mac with full Xcode, replacing the simulator ID with an available destination.

```sh
xcodebuild -project "AIS Lifestyle.xcodeproj" -scheme "AIS Lifestyle" -showdestinations
AIS_DESTINATION="platform=iOS Simulator,id=YOUR-UDID" bash Tests/native.sh
```

The script requests Debug and Release builds and 13 shared XCTest cases. Set AIS_ARCHIVE to inspect an existing signed archive. Use the [device checklist](Device35.md) and [control register](Audit35.csv) to capture signed results. First import, paired delivery, accessibility, alert and summary privacy, battery use and wrist-down sampling require physical tests. Keep participant testing, external TestFlight and public release on hold until native and device verification, independent wearer evaluation and authorization for the intended use.

## File names

All package member names use spaces in place of underscores. The renamed Swift app files stay in their original synchronized Xcode groups. Both asset catalogs and the renamed test and research scripts use the updated paths. Existing identifiers, wire keys and model names were preserved. Previous release documents and results are historical.
