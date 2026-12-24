# AIS Lifestyle 3.5 · Build 14

An English-language iPhone and Apple Watch research prototype. This package includes the Xcode project, both app targets, the Watch recognition engine, all three original Core ML models, and tests. No signed app or patient records are included.

## Open in Xcode

1. Extract the entire ZIP. Open **AIS Lifestyle.xcodeproj** inside the **AIS Lifestyle** folder. Keep Config, Shared and both app folders beside it. No package installation or manual file merging is required.
2. Use full Xcode 26.3 or newer with the iOS 26 and watchOS 26 SDKs. Select the shared **AIS Lifestyle** scheme. It embeds the Watch companion through the existing target dependency.
3. In **Signing & Capabilities** select your team for both app targets. Original signing identifiers have been preserved for upgrades. If using a different developer account, choose a unique phone bundle ID, append .watchkitapp for the companion, and update WKCompanionAppBundleIdentifier in both Watch build configurations to the exact phone ID. Changing the bundle IDs creates a separate installation.
4. Run on an iPhone paired with an Apple Watch. Install the Watch companion and open both apps. Allow motion access for Auto count. No motion data is needed for manual logging. Simulators cannot validate the detector or paired delivery.
5. Start at **Today → My space** on iPhone and **My space** on Watch. For native testing, select an iPhone simulator and use **Product → Test** (⌘U). See [3.5 readiness and known limits](docs/Release35.md). Use **bash Tests/verify.sh** from the extracted project folder for the command-line checks. **bash Tests/build.sh** requests an unsigned build with full Xcode.

## Scope of this candidate

Use fictional records for engineering tests. Participant testing and distribution remain on hold. The source was upgraded from the verified 3.4 archive. The Mac command-line tests exercise Swift and C with synthetic inputs. Full Xcode builds and testing on a paired iPhone and Watch are pending. Read [the release review](docs/Release35.md) and the [control register](docs/Audit35.csv).

### What changed in 3.5

- **First import.** Update both devices. In **Today → Scoliosis exercises**, open **Review first Watch history**. Check for deleted sessions and corrected counts before choosing **Import reviewed history**. Choose **Later** to leave the records on your Watch. Counting and saving there continue automatically.
- **Routine updates.** After a phone restart, matching saved copies let the same running Watch app send subsequent changes automatically. If the copies differ, open **Compare histories**. Make any correction on the Watch first. Replacing an existing history requires confirmation.
- **Visit summary.** While an update needs review, leave both exercise count options off to share unrelated fields. An exercise preview becomes unavailable if a conflicting update arrives or the log revision changes. Check the updated history and create a fresh preview.
- **Watch counting.** Version 3.5 keeps the 3.4 detector, the two-match minimum, immediate stop and the optional 400 ms final check. No extra exercise is needed for the Watch. You can pause or stop whenever you need to.
- **Verification.** Read the [3.5 release notes](docs/Release35.md), then use the [device checklist](docs/Device35.md) and [42-control register](docs/Audit35.csv) with fictional records.

## Existing care controls

- **My space** on iPhone holds a separate optional private check-in. It covers comfort, fatigue, brace pressure, heat, school, body image and emotional strain. Period discomfort is off by default. If selected, the discomfort tag is saved with its check-in date. There is no cycle prediction or gender inference. The app can offer to pause reminders without saving an answer.
- **Quiet time** supports an indefinite pause and daily hours including overnight periods. The phone manages scheduled and activity reminders and can decline Watch log-check requests. The Watch can also mute its own checks. Recording cues remain available.
- **Discreet home** on Watch and **Discreet Today screen** on iPhone hide dashboard details until revealed. These controls do not authenticate a user or lock other app pages.
- **Review a set** under Watch → Exercises → Auto count → Automatic sets. Confirm, adjust, restore the original estimate or remove the set. The iPhone displays the origin of the count. Confirmed reps do not imply a completed care-plan session.
- **Journal → Visit summary** starts with every category off. Choose what to include, review a fixed preview, then select a recipient in the share sheet. Close the preview to reset the choices. My space entries are always excluded. Exercise names need their own toggle. Regular journal notes can still contain names or other identifying details.

## Auto count on Apple Watch

1. Open **Exercises → Auto count**. Enter a short name for a movement already in your prescribed routine. Use a recognizable label and avoid personal identifiers.
2. Tap **Learn pattern**. Let the Watch settle in the usual starting position. Wait for the tap. The Watch looks for three consistent examples, each returning to the starting position with a brief pause. Only use repetitions already included in your plan. Learning examples are excluded from the log.
3. Teach up to six distinct patterns. Keep the same wrist, crown orientation and fit. If two exercises look the same at the wrist, keep one pattern or use the manual timer.
4. Tap **Start counting** when your routine begins. After settling, the Watch compares full cycles to eligible patterns. If the combined option is unavailable, choose **Count one movement** or use the timer. Two consecutive matches are saved together, then each subsequent match updates the set. The screen shows the total across this recording and the current set. When counting one movement, always stop before switching. If the Watch pauses, resume only when ready. After resuming, two new matches start a set. Choose **Finish set** to allow a brief final check or **Stop now** to stop immediately. Previously accepted sets are already saved.
5. Review **Automatic sets** on the Watch or **Today → Scoliosis exercises → Watch sets** on the iPhone. Tap a set on the Watch to confirm, correct or remove it. Forgetting a learned pattern does not delete previous sets.

