import SwiftUI

@main
struct CoachApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var vm = WorkoutViewModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(vm)
                .preferredColorScheme(.dark)
                .onChange(of: scenePhase) { _, newPhase in
                    if newPhase == .active {
                        vm.handleSceneBecameActive()
                    }
                }
        }
    }
}
