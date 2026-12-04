import { deepStrictEqual, ok, strictEqual } from "node:assert";
import { assembleTasks, cleanText, type OnetTask, tideFromRow } from "./scan_logic.ts";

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
  strictEqual(tasks[0].factors.unitMinutes, 1);
  strictEqual(tasks[0].factors.physical, 1);
  strictEqual(tasks[0].onetTaskId, null);
  strictEqual(tasks[1].hoursPerWeek, 1);
  strictEqual(tasks[1].factors.unitMinutes, 60);
  ok(tasks.every((t) => t.elevation >= 0 && t.elevation <= 100));
});

Deno.test("cleanText caps length", () => {
  strictEqual(cleanText("a".repeat(300), 40).length, 40);
});
