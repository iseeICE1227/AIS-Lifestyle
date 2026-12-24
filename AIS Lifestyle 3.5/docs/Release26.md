# AIS Lifestyle 2.6 (5) · Verification guide

**Status**  Engineering candidate. Use synthetic entries on test devices first. Native installation, sensor behavior, privacy surfaces and human performance remain open.

## Open and test

Open the included project in full Xcode with the iOS 26 and watchOS 26 SDKs. The shared AIS Lifestyle scheme builds the phone and embeds its Watch companion. For an upgrade, preserve the original application identifiers and team. Use the same app version on both devices. If you choose another signing identity, follow README.md.

1. Select an available iPhone simulator and run Product → Test. AISCoreTests is an unhosted iOS logic bundle. The test sources include the production exercise and care types and the private file store. The test target has no application entry point and is excluded from archiving.
2. On a Mac with Swift 6.4 or newer, Python 3 and the command-line tools, run the following from the extracted project folder.

    bash Tests/run.sh

3. For unsigned Debug and Release builds plus XCTest, find an installed simulator with xcrun simctl list devices available. Replace the placeholder below with its identifier.

    AIS_DESTINATION='platform=iOS Simulator,id=YOUR-UDID' bash Tests/native.sh

4. After making a signed local archive with Product → Archive, verify the packaged manifests, companion, compiled models, version and motion configuration.

    python3 Tests/validate.py "/path/to/AIS Lifestyle.xcarchive"

This last check inspects the archive. It cannot validate signatures, permission dialogs, review eligibility or network behavior. Inspect the privacy report in Xcode before distribution.

## Scope of available evidence

- The Swift suite checks 104 exercise cases, all 8,192 subsets of the 13 visit categories, quiet periods, corrections, retention, migration and six new regression groups. The name switch is subordinate to Watch counts and is tested separately. The CLI and XCTest invoke the same six new test bodies. The CLI also runs the larger independent suites.
- The C replay uses two generated trajectories with 50 repetitions each, adverse examples and explicit breaks between tentative matches and partial movements. The pause check exercises the C state reset. Verify the sensor service itself on hardware.
- The reminder simulation has 4,608 settings. The optional comparison uses 2,250 signed margins from the separate reference supplement. Pass the extracted supplement directory to bash Tests/run.sh to repeat that comparison. The supplement is not included.
- The 2.6 development checks ran on macOS with Swift 6.4.4 command-line tools. No iOS or watchOS SDK build, XCTest run, signed archive or hardware assessment was available here. Limited checks using desktop stand-ins do not establish native compatibility.
- The previous audit strategy applies with the changes below. Audit26.csv is a blank execution register for a new build. Carry over no prior approvals. Retain only redacted evidence references. If a high-priority privacy, safety or data-integrity test fails, stop the affected path and retest after correction.

## Device checks for this version

| Control | Action | Expected observation |
| --- | --- | --- |
| M01, M04 | Start Auto count with test patterns, pause after one candidate and resume. Repeat while moving. | Auto count stops its stream. Old callbacks cannot complete a set. After a fresh settling interval two matches credit two. The saved total survives. Learning has a Stop button only. |
| M05 | Leave paused for two minutes, lower wrist, interrupt, cross midnight or change wrist setting. | The pause ends the session after two minutes. The overall 30-minute cap still applies. Previously accepted sets remain. Check timing and any missed sensor time independently. |
| P02, P03 | Save two private days. Cancel and confirm a one-day deletion. Simulate an unreadable file or failed save and retry. | The other day and regular journal remain. Failure gives no success signal. Edits stay disabled until the store reloads. Verify complete protection and backup exclusion on a physical phone. |
| P04, P05 | Give a pattern a distinctive name. Select counts, toggle names, deselect counts, reopen preview. Paste multiline journal notes. | Names appear only with permission and reset with deselection or dismissal. Compare the exact text in a controlled local destination. Notes and other free text can still identify someone. |
| P06 | Background a visit preview, switch apps, test VoiceOver and lower the Watch with Discreet home enabled. | Inspect the app switcher and all visible sheets. Overlays cannot protect an unlocked device, another app’s copies or every system surface. |
| R03, S03 | Send an older, duplicate or equal-revision conflicting update. Delay a live reply to at least ten seconds. | Never replace local state on a conflict. Check the warning and submit a newer edit from the source device. The Watch ignores expired confirmations. |
| R05 | Change quiet settings on the phone while a live reply is in flight and near a quiet-time boundary. | The Watch rechecks its own setting. A phone change after its reply may still race with delivery. Record any unwanted tap and hold rollout pending review. |

## Data boundaries

Private check-ins remain separate from the regular journal. Opening or saving prunes the private file to seven local calendar days. The preference to offer period discomfort remains in standard defaults. Deleting entries does not clear that preference. Visit previews are fixed snapshots. Previously shared copies are independent of later edits. Legacy research recording and passive monitoring have separate controls, storage and retention. Pausing Auto count does not switch off those services.

Both source manifests declare the app-only defaults reason CA92.1. The Watch simulator recording path uses elapsed simulation time. The file listing no longer requests unused creation dates. Revisit declarations when adding SDKs, transfers or data uses. Review [Apple privacy manifests](https://developer.apple.com/documentation/bundleresources/privacy-manifest-files), [required-reason APIs](https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api) and [extended runtime sessions](https://developer.apple.com/documentation/watchkit/using-extended-runtime-sessions).

## Research boundary

Auto count learns user-named wrist patterns during intentional capture. Do not infer spinal alignment, adherence or clinical benefit. The simulation concerns reminder decisions. It supplies no exercise recognition accuracy. Keep training and evaluation sessions separate, retain missed singletons, and compare original counts with independent observations before any corrections. Follow the study authorization and consent process before enrollment.
