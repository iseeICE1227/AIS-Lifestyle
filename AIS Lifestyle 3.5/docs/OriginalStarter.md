> Historical 2.2 snapshot. For the latest version use the [current setup](../README.md).

# AIS Lifestyle

**Smartwatch-based lifestyle monitoring for adolescents with idiopathic scoliosis (AIS).**

AIS Lifestyle is a research prototype for exploring whether data from an everyday wearable can help adolescents with AIS understand their daily activity and sleep routines alongside self-reported brace use. It consists of a native watchOS companion app and an iOS app.

> Research prototype (V2.2). Not a medical device, diagnostic tool, or treatment recommendation system. The activity model has shown substantial cross-device errors in preliminary Apple Watch tests; it should not be relied upon for clinical or individual decisions. The sleep estimates and overnight coverage have not yet been independently validated on the deployed wearable.

## What the prototype does

- Records wrist acceleration on a physical Apple Watch during user-configured periods.
- Estimates activities in five-second windows: sitting, standing, walking, jogging, stairs, or other.
- Provides optional sleep/wake estimates in the scheduled overnight period.
- Records brace-on/brace-off changes by user input; brace wear is **not** inferred from the sensors.
- Transfers analyzed results to a paired iPhone and summarizes analyzed time, activity trends, brace context, and comfort check-ins.
- Offers optional routine reminders and research reference-test exports.

Not-analyzed time is different from zero activity. Background processing and connectivity are system-managed; results are delayed, and coverage may be incomplete. Wrist movement does not establish trunk posture, brace adherence, or sleep quality.

## Repository structure

| Path | Content |
| --- | --- |
| `app/ios/` | iPhone SwiftUI source |
| `app/watchos/` | Apple Watch SwiftUI source and app entry |
| `app/AppIcon.png` | App icon asset |
| `ml/train background activity.py` | WISDM accelerometer-only baseline training, grouped cross-validation and Core ML conversion |
| `ml/evaluate activity tests.py` | Offline evaluation of labelled watch exports |
| `ml/prepare reference features.py` | Local preparation of feature CSVs for offline replay |
| `ml/diagnose model.py` | Original-model replay and axis-polarity diagnostic |
| `ml/train adapted.py` | Exploratory orientation-augmentation and magnitude-only alternatives; not deployed |
| `docs/` | Data sources, setup, test protocol, and limitations |

**Snapshot status:** This is a source-and-research-script starter, rather than a complete buildable Xcode project. The original Xcode project, two other model training pipelines (manual six-axis activity and sleep), and trained model artifacts are not included in this snapshot. They must be provided separately before end-to-end reproduction can be claimed. The activity models in the watch app still use the original weights; exploratory candidates have not replaced them.

## Activity model

The passive model uses WISDM smartwatch accelerometer streams, converts acceleration to g, and resamples valid intervals at 20 Hz. Each five-second window contains 100 samples. Six descriptive features (mean, standard deviation, minimum, maximum, RMS and range) are computed for x, y, z and acceleration magnitude, producing 24 features for a random forest. The six output labels combine the remaining WISDM activities into the "Other" class. Evaluation groups all windows from an individual in the same fold to avoid person-level leakage.

The baseline training script exports an `ActivityClassifierAccel.mlmodel` model and checks agreement between Python and Core ML predictions. Source-domain cross-validation does not establish accuracy on Apple Watch. The diagnostic and candidate scripts are intended to investigate domain shift, not to imply improvement. Use separate, newly recorded labelled sessions for final validation.

## Getting started

- [App setup](APP_SETUP.md)
- [Training and evaluation](REPRODUCIBILITY.md)
- [Data sources and attribution](<DATA SOURCES.md>)
- [Reference test protocol and study limitations](VALIDATION.md)

## Privacy and sharing

This repository intentionally contains no personal motion recordings, brace diaries, sleep logs, labelled reference CSVs, device identifiers, provisioning credentials, or third-party raw datasets. Do not commit these files. Reference-feature exports remain personal data even if direct identifiers have been removed.

Code publication and licensing are pending project-owner and collaborator review. A private repository can be shared with collaborators; a public release should contain reviewed, appropriately licensed materials only.
