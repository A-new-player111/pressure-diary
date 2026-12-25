import SwiftUI

@main
struct RecoveryLabApp: App {
    @StateObject private var store = RecoveryStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
        }
    }
}

#Preview("气压日记") {
    ContentView()
        .environmentObject(RecoveryStore.preview())
}
