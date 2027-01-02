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
            return "Sunucu adresi geçersiz. https://... şeklinde kontrol et."
        case .http(let status, let detail):
            if status == 401 { return "Token geçersiz veya eksik." }
            return "Sunucu hatası (\(status)): \(detail)"
        case .network(let message):
            return "Bağlantı kurulamadı: \(message)"
        case .decoding(let message):
            return "Yanıt okunamadı: \(message)"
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

    private func request<T: Decodable>(
        method: String = "GET",
        path: String,
        queryItems: [URLQueryItem] = [],
        body: Data? = nil,
        timeout: TimeInterval = 10
    ) async throws -> T {
        let url = try makeURL(path: path, queryItems: queryItems)
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.httpMethod = method
        let token = config.token.trimmingCharacters(in: .whitespacesAndNewlines)
        if !token.isEmpty {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch {
            throw CoachAPIError.network(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw CoachAPIError.network("Geçersiz sunucu yanıtı.")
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

        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw CoachAPIError.decoding(error.localizedDescription)
        }
    }

    public func fetchUsers() async throws -> [UserSummary] {
        try await request(path: "/users")
    }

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

    public func fetchWorkouts(userId: String, days: Int = 90) async throws -> [WorkoutOut] {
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
