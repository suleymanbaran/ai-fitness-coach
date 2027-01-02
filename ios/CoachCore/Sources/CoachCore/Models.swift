import Foundation

public struct UserSummary: Codable, Equatable, Identifiable, Sendable {
    public let userId: String
    public let name: String
    public let goal: String

    public var id: String { userId }

    enum CodingKeys: String, CodingKey {
        case userId = "user_id"
        case name
        case goal
    }

    public init(userId: String, name: String, goal: String) {
        self.userId = userId
        self.name = name
        self.goal = goal
    }
}

public struct DayMetrics: Codable, Equatable, Identifiable, Sendable {
    public let date: String
    public let hrvMs: Double?
    public let sleepScore: Double?
    public let sleepMinutes: Double?
    public let restingHrBpm: Double?
    public let caloriesKcal: Double?
    public let steps: Int?
    public let activeKcal: Double?
    public let totalKcal: Double?
    public let sleepStages: [String: Double]?
    public let hrvBaselineMs: Double?
    public let sleepBaseline: Double?
    public let sleepMinutesBaseline: Double?
    public let restingHrBaselineBpm: Double?
    public let baselineDays: Int

    public var id: String { date }

    /// Same 0.9 margin factor as the web dashboard (web/src/calories.ts).
    public var adjustedTotalBurn: Int? {
        guard let totalKcal else { return nil }
        return Int((totalKcal * 0.9).rounded())
    }

    public var sleepHours: Double? {
        guard let sleepMinutes else { return nil }
        return sleepMinutes / 60.0
    }

    enum CodingKeys: String, CodingKey {
        case date
        case hrvMs = "hrv_ms"
        case sleepScore = "sleep_score"
        case sleepMinutes = "sleep_minutes"
        case restingHrBpm = "resting_hr_bpm"
        case caloriesKcal = "calories_kcal"
        case steps
        case activeKcal = "active_kcal"
        case totalKcal = "total_kcal"
        case sleepStages = "sleep_stages"
        case hrvBaselineMs = "hrv_baseline_ms"
        case sleepBaseline = "sleep_baseline"
        case sleepMinutesBaseline = "sleep_minutes_baseline"
        case restingHrBaselineBpm = "resting_hr_baseline_bpm"
        case baselineDays = "baseline_days"
    }

    public init(
        date: String,
        hrvMs: Double? = nil,
        sleepScore: Double? = nil,
        sleepMinutes: Double? = nil,
        restingHrBpm: Double? = nil,
        caloriesKcal: Double? = nil,
        steps: Int? = nil,
        activeKcal: Double? = nil,
        totalKcal: Double? = nil,
        sleepStages: [String: Double]? = nil,
        hrvBaselineMs: Double? = nil,
        sleepBaseline: Double? = nil,
        sleepMinutesBaseline: Double? = nil,
        restingHrBaselineBpm: Double? = nil,
        baselineDays: Int = 0
    ) {
        self.date = date
        self.hrvMs = hrvMs
        self.sleepScore = sleepScore
        self.sleepMinutes = sleepMinutes
        self.restingHrBpm = restingHrBpm
        self.caloriesKcal = caloriesKcal
        self.steps = steps
        self.activeKcal = activeKcal
        self.totalKcal = totalKcal
        self.sleepStages = sleepStages
        self.hrvBaselineMs = hrvBaselineMs
        self.sleepBaseline = sleepBaseline
        self.sleepMinutesBaseline = sleepMinutesBaseline
        self.restingHrBaselineBpm = restingHrBaselineBpm
        self.baselineDays = baselineDays
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.date = try c.decode(String.self, forKey: .date)
        self.hrvMs = try c.decodeIfPresent(Double.self, forKey: .hrvMs)
        self.sleepScore = try c.decodeIfPresent(Double.self, forKey: .sleepScore)
        self.sleepMinutes = try c.decodeIfPresent(Double.self, forKey: .sleepMinutes)
        self.restingHrBpm = try c.decodeIfPresent(Double.self, forKey: .restingHrBpm)
        self.caloriesKcal = try c.decodeIfPresent(Double.self, forKey: .caloriesKcal)
        if let intSteps = try? c.decodeIfPresent(Int.self, forKey: .steps) {
            self.steps = intSteps
        } else if let dblSteps = try? c.decodeIfPresent(Double.self, forKey: .steps) {
            self.steps = Int(dblSteps.rounded())
        } else {
            self.steps = nil
        }
        self.activeKcal = try c.decodeIfPresent(Double.self, forKey: .activeKcal)
        self.totalKcal = try c.decodeIfPresent(Double.self, forKey: .totalKcal)
        self.sleepStages = try c.decodeIfPresent([String: Double].self, forKey: .sleepStages)
        self.hrvBaselineMs = try c.decodeIfPresent(Double.self, forKey: .hrvBaselineMs)
        self.sleepBaseline = try c.decodeIfPresent(Double.self, forKey: .sleepBaseline)
        self.sleepMinutesBaseline = try c.decodeIfPresent(Double.self, forKey: .sleepMinutesBaseline)
        self.restingHrBaselineBpm = try c.decodeIfPresent(Double.self, forKey: .restingHrBaselineBpm)
        self.baselineDays = try c.decodeIfPresent(Int.self, forKey: .baselineDays) ?? 0
    }
}

