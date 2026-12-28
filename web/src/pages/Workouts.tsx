import { FormEvent, useEffect, useMemo, useRef, useState } from "react";
import { useSearchParams } from "react-router-dom";
import { Bar, BarChart, CartesianGrid, Line, LineChart, ResponsiveContainer, Tooltip, XAxis, YAxis } from "recharts";
import { BookmarkPlus, ChevronDown, ChevronUp, CloudOff, Dumbbell, FileUp, Pencil, Play, Trash2, X } from "lucide-react";
import { api, PlannedExercise, Program, Workout, WorkoutTemplate } from "../api";
import { todayISO, useCachedFetch, useFetch } from "../hooks";
import {
  OFFLINE_QUEUE_EVENT,
  OFFLINE_SYNCED_EVENT,
  PendingWorkout,
  PendingWorkoutPayload,
  enqueuePendingWorkout,
  isNetworkLikeError,
  loadPendingWorkouts,
  parseDecimalValue,
  recordLocalHistoryFromPayload,
  removePendingWorkout,
  sanitizeDecimalInput,
  sanitizeIntInput,
} from "../offlineStore";
import ActiveWorkout, { AutoStartIntent } from "../components/ActiveWorkout";
import { Badge, Button, Card, CHART, Empty, ErrorNote, Input, PageHeader, Select, Spinner, Stat } from "../components/ui";

const WINDOWS = [
  { days: 30, label: "30d" },
  { days: 90, label: "90d" },
  { days: 365, label: "1y" },
] as const;

function ChartLegend({ items }: { items: { label: string; color: string }[] }) {
  return (
    <div className="flex flex-wrap items-center gap-3 text-[11px] text-mist">
      {items.map((item) => (
        <span key={item.label} className="inline-flex items-center gap-1.5">
          <span className="h-2 w-2 rounded-full" style={{ backgroundColor: item.color }} />
          {item.label}
        </span>
      ))}
    </div>
  );
}

function RangeToggle({ value, onChange }: { value: number; onChange: (days: number) => void }) {
  return (
    <div className="inline-flex rounded-xl border border-white/[0.08] bg-night-3/80 p-0.5">
      {WINDOWS.map((w) => (
        <button
          key={w.days}
          type="button"
          onClick={() => onChange(w.days)}
          className={`rounded-lg px-2.5 py-1 text-xs font-semibold transition-colors ${
            value === w.days ? "bg-lime/[0.16] text-lime" : "text-mist hover:text-cloud"
          }`}
        >
          {w.label}
        </button>
      ))}
    </div>
  );
}

function workoutStats(workout: Workout) {
  let volume = 0;
  let setsCount = 0;
  let skippedCount = 0;
  let swappedCount = 0;
  const rirs: number[] = [];
  for (const ex of workout.exercises) {
    if (ex.skipped && !ex.sets.length) {
      skippedCount += 1;
      continue;
    }
    if (ex.substituted_from) swappedCount += 1;
    for (const s of ex.sets) {
      setsCount += 1;
      if (s.reps != null && s.weight_kg != null && s.reps > 0 && s.weight_kg > 0) {
        volume += s.reps * s.weight_kg;
      }
      if (s.rir != null) rirs.push(s.rir);
      else if (s.rpe != null) rirs.push(Math.round((10 - s.rpe) * 10) / 10);
    }
  }
  const avgRir = rirs.length ? Math.round((rirs.reduce((a, b) => a + b, 0) / rirs.length) * 10) / 10 : null;
  return { volume: Math.round(volume), setsCount, avgRir, skippedCount, swappedCount };
}

function isoWeekStart(dateStr: string): string {
  const [y, m, d] = dateStr.split("-").map(Number);
  const dt = new Date(Date.UTC(y, m - 1, d));
  const day = dt.getUTCDay() || 7;
  dt.setUTCDate(dt.getUTCDate() - (day - 1));
  return dt.toISOString().slice(0, 10);
}

