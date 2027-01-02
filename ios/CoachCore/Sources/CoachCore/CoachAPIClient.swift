import Foundation

public enum CoachAPIError: Error, LocalizedError, Equatable, Sendable {
    case invalidURL
    case http(status: Int, detail: String)
    case network(String)
    case decoding(String)

    public var isNetworkLike: Bool {
        switch self {
        case .network:
            return true
        case .http(let status, _):
            return status >= 500
        case .invalidURL, .decoding:
            return false
        }
    }

    public var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid server URL. Use https://..."
        case .http(let status, let detail):
            if status == 401 { return "Invalid or missing access token." }
            return "Server error (\(status)): \(detail)"
        case .network(let message):
            return "Connection failed: \(message)"
        case .decoding(let message):
            return "Could not read server response: \(message)"
        }
    }
}

public protocol WorkoutSubmitting: Sendable {
    func logWorkout(userId: String, payload: WorkoutCreateRequest) async throws -> WorkoutOut
}

public final class CoachAPIClient: WorkoutSubmitting, @unchecked Sendable {
    private let config: ServerConfig
    private let session: URLSession
    private let decoder = JSONDecoder()
    private let encoder = JSONEncoder()

    public init(config: ServerConfig, session: URLSession = .shared) {
        self.config = config
        self.session = session
    }

    private func makeURL(path: String, queryItems: [URLQueryItem] = []) throws -> URL {
        let base = config.normalizedBaseURL
        guard !base.isEmpty, var components = URLComponents(string: base + path) else {
            throw CoachAPIError.invalidURL
        }
        if !queryItems.isEmpty {
            components.queryItems = queryItems
        }
        guard let url = components.url else { throw CoachAPIError.invalidURL }
        return url
    }

    private func buildRequest(
        method: String,
        path: String,
        queryItems: [URLQueryItem] = [],
        body: Data? = nil,
        contentType: String = "application/json",
        timeout: TimeInterval = 12
    ) throws -> URLRequest {
        let url = try makeURL(path: path, queryItems: queryItems)
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.httpMethod = method
        let token = config.token.trimmingCharacters(in: .whitespacesAndNewlines)
        if !token.isEmpty {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            req.httpBody = body
            req.setValue(contentType, forHTTPHeaderField: "Content-Type")
        }
        return req
    }

