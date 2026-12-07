// Pure parts of the scan: validating the model's tool output and turning it into scored tasks.
// Kept free of network and database calls so it can be unit tested.

import {
  type AutomationTier,
  elevation,
  moveKind,
  type MoveKind,
  status,
  type TaskFactors,
  type TaskStatus,
  type TideConfig,
} from "./model.ts";

export const DEFAULT_SCENARIOS = [
  { id: "drift", label: "Drift", doublingMonths: 7.0 },
  { id: "trend", label: "Trend", doublingMonths: 3.6 },
  { id: "foom", label: "FOOM", doublingMonths: 1.65 },
];

// Discrete scales keep repeated scans of the same week stable: the model picks a level
// from these (the tool schema lists them), and anything off-scale is snapped to the nearest one.
export const UNIT_MINUTES = [5, 10, 15, 30, 45, 60, 90, 120, 180, 240, 360, 480, 960, 1440, 2400, 4800, 9600];
export const LEVELS = [0, 0.25, 0.5, 0.75, 1];

/** Nearest allowed unit length, compared on a log scale (doublings are what the model counts). */
export function snapUnitMinutes(minutes: number): number {
  const target = Math.log2(Math.max(1, minutes));
  let best = UNIT_MINUTES[0];
  for (const m of UNIT_MINUTES) {
    if (Math.abs(Math.log2(m) - target) < Math.abs(Math.log2(best) - target)) best = m;
  }
  return best;
}

export const snapLevel = (v: number): number => Math.round(Math.max(0, Math.min(1, v)) * 4) / 4;

/** Stable cache key: SHA-256 over the parts, each lowercased with whitespace collapsed. */
export async function cacheKey(parts: string[]): Promise<string> {
  const text = parts.map((p) => p.toLowerCase().replace(/\s+/g, " ").trim()).join("\n");
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return Array.from(new Uint8Array(digest), (b) => b.toString(16).padStart(2, "0")).join("");
}

export interface OnetTask {
  task_id: number;
  soc_code: string;
  task: string;
  beta: number | null;
  automation_tier: AutomationTier | null;
}

/** One task as the model reports it (tool input, untrusted). */
export interface LlmTask {
  name?: unknown;
  hours_per_week?: unknown;
  unit_minutes?: unknown;
  physical?: unknown;
  trust?: unknown;
  accountability?: unknown;
  ambiguity?: unknown;
  onet_task_id?: unknown;
  move_if_exposed?: unknown;
  move_if_safe?: unknown;
}

export interface ScoredTask {
  position: number;
  name: string;
  hoursPerWeek: number;
  factors: TaskFactors;
  onetTaskId: number | null;
  elevation: number;
  status: TaskStatus;
  move: { kind: MoveKind; text: string };
}

const num = (v: unknown, lo: number, hi: number, fallback: number): number => {
  const n = typeof v === "number" ? v : Number(v);
  return Number.isFinite(n) ? Math.max(lo, Math.min(hi, n)) : fallback;
};

// Drops control characters and markup-ish brackets; keeps ordinary punctuation.
export const cleanText = (v: unknown, max: number): string =>
  String(v ?? "")
    .replace(/[\u0000-\u001f\u007f<>]/g, " ")
    .replace(/\s+/g, " ")
    .trim()
    .slice(0, max);

/** A typical week fit for the Atlas: tasks under half an hour dropped, then 5+ tasks and 30 to 50 hours.
 *  `problem` says what was wrong, for a retry prompt and the logs. */
export function usableWeek(tasks: LlmTask[]): { tasks: LlmTask[]; problem: string | null } {
  const kept = tasks.filter((t) => num(t.hours_per_week, 0, 80, 0) >= 0.5);
  const hours = kept.reduce((s, t) => s + num(t.hours_per_week, 0, 80, 0), 0);
  if (kept.length < 5) return { tasks: kept, problem: `${kept.length} tasks with hours` };
  if (hours < 30 || hours > 50) return { tasks: kept, problem: `${Math.round(hours)} hours in total` };
  return { tasks: kept, problem: null };
}

/** The same check on stored [elevation, hours] pairs, so a bad island never reaches the rankings. */
export function usablePairs(pairs: Array<[number, number]>): boolean {
  const kept = pairs.filter(([, h]) => h >= 0.5);
  const hours = kept.reduce((s, [, h]) => s + h, 0);
  return kept.length >= 5 && hours >= 30 && hours <= 50;
}

export function assembleTasks(llmTasks: LlmTask[], onetById: Map<number, OnetTask>, tide: TideConfig): ScoredTask[] {
  const seen = new Set<string>();
  const drafts = [] as Array<Omit<ScoredTask, "status" | "move"> & { exposed: string; safe: string }>;
  for (const t of llmTasks.slice(0, 10)) {
    const name = cleanText(t.name, 40);
    if (!name || seen.has(name.toLowerCase())) continue;
    seen.add(name.toLowerCase());
    const idRaw = typeof t.onet_task_id === "number" ? t.onet_task_id : Number(t.onet_task_id);
    const onet = Number.isInteger(idRaw) ? onetById.get(idRaw) ?? null : null;
    const factors: TaskFactors = {
      unitMinutes: snapUnitMinutes(num(t.unit_minutes, 1, 120000, 60)),
      physical: snapLevel(num(t.physical, 0, 1, 0)),
      trust: snapLevel(num(t.trust, 0, 1, 0)),
      accountability: snapLevel(num(t.accountability, 0, 1, 0)),
      ambiguity: snapLevel(num(t.ambiguity, 0, 1, 0)),
      beta: onet?.beta ?? null,
      automationTier: onet?.automation_tier ?? null,
    };
    drafts.push({
      position: drafts.length,
      name,
      hoursPerWeek: Math.round(num(t.hours_per_week, 0, 80, 1) * 2) / 2,
      factors,
      onetTaskId: onet?.task_id ?? null,
      elevation: elevation(factors),
      exposed: cleanText(t.move_if_exposed, 200),
      safe: cleanText(t.move_if_safe, 200),
    });
  }
  const top = drafts.length ? Math.max(...drafts.map((d) => d.elevation)) : 0;
  return drafts.map(({ exposed, safe, ...d }) => {
    const st = status(tide, d.elevation, d.elevation === top);
    const kind = moveKind(st, d.factors);
    const text = (st === "underwater" || st === "shoreline" ? exposed : safe) || exposed || safe;
    return { ...d, status: st, move: { kind, text } };
  });
}

export function tideFromRow(row: {
  h50_hours: number;
  measured_at: string;
  reliability: number;
  source: string;
} | null): TideConfig {
  return {
    h50Hours: row?.h50_hours ?? 27,
    measuredAt: row?.measured_at ?? "2026-11-20",
    reliability: row?.reliability ?? 0.25,
    source: row?.source ?? "METR capability update, 2026-11-20",
    scenarios: DEFAULT_SCENARIOS,
  };
}
