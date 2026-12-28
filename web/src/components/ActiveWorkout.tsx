import { FormEvent, PointerEvent as ReactPointerEvent, useCallback, useEffect, useMemo, useRef, useState } from "react";
import {
  ArrowDown,
  ArrowLeftRight,
  ArrowRight,
  ArrowUp,
  Check,
  CheckCircle2,
  ChevronLeft,
  ChevronRight,
  Clock,
  Dumbbell,
  ListOrdered,
  Minus,
  Play,
  Plus,
  RotateCcw,
  SkipForward,
  Timer,
  Trash2,
  Volume2,
  VolumeX,
  X,
} from "lucide-react";
import { api, ExerciseHistoryRow, PlannedExercise, Program, TodaySession, WorkoutTemplate } from "../api";
import { todayISO } from "../hooks";
import {
  PendingWorkoutPayload,
  enqueuePendingWorkout,
  isNetworkLikeError,
  loadCachedExerciseHistories,
  mergeCachedExerciseHistories,
  parseDecimalValue,
  recordLocalHistoryFromPayload,
  sanitizeDecimalInput,
  sanitizeIntInput,
} from "../offlineStore";
import {
  ActiveExercise,
  ActiveSet,
  ActiveWorkoutDraft,
  clearWorkoutDraft,
  loadWorkoutDraft,
  saveWorkoutDraft,
  storageKey,
} from "../workoutDraft";
import { Badge, Button, Card, Input, Stat } from "./ui";

export interface LaunchSpec {
  sessionName: string;
  exercises: {
    name: string;
    sets: number;
    reps: string;
    weight_kg?: number | null;
    weight_guidance?: string;
    rpe_target?: string;
    rest_sec?: number | null;
  }[];
}

interface CustomExerciseRow {
  name: string;
  sets: string;
  reps: string;
  rest_sec: string;
}

interface HistorySnapshot {
  lastSets: { reps?: number | null; weight_kg?: number | null; rir?: number | null; rpe?: number | null }[];
  lastDate: string;
  lastTopWeight: number | null;
  prWeight: number | null;
}

export interface AutoStartIntent {
  key: string;
  spec: LaunchSpec;
}

const REST_PRESETS = [60, 90, 120, 150, 180];
const RIR_OPTIONS = [0, 1, 2, 3, 4, 5];
const SKIP_REASONS = ["Busy", "Fatigue", "Discomfort", "Time"];
const SWIPE_THRESHOLD = 105;

function suggestAlternatives(exerciseName: string): string[] {
  const lower = exerciseName.toLowerCase();
  if (/incline.*bench|incline.*press/.test(lower)) {
    return ["Incline dumbbell press", "Incline machine press", "Cable fly", "Weighted push-up"];
  }
  if (/bench|chest press/.test(lower)) {
    return ["Dumbbell bench press", "Machine chest press", "Push-up", "Cable fly"];
  }
  if (/overhead|ohp|shoulder press/.test(lower)) {
    return ["Dumbbell shoulder press", "Machine shoulder press", "Landmine press", "Arnold press"];
  }
  if (/squat/.test(lower)) {
    return ["Leg press", "Hack squat", "Goblet squat", "Bulgarian split squat"];
  }
  if (/leg press/.test(lower)) {
    return ["Barbell squat", "Hack squat", "Bulgarian split squat", "Walking lunge"];
  }
  if (/deadlift|rdl/.test(lower)) {
    return ["Romanian deadlift", "Dumbbell RDL", "Hip thrust", "Leg curl"];
  }
  if (/pulldown|pull-?up|chin-?up/.test(lower)) {
    return ["Lat pulldown", "Assisted pull-up", "Cable pullover", "Single-arm pulldown"];
  }
  if (/row/.test(lower)) {
    return ["Seated cable row", "Chest supported row", "Single-arm dumbbell row", "Machine row"];
  }
  if (/curl/.test(lower)) {
    return ["Dumbbell curl", "Cable curl", "Hammer curl", "Preacher curl"];
  }
  if (/tricep|pushdown|skull/.test(lower)) {
    return ["Triceps pushdown", "Overhead cable extension", "Close-grip bench press", "Dips"];
  }
  if (/fly/.test(lower)) {
    return ["Cable fly", "Pec deck machine", "Dumbbell fly", "Push-up"];
  }
  if (/lateral/.test(lower)) {
    return ["Cable lateral raise", "Dumbbell lateral raise", "Machine lateral raise", "Upright row"];
  }
  if (/calf/.test(lower)) {
    return ["Seated calf raise", "Standing calf raise", "Leg press calf raise"];
  }
  if (/leg curl/.test(lower)) {
    return ["Seated leg curl", "Lying leg curl", "Dumbbell RDL"];
  }
  if (/leg extension/.test(lower)) {
    return ["Bulgarian split squat", "Sissy squat", "Goblet squat"];
  }
  if (/hip thrust/.test(lower)) {
    return ["Glute bridge", "Cable pull-through", "Romanian deadlift"];
  }
  return [];
}

function formatClock(totalSeconds: number): string {
  const abs = Math.max(0, Math.floor(Math.abs(totalSeconds)));
  const h = Math.floor(abs / 3600);
  const m = Math.floor((abs % 3600) / 60);
  const s = abs % 60;
  if (h > 0) return `${h}:${String(m).padStart(2, "0")}:${String(s).padStart(2, "0")}`;
  return `${String(m).padStart(2, "0")}:${String(s).padStart(2, "0")}`;
}

function parseDefaultReps(repSpec: string): string {
  const range = (repSpec || "").match(/(\d+)\s*[-–]\s*(\d+)/);
  if (range) return range[2];
  return (repSpec || "").match(/\d+/)?.[0] ?? "8";
}

function parseDefaultRir(rpeTarget: string): string {
  const clean = (rpeTarget || "").trim();
  if (!clean) return "";
  const match = clean.match(/(\d+(?:\.\d+)?)\s*$/);
  if (!match) return "";
  const val = parseFloat(match[1]);
  if (!Number.isFinite(val)) return "";
  return String(Math.max(0, Math.min(10, Math.round(10 - val))));
}

function inferRestSec(name: string, explicit?: number | null): number {
  if (explicit != null && explicit >= 15 && explicit <= 600) return explicit;
  const lower = name.toLowerCase();
  if (/squat|deadlift|bench|overhead|ohp|hip thrust|leg press|rdl|barbell row/.test(lower)) return 120;
  if (/curl|raise|fly|pushdown|extension|face pull|calf/.test(lower)) return 60;
  return 90;
}

function playBeep() {
  try {
    const AudioCtx =
      window.AudioContext || (window as unknown as { webkitAudioContext: typeof AudioContext }).webkitAudioContext;
    if (!AudioCtx) return;
    const ctx = new AudioCtx();
    [0, 0.22].forEach((delay) => {
      const osc = ctx.createOscillator();
      const gain = ctx.createGain();
      osc.type = "sine";
      osc.frequency.value = 880;
      gain.gain.setValueAtTime(0.18, ctx.currentTime + delay);
      gain.gain.exponentialRampToValueAtTime(0.001, ctx.currentTime + delay + 0.18);
      osc.connect(gain);
      gain.connect(ctx.destination);
      osc.start(ctx.currentTime + delay);
      osc.stop(ctx.currentTime + delay + 0.19);
    });
    window.setTimeout(() => void ctx.close(), 700);
  } catch {
    /* audio playback may be blocked by browser policy */
  }
}

function findNextOpenSet(
  exercises: ActiveExercise[],
  fromExIdx: number,
  fromSetIdx: number
): { exerciseIdx: number; setIdx: number } | null {
  const current = exercises[fromExIdx];
  if (current && !current.skipped) {
    for (let j = fromSetIdx + 1; j < current.sets.length; j++) {
      if (!current.sets[j].done && !current.sets[j].skipped) return { exerciseIdx: fromExIdx, setIdx: j };
    }
    for (let j = 0; j < fromSetIdx; j++) {
      if (!current.sets[j].done && !current.sets[j].skipped) return { exerciseIdx: fromExIdx, setIdx: j };
    }
  }
  for (let offset = 1; offset < exercises.length; offset++) {
    const ei = (fromExIdx + offset) % exercises.length;
    const ex = exercises[ei];
    if (ex.skipped) continue;
    for (let j = 0; j < ex.sets.length; j++) {
      if (!ex.sets[j].done && !ex.sets[j].skipped) return { exerciseIdx: ei, setIdx: j };
    }
  }
  return null;
}

function rirPillStyle(val: number, selected: boolean): string {
  if (!selected) return "border-white/[0.08] bg-night-2/80 text-mist hover:border-white/20 hover:text-cloud";
  if (val === 0) return "border-magenta/50 bg-magenta/20 text-magenta shadow-[0_0_14px_-4px_rgba(251,113,133,0.6)]";
  if (val <= 2) return "bg-grad-primary border-transparent text-night shadow-[0_4px_16px_-4px_rgba(200,245,66,0.5)]";
  if (val <= 4) return "border-cyan/50 bg-cyan/20 text-cyan shadow-[0_0_14px_-4px_rgba(56,189,248,0.45)]";
  return "border-white/25 bg-white/15 text-cloud";
}

function isInteractiveTarget(target: EventTarget | null): boolean {
  if (!(target instanceof HTMLElement)) return false;
  return Boolean(target.closest("input, button, select, textarea, label, a"));
}

function PeekCard({
  label,
  tone,
  exerciseName,
  setLabel,
  targetReps,
  weight,
  rpeTarget,
  onClick,
  clickable,
  depth = 1,
}: {
  label: string;
  tone: "cyan" | "lime" | "amber" | "summary";
  exerciseName: string;
  setLabel?: string;
  targetReps?: string;
  weight?: string;
  rpeTarget?: string;
  onClick?: () => void;
  clickable?: boolean;
  depth?: 1 | 2;
}) {
  const pillClasses =
    tone === "cyan"
      ? "border-cyan/30 bg-cyan/15 text-cyan"
      : tone === "amber"
        ? "border-amber/30 bg-amber/15 text-amber"
        : "border-lime/30 bg-lime/15 text-lime";

  const isGhost = depth === 2;

  return (
    <div
      role={clickable ? "button" : undefined}
      tabIndex={clickable ? 0 : undefined}
      onClick={clickable ? onClick : undefined}
      onKeyDown={
        clickable
          ? (e) => {
              if (e.key === "Enter" || e.key === " ") {
                e.preventDefault();
                onClick?.();
              }
            }
          : undefined
      }
      className={`flex h-full flex-col justify-between rounded-[24px] border p-3.5 sm:rounded-[26px] sm:p-5 transition-all select-none ${
        isGhost
          ? "border-white/[0.05] bg-night-3/40 opacity-40"
          : clickable
            ? "cursor-pointer border-white/[0.12] bg-night-3/85 opacity-90 hover:border-lime/40 hover:opacity-100 deck-card-shadow"
            : "border-white/[0.08] bg-night-3/75 opacity-85 deck-card-shadow"
      }`}
    >
      <div>
        <span className={`inline-flex items-center gap-1 rounded-full border px-2 py-0.5 text-[9px] sm:px-2.5 sm:text-[10px] font-bold uppercase tracking-[0.1em] ${pillClasses}`}>
          {label}
        </span>

        {tone === "summary" ? (
          <div className="mt-4 sm:mt-6">
            <CheckCircle2 className="h-7 w-7 sm:h-9 sm:w-9 text-lime/80" />
            <h4 className="font-grotesk mt-2.5 text-base sm:mt-3 sm:text-xl font-bold leading-tight text-cloud">
              Workout Complete
            </h4>
            <p className="mt-1.5 text-[11px] sm:text-xs text-mist">
              Review total volume, duration, average RIR, and save.
            </p>
          </div>
        ) : (
          <div className="mt-3.5 sm:mt-5">
            <h4 className="font-grotesk text-base sm:text-xl font-bold leading-tight tracking-tight text-cloud line-clamp-2">
              {exerciseName}
            </h4>
            {setLabel && (
              <p className="mt-1 text-[11px] sm:mt-1.5 sm:text-xs font-medium text-mist">{setLabel}</p>
            )}
            <div className="mt-3 flex flex-wrap gap-1 sm:mt-4 sm:gap-1.5">
              {targetReps && (
                <span className="rounded-lg border border-white/[0.07] bg-night-2/80 px-2 py-0.5 font-mono text-[10px] sm:px-2.5 sm:py-1 sm:text-xs text-cloud">
                  {targetReps} reps
                </span>
              )}
              {weight && (
                <span className="rounded-lg border border-white/[0.07] bg-night-2/80 px-2 py-0.5 font-mono text-[10px] sm:px-2.5 sm:py-1 sm:text-xs text-lime">
                  {weight} kg
                </span>
              )}
              {rpeTarget && (
                <span className="hidden rounded-lg border border-white/[0.07] bg-night-2/80 px-2.5 py-1 font-mono text-xs text-mist sm:inline-flex">
                  RPE {rpeTarget}
                </span>
              )}
            </div>
          </div>
        )}
      </div>

      {!isGhost && (
        <div className="mt-4 flex items-center gap-1 text-[11px] sm:mt-6 sm:gap-1.5 sm:text-xs font-medium text-ash">
          <span>{clickable ? "Tap to advance" : "Up next"}</span>
          <ArrowRight className="h-3 w-3 sm:h-3.5 sm:w-3.5" />
        </div>
      )}
    </div>
  );
}