function TrainingOverview({
  workouts,
  days,
  onDaysChange,
}: {
  workouts: Workout[];
  days: number;
  onDaysChange: (d: number) => void;
}) {
  const computed = useMemo(() => {
    let totalVolume = 0;
    let totalDuration = 0;
    let durationCount = 0;
    let totalSwaps = 0;
    let totalSkips = 0;
    const allRirs: number[] = [];

    const sessionRows = workouts.map((w) => {
      const s = workoutStats(w);
      totalVolume += s.volume;
      totalSwaps += s.swappedCount;
      totalSkips += s.skippedCount;
      if (w.duration_min != null && w.duration_min > 0) {
        totalDuration += w.duration_min;
        durationCount += 1;
      }
      if (s.avgRir != null) allRirs.push(s.avgRir);
      return {
        label: w.date.slice(5),
        session: w.session_name,
        Volume: s.volume,
        "Avg RIR": s.avgRir,
      };
    });

    const weekMap = new Map<string, { week: string; Sets: number; Sessions: number; Volume: number }>();
    for (const w of workouts) {
      const wk = isoWeekStart(w.date);
      const s = workoutStats(w);
      const existing = weekMap.get(wk) ?? { week: wk.slice(5), Sets: 0, Sessions: 0, Volume: 0 };
      existing.Sets += s.setsCount;
      existing.Sessions += 1;
      existing.Volume += s.volume;
      weekMap.set(wk, existing);
    }
    const weeklyRows = Array.from(weekMap.entries())
      .sort(([a], [b]) => a.localeCompare(b))
      .map(([, v]) => v);

    const weeksSpan = Math.max(1, days / 7);
    const sessionsPerWeek = Math.round((workouts.length / weeksSpan) * 10) / 10;
    const avgDuration = durationCount ? Math.round(totalDuration / durationCount) : null;
    const avgRir = allRirs.length ? Math.round((allRirs.reduce((a, b) => a + b, 0) / allRirs.length) * 10) / 10 : null;
    return { totalVolume, sessionsPerWeek, avgDuration, avgRir, totalSwaps, totalSkips, sessionRows, weeklyRows };
  }, [workouts, days]);

  const volDisplay =
    computed.totalVolume >= 10000
      ? { value: (computed.totalVolume / 1000).toFixed(1), unit: "t" }
      : { value: computed.totalVolume.toLocaleString(), unit: "kg" };

  return (
    <Card
      title={`Training overview · ${days} days`}
      action={<RangeToggle value={days} onChange={onDaysChange} />}
      className="mb-5"
    >
      {!workouts.length ? (
        <Empty>No workouts logged in the last {days} days yet.</Empty>
      ) : (
        <div className="space-y-4">
          <div className="grid grid-cols-2 gap-3 lg:grid-cols-4">
            <Stat
              label="Sessions"
              value={String(workouts.length)}
              delta={`${computed.sessionsPerWeek}/wk avg`}
              deltaGood={null}
            />
            <Stat
              label="Total volume"
              value={volDisplay.value}
              unit={volDisplay.unit}
              delta={`${Math.round(computed.totalVolume / workouts.length).toLocaleString()} kg/session`}
              deltaGood={null}
            />
            <Stat
              label="Avg duration"
              value={computed.avgDuration != null ? String(computed.avgDuration) : "—"}
              unit={computed.avgDuration != null ? "min" : undefined}
            />
            <Stat
              label="Avg RIR"
              value={computed.avgRir != null ? String(computed.avgRir) : "—"}
              delta={
                computed.totalSwaps || computed.totalSkips
                  ? `${computed.totalSwaps} swaps · ${computed.totalSkips} skips`
                  : "100% as planned"
              }
              deltaGood={computed.totalSkips === 0 ? true : null}
            />
          </div>

          <div className="grid gap-5 lg:grid-cols-2">
            <div className="rounded-xl border border-white/[0.06] bg-night-3/40 p-3.5">
              <div className="mb-2 flex flex-wrap items-center justify-between gap-2">
                <p className="text-[11px] font-semibold uppercase tracking-[0.06em] text-mist">
                  Session volume &amp; effort
                </p>
                <ChartLegend
                  items={[
                    { label: "Volume (kg)", color: CHART.colors.cyan },
                    { label: "Avg RIR", color: CHART.colors.violet },
                  ]}
                />
              </div>
              <ResponsiveContainer width="100%" height={200}>
                <LineChart data={computed.sessionRows}>
                  <CartesianGrid {...CHART.grid} />
                  <XAxis dataKey="label" {...CHART.axes} />
                  <YAxis yAxisId="v" {...CHART.axes} width={48} />
                  <YAxis yAxisId="r" orientation="right" domain={[0, 5]} {...CHART.axes} width={28} />
                  <Tooltip {...CHART.tooltip} />
                  <Line
                    yAxisId="v"
                    type="monotone"
                    dataKey="Volume"
                    stroke={CHART.colors.cyan}
                    strokeWidth={2.25}
                    dot={{ r: 3, fill: CHART.colors.cyan, strokeWidth: 0 }}
                    unit=" kg"
                  />
                  <Line
                    yAxisId="r"
                    type="monotone"
                    dataKey="Avg RIR"
                    stroke={CHART.colors.violet}
                    strokeWidth={1.75}
                    connectNulls
                    dot={{ r: 3, fill: CHART.colors.violet, strokeWidth: 0 }}
                  />
                </LineChart>
              </ResponsiveContainer>
            </div>

            <div className="rounded-xl border border-white/[0.06] bg-night-3/40 p-3.5">
              <div className="mb-2 flex flex-wrap items-center justify-between gap-2">
                <p className="text-[11px] font-semibold uppercase tracking-[0.06em] text-mist">
                  Weekly sessions &amp; working sets
                </p>
                <ChartLegend
                  items={[
                    { label: "Working sets", color: CHART.colors.lime },
                    { label: "Sessions", color: CHART.colors.amber },
                  ]}
                />
              </div>
              <ResponsiveContainer width="100%" height={200}>
                <BarChart data={computed.weeklyRows} barGap={6}>
                  <CartesianGrid {...CHART.grid} />
                  <XAxis dataKey="week" {...CHART.axes} />
                  <YAxis yAxisId="s" {...CHART.axes} width={36} />
                  <YAxis yAxisId="n" orientation="right" allowDecimals={false} {...CHART.axes} width={28} />
                  <Tooltip {...CHART.tooltip} />
                  <Bar yAxisId="s" dataKey="Sets" fill={CHART.colors.lime} maxBarSize={22} radius={[6, 6, 0, 0]} />
                  <Bar yAxisId="n" dataKey="Sessions" fill={CHART.colors.amber} maxBarSize={22} radius={[6, 6, 0, 0]} />
                </BarChart>
              </ResponsiveContainer>
            </div>
          </div>
        </div>
      )}
    </Card>
  );
}

