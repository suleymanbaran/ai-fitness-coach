import Foundation

public enum WorkoutPhase: String, Codable, Equatable, Sendable {
    case lifting
    case resting
    case summary
}

public struct SetPointer: Codable, Equatable, Sendable {
    public var exerciseIdx: Int
    public var setIdx: Int

    public init(exerciseIdx: Int, setIdx: Int) {
        self.exerciseIdx = exerciseIdx
        self.setIdx = setIdx
    }
}

public struct ActiveSet: Codable, Equatable, Sendable {
    public var reps: String
    public var weightKg: String
    public var rir: String
    public var restSec: Int?
    public var done: Bool
    public var skipped: Bool

    public init(
        reps: String = "",
        weightKg: String = "",
        rir: String = "",
        restSec: Int? = nil,
        done: Bool = false,
        skipped: Bool = false
    ) {
        self.reps = reps
        self.weightKg = weightKg
        self.rir = rir
        self.restSec = restSec
        self.done = done
        self.skipped = skipped
    }
}

public struct ActiveExercise: Codable, Equatable, Sendable {
    public var name: String
    public var targetReps: String
    public var weightGuidance: String
    public var rpeTarget: String
    public var defaultRestSec: Int
    public var sets: [ActiveSet]
    public var skipped: Bool
    public var substitutedFrom: String?
    public var note: String

    public init(
        name: String,
        targetReps: String = "8",
        weightGuidance: String = "",
        rpeTarget: String = "",
        defaultRestSec: Int = 90,
        sets: [ActiveSet],
        skipped: Bool = false,
        substitutedFrom: String? = nil,
        note: String = ""
    ) {
        self.name = name
        self.targetReps = targetReps
        self.weightGuidance = weightGuidance
        self.rpeTarget = rpeTarget
        self.defaultRestSec = defaultRestSec
        self.sets = sets
        self.skipped = skipped
        self.substitutedFrom = substitutedFrom
        self.note = note
    }
}

public struct ActiveWorkoutDraft: Codable, Equatable, Sendable {
    public var userId: String
    public var sessionName: String
    public var startedAt: Date
    public var phase: WorkoutPhase
    public var exercises: [ActiveExercise]
    public var exerciseIdx: Int
    public var setIdx: Int
    public var restTargetSec: Int
    public var restStartedAt: Date?
    public var restEndAt: Date?
    public var completedSetRef: SetPointer?
    public var nextTarget: SetPointer?
    public var notes: String
    public var date: String
    public var updatedAt: Date

    public var currentExercise: ActiveExercise? {
        guard exercises.indices.contains(exerciseIdx) else { return nil }
        return exercises[exerciseIdx]
    }

    public var currentSet: ActiveSet? {
        guard let ex = currentExercise, ex.sets.indices.contains(setIdx) else { return nil }
        return ex.sets[setIdx]
    }

    public var doneSetsCount: Int {
        exercises.reduce(0) { total, ex in
            guard !ex.skipped else { return total }
            return total + ex.sets.filter(\.done).count
        }
    }

    public var totalSetsCount: Int {
        exercises.reduce(0) { total, ex in
            guard !ex.skipped else { return total }
            return total + ex.sets.count
        }
    }

    public var totalVolumeKg: Double {
        exercises.reduce(0) { sum, ex in
            guard !ex.skipped else { return sum }
            return sum + ex.sets.reduce(0) { setSum, s in
                guard s.done,
                      let w = RestParser.parseDecimalValue(s.weightKg),
                      let r = Int(s.reps),
                      w > 0, r > 0 else { return setSum }
                return setSum + (w * Double(r))
            }
        }
    }

    public var averageRir: Double? {
        let vals: [Double] = exercises.flatMap { ex -> [Double] in
            guard !ex.skipped else { return [] }
            return ex.sets.compactMap { s in
                guard s.done, let v = Int(s.rir) else { return nil }
                return Double(v)
            }
        }
        guard !vals.isEmpty else { return nil }
        return ((vals.reduce(0, +) / Double(vals.count)) * 10).rounded() / 10
    }

    public var skippedExercisesCount: Int {
        exercises.filter(\.skipped).count
    }

