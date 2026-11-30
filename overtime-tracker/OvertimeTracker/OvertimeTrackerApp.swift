import SwiftUI

@main
struct OvertimeTrackerApp: App {
    @StateObject private var store = OvertimeStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
        }
    }
}
