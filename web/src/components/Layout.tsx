import { useEffect, useState } from "react";
import { NavLink, Outlet, useLocation, useNavigate } from "react-router-dom";
import {
  Activity,
  ArrowRight,
  Brain,
  CalendarDays,
  CalendarRange,
  Coins,
  Dumbbell,
  HeartPulse,
  LayoutDashboard,
  Ruler,
  Settings,
  TrendingUp,
  Utensils,
} from "lucide-react";
import { UserSummary } from "../api";
import { ActiveDraftSummary, getActiveDraftSummary, storageKey, WORKOUT_DRAFT_EVENT } from "../workoutDraft";

const NAV_GROUPS = [
  {
    label: "Overview",
    items: [
      { to: "/", label: "Today", icon: LayoutDashboard, end: true },
      { to: "/trends", label: "Trends", icon: TrendingUp },
      { to: "/calendar", label: "Calendar", icon: CalendarRange },
    ],
  },
  {
    label: "Training & Fuel",
    items: [
      { to: "/workouts", label: "Workouts", icon: Dumbbell },
      { to: "/plan", label: "Plan", icon: CalendarDays },
      { to: "/nutrition", label: "Nutrition", icon: Utensils },
      { to: "/cardio", label: "Cardio", icon: HeartPulse },
      { to: "/measures", label: "Measures", icon: Ruler },
    ],
  },
  {
    label: "System",
    items: [
      { to: "/memory", label: "Memory", icon: Brain },
      { to: "/cost", label: "Cost", icon: Coins },
      { to: "/settings", label: "Settings", icon: Settings },
    ],
  },
];

const FLAT_NAV = NAV_GROUPS.flatMap((g) => g.items);

function navClass(isActive: boolean) {
  return `relative flex items-center gap-3 rounded-xl border px-3 py-2 text-[13px] transition-all ${
    isActive
      ? "border-lime/20 bg-lime/[0.11] font-semibold text-lime"
      : "border-transparent font-medium text-mist hover:bg-white/[0.04] hover:text-cloud"
  }`;
}

function Wordmark({ compact = false }: { compact?: boolean }) {
  return (
    <div className="flex items-center gap-2.5 px-2">
      <span className="bg-grad-primary flex h-8 w-8 items-center justify-center rounded-xl shadow-[0_6px_18px_-6px_rgba(200,245,66,0.5)]">
        <Activity className="h-4 w-4 text-night" strokeWidth={2.5} />
      </span>
      <span className={`font-grotesk font-bold tracking-tight text-cloud ${compact ? "text-lg" : "text-xl"}`}>
        coach<span className="text-lime">.</span>
      </span>
    </div>
  );
}

function formatElapsed(startedAt: number, now: number): string {
  const sec = Math.max(0, Math.floor((now - startedAt) / 1000));
  const h = Math.floor(sec / 3600);
  const m = Math.floor((sec % 3600) / 60);
  const s = sec % 60;
  if (h > 0) return `${h}:${String(m).padStart(2, "0")}:${String(s).padStart(2, "0")}`;
  return `${String(m).padStart(2, "0")}:${String(s).padStart(2, "0")}`;
}