    public var swappedExercisesCount: Int {
        exercises.filter { $0.substitutedFrom != nil }.count
    }
}

public struct PendingWorkout: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let userId: String
    public let createdAt: Date
    public let payload: WorkoutCreateRequest
    public var lastError: String?

    public init(
        id: String = UUID().uuidString,
        userId: String,
        createdAt: Date = Date(),
        payload: WorkoutCreateRequest,
        lastError: String? = nil
    ) {
        self.id = id
        self.userId = userId
        self.createdAt = createdAt
        self.payload = payload
        self.lastError = lastError
    }
}

public struct LaunchExerciseSpec: Equatable, Sendable {
    public let name: String
    public let sets: Int
    public let reps: String
    public let weightKg: Double?
    public let weightGuidance: String?
    public let rpeTarget: String?
    public let restSec: Int?

    public init(
        name: String,
        sets: Int,
        reps: String,
        weightKg: Double? = nil,
        weightGuidance: String? = nil,
        rpeTarget: String? = nil,
        restSec: Int? = nil
    ) {
        self.name = name
        self.sets = sets
        self.reps = reps
        self.weightKg = weightKg
        self.weightGuidance = weightGuidance
        self.rpeTarget = rpeTarget
        self.restSec = restSec
    }
}

public struct LaunchSpec: Equatable, Sendable {
    public let sessionName: String
    public let exercises: [LaunchExerciseSpec]

    public init(sessionName: String, exercises: [LaunchExerciseSpec]) {
        self.sessionName = sessionName
        self.exercises = exercises
    }

    public static func from(session: TodaySession) -> LaunchSpec? {
        guard let list = session.exercises, !list.isEmpty else { return nil }
        return LaunchSpec(
            sessionName: session.sessionName ?? "Günün Antrenmanı",
            exercises: list.map {
                LaunchExerciseSpec(
                    name: $0.name,
                    sets: $0.sets,
                    reps: $0.reps,
                    weightGuidance: $0.weightGuidance,
                    rpeTarget: $0.rpeTarget,
                    restSec: $0.restSec
                )
            }
        )
    }

    public static func from(template: WorkoutTemplate) -> LaunchSpec {
        LaunchSpec(
            sessionName: template.name,
            exercises: template.exercises.map {
                LaunchExerciseSpec(
                    name: $0.name,
                    sets: $0.sets,
                    reps: $0.reps,
                    weightKg: $0.weightKg,
                    rpeTarget: $0.rpeTarget,
                    restSec: $0.restSec
                )
            }
        )
    }

    public static func from(programDay: ProgramDay, fallbackName: String) -> LaunchSpec? {
        guard let list = programDay.exercises, !list.isEmpty else { return nil }
        return LaunchSpec(
            sessionName: programDay.name ?? programDay.focus ?? fallbackName,
            exercises: list.map {
                LaunchExerciseSpec(
                    name: $0.name,
                    sets: $0.sets,
                    reps: $0.reps,
                    weightGuidance: $0.weightGuidance,
                    rpeTarget: $0.rpeTarget,
                    restSec: $0.restSec
                )
            }
        )
    }
}

public enum WorkoutEngine {
    public static func startSession(
        userId: String,
        spec: LaunchSpec,
        histories: [String: ExerciseHistorySnapshot] = [:],
        now: Date = Date(),
        dateISO: String? = nil
    ) -> ActiveWorkoutDraft {
        let activeExercises: [ActiveExercise] = spec.exercises.map { item in
            let key = item.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let snap = histories[key]
            let defaultReps = RestParser.parseDefaultReps(item.reps)
            let defaultRir = RestParser.parseDefaultRir(item.rpeTarget)
            let count = max(1, item.sets)
            let sets: [ActiveSet] = (0..<count).map { idx in
                let prevSet: LoggedSet? = snap.flatMap { s in
                    if s.lastSets.indices.contains(idx) { return s.lastSets[idx] }
                    return s.lastSets.last
                }
                let weight: String
                if let pw = prevSet?.weightKg {
                    weight = RestParser.formatWeight(pw)
                } else if let ew = item.weightKg {
                    weight = RestParser.formatWeight(ew)
                } else {
                    weight = ""
                }
                let reps = prevSet?.reps.map(String.init) ?? defaultReps
                let rir: String
                if let prevRir = prevSet?.rir {
                    rir = String(prevRir)
                } else if let prevRpe = prevSet?.rpe {
                    rir = String(max(0, Int((10.0 - prevRpe).rounded())))
                } else {
                    rir = defaultRir
                }
                return ActiveSet(reps: reps, weightKg: weight, rir: rir)
            }

            return ActiveExercise(
                name: String(item.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120)),
                targetReps: item.reps.isEmpty ? defaultReps : item.reps,
                weightGuidance: item.weightGuidance ?? "",
                rpeTarget: item.rpeTarget ?? "",
                defaultRestSec: RestParser.inferRestSec(
                    name: item.name,
                    explicit: item.restSec,
                    weightGuidance: item.weightGuidance
                ),
                sets: sets
            )
        }

