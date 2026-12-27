import { ReactNode } from "react";

/* Shared chart styling so every page reads as one instrument panel. */
export const CHART = {
  axes: { stroke: "#636978", fontSize: 11, tickLine: false, axisLine: false } as const,
  grid: { stroke: "rgba(255,255,255,0.06)", strokeDasharray: "3 3", vertical: false } as const,
  tooltip: {
    contentStyle: {
      background: "#111318",
      border: "1px solid rgba(255,255,255,0.1)",
      borderRadius: 12,
      fontSize: 12,
      color: "#f4f5f7",
      boxShadow: "0 16px 36px -8px rgba(0,0,0,0.65)",
    },
    labelStyle: { color: "#9aa0ae", fontWeight: 600 },
    cursor: { fill: "rgba(200,245,66,0.04)" },
  } as const,
  colors: {
    lime: "#c8f542",
    cyan: "#38bdf8",
    magenta: "#fb7185",
    violet: "#a78bfa",
    amber: "#f59e0b",
    ember: "#f97316",
    dim: "#2a2f3a",
  },
};

export function Card({
  title,
  action,
  children,
  className = "",
}: {
  title?: string;
  action?: ReactNode;
  children: ReactNode;
  className?: string;
}) {
  return (
    <section
      className={`rounded-2xl border border-white/[0.08] bg-night-2/95 shadow-[0_1px_0_0_rgba(255,255,255,0.04)_inset,0_12px_32px_-14px_rgba(0,0,0,0.6)] ${className}`}
    >
      {(title || action) && (
        <header className="flex flex-wrap items-center justify-between gap-2 border-b border-white/[0.06] px-5 py-3.5">
          {title && (
            <h2 className="text-xs font-semibold uppercase tracking-[0.08em] text-mist">{title}</h2>
          )}
          {action}
        </header>
      )}
      <div className="p-5">{children}</div>
    </section>
  );
}

export function Stat({
  label,
  value,
  unit,
  delta,
  deltaGood,
}: {
  label: string;
  value: string;
  unit?: string;
  delta?: string;
  deltaGood?: boolean | null;
}) {
  return (
    <div className="rounded-2xl border border-white/[0.08] bg-night-2/95 px-4 py-3.5 transition-colors hover:border-white/[0.14]">
      <div className="text-[11px] font-medium uppercase tracking-[0.06em] text-ash">{label}</div>
      <div className="mt-1.5 flex items-baseline gap-1">
        <span
          className="font-grotesk text-[28px] font-bold leading-none tracking-tight text-cloud"
          style={{ fontVariantNumeric: "tabular-nums" }}
        >
          {value}
        </span>
        {unit && <span className="text-xs font-medium text-mist">{unit}</span>}
      </div>
      {delta && (
        <div
          className={`mt-1.5 text-xs font-medium ${
            deltaGood === null || deltaGood === undefined
              ? "text-ash"
              : deltaGood
                ? "text-lime"
                : "text-magenta"
          }`}
        >
          {delta}
        </div>
      )}
    </div>
  );
}

type ButtonVariant = "primary" | "accent" | "secondary" | "danger" | "ghost";

export function Button({
  variant = "secondary",
  className = "",
  ...props
}: React.ButtonHTMLAttributes<HTMLButtonElement> & { variant?: ButtonVariant }) {
  const styles: Record<ButtonVariant, string> = {
    primary:
      "bg-grad-primary text-night font-semibold shadow-[0_6px_20px_-6px_rgba(200,245,66,0.45)] hover:brightness-105",
    accent: "bg-grad-accent text-white font-semibold hover:brightness-110",
    secondary:
      "bg-night-3 text-cloud border border-white/[0.09] hover:bg-white/[0.07] hover:border-white/[0.15]",
    danger:
      "bg-magenta/10 text-magenta hover:bg-magenta/20 border border-magenta/25",
    ghost: "text-mist hover:text-cloud hover:bg-white/[0.05]",
  };
  return (
    <button
      className={`rounded-xl px-3.5 py-2 text-sm font-medium transition-all active:scale-[0.98] disabled:cursor-not-allowed disabled:opacity-50 ${styles[variant]} ${className}`}
      {...props}
    />
  );
}

const fieldBase =
  "w-full rounded-xl border border-white/[0.09] bg-night-3/90 px-3.5 py-2 text-sm text-cloud placeholder-ash outline-none transition-colors focus:border-lime/50 focus:ring-2 focus:ring-lime/15";

export function Input(props: React.InputHTMLAttributes<HTMLInputElement>) {
  return <input {...props} className={`${fieldBase} ${props.className ?? ""}`} />;
}

export function Select(props: React.SelectHTMLAttributes<HTMLSelectElement>) {
  return <select {...props} className={`${fieldBase} ${props.className ?? ""}`} />;
}

export function Textarea(props: React.TextareaHTMLAttributes<HTMLTextAreaElement>) {
  return <textarea {...props} className={`${fieldBase} ${props.className ?? ""}`} />;
}

export function Badge({
  children,
  tone = "zinc",
}: {
  children: ReactNode;
  tone?: "zinc" | "lime" | "amber" | "red";
}) {
  const tones = {
    zinc: "border-white/[0.08] bg-white/[0.04] text-mist",
    lime: "border-lime/25 bg-lime/10 text-lime",
    amber: "border-amber/25 bg-amber/10 text-amber",
    red: "border-magenta/25 bg-magenta/10 text-magenta",
  };
  return (
    <span className={`inline-flex items-center rounded-full border px-2.5 py-0.5 text-[11px] font-medium ${tones[tone]}`}>
      {children}
    </span>
  );
}

export function Empty({ children }: { children: ReactNode }) {
  return <p className="py-5 text-center text-sm text-ash">{children}</p>;
}

export function Spinner({ label = "Loading..." }: { label?: string }) {
  return (
    <div className="flex items-center justify-center gap-2.5 py-12 text-sm text-mist">
      <span className="h-4 w-4 animate-spin rounded-full border-2 border-white/10 border-t-lime" />
      {label}
    </div>
  );
}

export function ErrorNote({ error }: { error: unknown }) {
  const message = error instanceof Error ? error.message : String(error);
  return (
    <p className="rounded-xl border border-magenta/25 bg-magenta/10 px-4 py-2.5 text-sm text-magenta">
      {message}
    </p>
  );
}

export function PageHeader({
  title,
  subtitle,
  children,
}: {
  title: string;
  subtitle?: string;
  children?: ReactNode;
}) {
  return (
    <div className="mb-6 flex flex-wrap items-end justify-between gap-3 border-b border-white/[0.07] pb-5">
      <div>
        <h1 className="font-grotesk text-[28px] font-bold leading-tight tracking-tight text-cloud">
          {title}
        </h1>
        {subtitle && <p className="mt-1 text-sm text-mist">{subtitle}</p>}
      </div>
      {children}
    </div>
  );
}