function Progression({ userId }: { userId: string }) {
  const [days, setDays] = useState(90);
  const names = useFetch(() => api.exerciseNames(userId, days), [userId, days]);
  const [selected, setSelected] = useState("");
  const exercise = selected || (names.data?.[0] ?? "");
  const weeks = Math.max(4, Math.min(52, Math.round(days / 7)));
  const history = useFetch(
    () => (exercise ? api.exerciseHistory(userId, exercise, days) : Promise.resolve([])),
    [userId, exercise, days]
  );
  const strength = useFetch(
    () => (exercise ? api.strengthSummary(userId, exercise, weeks) : Promise.resolve(null)),
    [userId, exercise, weeks]
  );

  const rows = history.data ?? [];
  const chartRows = rows.map((r) => ({
    date: r.date.slice(5),
    "Top weight": r.best_weight_kg,
    e1RM: r.est_1rm_kg,
    Volume: r.volume_kg,
    "Avg RIR": r.avg_rir,
  }));
  const weeklyRows = (strength.data?.weekly ?? []).map((w) => ({
    week: w.week_start.slice(5),
    Volume: w.volume_kg,
    Sets: w.sets,
  }));
  const latest = rows[rows.length - 1];
  const previous = rows.length > 1 ? rows[rows.length - 2] : null;
  const progress =
    latest && previous && latest.best_weight_kg != null && previous.best_weight_kg != null
      ? latest.best_weight_kg - previous.best_weight_kg
      : null;

  const avgRirOverall = useMemo(() => {
    const vals = rows.map((r) => r.avg_rir).filter((v): v is number => v != null);
    if (!vals.length) return null;
    return Math.round((vals.reduce((a, b) => a + b, 0) / vals.length) * 10) / 10;
  }, [rows]);

  return (
    <Card
      title={`Strength progression · ${days} days`}
      action={
        <div className="flex flex-wrap items-center gap-2">
          <RangeToggle value={days} onChange={setDays} />
          {names.data && names.data.length > 0 && (
            <Select value={exercise} onChange={(e) => setSelected(e.target.value)} className="w-auto! min-w-44 py-1.5!">
              {names.data.map((name) => (
                <option key={name} value={name}>
                  {name}
                </option>
              ))}
            </Select>
          )}
        </div>
      }
    >
      {!names.data || names.data.length === 0 ? (
        <Empty>Log workouts to see per-exercise progression, volume, and effort trends.</Empty>
      ) : (
        <>
          <div className="mb-4 flex flex-wrap gap-x-6 gap-y-2 text-sm">
            <span className="text-mist">
              Top weight:{" "}
              <span className="font-mono font-semibold text-cloud">{latest?.best_weight_kg ?? "—"} kg</span>
              {progress != null && progress !== 0 && (
                <span className={progress > 0 ? "ml-2 font-mono text-xs text-lime" : "ml-2 font-mono text-xs text-magenta"}>
                  {progress > 0 ? "+" : ""}
                  {progress} kg vs prev
                </span>
              )}
            </span>
            <span className="text-mist">
              Est. 1RM:{" "}
              <span className="font-mono font-semibold text-cloud">
                {strength.data?.best_e1rm_kg ?? latest?.est_1rm_kg ?? "—"} kg
              </span>
            </span>
            {strength.data?.pr_weight_kg != null && (
              <span className="text-mist">
                PR:{" "}
                <span className="font-mono font-semibold text-amber">
                  {strength.data.pr_weight_kg} kg × {strength.data.pr_reps}
                </span>
                <span className="ml-1 text-xs text-ash">({strength.data.pr_date})</span>
              </span>
            )}
            <span className="text-mist">
              Avg RIR:{" "}
              <span className="font-mono font-semibold text-violet">
                {latest?.avg_rir ?? avgRirOverall ?? "—"}
              </span>
            </span>
            <span className="text-mist">
              Last volume:{" "}
              <span className="font-mono font-semibold text-cloud">
                {latest ? latest.volume_kg.toLocaleString() : "—"} kg
              </span>
            </span>
          </div>

          <div className="grid gap-5 lg:grid-cols-2">
            <div className="rounded-xl border border-white/[0.06] bg-night-3/40 p-3.5">
              <div className="mb-2 flex flex-wrap items-center justify-between gap-2">
                <p className="text-[11px] font-semibold uppercase tracking-[0.06em] text-mist">
                  Top weight &amp; Est. 1RM
                </p>
                <ChartLegend
                  items={[
                    { label: "Top weight", color: CHART.colors.lime },
                    { label: "Est. 1RM", color: CHART.colors.amber },
                  ]}
                />
              </div>
              <ResponsiveContainer width="100%" height={200}>
                <LineChart data={chartRows}>
                  <CartesianGrid {...CHART.grid} />
                  <XAxis dataKey="date" {...CHART.axes} />
                  <YAxis yAxisId="w" domain={["dataMin - 2.5", "dataMax + 2.5"]} {...CHART.axes} width={40} />
                  <YAxis yAxisId="e" orientation="right" domain={["dataMin - 2.5", "dataMax + 2.5"]} {...CHART.axes} width={40} />
                  <Tooltip {...CHART.tooltip} />
                  <Line
                    yAxisId="w"
                    type="monotone"
                    dataKey="Top weight"
                    stroke={CHART.colors.lime}
                    strokeWidth={2.25}
                    dot={{ r: 3, fill: CHART.colors.lime, strokeWidth: 0 }}
                    activeDot={{ r: 5 }}
                    unit=" kg"
                  />
                  <Line
                    yAxisId="e"
                    type="monotone"
                    dataKey="e1RM"
                    stroke={CHART.colors.amber}
                    strokeWidth={1.75}
                    dot={false}
                    strokeDasharray="4 4"
                    unit=" kg"
                  />
                </LineChart>
              </ResponsiveContainer>
            </div>

            <div className="rounded-xl border border-white/[0.06] bg-night-3/40 p-3.5">
              <div className="mb-2 flex flex-wrap items-center justify-between gap-2">
                <p className="text-[11px] font-semibold uppercase tracking-[0.06em] text-mist">
                  Session volume &amp; Avg RIR
                </p>
                <ChartLegend
                  items={[
                    { label: "Volume (kg)", color: CHART.colors.cyan },
                    { label: "Avg RIR", color: CHART.colors.violet },
                  ]}
                />
              </div>
              <ResponsiveContainer width="100%" height={200}>
                <LineChart data={chartRows}>
                  <CartesianGrid {...CHART.grid} />
                  <XAxis dataKey="date" {...CHART.axes} />
                  <YAxis yAxisId="v" {...CHART.axes} width={48} />
                  <YAxis yAxisId="r" orientation="right" domain={[0, 5]} {...CHART.axes} width={28} />
                  <Tooltip {...CHART.tooltip} />
                  <Line
                    yAxisId="v"
                    type="monotone"
                    dataKey="Volume"
                    stroke={CHART.colors.cyan}
                    strokeWidth={2.25}
                    dot={{ r: 3, fill: CHART.colors.cyan, strokeWidth: 0 }}
                    unit=" kg"
                  />
                  <Line
                    yAxisId="r"
                    type="monotone"
                    dataKey="Avg RIR"
                    stroke={CHART.colors.violet}
                    strokeWidth={1.75}
                    connectNulls
                    dot={{ r: 3, fill: CHART.colors.violet, strokeWidth: 0 }}
                  />
                </LineChart>
              </ResponsiveContainer>
            </div>

            <div className="rounded-xl border border-white/[0.06] bg-night-3/40 p-3.5 lg:col-span-2">
              <div className="mb-2 flex flex-wrap items-center justify-between gap-2">
                <p className="text-[11px] font-semibold uppercase tracking-[0.06em] text-mist">
                  Weekly volume &amp; sets
                </p>
                <ChartLegend
                  items={[
                    { label: "Volume (kg)", color: CHART.colors.cyan },
                    { label: "Sets", color: CHART.colors.lime },
                  ]}
                />
              </div>
              {weeklyRows.length ? (
                <ResponsiveContainer width="100%" height={190}>
                  <BarChart data={weeklyRows} barGap={6}>
                    <CartesianGrid {...CHART.grid} />
                    <XAxis dataKey="week" {...CHART.axes} />
                    <YAxis yAxisId="v" {...CHART.axes} width={52} />
                    <YAxis yAxisId="s" orientation="right" {...CHART.axes} width={28} />
                    <Tooltip {...CHART.tooltip} />
                    <Bar yAxisId="v" dataKey="Volume" fill={CHART.colors.cyan} maxBarSize={24} radius={[6, 6, 0, 0]} />
                    <Bar yAxisId="s" dataKey="Sets" fill={CHART.colors.lime} maxBarSize={24} radius={[6, 6, 0, 0]} />
                  </BarChart>
                </ResponsiveContainer>
              ) : (
                <Empty>No weekly data yet.</Empty>
              )}
            </div>
          </div>

          <div className="mt-4 overflow-x-auto">
            <table className="w-full text-sm">
              <thead>
                <tr className="border-b border-white/[0.07] text-left text-[11px] font-semibold uppercase tracking-[0.06em] text-ash">
                  <th className="py-2 pr-3">Date</th>
                  <th className="py-2 pr-3">Session</th>
                  <th className="py-2 pr-3">Sets</th>
                  <th className="py-2 pr-3 text-right">Avg RIR</th>
                  <th className="py-2 pr-3 text-right">Top</th>
                  <th className="py-2 pr-3 text-right">e1RM</th>
                  <th className="py-2 text-right">Volume</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-white/[0.05]">
                {[...rows]
                  .reverse()
                  .slice(0, 8)
                  .map((r, i) => (
                    <tr key={`${r.date}-${i}`} className="text-cloud transition-colors hover:bg-white/[0.02]">
                      <td className="py-2 pr-3 font-mono text-xs text-mist">{r.date}</td>
                      <td className="py-2 pr-3">
                        <span className="inline-flex flex-wrap items-center gap-1.5">
                          <span>{r.session_name}</span>
                          {r.substituted_from && (
                            <span
                              title={`Alternative for ${r.substituted_from}${r.note ? `: ${r.note}` : ""}`}
                            >
                              <Badge tone="amber">ALT</Badge>
                            </span>
                          )}
                        </span>
                      </td>
                      <td className="py-2 pr-3 font-mono text-xs text-mist">
                        {r.sets
                          .map(
                            (s) =>
                              `${s.reps ?? "?"}${s.weight_kg != null ? `@${s.weight_kg}` : ""}${
                                s.rir != null ? ` rir${s.rir}` : s.rpe != null ? ` rpe${s.rpe}` : ""
                              }${s.rest_sec != null ? ` (${s.rest_sec}s)` : ""}`
                          )
                          .join("  ")}
                      </td>
                      <td className="py-2 pr-3 text-right font-mono text-xs text-violet">{r.avg_rir ?? "—"}</td>
                      <td className="py-2 pr-3 text-right font-mono font-semibold">{r.best_weight_kg ?? "—"}</td>
                      <td className="py-2 pr-3 text-right font-mono text-amber">{r.est_1rm_kg ?? "—"}</td>
                      <td className="py-2 text-right font-mono">{r.volume_kg.toLocaleString()}</td>
                    </tr>
                  ))}
              </tbody>
            </table>
          </div>
        </>
      )}
    </Card>
  );
}

