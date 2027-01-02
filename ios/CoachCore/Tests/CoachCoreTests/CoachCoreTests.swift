import Foundation
import Testing
@testable import CoachCore

private final class MockWorkoutSubmitter: WorkoutSubmitting, @unchecked Sendable {
    var handler: (String, WorkoutCreateRequest) async throws -> WorkoutOut
    var submitted: [WorkoutCreateRequest] = []

    init(handler: @escaping (String, WorkoutCreateRequest) async throws -> WorkoutOut) {
        self.handler = handler
    }

    func logWorkout(userId: String, payload: WorkoutCreateRequest) async throws -> WorkoutOut {
        submitted.append(payload)
        return try await handler(userId, payload)
    }
}

@Suite("CoachCore")
struct CoachCoreTests {
    @Test("RestParser handles Turkish and English ranges")
    func restParserHandlesTurkishAndEnglishRanges() {
        #expect(RestParser.inferRestSec(name: "Curl", explicit: 150, weightGuidance: "90s") == 150)
        #expect(RestParser.inferRestSec(name: "Squat", weightGuidance: "2-3 min rest") == 150)
        #expect(RestParser.inferRestSec(name: "Lateral raise", weightGuidance: "60-90s") == 75)
        #expect(RestParser.inferRestSec(name: "Row", weightGuidance: "1,5 dk dinlenme") == 90)
        #expect(RestParser.inferRestSec(name: "Bench press", weightGuidance: "2:30 rest") == 150)
        #expect(RestParser.inferRestSec(name: "Cable fly", weightGuidance: "120 sn") == 120)
        #expect(RestParser.inferRestSec(name: "Squat", weightGuidance: "") == 120)
        #expect(RestParser.inferRestSec(name: "Bicep curl", weightGuidance: "") == 60)
        #expect(RestParser.inferRestSec(name: "Cable pull-through", weightGuidance: "") == 90)
        #expect(RestParser.formatRestBrief(45) == "45s")
        #expect(RestParser.formatRestBrief(90) == "1:30")
        #expect(RestParser.sanitizeDecimalInput("62,5kg") == "62.5")
        #expect(RestParser.parseDecimalValue("62,5") == 62.5)
    }

    @Test("WorkoutEngine completes sets, carries load forward, and logs actual rest")
    func workoutEngineCompleteCarryForwardAndActualRest() {
        let spec = LaunchSpec(
            sessionName: "Push A",
            exercises: [
                LaunchExerciseSpec(name: "Bench press", sets: 2, reps: "6-8", weightGuidance: "2:00 rest", rpeTarget: "8"),
                LaunchExerciseSpec(name: "Lateral raise", sets: 1, reps: "12-15", restSec: 60),
            ]
        )
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        var draft = WorkoutEngine.startSession(userId: "me", spec: spec, now: start, dateISO: "2027-01-02")

        #expect(draft.exercises[0].defaultRestSec == 120)
        #expect(draft.exercises[0].sets[0].rir == "2")
        #expect(draft.exercises[0].sets[0].reps == "8")

        draft.exercises[0].sets[0].weightKg = "82,5"
        draft.exercises[0].sets[0].reps = "7"
        draft = WorkoutEngine.completeCurrentSet(draft, now: start.addingTimeInterval(60))

        #expect(draft.phase == .resting)
        #expect(draft.restTargetSec == 120)
        #expect(draft.exercises[0].sets[1].weightKg == "82,5")
        #expect(draft.exercises[0].sets[1].reps == "7")

        draft = WorkoutEngine.adjustRest(draft, deltaSec: 15, now: start.addingTimeInterval(100))
        #expect(draft.restTargetSec == 135)

        draft = WorkoutEngine.finishRestAndAdvance(draft, now: start.addingTimeInterval(190))
        #expect(draft.phase == .lifting)
        #expect(draft.exerciseIdx == 0)
        #expect(draft.setIdx == 1)
        #expect(draft.exercises[0].sets[0].restSec == 130)

        draft = WorkoutEngine.completeCurrentSet(draft, now: start.addingTimeInterval(250))
        draft = WorkoutEngine.finishRestAndAdvance(draft, now: start.addingTimeInterval(350))
        #expect(draft.exerciseIdx == 1)
        #expect(draft.restTargetSec == 60)

        draft = WorkoutEngine.completeCurrentSet(draft, now: start.addingTimeInterval(400))
        #expect(draft.phase == .summary)

        let payload = WorkoutEngine.buildWorkoutPayload(from: draft, now: start.addingTimeInterval(420))
        #expect(payload != nil)
        #expect(payload?.sessionName == "Push A")
        #expect(payload?.exercises.count == 2)
        #expect(payload?.exercises[0].sets[0].weightKg == 82.5)
        #expect(payload?.exercises[0].sets[0].restSec == 130)
    }

