import { deepStrictEqual } from "node:assert";

function assertAlmostEquals(actual: number, expected: number, tolerance: number) {
  if (Math.abs(actual - expected) > tolerance) {
    throw new Error(`expected ${expected} ± ${tolerance}, got ${actual}`);
  }
}
function assertEquals(actual: unknown, expected: unknown): void {
  deepStrictEqual(actual, expected);
}
import {
  elevation,
  horizonMonths,
  levelAt,
  POINTS_PER_DOUBLING,
  status,
  type TaskFactors,
  type TideConfig,
  underwaterShare,
  waterLevel,
} from "./model.ts";

const vectors = JSON.parse(
  await Deno.readTextFile(new URL("../../../../model/test_vectors.json", import.meta.url)),
);
const profile = JSON.parse(
  await Deno.readTextFile(new URL("../../../../model/sample_profile.json", import.meta.url)),
);
const tide: TideConfig = vectors.tide;

Deno.test("points per doubling", () => {
  assertAlmostEquals(POINTS_PER_DOUBLING, vectors.pointsPerDoubling, 1e-6);
});

Deno.test("elevations match the Python reference", () => {
  for (const c of vectors.elevations) {
    assertAlmostEquals(elevation(c.factors as TaskFactors), c.elevation, 0.011);
  }
});

Deno.test("water level and forecasts", () => {
  assertAlmostEquals(waterLevel(tide), vectors.waterLevel, 0.011);
  for (const c of vectors.levelAt) {
    assertAlmostEquals(levelAt(tide, c.months, c.scenario), c.level, 0.011);
  }
});

Deno.test("sample profile summary", () => {
  const pairs: Array<[number, number]> = profile.tasks.map((t: { elevation: number; hoursPerWeek: number }) => [
    t.elevation,
    t.hoursPerWeek,
  ]);
  const level = waterLevel(tide);
  assertAlmostEquals(underwaterShare(pairs, level), vectors.sampleProfile.underwaterShareNow, 1e-4);
  for (const [id, months] of Object.entries(vectors.sampleProfile.horizonMonths)) {
    assertAlmostEquals(horizonMonths(tide, pairs, id) ?? -1, months as number, 0.011);
  }
  const top = Math.max(...pairs.map(([e]) => e));
  assertEquals(pairs.map(([e]) => status(tide, e, e === top)), vectors.sampleProfile.statuses);
});