function formatSets(
  sets: { reps?: number | null; weight_kg?: number | null; rpe?: number | null; rir?: number | null; rest_sec?: number | null }[]
): string {
  return sets
    .map((s) => {
      const parts = [s.reps != null ? `${s.reps}` : "?"];
      if (s.weight_kg != null) parts.push(`× ${s.weight_kg}kg`);
      if (s.rir != null) parts.push(`RIR${s.rir}`);
      else if (s.rpe != null) parts.push(`RPE${s.rpe}`);
      if (s.rest_sec != null) parts.push(`${s.rest_sec}s`);
      return parts.join(" ");
    })
    .join(" · ");
}

/* ---- collapsible manual workout logger ---- */

type SetDraft = { reps: string; weight_kg: string; rir: string };
type ExerciseDraft = { name: string; sets: SetDraft[] };

const EMPTY_SET: SetDraft = { reps: "", weight_kg: "", rir: "" };
const emptyExercise = (): ExerciseDraft => ({ name: "", sets: [{ ...EMPTY_SET }] });

function ManualLogCard({
  userId,
  names,
  templates,
  onLogged,
}: {
  userId: string;
  names: string[];
  templates: WorkoutTemplate[];
  onLogged: (info?: { offlineQueued?: boolean }) => void;
}) {
  const [open, setOpen] = useState(false);
  const [date, setDate] = useState(todayISO());
  const [sessionName, setSessionName] = useState("");
  const [duration, setDuration] = useState("");
  const [notes, setNotes] = useState("");
  const [exercises, setExercises] = useState<ExerciseDraft[]>([emptyExercise()]);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");

  const patchExercise = (i: number, patch: Partial<ExerciseDraft>) =>
    setExercises((list) => list.map((ex, j) => (j === i ? { ...ex, ...patch } : ex)));

  const patchSet = (i: number, j: number, patch: Partial<SetDraft>) =>
    setExercises((list) =>
      list.map((ex, ei) =>
        ei === i ? { ...ex, sets: ex.sets.map((s, sj) => (sj === j ? { ...s, ...patch } : s)) } : ex
      )
    );

  const addSet = (i: number) =>
    setExercises((list) =>
      list.map((ex, ei) => {
        if (ei !== i) return ex;
        const last = ex.sets[ex.sets.length - 1] ?? EMPTY_SET;
        return { ...ex, sets: [...ex.sets, { ...last }] };
      })
    );

  const loadTemplate = async (t: WorkoutTemplate) => {
    const drafts = await Promise.all(
      t.exercises.map(async (e) => {
        let weight: number | null = e.weight_kg ?? null;
        try {
          const hist = await api.exerciseHistory(userId, e.name, 90);
          const last = hist[hist.length - 1];
          if (last?.best_weight_kg != null) weight = last.best_weight_kg;
        } catch {
          /* best effort */
        }
        const range = e.reps.match(/(\d+)\s*[-–]\s*(\d+)/);
        const reps = range ? range[2] : (e.reps.match(/\d+/)?.[0] ?? "");
        const rpe = e.rpe_target ? parseFloat(e.rpe_target.split("-").pop() ?? "") : NaN;
        const rir = Number.isFinite(rpe) && rpe > 0 ? String(Math.max(0, Math.round(10 - rpe))) : "";
        const sets: SetDraft[] = Array.from({ length: Math.max(1, e.sets) }, () => ({
          reps,
          weight_kg: weight != null ? String(weight) : "",
          rir,
        }));
        return { name: e.name, sets };
      })
    );
    setExercises(drafts.length ? drafts : [emptyExercise()]);
    setSessionName((current) => current || t.name);
    setError("");
  };

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    const clean = exercises
      .filter((ex) => ex.name.trim())
      .map((ex) => ({
        name: ex.name.trim().slice(0, 120),
        sets: ex.sets
          .map((s) => {
            const w = parseDecimalValue(s.weight_kg);
            const r = s.reps.trim() !== "" ? Number(s.reps) : NaN;
            const rir = s.rir.trim() !== "" ? Number(s.rir) : NaN;
            return {
              ...(Number.isFinite(r) ? { reps: Math.max(0, Math.min(200, Math.round(r))) } : {}),
              ...(w != null ? { weight_kg: Math.max(0, Math.min(1000, w)) } : {}),
              ...(Number.isFinite(rir) ? { rir: Math.max(0, Math.min(10, Math.round(rir))) } : {}),
            };
          })
          .filter((s) => Object.keys(s).length > 0),
      }))
      .filter((ex) => ex.sets.length > 0);
    if (!sessionName.trim()) {
      setError("Give the session a name (e.g. Push A).");
      return;
    }
    if (!clean.length) {
      setError("Add at least one exercise with a name and one filled set.");
      return;
    }

    const payload: PendingWorkoutPayload = {
      date,
      session_name: sessionName.trim(),
      exercises: clean,
      duration_min: duration ? Number(duration) : null,
      notes: notes || null,
    };

    const resetForm = (offlineQueued: boolean) => {
      recordLocalHistoryFromPayload(userId, payload);
      setSessionName("");
      setDuration("");
      setNotes("");
      setExercises([emptyExercise()]);
      setOpen(false);
      onLogged({ offlineQueued });
    };

    setBusy(true);
    setError("");
    if (typeof navigator !== "undefined" && !navigator.onLine) {
      enqueuePendingWorkout(userId, payload);
      resetForm(true);
      setBusy(false);
      return;
    }
    try {
      await api.logWorkout(userId, payload as unknown as Record<string, unknown>);
      resetForm(false);
    } catch (err) {
      if (isNetworkLikeError(err)) {
        enqueuePendingWorkout(userId, payload);
        resetForm(true);
      } else {
        setError(err instanceof Error ? err.message : "Save failed");
      }
    } finally {
      setBusy(false);
    }
  };

  return (
    <Card
      title="Log past workout manually"
      action={
        <Button type="button" variant="ghost" className="px-2.5 py-1 text-xs" onClick={() => setOpen((o) => !o)}>
          {open ? (
            <>
              Hide <ChevronUp className="ml-1 inline h-3.5 w-3.5" />
            </>
          ) : (
            <>
              Expand <ChevronDown className="ml-1 inline h-3.5 w-3.5" />
            </>
          )}
        </Button>
      }
    >
      {!open ? (
        <p className="text-xs text-ash">
          Need to backfill a session you didn&apos;t track live? Expand to enter sets manually.
        </p>
      ) : (
        <form onSubmit={submit} className="space-y-3">
          {templates.length > 0 && (
            <div className="flex flex-wrap items-center gap-2">
              <span className="text-xs text-mist">Prefill:</span>
              {templates.map((t) => (
                <Button key={t.id} type="button" className="px-2.5 py-1 text-xs" onClick={() => void loadTemplate(t)}>
                  {t.name}
                </Button>
              ))}
            </div>
          )}
          <datalist id="exercise-names">
            {names.map((n) => (
              <option key={n} value={n} />
            ))}
          </datalist>
          <div className="grid gap-3 sm:grid-cols-[150px_1fr_110px]">
            <Input type="date" value={date} max={todayISO()} onChange={(e) => setDate(e.target.value)} />
            <Input
              required
              placeholder="Session name (Push A)"
              value={sessionName}
              onChange={(e) => setSessionName(e.target.value)}
            />
            <Input
              type="number"
              min={0}
              max={600}
              placeholder="Minutes"
              value={duration}
              onChange={(e) => setDuration(e.target.value)}
            />
          </div>

          <div className="space-y-3">
            {exercises.map((ex, i) => (
              <div key={i} className="space-y-2 rounded-xl border border-white/[0.07] bg-night-3/70 p-3">
                <div className="flex items-center gap-2">
                  <Input
                    list="exercise-names"
                    placeholder="Exercise (Bench press)"
                    value={ex.name}
                    onChange={(e) => patchExercise(i, { name: e.target.value })}
                    className="flex-1"
                  />
                  <button
                    type="button"
                    className="shrink-0 text-ash hover:text-magenta disabled:opacity-30"
                    disabled={exercises.length === 1}
                    onClick={() => setExercises(exercises.filter((_, j) => j !== i))}
                    title="Remove exercise"
                  >
                    <Trash2 className="h-4 w-4" />
                  </button>
                </div>
                <div className="space-y-1.5">
                  {ex.sets.map((s, j) => (
                    <div key={j} className="flex items-center gap-2">
                      <span className="w-8 shrink-0 font-mono text-xs tabular-nums text-ash">S{j + 1}</span>
                      <input
                        type="text"
                        inputMode="numeric"
                        pattern="[0-9]*"
                        autoComplete="off"
                        placeholder="reps"
                        value={s.reps}
                        onChange={(e) => patchSet(i, j, { reps: sanitizeIntInput(e.target.value) })}
                        className="w-16 rounded-xl border border-white/[0.09] bg-night-3/90 px-2 py-2 text-center font-mono text-base text-cloud placeholder-ash outline-none focus:border-lime/50 sm:w-20 sm:text-sm"
                      />
                      <span className="text-xs text-ash">×</span>
                      <input
                        type="text"
                        inputMode="decimal"
                        autoComplete="off"
                        placeholder="kg"
                        value={s.weight_kg}
                        onChange={(e) => patchSet(i, j, { weight_kg: sanitizeDecimalInput(e.target.value) })}
                        className="w-20 rounded-xl border border-white/[0.09] bg-night-3/90 px-2 py-2 text-center font-mono text-base text-cloud placeholder-ash outline-none focus:border-lime/50 sm:w-24 sm:text-sm"
                      />
                      <input
                        type="text"
                        inputMode="numeric"
                        pattern="[0-9]*"
                        autoComplete="off"
                        placeholder="RIR"
                        value={s.rir}
                        onChange={(e) => patchSet(i, j, { rir: sanitizeIntInput(e.target.value) })}
                        className="w-14 rounded-xl border border-white/[0.09] bg-night-3/90 px-2 py-2 text-center font-mono text-base text-cloud placeholder-ash outline-none focus:border-lime/50 sm:w-16 sm:text-sm"
                      />
                      <button
                        type="button"
                        className="text-ash hover:text-magenta disabled:opacity-30"
                        disabled={ex.sets.length === 1}
                        onClick={() => patchExercise(i, { sets: ex.sets.filter((_, k) => k !== j) })}
                      >
                        <X className="h-3.5 w-3.5" />
                      </button>
                    </div>
                  ))}
                </div>
                <Button type="button" variant="ghost" onClick={() => addSet(i)} className="px-2 py-1 text-xs">
                  + Add set
                </Button>
              </div>
            ))}
          </div>

          <div className="flex flex-wrap items-center gap-2">
            <Button type="button" variant="secondary" onClick={() => setExercises([...exercises, emptyExercise()])}>
              + Add exercise
            </Button>
            <Button type="submit" variant="primary" disabled={busy} className="ml-auto">
              {busy ? "Saving..." : "Save workout"}
            </Button>
          </div>
          <Input placeholder="Notes (optional)" value={notes} onChange={(e) => setNotes(e.target.value)} />
          {error && <p className="text-sm text-magenta">{error}</p>}
        </form>
      )}
    </Card>
  );
}

