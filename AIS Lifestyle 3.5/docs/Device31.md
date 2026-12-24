# Build 10 • Paired-device verification

Use a dedicated iPhone and Watch with fictional records. Keep real health histories and personal identifiers out of test evidence. Record the archive digest, hardware, OS versions, wrist and crown orientation, app version on each device, tester, observed result and any unresolved issue in a copy of Audit31.csv.

## Start in Xcode

1. Verify the member hashes before opening the project. Choose the shared AIS Lifestyle scheme. Confirm the signing team and companion identifier. Use the same test identifiers as the earlier build for an upgrade rehearsal.
2. Run Tests/native.sh using the instructions in Release31.md. Confirm both Release and Debug builds. Select an iPhone simulator and run the ten AISCoreTests. These tests cover shared logic. Inspect the signed archive with Tests/validate.py, check the privacy reports, check the three compiled models and install both apps.
3. Record a fresh installation and a separate 3.0 upgrade. Update both devices. Confirm no private records in a fresh install. Deny motion access, test manual logging, enable motion, then confirm first launch, Stop and review. Record failures without changing the acceptance criteria.

## Required observations

| Area | Procedure | Expected evidence |
|---|---|---|
| Pending deletion | Repeat the 256 and 257 edit fixtures with a development replay. Restart the phone between the final deletion and the delayed first update. Try duplicates, equal-time branches and stale approval. | No stale set on disk before a retry. A 257-edit gap retains the review checkpoint. Ties require a newer revision. Superseded records disappear from comparison. |
| Mixed examples | Compare an older profile with a newly learned pattern at the same placement. Follow natural variations and rest without adding repetitions. | Record estimated and reference counts, pauses, empty sets, time to resume and correction effort separately. Confirm that forgetting the profile leaves prior estimates intact. |
| Removal after travel | With test storage only, save two tags in UTC+9. Reopen in UTC−8 on the same date. Remove period discomfort with Save for today during a simulated backup warning. | Only the other choice remains after relaunch. Additions stay blocked. Check the original expiry, the global erase action and cancellation. |
| Recovery | Confirm a count, correct it and sync. Disconnect, restore an older test copy on Watch and make a later unrelated edit. | Phone copy remains intact. Compare histories is offered for eligible conflicts. Closing retains the original. A proposal that changes during review cannot be approved from the old screen. |
| Deletion | Remove a set, reconnect, repeat with the receiver missing the first copy and test an older restored history. | No automatic restoration. Known removed IDs remain blocked. Correct on Watch, retry and record the outcome. |
| Transition | Use two already learned, distinct test patterns in sequence. Test one and combined modes. Use natural rest, change direction, pause and return. | No backfill after a hold. Two fresh matches required. Record every missed set, unwanted credit, pause and user correction. |
| Ownership | Attempt another capture, timer, review and deletion while tracking or paused. Stop, delete and reopen. | No concurrent owner, no deleted-set recreation, no write by a delayed callback. Check the separate optional recording features independently. |
| Private expiry | Seed a dated fictional tag in UTC+9. Test in Los Angeles across original expiry within the same local day. Cover and reveal, remain on the screen and relaunch. | No expired entry, selection or suggestion after refresh. Confirm protected storage, backup exclusion and deletion on device. |
| Privacy | Skip period discomfort, opt in, cancel removal, then erase it. Compare journal, Watch and a preview with every field enabled. Check screen covers, notifications and VoiceOver. | No private tags in exercise sync or summary. Preserve unrelated tags. Verify exercise name opt-in and compare a received fictional share with its preview. |
| Reliability | Test wrist-down recording, signal loss, app exit, unavailable storage, offline edits, quiet hours, notification opt-out and midnight. | Record battery, interruptions and missing data. Verify honest feedback, manual fallback and recovery on reconnect. |

## Release decision

Keep internal engineering, participant evaluation and public distribution as separate decisions. Before recruitment obtain independent review, consent, withdrawal and age safeguards. Use private, optional scenarios including refusal and deletion for women and girls within scope. Confirm that people can stop and rest without pressure to change technique or add exercise. Freeze the protocol and evaluate unseen wearers and days with independent reference labels. Preserve the original estimates before review. Record false sets per unrelated hour, count error, missed singletons, time without samples, pauses and correction effort by wearer, mode and calibration version. A reviewer must decide whether the remaining limitations are acceptable for the proposed use.
