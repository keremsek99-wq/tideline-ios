// The model call both edge functions make: report a week as scored tasks with the report_week tool.
// The scales and reference tasks are shared so a user's week and an occupation's typical week
// are scored the same way.

import { LEVELS, type LlmTask, UNIT_MINUTES } from "./scan_logic.ts";

export const MODEL = Deno.env.get("ANTHROPIC_MODEL") ?? "claude-haiku-5-5";

export const TASK_FIELDS = `For every task:
- name: 1 to 3 words, Title Case, what the person would call it ("Metrics Report", "Client Calls").
- unit_minutes, physical, trust, accountability, ambiguity: score with the fixed scales below.
- move_if_exposed: one concrete sentence (max 22 words, second person) for when AI can already do this task: how to hand it off or use AI on it.
- move_if_safe: one concrete sentence (max 22 words, second person) for when the task stays human for now: how to spend more of the week on it or deepen it.`;

export const SCALES = `SCALES. Pick the level whose description fits best. Score the task as this person does it, not the job title.

unit_minutes: time a skilled person needs for ONE finished unit, end to end, including the research, drafting and revisions that unit needs; exclude waiting.
  5-15: a routine email, a quick lookup, logging an entry
  30-60: one call or meeting, a short memo, a page of copy
  90-180: a recurring report from known data, updating an existing deck, a reconciliation
  240-480: a new analysis or deck from scratch, a tax return, a detailed forecast
  960-2400: a strategy, positioning or pricing decision, a campaign plan (days of work)
  4800-9600: a multi-week project

physical: does the task need a body in a particular place? 0 screen or calls only | 0.25 sometimes needs to be somewhere in person | 0.5 must be done in person on site (a shop floor, a ward, a classroom, a client's premises) | 0.75 hands-on with tools, equipment, goods or people's bodies | 1 the task is physical work itself (care, repair, installation, surgery)

trust: 0 the output is judged on its own | 0.25 some rapport helps | 0.5 a working relationship matters | 0.75 the value comes largely from a relationship (key clients, patients' families, candid interviews) | 1 the relationship is the product (therapy, high-stakes negotiation, earning a leadership team's trust)

accountability: 0 no sign-off, mistakes are cheap | 0.25 someone glances at it | 0.5 a named person owns it, errors cost time or money | 0.75 formal sign-off, errors have financial, legal or safety consequences | 1 licensed or legal responsibility (filing taxes, giving medication, signing contracts, setting company prices)

ambiguity: 0 a clear procedure with a known right answer | 0.25 routine with small judgment calls | 0.5 needs interpretation, several reasonable answers | 0.75 open problem or contested goals, needs a point of view | 1 sets direction for others with no precedent

Reference tasks (unit_minutes, physical, trust, accountability, ambiguity):
- Operations analyst, weekly inventory report from the ERP: 90, 0, 0, 0.25, 0
- Recruiter, outreach messages to candidates: 15, 0, 0.25, 0, 0.25
- HR generalist, drafting a job posting: 45, 0, 0, 0.25, 0.25
- Account manager, renewal negotiation with a key client: 90, 0, 0.75, 0.75, 0.5
- Consultant, market-entry recommendation: 2400, 0, 0.5, 0.75, 0.75
- School principal, resolving a conflict between staff: 60, 0.5, 1, 0.75, 0.75
- Electrician, installing a distribution panel: 240, 1, 0.25, 0.75, 0.25
- Shop assistant, helping customers on the floor: 15, 0.5, 0.5, 0, 0.25
- Physician, examining a patient: 30, 0.75, 0.75, 1, 0.5

Be calibrated, not alarmist. Do not inflate or deflate scores to make the result look better or worse.`;

const level = { type: "number", enum: LEVELS };

export const TOOL = {
  name: "report_week",
  description: "Report the user's working week as recurring tasks with scoring factors.",
  input_schema: {
    type: "object",
    required: ["tasks"],
    properties: {
      tasks: {
        type: "array",
        minItems: 3,
        maxItems: 10,
        items: {
          type: "object",
          required: [
            "name", "hours_per_week", "unit_minutes", "physical", "trust", "accountability",
            "ambiguity", "onet_task_id", "move_if_exposed", "move_if_safe",
          ],
          properties: {
            name: { type: "string" },
            hours_per_week: { type: "number", minimum: 0, maximum: 80 },
            unit_minutes: { type: "number", enum: UNIT_MINUTES },
            physical: level,
            trust: level,
            accountability: level,
            ambiguity: level,
            onet_task_id: { type: ["integer", "null"] },
            move_if_exposed: { type: "string" },
            move_if_safe: { type: "string" },
          },
        },
      },
    },
  },
};


/** Calls Claude with the report_week tool forced and returns the raw (untrusted) task list. */
export async function reportWeek(system: string, content: string): Promise<LlmTask[]> {
  const apiKey = Deno.env.get("ANTHROPIC_API_KEY");
  if (!apiKey) throw new Error("ANTHROPIC_API_KEY is not set");
  const res = await fetch("https://api.anthropic.com/v1/messages", {
    method: "POST",
    headers: { "x-api-key": apiKey, "anthropic-version": "2023-06-01", "content-type": "application/json" },
    body: JSON.stringify({
      model: MODEL,
      max_tokens: 3000,
      system,
      tools: [TOOL],
      tool_choice: { type: "tool", name: "report_week" },
      messages: [{ role: "user", content }],
    }),
  });
  if (!res.ok) throw new Error(`anthropic ${res.status}: ${(await res.text()).slice(0, 300)}`);
  const data = await res.json();
  const block = (data.content ?? []).find((b: { type: string; name?: string }) => b.type === "tool_use" && b.name === "report_week");
  const tasks = block?.input?.tasks;
  if (!Array.isArray(tasks)) throw new Error("model returned no tasks");
  return tasks as LlmTask[];
}