public struct UserProfile: Codable, Equatable, Sendable {
    public let userId: String
    public let name: String
    public let age: Int?
    public let weightKg: Double?
    public let heightCm: Double?
    public let goal: String
    public let days: [DayMetrics]

    enum CodingKeys: String, CodingKey {
        case userId = "user_id"
        case name, age, goal, days
        case weightKg = "weight_kg"
        case heightCm = "height_cm"
    }

    public var estimatedBmr: Int? {
        guard let age, let weightKg, let heightCm else { return nil }
        return Int((10 * weightKg + 6.25 * heightCm - 5 * Double(age) + 5).rounded())
    }
}

// MARK: - Nutrition

public struct Meal: Codable, Equatable, Identifiable, Sendable {
    public let id: Int
    public let date: String
    public let meal: String
    public let description: String
    public let servings: Double
    public let kcal: Double
    public let proteinG: Double?
    public let carbsG: Double?
    public let fatG: Double?
    public let fiberG: Double?
    public let source: String

    enum CodingKeys: String, CodingKey {
        case id, date, meal, description, servings, kcal, source
        case proteinG = "protein_g"
        case carbsG = "carbs_g"
        case fatG = "fat_g"
        case fiberG = "fiber_g"
    }

    public init(
        id: Int,
        date: String,
        meal: String,
        description: String,
        servings: Double = 1.0,
        kcal: Double,
        proteinG: Double? = nil,
        carbsG: Double? = nil,
        fatG: Double? = nil,
        fiberG: Double? = nil,
        source: String = "manual"
    ) {
        self.id = id
        self.date = date
        self.meal = meal
        self.description = description
        self.servings = servings
        self.kcal = kcal
        self.proteinG = proteinG
        self.carbsG = carbsG
        self.fatG = fatG
        self.fiberG = fiberG
        self.source = source
    }
}

public struct MealCreateRequest: Codable, Equatable, Sendable {
    public let date: String?
    public let meal: String
    public let description: String
    public let servings: Double
    public let kcal: Int
    public let proteinG: Double?
    public let carbsG: Double?
    public let fatG: Double?
    public let fiberG: Double?

    enum CodingKeys: String, CodingKey {
        case date, meal, description, servings, kcal
        case proteinG = "protein_g"
        case carbsG = "carbs_g"
        case fatG = "fat_g"
        case fiberG = "fiber_g"
    }

    public init(
        date: String? = nil,
        meal: String,
        description: String,
        servings: Double = 1.0,
        kcal: Int,
        proteinG: Double? = nil,
        carbsG: Double? = nil,
        fatG: Double? = nil,
        fiberG: Double? = nil
    ) {
        self.date = date
        self.meal = meal
        self.description = description
        self.servings = servings
        self.kcal = kcal
        self.proteinG = proteinG
        self.carbsG = carbsG
        self.fatG = fatG
        self.fiberG = fiberG
    }
}

public struct MealComputeItemInput: Codable, Equatable, Sendable {
    public let name: String
    public let grams: Double

    public init(name: String, grams: Double) {
        self.name = name
        self.grams = grams
    }
}

public struct ResolvedFoodItem: Codable, Equatable, Identifiable, Sendable {
    public var id: String { "\(name)-\(grams)-\(kcal)" }
    public let name: String
    public let grams: Double
    public let kcal: Double
    public let proteinG: Double?
    public let carbsG: Double?
    public let fatG: Double?
    public let fiberG: Double?
    public let source: String

