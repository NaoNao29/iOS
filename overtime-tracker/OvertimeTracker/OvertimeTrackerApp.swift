import SwiftUI

@main
struct OvertimeTrackerApp: App {
    @StateObject private var store = OvertimeStore()
    @StateObject private var vault = VaultStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .environmentObject(vault)
        }
    }
}
