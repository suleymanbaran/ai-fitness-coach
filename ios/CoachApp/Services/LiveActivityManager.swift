import ActivityKit
import CoachCore
import Foundation

@MainActor
final class LiveActivityManager {
    private var currentActivity: Activity<WorkoutActivityAttributes>?

    var areActivitiesEnabled: Bool {
        ActivityAuthorizationInfo().areActivitiesEnabled
    }

    func startOrUpdate(for draft: ActiveWorkoutDraft) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let state = WorkoutActivityAttributes.ContentState.from(draft: draft)
        let content = ActivityContent(state: state, staleDate: draft.restEndAt?.addingTimeInterval(3600))

        // Reuse existing activity if the app restarted mid-session.
        if currentActivity == nil {
            currentActivity = Activity<WorkoutActivityAttributes>.activities.first
        }

        if let activity = currentActivity {
            Task {
                await activity.update(content)
            }
            return
        }

        let attrs = WorkoutActivityAttributes(sessionName: draft.sessionName, userId: draft.userId)
        do {
            currentActivity = try Activity.request(
                attributes: attrs,
                content: content,
                pushType: nil
            )
        } catch {
            currentActivity = nil
        }
    }

    func endAll() {
        let activities = Activity<WorkoutActivityAttributes>.activities
        currentActivity = nil
        for activity in activities {
            Task {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }
}
