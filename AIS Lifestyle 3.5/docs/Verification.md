> These results describe the original 2.3 manual log and policy audit. See [Auto count](AutoCount.md) for 2.4 testing and limitations.

# Implementation and verification

## Mapping to the paper

The source is *The Value of a Delayed Record Update under Uncertain Permission to Contact*, supplied CHIL 2027 manuscript, sections 3–5 and Table 2. The supplement's agent.py and coupling.py define the tree numbering. The phone and Watch use a conservative adaptation of P0, tree 30. The cost comparison is a separate developer experiment.

| Paper element | App interpretation |
| --- | --- |
| Review bit U | A daily target change or explicit revision flag on iPhone today. A newer plan arriving during the wait also suppresses the check. |
| Delayed record V | Whether the latest number of self-reported completions meets the current target. No entries yields unknown. |
| P0 | Review first. Withhold on revision. Otherwise wait and propose a log check only if V is false. |
| Permission gate | Watch opt-in checked again before prompting. Revocation during a pending review cancels that day. Failure to confirm the phone plan is a separate technical condition. |
| Shortfall H and loss | Available only in the synthetic experiment. The app cannot observe true exercise adherence. It issues no treatment or risk score. |

The original simulation uses stylized target reductions and gate paths. This adaptation supports arbitrary daily targets from 1 to 20, holds on any revision, and requires live confirmation before prompting. Missing logs, inactive app state, and timers add guards. The paper does not establish benefit for an individual. For example, the simulation's growth context had zero positive results against the full restricted class under worst-case pairings. The opt-in prompt is an experimental workflow.

## Reproduce the software checks

From the project root with a Swift 6.2 or newer toolchain on macOS, run the following command.

    bash Tests/run.sh

For the independent signed-margin comparison, extract the supplied supplement and pass the directory containing its results folder. Python 3 uses only the standard library. The supplement is read as data. Its scripts are neither required nor included.

    bash Tests/run.sh "/absolute/path/to/extracted/supplement"

The research executable enumerates 42 trees and 22 restricted alternatives. It integrates the synthetic populations, charges each acquired reading even on withheld or blocked paths, and solves the three-column transportation dual over compatible record and gate margins. It uses Double with a positive threshold of 1e-10. The equal reading fee is 0.005 in false-alert cost units. No clinical inputs enter this experiment. The audit is outside both Xcode target groups.

| Synthetic context | Generating law | Fixed alternative under worst pairing | All restricted alternatives under worst pairing |
| --- | ---: | ---: | ---: |
| Growth | 154 | 4 | 0 |
| Adult | 154 | 28 | 13 |
| Pregnancy | 222 | 62 | 26 |
| Postpartum | 220 | 80 | 34 |
| Total out of 4,608 | 750 | 174 | 73 |

Observed on this Mac with Swift 6.4.4 in Swift 5 language mode and MainActor default isolation.

- Passed 85 checks for rules, revisions, time boundaries, absent records, late completions, opt-out, timer bounds, retention, duplicate and stale updates, and serialization.
- Reproduced the Table 2 totals and the exact set of 750 nominal winners. Compared all 2,250 signed margins to results/benchmark28.csv. Maximum absolute difference was 5e-16.
- The project property list passed linting. Both source sets passed Swift parsing. The new views and store passed an additional macOS SwiftUI type check with stand-ins for WatchConnectivity and WatchKit and a property-wrapper alias for the unavailable SwiftUI macro plugin.
- Full Xcode and the iOS and watchOS SDKs were unavailable. Native compilation, signing, UI layout, permission flows, connectivity and haptics still require testing. The checks above do not validate clinical performance.

## Physical-device checklist

Run **bash Tests/build.sh** in an environment with full Xcode and both platform SDKs. Then run on a paired test iPhone and Apple Watch using synthetic entries only.

1. Confirm both targets build and the Watch companion installs. The new exercise screen should work with passive monitoring off. Verify the original activity, sleep and brace screens are still reachable.
2. With the plan initially off, start a timer on Watch, leave and reopen the app. Finish once with brace context and comfort. Confirm only one completion was saved. Save an untimed stopped session and verify the completion count stays unchanged.
3. Go offline, delete one entry and add another. Reconnect, retry sync and verify replacement on iPhone. Confirm Clear log propagates a blank history. Do not use real health information for this test.
4. Set a synthetic target above the logged count, with no earlier revision today. Select a Watch start hour within the current test window, then enable the check. Return after ten minutes with the phone reachable. Verify that a neutral prompt occurs at most once, including after relaunch.
5. Using separate test days or reset test installations, exercise a late completion, a plan revision, a same-count revision, permission withdrawal, a disconnected phone, and a closed window. Each should prevent a stale haptic. Missing entries should stay unknown.
6. Check the seven-day graph with large text, VoiceOver and the smallest supported Watch display. Verify the visit-summary toggle starts off and the preview changes only when explicitly enabled.
