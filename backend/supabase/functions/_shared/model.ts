// Tideline scoring model, TypeScript port of pipeline/tideline_model.py.
// model/test_vectors.json pins this file, the Python reference and Shared/TideModel.swift.

export const SCALE_MAX_MINUTES = 2000 * 60;
export const SCALE_DOUBLINGS = Math.log2(SCALE_MAX_MINUTES);
export const POINTS_PER_DOUBLING = 100 / SCALE_DOUBLINGS;

const PREMIUM_PHYSICAL = 7.0;
const PREMIUM_TRUST = 3.0;
const PREMIUM_ACCOUNTABILITY = 2.0;
const PREMIUM_AMBIGUITY = 1.5;
const BETA_ADJUST: Record<string, number> = { "1": -1, "0.5": 0, "0": 2 };
const TIER_ADJUST: Record<string, number> = { T0: 0.5, T1: 0, T2: 0, T3: -0.5, T4: -1 };
export const SHORELINE_MONTHS = 6;

export type AutomationTier = "T0" | "T1" | "T2" | "T3" | "T4";

export interface TaskFactors {
  unitMinutes: number;
  physical: number;
  trust: number;
  accountability: number;
  ambiguity: number;
  beta: number | null;
  automationTier: AutomationTier | null;
}

export interface Scenario {
  id: string;
  label: string;
  doublingMonths: number;
}

export interface TideConfig {
  h50Hours: number;
  measuredAt: string;
  reliability: number;
  source: string;
  scenarios: Scenario[];
}

export type TaskStatus = "underwater" | "shoreline" | "high_ground" | "summit";
export type MoveKind = "delegate" | "augment" | "prepare" | "climb" | "hold";

const unit = (x: number) => Math.max(0, Math.min(1, Number.isFinite(x) ? x : 0));
const clamp = (x: number, lo = 0, hi = 100) => Math.max(lo, Math.min(hi, x));
const round2 = (x: number) => Math.round(x * 100) / 100;

export function elevation(f: TaskFactors): number {
  let d = Math.log2(Math.max(1, f.unitMinutes));
  d += PREMIUM_PHYSICAL * unit(f.physical);
  d += PREMIUM_TRUST * unit(f.trust);
  d += PREMIUM_ACCOUNTABILITY * unit(f.accountability);
  d += PREMIUM_AMBIGUITY * unit(f.ambiguity);
  if (f.beta !== null && f.beta !== undefined) {
    const key = String(Math.round(f.beta * 2) / 2);
    d += BETA_ADJUST[key] ?? 0;
  }
  if (f.automationTier) d += TIER_ADJUST[f.automationTier] ?? 0;
  return round2(clamp(POINTS_PER_DOUBLING * d));
}

export function waterLevel(cfg: TideConfig): number {
  const minutes = Math.max(1, cfg.h50Hours * 60 * cfg.reliability);
  return round2(clamp(POINTS_PER_DOUBLING * Math.log2(minutes)));
}

function scenario(cfg: TideConfig, id: string): Scenario {
  const s = cfg.scenarios.find((x) => x.id === id);
  if (!s) throw new Error(`unknown scenario ${id}`);
  return s;
}

export function levelAt(cfg: TideConfig, months: number, scenarioId: string): number {
  return clamp(waterLevel(cfg) + (POINTS_PER_DOUBLING * months) / scenario(cfg, scenarioId).doublingMonths);
}

export function monthsUntilFlood(cfg: TideConfig, elev: number, scenarioId: string): number {
  return ((elev - waterLevel(cfg)) / POINTS_PER_DOUBLING) * scenario(cfg, scenarioId).doublingMonths;
}

export function underwaterShare(tasks: Array<[number, number]>, level: number): number {
  const total = tasks.reduce((s, [, h]) => s + h, 0);
  if (total <= 0) return 0;
  return tasks.filter(([e]) => e < level).reduce((s, [, h]) => s + h, 0) / total;
}

export function horizonMonths(cfg: TideConfig, tasks: Array<[number, number]>, scenarioId = "trend"): number | null {
  const total = tasks.reduce((s, [, h]) => s + h, 0);
  if (total <= 0) return null;
  let acc = 0;
  for (const [e, h] of [...tasks].sort((a, b) => a[0] - b[0] || a[1] - b[1])) {
    acc += h;
    if (acc / total > 0.5) return Math.max(0, monthsUntilFlood(cfg, e, scenarioId));
  }
  return null;
}

export function status(cfg: TideConfig, elev: number, isSummit: boolean): TaskStatus {
  const m = monthsUntilFlood(cfg, elev, "trend");
  if (m <= 0) return "underwater";
  if (m <= SHORELINE_MONTHS) return "shoreline";
  return isSummit ? "summit" : "high_ground";
}

/** The move follows from where the task stands, not from the model's wording. */
export function moveKind(st: TaskStatus, f: TaskFactors): MoveKind {
  switch (st) {
    case "underwater":
      return f.beta === 1 || f.automationTier === "T3" || f.automationTier === "T4" ? "delegate" : "augment";
    case "shoreline":
      return "prepare";
    case "high_ground":
      return "climb";
    case "summit":
      return "hold";
  }
}
