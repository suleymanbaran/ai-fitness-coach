import CoachCore
import Foundation
import Network
import Observation
import UIKit

enum AppTab: Hashable {
    case today
    case workouts
    case nutrition
    case calendar
    case trends
}

@MainActor
@Observable
final class WorkoutViewModel {
    let store: SharedStore
    private let syncManager: OfflineSyncManager
    private let liveActivity = LiveActivityManager()
    private let pathMonitor = NWPathMonitor()
    private let monitorQueue = DispatchQueue(label: "com.coach.network")

    var selectedTab: AppTab = .today
    var showSettings = false

    var config: ServerConfig
    var users: [UserSummary]
    var userProfile: UserProfile?
    var dayMetrics: [DayMetrics]
    var intakeHistory: [DayIntake]
    var selectedMealDate: String
    var mealsForSelectedDate: [Meal]
    var mealTemplates: [MealTemplate]
    var runs: [RunOut]
    var measurements: [MeasurementOut]
    var integrations: [IntegrationStatus]

    var todaySession: TodaySession?
    var templates: [WorkoutTemplate]
    var activePrograms: [Program]
    var workouts: [WorkoutOut]
    var exerciseNames: [String]
    var histories: [String: ExerciseHistorySnapshot]
    var pendingWorkouts: [PendingWorkout]
    var draft: ActiveWorkoutDraft?

    var isOnline = true
    var isRefreshing = false
    var isSyncing = false
    var isSyncingWearables = false
    var wearableSyncMessage: String?
    var isSaving = false
    var muted = false
    var keepScreenAwake = true
    var bannerMessage: String?
    var errorMessage: String?
    var lastChimedRestEnd: Date?

    init(store: SharedStore = .shared) {
        self.store = store
        self.syncManager = OfflineSyncManager(store: store)

        let cfg = store.loadConfig()
        self.config = cfg
        let uid = cfg.selectedUserId
        let today = RestParser.todayISO()
        self.selectedMealDate = today
        self.users = store.loadCachedUsers()
        self.userProfile = store.loadUserProfile(userId: uid)
        self.dayMetrics = store.loadDayMetrics(userId: uid)
        self.intakeHistory = store.loadIntake(userId: uid)
        self.mealsForSelectedDate = store.loadMeals(userId: uid, date: today)
        self.mealTemplates = store.loadMealTemplates(userId: uid)
        self.runs = store.loadRuns(userId: uid)
        self.measurements = store.loadMeasurements(userId: uid)
        self.integrations = store.loadIntegrations(userId: uid)
        self.todaySession = store.loadTodaySession(userId: uid)
        self.templates = store.loadTemplates(userId: uid)
        self.activePrograms = store.loadPrograms(userId: uid)
        self.workouts = store.loadWorkouts(userId: uid)
        self.exerciseNames = store.loadExerciseNames(userId: uid)
        self.histories = store.loadHistories(userId: uid)
        self.pendingWorkouts = store.loadPendingWorkouts(userId: uid)
        self.draft = store.loadActiveDraft()

        startNetworkMonitor()
        applyIdleTimer()
    }

    var activeUserId: String {
        config.selectedUserId.isEmpty ? (users.first?.userId ?? "me") : config.selectedUserId
    }

    var activeTrainingProgram: Program? {
        activePrograms.first(where: { $0.kind == "training" })
    }

    var activeNutritionProgram: Program? {
        activePrograms.first(where: { $0.kind == "nutrition" })
    }

    var nutritionTargets: NutritionTargets {
        NutritionTargets.from(program: activeNutritionProgram)
    }

    var latestMetrics: DayMetrics? {
        userProfile?.days.last ?? dayMetrics.last
    }

    var eatenTodayKcal: Int {
        let today = RestParser.todayISO()
        if let entry = intakeHistory.first(where: { $0.date == today }) {
            return Int(entry.kcal.rounded())
        }
        if let cal = latestMetrics?.date == today ? latestMetrics?.caloriesKcal : nil {
            return Int(cal.rounded())
        }
        return 0
    }

