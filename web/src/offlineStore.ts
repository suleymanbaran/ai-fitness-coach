import { ApiError, UserSummary, api } from "./api";

export const OFFLINE_QUEUE_EVENT = "offline-queue-changed";
export const OFFLINE_SYNCED_EVENT = "offline-workouts-synced";

const USERS_CACHE_KEY = "coach_cache_users";
const historyCacheKey = (userId: string) => `coach_cache_history_${userId}`;
const pendingQueueKey = (userId: string) => `coach_pending_workouts_${userId}`;

export interface CachedExerciseHistory {
  lastSets: { reps?: number | null; weight_kg?: number | null; rir?: number | null; rpe?: number | null }[];
  lastDate: string;
  lastTopWeight: number | null;
  prWeight: number | null;
}

export interface PendingWorkoutSet {
  reps?: number;
  weight_kg?: number;
  rir?: number;
  rest_sec?: number;
}

export interface PendingWorkoutExercise {
  name: string;
  sets: PendingWorkoutSet[];
  skipped?: boolean;
  substituted_from?: string;
  note?: string;
}

export interface PendingWorkoutPayload {
  date: string;
  session_name: string;
  exercises: PendingWorkoutExercise[];
  duration_min: number | null;
  notes: string | null;
}

export interface PendingWorkout {
  id: string;
  userId: string;
  createdAt: number;
  payload: PendingWorkoutPayload;
  lastError?: string | null;
}

// ---- Generic safe localStorage JSON cache helpers ----

export function readCache<T>(key: string): T | null {
  try {
    const raw = localStorage.getItem(key);
    if (!raw) return null;
    return JSON.parse(raw) as T;
  } catch {
    return null;
  }
}

export function writeCache(key: string, value: unknown): void {
  try {
    localStorage.setItem(key, JSON.stringify(value));
  } catch {
    /* ignore storage quota / private mode errors */
  }
}

// ---- Numeric input sanitization helpers (Turkish comma + mobile decimal keypad safe) ----

export function sanitizeDecimalInput(raw: string): string {
  const normalized = raw.replace(/,/g, ".").replace(/[^\d.]/g, "");
  const dot = normalized.indexOf(".");
  if (dot === -1) return normalized;
  return normalized.slice(0, dot + 1) + normalized.slice(dot + 1).replace(/\./g, "");
}

export function sanitizeIntInput(raw: string): string {
  return raw.replace(/\D/g, "");
}

export function parseDecimalValue(raw: string): number | null {
  const trimmed = raw.trim().replace(/,/g, ".");
  if (!trimmed || trimmed === ".") return null;
  const num = Number(trimmed);
  if (!Number.isFinite(num) || num < 0) return null;
  return num;
}

// ---- Cached user list ----

export function loadCachedUsers(): UserSummary[] {
  const cached = readCache<UserSummary[]>(USERS_CACHE_KEY);
  return Array.isArray(cached) ? cached : [];
}

export function saveCachedUsers(users: UserSummary[]): void {
  writeCache(USERS_CACHE_KEY, users);
}

// ---- Cached per-exercise history ----

export function loadCachedExerciseHistories(userId: string): Record<string, CachedExerciseHistory> {
  const cached = readCache<Record<string, CachedExerciseHistory>>(historyCacheKey(userId));
  return cached && typeof cached === "object" ? cached : {};
}

export function mergeCachedExerciseHistories(
  userId: string,
  entries: Record<string, CachedExerciseHistory>
): Record<string, CachedExerciseHistory> {
  const merged = { ...loadCachedExerciseHistories(userId), ...entries };
  writeCache(historyCacheKey(userId), merged);
  return merged;
}