/* ---- structured template builder ---- */

type TemplateRowDraft = {
  name: string;
  sets: string;
  reps: string;
  weight_kg: string;
  rpe_target: string;
  rest_sec: string;
};

const emptyTemplateRow = (): TemplateRowDraft => ({
  name: "",
  sets: "3",
  reps: "8-12",
  weight_kg: "",
  rpe_target: "8",
  rest_sec: "90",
});

function TemplatesCard({
  userId,
  names,
  templates,
  activeTraining,
  onReload,
  onProgramImported,
  onStartTemplate,
}: {
  userId: string;
  names: string[];
  templates: WorkoutTemplate[];
  activeTraining: Program | null;
  onReload: () => void;
  onProgramImported: () => void;
  onStartTemplate: (t: WorkoutTemplate) => void;
}) {
  const [editing, setEditing] = useState<boolean>(false);
  const [name, setName] = useState("");
  const [rows, setRows] = useState<TemplateRowDraft[]>([emptyTemplateRow()]);
  const [error, setError] = useState("");
  const [notice, setNotice] = useState("");
  const [importing, setImporting] = useState(false);
  const fileInputRef = useRef<HTMLInputElement | null>(null);

  const seed = async () => {
    await api.seedWorkoutTemplates(userId);
    onReload();
  };

  const fromActivePlan = async () => {
    if (!activeTraining) return;
    setError("");
    setNotice("");
    setImporting(true);
    try {
      const created = await api.createTemplatesFromProgram(userId, activeTraining.id);
      setNotice(
        created.length
          ? `Created/updated: ${created.map((t) => t.name).join(", ")}`
          : "No workout days with exercises found in active plan."
      );
      onReload();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not extract templates");
    } finally {
      setImporting(false);
    }
  };

  const handlePdfPick = async (file: File | null) => {
    if (!file) return;
    setError("");
    setNotice("");
    setImporting(true);
    try {
      const res = await api.importProgramPdf(userId, file, { activate: true, createTemplates: true });
      setNotice(
        `Imported "${res.program.name}" — templates: ${res.templates.map((t) => t.name).join(", ") || "none"}`
      );
      onReload();
      onProgramImported();
    } catch (err) {
      setError(err instanceof Error ? err.message : "PDF import failed");
    } finally {
      setImporting(false);
      if (fileInputRef.current) fileInputRef.current.value = "";
    }
  };

  const openNew = () => {
    setName("");
    setRows([emptyTemplateRow()]);
    setError("");
    setEditing((e) => !e);
  };

  const openEdit = (t: WorkoutTemplate) => {
    setName(t.name);
    setRows(
      t.exercises.map((e) => ({
        name: e.name,
        sets: String(e.sets),
        reps: e.reps,
        weight_kg: e.weight_kg != null ? String(e.weight_kg) : "",
        rpe_target: e.rpe_target ?? "",
        rest_sec: e.rest_sec != null ? String(e.rest_sec) : "90",
      }))
    );
    setError("");
    setEditing(true);
  };

  const save = async (e: FormEvent) => {
    e.preventDefault();
    setError("");
    const clean = rows
      .filter((r) => r.name.trim())
      .map((r) => ({
        name: r.name.trim().slice(0, 120),
        sets: Math.max(1, Math.min(20, Number(r.sets) || 3)),
        reps: r.reps.trim() || "8",
        weight_kg: r.weight_kg !== "" ? Number(r.weight_kg) : null,
        rpe_target: r.rpe_target.trim(),
        rest_sec: r.rest_sec !== "" ? Math.max(15, Math.min(600, Number(r.rest_sec) || 90)) : null,
      }));
    if (!name.trim() || !clean.length) {
      setError("Template name and at least one exercise are required.");
      return;
    }
    try {
      await api.saveWorkoutTemplate(userId, { name: name.trim(), exercises: clean });
      setName("");
      setRows([emptyTemplateRow()]);
      setEditing(false);
      onReload();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Save failed");
    }
  };

  return (
    <Card
      title="Templates"
      action={
        <div className="flex flex-wrap gap-2">
          <input
            ref={fileInputRef}
            type="file"
            accept="application/pdf,.pdf"
            className="hidden"
            onChange={(e) => void handlePdfPick(e.target.files?.[0] ?? null)}
          />
          <Button
            type="button"
            disabled={importing}
            onClick={() => fileInputRef.current?.click()}
            className="inline-flex items-center gap-1 text-xs"
          >
            <FileUp className="h-3.5 w-3.5 text-lime" />
            {importing ? "Importing..." : "Import PDF"}
          </Button>
          {activeTraining && (
            <Button
              type="button"
              disabled={importing}
              onClick={() => void fromActivePlan()}
              className="text-xs"
            >
              From active plan
            </Button>
          )}
          <Button type="button" onClick={() => void seed()} className="text-xs">
            Load starters
          </Button>
          <Button type="button" onClick={openNew} className="text-xs">
            <BookmarkPlus className="mr-1 inline h-3.5 w-3.5" />
            New
          </Button>
        </div>
      }
    >
      {notice && <p className="mb-3 text-xs font-medium text-lime">{notice}</p>}
      {!editing && error && <p className="mb-3 text-xs text-magenta">{error}</p>}
      {editing && (
        <form onSubmit={save} className="mb-4 space-y-3 rounded-2xl border border-white/[0.08] bg-night-3/70 p-4">
          <datalist id="template-exercise-names">
            {names.map((n) => (
              <option key={n} value={n} />
            ))}
          </datalist>
          <Input placeholder="Template name (e.g. Push Day)" value={name} onChange={(e) => setName(e.target.value)} />
          <div className="space-y-2">
            {rows.map((r, idx) => (
              <div key={idx} className="grid grid-cols-12 items-center gap-2">
                <Input
                  list="template-exercise-names"
                  placeholder="Exercise"
                  value={r.name}
                  onChange={(e) => setRows((list) => list.map((x, i) => (i === idx ? { ...x, name: e.target.value } : x)))}
                  className="col-span-4"
                />
                <Input
                  type="number"
                  min={1}
                  max={20}
                  placeholder="Sets"
                  title="Sets"
                  value={r.sets}
                  onChange={(e) => setRows((list) => list.map((x, i) => (i === idx ? { ...x, sets: e.target.value } : x)))}
                  className="col-span-2 sm:col-span-1"
                />
                <Input
                  placeholder="Reps"
                  title="Target reps (e.g. 6-8)"
                  value={r.reps}
                  onChange={(e) => setRows((list) => list.map((x, i) => (i === idx ? { ...x, reps: e.target.value } : x)))}
                  className="col-span-2"
                />
                <Input
                  type="number"
                  step="0.5"
                  placeholder="kg"
                  title="Default weight (optional)"
                  value={r.weight_kg}
                  onChange={(e) =>
                    setRows((list) => list.map((x, i) => (i === idx ? { ...x, weight_kg: e.target.value } : x)))
                  }
                  className="col-span-2 sm:col-span-2"
                />
                <Input
                  placeholder="RPE"
                  title="Target RPE"
                  value={r.rpe_target}
                  onChange={(e) =>
                    setRows((list) => list.map((x, i) => (i === idx ? { ...x, rpe_target: e.target.value } : x)))
                  }
                  className="hidden sm:col-span-1 sm:block"
                />
                <Input
                  type="number"
                  min={15}
                  max={600}
                  placeholder="Rest s"
                  title="Rest seconds"
                  value={r.rest_sec}
                  onChange={(e) =>
                    setRows((list) => list.map((x, i) => (i === idx ? { ...x, rest_sec: e.target.value } : x)))
                  }
                  className="col-span-1"
                />
                <button
                  type="button"
                  className="col-span-1 flex justify-center text-ash hover:text-magenta disabled:opacity-30"
                  disabled={rows.length === 1}
                  onClick={() => setRows((list) => list.filter((_, i) => i !== idx))}
                >
                  <Trash2 className="h-4 w-4" />
                </button>
              </div>
            ))}
          </div>
          {error && <p className="text-sm text-magenta">{error}</p>}
          <div className="flex flex-wrap items-center gap-2">
            <Button type="button" variant="secondary" onClick={() => setRows((list) => [...list, emptyTemplateRow()])}>
              + Add exercise
            </Button>
            <Button type="button" variant="ghost" onClick={() => setEditing(false)}>
              Cancel
            </Button>
            <Button type="submit" variant="primary" className="ml-auto">
              Save template
            </Button>
          </div>
        </form>
      )}
      {!templates.length ? (
        <Empty>
          No templates yet. Click &quot;Load starters&quot; for Push/Pull/Legs, or build your own structured deck.
        </Empty>
      ) : (
        <ul className="space-y-2">
          {templates.map((t) => (
            <li
              key={t.id}
              className="flex flex-wrap items-center justify-between gap-3 rounded-xl border border-white/[0.06] bg-night-3/65 p-3.5"
            >
              <div className="min-w-0 flex-1">
                <span className="font-grotesk text-sm font-bold text-cloud">{t.name}</span>
                <p className="mt-0.5 text-xs text-mist">
                  {t.exercises
                    .map(
                      (e) =>
                        `${e.name} ${e.sets}×${e.reps}${e.rest_sec ? ` (${e.rest_sec}s)` : ""}`
                    )
                    .join(" · ")}
                </p>
              </div>
              <div className="flex shrink-0 items-center gap-1.5">
                <Button
                  type="button"
                  variant="primary"
                  className="flex items-center gap-1 px-3 py-1.5 text-xs"
                  onClick={() => onStartTemplate(t)}
                >
                  <Play className="h-3 w-3 fill-current" /> Start
                </Button>
                <button
                  type="button"
                  className="rounded-lg p-1.5 text-ash transition-colors hover:bg-white/[0.05] hover:text-cloud"
                  onClick={() => openEdit(t)}
                  title="Edit template"
                >
                  <Pencil className="h-4 w-4" />
                </button>
                <button
                  type="button"
                  className="rounded-lg p-1.5 text-ash transition-colors hover:bg-magenta/10 hover:text-magenta"
                  onClick={async () => {
                    await api.deleteWorkoutTemplate(userId, t.name);
                    onReload();
                  }}
                  title="Delete template"
                >
                  <Trash2 className="h-4 w-4" />
                </button>
              </div>
            </li>
          ))}
        </ul>
      )}
    </Card>
  );
}