    var programDays: [(index: Int, day: ProgramDay)] {
        guard let days = activeTrainingProgram?.payload.weeks?.first?.days else { return [] }
        return days.enumerated().compactMap { idx, day in
            guard day.dayType?.lowercased() != "rest", !(day.exercises ?? []).isEmpty else { return nil }
            return (idx, day)
        }
    }

    var liveActivitiesEnabled: Bool {
        liveActivity.areActivitiesEnabled
    }

    // MARK: - Lifecycle

    private func startNetworkMonitor() {
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor [weak self] in
                guard let self else { return }
                let wasOffline = !self.isOnline
                self.isOnline = online
                if online && (wasOffline || !self.pendingWorkouts.isEmpty) {
                    await self.syncPending()
                    if wasOffline {
                        await self.refreshAll(silent: true)
                    }
                }
            }
        }
        pathMonitor.start(queue: monitorQueue)
    }

    func handleSceneBecameActive() {
        let diskDraft = store.loadActiveDraft()
        if diskDraft != draft {
            draft = diskDraft
            applyIdleTimer()
            if let diskDraft {
                liveActivity.startOrUpdate(for: diskDraft)
            }
        }
        pendingWorkouts = store.loadPendingWorkouts(userId: activeUserId)
        if isOnline && !pendingWorkouts.isEmpty {
            Task { await syncPending() }
        }
    }

    func applyIdleTimer() {
        let shouldKeep = keepScreenAwake && (draft?.phase == .lifting || draft?.phase == .resting)
        UIApplication.shared.isIdleTimerDisabled = shouldKeep
    }

    // MARK: - Server Config & Data Sync

    func saveConfigAndConnect(baseURL: String, token: String) async -> Bool {
        var next = config
        next.baseURL = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        next.token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard next.isConfigured else {
            errorMessage = "Server URL and access token are required."
            return false
        }

        errorMessage = nil
        isRefreshing = true
        defer { isRefreshing = false }

        let client = CoachAPIClient(config: next)
        do {
            let fetchedUsers = try await client.fetchUsers()
            guard !fetchedUsers.isEmpty else {
                errorMessage = "No profiles found on this server."
                return false
            }
            if !fetchedUsers.contains(where: { $0.userId == next.selectedUserId }) {
                next.selectedUserId = fetchedUsers[0].userId
            }
            config = next
            users = fetchedUsers
            store.saveConfig(next)
            store.saveCachedUsers(fetchedUsers)
            loadCachedUserData()
            await refreshAll(silent: true)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func selectUser(_ userId: String) {
        config.selectedUserId = userId
        store.saveConfig(config)
        loadCachedUserData()
        Task { await refreshAll(silent: true) }
    }

    private func loadCachedUserData() {
        let uid = activeUserId
        userProfile = store.loadUserProfile(userId: uid)
        dayMetrics = store.loadDayMetrics(userId: uid)
        intakeHistory = store.loadIntake(userId: uid)
        mealsForSelectedDate = store.loadMeals(userId: uid, date: selectedMealDate)
        mealTemplates = store.loadMealTemplates(userId: uid)
        runs = store.loadRuns(userId: uid)
        measurements = store.loadMeasurements(userId: uid)
        integrations = store.loadIntegrations(userId: uid)
        todaySession = store.loadTodaySession(userId: uid)
        templates = store.loadTemplates(userId: uid)
        activePrograms = store.loadPrograms(userId: uid)
        workouts = store.loadWorkouts(userId: uid)
        exerciseNames = store.loadExerciseNames(userId: uid)
        histories = store.loadHistories(userId: uid)
        pendingWorkouts = store.loadPendingWorkouts(userId: uid)
    }

    func refreshAll(silent: Bool = false) async {
        guard config.isConfigured else { return }
        if !isOnline {
            if !silent { bannerMessage = "Offline mode: showing cached data." }
            return
        }
        isRefreshing = true
        if !silent { errorMessage = nil }
        defer { isRefreshing = false }

        let client = CoachAPIClient(config: config)
        let uid = activeUserId
        let mealDate = selectedMealDate

        async let profileTask = try? client.fetchUserProfile(userId: uid)
        async let daysTask = try? client.fetchDays(userId: uid, days: 365)
        async let intakeTask = try? client.fetchIntake(userId: uid, days: 365)
        async let mealsTask = try? client.fetchMeals(userId: uid, date: mealDate)
        async let mealTplTask = try? client.fetchMealTemplates(userId: uid)
        async let runsTask = try? client.fetchRuns(userId: uid, days: 365)
        async let measuresTask = try? client.fetchMeasurements(userId: uid, days: 90)
        async let integTask = try? client.fetchIntegrations(userId: uid)
        async let todayTask = try? client.fetchTodaySession(userId: uid)
        async let tplTask = try? client.fetchWorkoutTemplates(userId: uid)
        async let progTask = try? client.fetchActivePrograms(userId: uid)
        async let workTask = try? client.fetchWorkouts(userId: uid, days: 365)
        async let nameTask = try? client.fetchExerciseNames(userId: uid, days: 365)

        if let p = await profileTask {
            userProfile = p
            store.saveUserProfile(p, userId: uid)
        }
        if let d = await daysTask {
            dayMetrics = d
            store.saveDayMetrics(d, userId: uid)
        }
        if let i = await intakeTask {
            intakeHistory = i
            store.saveIntake(i, userId: uid)
        }
        if let m = await mealsTask, mealDate == selectedMealDate {
            mealsForSelectedDate = m
            store.saveMeals(m, userId: uid, date: mealDate)
        }
        if let mt = await mealTplTask {
            mealTemplates = mt
            store.saveMealTemplates(mt, userId: uid)
        }
        if let r = await runsTask {
            runs = r
            store.saveRuns(r, userId: uid)
        }
        if let ms = await measuresTask {
            measurements = ms
            store.saveMeasurements(ms, userId: uid)
        }
        if let ig = await integTask {
            integrations = ig
            store.saveIntegrations(ig, userId: uid)
        }
        if let today = await todayTask {
            todaySession = today
            store.saveTodaySession(today, userId: uid)
        }
        if let tpls = await tplTask {
            templates = tpls
            store.saveTemplates(tpls, userId: uid)
        }
        if let progs = await progTask {
            activePrograms = progs
            store.savePrograms(progs, userId: uid)
        }
        if let list = await workTask {
            workouts = list
            store.saveWorkouts(list, userId: uid)
        }
        if let names = await nameTask {
            exerciseNames = names
            store.saveExerciseNames(names, userId: uid)
        }
        await syncPending()
    }

    func syncWearables() async {
        guard config.isConfigured, isOnline, !isSyncingWearables else { return }
        isSyncingWearables = true
        wearableSyncMessage = nil
        defer { isSyncingWearables = false }

        let client = CoachAPIClient(config: config)
        do {
            let results = try await client.syncWearables(userId: activeUserId, days: 7)
            if results.isEmpty {
                wearableSyncMessage = "No connected wearables found."
            } else {
                wearableSyncMessage = results.map { r in
                    if let err = r.error { return "\(r.provider): \(err)" }
                    let runsText = r.runsNew > 0 ? " + \(r.runsNew) run\(r.runsNew > 1 ? "s" : "")" : ""
                    return "\(r.provider.capitalized): \(r.daysUpdated) days\(runsText)"
                }.joined(separator: " · ")
            }
            await refreshAll(silent: true)
            CoachHaptics.success()
        } catch {
            wearableSyncMessage = error.localizedDescription
            CoachHaptics.warning()
        }
    }

    // MARK: - Nutrition Actions

    func loadMeals(for date: String) async {
        selectedMealDate = date
        let uid = activeUserId
        mealsForSelectedDate = store.loadMeals(userId: uid, date: date)
        guard isOnline, config.isConfigured else { return }
        let client = CoachAPIClient(config: config)
        if let fresh = try? await client.fetchMeals(userId: uid, date: date), selectedMealDate == date {
            mealsForSelectedDate = fresh
            store.saveMeals(fresh, userId: uid, date: date)
        }
    }

    func computeMeal(items: [MealComputeItemInput]) async throws -> MealComputeOut {
        let client = CoachAPIClient(config: config)
        return try await client.computeMeal(userId: activeUserId, items: items)
    }

    func logMeal(_ payload: MealCreateRequest) async throws {
        let client = CoachAPIClient(config: config)
        let uid = activeUserId
        _ = try await client.logMeal(userId: uid, payload: payload)
        let targetDate = payload.date ?? selectedMealDate
        if let freshMeals = try? await client.fetchMeals(userId: uid, date: targetDate) {
            if targetDate == selectedMealDate { mealsForSelectedDate = freshMeals }
            store.saveMeals(freshMeals, userId: uid, date: targetDate)
        }
        if let freshIntake = try? await client.fetchIntake(userId: uid, days: 365) {
            intakeHistory = freshIntake
            store.saveIntake(freshIntake, userId: uid)
        }
        CoachHaptics.success()
    }

    func deleteMeal(_ mealId: Int) async {
        guard isOnline, config.isConfigured else { return }
        let client = CoachAPIClient(config: config)
        let uid = activeUserId
        do {
            try await client.deleteMeal(userId: uid, mealId: mealId)
            mealsForSelectedDate.removeAll { $0.id == mealId }
            store.saveMeals(mealsForSelectedDate, userId: uid, date: selectedMealDate)
            if let freshIntake = try? await client.fetchIntake(userId: uid, days: 365) {
                intakeHistory = freshIntake
                store.saveIntake(freshIntake, userId: uid)
            }
            CoachHaptics.selection()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func estimateMealPhoto(data: Data, mimeType: String = "image/jpeg") async throws -> PhotoEstimateOut {
        let client = CoachAPIClient(config: config)
        return try await client.photoMealEstimate(userId: activeUserId, imageData: data, mimeType: mimeType)
    }

    func logMealTemplate(_ template: MealTemplate, date: String, factor: Double = 1.0) async throws {
        let client = CoachAPIClient(config: config)
        let uid = activeUserId
        _ = try await client.logMealTemplate(userId: uid, name: template.name, date: date, factor: factor)
        await loadMeals(for: date)
        if let freshIntake = try? await client.fetchIntake(userId: uid, days: 365) {
            intakeHistory = freshIntake
            store.saveIntake(freshIntake, userId: uid)
        }
        CoachHaptics.success()
    }

    // MARK: - Measurements & Progression

    func saveMeasurement(date: String, weightKg: Double?, bodyFatPct: Double?, waistCm: Double?, notes: String?) async throws {
        let client = CoachAPIClient(config: config)
        let uid = activeUserId
        let payload = MeasurementUpsertRequest(weightKg: weightKg, bodyFatPct: bodyFatPct, waistCm: waistCm, notes: notes)
        _ = try await client.saveMeasurement(userId: uid, date: date, payload: payload)
        if let fresh = try? await client.fetchMeasurements(userId: uid, days: 90) {
            measurements = fresh
            store.saveMeasurements(fresh, userId: uid)
        }
        if let profile = try? await client.fetchUserProfile(userId: uid) {
            userProfile = profile
            store.saveUserProfile(profile, userId: uid)
        }
        CoachHaptics.success()
    }

    func fetchExerciseHistoryRows(name: String, days: Int = 90) async -> [ExerciseHistoryRow] {
        guard isOnline, config.isConfigured, !name.isEmpty else { return [] }
        let client = CoachAPIClient(config: config)
        return (try? await client.fetchExerciseHistory(userId: activeUserId, name: name, days: days, timeout: 10)) ?? []
    }

    // MARK: - Offline Workout Queue

    func syncPending() async {
        guard config.isConfigured, isOnline, !isSyncing else { return }
        let uid = activeUserId
        guard !store.loadPendingWorkouts(userId: uid).isEmpty else {
            pendingWorkouts = []
            return
        }

        isSyncing = true
        defer {
            isSyncing = false
            pendingWorkouts = store.loadPendingWorkouts(userId: uid)
        }

        let client = CoachAPIClient(config: config)
        let result = await syncManager.flush(userId: uid, using: client)
        if result.synced > 0 {
            bannerMessage = "Synced \(result.synced) workout\(result.synced > 1 ? "s" : "")."
            if let fresh = try? await client.fetchWorkouts(userId: uid, days: 365) {
                workouts = fresh
                store.saveWorkouts(fresh, userId: uid)
            }
        }
    }

    func removePending(_ id: String) {
        store.removePendingWorkout(userId: activeUserId, id: id)
        pendingWorkouts = store.loadPendingWorkouts(userId: activeUserId)
    }

    // MARK: - Active Workout Actions

    private func fetchHistoriesFast(for exercises: [LaunchExerciseSpec]) async -> [String: ExerciseHistorySnapshot] {
        var current = store.loadHistories(userId: activeUserId)
        guard isOnline, config.isConfigured else { return current }

        let client = CoachAPIClient(config: config)
        let uid = activeUserId
        let uniqueNames = Array(Set(exercises.map { $0.name.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }))

        await withTaskGroup(of: (String, ExerciseHistorySnapshot)?.self) { group in
            for name in uniqueNames {
                group.addTask {
                    guard let rows = try? await client.fetchExerciseHistory(userId: uid, name: name, days: 90, timeout: 2.5),
                          !rows.isEmpty else { return nil }
                    let exact = rows.filter { $0.exercise.lowercased() == name.lowercased() }
                    let pool = exact.isEmpty ? rows : exact
                    guard let last = pool.last else { return nil }
                    let pr = pool.compactMap(\.bestWeightKg).max()
                    return (
                        name.lowercased(),
                        ExerciseHistorySnapshot(
                            lastSets: last.sets,
                            lastDate: last.date,
                            lastTopWeight: last.bestWeightKg,
                            prWeight: pr
                        )
                    )
                }
            }
            for await result in group {
                if let (key, snap) = result {
                    current[key] = snap
                }
            }
        }
        store.saveHistories(current, userId: uid)
        histories = current
        return current
    }

    func startWorkout(_ spec: LaunchSpec) async {
        await RestNotificationManager.requestAuthorizationIfNeeded()
        errorMessage = nil
        bannerMessage = nil
        let mergedHistories = await fetchHistoriesFast(for: spec.exercises)
        let started = WorkoutEngine.startSession(userId: activeUserId, spec: spec, histories: mergedHistories)
        commitDraft(started)
        selectedTab = .workouts
        CoachHaptics.impact(.medium)
    }

    private func commitDraft(_ next: ActiveWorkoutDraft?, syncRestNotification: Bool = true) {
        draft = next
        store.saveActiveDraft(next)
        applyIdleTimer()

        guard let next else {
            RestNotificationManager.cancelRestNotification()
            liveActivity.endAll()
            return
        }

        liveActivity.startOrUpdate(for: next)

        if syncRestNotification {
            if next.phase == .resting, let endAt = next.restEndAt {
                let targetName = next.nextTarget.flatMap { next.exercises.indices.contains($0.exerciseIdx) ? next.exercises[$0.exerciseIdx].name : nil } ?? next.sessionName
                let targetLabel = next.nextTarget.map { "Set \($0.setIdx + 1)" } ?? "Finish"
                RestNotificationManager.scheduleRestEnd(at: endAt, exerciseName: targetName, nextLabel: targetLabel)
            } else {
                RestNotificationManager.cancelRestNotification()
            }
        }
    }

    func patchCurrentSet(weightKg: String? = nil, reps: String? = nil, rir: String? = nil) {
        guard var current = draft,
              current.exercises.indices.contains(current.exerciseIdx),
              current.exercises[current.exerciseIdx].sets.indices.contains(current.setIdx) else { return }
        if let weightKg {
            current.exercises[current.exerciseIdx].sets[current.setIdx].weightKg = RestParser.sanitizeDecimalInput(weightKg)
        }
        if let reps {
            current.exercises[current.exerciseIdx].sets[current.setIdx].reps = RestParser.sanitizeIntInput(reps)
        }
        if let rir {
            current.exercises[current.exerciseIdx].sets[current.setIdx].rir = rir
        }
        current.updatedAt = Date()
        commitDraft(current, syncRestNotification: false)
    }

    func patchSet(exerciseIdx: Int, setIdx: Int, weightKg: String, reps: String, rir: String) {
        guard var current = draft,
              current.exercises.indices.contains(exerciseIdx),
              current.exercises[exerciseIdx].sets.indices.contains(setIdx) else { return }
        current.exercises[exerciseIdx].sets[setIdx].weightKg = RestParser.sanitizeDecimalInput(weightKg)
        current.exercises[exerciseIdx].sets[setIdx].reps = RestParser.sanitizeIntInput(reps)
        current.exercises[exerciseIdx].sets[setIdx].rir = rir
        current.updatedAt = Date()
        commitDraft(current, syncRestNotification: false)
    }

    func stepWeight(_ delta: Double) {
        guard let currentSet = draft?.currentSet else { return }
        let base = RestParser.parseDecimalValue(currentSet.weightKg) ?? 0
        let next = max(0, ((base + delta) * 2).rounded() / 2)
        patchCurrentSet(weightKg: RestParser.formatWeight(next))
        CoachHaptics.selection()
    }

    func stepReps(_ delta: Int) {
        guard let currentSet = draft?.currentSet else { return }
        let base = Int(currentSet.reps) ?? 0
        let next = max(0, base + delta)
        patchCurrentSet(reps: String(next))
        CoachHaptics.selection()
    }

    func stepDefaultRest(_ deltaSec: Int) {
        guard let current = draft else { return }
        commitDraft(WorkoutEngine.stepDefaultRest(current, deltaSec: deltaSec), syncRestNotification: false)
        CoachHaptics.selection()
    }

    func resetDefaultRestToProgram() {
        guard let current = draft, let ex = current.currentExercise else { return }
        let inferred = RestParser.inferRestSec(name: ex.name, explicit: nil, weightGuidance: ex.weightGuidance)
        commitDraft(WorkoutEngine.setDefaultRest(current, seconds: inferred), syncRestNotification: false)
        CoachHaptics.selection()
    }

    func completeCurrentSet() {
        guard let current = draft else { return }
        lastChimedRestEnd = nil
        commitDraft(WorkoutEngine.completeCurrentSet(current))
        CoachHaptics.success()
    }

    func skipCurrentSet() {
        guard let current = draft else { return }
        commitDraft(WorkoutEngine.skipCurrentSet(current))
        CoachHaptics.impact(.light)
    }

    func finishRestAndAdvance() {
        guard let current = draft else { return }
        lastChimedRestEnd = nil
        commitDraft(WorkoutEngine.finishRestAndAdvance(current))
        CoachHaptics.impact(.medium)
    }

    func adjustRest(_ deltaSec: Int) {
        guard let current = draft else { return }
        let updated = WorkoutEngine.adjustRest(current, deltaSec: deltaSec)
        if let endAt = updated.restEndAt, endAt > Date() {
            lastChimedRestEnd = nil
        }
        commitDraft(updated)
        CoachHaptics.selection()
    }

    func checkForegroundRestChime(now: Date) {
        guard !muted,
              let draft,
              draft.phase == .resting,
              let endAt = draft.restEndAt else { return }
        let remaining = endAt.timeIntervalSince(now)
        if remaining <= 0 && remaining > -60 && lastChimedRestEnd != endAt {
            lastChimedRestEnd = endAt
            RestNotificationManager.playForegroundChime()
            CoachHaptics.warning()
        }
    }

    func skipCurrentExercise(reason: String) {
        guard let current = draft else { return }
        commitDraft(WorkoutEngine.skipCurrentExercise(current, reason: reason))
        CoachHaptics.impact(.medium)
    }

    func restoreSkippedExercise(at idx: Int) {
        guard let current = draft else { return }
        commitDraft(WorkoutEngine.restoreSkippedExercise(current, at: idx))
    }

    func moveCurrentExerciseLater() {
        guard let current = draft else { return }
        commitDraft(WorkoutEngine.moveCurrentExerciseLater(current))
        CoachHaptics.impact(.light)
    }

    func reorderExercise(from idx: Int, direction: Int) {
        guard let current = draft else { return }
        commitDraft(WorkoutEngine.reorderExercise(current, from: idx, direction: direction), syncRestNotification: false)
    }

    func swapCurrentExercise(newName: String, note: String) {
        guard let current = draft else { return }
        let snap = histories[newName.trimmingCharacters(in: .whitespaces).lowercased()]
        commitDraft(WorkoutEngine.swapCurrentExercise(current, newName: newName, note: note, history: snap), syncRestNotification: false)
        CoachHaptics.success()
    }

    func revertSwap() {
        guard let current = draft else { return }
        commitDraft(WorkoutEngine.revertSwap(current), syncRestNotification: false)
    }

    func addExtraSet() {
        guard let current = draft else { return }
        commitDraft(WorkoutEngine.addExtraSet(current), syncRestNotification: false)
    }

    func selectExercise(at idx: Int) {
        guard let current = draft else { return }
        commitDraft(WorkoutEngine.selectExercise(current, index: idx))
    }

    func goToSummary() {
        guard var current = draft else { return }
        current.phase = .summary
        current.restStartedAt = nil
        current.restEndAt = nil
        commitDraft(current)
    }

    func backToDeck() {
        guard var current = draft else { return }
        current.phase = .lifting
        commitDraft(current)
    }

    func updateNotes(_ notes: String) {
        guard var current = draft else { return }
        current.notes = notes
        commitDraft(current, syncRestNotification: false)
    }

    func toggleMute() {
        muted.toggle()
        if !muted {
            RestNotificationManager.playForegroundChime()
        }
    }

    func toggleKeepAwake() {
        keepScreenAwake.toggle()
        applyIdleTimer()
    }

    func saveWorkout() async {
        guard let current = draft else { return }
        guard let payload = WorkoutEngine.buildWorkoutPayload(from: current) else {
            errorMessage = "Complete at least one set or skip an exercise before saving."
            return
        }

        isSaving = true
        errorMessage = nil
        defer { isSaving = false }

        let uid = activeUserId
        let finishLocally: (Bool) -> Void = { [weak self] queued in
            guard let self else { return }
            self.store.recordLocalHistory(userId: uid, payload: payload)
            self.histories = self.store.loadHistories(userId: uid)
            self.pendingWorkouts = self.store.loadPendingWorkouts(userId: uid)
            self.commitDraft(nil)
            CoachHaptics.success()
            self.bannerMessage = queued
                ? "Saved offline. It will sync automatically when you're back online."
                : "Workout saved."
        }

        if !isOnline || !config.isConfigured {
            store.enqueuePendingWorkout(userId: uid, payload: payload)
            finishLocally(true)
            return
        }

        let client = CoachAPIClient(config: config)
        do {
            let saved = try await client.logWorkout(userId: uid, payload: payload)
            workouts.append(saved)
            store.saveWorkouts(workouts, userId: uid)
            finishLocally(false)
        } catch let error as CoachAPIError where error.isNetworkLike {
            store.enqueuePendingWorkout(userId: uid, payload: payload)
            finishLocally(true)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func discardWorkout() {
        errorMessage = nil
        commitDraft(nil)
        CoachHaptics.warning()
    }
}
