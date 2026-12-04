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
      unitMinutes: num(t.unit_minutes, 1, 120000, 60),
      physical: num(t.physical, 0, 1, 0),
      trust: num(t.trust, 0, 1, 0),
      accountability: num(t.accountability, 0, 1, 0),
      ambiguity: num(t.ambiguity, 0, 1, 0),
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
