# Care and privacy in version 2.5

Historical notes. See [2.6 changes](Release26.md) for current sharing controls and testing.

## Data and control

| Interaction | Data retained | Where it can appear |
| --- | --- | --- |
| My space on iPhone | Optional context choices by local day in a protected file in a directory marked for backup exclusion | Private phone screen only. Older entries are pruned on opening or saving, keeping seven calendar days. The period-choice preference itself is stored in standard defaults. |
| Regular journal | Existing self-reported ratings, notes, and brace records | Regular app screens and individually selected visit fields |
| Auto count | Local templates plus set summaries with original and optional user-reviewed counts | Set summaries sync to the paired phone. Visit sharing uses the displayed count and provenance. Raw Auto count samples stay in memory. |
| Quiet controls | Local pause state and daily hours in preferences | The phone may return a quiet flag in response to a Watch request. It sends no reason. |
| Visit summary | A transient text snapshot for a seven-day window | The preview and system share sheet use the same string. The recipient can retain an exported copy. |

An entry on one device does not give the app permission to contact anyone. No parent portal, clinician messaging or background uploads were added. Free text and exercise names are user content. Check for personal details before sharing. My space is separate from the original regular check-in. It does not read the regular journal, infer a cycle or change exercise targets. Disabling the optional period choice asks before deleting its saved values.

A day with no recorded session remains unknown. Automatic sets have separate estimates. A count edit preserves the original value, can be reversed, and never credits a daily session. The Watch is the single editor. Updates use the existing whole-log snapshot and the most recent revision. A 2.4 installation can load the new optional fields only after updating, so upgrade both target apps together.

## Notification behavior

The phone remembers requested daily times, including ones currently muted. On the first change it imports pending reminders from the previous version. Quiet hours exclude scheduled times in the window. The start hour is inclusive and the end hour is exclusive. Equal start and end mean all day. Pause holds until explicitly released. Activity prompts check quiet settings again before posting. The Watch checks its local settings and uses a live phone response before a log check. After a failed confirmation it can retry only while active in the existing review window. Focus, operating-system scheduling, notification permission and connectivity still govern delivery. Already delivered or in-flight notifications cannot reliably be withdrawn. The app does not change system Focus, silence other apps, or turn off intentional recording cues.

## Local verification

The release was checked on macOS with Swift 6.4.4 command-line tools. The iOS and watchOS SDKs were unavailable.

- Parsed both Swift source sets and checked property lists. Tested the new SwiftUI views, summary and scheduling code with macOS interfaces, temporary platform stand-ins and the actual C header. These checks cannot establish native target compatibility.
- Passed all 104 exercise checks inherited from 2.4, plus tests for private context deletion and retention, quiet periods including overnight boundaries, set correction, undo, migration and keeping session goals separate.
- Tested all 8,192 subsets of 13 fields in the visit-text builder using unique synthetic values. No unselected test value appeared. Verified that later changes to input did not modify a snapshot. This checks the builder independently of the native share sheet.
- Replayed the C detector on 100 synthetic cycles across two learned movements, plus rejection and interrupted-signal tests. This does not establish real-world recognition accuracy.
- Reproduced the 4,608 simulated reminder settings. The 2,250 margins compared with the original supplement had maximum absolute difference 5e-16. The paper supplement is not redistributed. To repeat this optional comparison, pass its extracted absolute directory to Tests/run.sh.

## Before using with real data

1. Build both targets in Xcode. Run on a test phone and Watch with synthetic entries. Confirm signing, companion IDs, the motion permission text, the physical-therapy runtime mode and model loading.
2. Launch an older test log. Confirm the original count, edit one set down to a single repetition, retry sync offline and online, and restore the estimate. Verify no session target or reminder credit changes.
3. Test VoiceOver and large text on a small Watch. Check that dashboard details hide after inactivity. A discreet home screen is a visual preference and does not prevent someone with an unlocked device from opening other pages.
4. Test a reminder before, inside and after quiet hours, then across midnight, after a restart, and with the phone disconnected. Verify pausing on the Watch leaves training feedback available. Verify saved phone reminder times return after unpausing.
5. Use unique sample values in the regular journal and My space. Select one sharing category at a time and inspect the preview. Try an empty week, close the preview, update a record during preview, and verify that a previously generated snapshot does not change. Never send test data to a real recipient.
6. Verify removal of the optional period tag without losing other tags and confirm that clearing My space leaves the regular journal untouched. Check the app-switcher display, local device protection and backup exclusion on hardware.
