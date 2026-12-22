import SwiftUI

// Replace the existing Watch target's @main App file with this content.
// Do not add this as a second @main file, and do not use in the iPhone target.
@main
struct AISLifestyleWatchAppEntryV22: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .backgroundTask(.appRefresh("AIS.AutoRefresh.v2")) { _ in
            await AISWatchBackground.run()
        }
    }
}