    enum CodingKeys: String, CodingKey {
        case name, grams, kcal, source
        case proteinG = "protein_g"
        case carbsG = "carbs_g"
        case fatG = "fat_g"
        case fiberG = "fiber_g"
    }
}

public struct MealComputeOut: Codable, Equatable, Sendable {
    public let items: [ResolvedFoodItem]
    public let totalKcal: Double
    public let totalProteinG: Double
    public let totalCarbsG: Double
    public let totalFatG: Double
    public let totalFiberG: Double?

    enum CodingKeys: String, CodingKey {
        case items
        case totalKcal = "total_kcal"
        case totalProteinG = "total_protein_g"
        case totalCarbsG = "total_carbs_g"
        case totalFatG = "total_fat_g"
        case totalFiberG = "total_fiber_g"
    }
}

public struct PhotoEstimateItem: Codable, Equatable, Sendable {
    public var name: String
    public var grams: Double
    public var kcal: Double
    public var proteinG: Double?
    public var carbsG: Double?
    public var fatG: Double?
    public var fiberG: Double?

    enum CodingKeys: String, CodingKey {
        case name, grams, kcal
        case proteinG = "protein_g"
        case carbsG = "carbs_g"
        case fatG = "fat_g"
        case fiberG = "fiber_g"
    }
}

public struct PhotoEstimateOut: Codable, Equatable, Sendable {
    public let items: [PhotoEstimateItem]
    public let uncertainty: String
}

public struct DayIntake: Codable, Equatable, Identifiable, Sendable {
    public let date: String
    public let kcal: Double
    public let proteinG: Double?
    public let carbsG: Double?
    public let fatG: Double?
    public let fiberG: Double?
    public let entries: Int

    public var id: String { date }

    enum CodingKeys: String, CodingKey {
        case date, kcal, entries
        case proteinG = "protein_g"
        case carbsG = "carbs_g"
        case fatG = "fat_g"
        case fiberG = "fiber_g"
    }

    public init(
        date: String,
        kcal: Double,
        proteinG: Double? = nil,
        carbsG: Double? = nil,
        fatG: Double? = nil,
        fiberG: Double? = nil,
        entries: Int = 0
    ) {
        self.date = date
        self.kcal = kcal
        self.proteinG = proteinG
        self.carbsG = carbsG
        self.fatG = fatG
        self.fiberG = fiberG
        self.entries = entries
    }
}

public struct MealTemplateItem: Codable, Equatable, Sendable {
    public let description: String
    public let servings: Double
    public let kcal: Double
    public let proteinG: Double?
    public let carbsG: Double?
    public let fatG: Double?
    public let fiberG: Double?

    enum CodingKeys: String, CodingKey {
        case description, servings, kcal
        case proteinG = "protein_g"
        case carbsG = "carbs_g"
        case fatG = "fat_g"
        case fiberG = "fiber_g"
    }
}

public struct MealTemplate: Codable, Equatable, Identifiable, Sendable {
    public let id: Int
    public let name: String
    public let meal: String
    public let items: [MealTemplateItem]
    public let totalKcal: Double

    enum CodingKeys: String, CodingKey {
        case id, name, meal, items
        case totalKcal = "total_kcal"
    }
}

// MARK: - Cardio, Measurements & Integrations

public struct RunOut: Codable, Equatable, Identifiable, Sendable {
    public let id: Int
    public let date: String
    public let distanceKm: Double
    public let durationMin: Double
    public let avgHrBpm: Int?
    public let source: String
    public let notes: String?
    public let paceMinPerKm: Double
    public let est5kMin: Double

    enum CodingKeys: String, CodingKey {
        case id, date, source, notes
        case distanceKm = "distance_km"
        case durationMin = "duration_min"
        case avgHrBpm = "avg_hr_bpm"
        case paceMinPerKm = "pace_min_per_km"
        case est5kMin = "est_5k_min"
    }

    public init(
        id: Int,
        date: String,
        distanceKm: Double,
        durationMin: Double,
        avgHrBpm: Int? = nil,
        source: String = "manual",
        notes: String? = nil,
        paceMinPerKm: Double,
        est5kMin: Double
    ) {
        self.id = id
        self.date = date
        self.distanceKm = distanceKm
        self.durationMin = durationMin
        self.avgHrBpm = avgHrBpm
        self.source = source
        self.notes = notes
        self.paceMinPerKm = paceMinPerKm
        self.est5kMin = est5kMin
    }
}

