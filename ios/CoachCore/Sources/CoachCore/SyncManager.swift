import Foundation

public struct SyncResult: Equatable, Sendable {
    public let synced: Int
    public let remaining: Int
    public let lastError: String?

    public init(synced: Int, remaining: Int, lastError: String?) {
        self.synced = synced
        self.remaining = remaining
        self.lastError = lastError
    }
}

public actor OfflineSyncManager {
    private let store: SharedStore
    private var activeUsers = Set<String>()

    public init(store: SharedStore = .shared) {
        self.store = store
    }

    public func flush(userId: String, using client: WorkoutSubmitting) async -> SyncResult {
        guard !activeUsers.contains(userId) else {
            return SyncResult(synced: 0, remaining: store.loadPendingWorkouts(userId: userId).count, lastError: nil)
        }

        let initial = store.loadPendingWorkouts(userId: userId)
        guard !initial.isEmpty else {
            return SyncResult(synced: 0, remaining: 0, lastError: nil)
        }

        activeUsers.insert(userId)
        defer { activeUsers.remove(userId) }

        var synced = 0
        var lastError: String?

        for item in initial {
            do {
                _ = try await client.logWorkout(userId: userId, payload: item.payload)
                synced += 1
                let remaining = store.loadPendingWorkouts(userId: userId).filter { $0.id != item.id }
                store.savePendingWorkouts(remaining, userId: userId)
            } catch let error as CoachAPIError where error.isNetworkLike {
                lastError = error.errorDescription
                break
            } catch {
                let message = error.localizedDescription
                lastError = message
                let updated = store.loadPendingWorkouts(userId: userId).map { existing -> PendingWorkout in
                    guard existing.id == item.id else { return existing }
                    var copy = existing
                    copy.lastError = message
                    return copy
                }
                store.savePendingWorkouts(updated, userId: userId)
            }
        }

        return SyncResult(
            synced: synced,
            remaining: store.loadPendingWorkouts(userId: userId).count,
            lastError: lastError
        )
    }
}