export default function ActiveWorkout({
  userId,
  todaySession,
  activeTraining,
  templates,
  exerciseNames,
  autoStart,
  onSaved,
  onTemplateCreated,
  onActiveChange,
}: {
  userId: string;
  todaySession: TodaySession | null;
  activeTraining: Program | null;
  templates: WorkoutTemplate[];
  exerciseNames: string[];
  autoStart?: AutoStartIntent | null;
  onSaved: (info?: { offlineQueued?: boolean }) => void;
  onTemplateCreated?: () => void;
  onActiveChange?: (active: boolean) => void;
}) {
  const [draft, setDraft] = useState<ActiveWorkoutDraft | null>(() => loadWorkoutDraft(userId));
  const [resumedBanner, setResumedBanner] = useState<boolean>(() => Boolean(loadWorkoutDraft(userId)));
  const draftRef = useRef<ActiveWorkoutDraft | null>(draft);
  const loadedUserIdRef = useRef<string>(userId);
  const pendingExitActionRef = useRef<(() => void) | null>(null);
  const [historyMap, setHistoryMap] = useState<Record<string, HistorySnapshot>>(() =>
    loadCachedExerciseHistories(userId)
  );
  const [now, setNow] = useState(() => Date.now());
  const [muted, setMuted] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [editingSetIdx, setEditingSetIdx] = useState<number | null>(null);
  const [showCustom, setShowCustom] = useState(false);
  const [showReorder, setShowReorder] = useState(false);
  const [showSwap, setShowSwap] = useState(false);
  const [swapInput, setSwapInput] = useState("");
  const [swapNote, setSwapNote] = useState("");
  const [showSkipPanel, setShowSkipPanel] = useState(false);
  const [customName, setCustomName] = useState("");
  const [saveAsTemplate, setSaveAsTemplate] = useState(false);
  const [customRows, setCustomRows] = useState<CustomExerciseRow[]>([
    { name: "", sets: "3", reps: "8-12", rest_sec: "90" },
  ]);

  // Card swipe gesture state
  const [dragX, setDragX] = useState(0);
  const [dragging, setDragging] = useState(false);
  const [exiting, setExiting] = useState<"left" | "right" | null>(null);
  const heroCardRef = useRef<HTMLDivElement | null>(null);
  const pointerStartXRef = useRef<number | null>(null);
  const pointerIdRef = useRef<number | null>(null);
  const exitTimerRef = useRef<number | null>(null);
  const exitingRef = useRef<"left" | "right" | null>(null);
  exitingRef.current = exiting;

  const beepedEndAtRef = useRef<number | null>(null);
  const handledAutoStartRef = useRef<string | null>(null);

  // Keep draftRef in sync for synchronous Safari pagehide/visibility flushes.
  useEffect(() => {
    draftRef.current = draft;
    onActiveChange?.(Boolean(draft && draft.phase !== "idle"));
  }, [draft, onActiveChange]);

  // Persist changes only for the user whose draft is currently loaded (avoids overwriting another user's draft).
  useEffect(() => {
    if (loadedUserIdRef.current !== userId) return;
    if (draft && draft.phase !== "idle") {
      saveWorkoutDraft(userId, draft);
    } else {
      clearWorkoutDraft(userId);
    }
  }, [draft, userId]);

  // Reload draft when switching users.
  useEffect(() => {
    if (loadedUserIdRef.current === userId) return;
    const loaded = loadWorkoutDraft(userId);
    loadedUserIdRef.current = userId;
    draftRef.current = loaded;
    setDraft(loaded);
    setResumedBanner(Boolean(loaded));
    setHistoryMap(loadCachedExerciseHistories(userId));
  }, [userId]);

  // Hide the "Resumed" pill after ~5 seconds.
  useEffect(() => {
    if (!resumedBanner) return;
    const id = window.setTimeout(() => setResumedBanner(false), 5000);
    return () => window.clearTimeout(id);
  }, [resumedBanner]);

  // Safari/iOS lifecycle hardening: flush pending swipe exits & draft on pagehide/hidden, snap clock on return,
  // sync across tabs, and guard accidental desktop tab closes while a workout is active.
  useEffect(() => {
    const flushNow = () => {
      if (pendingExitActionRef.current) {
        const fn = pendingExitActionRef.current;
        pendingExitActionRef.current = null;
        if (exitTimerRef.current != null) {
          window.clearTimeout(exitTimerRef.current);
          exitTimerRef.current = null;
        }
        fn();
      }
      if (loadedUserIdRef.current === userId && draftRef.current && draftRef.current.phase !== "idle") {
        saveWorkoutDraft(userId, draftRef.current);
      }
    };
    const onVisibility = () => {
      if (document.visibilityState === "hidden") {
        flushNow();
      } else if (document.visibilityState === "visible") {
        setNow(Date.now());
      }
    };
    const onPageShow = () => {
      setNow(Date.now());
    };
    const onStorage = (e: StorageEvent) => {
      if (e.key !== storageKey(userId)) return;
      const synced = loadWorkoutDraft(userId);
      draftRef.current = synced;
      setDraft(synced);
      setNow(Date.now());
    };
    const onBeforeUnload = (e: BeforeUnloadEvent) => {
      if (draftRef.current && draftRef.current.phase !== "idle") {
        flushNow();
        e.preventDefault();
      }
    };

    window.addEventListener("pagehide", flushNow);
    window.addEventListener("pageshow", onPageShow);
    window.addEventListener("storage", onStorage);
    window.addEventListener("beforeunload", onBeforeUnload);
    document.addEventListener("visibilitychange", onVisibility);
    return () => {
      window.removeEventListener("pagehide", flushNow);
      window.removeEventListener("pageshow", onPageShow);
      window.removeEventListener("storage", onStorage);
      window.removeEventListener("beforeunload", onBeforeUnload);
      document.removeEventListener("visibilitychange", onVisibility);
    };
  }, [userId]);

  useEffect(() => {
    return () => {
      if (exitTimerRef.current != null) window.clearTimeout(exitTimerRef.current);
    };
  }, []);

  useEffect(() => {
    if (!draft || draft.phase === "idle" || draft.phase === "summary") return;
    const id = window.setInterval(() => setNow(Date.now()), 1000);
    return () => window.clearInterval(id);
  }, [draft?.phase]);

  useEffect(() => {
    if (!draft || draft.phase !== "resting" || draft.restEndAt == null) return;
    const remaining = draft.restEndAt - now;
    if (remaining <= 0 && beepedEndAtRef.current !== draft.restEndAt) {
      beepedEndAtRef.current = draft.restEndAt;
      if (!muted) playBeep();
    }
  }, [draft, now, muted]);

  const fetchHistories = useCallback(
    async (exerciseList: { name: string }[]) => {
      const cached = loadCachedExerciseHistories(userId);
      if (Object.keys(cached).length > 0) {
        setHistoryMap((prev) => ({ ...cached, ...prev }));
      }
      if (typeof navigator !== "undefined" && !navigator.onLine) {
        return cached;
      }

      const unique = Array.from(new Set(exerciseList.map((e) => e.name.trim()).filter(Boolean)));
      const entries = await Promise.all(
        unique.map(async (name): Promise<[string, HistorySnapshot] | null> => {
          const controller = new AbortController();
          const timer = window.setTimeout(() => controller.abort(), 2500);
          try {
            const rows: ExerciseHistoryRow[] = await api.exerciseHistory(userId, name, 90, controller.signal);
            if (!rows.length) return null;
            const exact = rows.filter((r) => r.exercise.toLowerCase() === name.toLowerCase());
            const pool = exact.length ? exact : rows;
            const last = pool[pool.length - 1];
            const prWeight = pool.reduce<number | null>(
              (best, r) => (r.best_weight_kg != null && (best == null || r.best_weight_kg > best) ? r.best_weight_kg : best),
              null
            );
            return [
              name.toLowerCase(),
              {
                lastSets: last.sets,
                lastDate: last.date,
                lastTopWeight: last.best_weight_kg,
                prWeight,
              },
            ];
          } catch {
            const fallback = cached[name.toLowerCase()];
            return fallback ? [name.toLowerCase(), fallback] : null;
          } finally {
            window.clearTimeout(timer);
          }
        })
      );
      const fresh: Record<string, HistorySnapshot> = {};
      for (const entry of entries) {
        if (entry) fresh[entry[0]] = entry[1];
      }
      const merged = Object.keys(fresh).length > 0 ? mergeCachedExerciseHistories(userId, fresh) : cached;
      setHistoryMap((prev) => ({ ...prev, ...merged }));
      return merged;
    },
    [userId]
  );

  useEffect(() => {
    if (draft && draft.phase !== "idle" && Object.keys(historyMap).length === 0) {
      void fetchHistories(draft.exercises);
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [draft?.startedAt]);

  const startSession = useCallback(
    async (spec: LaunchSpec) => {
      if (!spec.exercises.length) {
        setError("Add at least one exercise before starting.");
        return;
      }
      setError("");
      setEditingSetIdx(null);
      setDragX(0);
      setExiting(null);
      const histories = await fetchHistories(spec.exercises);
      const exercises: ActiveExercise[] = spec.exercises.map((e) => {
        const snap = histories[e.name.trim().toLowerCase()];
        const defaultReps = parseDefaultReps(e.reps);
        const defaultRir = parseDefaultRir(e.rpe_target ?? "");
        const count = Math.max(1, e.sets || 3);
        const sets: ActiveSet[] = Array.from({ length: count }, (_, idx) => {
          const prevSet = snap?.lastSets[idx] ?? snap?.lastSets[snap.lastSets.length - 1];
          const weight =
            prevSet?.weight_kg != null
              ? String(prevSet.weight_kg)
              : e.weight_kg != null
                ? String(e.weight_kg)
                : "";
          const reps = prevSet?.reps != null ? String(prevSet.reps) : defaultReps;
          const rir =
            prevSet?.rir != null
              ? String(prevSet.rir)
              : prevSet?.rpe != null
                ? String(Math.max(0, Math.round(10 - prevSet.rpe)))
                : defaultRir;
          return { reps, weight_kg: weight, rir, rest_sec: null, done: false, skipped: false };
        });
        return {
          name: e.name.trim().slice(0, 120),
          target_reps: e.reps || defaultReps,
          weight_guidance: e.weight_guidance ?? "",
          rpe_target: e.rpe_target ?? "",
          default_rest_sec: inferRestSec(e.name, e.rest_sec),
          sets,
          skipped: false,
          substituted_from: null,
          note: "",
        };
      });
      beepedEndAtRef.current = null;
      setNow(Date.now());
      setDraft({
        sessionName: spec.sessionName.trim().slice(0, 120) || "Workout",
        startedAt: Date.now(),
        phase: "lifting",
        exercises,
        exerciseIdx: 0,
        setIdx: 0,
        restTargetSec: exercises[0].default_rest_sec,
        restStartedAt: null,
        restEndAt: null,
        completedSetRef: null,
        nextTarget: null,
        notes: "",
        date: todayISO(),
      });
      setShowCustom(false);
    },
    [fetchHistories]
  );

  useEffect(() => {
    if (!autoStart || handledAutoStartRef.current === autoStart.key) return;
    if (draft && draft.phase !== "idle") return;
    handledAutoStartRef.current = autoStart.key;
    void startSession(autoStart.spec);
  }, [autoStart, draft, startSession]);

  const programDays = useMemo(() => {
    const weeks = (activeTraining?.payload?.weeks ?? []) as {
      days?: {
        name?: string;
        focus?: string;
        day_type?: string;
        exercises?: PlannedExercise[];
      }[];
    }[];
    const days = weeks[0]?.days ?? [];
    return days
      .map((d, idx) => ({ ...d, idx }))
      .filter((d) => d.day_type !== "rest" && (d.exercises?.length ?? 0) > 0);
  }, [activeTraining]);

  const startCustom = async (e: FormEvent) => {
    e.preventDefault();
    const clean = customRows
      .filter((r) => r.name.trim())
      .map((r) => ({
        name: r.name.trim(),
        sets: Math.max(1, Math.min(20, Number(r.sets) || 3)),
        reps: r.reps.trim() || "8",
        rest_sec: Math.max(15, Math.min(600, Number(r.rest_sec) || 90)),
      }));
    if (!clean.length) {
      setError("Add at least one exercise name.");
      return;
    }
    const name = customName.trim() || "Custom Workout";
    if (saveAsTemplate) {
      try {
        await api.saveWorkoutTemplate(userId, {
          name,
          exercises: clean.map((c) => ({
            name: c.name,
            sets: c.sets,
            reps: c.reps,
            weight_kg: null,
            rpe_target: "",
            rest_sec: c.rest_sec,
          })),
        });
        onTemplateCreated?.();
      } catch {
        /* still allow workout to start */
      }
    }
    await startSession({ sessionName: name, exercises: clean });
  };

  const summaryStats = useMemo(() => {
    if (!draft)
      return { totalSets: 0, doneSets: 0, volume: 0, avgRir: null as number | null, skippedExercises: 0, swappedExercises: 0 };
    let totalSets = 0;
    let doneSets = 0;
    let volume = 0;
    let skippedExercises = 0;
    let swappedExercises = 0;
    const rirs: number[] = [];
    for (const ex of draft.exercises) {
      if (ex.skipped) {
        skippedExercises += 1;
        continue;
      }
      if (ex.substituted_from) swappedExercises += 1;
      for (const s of ex.sets) {
        totalSets += 1;
        if (!s.done) continue;
        doneSets += 1;
        const reps = Number(s.reps);
        const w = Number(s.weight_kg);
        if (Number.isFinite(reps) && Number.isFinite(w) && reps > 0 && w > 0) volume += reps * w;
        if (s.rir !== "" && Number.isFinite(Number(s.rir))) rirs.push(Number(s.rir));
      }
    }
    return {
      totalSets,
      doneSets,
      volume: Math.round(volume),
      avgRir: rirs.length ? Math.round((rirs.reduce((a, b) => a + b, 0) / rirs.length) * 10) / 10 : null,
      skippedExercises,
      swappedExercises,
    };
  }, [draft]);

  const patchActiveSet = (ei: number, si: number, patch: Partial<ActiveSet>) => {
    setDraft((prev) => {
      if (!prev) return prev;
      return {
        ...prev,
        exercises: prev.exercises.map((ex, i) =>
          i === ei
            ? { ...ex, sets: ex.sets.map((s, j) => (j === si ? { ...s, ...patch } : s)) }
            : ex
        ),
      };
    });
  };

  const setRestDuration = (sec: number) => {
    setDraft((prev) => {
      if (!prev) return prev;
      return {
        ...prev,
        restTargetSec: sec,
        exercises: prev.exercises.map((ex, i) =>
          i === prev.exerciseIdx ? { ...ex, default_rest_sec: sec } : ex
        ),
      };
    });
  };

  const completeCurrentSet = useCallback(() => {
    setDraft((prev) => {
      if (!prev) return prev;
      const ex = prev.exercises[prev.exerciseIdx];
      const currentSet = ex?.sets[prev.setIdx];
      if (!ex || !currentSet) return prev;
      const updatedExercises = prev.exercises.map((item, i) =>
        i === prev.exerciseIdx
          ? {
              ...item,
              sets: item.sets.map((s, j) => {
                if (j === prev.setIdx) return { ...s, done: true, skipped: false };
                if (j > prev.setIdx && !s.done && !s.skipped) {
                  return {
                    ...s,
                    weight_kg: currentSet.weight_kg,
                    reps: currentSet.reps,
                    rir: currentSet.rir,
                  };
                }
                return s;
              }),
            }
          : item
      );
      const next = findNextOpenSet(updatedExercises, prev.exerciseIdx, prev.setIdx);
      if (!next) {
        return { ...prev, exercises: updatedExercises, phase: "summary", restStartedAt: null, restEndAt: null };
      }
      const targetSec = ex.default_rest_sec || 90;
      const ts = Date.now();
      beepedEndAtRef.current = null;
      setNow(ts);
      return {
        ...prev,
        exercises: updatedExercises,
        phase: "resting",
        restTargetSec: targetSec,
        restStartedAt: ts,
        restEndAt: ts + targetSec * 1000,
        completedSetRef: { exerciseIdx: prev.exerciseIdx, setIdx: prev.setIdx },
        nextTarget: next,
      };
    });
    setEditingSetIdx(null);
  }, []);

  const skipCurrentSet = useCallback(() => {
    setDraft((prev) => {
      if (!prev) return prev;
      const updatedExercises = prev.exercises.map((item, i) =>
        i === prev.exerciseIdx
          ? {
              ...item,
              sets: item.sets.map((s, j) => (j === prev.setIdx ? { ...s, skipped: true, done: false } : s)),
            }
          : item
      );
      const next = findNextOpenSet(updatedExercises, prev.exerciseIdx, prev.setIdx);
      if (!next) {
        return { ...prev, exercises: updatedExercises, phase: "summary", restStartedAt: null, restEndAt: null };
      }
      return {
        ...prev,
        exercises: updatedExercises,
        exerciseIdx: next.exerciseIdx,
        setIdx: next.setIdx,
        phase: "lifting",
        restStartedAt: null,
        restEndAt: null,
      };
    });
    setEditingSetIdx(null);
  }, []);

  const finishRestAndAdvance = useCallback(() => {
    setDraft((prev) => {
      if (!prev) return prev;
      const actualRestSec = prev.restStartedAt
        ? Math.max(0, Math.round((Date.now() - prev.restStartedAt) / 1000))
        : null;
      const updatedExercises = prev.completedSetRef
        ? prev.exercises.map((ex, i) =>
            i === prev.completedSetRef!.exerciseIdx
              ? {
                  ...ex,
                  sets: ex.sets.map((s, j) =>
                    j === prev.completedSetRef!.setIdx ? { ...s, rest_sec: actualRestSec } : s
                  ),
                }
              : ex
          )
        : prev.exercises;
      const next = prev.nextTarget ?? findNextOpenSet(updatedExercises, prev.exerciseIdx, prev.setIdx);
      if (!next) {
        return { ...prev, exercises: updatedExercises, phase: "summary", restStartedAt: null, restEndAt: null };
      }
      return {
        ...prev,
        exercises: updatedExercises,
        phase: "lifting",
        exerciseIdx: next.exerciseIdx,
        setIdx: next.setIdx,
        restStartedAt: null,
        restEndAt: null,
        completedSetRef: null,
        nextTarget: null,
      };
    });
  }, []);

  const animateAndRun = useCallback((dir: "left" | "right", action: () => void) => {
    setDragging(false);
    setExiting(dir);
    pendingExitActionRef.current = action;
    if (exitTimerRef.current != null) window.clearTimeout(exitTimerRef.current);
    exitTimerRef.current = window.setTimeout(() => {
      pendingExitActionRef.current = null;
      exitTimerRef.current = null;
      action();
      setExiting(null);
      setDragX(0);
    }, 180);
  }, []);

  // PC keyboard navigation: ArrowRight advances (complete / end rest), ArrowLeft skips current set, Escape closes panels.
  useEffect(() => {
    if (!draft || (draft.phase !== "lifting" && draft.phase !== "resting")) return;
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.metaKey || e.ctrlKey || e.altKey || exiting) return;
      const target = e.target as HTMLElement | null;
      if (
        target &&
        (target.tagName === "INPUT" ||
          target.tagName === "TEXTAREA" ||
          target.tagName === "SELECT" ||
          target.isContentEditable)
      ) {
        return;
      }
      if (e.key === "Escape") {
        if (showSwap || showSkipPanel || showReorder || editingSetIdx != null) {
          setShowSwap(false);
          setShowSkipPanel(false);
          setShowReorder(false);
          setEditingSetIdx(null);
        }
        return;
      }
      if (showSwap || showSkipPanel || showReorder || editingSetIdx != null) return;
      if (e.key === "ArrowRight") {
        e.preventDefault();
        if (draft.phase === "lifting") {
          animateAndRun("left", completeCurrentSet);
        } else {
          animateAndRun("left", finishRestAndAdvance);
        }
      } else if (e.key === "ArrowLeft" && draft.phase === "lifting") {
        e.preventDefault();
        animateAndRun("right", skipCurrentSet);
      }
    };
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  }, [
    draft,
    exiting,
    showSwap,
    showSkipPanel,
    showReorder,
    editingSetIdx,
    animateAndRun,
    completeCurrentSet,
    finishRestAndAdvance,
    skipCurrentSet,
  ]);

  // Non-touch (mouse/pen) pointer swipe handlers on the hero card
  const handlePointerDown = (e: ReactPointerEvent<HTMLDivElement>) => {
    if (e.pointerType === "touch") return;
    if (exiting || e.button !== 0) return;
    if (isInteractiveTarget(e.target)) return;
    pointerStartXRef.current = e.clientX;
    pointerIdRef.current = e.pointerId;
    setDragging(true);
    e.currentTarget.setPointerCapture?.(e.pointerId);
  };

  const handlePointerMove = (e: ReactPointerEvent<HTMLDivElement>) => {
    if (e.pointerType === "touch") return;
    if (!dragging || pointerStartXRef.current == null || pointerIdRef.current !== e.pointerId) return;
    const dx = e.clientX - pointerStartXRef.current;
    // Allow full left swipe; during resting gently resist right swipe since skip doesn't apply.
    if (draft?.phase === "resting" && dx > 0) {
      setDragX(dx * 0.2);
      return;
    }
    setDragX(dx);
  };

  const handlePointerEnd = (e: ReactPointerEvent<HTMLDivElement>) => {
    if (e.pointerType === "touch") return;
    if (!dragging || pointerIdRef.current !== e.pointerId) return;
    const finalDx = dragX;
    pointerStartXRef.current = null;
    pointerIdRef.current = null;
    setDragging(false);

    const threshold = window.innerWidth < 640 ? 78 : SWIPE_THRESHOLD;
    if (finalDx <= -threshold) {
      if (draft?.phase === "lifting") {
        animateAndRun("left", completeCurrentSet);
      } else if (draft?.phase === "resting") {
        animateAndRun("left", finishRestAndAdvance);
      }
      return;
    }
    if (finalDx >= threshold && draft?.phase === "lifting") {
      animateAndRun("right", skipCurrentSet);
      return;
    }
    setDragX(0);
  };

  // Native touch swipe handlers with non-passive touchmove so iOS Safari pans the card instead of the page.
  const activePhase = draft?.phase ?? "idle";
  const swipeActionsRef = useRef({
    animateAndRun,
    completeCurrentSet,
    finishRestAndAdvance,
    skipCurrentSet,
  });
  swipeActionsRef.current = {
    animateAndRun,
    completeCurrentSet,
    finishRestAndAdvance,
    skipCurrentSet,
  };

  useEffect(() => {
    const el = heroCardRef.current;
    if (!el || (activePhase !== "lifting" && activePhase !== "resting")) return;

    let active = false;
    let startX = 0;
    let startY = 0;
    let startTime = 0;
    let axis: "x" | "y" | null = null;
    let latestDx = 0;

    const onTouchStart = (e: TouchEvent) => {
      if (exitingRef.current || e.touches.length !== 1) return;
      const target = e.target as HTMLElement | null;
      if (target?.closest("input, textarea, select, [data-no-swipe]")) return;
      const touch = e.touches[0];
      active = true;
      startX = touch.clientX;
      startY = touch.clientY;
      startTime = Date.now();
      axis = null;
      latestDx = 0;
    };

    const onTouchMove = (e: TouchEvent) => {
      if (!active || e.touches.length !== 1) return;
      const touch = e.touches[0];
      const dx = touch.clientX - startX;
      const dy = touch.clientY - startY;

      if (axis === null) {
        if (Math.hypot(dx, dy) < 8) return;
        axis = Math.abs(dx) >= Math.abs(dy) ? "x" : "y";
        if (axis === "x") setDragging(true);
      }

      if (axis !== "x") return;

      e.preventDefault();
      const effectiveDx = activePhase === "resting" && dx > 0 ? dx * 0.2 : dx;
      latestDx = effectiveDx;
      setDragX(effectiveDx);
    };

    const onTouchEnd = () => {
      if (!active) return;
      const wasHorizontal = axis === "x";
      const finalDx = latestDx;
      const elapsed = Date.now() - startTime;
      active = false;
      axis = null;
      latestDx = 0;

      if (!wasHorizontal) return;
      setDragging(false);

      const isFlick = Math.abs(finalDx) >= 42 && elapsed < 240;
      const committed = Math.abs(finalDx) >= 70 || isFlick;
      const actions = swipeActionsRef.current;

      if (committed && finalDx < 0) {
        if (activePhase === "lifting") {
          actions.animateAndRun("left", actions.completeCurrentSet);
        } else if (activePhase === "resting") {
          actions.animateAndRun("left", actions.finishRestAndAdvance);
        }
        return;
      }
      if (committed && finalDx > 0 && activePhase === "lifting") {
        actions.animateAndRun("right", actions.skipCurrentSet);
        return;
      }
      setDragX(0);
    };

    el.addEventListener("touchstart", onTouchStart, { passive: true });
    el.addEventListener("touchmove", onTouchMove, { passive: false });
    el.addEventListener("touchend", onTouchEnd, { passive: true });
    el.addEventListener("touchcancel", onTouchEnd, { passive: true });

    return () => {
      el.removeEventListener("touchstart", onTouchStart);
      el.removeEventListener("touchmove", onTouchMove);
      el.removeEventListener("touchend", onTouchEnd);
      el.removeEventListener("touchcancel", onTouchEnd);
    };
  }, [activePhase]);

  const addExtraSet = () => {
    setDraft((prev) => {
      if (!prev) return prev;
      return {
        ...prev,
        exercises: prev.exercises.map((ex, i) => {
          if (i !== prev.exerciseIdx) return ex;
          const last = ex.sets[ex.sets.length - 1];
          return {
            ...ex,
            sets: [
              ...ex.sets,
              {
                reps: last?.reps ?? parseDefaultReps(ex.target_reps),
                weight_kg: last?.weight_kg ?? "",
                rir: last?.rir ?? "",
                rest_sec: null,
                done: false,
                skipped: false,
              },
            ],
          };
        }),
      };
    });
  };

  const adjustRest = (deltaSec: number) => {
    setDraft((prev) => {
      if (!prev || prev.restEndAt == null) return prev;
      const nextEnd = Math.max(Date.now(), prev.restEndAt + deltaSec * 1000);
      const nextTarget = Math.max(10, prev.restTargetSec + deltaSec);
      return { ...prev, restEndAt: nextEnd, restTargetSec: nextTarget };
    });
  };

  const skipCurrentExercise = useCallback((reason = "") => {
    setDraft((prev) => {
      if (!prev) return prev;
      const updatedExercises = prev.exercises.map((item, i) =>
        i === prev.exerciseIdx
          ? {
              ...item,
              skipped: true,
              note: reason.trim() || item.note,
              sets: item.sets.map((s) => (s.done ? s : { ...s, skipped: true })),
            }
          : item
      );
      const next = findNextOpenSet(updatedExercises, prev.exerciseIdx, updatedExercises[prev.exerciseIdx].sets.length - 1);
      if (!next) {
        return { ...prev, exercises: updatedExercises, phase: "summary", restStartedAt: null, restEndAt: null };
      }
      return {
        ...prev,
        exercises: updatedExercises,
        exerciseIdx: next.exerciseIdx,
        setIdx: next.setIdx,
        phase: "lifting",
        restStartedAt: null,
        restEndAt: null,
      };
    });
    setEditingSetIdx(null);
    setShowSkipPanel(false);
    setShowSwap(false);
  }, []);

  const restoreSkippedExercise = useCallback((targetIdx: number) => {
    setDraft((prev) => {
      if (!prev) return prev;
      const updatedExercises = prev.exercises.map((item, i) =>
        i === targetIdx
          ? {
              ...item,
              skipped: false,
              sets: item.sets.map((s) => (s.done ? s : { ...s, skipped: false })),
            }
          : item
      );
      const firstOpen = updatedExercises[targetIdx].sets.findIndex((s) => !s.done && !s.skipped);
      return {
        ...prev,
        exercises: updatedExercises,
        phase: "lifting",
        exerciseIdx: targetIdx,
        setIdx: firstOpen >= 0 ? firstOpen : 0,
      };
    });
    setEditingSetIdx(null);
  }, []);

  const moveCurrentExerciseLater = useCallback(() => {
    setDraft((prev) => {
      if (!prev || prev.exercises.length < 2) return prev;
      const nextIdx = prev.exercises.findIndex(
        (item, i) => i !== prev.exerciseIdx && !item.skipped && item.sets.some((s) => !s.done && !s.skipped)
      );
      if (nextIdx < 0) return prev;
      const list = [...prev.exercises];
      const [moved] = list.splice(prev.exerciseIdx, 1);
      list.push(moved);
      const newActiveIdx = list.findIndex(
        (item) => item !== moved && !item.skipped && item.sets.some((s) => !s.done && !s.skipped)
      );
      const targetIdx = newActiveIdx >= 0 ? newActiveIdx : 0;
      const firstOpen = list[targetIdx].sets.findIndex((s) => !s.done && !s.skipped);
      return {
        ...prev,
        exercises: list,
        exerciseIdx: targetIdx,
        setIdx: firstOpen >= 0 ? firstOpen : 0,
        phase: "lifting",
        restStartedAt: null,
        restEndAt: null,
      };
    });
    setEditingSetIdx(null);
    setShowSwap(false);
    setShowSkipPanel(false);
  }, []);

  const reorderExercise = useCallback((idx: number, direction: -1 | 1) => {
    setDraft((prev) => {
      if (!prev) return prev;
      const target = idx + direction;
      if (target < 0 || target >= prev.exercises.length) return prev;
      const list = [...prev.exercises];
      const activeRef = list[prev.exerciseIdx];
      [list[idx], list[target]] = [list[target], list[idx]];
      const newActiveIdx = list.indexOf(activeRef);
      return {
        ...prev,
        exercises: list,
        exerciseIdx: newActiveIdx >= 0 ? newActiveIdx : prev.exerciseIdx,
      };
    });
  }, []);

  const applySwap = useCallback(
    async (newNameRaw: string, reasonRaw = "") => {
      const newName = newNameRaw.trim().slice(0, 120);
      if (!newName || !draft) return;
      const current = draft.exercises[draft.exerciseIdx];
      if (!current) return;
      const original = current.substituted_from ?? current.name;
      setShowSwap(false);
      setSwapInput("");
      setSwapNote("");

      const histories = await fetchHistories([{ name: newName }]);
      const snap = histories[newName.toLowerCase()];

      setDraft((prev) => {
        if (!prev) return prev;
        return {
          ...prev,
          exercises: prev.exercises.map((item, i) => {
            if (i !== prev.exerciseIdx) return item;
            return {
              ...item,
              name: newName,
              substituted_from: newName.toLowerCase() === original.toLowerCase() ? null : original,
              note: reasonRaw.trim() || item.note,
              skipped: false,
              sets: item.sets.map((s, si) => {
                if (s.done) return s;
                const prevSet = snap?.lastSets[si] ?? snap?.lastSets[snap.lastSets.length - 1];
                return {
                  ...s,
                  skipped: false,
                  weight_kg: prevSet?.weight_kg != null ? String(prevSet.weight_kg) : s.weight_kg,
                  reps: prevSet?.reps != null ? String(prevSet.reps) : s.reps,
                  rir:
                    prevSet?.rir != null
                      ? String(prevSet.rir)
                      : prevSet?.rpe != null
                        ? String(Math.max(0, Math.round(10 - prevSet.rpe)))
                        : s.rir,
                };
              }),
            };
          }),
        };
      });
    },
    [draft, fetchHistories]
  );

  const revertSwap = useCallback(() => {
    setDraft((prev) => {
      if (!prev) return prev;
      const current = prev.exercises[prev.exerciseIdx];
      if (!current?.substituted_from) return prev;
      const orig = current.substituted_from;
      return {
        ...prev,
        exercises: prev.exercises.map((item, i) =>
          i === prev.exerciseIdx ? { ...item, name: orig, substituted_from: null, note: "" } : item
        ),
      };
    });
    setShowSwap(false);
  }, []);

  const selectExercise = (targetIdx: number) => {
    if (!draft) return;
    const ex = draft.exercises[targetIdx];
    if (!ex) return;
    if (ex.skipped) {
      restoreSkippedExercise(targetIdx);
      return;
    }
    const firstOpen = ex.sets.findIndex((s) => !s.done && !s.skipped);
    setEditingSetIdx(null);
    setShowSwap(false);
    setShowSkipPanel(false);
    setDragX(0);
    setDraft({
      ...draft,
      phase: "lifting",
      exerciseIdx: targetIdx,
      setIdx: firstOpen >= 0 ? firstOpen : Math.max(0, ex.sets.length - 1),
      restTargetSec: ex.default_rest_sec,
    });
  };

  const saveWorkout = async () => {
    if (!draft) return;
    const cleanExercises = draft.exercises
      .map((ex) => {
        const doneSets = ex.sets
          .filter((s) => s.done)
          .map((s) => {
            const parsedWeight = parseDecimalValue(s.weight_kg);
            const parsedReps = s.reps.trim() !== "" ? Number(s.reps) : NaN;
            const parsedRir = s.rir.trim() !== "" ? Number(s.rir) : NaN;
            return {
              ...(Number.isFinite(parsedReps) ? { reps: Math.max(0, Math.min(200, Math.round(parsedReps))) } : {}),
              ...(parsedWeight != null ? { weight_kg: Math.max(0, Math.min(1000, parsedWeight)) } : {}),
              ...(Number.isFinite(parsedRir) ? { rir: Math.max(0, Math.min(10, Math.round(parsedRir))) } : {}),
              ...(s.rest_sec != null ? { rest_sec: Math.max(0, Math.min(3600, Math.round(s.rest_sec))) } : {}),
            };
          })
          .filter((s) => Object.keys(s).length > 0);
        if (doneSets.length > 0) {
          return {
            name: ex.name,
            sets: doneSets,
            skipped: false,
            ...(ex.substituted_from ? { substituted_from: ex.substituted_from } : {}),
            ...(ex.note.trim() ? { note: ex.note.trim() } : {}),
          };
        }
        if (ex.skipped) {
          return {
            name: ex.name,
            sets: [],
            skipped: true,
            ...(ex.substituted_from ? { substituted_from: ex.substituted_from } : {}),
            ...(ex.note.trim() ? { note: ex.note.trim() } : {}),
          };
        }
        return null;
      })
      .filter((ex): ex is NonNullable<typeof ex> => ex !== null);
    if (!cleanExercises.length) {
      setError("Complete or explicitly skip at least one exercise before saving.");
      return;
    }

    const durationMin = Math.max(1, Math.round((Date.now() - draft.startedAt) / 60000));
    const payload: PendingWorkoutPayload = {
      date: draft.date || todayISO(),
      session_name: draft.sessionName,
      exercises: cleanExercises,
      duration_min: durationMin,
      notes: draft.notes.trim() || null,
    };

    const finishLocally = (offlineQueued: boolean) => {
      recordLocalHistoryFromPayload(userId, payload);
      clearWorkoutDraft(userId);
      draftRef.current = null;
      setDraft(null);
      setResumedBanner(false);
      setHistoryMap(loadCachedExerciseHistories(userId));
      onSaved({ offlineQueued });
    };

    setBusy(true);
    setError("");
    if (typeof navigator !== "undefined" && !navigator.onLine) {
      enqueuePendingWorkout(userId, payload);
      finishLocally(true);
      setBusy(false);
      return;
    }
    try {
      await api.logWorkout(userId, payload as unknown as Record<string, unknown>);
      finishLocally(false);
    } catch (err) {
      if (isNetworkLikeError(err)) {
        enqueuePendingWorkout(userId, payload);
        finishLocally(true);
      } else {
        setError(err instanceof Error ? err.message : "Could not save workout");
      }
    } finally {
      setBusy(false);
    }
  };

  const discard = () => {
    clearWorkoutDraft(userId);
    draftRef.current = null;
    setDraft(null);
    setResumedBanner(false);
    setError("");
    setEditingSetIdx(null);
    setDragX(0);
    setExiting(null);
  };

  // ==================== IDLE / LAUNCHER ====================
  if (!draft || draft.phase === "idle") {
    const todayExercises = todaySession?.exercises ?? [];
    return (
      <section className="mb-6 rounded-2xl border border-white/[0.08] bg-night-2/95 p-5 shadow-[0_1px_0_0_rgba(255,255,255,0.04)_inset,0_16px_40px_-16px_rgba(0,0,0,0.65)]">
        <div className="mb-4 flex flex-wrap items-center justify-between gap-2">
          <div>
            <h2 className="text-xs font-semibold uppercase tracking-[0.08em] text-mist">
              Start a session
            </h2>
            <p className="mt-0.5 text-sm text-ash">
              Swipe through sets like a deck — next set or exercise peeks on the right.
            </p>
          </div>
          <Button
            variant="ghost"
            onClick={() => setShowCustom((v) => !v)}
            className="text-xs"
          >
            {showCustom ? "Close builder" : "+ Custom session"}
          </Button>
        </div>

        <div className="space-y-4">
          {todayExercises.length > 0 && (
            <div className="relative overflow-hidden rounded-2xl border border-lime/25 bg-gradient-to-br from-lime/[0.1] via-night-3 to-night-3 p-5">
              <div className="flex flex-wrap items-center justify-between gap-4">
                <div className="min-w-0">
                  <div className="flex items-center gap-2">
                    <Badge tone="lime">Today&apos;s plan</Badge>
                    <span className="text-xs text-mist">{todayExercises.length} exercises</span>
                  </div>
                  <h3 className="font-grotesk mt-2 text-2xl font-bold tracking-tight text-cloud">
                    {todaySession?.session_name || "Today's Planned Session"}
                  </h3>
                  <p className="mt-1.5 text-xs leading-relaxed text-mist">
                    {todayExercises.map((e) => `${e.name} ${e.sets}×${e.reps}`).join("  ·  ")}
                  </p>
                </div>
                <Button
                  variant="primary"
                  className="flex items-center gap-2 px-5 py-2.5 text-sm"
                  onClick={() =>
                    void startSession({
                      sessionName: todaySession?.session_name || "Today's Session",
                      exercises: todayExercises,
                    })
                  }
                >
                  <Play className="h-4 w-4 fill-current" /> Start deck
                </Button>
              </div>
            </div>
          )}

          {(programDays.length > 0 || templates.length > 0) && (
            <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-3">
              {programDays.map((d) => (
                <button
                  key={`prog-${d.idx}`}
                  type="button"
                  onClick={() =>
                    void startSession({
                      sessionName: d.name || d.focus || `Day ${d.idx + 1}`,
                      exercises: d.exercises ?? [],
                    })
                  }
                  className="group flex flex-col justify-between rounded-2xl border border-white/[0.08] bg-night-3/80 p-4 text-left transition-all hover:border-lime/35 hover:bg-night-3"
                >
                  <div>
                    <div className="flex items-center justify-between">
                      <span className="text-[10px] font-semibold uppercase tracking-[0.1em] text-lime">
                        Program
                      </span>
                      <Dumbbell className="h-3.5 w-3.5 text-ash transition-colors group-hover:text-lime" />
                    </div>
                    <div className="font-grotesk mt-1.5 text-base font-bold text-cloud">
                      {d.name ? d.name.split("—")[0].trim() : `Day ${d.idx + 1}`}
                    </div>
                    <p className="mt-0.5 text-xs text-mist line-clamp-1">
                      {d.focus || `${d.exercises?.length ?? 0} exercises`}
                    </p>
                  </div>
                  <span className="mt-3 text-[11px] font-medium text-ash group-hover:text-cloud">
                    {d.exercises?.length ?? 0} exercises →
                  </span>
                </button>
              ))}

              {templates.map((t) => (
                <button
                  key={`tpl-${t.id}`}
                  type="button"
                  onClick={() =>
                    void startSession({
                      sessionName: t.name,
                      exercises: t.exercises.map((e) => ({
                        name: e.name,
                        sets: e.sets,
                        reps: e.reps,
                        weight_kg: e.weight_kg,
                        rpe_target: e.rpe_target,
                        rest_sec: e.rest_sec,
                      })),
                    })
                  }
                  className="group flex flex-col justify-between rounded-2xl border border-white/[0.08] bg-night-3/80 p-4 text-left transition-all hover:border-cyan/35 hover:bg-night-3"
                >
                  <div>
                    <div className="flex items-center justify-between">
                      <span className="text-[10px] font-semibold uppercase tracking-[0.1em] text-cyan">
                        Template
                      </span>
                      <Play className="h-3.5 w-3.5 text-ash transition-colors group-hover:text-cyan" />
                    </div>
                    <div className="font-grotesk mt-1.5 text-base font-bold text-cloud">{t.name}</div>
                    <p className="mt-0.5 text-xs text-mist line-clamp-1">
                      {t.exercises.map((e) => e.name).join(", ")}
                    </p>
                  </div>
                  <span className="mt-3 text-[11px] font-medium text-ash group-hover:text-cloud">
                    {t.exercises.length} exercises →
                  </span>
                </button>
              ))}
            </div>
          )}

          {showCustom && (
            <form onSubmit={startCustom} className="space-y-3 rounded-2xl border border-white/[0.08] bg-night-3/70 p-4">
              <datalist id="active-exercise-names">
                {exerciseNames.map((n) => (
                  <option key={n} value={n} />
                ))}
              </datalist>
              <Input
                placeholder="Session name (e.g. Upper A)"
                value={customName}
                onChange={(e) => setCustomName(e.target.value)}
              />
              <div className="space-y-2">
                {customRows.map((row, idx) => (
                  <div key={idx} className="grid grid-cols-12 items-center gap-2">
                    <Input
                      list="active-exercise-names"
                      placeholder="Exercise"
                      value={row.name}
                      onChange={(e) =>
                        setCustomRows((list) =>
                          list.map((r, i) => (i === idx ? { ...r, name: e.target.value } : r))
                        )
                      }
                      className="col-span-5"
                    />
                    <Input
                      type="number"
                      min={1}
                      max={20}
                      placeholder="Sets"
                      title="Sets"
                      value={row.sets}
                      onChange={(e) =>
                        setCustomRows((list) =>
                          list.map((r, i) => (i === idx ? { ...r, sets: e.target.value } : r))
                        )
                      }
                      className="col-span-2"
                    />
                    <Input
                      placeholder="Reps (8-12)"
                      title="Target reps"
                      value={row.reps}
                      onChange={(e) =>
                        setCustomRows((list) =>
                          list.map((r, i) => (i === idx ? { ...r, reps: e.target.value } : r))
                        )
                      }
                      className="col-span-2"
                    />
                    <Input
                      type="number"
                      min={15}
                      max={600}
                      placeholder="Rest s"
                      title="Default rest seconds"
                      value={row.rest_sec}
                      onChange={(e) =>
                        setCustomRows((list) =>
                          list.map((r, i) => (i === idx ? { ...r, rest_sec: e.target.value } : r))
                        )
                      }
                      className="col-span-2"
                    />
                    <button
                      type="button"
                      className="col-span-1 flex justify-center text-ash hover:text-magenta disabled:opacity-30"
                      disabled={customRows.length === 1}
                      onClick={() => setCustomRows((list) => list.filter((_, i) => i !== idx))}
                    >
                      <Trash2 className="h-4 w-4" />
                    </button>
                  </div>
                ))}
              </div>
              <div className="flex flex-wrap items-center gap-3">
                <Button
                  type="button"
                  variant="secondary"
                  onClick={() =>
                    setCustomRows((list) => [...list, { name: "", sets: "3", reps: "8-12", rest_sec: "90" }])
                  }
                >
                  + Add exercise
                </Button>
                <label className="flex items-center gap-2 text-xs text-mist">
                  <input
                    type="checkbox"
                    checked={saveAsTemplate}
                    onChange={(e) => setSaveAsTemplate(e.target.checked)}
                    className="accent-lime"
                  />
                  Save as template
                </label>
                <Button type="submit" variant="primary" className="ml-auto flex items-center gap-1.5">
                  <Play className="h-4 w-4 fill-current" /> Start deck
                </Button>
              </div>
            </form>
          )}
          {error && <p className="text-sm text-magenta">{error}</p>}
        </div>
      </section>
    );
  }

  const elapsedSec = Math.max(0, Math.floor((now - draft.startedAt) / 1000));

  // ==================== SUMMARY ====================
  if (draft.phase === "summary") {
    const durationMin = Math.max(1, Math.round((Date.now() - draft.startedAt) / 60000));
    return (
      <Card
        title={`Workout Complete — ${draft.sessionName}`}
        className="mb-6"
        action={<Badge tone="lime">{summaryStats.doneSets} sets logged</Badge>}
      >
        <div className="space-y-5">
          <div className="grid grid-cols-2 gap-3 sm:grid-cols-4">
            <Stat label="Duration" value={String(durationMin)} unit="min" />
            <Stat label="Total sets" value={String(summaryStats.doneSets)} />
            <Stat label="Total volume" value={summaryStats.volume.toLocaleString()} unit="kg" />
            <Stat label="Avg RIR" value={summaryStats.avgRir != null ? String(summaryStats.avgRir) : "—"} />
          </div>

          <div className="space-y-2">
            {draft.exercises.map((ex, i) => {
              const doneSets = ex.sets.filter((s) => s.done);
              if (!doneSets.length && !ex.skipped) return null;
              if (ex.skipped && !doneSets.length) {
                return (
                  <div key={i} className="flex flex-wrap items-center justify-between gap-2 rounded-xl border border-white/[0.06] bg-night-3/40 px-3.5 py-2.5 text-ash">
                    <span className="text-sm line-through">{ex.name}</span>
                    <div className="flex items-center gap-2">
                      {ex.note && <span className="text-xs italic">{ex.note}</span>}
                      <Badge>Skipped</Badge>
                    </div>
                  </div>
                );
              }
              return (
                <div key={i} className="rounded-xl border border-white/[0.07] bg-night-3/80 p-3.5">
                  <div className="flex flex-wrap items-center gap-2">
                    <span className="text-sm font-semibold text-cloud">{ex.name}</span>
                    {ex.substituted_from && (
                      <Badge tone="amber">ALT · for {ex.substituted_from}</Badge>
                    )}
                    {ex.note && <span className="text-xs italic text-ash">{ex.note}</span>}
                  </div>
                  <div className="mt-2 flex flex-wrap gap-2">
                    {doneSets.map((s, j) => (
                      <span
                        key={j}
                        className="rounded-lg border border-white/[0.07] bg-night-2 px-2.5 py-1 font-mono text-xs text-mist"
                      >
                        {s.weight_kg || "0"} kg × {s.reps || "?"}
                        {s.rir !== "" ? ` · RIR ${s.rir}` : ""}
                        {s.rest_sec != null ? ` · ${formatClock(s.rest_sec)}` : ""}
                      </span>
                    ))}
                  </div>
                </div>
              );
            })}
          </div>

          <div className="grid gap-3 sm:grid-cols-[160px_1fr]">
            <Input
              type="date"
              value={draft.date}
              max={todayISO()}
              onChange={(e) => setDraft({ ...draft, date: e.target.value })}
            />
            <Input
              placeholder="Session notes (optional: felt strong, left shoulder tight...)"
              value={draft.notes}
              onChange={(e) => setDraft({ ...draft, notes: e.target.value })}
            />
          </div>

          {error && <p className="text-sm text-magenta">{error}</p>}

          <div className="flex flex-wrap items-center gap-2">
            <Button
              variant="secondary"
              onClick={() => setDraft({ ...draft, phase: "lifting" })}
              disabled={busy}
            >
              <RotateCcw className="mr-1.5 inline h-3.5 w-3.5" /> Back to deck
            </Button>
            <Button variant="danger" onClick={discard} disabled={busy}>
              Discard
            </Button>
            <Button
              variant="primary"
              className="ml-auto flex items-center gap-2 px-5 py-2.5"
              onClick={() => void saveWorkout()}
              disabled={busy}
            >
              <CheckCircle2 className="h-4 w-4" />
              {busy ? "Saving..." : "Save Workout"}
            </Button>
          </div>
        </div>
      </Card>
    );
  }

  // ==================== SHARED DECK DATA (LIFTING & RESTING) ====================
  const ex = draft.exercises[draft.exerciseIdx];
  const currentSet = ex.sets[draft.setIdx];
  const snap = historyMap[ex.name.trim().toLowerCase()];
  const prevSetRef = snap?.lastSets[draft.setIdx] ?? snap?.lastSets[snap.lastSets.length - 1];

  // Determine the upcoming card (peek card on the right) and the card after it (ghost layer).
  const upcomingRef =
    draft.phase === "resting"
      ? (draft.nextTarget ?? findNextOpenSet(draft.exercises, draft.exerciseIdx, draft.setIdx))
      : findNextOpenSet(draft.exercises, draft.exerciseIdx, draft.setIdx);

  const afterUpcomingRef = upcomingRef
    ? findNextOpenSet(draft.exercises, upcomingRef.exerciseIdx, upcomingRef.setIdx)
    : null;

  const upcomingEx = upcomingRef ? draft.exercises[upcomingRef.exerciseIdx] : null;
  const upcomingSet = upcomingRef && upcomingEx ? upcomingEx.sets[upcomingRef.setIdx] : null;
  const upcomingIsNewExercise =
    upcomingRef != null &&
    (draft.phase === "resting"
      ? upcomingRef.exerciseIdx !== (draft.completedSetRef?.exerciseIdx ?? draft.exerciseIdx)
      : upcomingRef.exerciseIdx !== draft.exerciseIdx);

  const afterEx = afterUpcomingRef ? draft.exercises[afterUpcomingRef.exerciseIdx] : null;

  const hasMoreOpen = upcomingRef != null;

  // Compute hero card transform for swipe gesture / exit animation
  const heroTransform =
    exiting === "left"
      ? "translateX(-115%) rotate(-9deg)"
      : exiting === "right"
        ? "translateX(115%) rotate(9deg)"
        : `translateX(${dragX}px) rotate(${(dragX * 0.032).toFixed(2)}deg)`;
  const heroOpacity = exiting ? 0 : 1;
  const heroTransition = dragging ? "none" : "transform 220ms cubic-bezier(0.22, 1, 0.36, 1), opacity 180ms ease";

  const showDoneStamp = dragX <= -36;
  const showSkipStamp = dragX >= 36 && draft.phase === "lifting";
  const stampOpacity = Math.min(1, (Math.abs(dragX) - 30) / 70);

  // Rest countdown calculations
  const remainingMs = (draft.restEndAt ?? now) - now;
  const remainingSec = Math.ceil(remainingMs / 1000);
  const overtime = remainingSec < 0;
  const elapsedRest = draft.restStartedAt ? Math.max(0, Math.floor((now - draft.restStartedAt) / 1000)) : 0;
  const fraction = draft.restTargetSec > 0 ? Math.max(0, Math.min(1, remainingSec / draft.restTargetSec)) : 0;
  const ringSize = 188;
  const ringStroke = 10;
  const ringRadius = (ringSize - ringStroke) / 2;
  const ringCirc = 2 * Math.PI * ringRadius;

  const stepWeight = (delta: number) => {
    const base = parseDecimalValue(currentSet.weight_kg) ?? 0;
    const nextVal = Math.max(0, Math.round((base + delta) * 2) / 2);
    patchActiveSet(draft.exerciseIdx, draft.setIdx, { weight_kg: String(nextVal) });
  };
  const stepReps = (delta: number) => {
    const base = parseInt(currentSet.reps, 10);
    const nextVal = Number.isFinite(base) ? Math.max(0, base + delta) : Math.max(0, delta);
    patchActiveSet(draft.exerciseIdx, draft.setIdx, { reps: String(nextVal) });
  };

  // ==================== CARD DECK STAGE ====================
  return (
    <section className="mb-6">
      {/* Top compact HUD */}
      <div className="mb-2 rounded-2xl border border-white/[0.08] bg-night-2/95 px-3 py-2.5 sm:mb-3 sm:px-4 sm:py-3">
        <div className="flex items-center justify-between gap-2">
          <div className="flex min-w-0 items-center gap-2">
            <span className="h-2 w-2 shrink-0 rounded-full bg-lime shadow-[0_0_8px_rgba(200,245,66,0.9)]" />
            <span className="font-grotesk truncate text-sm font-bold text-cloud sm:text-base">{draft.sessionName}</span>
            <Badge tone={draft.phase === "resting" ? "amber" : "lime"}>
              {draft.phase === "resting" ? "Rest" : "Active"}
            </Badge>
            {resumedBanner && (
              <span className="hidden items-center rounded-full border border-cyan/30 bg-cyan/10 px-2 py-0.5 text-[10px] font-medium text-cyan sm:inline-flex">
                Resumed from where you left off
              </span>
            )}
          </div>
          <div className="flex shrink-0 items-center gap-2 text-xs text-mist sm:gap-3">
            <span className="flex items-center gap-1 font-mono tabular-nums text-cloud">
              <Clock className="h-3.5 w-3.5 text-lime" /> {formatClock(elapsedSec)}
            </span>
            <span className="hidden font-mono tabular-nums sm:inline">
              {summaryStats.doneSets}/{summaryStats.totalSets} sets
            </span>
            <button
              type="button"
              onClick={() => setMuted((m) => !m)}
              className="rounded-lg p-1 text-mist transition-colors hover:bg-white/[0.05] hover:text-cloud"
              title={muted ? "Unmute timer chime" : "Mute timer chime"}
            >
              {muted ? <VolumeX className="h-4 w-4" /> : <Volume2 className="h-4 w-4" />}
            </button>
            <Button
              type="button"
              variant="secondary"
              className="px-2.5 py-1 text-xs"
              onClick={() => setDraft({ ...draft, phase: "summary", restStartedAt: null, restEndAt: null })}
            >
              Finish
            </Button>
            <button
              type="button"
              onClick={discard}
              className="rounded-lg p-1 text-ash transition-colors hover:bg-magenta/10 hover:text-magenta"
              title="Discard workout"
            >
              <Trash2 className="h-4 w-4" />
            </button>
          </div>
        </div>
        <div className="mt-2 flex items-end gap-1 sm:mt-3 sm:gap-1.5">
          {draft.exercises.map((item, i) => {
            const total = Math.max(1, item.sets.length);
            const doneCount = item.sets.filter((s) => s.done).length;
            const fillPct = item.skipped ? 100 : Math.round((doneCount / total) * 100);
            const isActive = i === draft.exerciseIdx;
            return (
              <button
                key={`${item.name}-${i}`}
                type="button"
                onClick={() => selectExercise(i)}
                style={{ flexGrow: total }}
                title={`${item.name}: ${item.skipped ? "skipped (click to restore)" : `${doneCount}/${total} sets`}`}
                className="group flex min-w-0 flex-1 flex-col gap-1 text-left"
              >
                <div className="hidden items-center justify-between gap-1 text-[10px] leading-none sm:flex">
                  <span
                    className={`truncate font-medium transition-colors ${
                      item.skipped
                        ? "text-ash line-through"
                        : isActive
                          ? "text-lime"
                          : "text-mist group-hover:text-cloud"
                    }`}
                  >
                    {item.name}
                  </span>
                  <span className={`shrink-0 font-mono tabular-nums ${isActive ? "text-lime" : "text-ash"}`}>
                    {item.skipped ? "skip" : `${doneCount}/${total}`}
                  </span>
                </div>
                <div
                  className={`h-2 w-full overflow-hidden rounded-full transition-all ${
                    item.skipped
                      ? "bg-magenta/15"
                      : isActive
                        ? "bg-white/[0.1] ring-1 ring-lime/40"
                        : "bg-white/[0.07] group-hover:bg-white/[0.12]"
                  }`}
                >
                  <div
                    className={`h-full rounded-full transition-all duration-300 ${
                      item.skipped ? "bg-magenta/30" : "bg-grad-primary"
                    }`}
                    style={{ width: `${fillPct}%` }}
                  />
                </div>
              </button>
            );
          })}
        </div>
      </div>

      {/* Horizontal Card Stack Stage (full-bleed on mobile so the peeking card sits cleanly on the right edge) */}
      <div className="relative -mx-4 overflow-hidden px-3 py-2 sm:mx-0 sm:px-0 sm:py-3">
        <div className="flex items-stretch">
          {/* HERO CARD (LEFT / CENTER) */}
          <div
            ref={heroCardRef}
            onPointerDown={handlePointerDown}
            onPointerMove={handlePointerMove}
            onPointerUp={handlePointerEnd}
            onPointerCancel={handlePointerEnd}
            style={{
              transform: heroTransform,
              opacity: heroOpacity,
              transition: heroTransition,
              touchAction: "pan-y",
            }}
            className={`relative z-20 w-[80%] shrink-0 sm:w-[70%] lg:w-[62%] max-w-[540px] rounded-[24px] border border-white/[0.11] bg-night-2 p-4 sm:rounded-[26px] sm:p-6 deck-card-shadow ${
              dragging ? "cursor-grabbing" : "cursor-grab"
            }`}
          >
            {/* Swipe stamps */}
            {showDoneStamp && (
              <div
                style={{ opacity: stampOpacity }}
                className="pointer-events-none absolute right-5 top-5 z-30 rotate-6 rounded-xl border-2 border-lime bg-lime/15 px-3 py-1 font-grotesk text-sm font-bold uppercase tracking-wider text-lime backdrop-blur-sm"
              >
                {draft.phase === "resting" ? "START NEXT →" : "SET DONE ✓"}
              </div>
            )}
            {showSkipStamp && (
              <div
                style={{ opacity: stampOpacity }}
                className="pointer-events-none absolute left-5 top-5 z-30 -rotate-6 rounded-xl border-2 border-magenta bg-magenta/15 px-3 py-1 font-grotesk text-sm font-bold uppercase tracking-wider text-magenta backdrop-blur-sm"
              >
                SKIP
              </div>
            )}

            {draft.phase === "resting" ? (
              /* ---------- REST TIMER HERO CARD ---------- */
              <div className="flex flex-col items-center py-2 text-center">
                <div className="flex items-center gap-1.5 text-[11px] font-bold uppercase tracking-[0.12em] text-cyan">
                  <Timer className="h-4 w-4" />
                  {overtime ? "Rest complete — overtime" : "Recover & get ready"}
                </div>

                <div className="relative my-4 flex items-center justify-center" style={{ width: ringSize, height: ringSize }}>
                  <svg width={ringSize} height={ringSize} className="-rotate-90">
                    <defs>
                      <linearGradient id="restRingVolt" x1="0%" y1="0%" x2="100%" y2="100%">
                        <stop offset="0%" stopColor="#c8f542" />
                        <stop offset="100%" stopColor="#38bdf8" />
                      </linearGradient>
                    </defs>
                    <circle
                      cx={ringSize / 2}
                      cy={ringSize / 2}
                      r={ringRadius}
                      fill="none"
                      stroke="rgba(255,255,255,0.07)"
                      strokeWidth={ringStroke}
                    />
                    <circle
                      cx={ringSize / 2}
                      cy={ringSize / 2}
                      r={ringRadius}
                      fill="none"
                      stroke={overtime ? "#fb7185" : "url(#restRingVolt)"}
                      strokeWidth={ringStroke}
                      strokeLinecap="round"
                      strokeDasharray={`${(overtime ? 1 : fraction) * ringCirc} ${ringCirc}`}
                      className="transition-[stroke-dasharray] duration-500"
                    />
                  </svg>
                  <div className="absolute flex flex-col items-center">
                    <span
                      className={`font-grotesk text-5xl font-bold tabular-nums tracking-tight ${
                        overtime ? "text-magenta" : "text-cloud"
                      }`}
                    >
                      {overtime ? `+${formatClock(remainingSec)}` : formatClock(remainingSec)}
                    </span>
                    <span className="mt-1 font-mono text-xs tabular-nums text-mist">
                      elapsed {formatClock(elapsedRest)}
                    </span>
                  </div>
                </div>

                <div className="flex items-center gap-2">
                  <Button type="button" className="px-3 py-1.5 text-xs font-mono" onClick={() => adjustRest(-15)}>
                    -15s
                  </Button>
                  <Button type="button" className="px-3 py-1.5 text-xs font-mono" onClick={() => adjustRest(15)}>
                    +15s
                  </Button>
                  <Button type="button" className="px-3 py-1.5 text-xs font-mono" onClick={() => adjustRest(30)}>
                    +30s
                  </Button>
                </div>

                <Button
                  type="button"
                  variant="primary"
                  onClick={() => animateAndRun("left", finishRestAndAdvance)}
                  className="mt-6 flex w-full items-center justify-center gap-2 py-3 text-base"
                >
                  {upcomingIsNewExercise ? "Start Next Exercise" : "Start Next Set"}
                  <ChevronRight className="h-5 w-5" />
                </Button>

                <p className="mt-3 text-[11px] text-ash">
                  <kbd className="rounded border border-white/[0.12] bg-night-3 px-1.5 py-0.5 font-mono text-[10px] text-mist">→</kbd>{" "}
                  start next · swipe left · or click next card
                </p>
              </div>
            ) : (
              /* ---------- ACTIVE SET HERO CARD ---------- */
              <div>
                <div className="flex flex-wrap items-start justify-between gap-2">
                  <div className="min-w-0">
                    <div className="flex flex-wrap items-center gap-2">
                      <Badge tone="lime">
                        Set {draft.setIdx + 1} / {ex.sets.length}
                      </Badge>
                      {ex.substituted_from && (
                        <Badge tone="amber">
                          ALT · for {ex.substituted_from}
                          <button
                            type="button"
                            onClick={revertSwap}
                            className="ml-1.5 underline opacity-80 hover:opacity-100"
                            title="Revert to planned exercise"
                          >
                            undo
                          </button>
                        </Badge>
                      )}
                      <span className="text-xs text-mist">Target {ex.target_reps} reps</span>
                      {ex.rpe_target && (
                        <span className="text-xs text-ash">· RPE {ex.rpe_target}</span>
                      )}
                    </div>
                    <h3 className="font-grotesk mt-2 text-xl font-bold leading-tight tracking-tight text-cloud sm:mt-2.5 sm:text-[28px]">
                      {ex.name}
                    </h3>
                    {ex.weight_guidance && (
                      <p className="mt-0.5 text-[11px] text-ash sm:mt-1 sm:text-xs line-clamp-1">{ex.weight_guidance}</p>
                    )}
                  </div>

                  {snap && (
                    <div className="rounded-xl border border-white/[0.08] bg-night-3/90 px-3 py-1.5 text-right text-[11px]">
                      <div className="text-mist">
                        Last:{" "}
                        <span className="font-mono font-medium text-cloud">
                          {prevSetRef?.weight_kg != null ? `${prevSetRef.weight_kg} kg` : "—"} × {prevSetRef?.reps ?? "?"}
                          {prevSetRef?.rir != null ? ` · RIR ${prevSetRef.rir}` : ""}
                        </span>
                      </div>
                      {snap.prWeight != null && (
                        <div className="font-mono font-medium text-amber">PR {snap.prWeight} kg</div>
                      )}
                    </div>
                  )}
                </div>

                {/* Gym-floor flexibility actions: Swap / Move Later / Skip Exercise */}
                <div className="mt-3 flex flex-wrap gap-1.5">
                  <button
                    type="button"
                    onClick={() => {
                      setShowSwap((v) => !v);
                      setShowSkipPanel(false);
                      setSwapInput("");
                      setSwapNote(ex.note || "");
                    }}
                    className={`inline-flex items-center gap-1 rounded-lg border px-2.5 py-1 text-[11px] font-medium transition-colors ${
                      showSwap
                        ? "border-amber/40 bg-amber/15 text-amber"
                        : "border-white/[0.08] bg-night-3/70 text-mist hover:border-white/20 hover:text-cloud"
                    }`}
                  >
                    <ArrowLeftRight className="h-3 w-3" /> Swap / Alt
                  </button>
                  <button
                    type="button"
                    onClick={moveCurrentExerciseLater}
                    disabled={
                      !draft.exercises.some(
                        (item, i) => i !== draft.exerciseIdx && !item.skipped && item.sets.some((s) => !s.done && !s.skipped)
                      )
                    }
                    className="inline-flex items-center gap-1 rounded-lg border border-white/[0.08] bg-night-3/70 px-2.5 py-1 text-[11px] font-medium text-mist transition-colors hover:border-cyan/35 hover:text-cyan disabled:opacity-35"
                    title="Equipment busy? Move this exercise to the end of the queue"
                  >
                    <Clock className="h-3 w-3" /> Move later
                  </button>
                  <button
                    type="button"
                    onClick={() => {
                      setShowSkipPanel((v) => !v);
                      setShowSwap(false);
                    }}
                    className={`inline-flex items-center gap-1 rounded-lg border px-2.5 py-1 text-[11px] font-medium transition-colors ${
                      showSkipPanel
                        ? "border-magenta/40 bg-magenta/15 text-magenta"
                        : "border-white/[0.08] bg-night-3/70 text-mist hover:border-magenta/35 hover:text-magenta"
                    }`}
                  >
                    <SkipForward className="h-3 w-3" /> Skip exercise
                  </button>
                </div>

                {/* Inline Swap / Alternative panel */}
                {showSwap && (
                  <div className="mt-3 space-y-2.5 rounded-2xl border border-amber/30 bg-night-3/95 p-3">
                    <div className="flex items-center justify-between">
                      <span className="text-[11px] font-semibold uppercase tracking-[0.08em] text-amber">
                        Today&apos;s alternative
                      </span>
                      <button type="button" onClick={() => setShowSwap(false)} className="text-ash hover:text-cloud">
                        <X className="h-3.5 w-3.5" />
                      </button>
                    </div>
                    {suggestAlternatives(ex.substituted_from ?? ex.name).length > 0 && (
                      <div className="flex flex-wrap gap-1.5">
                        {suggestAlternatives(ex.substituted_from ?? ex.name)
                          .filter((alt) => alt.toLowerCase() !== ex.name.toLowerCase())
                          .map((alt) => (
                            <button
                              key={alt}
                              type="button"
                              onClick={() => void applySwap(alt, swapNote)}
                              className="rounded-full border border-white/[0.1] bg-night-2 px-2.5 py-1 text-xs text-cloud transition-colors hover:border-amber/40 hover:text-amber"
                            >
                              {alt}
                            </button>
                          ))}
                      </div>
                    )}
                    <datalist id="swap-exercise-names">
                      {exerciseNames.map((n) => (
                        <option key={n} value={n} />
                      ))}
                    </datalist>
                    <div className="grid gap-2 sm:grid-cols-2">
                      <Input
                        list="swap-exercise-names"
                        placeholder="Or type exercise name..."
                        value={swapInput}
                        onChange={(e) => setSwapInput(e.target.value)}
                        className="py-1.5! text-xs"
                      />
                      <Input
                        placeholder="Reason (optional: bench busy)"
                        value={swapNote}
                        onChange={(e) => setSwapNote(e.target.value)}
                        className="py-1.5! text-xs"
                      />
                    </div>
                    <Button
                      type="button"
                      variant="primary"
                      disabled={!swapInput.trim()}
                      onClick={() => void applySwap(swapInput, swapNote)}
                      className="w-full py-1.5 text-xs"
                    >
                      Use alternative for today
                    </Button>
                  </div>
                )}

                {/* Inline Skip Exercise panel */}
                {showSkipPanel && (
                  <div className="mt-3 space-y-2 rounded-2xl border border-magenta/30 bg-night-3/95 p-3">
                    <div className="flex items-center justify-between">
                      <span className="text-[11px] font-semibold uppercase tracking-[0.08em] text-magenta">
                        Skip entire exercise
                      </span>
                      <button type="button" onClick={() => setShowSkipPanel(false)} className="text-ash hover:text-cloud">
                        <X className="h-3.5 w-3.5" />
                      </button>
                    </div>
                    <div className="flex flex-wrap gap-1.5">
                      {SKIP_REASONS.map((reason) => (
                        <button
                          key={reason}
                          type="button"
                          onClick={() => animateAndRun("right", () => skipCurrentExercise(reason))}
                          className="rounded-full border border-magenta/25 bg-magenta/10 px-3 py-1 text-xs font-medium text-magenta transition-colors hover:bg-magenta/20"
                        >
                          {reason}
                        </button>
                      ))}
                      <button
                        type="button"
                        onClick={() => animateAndRun("right", () => skipCurrentExercise(""))}
                        className="rounded-full border border-white/[0.1] bg-night-2 px-3 py-1 text-xs text-mist hover:text-cloud"
                      >
                        Skip without note
                      </button>
                    </div>
                  </div>
                )}

                {/* Weight & Reps steppers — full-width stacked on mobile so inputs are spacious & never trigger swipes */}
                <div data-no-swipe="true" className="mt-3.5 grid grid-cols-1 gap-2.5 sm:mt-5 sm:grid-cols-2 sm:gap-3">
                  <div className="rounded-2xl border border-white/[0.07] bg-night-3/65 p-2.5 sm:p-3">
                    <label className="mb-1.5 block text-[10px] font-semibold uppercase tracking-[0.08em] text-ash sm:mb-2">
                      Weight (kg)
                    </label>
                    <div className="flex items-center gap-1.5">
                      <Button
                        type="button"
                        aria-label="Decrease weight by 2.5 kg"
                        className="h-11 min-w-[48px] shrink-0 px-2.5 font-mono text-xs font-semibold"
                        onClick={() => stepWeight(-2.5)}
                      >
                        -2.5
                      </Button>
                      <input
                        type="text"
                        inputMode="decimal"
                        enterKeyHint="done"
                        autoComplete="off"
                        aria-label="Weight in kg"
                        placeholder="0"
                        value={currentSet.weight_kg}
                        onFocus={(e) => e.currentTarget.select()}
                        onChange={(e) =>
                          patchActiveSet(draft.exerciseIdx, draft.setIdx, {
                            weight_kg: sanitizeDecimalInput(e.target.value),
                          })
                        }
                        className="h-11 min-w-0 flex-1 rounded-xl border border-white/[0.1] bg-night-2/90 px-2 text-center font-grotesk text-2xl font-bold text-cloud placeholder-ash tabular-nums outline-none transition-colors focus:border-lime/60 focus:ring-2 focus:ring-lime/20"
                      />
                      <Button
                        type="button"
                        aria-label="Increase weight by 2.5 kg"
                        className="h-11 min-w-[48px] shrink-0 px-2.5 font-mono text-xs font-semibold"
                        onClick={() => stepWeight(2.5)}
                      >
                        +2.5
                      </Button>
                    </div>
                  </div>

                  <div className="rounded-2xl border border-white/[0.07] bg-night-3/65 p-2.5 sm:p-3">
                    <label className="mb-1.5 block text-[10px] font-semibold uppercase tracking-[0.08em] text-ash sm:mb-2">
                      Reps
                    </label>
                    <div className="flex items-center gap-1.5">
                      <Button
                        type="button"
                        aria-label="Decrease reps by 1"
                        className="flex h-11 min-w-[44px] shrink-0 items-center justify-center px-2.5"
                        onClick={() => stepReps(-1)}
                      >
                        <Minus className="h-4 w-4" />
                      </Button>
                      <input
                        type="text"
                        inputMode="numeric"
                        pattern="[0-9]*"
                        enterKeyHint="done"
                        autoComplete="off"
                        aria-label="Reps"
                        placeholder="0"
                        value={currentSet.reps}
                        onFocus={(e) => e.currentTarget.select()}
                        onChange={(e) =>
                          patchActiveSet(draft.exerciseIdx, draft.setIdx, {
                            reps: sanitizeIntInput(e.target.value),
                          })
                        }
                        className="h-11 min-w-0 flex-1 rounded-xl border border-white/[0.1] bg-night-2/90 px-2 text-center font-grotesk text-2xl font-bold text-cloud placeholder-ash tabular-nums outline-none transition-colors focus:border-lime/60 focus:ring-2 focus:ring-lime/20"
                      />
                      <Button
                        type="button"
                        aria-label="Increase reps by 1"
                        className="flex h-11 min-w-[44px] shrink-0 items-center justify-center px-2.5"
                        onClick={() => stepReps(1)}
                      >
                        <Plus className="h-4 w-4" />
                      </Button>
                    </div>
                  </div>
                </div>

                {/* RIR quick-select pills */}
                <div className="mt-3 sm:mt-4">
                  <div className="mb-1.5 flex items-baseline justify-between sm:mb-2">
                    <label className="text-[10px] font-semibold uppercase tracking-[0.1em] text-ash">
                      RIR · Reps in Reserve
                    </label>
                    {currentSet.rir !== "" && (
                      <span className="font-mono text-[11px] text-mist">
                        ≈ RPE {Math.max(1, 10 - Number(currentSet.rir))}
                      </span>
                    )}
                  </div>
                  <div className="grid grid-cols-6 gap-1.5">
                    {RIR_OPTIONS.map((val) => {
                      const selected = currentSet.rir === String(val);
                      return (
                        <button
                          key={val}
                          type="button"
                          onClick={() =>
                            patchActiveSet(draft.exerciseIdx, draft.setIdx, {
                              rir: selected ? "" : String(val),
                            })
                          }
                          className={`rounded-xl border py-1.5 font-mono text-sm font-bold tabular-nums transition-all active:scale-95 sm:py-2 ${rirPillStyle(val, selected)}`}
                        >
                          {val === 5 ? "5+" : val}
                        </button>
                      );
                    })}
                  </div>
                </div>

                {/* Rest chips */}
                {hasMoreOpen && (
                  <div className="mt-3 flex flex-wrap items-center gap-1.5 sm:mt-4">
                    <span className="mr-1 text-[10px] font-semibold uppercase tracking-[0.1em] text-ash">
                      Rest
                    </span>
                    {REST_PRESETS.map((sec) => {
                      const selected = ex.default_rest_sec === sec;
                      return (
                        <button
                          key={sec}
                          type="button"
                          onClick={() => setRestDuration(sec)}
                          className={`rounded-full border px-2.5 py-0.5 font-mono text-[11px] font-semibold tabular-nums transition-colors ${
                            selected
                              ? "border-cyan/40 bg-cyan/15 text-cyan"
                              : "border-white/[0.08] bg-night-3 text-mist hover:text-cloud"
                          }`}
                        >
                          {sec}s
                        </button>
                      );
                    })}
                  </div>
                )}

                {/* 1-click PC navigation buttons + primary CTA */}
                <div className="mt-4 flex items-stretch gap-2 sm:mt-5">
                  <Button
                    type="button"
                    variant="secondary"
                    onClick={() => animateAndRun("right", skipCurrentSet)}
                    className="flex shrink-0 items-center justify-center gap-1 px-3 py-2.5 text-xs font-semibold text-mist hover:text-magenta sm:px-3.5 sm:py-3"
                    title="Skip current set (←)"
                  >
                    <ChevronLeft className="h-4 w-4" />
                    <span className="hidden sm:inline">Skip</span>
                  </Button>
                  <Button
                    type="button"
                    variant="primary"
                    onClick={() => animateAndRun("left", completeCurrentSet)}
                    className="flex flex-1 items-center justify-center gap-1.5 py-2.5 text-sm sm:gap-2 sm:py-3 sm:text-base"
                    title="Complete set & advance (→)"
                  >
                    {hasMoreOpen ? (
                      <>
                        <span className="sm:hidden">Done · {ex.default_rest_sec}s</span>
                        <span className="hidden sm:inline">Complete Set &amp; Rest ({ex.default_rest_sec}s)</span>
                        <ChevronRight className="h-4 w-4 sm:h-5 sm:w-5" />
                      </>
                    ) : (
                      <>
                        <span className="sm:hidden">Finish Set</span>
                        <span className="hidden sm:inline">Complete Final Set</span>
                        <CheckCircle2 className="h-4 w-4 sm:h-5 sm:w-5" />
                      </>
                    )}
                  </Button>
                </div>

                <div className="mt-2.5 hidden flex-wrap items-center justify-between gap-2 text-[11px] text-ash sm:flex">
                  <span>
                    <kbd className="rounded border border-white/[0.12] bg-night-3 px-1.5 py-0.5 font-mono text-[10px] text-mist">←</kbd>{" "}
                    skip set
                  </span>
                  <span>
                    <kbd className="rounded border border-white/[0.12] bg-night-3 px-1.5 py-0.5 font-mono text-[10px] text-mist">→</kbd>{" "}
                    complete · or click next card
                  </span>
                </div>
              </div>
            )}
          </div>

          {/* RIGHT PEEKING NEXT CARD */}
          <div className="z-10 ml-2.5 w-[64%] shrink-0 sm:ml-3 sm:w-[46%] lg:w-[36%] max-w-[360px] origin-left scale-[0.94] rotate-[1.4deg] py-1.5 transition-transform duration-300 sm:py-2 sm:rotate-[1.6deg]">
            {upcomingRef && upcomingEx && upcomingSet ? (
              <PeekCard
                depth={1}
                label={upcomingIsNewExercise ? "Next exercise" : "Next set"}
                tone={upcomingIsNewExercise ? "lime" : "cyan"}
                exerciseName={upcomingEx.name}
                setLabel={`Set ${upcomingRef.setIdx + 1} of ${upcomingEx.sets.length}`}
                targetReps={upcomingEx.target_reps}
                weight={upcomingSet.weight_kg || undefined}
                rpeTarget={upcomingEx.rpe_target || undefined}
                clickable
                onClick={() => {
                  if (draft.phase === "resting") {
                    animateAndRun("left", finishRestAndAdvance);
                  } else {
                    animateAndRun("left", completeCurrentSet);
                  }
                }}
              />
            ) : (
              <PeekCard
                depth={1}
                label="Final step"
                tone="summary"
                exerciseName="Summary"
                clickable
                onClick={() => {
                  if (draft.phase === "resting") {
                    animateAndRun("left", finishRestAndAdvance);
                  } else {
                    animateAndRun("left", completeCurrentSet);
                  }
                }}
              />
            )}
          </div>

          {/* 3RD GHOST CARD LAYER */}
          {afterUpcomingRef && afterEx && (
            <div className="z-0 -ml-[58%] hidden w-[36%] shrink-0 origin-left scale-[0.88] rotate-[3.2deg] py-4 sm:-ml-[36%] lg:-ml-[28%] lg:block">
              <PeekCard
                depth={2}
                label="Later"
                tone="amber"
                exerciseName={afterEx.name}
                setLabel={`Set ${afterUpcomingRef.setIdx + 1} of ${afterEx.sets.length}`}
              />
            </div>
          )}
        </div>
      </div>

      {/* Bottom Deck Rail: Exercise pills + current set edit chips + quick actions */}
      <div className="mt-2 space-y-2.5 rounded-2xl border border-white/[0.08] bg-night-2/90 p-3.5">
        <div className="flex items-center gap-1.5 overflow-x-auto pb-0.5">
          {draft.exercises.map((item, i) => {
            const doneCount = item.sets.filter((s) => s.done).length;
            const allDone = !item.skipped && doneCount === item.sets.length;
            const active = i === draft.exerciseIdx;
            return (
              <button
                key={i}
                type="button"
                onClick={() => selectExercise(i)}
                title={item.skipped ? "Click to restore skipped exercise" : undefined}
                className={`flex shrink-0 items-center gap-1.5 rounded-full border px-3 py-1 text-xs font-medium transition-colors ${
                  item.skipped
                    ? "border-white/[0.06] bg-night-3/40 text-ash line-through hover:text-mist"
                    : active
                      ? "border-lime/40 bg-lime/[0.12] text-lime"
                      : allDone
                        ? "border-white/[0.07] bg-night-3/70 text-lime/75"
                        : "border-white/[0.07] bg-night-3/60 text-mist hover:text-cloud"
                }`}
              >
                {allDone && <Check className="h-3 w-3" />}
                {item.substituted_from && <span className="text-[10px] font-bold text-amber">ALT</span>}
                <span>{item.name}</span>
                <span className="font-mono text-[10px] opacity-75">
                  {item.skipped ? "skip" : `${doneCount}/${item.sets.length}`}
                </span>
              </button>
            );
          })}
          <button
            type="button"
            onClick={() => setShowReorder((v) => !v)}
            className={`ml-auto flex shrink-0 items-center gap-1 rounded-full border px-2.5 py-1 text-[11px] font-medium transition-colors ${
              showReorder
                ? "border-cyan/40 bg-cyan/15 text-cyan"
                : "border-white/[0.08] bg-night-3/70 text-mist hover:text-cloud"
            }`}
          >
            <ListOrdered className="h-3 w-3" /> Order
          </button>
        </div>

        {showReorder && (
          <div className="space-y-1.5 rounded-xl border border-white/[0.08] bg-night-3/80 p-2.5">
            {draft.exercises.map((item, i) => {
              const doneCount = item.sets.filter((s) => s.done).length;
              const isCurrent = i === draft.exerciseIdx;
              return (
                <div
                  key={`${item.name}-${i}`}
                  className={`flex items-center gap-2 rounded-lg border px-2.5 py-1.5 text-xs ${
                    isCurrent ? "border-lime/35 bg-lime/[0.08]" : "border-white/[0.06] bg-night-2/70"
                  }`}
                >
                  <span className="w-5 font-mono text-ash">{i + 1}.</span>
                  <button
                    type="button"
                    onClick={() => selectExercise(i)}
                    className={`min-w-0 flex-1 truncate text-left font-medium ${
                      item.skipped ? "text-ash line-through" : "text-cloud hover:text-lime"
                    }`}
                  >
                    {item.name}
                  </button>
                  {item.substituted_from && <Badge tone="amber">ALT</Badge>}
                  {item.skipped ? (
                    <button
                      type="button"
                      onClick={() => restoreSkippedExercise(i)}
                      className="text-[11px] font-medium text-cyan hover:underline"
                    >
                      Restore
                    </button>
                  ) : (
                    <span className="font-mono text-[10px] text-mist">
                      {doneCount}/{item.sets.length}
                    </span>
                  )}
                  <button
                    type="button"
                    disabled={i === 0}
                    onClick={() => reorderExercise(i, -1)}
                    className="rounded p-1 text-mist hover:bg-white/[0.06] hover:text-cloud disabled:opacity-25"
                    title="Move up"
                  >
                    <ArrowUp className="h-3.5 w-3.5" />
                  </button>
                  <button
                    type="button"
                    disabled={i === draft.exercises.length - 1}
                    onClick={() => reorderExercise(i, 1)}
                    className="rounded p-1 text-mist hover:bg-white/[0.06] hover:text-cloud disabled:opacity-25"
                    title="Move down"
                  >
                    <ArrowDown className="h-3.5 w-3.5" />
                  </button>
                </div>
              );
            })}
          </div>
        )}

        <div className="flex flex-wrap items-center gap-1.5 border-t border-white/[0.06] pt-2.5">
          {ex.sets.map((s, j) => {
            if (!s.done && !s.skipped) return null;
            return (
              <button
                key={j}
                type="button"
                onClick={() => setEditingSetIdx(editingSetIdx === j ? null : j)}
                className={`rounded-lg border px-2 py-1 font-mono text-[11px] transition-colors ${
                  editingSetIdx === j
                    ? "border-lime/50 bg-lime/15 text-cloud"
                    : s.skipped
                      ? "border-white/[0.06] bg-night-3/50 text-ash line-through"
                      : "border-white/[0.07] bg-night-3 text-mist hover:text-cloud"
                }`}
              >
                S{j + 1}: {s.skipped ? "skip" : `${s.weight_kg || "0"}×${s.reps || "?"}${s.rir !== "" ? ` RIR${s.rir}` : ""}`}
              </button>
            );
          })}

          <div className="ml-auto flex items-center gap-1.5">
            <Button type="button" variant="ghost" className="px-2.5 py-1 text-xs" onClick={addExtraSet}>
              + Set
            </Button>
            {draft.phase === "lifting" && (
              <Button
                type="button"
                variant="ghost"
                className="px-2.5 py-1 text-xs"
                onClick={() => animateAndRun("right", skipCurrentSet)}
              >
                <SkipForward className="mr-1 inline h-3.5 w-3.5" /> Skip
              </Button>
            )}
          </div>
        </div>

        {editingSetIdx != null && ex.sets[editingSetIdx] && (
          <div className="flex flex-wrap items-center gap-2 rounded-xl border border-lime/35 bg-night-3 p-2.5 text-xs">
            <span className="font-semibold text-lime">Edit Set {editingSetIdx + 1}:</span>
            <input
              type="text"
              inputMode="decimal"
              autoComplete="off"
              className="w-20 rounded-lg border border-white/[0.1] bg-night-2 px-2 py-1.5 text-center font-mono text-base text-cloud outline-none focus:border-lime/60 sm:text-xs"
              value={ex.sets[editingSetIdx].weight_kg}
              onFocus={(e) => e.currentTarget.select()}
              onChange={(e) =>
                patchActiveSet(draft.exerciseIdx, editingSetIdx, {
                  weight_kg: sanitizeDecimalInput(e.target.value),
                })
              }
              placeholder="kg"
            />
            <span className="text-ash">×</span>
            <input
              type="text"
              inputMode="numeric"
              pattern="[0-9]*"
              autoComplete="off"
              className="w-16 rounded-lg border border-white/[0.1] bg-night-2 px-2 py-1.5 text-center font-mono text-base text-cloud outline-none focus:border-lime/60 sm:text-xs"
              value={ex.sets[editingSetIdx].reps}
              onFocus={(e) => e.currentTarget.select()}
              onChange={(e) =>
                patchActiveSet(draft.exerciseIdx, editingSetIdx, {
                  reps: sanitizeIntInput(e.target.value),
                })
              }
              placeholder="reps"
            />
            <input
              type="text"
              inputMode="numeric"
              pattern="[0-9]*"
              autoComplete="off"
              className="w-16 rounded-lg border border-white/[0.1] bg-night-2 px-2 py-1.5 text-center font-mono text-base text-cloud outline-none focus:border-lime/60 sm:text-xs"
              value={ex.sets[editingSetIdx].rir}
              onFocus={(e) => e.currentTarget.select()}
              onChange={(e) =>
                patchActiveSet(draft.exerciseIdx, editingSetIdx, {
                  rir: sanitizeIntInput(e.target.value),
                })
              }
              placeholder="RIR"
            />
            <button type="button" onClick={() => setEditingSetIdx(null)} className="ml-auto text-ash hover:text-cloud">
              <X className="h-4 w-4" />
            </button>
          </div>
        )}
      </div>
    </section>
  );
}