public struct MeasurementOut: Codable, Equatable, Identifiable, Sendable {
    public let date: String
    public let weightKg: Double?
    public let bodyFatPct: Double?
    public let waistCm: Double?
    public let chestCm: Double?
    public let armCm: Double?
    public let thighCm: Double?
    public let source: String
    public let notes: String?

    public var id: String { date }

    enum CodingKeys: String, CodingKey {
        case date, source, notes
        case weightKg = "weight_kg"
        case bodyFatPct = "body_fat_pct"
        case waistCm = "waist_cm"
        case chestCm = "chest_cm"
        case armCm = "arm_cm"
        case thighCm = "thigh_cm"
    }
}

public struct MeasurementUpsertRequest: Codable, Equatable, Sendable {
    public let weightKg: Double?
    public let bodyFatPct: Double?
    public let waistCm: Double?
    public let notes: String?

    enum CodingKeys: String, CodingKey {
        case weightKg = "weight_kg"
        case bodyFatPct = "body_fat_pct"
        case waistCm = "waist_cm"
        case notes
    }

    public init(weightKg: Double? = nil, bodyFatPct: Double? = nil, waistCm: Double? = nil, notes: String? = nil) {
        self.weightKg = weightKg
        self.bodyFatPct = bodyFatPct
        self.waistCm = waistCm
        self.notes = notes
    }
}

public struct IntegrationStatus: Codable, Equatable, Identifiable, Sendable {
    public let provider: String
    public let configured: Bool
    public let connected: Bool
    public let lastSyncedAt: String?
    public let lastError: String?

    public var id: String { provider }

    enum CodingKeys: String, CodingKey {
        case provider, configured, connected
        case lastSyncedAt = "last_synced_at"
        case lastError = "last_error"
    }
}

public struct SyncProviderResult: Codable, Equatable, Sendable {
    public let provider: String
    public let daysUpdated: Int
    public let error: String?
    public let reconnect: Bool
    public let runsNew: Int

    enum CodingKeys: String, CodingKey {
        case provider, error, reconnect
        case daysUpdated = "days_updated"
        case runsNew = "runs_new"
    }
}

// MARK: - Training Programs & Workouts

public struct PlannedExercise: Codable, Equatable, Sendable {
    public let name: String
    public let sets: Int
    public let reps: String
    public let weightGuidance: String?
    public let rpeTarget: String?
    public let restSec: Int?

    enum CodingKeys: String, CodingKey {
        case name, sets, reps
        case weightGuidance = "weight_guidance"
        case rpeTarget = "rpe_target"
        case restSec = "rest_sec"
    }

    public init(
        name: String,
        sets: Int,
        reps: String,
        weightGuidance: String? = nil,
        rpeTarget: String? = nil,
        restSec: Int? = nil
    ) {
        self.name = name
        self.sets = sets
        self.reps = reps
        self.weightGuidance = weightGuidance
        self.rpeTarget = rpeTarget
        self.restSec = restSec
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Exercise"
        self.sets = try c.decodeIfPresent(Int.self, forKey: .sets) ?? 3
        self.reps = try c.decodeIfPresent(String.self, forKey: .reps) ?? "8"
        self.weightGuidance = try c.decodeIfPresent(String.self, forKey: .weightGuidance)
        self.rpeTarget = try c.decodeIfPresent(String.self, forKey: .rpeTarget)
        self.restSec = try c.decodeIfPresent(Int.self, forKey: .restSec)
    }
}

public struct TodaySession: Codable, Equatable, Sendable {
    public let programId: Int?
    public let text: String
    public let sessionName: String?
    public let dayType: String?
    public let cardio: String?
    public let exercises: [PlannedExercise]?

    enum CodingKeys: String, CodingKey {
        case programId = "program_id"
        case text
        case sessionName = "session_name"
        case dayType = "day_type"
        case cardio
        case exercises
    }

    public init(
        programId: Int?,
        text: String,
        sessionName: String? = nil,
        dayType: String? = nil,
        cardio: String? = nil,
        exercises: [PlannedExercise]? = nil
    ) {
        self.programId = programId
        self.text = text
        self.sessionName = sessionName
        self.dayType = dayType
        self.cardio = cardio
        self.exercises = exercises
    }
}

