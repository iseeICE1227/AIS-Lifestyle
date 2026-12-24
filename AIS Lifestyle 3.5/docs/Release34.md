# AIS Lifestyle 3.4 · Build 13

24 December 2026 • Unsigned iPhone and Apple Watch source project

**Internal engineering only.** Use fictional records. Full Xcode, signing, installation, a real device pair and independent wearer evaluation remain outstanding. The two app targets retain their identifiers and 26.0 deployment targets. The three original Core ML files are unchanged. The revised repetition logic is in the Watch C counter. Earlier release files are historical.

## Recovery after both writes fail

On 3.3, four of 48 simulated delivery sequences silently reintroduced a removed set. Both the phone history and the recovery receipt had failed to save. After restart an older Watch copy could answer a fresh request. That response established contact but could not prove whether a newer correction had been lost.

In 3.4 a phone reopening an existing versioned exercise history holds the first addition or changed row for comparison. The full row is compared, including changes under an existing ID. Duplicates and metadata-only replies leave the guard active. Valid removals can propagate. A stored recovery marker, known removed IDs and revision ordering still apply. Selecting **Keep phone history** leaves the proposal unresolved. **Replace phone history** requires a second confirmation and the same current comparison. Normal live updates resume after an approved copy is saved. The Watch continues estimating and saving locally throughout.

This deliberate tradeoff can prompt review even after an ordinary relaunch. The phone cannot reconstruct a deletion that left no durable evidence. A user can still accept an older copy. A fresh install without a previous exercise history has no baseline for this check. The app retains at most 256 ancestor revisions and 512 removed IDs. Reinstall, re-pair and prolonged offline use require separate tests.

| Simulated recovery group | Cases | Silent returns in 3.3 | Silent returns in 3.4 | Corrected in 3.4 |
|---|---:|---:|---:|---:|
| Normal storage | 12 | 0 | 0 | 12 |
| Main file blocked | 12 | 0 | 0 | 12 |
| Receipt blocked | 12 | 0 | 0 | 12 |
| Both blocked | 12 | 4 | 0 | 12 |

[Detailed results](Evidence34/dual.csv) cover two revision gaps, resume or restart and three Watch replies. Correction includes approval where required. The original 14 recovery cases also passed. Directory obstructions affect temporary test files. No field failure probability can be inferred.

## Motion after a steady run

The Watch uses three taught examples. After three similar turns, a sudden shift previously needed a direction within 0.75° of a taught example to qualify for the exception. A wider match up to 2° may now qualify when the measured excursion is within 4% of the example. Each distant alternative must have at least 10% excursion error and trail by at least six percentage points. The ordinary score, duration, runner-up margin, return and two-match checks still apply. The stored templates never adapt to a new movement during counting.

| Synthetic test | 3.3 | 3.4 |
|---|---:|---:|
| Both follow-up movements credited, exact replay across three run lengths | 7,578 / 7,578 | 7,578 / 7,578 |
| Shift of ±1.5° after two cycles | 4,570 / 5,052 | 4,570 / 5,052 |
| Shift of ±1.5° after three cycles | 3,409 / 5,052 | 4,084 / 5,052 |
| Shift of ±1.5° after four cycles | 3,413 / 5,052 | 4,091 / 5,052 |
| Nearby continuations with any credit per rest condition | 338 / 2,464 | 338 / 2,464 |
| Mixed variation with all six credited | 2,011 / 2,526 | 2,011 / 2,526 |
| Size challenge with any additional credit | 974 / 6,864 | 1,122 / 6,864 |

The [steady-run grid](Evidence34/steady.csv) used 22,734 paired sequences. The three-cycle result remains below the historical 3.2 result of 4,580 / 5,052. On the [size challenge](Evidence34/size-probe.csv) all 148 new credits occurred within four percentage points of the taught size and within two degrees of its direction. This grid informed threshold selection. A similar unrelated action can still count. The challenging single-pattern tests retained 37 wrong starts and 9 switch credits in 138 trials with direction data. No clinical or real-world accuracy estimate follows from these synthetic replays.

## End controls and privacy

[99 simulated endings](Evidence34/end.csv) used 11 timings from 400 ms before to 680 ms after the generated return. Finish set recorded the expected total in 17 of 22 multi-cycle cases. Stop now did so in 8 of 22. Stop now and cancellation added no later counts. None of the 33 single-movement cases created a set. Misleading saved-count messages fell from nine to zero. These timings do not prescribe a pause or imply that a missed movement should be repeated.

My space stays separate from Watch history and summary exports. Period discomfort remains an optional choice. The 256 subset and 256 multi-day erasure cases passed under simulated backup failure. Device protection, backup behavior, display shielding, accessibility and user comprehension remain open. Confirm these with the [device checklist](Device34.md) before widening use.

## Reproduce the evidence

From the extracted project directory, verify hashes before opening Xcode. The default suite is self-contained. The optional comparison requires the original 3.3 ZIP. Use an empty output directory for each replay.

```sh
shasum -a 256 -c docs/SHA256SUMS.txt
bash Tests/verify.sh
results="$(mktemp -d)"
bash Tests/Review/check.sh "$results"
bash Tests/compare-motion.sh /absolute/path/AIS_Lifestyle_3.3_Xcode.zip "$results"
```

The [CLI log](Evidence34/CLI.txt) includes an optional paper comparison using the supplement directory as the first argument of Tests/verify.sh. The 4,608 reminder settings and 2,250 margins describe reminder policy only. See the [detector comparison](Evidence34/Comparison.txt) and [42-control register](Audit34.csv) for the remaining evidence. The 3.3 baseline ZIP has SHA-256 `c245119f60c650cba35cb09a2784cb104d1912007b922e0d082c1d6bd5190eed`.

[Native preflight](Evidence34/Native.txt) exited 2 on the command-line-only Mac. On a Mac with full Xcode use the shared AIS Lifestyle scheme, set both signing teams and run the following with an available simulator ID.

```sh
xcodebuild -project "AIS Lifestyle.xcodeproj" -scheme "AIS Lifestyle" -showdestinations
AIS_DESTINATION="platform=iOS Simulator,id=YOUR-UDID" bash Tests/native.sh
```

The script requests unsigned Debug and Release builds and the eleven shared XCTest cases. Set AIS_ARCHIVE to inspect an existing signed archive. A simulator cannot verify paired motion or delivery. Keep external TestFlight, participant use and public distribution on hold pending signed hardware results, independent testing on unseen wearers and days, and authorization for the intended use.
