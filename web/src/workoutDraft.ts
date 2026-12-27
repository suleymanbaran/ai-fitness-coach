export type Phase = "idle" | "lifting" | "resting" | "summary";

export interface ActiveSet {
  reps: string;
  weight_kg: string;
  rir: string;
  rest_sec: number | null;
  done: boolean;
  skipped: boolean;
}

export interface ActiveExercise {
  name: string;
  target_reps: string;
  weight_guidance: string;
  rpe_target: string;
  default_rest_sec: number;
  sets: ActiveSet[];
  skipped: boolean;
  substituted_from: string | null;
  note: string;
}

export interface ActiveWorkoutDraft {
  sessionName: string;
  startedAt: number;
  phase: Phase;
  exercises: ActiveExercise[];
  exerciseIdx: number;
  setIdx: number;
  restTargetSec: number;
  restStartedAt: number | null;
  restEndAt: number | null;
  completedSetRef: { exerciseIdx: number; setIdx: number } | null;
  nextTarget: { exerciseIdx: number; setIdx: number } | null;
  notes: string;
  date: string;
  savedAt?: number;
}

export interface ActiveDraftSummary {
  sessionName: string;
  startedAt: number;
  phase: Phase;
  doneSets: number;
  totalSets: number;
  restEndAt: number | null;
}

export const WORKOUT_DRAFT_EVENT = "workout-draft-changed";

export function storageKey(userId: string): string {
  return `active_workout_${userId}`;
}

function normalizeExercise(
  raw: Partial<ActiveExercise> & Pick<ActiveExercise, "name" | "sets">
): ActiveExercise {
  const safeSets = Array.isArray(raw.sets) && raw.sets.length > 0
    ? raw.sets.map((s) => ({
        reps: typeof s.reps === "string" ? s.reps : s.reps != null ? String(s.reps) : "",
        weight_kg:
          typeof s.weight_kg === "string"
            ? s.weight_kg
            : s.weight_kg != null
              ? String(s.weight_kg)
              : "",
        rir: typeof s.rir === "string" ? s.rir : s.rir != null ? String(s.rir) : "",
        rest_sec: typeof s.rest_sec === "number" ? s.rest_sec : null,
        done: Boolean(s.done),
        skipped: Boolean(s.skipped),
      }))
    : [{ reps: "", weight_kg: "", rir: "", rest_sec: null, done: false, skipped: false }];

  return {
    name: raw.name,
    target_reps: raw.target_reps ?? "8",
    weight_guidance: raw.weight_guidance ?? "",
    rpe_target: raw.rpe_target ?? "",
    default_rest_sec: typeof raw.default_rest_sec === "number" ? raw.default_rest_sec : 90,
    sets: safeSets,
    skipped: Boolean(raw.skipped),
    substituted_from: raw.substituted_from ?? null,
    note: raw.note ?? "",
  };
}

export function loadWorkoutDraft(userId: string): ActiveWorkoutDraft | null {
  try {
    const raw = localStorage.getItem(storageKey(userId));
    if (!raw) return null;
    const parsed = JSON.parse(raw) as Partial<ActiveWorkoutDraft>;
    if (
      !parsed ||
      parsed.phase === "idle" ||
      !Array.isArray(parsed.exercises) ||
      parsed.exercises.length === 0
    ) {
      return null;
    }
    const exercises = parsed.exercises
      .filter((e): e is ActiveExercise => Boolean(e && e.name))
      .map(normalizeExercise);
    if (exercises.length === 0) return null;

    const clampedExIdx = Math.max(
      0,
      Math.min(exercises.length - 1, Number.isInteger(parsed.exerciseIdx) ? (parsed.exerciseIdx as number) : 0)
    );
    const maxSetIdx = Math.max(0, exercises[clampedExIdx].sets.length - 1);
    const clampedSetIdx = Math.max(
      0,
      Math.min(maxSetIdx, Number.isInteger(parsed.setIdx) ? (parsed.setIdx as number) : 0)
    );

    const phase: Phase =
      parsed.phase === "lifting" || parsed.phase === "resting" || parsed.phase === "summary"
        ? parsed.phase
        : "lifting";

    return {
      sessionName: parsed.sessionName || "Workout",
      startedAt: typeof parsed.startedAt === "number" ? parsed.startedAt : Date.now(),
      phase,
      exercises,
      exerciseIdx: clampedExIdx,
      setIdx: clampedSetIdx,
      restTargetSec: typeof parsed.restTargetSec === "number" ? parsed.restTargetSec : 90,
      restStartedAt: typeof parsed.restStartedAt === "number" ? parsed.restStartedAt : null,
      restEndAt: typeof parsed.restEndAt === "number" ? parsed.restEndAt : null,
      completedSetRef: parsed.completedSetRef ?? null,
      nextTarget: parsed.nextTarget ?? null,
      notes: typeof parsed.notes === "string" ? parsed.notes : "",
      date: typeof parsed.date === "string" && parsed.date ? parsed.date : new Date().toISOString().slice(0, 10),
      savedAt: typeof parsed.savedAt === "number" ? parsed.savedAt : undefined,
    };
  } catch {
    return null;
  }
}

export function saveWorkoutDraft(userId: string, draft: ActiveWorkoutDraft | null): void {
  try {
    if (draft && draft.phase !== "idle") {
      localStorage.setItem(storageKey(userId), JSON.stringify({ ...draft, savedAt: Date.now() }));
    } else {
      localStorage.removeItem(storageKey(userId));
    }
    window.dispatchEvent(new Event(WORKOUT_DRAFT_EVENT));
  } catch {
    /* ignore storage quota / private-mode errors */
  }
}

export function clearWorkoutDraft(userId: string): void {
  try {
    localStorage.removeItem(storageKey(userId));
    window.dispatchEvent(new Event(WORKOUT_DRAFT_EVENT));
  } catch {
    /* ignore storage errors */
  }
}

export function getActiveDraftSummary(userId: string): ActiveDraftSummary | null {
  const draft = loadWorkoutDraft(userId);
  if (!draft) return null;
  let totalSets = 0;
  let doneSets = 0;
  for (const ex of draft.exercises) {
    if (ex.skipped) continue;
    for (const s of ex.sets) {
      totalSets += 1;
      if (s.done) doneSets += 1;
    }
  }
  return {
    sessionName: draft.sessionName,
    startedAt: draft.startedAt,
    phase: draft.phase,
    doneSets,
    totalSets,
    restEndAt: draft.restEndAt,
  };
}
