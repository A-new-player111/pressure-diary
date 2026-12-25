import SwiftUI

@main
struct RecoveryLabWatchApp: App {
    var body: some Scene {
        WindowGroup {
            WatchHomeView()
                .onAppear {
                    RecoveryLabRuntime.shared.recoverIfNeeded()
                }
        }
    }
}

#if os(watchOS)

final class RecoveryLabRuntime {
    static let shared = RecoveryLabRuntime()
    weak var controller: WatchSessionController?

    func register(_ controller: WatchSessionController) {
        self.controller = controller
    }

    func recoverIfNeeded() {
        Task { @MainActor in
            self.controller?.recoverActiveWorkoutIfAvailable()
        }
    }
}
#else
final class RecoveryLabRuntime {
    static let shared = RecoveryLabRuntime()
    func register(_ controller: WatchSessionController) {}
    func recoverIfNeeded() {}
}
#endif

#Preview("Watch") {
    WatchHomeView()
}
