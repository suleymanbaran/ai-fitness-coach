import Foundation

public final class SharedStore: @unchecked Sendable {
    public static let appGroupID = "group.com.coach.fitness"
    public static let shared = SharedStore()

    private let rootURL: URL
    private let fm = FileManager.default
    private let queue = DispatchQueue(label: "com.coach.sharedstore", qos: .userInitiated)
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(rootURL: URL? = nil) {
        if let rootURL {
            self.rootURL = rootURL
        } else if let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Self.appGroupID) {
            self.rootURL = groupURL.appendingPathComponent("CoachData", isDirectory: true)
        } else {
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.rootURL = support.appendingPathComponent("CoachData", isDirectory: true)
        }

        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        self.encoder = enc

        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        self.decoder = dec

        try? FileManager.default.createDirectory(at: self.rootURL, withIntermediateDirectories: true)
    }

    private func fileURL(_ name: String) -> URL {
        rootURL.appendingPathComponent(name)
    }

    private func read<T: Decodable>(_ type: T.Type, from name: String) -> T? {
        queue.sync {
            let url = fileURL(name)
            guard let data = try? Data(contentsOf: url) else { return nil }
            return try? decoder.decode(type, from: data)
        }
    }

    private func write<T: Encodable>(_ value: T?, to name: String) {
        queue.sync {
            let url = fileURL(name)
            if let value {
                guard let data = try? encoder.encode(value) else { return }
                try? fm.createDirectory(at: rootURL, withIntermediateDirectories: true)
                try? data.write(to: url, options: .atomic)
            } else {
                try? fm.removeItem(at: url)
            }
        }
    }

    private func safeKey(_ userId: String) -> String {
        userId.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
    }

    // MARK: - Server Config

    public func loadConfig() -> ServerConfig {
        read(ServerConfig.self, from: "server_config.json") ?? ServerConfig()
    }

    public func saveConfig(_ config: ServerConfig) {
        write(config, to: "server_config.json")
    }

    // MARK: - Active Workout Draft (shared with Widget Extension / AppIntents)

    public func loadActiveDraft() -> ActiveWorkoutDraft? {
        read(ActiveWorkoutDraft.self, from: "active_workout_draft.json")
    }

    public func saveActiveDraft(_ draft: ActiveWorkoutDraft?) {
        write(draft, to: "active_workout_draft.json")
    }

    // MARK: - Pending Offline Workout Queue

    public func loadPendingWorkouts(userId: String) -> [PendingWorkout] {
        read([PendingWorkout].self, from: "pending_\(safeKey(userId)).json") ?? []
    }

    public func savePendingWorkouts(_ items: [PendingWorkout], userId: String) {
        write(items.isEmpty ? nil : items, to: "pending_\(safeKey(userId)).json")
    }

    @discardableResult
    public func enqueuePendingWorkout(userId: String, payload: WorkoutCreateRequest) -> PendingWorkout {
        let item = PendingWorkout(userId: userId, payload: payload)
        var list = loadPendingWorkouts(userId: userId)
        list.append(item)
        savePendingWorkouts(list, userId: userId)
        return item
    }

    public func removePendingWorkout(userId: String, id: String) {
        let list = loadPendingWorkouts(userId: userId).filter { $0.id != id }
        savePendingWorkouts(list, userId: userId)
    }

    // MARK: - Read Caches

    public func loadCachedUsers() -> [UserSummary] {
        read([UserSummary].self, from: "cache_users.json") ?? []
    }

    public func saveCachedUsers(_ users: [UserSummary]) {
        write(users, to: "cache_users.json")
    }

    public func loadTodaySession(userId: String) -> TodaySession? {
        read(TodaySession.self, from: "cache_today_\(safeKey(userId)).json")
    }

    public func saveTodaySession(_ session: TodaySession?, userId: String) {
        write(session, to: "cache_today_\(safeKey(userId)).json")
    }

    public func loadTemplates(userId: String) -> [WorkoutTemplate] {
        read([WorkoutTemplate].self, from: "cache_templates_\(safeKey(userId)).json") ?? []
    }

    public func saveTemplates(_ templates: [WorkoutTemplate], userId: String) {
        write(templates, to: "cache_templates_\(safeKey(userId)).json")
    }

    public func loadPrograms(userId: String) -> [Program] {
        read([Program].self, from: "cache_programs_\(safeKey(userId)).json") ?? []
    }

    public func savePrograms(_ programs: [Program], userId: String) {
        write(programs, to: "cache_programs_\(safeKey(userId)).json")
    }

    public func loadWorkouts(userId: String) -> [WorkoutOut] {
        read([WorkoutOut].self, from: "cache_workouts_\(safeKey(userId)).json") ?? []
    }

    public func saveWorkouts(_ workouts: [WorkoutOut], userId: String) {
        write(workouts, to: "cache_workouts_\(safeKey(userId)).json")
    }

    public func loadExerciseNames(userId: String) -> [String] {
        read([String].self, from: "cache_exercise_names_\(safeKey(userId)).json") ?? []
    }

    public func saveExerciseNames(_ names: [String], userId: String) {
        write(names, to: "cache_exercise_names_\(safeKey(userId)).json")
    }

    public func loadHistories(userId: String) -> [String: ExerciseHistorySnapshot] {
        read([String: ExerciseHistorySnapshot].self, from: "cache_histories_\(safeKey(userId)).json") ?? [:]
    }

    public func saveHistories(_ histories: [String: ExerciseHistorySnapshot], userId: String) {
        write(histories, to: "cache_histories_\(safeKey(userId)).json")
    }

    public func recordLocalHistory(userId: String, payload: WorkoutCreateRequest) {
        var existing = loadHistories(userId: userId)
        for ex in payload.exercises where !ex.skipped && !ex.sets.isEmpty {
            let key = ex.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !key.isEmpty else { continue }
            let prev = existing[key]
            let topWeight = ex.sets.compactMap(\.weightKg).max()
            let prWeight: Double?
            if let topWeight {
                prWeight = max(topWeight, prev?.prWeight ?? topWeight)
            } else {
                prWeight = prev?.prWeight
            }
            existing[key] = ExerciseHistorySnapshot(
                lastSets: ex.sets,
                lastDate: payload.date,
                lastTopWeight: topWeight ?? prev?.lastTopWeight,
                prWeight: prWeight
            )
        }
        saveHistories(existing, userId: userId)
    }

    // MARK: - Dashboard Read Caches (Biometrics, Nutrition, Cardio, Measurements)

    public func loadUserProfile(userId: String) -> UserProfile? {
        read(UserProfile.self, from: "cache_profile_\(safeKey(userId)).json")
    }

    public func saveUserProfile(_ profile: UserProfile?, userId: String) {
        write(profile, to: "cache_profile_\(safeKey(userId)).json")
    }

    public func loadDayMetrics(userId: String) -> [DayMetrics] {
        read([DayMetrics].self, from: "cache_days_\(safeKey(userId)).json") ?? []
    }

    public func saveDayMetrics(_ days: [DayMetrics], userId: String) {
        write(days, to: "cache_days_\(safeKey(userId)).json")
    }

    public func loadIntake(userId: String) -> [DayIntake] {
        read([DayIntake].self, from: "cache_intake_\(safeKey(userId)).json") ?? []
    }

    public func saveIntake(_ intake: [DayIntake], userId: String) {
        write(intake, to: "cache_intake_\(safeKey(userId)).json")
    }

    public func loadMeals(userId: String, date: String) -> [Meal] {
        read([Meal].self, from: "cache_meals_\(safeKey(userId))_\(safeKey(date)).json") ?? []
    }

    public func saveMeals(_ meals: [Meal], userId: String, date: String) {
        write(meals, to: "cache_meals_\(safeKey(userId))_\(safeKey(date)).json")
    }

    public func loadMealTemplates(userId: String) -> [MealTemplate] {
        read([MealTemplate].self, from: "cache_meal_templates_\(safeKey(userId)).json") ?? []
    }

    public func saveMealTemplates(_ templates: [MealTemplate], userId: String) {
        write(templates, to: "cache_meal_templates_\(safeKey(userId)).json")
    }

    public func loadRuns(userId: String) -> [RunOut] {
        read([RunOut].self, from: "cache_runs_\(safeKey(userId)).json") ?? []
    }

    public func saveRuns(_ runs: [RunOut], userId: String) {
        write(runs, to: "cache_runs_\(safeKey(userId)).json")
    }

    public func loadMeasurements(userId: String) -> [MeasurementOut] {
        read([MeasurementOut].self, from: "cache_measurements_\(safeKey(userId)).json") ?? []
    }

    public func saveMeasurements(_ items: [MeasurementOut], userId: String) {
        write(items, to: "cache_measurements_\(safeKey(userId)).json")
    }

    public func loadIntegrations(userId: String) -> [IntegrationStatus] {
        read([IntegrationStatus].self, from: "cache_integrations_\(safeKey(userId)).json") ?? []
    }

    public func saveIntegrations(_ items: [IntegrationStatus], userId: String) {
        write(items, to: "cache_integrations_\(safeKey(userId)).json")
    }
}
