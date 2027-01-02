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
        self.name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Hareket"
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

    public init(weeks: [ProgramWeek]? = nil) {
        self.weeks = weeks
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.weeks = try c.decodeIfPresent([ProgramWeek].self, forKey: .weeks)
    }

    enum CodingKeys: String, CodingKey {
        case weeks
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