public struct ProgramDay: Codable, Equatable, Sendable {
    public let name: String?
    public let focus: String?
    public let dayType: String?
    public let cardio: String?
    public let exercises: [PlannedExercise]?

    enum CodingKeys: String, CodingKey {
        case name, focus, cardio, exercises
        case dayType = "day_type"
    }

    public init(
        name: String? = nil,
        focus: String? = nil,
        dayType: String? = nil,
        cardio: String? = nil,
        exercises: [PlannedExercise]? = nil
    ) {
        self.name = name
        self.focus = focus
        self.dayType = dayType
        self.cardio = cardio
        self.exercises = exercises
    }
}

public struct ProgramWeek: Codable, Equatable, Sendable {
    public let focus: String?
    public let days: [ProgramDay]?

    public init(focus: String? = nil, days: [ProgramDay]? = nil) {
        self.focus = focus
        self.days = days
    }
}

public struct ProgramPayload: Codable, Equatable, Sendable {
    public let weeks: [ProgramWeek]?
    public let targetKcal: Double?
    public let proteinG: Double?
    public let carbsG: Double?
    public let fatG: Double?
    public let fiberG: Double?

    public init(
        weeks: [ProgramWeek]? = nil,
        targetKcal: Double? = nil,
        proteinG: Double? = nil,
        carbsG: Double? = nil,
        fatG: Double? = nil,
        fiberG: Double? = nil
    ) {
        self.weeks = weeks
        self.targetKcal = targetKcal
        self.proteinG = proteinG
        self.carbsG = carbsG
        self.fatG = fatG
        self.fiberG = fiberG
    }

    enum CodingKeys: String, CodingKey {
        case weeks
        case targetKcal = "target_kcal"
        case proteinG = "protein_g"
        case carbsG = "carbs_g"
        case fatG = "fat_g"
        case fiberG = "fiber_g"
    }
}

public struct Program: Codable, Equatable, Identifiable, Sendable {
    public let id: Int
    public let kind: String
    public let status: String
    public let version: Int
    public let name: String
    public let summary: String
    public let rationale: String?
    public let payload: ProgramPayload

    public init(
        id: Int,
        kind: String,
        status: String,
        version: Int,
        name: String,
        summary: String,
        rationale: String? = nil,
        payload: ProgramPayload
    ) {
        self.id = id
        self.kind = kind
        self.status = status
        self.version = version
        self.name = name
        self.summary = summary
        self.rationale = rationale
        self.payload = payload
    }
}

public struct NutritionTargets: Equatable, Sendable {
    public let kcal: Int?
    public let proteinG: Int?
    public let carbsG: Int?
    public let fatG: Int?
    public let fiberG: Int?

    public init(kcal: Int? = nil, proteinG: Int? = nil, carbsG: Int? = nil, fatG: Int? = nil, fiberG: Int? = nil) {
        self.kcal = kcal
        self.proteinG = proteinG
        self.carbsG = carbsG
        self.fatG = fatG
        self.fiberG = fiberG
    }

    public static func from(program: Program?) -> NutritionTargets {
        guard let p = program?.payload else { return NutritionTargets() }
        return NutritionTargets(
            kcal: p.targetKcal.map { Int($0.rounded()) },
            proteinG: p.proteinG.map { Int($0.rounded()) },
            carbsG: p.carbsG.map { Int($0.rounded()) },
            fatG: p.fatG.map { Int($0.rounded()) },
            fiberG: p.fiberG.map { Int($0.rounded()) }
        )
    }
}

public struct WorkoutTemplateExercise: Codable, Equatable, Sendable {
    public let name: String
    public let sets: Int
    public let reps: String
    public let weightKg: Double?
    public let rpeTarget: String?
    public let restSec: Int?

    enum CodingKeys: String, CodingKey {
        case name, sets, reps
        case weightKg = "weight_kg"
        case rpeTarget = "rpe_target"
        case restSec = "rest_sec"
    }

    public init(
        name: String,
        sets: Int,
        reps: String,
        weightKg: Double? = nil,
        rpeTarget: String? = nil,
        restSec: Int? = nil
    ) {
        self.name = name
        self.sets = sets
        self.reps = reps
        self.weightKg = weightKg
        self.rpeTarget = rpeTarget
        self.restSec = restSec
    }
}

