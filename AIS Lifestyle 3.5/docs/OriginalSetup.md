> Historical 2.2 snapshot. For the latest version use the [current setup](../README.md).

# App setup

## Requirements and status

The V2.2 native app source uses SwiftUI, Core Motion, Core ML, Watch Connectivity, Swift Charts, User Notifications and optional HealthKit integration. The original physical-device setup used an iPhone and a paired Apple Watch with iOS/watchOS 26-era Xcode tooling.

This repository does not contain the original .xcodeproj, team signing settings, provisioning credentials or pretrained models. The source files are not a standalone Xcode build.

## Existing project

1. Back up the existing iOS/watchOS companion Xcode project.
2. Replace the **iOS** target's ContentView.swift with app/ios/ContentView.swift.
3. Replace the **Watch App** target's ContentView.swift with app/watchos/ContentView.swift.
4. Replace the Watch target's existing @main entry (or merge its WindowGroup background-task modifier) with app/watchos/AISLifestyleWatchApp.swift. Do not create a second @main and do not place it in the iPhone target.
5. Preserve the existing bundle identifiers, signing, capabilities and deployment targets for the user's own project; never publish personal signing credentials. In a fresh companion project, configure the appropriate developer team and paired devices.
6. Add the required original Core ML artifacts with appropriate target membership:

| Model | Target | Function |
| --- | --- | --- |
| ActivityClassifierAccel.mlmodel | Watch | Passive accelerometer model |
| ActivityClassifier.mlmodel | Watch | Manual research recording model |
| SleepClassifier.mlmodel | Watch and iPhone | Optional sleep/wake estimate |

The first can be created by the included baseline trainer. The other pipelines and artifacts are not included in this draft.

7. Configure motion privacy permission on the Watch target, optional HealthKit capability and read usage description on the iOS target if using its HealthKit feature, and any necessary capabilities for app refresh. The app's own @main modifier handles its background refresh identifier. Review actual target configuration in Xcode.
8. Set app/AppIcon.png as the desired app icon asset if wanted.
9. Use Xcode to build and run each target on the paired physical devices. Motion permission and background App Refresh must be available for passive recording. Simulators cannot validate accelerometer collection or representative prediction accuracy.

## Known limitations

The original compile-failure expression in AutoReferenceTest.expected has been replaced with the explicit Double/Int computation that was applied successfully on the user's Mac. This source snapshot has not been compiled again in this packaging environment. It does not incorporate the separate candidate model experiments. Background scheduling, overnight collection, real-device signal quality and prediction performance need physical-device validation.