function WorkoutCard({ userId, workout, onDeleted }: { userId: string; workout: Workout; onDeleted: () => void }) {
  const stats = workoutStats(workout);
  const remove = async () => {
    await api.deleteWorkout(userId, workout.id);
    onDeleted();
  };
  return (
    <div className="rounded-xl border border-white/[0.06] bg-night-3/65 p-4 transition-colors hover:border-white/[0.12]">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <div className="flex flex-wrap items-center gap-2">
          <Dumbbell className="h-4 w-4 text-lime" />
          <span className="font-grotesk text-sm font-bold text-cloud">{workout.session_name}</span>
          {workout.duration_min != null && <Badge>{workout.duration_min} min</Badge>}
          {stats.volume > 0 && <Badge tone="lime">{stats.volume.toLocaleString()} kg</Badge>}
          {stats.avgRir != null && <Badge>RIR {stats.avgRir}</Badge>}
        </div>
        <div className="flex items-center gap-3">
          <span className="font-mono text-xs text-mist">{workout.date}</span>
          <button onClick={() => void remove()} className="text-ash transition-colors hover:text-magenta">
            <Trash2 className="h-4 w-4" />
          </button>
        </div>
      </div>
      <ul className="mt-3 space-y-1.5">
        {workout.exercises.map((exercise, index) => {
          const isSkipped = Boolean(exercise.skipped && !exercise.sets.length);
          return (
            <li key={index} className="flex flex-wrap items-center justify-between gap-2 text-sm">
              <span className="inline-flex flex-wrap items-center gap-1.5">
                <span className={isSkipped ? "text-ash line-through" : "text-cloud"}>{exercise.name}</span>
                {exercise.substituted_from && (
                  <Badge tone="amber">ALT · for {exercise.substituted_from}</Badge>
                )}
              </span>
              {isSkipped ? (
                <span className="inline-flex items-center gap-1.5">
                  {exercise.note && <span className="text-xs italic text-ash">{exercise.note}</span>}
                  <Badge>Skipped</Badge>
                </span>
              ) : (
                <span className="shrink-0 font-mono text-xs text-mist">{formatSets(exercise.sets)}</span>
              )}
            </li>
          );
        })}
      </ul>
      {workout.notes && <p className="mt-2.5 text-xs italic text-mist">{workout.notes}</p>}
    </div>
  );
}