public struct WorkoutTemplate: Codable, Equatable, Identifiable, Sendable {
    public let id: Int
    public let name: String
    public let exercises: [WorkoutTemplateExercise]

    public init(id: Int, name: String, exercises: [WorkoutTemplateExercise]) {
        self.id = id
        self.name = name
        self.exercises = exercises
    }
}

public struct LoggedSet: Codable, Equatable, Sendable {
    public var reps: Int?
    public var weightKg: Double?
    public var rpe: Double?
    public var rir: Int?
    public var restSec: Int?

    enum CodingKeys: String, CodingKey {
        case reps
        case weightKg = "weight_kg"
        case rpe
        case rir
        case restSec = "rest_sec"
    }

    public init(
        reps: Int? = nil,
        weightKg: Double? = nil,
        rpe: Double? = nil,
        rir: Int? = nil,
        restSec: Int? = nil
    ) {
        self.reps = reps
        self.weightKg = weightKg
        self.rpe = rpe
        self.rir = rir
        self.restSec = restSec
    }
}

public struct LoggedExercise: Codable, Equatable, Sendable {
    public var name: String
    public var sets: [LoggedSet]
    public var skipped: Bool
    public var substitutedFrom: String?
    public var note: String?

    enum CodingKeys: String, CodingKey {
        case name, sets, skipped, note
        case substitutedFrom = "substituted_from"
    }

    public init(
        name: String,
        sets: [LoggedSet],
        skipped: Bool = false,
        substitutedFrom: String? = nil,
        note: String? = nil
    ) {
        self.name = name
        self.sets = sets
        self.skipped = skipped
        self.substitutedFrom = substitutedFrom
        self.note = note
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.name = try c.decode(String.self, forKey: .name)
        self.sets = try c.decodeIfPresent([LoggedSet].self, forKey: .sets) ?? []
        self.skipped = try c.decodeIfPresent(Bool.self, forKey: .skipped) ?? false
        self.substitutedFrom = try c.decodeIfPresent(String.self, forKey: .substitutedFrom)
        self.note = try c.decodeIfPresent(String.self, forKey: .note)
    }
}

public struct WorkoutCreateRequest: Codable, Equatable, Sendable {
    public let date: String
    public let sessionName: String
    public let exercises: [LoggedExercise]
    public let durationMin: Int?
    public let notes: String?

    enum CodingKeys: String, CodingKey {
        case date
        case sessionName = "session_name"
        case exercises
        case durationMin = "duration_min"
        case notes
    }

    public init(
        date: String,
        sessionName: String,
        exercises: [LoggedExercise],
        durationMin: Int? = nil,
        notes: String? = nil
    ) {
        self.date = date
        self.sessionName = sessionName
        self.exercises = exercises
        self.durationMin = durationMin
        self.notes = notes
    }
}

public struct WorkoutOut: Codable, Equatable, Identifiable, Sendable {
    public let id: Int
    public let date: String
    public let programId: Int?
    public let sessionName: String
    public let exercises: [LoggedExercise]
    public let durationMin: Int?
    public let notes: String?

    enum CodingKeys: String, CodingKey {
        case id, date, exercises, notes
        case programId = "program_id"
        case sessionName = "session_name"
        case durationMin = "duration_min"
    }

    public var totalVolumeKg: Double {
        exercises.reduce(0) { sum, ex in
            guard !ex.skipped else { return sum }
            return sum + ex.sets.reduce(0) { setSum, s in
                guard let w = s.weightKg, let r = s.reps, w > 0, r > 0 else { return setSum }
                return setSum + (w * Double(r))
            }
        }
    }

    public var totalSetsCount: Int {
        exercises.reduce(0) { $0 + ($1.skipped && $1.sets.isEmpty ? 0 : $1.sets.count) }
    }

    public var averageRir: Double? {
        var values: [Double] = []
        for ex in exercises where !ex.skipped {
            for s in ex.sets {
                if let rir = s.rir {
                    values.append(Double(rir))
                } else if let rpe = s.rpe {
                    values.append(10.0 - rpe)
                }
            }
        }
        guard !values.isEmpty else { return nil }
        let avg = values.reduce(0, +) / Double(values.count)
        return (avg * 10).rounded() / 10
    }
}

public struct ExerciseHistoryRow: Codable, Equatable, Sendable {
    public let date: String
    public let sessionName: String
    public let exercise: String
    public let sets: [LoggedSet]
    public let bestWeightKg: Double?
    public let totalReps: Int
    public let volumeKg: Double
    public let est1rmKg: Double?
    public let avgRir: Double?