    private func performRaw(_ req: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch {
            throw CoachAPIError.network(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else {
            throw CoachAPIError.network("Invalid server response.")
        }
        if !(200...299).contains(http.statusCode) {
            let detail: String
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let raw = obj["detail"] {
                detail = String(describing: raw)
            } else {
                detail = HTTPURLResponse.localizedString(forStatusCode: http.statusCode)
            }
            throw CoachAPIError.http(status: http.statusCode, detail: detail)
        }
        return (data, http)
    }

    private func request<T: Decodable>(
        method: String = "GET",
        path: String,
        queryItems: [URLQueryItem] = [],
        body: Data? = nil,
        contentType: String = "application/json",
        timeout: TimeInterval = 12
    ) async throws -> T {
        let req = try buildRequest(
            method: method,
            path: path,
            queryItems: queryItems,
            body: body,
            contentType: contentType,
            timeout: timeout
        )
        let (data, _) = try await performRaw(req)
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw CoachAPIError.decoding(error.localizedDescription)
        }
    }

    private func requestNoContent(method: String, path: String) async throws {
        let req = try buildRequest(method: method, path: path)
        _ = try await performRaw(req)
    }

    // MARK: - Users, Biometrics & Wearables

    public func fetchUsers() async throws -> [UserSummary] {
        try await request(path: "/users")
    }

    public func fetchUserProfile(userId: String) async throws -> UserProfile {
        try await request(path: "/users/\(userId)")
    }

    public func fetchDays(userId: String, days: Int = 90) async throws -> [DayMetrics] {
        try await request(
            path: "/users/\(userId)/days",
            queryItems: [URLQueryItem(name: "days", value: String(days))]
        )
    }

    public func syncWearables(userId: String, days: Int = 7) async throws -> [SyncProviderResult] {
        try await request(
            method: "POST",
            path: "/users/\(userId)/sync",
            queryItems: [URLQueryItem(name: "days", value: String(days))],
            timeout: 30
        )
    }

    public func fetchIntegrations(userId: String) async throws -> [IntegrationStatus] {
        try await request(path: "/users/\(userId)/integrations")
    }

    // MARK: - Nutrition

    public func fetchMeals(userId: String, date: String) async throws -> [Meal] {
        try await request(
            path: "/users/\(userId)/meals",
            queryItems: [URLQueryItem(name: "day", value: date)]
        )
    }

    public func computeMeal(userId: String, items: [MealComputeItemInput]) async throws -> MealComputeOut {
        let body = try encoder.encode(["items": items])
        return try await request(
            method: "POST",
            path: "/users/\(userId)/meals/compute",
            body: body,
            timeout: 30
        )
    }

    public func logMeal(userId: String, payload: MealCreateRequest) async throws -> Meal {
        let body = try encoder.encode(payload)
        return try await request(method: "POST", path: "/users/\(userId)/meals", body: body)
    }

    public func deleteMeal(userId: String, mealId: Int) async throws {
        try await requestNoContent(method: "DELETE", path: "/users/\(userId)/meals/\(mealId)")
    }

    public func photoMealEstimate(userId: String, imageData: Data, mimeType: String = "image/jpeg") async throws -> PhotoEstimateOut {
        try await request(
            method: "POST",
            path: "/users/\(userId)/meals/photo",
            body: imageData,
            contentType: mimeType,
            timeout: 35
        )
    }

    public func fetchIntake(userId: String, days: Int = 365) async throws -> [DayIntake] {
        try await request(
            path: "/users/\(userId)/intake",
            queryItems: [URLQueryItem(name: "days", value: String(days))]
        )
    }

    public func fetchMealTemplates(userId: String) async throws -> [MealTemplate] {
        try await request(path: "/users/\(userId)/meal-templates")
    }

    public func logMealTemplate(userId: String, name: String, date: String?, factor: Double = 1.0) async throws -> Meal {
        var payload: [String: Any] = ["factor": factor]
        if let date { payload["date"] = date }
        let body = try JSONSerialization.data(withJSONObject: payload)
        let encodedName = name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? name
        return try await request(
            method: "POST",
            path: "/users/\(userId)/meal-templates/\(encodedName)/log",
            body: body
        )
    }

    // MARK: - Cardio & Measurements

    public func fetchRuns(userId: String, days: Int = 365) async throws -> [RunOut] {
        try await request(
            path: "/users/\(userId)/runs",
            queryItems: [URLQueryItem(name: "days", value: String(days))]
        )
    }

    public func fetchMeasurements(userId: String, days: Int = 90) async throws -> [MeasurementOut] {
        try await request(
            path: "/users/\(userId)/measurements",
            queryItems: [URLQueryItem(name: "days", value: String(days))]
        )
    }

    public func saveMeasurement(userId: String, date: String, payload: MeasurementUpsertRequest) async throws -> MeasurementOut {
        let body = try encoder.encode(payload)
        return try await request(method: "PUT", path: "/users/\(userId)/measurements/\(date)", body: body)
    }

    // MARK: - Workouts & Programs

    public func fetchTodaySession(userId: String) async throws -> TodaySession {
        try await request(path: "/users/\(userId)/session/today")
    }

    public func fetchActivePrograms(userId: String) async throws -> [Program] {
        try await request(
            path: "/users/\(userId)/programs",
            queryItems: [URLQueryItem(name: "status", value: "active")]
        )
    }

    public func fetchWorkoutTemplates(userId: String) async throws -> [WorkoutTemplate] {
        try await request(path: "/users/\(userId)/workout-templates")
    }

    public func fetchWorkouts(userId: String, days: Int = 365) async throws -> [WorkoutOut] {
        try await request(
            path: "/users/\(userId)/workouts",
            queryItems: [URLQueryItem(name: "days", value: String(days))]
        )
    }

    public func fetchExerciseNames(userId: String, days: Int = 365) async throws -> [String] {
        try await request(
            path: "/users/\(userId)/exercises",
            queryItems: [URLQueryItem(name: "days", value: String(days))]
        )
    }

    public func fetchExerciseHistory(
        userId: String,
        name: String,
        days: Int = 90,
        timeout: TimeInterval = 2.5
    ) async throws -> [ExerciseHistoryRow] {
        try await request(
            path: "/users/\(userId)/exercises/history",
            queryItems: [
                URLQueryItem(name: "name", value: name),
                URLQueryItem(name: "days", value: String(days)),
            ],
            timeout: timeout
        )
    }

    public func logWorkout(userId: String, payload: WorkoutCreateRequest) async throws -> WorkoutOut {
        let data = try encoder.encode(payload)
        return try await request(
            method: "POST",
            path: "/users/\(userId)/workouts",
            body: data,
            timeout: 15
        )
    }
}