export default function Workouts({ userId }: { userId: string }) {
  const [searchParams, setSearchParams] = useSearchParams();
  const [overviewDays, setOverviewDays] = useState(90);
  const workouts = useCachedFetch(
    `coach_cache_${userId}_workouts_${overviewDays}`,
    () => api.workouts(userId, overviewDays),
    [userId, overviewDays]
  );
  const session = useCachedFetch(
    `coach_cache_${userId}_today_session`,
    () => api.todaySession(userId),
    [userId]
  );
  const names = useCachedFetch(
    `coach_cache_${userId}_exercise_names`,
    () => api.exerciseNames(userId, 365),
    [userId]
  );
  const templates = useCachedFetch(
    `coach_cache_${userId}_workout_templates`,
    () => api.workoutTemplates(userId),
    [userId]
  );
  const programs = useCachedFetch(
    `coach_cache_${userId}_programs_active`,
    () => api.programs(userId, "active"),
    [userId]
  );
  const [templateIntent, setTemplateIntent] = useState<AutoStartIntent | null>(null);
  const [sessionActive, setSessionActive] = useState(false);
  const [pendingWorkouts, setPendingWorkouts] = useState<PendingWorkout[]>(() => loadPendingWorkouts(userId));
  const [savedOfflineNotice, setSavedOfflineNotice] = useState(false);

  useEffect(() => {
    const refreshPending = () => setPendingWorkouts(loadPendingWorkouts(userId));
    refreshPending();
    const onSynced = () => {
      refreshPending();
      workouts.reload();
      session.reload();
      names.reload();
    };
    window.addEventListener(OFFLINE_QUEUE_EVENT, refreshPending);
    window.addEventListener(OFFLINE_SYNCED_EVENT, onSynced);
    return () => {
      window.removeEventListener(OFFLINE_QUEUE_EVENT, refreshPending);
      window.removeEventListener(OFFLINE_SYNCED_EVENT, onSynced);
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [userId]);

  useEffect(() => {
    if (!savedOfflineNotice) return;
    const id = window.setTimeout(() => setSavedOfflineNotice(false), 6000);
    return () => window.clearTimeout(id);
  }, [savedOfflineNotice]);

  const activeTraining = (programs.data ?? []).find((p) => p.kind === "training") ?? null;

  const urlAutoStart = useMemo<AutoStartIntent | null>(() => {
    const startToday = searchParams.get("start");
    const progDayRaw = searchParams.get("programDay");
    const tplName = searchParams.get("template");

    if (startToday === "today" && session.data?.exercises?.length) {
      return {
        key: "url:today",
        spec: {
          sessionName: session.data.session_name || "Today's Planned Session",
          exercises: session.data.exercises,
        },
      };
    }
    if (progDayRaw != null && activeTraining) {
      const idx = Number(progDayRaw);
      const weeks = (activeTraining.payload?.weeks ?? []) as {
        days?: { name?: string; focus?: string; exercises?: PlannedExercise[] }[];
      }[];
      const day = weeks[0]?.days?.[idx];
      if (day?.exercises?.length) {
        return {
          key: `url:day:${idx}`,
          spec: {
            sessionName: day.name || day.focus || `Day ${idx + 1}`,
            exercises: day.exercises,
          },
        };
      }
    }
    if (tplName && templates.data) {
      const tpl = templates.data.find((t) => t.name.toLowerCase() === tplName.toLowerCase());
      if (tpl) {
        return {
          key: `url:tpl:${tpl.id}`,
          spec: {
            sessionName: tpl.name,
            exercises: tpl.exercises,
          },
        };
      }
    }
    return null;
  }, [searchParams, session.data, activeTraining, templates.data]);

  const effectiveAutoStart = templateIntent ?? urlAutoStart;

  if (
    workouts.loading &&
    !workouts.data &&
    !templates.data &&
    !session.data &&
    typeof navigator !== "undefined" &&
    navigator.onLine
  ) {
    return <Spinner />;
  }

  return (
    <div>
      <div className={sessionActive ? "hidden md:block" : ""}>
        <PageHeader
          title="Workouts"
          subtitle="Swipe through sets, track RIR & rest automatically, and watch your strength curve."
        />
      </div>

      {savedOfflineNotice && (
        <div className="mb-4 flex items-center gap-2 rounded-2xl border border-amber/30 bg-amber/[0.1] px-4 py-2.5 text-xs font-medium text-amber">
          <CloudOff className="h-4 w-4 shrink-0" />
          <span>Saved locally on this device — it will sync automatically once internet returns.</span>
        </div>
      )}

      <ActiveWorkout
        userId={userId}
        todaySession={session.data ?? null}
        activeTraining={activeTraining}
        templates={templates.data ?? []}
        exerciseNames={names.data ?? []}
        autoStart={effectiveAutoStart}
        onActiveChange={setSessionActive}
        onTemplateCreated={templates.reload}
        onSaved={(info) => {
          if (info?.offlineQueued) {
            setSavedOfflineNotice(true);
          } else {
            workouts.reload();
            session.reload();
            names.reload();
          }
          setTemplateIntent(null);
          if (searchParams.toString()) setSearchParams({}, { replace: true });
        }}
      />

      <TrainingOverview
        workouts={workouts.data ?? []}
        days={overviewDays}
        onDaysChange={setOverviewDays}
      />

      <div className="mb-5">
        <Progression userId={userId} />
      </div>

      <div className="mb-5">
        <TemplatesCard
          userId={userId}
          names={names.data ?? []}
          templates={templates.data ?? []}
          activeTraining={activeTraining}
          onReload={templates.reload}
          onProgramImported={() => {
            programs.reload();
            session.reload();
            templates.reload();
          }}
          onStartTemplate={(t) =>
            setTemplateIntent({
              key: `tpl:${t.id}:${Date.now()}`,
              spec: {
                sessionName: t.name,
                exercises: t.exercises,
              },
            })
          }
        />
      </div>

      <div className="grid gap-5 lg:grid-cols-2">
        <ManualLogCard
          userId={userId}
          names={names.data ?? []}
          templates={templates.data ?? []}
          onLogged={(info) => {
            if (info?.offlineQueued) {
              setSavedOfflineNotice(true);
            } else {
              workouts.reload();
              session.reload();
              names.reload();
            }
          }}
        />

        <Card title="Recent sessions">
          {pendingWorkouts.length > 0 && (
            <div className="mb-3 space-y-2.5">
              {pendingWorkouts.map((pending) => (
                <div
                  key={pending.id}
                  className="rounded-xl border border-amber/30 bg-amber/[0.06] p-4"
                >
                  <div className="flex flex-wrap items-center justify-between gap-2">
                    <div className="flex flex-wrap items-center gap-2">
                      <CloudOff className="h-4 w-4 text-amber" />
                      <span className="font-grotesk text-sm font-bold text-cloud">
                        {pending.payload.session_name}
                      </span>
                      <Badge tone="amber">Pending sync</Badge>
                      {pending.payload.duration_min != null && <Badge>{pending.payload.duration_min} min</Badge>}
                    </div>
                    <div className="flex items-center gap-3">
                      <span className="font-mono text-xs text-mist">{pending.payload.date}</span>
                      <button
                        type="button"
                        onClick={() => removePendingWorkout(userId, pending.id)}
                        className="text-ash transition-colors hover:text-magenta"
                        title="Discard pending workout"
                      >
                        <Trash2 className="h-4 w-4" />
                      </button>
                    </div>
                  </div>
                  <ul className="mt-2.5 space-y-1">
                    {pending.payload.exercises.map((exercise, index) => (
                      <li key={index} className="flex flex-wrap items-center justify-between gap-2 text-sm">
                        <span className={exercise.skipped && !exercise.sets.length ? "text-ash line-through" : "text-cloud"}>
                          {exercise.name}
                        </span>
                        {exercise.skipped && !exercise.sets.length ? (
                          <Badge>Skipped</Badge>
                        ) : (
                          <span className="shrink-0 font-mono text-xs text-mist">{formatSets(exercise.sets)}</span>
                        )}
                      </li>
                    ))}
                  </ul>
                  {pending.lastError && (
                    <p className="mt-2 text-xs text-magenta">Sync error: {pending.lastError}</p>
                  )}
                </div>
              ))}
            </div>
          )}
          {workouts.error ? (
            <ErrorNote error={workouts.error} />
          ) : workouts.data && workouts.data.length ? (
            <div className="space-y-3">
              {[...workouts.data].reverse().slice(0, 15).map((workout) => (
                <WorkoutCard key={workout.id} userId={userId} workout={workout} onDeleted={workouts.reload} />
              ))}
            </div>
          ) : pendingWorkouts.length === 0 ? (
            <Empty>No workouts logged yet.</Empty>
          ) : null}
        </Card>
      </div>
    </div>
  );
}
