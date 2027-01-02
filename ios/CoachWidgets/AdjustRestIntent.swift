import AppIntents
import CoachCore
import Foundation

struct AdjustRestIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Adjust Rest"
    static var description = IntentDescription("Extends or shortens the rest timer from the Lock Screen.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Delta seconds")
    var deltaSeconds: Int

    init() {
        self.deltaSeconds = 15
    }

    init(deltaSeconds: Int) {
        self.deltaSeconds = deltaSeconds
    }

    func perform() async throws -> some IntentResult {
        let store = SharedStore.shared
        guard let current = store.loadActiveDraft(), current.phase == .resting else {
            return .result()
        }

        let updated = WorkoutEngine.adjustRest(current, deltaSec: deltaSeconds)
        store.saveActiveDraft(updated)
        WidgetNotificationHelper.syncNotification(for: updated)
        await WidgetNotificationHelper.pushActivityUpdate(for: updated)
        return .result()
    }
}
