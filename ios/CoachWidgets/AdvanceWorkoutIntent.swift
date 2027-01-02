import ActivityKit
import AppIntents
import CoachCore
import Foundation
import UserNotifications

enum WidgetNotificationHelper {
    static let restIdentifier = "com.coach.rest-finished"

    static func syncNotification(for draft: ActiveWorkoutDraft) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [restIdentifier])

        guard draft.phase == .resting, let endAt = draft.restEndAt else { return }
        let interval = endAt.timeIntervalSinceNow
        guard interval > 1 else { return }

        let targetName = draft.nextTarget.flatMap {
            draft.exercises.indices.contains($0.exerciseIdx) ? draft.exercises[$0.exerciseIdx].name : nil
        } ?? draft.sessionName
        let targetLabel = draft.nextTarget.map { "Set \($0.setIdx + 1)" } ?? "Bitiş"

        let content = UNMutableNotificationContent()
        content.title = "Dinlenme bitti"
        content.body = "Sıradaki: \(targetName) (\(targetLabel))"
        content.sound = .default
        content.interruptionLevel = .timeSensitive

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
        center.add(UNNotificationRequest(identifier: restIdentifier, content: content, trigger: trigger))
    }

    static func pushActivityUpdate(for draft: ActiveWorkoutDraft) async {
        let state = WorkoutActivityAttributes.ContentState.from(draft: draft)
        let content = ActivityContent(state: state, staleDate: draft.restEndAt?.addingTimeInterval(3600))
        for activity in Activity<WorkoutActivityAttributes>.activities {
            await activity.update(content)
        }
    }
}

struct AdvanceWorkoutIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Sonraki Sete Geç"
    static var description = IntentDescription("Mevcut seti tamamlar veya dinlenmeyi bitirip sonraki sete geçer.")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        let store = SharedStore.shared
        guard let current = store.loadActiveDraft() else {
            return .result()
        }

        let updated: ActiveWorkoutDraft
        if current.phase == .resting {
            updated = WorkoutEngine.finishRestAndAdvance(current)
        } else if current.phase == .lifting {
            updated = WorkoutEngine.completeCurrentSet(current)
        } else {
            return .result()
        }

        store.saveActiveDraft(updated)
        WidgetNotificationHelper.syncNotification(for: updated)
        await WidgetNotificationHelper.pushActivityUpdate(for: updated)
        return .result()
    }
}