        let firstRest = activeExercises.first?.defaultRestSec ?? 90
        return ActiveWorkoutDraft(
            userId: userId,
            sessionName: String(spec.sessionName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120)),
            startedAt: now,
            phase: .lifting,
            exercises: activeExercises,
            exerciseIdx: 0,
            setIdx: 0,
            restTargetSec: firstRest,
            restStartedAt: nil,
            restEndAt: nil,
            completedSetRef: nil,
            nextTarget: nil,
            notes: "",
            date: dateISO ?? RestParser.todayISO(from: now),
            updatedAt: now
        )
    }

    public static func findNextOpenSet(
        in exercises: [ActiveExercise],
        fromEx: Int,
        fromSet: Int
    ) -> SetPointer? {
        guard !exercises.isEmpty else { return nil }
        if exercises.indices.contains(fromEx), !exercises[fromEx].skipped {
            let ex = exercises[fromEx]
            if fromSet + 1 < ex.sets.count {
                for j in (fromSet + 1)..<ex.sets.count where !ex.sets[j].done && !ex.sets[j].skipped {
                    return SetPointer(exerciseIdx: fromEx, setIdx: j)
                }
            }
            if fromSet > 0 {
                for j in 0..<min(fromSet, ex.sets.count) where !ex.sets[j].done && !ex.sets[j].skipped {
                    return SetPointer(exerciseIdx: fromEx, setIdx: j)
                }
            }
        }
        guard exercises.count > 1 else { return nil }
        for offset in 1..<exercises.count {
            let ei = (fromEx + offset) % exercises.count
            let ex = exercises[ei]
            if ex.skipped { continue }
            for j in ex.sets.indices where !ex.sets[j].done && !ex.sets[j].skipped {
                return SetPointer(exerciseIdx: ei, setIdx: j)
            }
        }
        return nil
    }

    public static func completeCurrentSet(_ draft: ActiveWorkoutDraft, now: Date = Date()) -> ActiveWorkoutDraft {
        var next = draft
        guard next.exercises.indices.contains(next.exerciseIdx),
              next.exercises[next.exerciseIdx].sets.indices.contains(next.setIdx) else {
            return draft
        }

        let currentSet = next.exercises[next.exerciseIdx].sets[next.setIdx]
        next.exercises[next.exerciseIdx].sets[next.setIdx].done = true
        next.exercises[next.exerciseIdx].sets[next.setIdx].skipped = false

        // Carry current load/reps/RIR forward to remaining open sets of the same exercise.
        for j in (next.setIdx + 1)..<next.exercises[next.exerciseIdx].sets.count {
            if !next.exercises[next.exerciseIdx].sets[j].done && !next.exercises[next.exerciseIdx].sets[j].skipped {
                next.exercises[next.exerciseIdx].sets[j].weightKg = currentSet.weightKg
                next.exercises[next.exerciseIdx].sets[j].reps = currentSet.reps
                next.exercises[next.exerciseIdx].sets[j].rir = currentSet.rir
            }
        }

        let upcoming = findNextOpenSet(in: next.exercises, fromEx: next.exerciseIdx, fromSet: next.setIdx)
        guard let upcoming else {
            next.phase = .summary
            next.restStartedAt = nil
            next.restEndAt = nil
            next.nextTarget = nil
            next.completedSetRef = SetPointer(exerciseIdx: next.exerciseIdx, setIdx: next.setIdx)
            next.updatedAt = now
            return next
        }

        let targetSec = max(15, next.exercises[next.exerciseIdx].defaultRestSec)
        next.phase = .resting
        next.restTargetSec = targetSec
        next.restStartedAt = now
        next.restEndAt = now.addingTimeInterval(TimeInterval(targetSec))
        next.completedSetRef = SetPointer(exerciseIdx: next.exerciseIdx, setIdx: next.setIdx)
        next.nextTarget = upcoming
        next.updatedAt = now
        return next
    }

    public static func skipCurrentSet(_ draft: ActiveWorkoutDraft, now: Date = Date()) -> ActiveWorkoutDraft {
        var next = draft
        guard next.exercises.indices.contains(next.exerciseIdx),
              next.exercises[next.exerciseIdx].sets.indices.contains(next.setIdx) else {
            return draft
        }

        next.exercises[next.exerciseIdx].sets[next.setIdx].skipped = true
        next.exercises[next.exerciseIdx].sets[next.setIdx].done = false

        guard let upcoming = findNextOpenSet(in: next.exercises, fromEx: next.exerciseIdx, fromSet: next.setIdx) else {
            next.phase = .summary
            next.restStartedAt = nil
            next.restEndAt = nil
            next.nextTarget = nil
            next.updatedAt = now
            return next
        }

        next.phase = .lifting
        next.exerciseIdx = upcoming.exerciseIdx
        next.setIdx = upcoming.setIdx
        next.restTargetSec = next.exercises[upcoming.exerciseIdx].defaultRestSec
        next.restStartedAt = nil
        next.restEndAt = nil
        next.nextTarget = nil
        next.updatedAt = now
        return next
    }

    public static func finishRestAndAdvance(_ draft: ActiveWorkoutDraft, now: Date = Date()) -> ActiveWorkoutDraft {
        var next = draft
        if let completedRef = next.completedSetRef,
           next.exercises.indices.contains(completedRef.exerciseIdx),
           next.exercises[completedRef.exerciseIdx].sets.indices.contains(completedRef.setIdx),
           let started = next.restStartedAt {
            let elapsed = max(0, min(3600, Int(now.timeIntervalSince(started).rounded())))
            next.exercises[completedRef.exerciseIdx].sets[completedRef.setIdx].restSec = elapsed
        }

        let upcoming = next.nextTarget ?? findNextOpenSet(in: next.exercises, fromEx: next.exerciseIdx, fromSet: next.setIdx)
        guard let upcoming else {
            next.phase = .summary
            next.restStartedAt = nil
            next.restEndAt = nil
            next.completedSetRef = nil
            next.nextTarget = nil
            next.updatedAt = now
            return next
        }

        next.phase = .lifting
        next.exerciseIdx = upcoming.exerciseIdx
        next.setIdx = upcoming.setIdx
        next.restTargetSec = next.exercises[upcoming.exerciseIdx].defaultRestSec
        next.restStartedAt = nil
        next.restEndAt = nil
        next.completedSetRef = nil
        next.nextTarget = nil
        next.updatedAt = now
        return next
    }

    public static func adjustRest(_ draft: ActiveWorkoutDraft, deltaSec: Int, now: Date = Date()) -> ActiveWorkoutDraft {
        var next = draft
        guard let endAt = next.restEndAt else { return draft }
        let updatedEnd = max(now, endAt.addingTimeInterval(TimeInterval(deltaSec)))
        next.restEndAt = updatedEnd
        next.restTargetSec = max(15, min(600, next.restTargetSec + deltaSec))
        next.updatedAt = now
        return next
    }

    public static func stepDefaultRest(_ draft: ActiveWorkoutDraft, deltaSec: Int, now: Date = Date()) -> ActiveWorkoutDraft {
        var next = draft
        guard next.exercises.indices.contains(next.exerciseIdx) else { return draft }
        let updated = RestParser.clampRestSec(Double(next.exercises[next.exerciseIdx].defaultRestSec + deltaSec))
        next.exercises[next.exerciseIdx].defaultRestSec = updated
        next.restTargetSec = updated
        next.updatedAt = now
        return next
    }

    public static func setDefaultRest(_ draft: ActiveWorkoutDraft, seconds: Int, now: Date = Date()) -> ActiveWorkoutDraft {
        var next = draft
        guard next.exercises.indices.contains(next.exerciseIdx) else { return draft }
        let updated = RestParser.clampRestSec(Double(seconds))
        next.exercises[next.exerciseIdx].defaultRestSec = updated
        next.restTargetSec = updated
        next.updatedAt = now
        return next
    }

    public static func skipCurrentExercise(_ draft: ActiveWorkoutDraft, reason: String = "", now: Date = Date()) -> ActiveWorkoutDraft {
        var next = draft
        guard next.exercises.indices.contains(next.exerciseIdx) else { return draft }
        next.exercises[next.exerciseIdx].skipped = true
        let trimmed = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            next.exercises[next.exerciseIdx].note = trimmed
        }
        for j in next.exercises[next.exerciseIdx].sets.indices where !next.exercises[next.exerciseIdx].sets[j].done {
            next.exercises[next.exerciseIdx].sets[j].skipped = true
        }
        let lastIdx = max(0, next.exercises[next.exerciseIdx].sets.count - 1)
        guard let upcoming = findNextOpenSet(in: next.exercises, fromEx: next.exerciseIdx, fromSet: lastIdx) else {
            next.phase = .summary
            next.restStartedAt = nil
            next.restEndAt = nil
            next.updatedAt = now
            return next
        }
        next.phase = .lifting
        next.exerciseIdx = upcoming.exerciseIdx
        next.setIdx = upcoming.setIdx
        next.restTargetSec = next.exercises[upcoming.exerciseIdx].defaultRestSec
        next.restStartedAt = nil
        next.restEndAt = nil
        next.updatedAt = now
        return next
    }

    public static func restoreSkippedExercise(_ draft: ActiveWorkoutDraft, at index: Int, now: Date = Date()) -> ActiveWorkoutDraft {
        var next = draft
        guard next.exercises.indices.contains(index) else { return draft }
        next.exercises[index].skipped = false
        for j in next.exercises[index].sets.indices where !next.exercises[index].sets[j].done {
            next.exercises[index].sets[j].skipped = false
        }
        let firstOpen = next.exercises[index].sets.firstIndex(where: { !$0.done && !$0.skipped }) ?? 0
        next.phase = .lifting
        next.exerciseIdx = index
        next.setIdx = firstOpen
        next.restTargetSec = next.exercises[index].defaultRestSec
        next.updatedAt = now
        return next
    }

    public static func moveCurrentExerciseLater(_ draft: ActiveWorkoutDraft, now: Date = Date()) -> ActiveWorkoutDraft {
        var next = draft
        guard next.exercises.count >= 2, next.exercises.indices.contains(next.exerciseIdx) else { return draft }
        let hasOtherOpen = next.exercises.enumerated().contains { idx, ex in
            idx != next.exerciseIdx && !ex.skipped && ex.sets.contains(where: { !$0.done && !$0.skipped })
        }
        guard hasOtherOpen else { return draft }

        let moved = next.exercises.remove(at: next.exerciseIdx)
        next.exercises.append(moved)
        let targetIdx = next.exercises.firstIndex(where: { ex in
            !ex.skipped && ex.sets.contains(where: { !$0.done && !$0.skipped })
        }) ?? 0
        let firstOpen = next.exercises[targetIdx].sets.firstIndex(where: { !$0.done && !$0.skipped }) ?? 0
        next.phase = .lifting
        next.exerciseIdx = targetIdx
        next.setIdx = firstOpen
        next.restTargetSec = next.exercises[targetIdx].defaultRestSec
        next.restStartedAt = nil
        next.restEndAt = nil
        next.updatedAt = now
        return next
    }

    public static func reorderExercise(_ draft: ActiveWorkoutDraft, from idx: Int, direction: Int, now: Date = Date()) -> ActiveWorkoutDraft {
        var next = draft
        let target = idx + direction
        guard next.exercises.indices.contains(idx), next.exercises.indices.contains(target) else { return draft }
        let activeIdx = next.exerciseIdx
        next.exercises.swapAt(idx, target)
        if activeIdx == idx {
            next.exerciseIdx = target
        } else if activeIdx == target {
            next.exerciseIdx = idx
        }
        next.updatedAt = now
        return next
    }

    public static func swapCurrentExercise(
        _ draft: ActiveWorkoutDraft,
        newName: String,
        note: String = "",
        history: ExerciseHistorySnapshot? = nil,
        now: Date = Date()
    ) -> ActiveWorkoutDraft {
        let trimmed = String(newName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120))
        guard !trimmed.isEmpty, draft.exercises.indices.contains(draft.exerciseIdx) else { return draft }

        var next = draft
        var ex = next.exercises[next.exerciseIdx]
        let original = ex.substitutedFrom ?? ex.name
        ex.name = trimmed
        ex.substitutedFrom = trimmed.lowercased() == original.lowercased() ? nil : original
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedNote.isEmpty { ex.note = trimmedNote }
        ex.skipped = false

        for idx in ex.sets.indices where !ex.sets[idx].done {
            ex.sets[idx].skipped = false
            if let snap = history {
                let prev = snap.lastSets.indices.contains(idx) ? snap.lastSets[idx] : snap.lastSets.last
                if let pw = prev?.weightKg { ex.sets[idx].weightKg = RestParser.formatWeight(pw) }
                if let pr = prev?.reps { ex.sets[idx].reps = String(pr) }
                if let prevRir = prev?.rir {
                    ex.sets[idx].rir = String(prevRir)
                } else if let prevRpe = prev?.rpe {
                    ex.sets[idx].rir = String(max(0, Int((10.0 - prevRpe).rounded())))
                }
            }
        }
        next.exercises[next.exerciseIdx] = ex
        next.updatedAt = now
        return next
    }

    public static func revertSwap(_ draft: ActiveWorkoutDraft, now: Date = Date()) -> ActiveWorkoutDraft {
        var next = draft
        guard next.exercises.indices.contains(next.exerciseIdx),
              let original = next.exercises[next.exerciseIdx].substitutedFrom else { return draft }
        next.exercises[next.exerciseIdx].name = original
        next.exercises[next.exerciseIdx].substitutedFrom = nil
        next.exercises[next.exerciseIdx].note = ""
        next.updatedAt = now
        return next
    }

    public static func addExtraSet(_ draft: ActiveWorkoutDraft, now: Date = Date()) -> ActiveWorkoutDraft {
        var next = draft
        guard next.exercises.indices.contains(next.exerciseIdx) else { return draft }
        let ex = next.exercises[next.exerciseIdx]
        let last = ex.sets.last
        next.exercises[next.exerciseIdx].sets.append(
            ActiveSet(
                reps: last?.reps ?? RestParser.parseDefaultReps(ex.targetReps),
                weightKg: last?.weightKg ?? "",
                rir: last?.rir ?? ""
            )
        )
        next.updatedAt = now
        return next
    }

    public static func selectExercise(_ draft: ActiveWorkoutDraft, index: Int, now: Date = Date()) -> ActiveWorkoutDraft {
        guard draft.exercises.indices.contains(index) else { return draft }
        if draft.exercises[index].skipped {
            return restoreSkippedExercise(draft, at: index, now: now)
        }
        var next = draft
        let ex = next.exercises[index]
        let firstOpen = ex.sets.firstIndex(where: { !$0.done && !$0.skipped }) ?? max(0, ex.sets.count - 1)
        next.phase = .lifting
        next.exerciseIdx = index
        next.setIdx = firstOpen
        next.restTargetSec = ex.defaultRestSec
        next.restStartedAt = nil
        next.restEndAt = nil
        next.updatedAt = now
        return next
    }

    public static func buildWorkoutPayload(from draft: ActiveWorkoutDraft, now: Date = Date()) -> WorkoutCreateRequest? {
        var cleanExercises: [LoggedExercise] = []
        for ex in draft.exercises {
            let doneSets: [LoggedSet] = ex.sets.compactMap { s in
                guard s.done else { return nil }
                let w = RestParser.parseDecimalValue(s.weightKg).map { min(1000, max(0, $0)) }
                let r = Int(s.reps.trimmingCharacters(in: .whitespaces)).map { min(200, max(0, $0)) }
                let rir = Int(s.rir.trimmingCharacters(in: .whitespaces)).map { min(10, max(0, $0)) }
                let rest = s.restSec.map { min(3600, max(0, $0)) }
                if w == nil && r == nil && rir == nil && rest == nil { return nil }
                return LoggedSet(reps: r, weightKg: w, rpe: nil, rir: rir, restSec: rest)
            }
            let note = ex.note.trimmingCharacters(in: .whitespacesAndNewlines)
            if !doneSets.isEmpty {
                cleanExercises.append(
                    LoggedExercise(
                        name: ex.name,
                        sets: doneSets,
                        skipped: false,
                        substitutedFrom: ex.substitutedFrom,
                        note: note.isEmpty ? nil : note
                    )
                )
            } else if ex.skipped {
                cleanExercises.append(
                    LoggedExercise(
                        name: ex.name,
                        sets: [],
                        skipped: true,
                        substitutedFrom: ex.substitutedFrom,
                        note: note.isEmpty ? nil : note
                    )
                )
            }
        }
        guard !cleanExercises.isEmpty else { return nil }
        let durationMin = max(1, Int((now.timeIntervalSince(draft.startedAt) / 60.0).rounded()))
        let trimmedNotes = draft.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        return WorkoutCreateRequest(
            date: draft.date.isEmpty ? RestParser.todayISO(from: now) : draft.date,
            sessionName: draft.sessionName,
            exercises: cleanExercises,
            durationMin: durationMin,
            notes: trimmedNotes.isEmpty ? nil : trimmedNotes
        )
    }

    public static func suggestAlternatives(for exerciseName: String) -> [String] {
        let lower = exerciseName.lowercased()
        if lower.contains("incline") && (lower.contains("bench") || lower.contains("press")) {
            return ["Incline dumbbell press", "Incline machine press", "Cable fly", "Weighted push-up"]
        }
        if lower.contains("bench") || lower.contains("chest press") {
            return ["Dumbbell bench press", "Machine chest press", "Push-up", "Cable fly"]
        }
        if lower.contains("overhead") || lower.contains("ohp") || lower.contains("shoulder press") {
            return ["Dumbbell shoulder press", "Machine shoulder press", "Landmine press", "Arnold press"]
        }
        if lower.contains("squat") {
            return ["Leg press", "Hack squat", "Goblet squat", "Bulgarian split squat"]
        }
        if lower.contains("leg press") {
            return ["Barbell squat", "Hack squat", "Bulgarian split squat", "Walking lunge"]
        }
        if lower.contains("deadlift") || lower.contains("rdl") {
            return ["Dumbbell RDL", "Romanian deadlift", "Hip thrust", "Leg curl"]
        }
        if lower.contains("pulldown") || lower.contains("pull-up") || lower.contains("pullup") {
            return ["Lat pulldown", "Assisted pull-up", "Cable pullover", "Single-arm pulldown"]
        }
        if lower.contains("row") {
            return ["Seated cable row", "Chest supported row", "Single-arm dumbbell row", "Machine row"]
        }
        if lower.contains("curl") {
            return ["Dumbbell curl", "Cable curl", "Hammer curl", "Preacher curl"]
        }
        if lower.contains("tricep") || lower.contains("pushdown") || lower.contains("skull") {
            return ["Triceps pushdown", "Overhead cable extension", "Close-grip bench press", "Dips"]
        }
        if lower.contains("fly") {
            return ["Cable fly", "Pec deck machine", "Dumbbell fly", "Push-up"]
        }
        if lower.contains("lateral") {
            return ["Cable lateral raise", "Dumbbell lateral raise", "Machine lateral raise", "Upright row"]
        }
        if lower.contains("calf") {
            return ["Seated calf raise", "Standing calf raise", "Leg press calf raise"]
        }
        if lower.contains("hip thrust") {
            return ["Glute bridge", "Cable pull-through", "Romanian deadlift"]
        }
        return []
    }
}
