import { deepStrictEqual, ok, strictEqual } from "node:assert";
import {
  assembleTasks, cacheKey, cleanText, type OnetTask, snapLevel, snapUnitMinutes, tideFromRow, UNIT_MINUTES, usablePairs, usableWeek,
} from "./scan_logic.ts";

const tide = tideFromRow(null);
const onet = new Map<number, OnetTask>([
  [1, { task_id: 1, soc_code: "11-2021.00", task: "Prepare reports.", beta: 1, automation_tier: "T3" }],
  [2, { task_id: 2, soc_code: "11-2021.00", task: "Negotiate.", beta: 0, automation_tier: "T0" }],
]);

Deno.test("scores, matches O*NET and picks the move from the status", () => {
  const tasks = assembleTasks(
    [
      { name: "Metrics report", hours_per_week: 5, unit_minutes: 120, onet_task_id: 1, move_if_exposed: "Delegate it.", move_if_safe: "Keep it." },
      { name: "Exec alignment", hours_per_week: 7, unit_minutes: 120, trust: 1, accountability: 0.8, ambiguity: 1, onet_task_id: 2, move_if_exposed: "x", move_if_safe: "Protect it." },
    ],
    onet,
    tide,
  );
  strictEqual(tasks.length, 2);
  strictEqual(tasks[0].status, "underwater");
  deepStrictEqual(tasks[0].move, { kind: "delegate", text: "Delegate it." });
  strictEqual(tasks[0].factors.beta, 1);
  strictEqual(tasks[1].status, "summit");
  deepStrictEqual(tasks[1].move, { kind: "hold", text: "Protect it." });
});

Deno.test("rejects junk from the model", () => {
  const tasks = assembleTasks(
    [
      { name: "  <b>Launch</b>\ncopy ", hours_per_week: 400, unit_minutes: -5, physical: 7, onet_task_id: 999 },
      { name: "B  launch /b COPY", hours_per_week: 2 },
      { name: "", hours_per_week: 2 },
      { name: "Calls", hours_per_week: "abc", unit_minutes: "60" },
    ],
    onet,
    tide,
  );
  strictEqual(tasks.length, 2, "duplicate (case/space-insensitive) and empty names are dropped");
  strictEqual(tasks[0].name, "b Launch /b copy");
  strictEqual(tasks[0].hoursPerWeek, 80);
  strictEqual(tasks[0].factors.unitMinutes, 5, "below the scale snaps to its first step");
  strictEqual(tasks[0].factors.physical, 1);
  strictEqual(tasks[0].onetTaskId, null);
  strictEqual(tasks[1].hoursPerWeek, 1);
  strictEqual(tasks[1].factors.unitMinutes, 60);
  ok(tasks.every((t) => t.elevation >= 0 && t.elevation <= 100));
});

Deno.test("cleanText caps length", () => {
  strictEqual(cleanText("a".repeat(300), 40).length, 40);
});

Deno.test("off-scale model values snap to the fixed scales", () => {
  strictEqual(snapUnitMinutes(100), 90);
  strictEqual(snapUnitMinutes(110), 120);
  strictEqual(snapUnitMinutes(2000), 2400);
  strictEqual(snapUnitMinutes(500000), 9600);
  ok(UNIT_MINUTES.every((m) => snapUnitMinutes(m) === m), "every step maps to itself");
  strictEqual(snapLevel(0.8), 0.75);
  strictEqual(snapLevel(0.9), 1);
  strictEqual(snapLevel(0.1), 0);
  strictEqual(snapLevel(-3), 0);
  const [t] = assembleTasks([{ name: "Report", hours_per_week: 5, unit_minutes: 100, trust: 0.33, ambiguity: 0.6 }], onet, tide);
  strictEqual(t.factors.unitMinutes, 90);
  strictEqual(t.factors.trust, 0.25);
  strictEqual(t.factors.ambiguity, 0.5);
});

Deno.test("cache key ignores case and spacing, not content", async () => {
  const a = await cacheKey(["v1", "Product Marketing Manager", "Launch copy (6 h)"]);
  strictEqual(a, await cacheKey(["v1", "product  marketing manager ", "launch copy (6 h)"]));
  ok(a !== await cacheKey(["v1", "Product Marketing Manager", "Launch copy (7 h)"]));
  ok(a !== await cacheKey(["v2", "Product Marketing Manager", "Launch copy (6 h)"]));
  strictEqual(a.length, 64);
});

Deno.test("an atlas week needs 5+ tasks with hours and 30 to 50 hours", () => {
  const week = (hours: number[]) => hours.map((h, i) => ({ name: `T${i}`, hours_per_week: h }));
  // The broken Family Medicine Physicians island: two tasks, 16 hours, one at 0 h.
  strictEqual(usableWeek(week([16, 0])).problem, "1 tasks with hours");
  const teachers = usableWeek(week([22, 6, 5, 3, 2, 3, 1, 0]));
  strictEqual(teachers.problem, null);
  strictEqual(teachers.tasks.length, 7);
  strictEqual(usableWeek(week([20, 20, 10, 10, 5])).problem, "65 hours in total");
  ok(usablePairs([[50, 8], [60, 8], [70, 8], [80, 8], [90, 8]]));
  ok(!usablePairs([[89.8, 16], [79.5, 0]]));
});
