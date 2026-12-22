# Validation protocol and limitations

## Daytime reference tests

1. On a physical paired Watch, enable Monitor in configured daytime hours.
2. In Help & status → Activity test, choose the actual activity (Sitting, Standing or Walking).
3. Perform it naturally for one to three minutes; finish the test separately for each activity. First and last five seconds are excluded by the app to reduce interaction effects.
4. Reopen the Watch app as needed, allow delayed processing and sync. In the iOS app, Settings → Activity tests, export labelled CSVs to private storage.
5. Evaluate coverage and matching predictions separately. The denominator for classification is valid analyzed windows; missing intervals must not be called correct or assigned an activity.
6. Repeat conditions across independent sessions and ideally independent people; divide training and test by entire sessions/participants rather than individual adjacent windows.

Try different naturally occurring sitting, standing and walking scenarios without changing a person's usual treatment or activity recommendations. Reference labels are self-reported, not clinical posture measurements.

## Overnight test

If opted in to Night, check that the planned wake/bedtime hours are correct, the recording request covers the intended time, and brace status is recorded manually. Keep the watch worn and charged sufficiently. Reopen at waking and compare planned versus analyzed time. A single night does not establish sleep-classification accuracy. A validated reference (for example, appropriately collected comparison data) would be needed for formal validation.

## Limitations

- Public-dataset scores do not establish transfer to another watch, population or use context.
- Preliminary physical Apple Watch activity testing revealed major misclassification; changing axis polarity improved some exploratory sitting predictions but did not solve all classes.
- Orientation augmentation and magnitude-only candidates were trained offline; neither is a released app model.
- Five-second wrist accelerometer summaries can confuse sitting, standing and non-target activities.
- The prototype cannot independently identify brace wear, verify watch wear, diagnose scoliosis, or establish the clinical benefit of reminders.
- Background processing and synchronization may be delayed. The schedule is not an inference of awake state.
- No claims of clinical validation or improvement in adherence or quality of life are made.
