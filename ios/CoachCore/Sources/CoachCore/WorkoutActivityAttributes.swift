#if canImport(ActivityKit) && os(iOS)
import ActivityKit
import Foundation

public struct WorkoutActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        public var phase: String // "lifting" | "resting" | "summary"
        public var exerciseName: String
        public var setNumber: Int
        public var totalSets: Int
        public var weightText: String
        public var repsText: String
        public var nextExerciseName: String
        public var nextSetLabel: String
        public var restStartedAt: Date?
        public var restEndAt: Date?
        public var restTargetSec: Int
        public var doneSets: Int
        public var totalWorkoutSets: Int

        public static func from(draft: ActiveWorkoutDraft) -> ContentState {
            let currentEx = draft.currentExercise
            let currentSet = draft.currentSet
            let upcoming = draft.nextTarget ?? WorkoutEngine.findNextOpenSet(
                in: draft.exercises,
                fromEx: draft.exerciseIdx,
                fromSet: draft.setIdx
            )
            let nextEx = upcoming.flatMap { draft.exercises.indices.contains($0.exerciseIdx) ? draft.exercises[$0.exerciseIdx] : nil }
            let nextLabel: String
            if let upcoming, let nextEx {
                nextLabel = "Set \(upcoming.setIdx + 1)/\(nextEx.sets.count)"
            } else {
                nextLabel = "Summary"
            }

            return ContentState(
                phase: draft.phase.rawValue,
                exerciseName: currentEx?.name ?? draft.sessionName,
                setNumber: draft.setIdx + 1,
                totalSets: currentEx?.sets.count ?? 1,
                weightText: currentSet?.weightKg.isEmpty == false ? "\(currentSet!.weightKg) kg" : "—",
                repsText: currentSet?.reps.isEmpty == false ? "\(currentSet!.reps) reps" : "—",
                nextExerciseName: nextEx?.name ?? "Finish",
                nextSetLabel: nextLabel,
                restStartedAt: draft.restStartedAt,
                restEndAt: draft.restEndAt,
                restTargetSec: draft.restTargetSec,
                doneSets: draft.doneSetsCount,
                totalWorkoutSets: draft.totalSetsCount
            )
        }
    }

    public var sessionName: String
    public var userId: String

    public init(sessionName: String, userId: String) {
        self.sessionName = sessionName
        self.userId = userId
    }
}
#endif