Use Auto count only for repeated movements with a visible change in wrist orientation. Still holds, breathing, subtle torso corrections and movements made only by the other arm can be missed. Unrelated wrist motions can match. The app cannot assess posture, technique, curve progression or whether the complete prescribed session was performed. **Estimated reps stay separate from the daily session count and the reminder policy.** Manual entries remain available.

See [recognition and device testing](docs/AutoCount.md) for the detector, privacy choices and limitations. The **Config** folder and the C source and header in the Watch folder must stay with the project.

## Optional manual features

1. On iPhone, open **Today → Scoliosis exercises** or **Journal → Scoliosis exercises**. Copy an existing daily session count from the care plan. The value starts at zero, which leaves tracking without a target. Do not convert a weekly or alternating schedule into a daily prescription.
2. On Watch, open **Exercises**. Use **Start timer → Finish & log**, or **Log session** without a timer. Optionally select brace context and comfort. Tap **Completed** or **Stopped early** to save. Dismissing the sheet leaves a running timer intact. The elapsed time ends when you tap Finish & log. To correct an entry, open it, delete it, and log again if it belongs to today.
3. Review the seven-day chart and entries on iPhone. A dash means no self-report received. A zero means there is a record but no completed session. Bars use the largest received daily count as their scale. The current plan is never applied to previous days. **Journal → Visit summary** can include exercise counts, brace wear, regular journal ratings and Watch sets only when you select that option. Preview before sharing.
4. **Exercises → Silent log check** starts off at each Watch app launch. Phone routine reminders have separate controls.

## Silent status on Watch

Choose an hour and open the Watch app within the two-hour window. Allow ten minutes for recent entries. A check needs the Watch app active and a reachable phone. The result appears inside Exercises only. The last reply can predate a pause or plan edit. The log check sends no alert, notification or haptic. Training cues and phone reminders remain separate. The timer and motion capture defer checks. Changing the start hour after today’s review begins affects the next day.

## Data boundaries

- The phone is the only plan editor. The Watch is the only exercise-log editor. WatchConnectivity carries a versioned log with recent edit IDs and a random identifier for the current Watch app run. The app generates a new identifier on relaunch. Unrelated histories are held for comparison. Motion and sleep CSV transfers remain separate. A sync request is not a receipt. Log edits can be made offline.
- Exercise state is stored in an atomically written, file-protected JSON file on each device. The exercise feature syncs the plan, self-reports and estimated set summaries with the paired device. The timer and recording controls stay on Watch. The phone stores a revision checkpoint when history needs review. During a history write, it also stores a protected receipt containing the edit time, revision ID and review flag. This addition uses no server, HealthKit write, third-party analytics or direct messaging.
- The Watch prunes the log to seven local calendar days on resume with active connectivity or the next log edit. Old copies can remain on a disconnected phone until the next update. The log retains up to 160 manual entries and the latest 72 estimated sets. Clear both logs, forget learned patterns and verify the paired phone updated before transferring a device. Previously shared summaries are independent copies.
- Use one paired device set with automatic date and time. Session days use the Watch calendar at entry. Timestamps on the phone display in its local time zone. There is no multi-watch merge, cross-device clock reconciliation, or migration of historical targets. The timer rejects negative durations and durations above 24 hours.
- Auto count requires Core Motion. Manual logging remains independent of motion permission. The original optional Apple Health configuration remains unchanged. This project does not enable the optional HealthKit capability or its read permission text. The existing activity and sleep models are experimental. Do not infer brace wear, trunk alignment or exercise performance from wrist labels.

## Code and verification

| File or folder | Purpose |
| --- | --- |
| Shared/ExerciseCore.swift | Manual and estimated records, daily counts, plan revisions, tree decoding and silent review state machine |
| Shared/ExerciseStore.swift | Protected storage, sync, live confirmation and silent status |
| AIS Lifestyle/ExercisePhoneView.swift | Goal editor, paired log and seven-day chart |
| AIS Lifestyle Watch App/ExerciseWatchView.swift | Timer, session outcome, comfort, brace context and status controls |
| AIS Lifestyle Watch App/MotionCoach.swift and MotionCoachView.swift | Device motion, local learning, live counts and saving |
| AIS Lifestyle Watch App/AISCounter.c and AISCounter.h | Streaming segmentation and personalized pattern matching |
| Both ContentView.swift files | Existing navigation, delegates, lifecycle and optional visit summary integration |
| Research/PolicyAudit.swift | Separate reproduction of the known-channel simulation, excluded from both apps |
| Tests | Swift checks, optional supplement comparison and unsigned Xcode build command |
| Tests/ReleaseTests.swift | Ten shared checks for the CLI and AISCoreTests |
| Tests/Regression | Calibration, competing labels, simulated phone and Watch, storage, controller and sharing fixtures |
| Tests/Review | First import, live updates, recovery, stop controls, motion and private-entry checks |
| docs/Evidence35 | Mac CLI results and comparison with the 3.4 detector |
| docs/Release35.md | Validation guide and remaining hardware checks |
| docs/Audit35.csv | Readiness register and pending checks |
| docs/Care25.md | Historical 2.5 privacy design |
| docs/Verification.md | Historical 2.3 reminder audit |
| ml and docs | Original starter research scripts and legacy validation notes |

The full Xcode archive supplied both app targets, icons and three original Core ML models. The starter's two ContentView files matched the original project. The old setup and starter notes in docs describe version 2.2 only. Use this README for the current build. The .gitignore excludes other model files. Keep the three bundled models with the project when moving between machines. No publication or model redistribution rights are assumed.