    enum CodingKeys: String, CodingKey {
        case date, exercise, sets
        case sessionName = "session_name"
        case bestWeightKg = "best_weight_kg"
        case totalReps = "total_reps"
        case volumeKg = "volume_kg"
        case est1rmKg = "est_1rm_kg"
        case avgRir = "avg_rir"
    }
}

public struct ExerciseHistorySnapshot: Codable, Equatable, Sendable {
    public let lastSets: [LoggedSet]
    public let lastDate: String
    public let lastTopWeight: Double?
    public let prWeight: Double?

    public init(lastSets: [LoggedSet], lastDate: String, lastTopWeight: Double?, prWeight: Double?) {
        self.lastSets = lastSets
        self.lastDate = lastDate
        self.lastTopWeight = lastTopWeight
        self.prWeight = prWeight
    }
}

public struct ServerConfig: Codable, Equatable, Sendable {
    public var baseURL: String
    public var token: String
    public var selectedUserId: String

    public init(baseURL: String = "", token: String = "", selectedUserId: String = "me") {
        self.baseURL = baseURL
        self.token = token
        self.selectedUserId = selectedUserId
    }

    public var isConfigured: Bool {
        !normalizedBaseURL.isEmpty && !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public var normalizedBaseURL: String {
        var trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        if !trimmed.isEmpty && !trimmed.hasPrefix("http://") && !trimmed.hasPrefix("https://") {
            trimmed = "https://" + trimmed
        }
        return trimmed
    }
}

// MARK: - Calendar Helper (mirrors web/src/pages/CalendarPage.tsx)

public enum CalendarHelper {
    private static let trMonths = ["oca", "şub", "mar", "nis", "may", "haz", "tem", "ağu", "eyl", "eki", "kas", "ara"]
    private static let enMonths = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
    private static let dayMonthRegex = try! NSRegularExpression(
        pattern: #"(\d{1,2})\s+([a-zçğıöşü]{3,9})"#,
        options: [.caseInsensitive]
    )
    private static let monthDayRegex = try! NSRegularExpression(
        pattern: #"([a-zçğıöşü]{3,9})\.?\s+(\d{1,2})"#,
        options: [.caseInsensitive]
    )

    public static func parsePlanDate(_ name: String?) -> (month: Int, day: Int)? {
        guard let name, !name.isEmpty else { return nil }
        let s = name.lowercased()
        let range = NSRange(s.startIndex..<s.endIndex, in: s)

        func monthIndex(_ token: String) -> Int? {
            let prefix = String(token.prefix(3))
            if let i = trMonths.firstIndex(of: prefix) { return i + 1 }
            if let i = enMonths.firstIndex(of: prefix) { return i + 1 }
            return nil
        }

        if let m = dayMonthRegex.firstMatch(in: s, range: range),
           let dr = Range(m.range(at: 1), in: s),
           let mr = Range(m.range(at: 2), in: s),
           let day = Int(s[dr]),
           let month = monthIndex(String(s[mr])) {
            return (month, day)
        }
        if let m = monthDayRegex.firstMatch(in: s, range: range),
           let mr = Range(m.range(at: 1), in: s),
           let dr = Range(m.range(at: 2), in: s),
           let month = monthIndex(String(s[mr])),
           let day = Int(s[dr]) {
            return (month, day)
        }
        return nil
    }

    public static func planDay(for date: Date, in planDays: [ProgramDay], calendar: Calendar = .current) -> ProgramDay? {
        guard planDays.count == 7 else { return nil }
        let parsed = planDays.map { parsePlanDate($0.name) }
        let hasDates = parsed.contains { $0 != nil }
        if hasDates {
            let comps = calendar.dateComponents([.month, .day], from: date)
            guard let m = comps.month, let d = comps.day else { return nil }
            if let idx = parsed.firstIndex(where: { $0?.month == m && $0?.day == d }) {
                return planDays[idx]
            }
            return nil
        }
        let weekday = calendar.component(.weekday, from: date) // 1 = Sun ... 7 = Sat
        let mondayZeroIdx = (weekday + 5) % 7
        return planDays.indices.contains(mondayZeroIdx) ? planDays[mondayZeroIdx] : nil
    }
}