export default function Layout({
  users,
  userId,
  onUserChange,
}: {
  users: UserSummary[];
  userId: string;
  onUserChange: (id: string) => void;
}) {
  const location = useLocation();
  const navigate = useNavigate();
  const [activeDraft, setActiveDraft] = useState<ActiveDraftSummary | null>(() => getActiveDraftSummary(userId));
  const [now, setNow] = useState(() => Date.now());

  useEffect(() => {
    const refresh = () => setActiveDraft(getActiveDraftSummary(userId));
    refresh();
    const onStorage = (e: StorageEvent) => {
      if (e.key === null || e.key === storageKey(userId)) refresh();
    };
    const onVisibility = () => {
      if (document.visibilityState === "visible") {
        setNow(Date.now());
        refresh();
      }
    };
    window.addEventListener(WORKOUT_DRAFT_EVENT, refresh);
    window.addEventListener("storage", onStorage);
    document.addEventListener("visibilitychange", onVisibility);
    return () => {
      window.removeEventListener(WORKOUT_DRAFT_EVENT, refresh);
      window.removeEventListener("storage", onStorage);
      document.removeEventListener("visibilitychange", onVisibility);
    };
  }, [userId, location.pathname]);

  useEffect(() => {
    if (!activeDraft || location.pathname === "/workouts") return;
    const id = window.setInterval(() => setNow(Date.now()), 1000);
    return () => window.clearInterval(id);
  }, [activeDraft, location.pathname]);

  const showResumeBanner = Boolean(activeDraft && location.pathname !== "/workouts");
  return (
    <div className="flex min-h-screen">
      {/* Sidebar (desktop) */}
      <aside className="fixed inset-y-0 left-0 z-20 hidden w-60 flex-col border-r border-white/[0.07] bg-night-2/90 p-4 backdrop-blur md:flex">
        <div className="mb-7">
          <Wordmark />
        </div>
        <nav className="flex flex-1 flex-col gap-5 overflow-y-auto pr-0.5">
          {NAV_GROUPS.map((group) => (
            <div key={group.label}>
              <p className="mb-1.5 px-3 text-[10px] font-semibold uppercase tracking-[0.12em] text-ash">
                {group.label}
              </p>
              <div className="flex flex-col gap-0.5">
                {group.items.map(({ to, label, icon: Icon, end }) => (
                  <NavLink key={to} to={to} end={end} className={({ isActive }) => navClass(isActive)}>
                    {({ isActive }) => (
                      <>
                        {isActive && (
                          <span className="absolute left-0 top-1/2 h-4 w-1 -translate-y-1/2 rounded-full bg-lime" />
                        )}
                        <Icon className="h-4 w-4 shrink-0" />
                        {label}
                      </>
                    )}
                  </NavLink>
                ))}
              </div>
            </div>
          ))}
        </nav>
        {users.length > 1 && (
          <div className="mt-4 border-t border-white/[0.06] pt-3">
            <select
              value={userId}
              onChange={(e) => onUserChange(e.target.value)}
              className="w-full rounded-xl border border-white/[0.09] bg-night-3 px-3 py-2 text-xs font-medium text-mist outline-none focus:border-lime/50"
            >
              {users.map((u) => (
                <option key={u.user_id} value={u.user_id}>
                  {u.name}
                </option>
              ))}
            </select>
          </div>
        )}
      </aside>

      {/* Mobile top bar */}
      <div className="fixed inset-x-0 top-0 z-20 border-b border-white/[0.07] bg-night-2/95 backdrop-blur md:hidden">
        <div className="flex items-center gap-2 px-4 py-2.5">
          <Wordmark compact />
          {users.length > 1 && (
            <select
              value={userId}
              onChange={(e) => onUserChange(e.target.value)}
              className="ml-auto rounded-lg border border-white/[0.09] bg-night-3 px-2 py-1 text-xs text-mist"
            >
              {users.map((u) => (
                <option key={u.user_id} value={u.user_id}>
                  {u.name}
                </option>
              ))}
            </select>
          )}
        </div>
        <nav className="flex gap-1 overflow-x-auto px-3 pb-2.5">
          {FLAT_NAV.map(({ to, label, icon: Icon, end }) => (
            <NavLink
              key={to}
              to={to}
              end={end}
              className={({ isActive }) =>
                `flex shrink-0 items-center gap-1.5 rounded-full border px-3 py-1.5 text-xs font-semibold transition-colors ${
                  isActive
                    ? "border-lime/25 bg-lime/[0.12] text-lime"
                    : "border-transparent text-mist hover:text-cloud"
                }`
              }
            >
              <Icon className="h-3.5 w-3.5" />
              {label}
            </NavLink>
          ))}
        </nav>
      </div>

      <main className="min-w-0 flex-1 px-4 pb-12 pt-28 md:ml-60 md:px-8 md:pt-8">
        {showResumeBanner && activeDraft && (
          <div className="mb-5 flex flex-wrap items-center justify-between gap-3 rounded-2xl border border-lime/30 bg-lime/[0.08] px-4 py-3 shadow-[0_8px_24px_-12px_rgba(200,245,66,0.28)]">
            <div className="flex min-w-0 items-center gap-3">
              <span className="h-2.5 w-2.5 shrink-0 animate-pulse rounded-full bg-lime shadow-[0_0_10px_rgba(200,245,66,0.9)]" />
              <div className="min-w-0 text-sm">
                <span className="font-grotesk font-bold text-cloud">{activeDraft.sessionName}</span>
                <span className="ml-2 text-xs text-mist">
                  in progress · {activeDraft.doneSets}/{activeDraft.totalSets} sets ·{" "}
                  <span className="font-mono tabular-nums text-lime">
                    {formatElapsed(activeDraft.startedAt, now)}
                  </span>
                </span>
              </div>
            </div>
            <button
              type="button"
              onClick={() => navigate("/workouts")}
              className="bg-grad-primary inline-flex shrink-0 items-center gap-1.5 rounded-xl px-3.5 py-1.5 text-xs font-bold text-night transition-all hover:brightness-105"
            >
              Resume <ArrowRight className="h-3.5 w-3.5" />
            </button>
          </div>
        )}
        <Outlet />
      </main>
    </div>
  );
}