export function recordLocalHistoryFromPayload(userId: string, payload: PendingWorkoutPayload): void {
  const existing = loadCachedExerciseHistories(userId);
  const updates: Record<string, CachedExerciseHistory> = {};

  for (const ex of payload.exercises) {
    if (ex.skipped || !ex.sets.length) continue;
    const key = ex.name.trim().toLowerCase();
    if (!key) continue;
    const prev = existing[key];
    const topWeight = ex.sets.reduce<number | null>(
      (best, s) => (s.weight_kg != null && (best == null || s.weight_kg > best) ? s.weight_kg : best),
      null
    );
    const prWeight =
      topWeight != null && (prev?.prWeight == null || topWeight > prev.prWeight)
        ? topWeight
        : (prev?.prWeight ?? null);
    updates[key] = {
      lastSets: ex.sets.map((s) => ({
        reps: s.reps ?? null,
        weight_kg: s.weight_kg ?? null,
        rir: s.rir ?? null,
      })),
      lastDate: payload.date,
      lastTopWeight: topWeight ?? prev?.lastTopWeight ?? null,
      prWeight,
    };
  }

  if (Object.keys(updates).length > 0) {
    mergeCachedExerciseHistories(userId, updates);
  }
}

// ---- Offline workout sync queue ----

function emitQueueChanged(): void {
  window.dispatchEvent(new Event(OFFLINE_QUEUE_EVENT));
}

function writePendingWorkouts(userId: string, list: PendingWorkout[]): void {
  try {
    if (list.length > 0) {
      localStorage.setItem(pendingQueueKey(userId), JSON.stringify(list));
    } else {
      localStorage.removeItem(pendingQueueKey(userId));
    }
  } catch {
    /* ignore storage errors */
  }
  emitQueueChanged();
}

export function loadPendingWorkouts(userId: string): PendingWorkout[] {
  const cached = readCache<PendingWorkout[]>(pendingQueueKey(userId));
  return Array.isArray(cached) ? cached : [];
}

export function enqueuePendingWorkout(userId: string, payload: PendingWorkoutPayload): PendingWorkout {
  const item: PendingWorkout = {
    id: `${Date.now()}-${Math.random().toString(36).slice(2, 8)}`,
    userId,
    createdAt: Date.now(),
    payload,
    lastError: null,
  };
  const next = [...loadPendingWorkouts(userId), item];
  writePendingWorkouts(userId, next);
  return item;
}

export function removePendingWorkout(userId: string, id: string): void {
  const next = loadPendingWorkouts(userId).filter((w) => w.id !== id);
  writePendingWorkouts(userId, next);
}

export function isNetworkLikeError(err: unknown): boolean {
  if (typeof navigator !== "undefined" && !navigator.onLine) return true;
  if (!(err instanceof ApiError)) return true;
  return err.status >= 500;
}

const activeSyncUsers = new Set<string>();

export async function syncPendingWorkouts(userId: string): Promise<{
  synced: number;
  remaining: number;
  error: string | null;
}> {
  if (activeSyncUsers.has(userId)) {
    return { synced: 0, remaining: loadPendingWorkouts(userId).length, error: null };
  }
  if (typeof navigator !== "undefined" && !navigator.onLine) {
    return { synced: 0, remaining: loadPendingWorkouts(userId).length, error: null };
  }

  const initial = loadPendingWorkouts(userId);
  if (!initial.length) {
    return { synced: 0, remaining: 0, error: null };
  }

  activeSyncUsers.add(userId);
  let synced = 0;
  let lastError: string | null = null;

  try {
    // Re-read current list before iterating; skip items that already failed with 4xx only when requested
    const snapshot = loadPendingWorkouts(userId);
    for (const item of snapshot) {
      try {
        await api.logWorkout(userId, item.payload as unknown as Record<string, unknown>);
        synced += 1;
        const remainingNow = loadPendingWorkouts(userId).filter((w) => w.id !== item.id);
        writePendingWorkouts(userId, remainingNow);
      } catch (err) {
        if (isNetworkLikeError(err)) {
          lastError = err instanceof Error ? err.message : "Network error";
          break;
        }
        // 4xx error: record error so user can inspect/fix/discard instead of infinite retry loop
        const msg = err instanceof Error ? err.message : "Sync rejected";
        lastError = msg;
        const updated = loadPendingWorkouts(userId).map((w) =>
          w.id === item.id ? { ...w, lastError: msg } : w
        );
        writePendingWorkouts(userId, updated);
      }
    }
  } finally {
    activeSyncUsers.delete(userId);
  }

  if (synced > 0) {
    window.dispatchEvent(new CustomEvent(OFFLINE_SYNCED_EVENT, { detail: { userId, synced } }));
  }

  return {
    synced,
    remaining: loadPendingWorkouts(userId).length,
    error: lastError,
  };
}