    @Test("Swap, move later, skip, and restore work cleanly")
    func swapMoveLaterSkipAndRestore() {
        let spec = LaunchSpec(
            sessionName: "Upper",
            exercises: [
                LaunchExerciseSpec(name: "Bench press", sets: 1, reps: "8"),
                LaunchExerciseSpec(name: "Row", sets: 1, reps: "10"),
                LaunchExerciseSpec(name: "Curl", sets: 1, reps: "12"),
            ]
        )
        var draft = WorkoutEngine.startSession(userId: "me", spec: spec)

        draft = WorkoutEngine.swapCurrentExercise(draft, newName: "Dumbbell bench press", note: "Bench dolu")
        #expect(draft.exercises[0].name == "Dumbbell bench press")
        #expect(draft.exercises[0].substitutedFrom == "Bench press")

        draft = WorkoutEngine.moveCurrentExerciseLater(draft)
        #expect(draft.exercises[0].name == "Row")
        #expect(draft.exercises.last?.name == "Dumbbell bench press")

        draft = WorkoutEngine.skipCurrentExercise(draft, reason: "Dolu")
        #expect(draft.exercises[0].skipped)
        #expect(draft.currentExercise?.name == "Curl")

        draft = WorkoutEngine.restoreSkippedExercise(draft, at: 0)
        #expect(!draft.exercises[0].skipped)
        #expect(draft.currentExercise?.name == "Row")
    }

    @Test("SharedStore persists queue and OfflineSyncManager flushes FIFO")
    func sharedStoreAndOfflineSyncManager() async {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("coach-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = SharedStore(rootURL: tempDir)
        let req1 = WorkoutCreateRequest(
            date: "2027-01-01",
            sessionName: "Push 1",
            exercises: [LoggedExercise(name: "Bench press", sets: [LoggedSet(reps: 8, weightKg: 80, rir: 2, restSec: 120)])],
            durationMin: 45
        )
        let req2 = WorkoutCreateRequest(
            date: "2027-01-02",
            sessionName: "Pull 1",
            exercises: [LoggedExercise(name: "Lat pulldown", sets: [LoggedSet(reps: 10, weightKg: 60, rir: 2, restSec: 90)])],
            durationMin: 40
        )

        store.enqueuePendingWorkout(userId: "me", payload: req1)
        store.enqueuePendingWorkout(userId: "me", payload: req2)
        store.recordLocalHistory(userId: "me", payload: req1)
        #expect(store.loadHistories(userId: "me")["bench press"]?.prWeight == 80)

        let manager = OfflineSyncManager(store: store)

        let offlineClient = MockWorkoutSubmitter { _, _ in
            throw CoachAPIError.network("offline")
        }
        let r1 = await manager.flush(userId: "me", using: offlineClient)
        #expect(r1.synced == 0)
        #expect(r1.remaining == 2)

        var call = 0
        let partialClient = MockWorkoutSubmitter { _, payload in
            call += 1
            if call == 1 {
                throw CoachAPIError.http(status: 422, detail: "Invalid set")
            }
            return WorkoutOut(
                id: 99,
                date: payload.date,
                programId: nil,
                sessionName: payload.sessionName,
                exercises: payload.exercises,
                durationMin: payload.durationMin,
                notes: nil
            )
        }
        let r2 = await manager.flush(userId: "me", using: partialClient)
        #expect(r2.synced == 1)
        #expect(r2.remaining == 1)
        #expect(store.loadPendingWorkouts(userId: "me").first?.lastError == "Server error (422): Invalid set")
    }

    @Test("DayMetrics, nutrition ProgramPayload, and CalendarHelper decode accurately")
    func biometricsNutritionAndCalendarHelpers() throws {
        let day = DayMetrics(date: "2027-01-02", hrvMs: 62.4, sleepMinutes: 450, restingHrBpm: 54, steps: 9200, activeKcal: 600, totalKcal: 2800)
        #expect(day.adjustedTotalBurn == 2520)
        #expect(day.sleepHours == 7.5)

        let nutJSON = #"{"target_kcal":2400,"protein_g":165,"carbs_g":260,"fat_g":75,"fiber_g":32}"#.data(using: .utf8)!
        let payload = try JSONDecoder().decode(ProgramPayload.self, from: nutJSON)
        let targets = NutritionTargets.from(program: Program(id: 1, kind: "nutrition", status: "active", version: 1, name: "Maint", summary: "", payload: payload))
        #expect(targets.kcal == 2400)
        #expect(targets.proteinG == 165)
        #expect(targets.fiberG == 32)

        let trDate = CalendarHelper.parsePlanDate("Salı, 17 Kasım — 1. gün")
        #expect(trDate?.month == 11 && trDate?.day == 17)
        let enDate = CalendarHelper.parsePlanDate("Thu Jan 02 — Push")
        #expect(enDate?.month == 1 && enDate?.day == 2)

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("coach-cache-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let store = SharedStore(rootURL: tempDir)
        store.saveDayMetrics([day], userId: "me")
        store.saveMeals([Meal(id: 1, date: "2027-01-02", meal: "breakfast", description: "Oats", kcal: 420)], userId: "me", date: "2027-01-02")
        #expect(store.loadDayMetrics(userId: "me").first?.steps == 9200)
        #expect(store.loadMeals(userId: "me", date: "2027-01-02").first?.description == "Oats")
    }
}
