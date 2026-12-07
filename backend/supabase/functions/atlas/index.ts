// POST /functions/v1/atlas  { soc }  (anonymous Supabase session required)
// The typical week of an O*NET occupation as an island. Built once per occupation with Claude from
// its O*NET task statements, cached for everyone, and re-scored against the current tide on every call.
//
// Env: SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY (provided by Supabase), ANTHROPIC_API_KEY, ANTHROPIC_MODEL (optional).

import { createClient, type SupabaseClient } from "npm:@supabase/supabase-js@2";
import { MODEL, reportWeek, SCALES, TASK_FIELDS, TOOL } from "../_shared/claude.ts";
import { horizonMonths, underwaterShare, waterLevel } from "../_shared/model.ts";
import {
  assembleTasks, cacheKey, type LlmTask, type OnetTask, tideFromRow, usablePairs, usableWeek,
} from "../_shared/scan_logic.ts";

// Building a new occupation costs a model call; cached ones are free. This caps new builds per user.
const MAX_NEW_PER_DAY = 20;
const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, content-type, apikey, x-client-info",
};

const SYSTEM = `You are the scoring front end of Above Water, an app that shows people which parts of their work AI can already take over.
Build the typical full-time week of the occupation below from its O*NET task statements: 5 to 8 recurring tasks that together fill about 40 hours, merging close statements into one task. Report them with the report_week tool. Never answer in prose.

${TASK_FIELDS}
- hours_per_week: typical for a mid-career person in this occupation; the week adds up to about 40.
- onet_task_id: the id of the statement the task is mainly built on.

Score each task as a typical mid-career person in this occupation does it.

${SCALES}`;

const PROMPT_ID = await cacheKey([MODEL, SYSTEM, JSON.stringify(TOOL)]);

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, "content-type": "application/json" } });

/** Every charted occupation with its share underwater and horizon against the current tide. */
async function rankings(db: SupabaseClient) {
  const tide = await currentTide(db);
  const level = waterLevel(tide);
  const { data } = await db.from("occupation_islands").select("soc_code, pairs, occupations(title)")
    .eq("prompt_id", PROMPT_ID).not("pairs", "is", null).limit(1000);
  type Row = { soc_code: string; pairs: [number, number][]; occupations: { title: string } | { title: string }[] | null };
  const jobs = ((data ?? []) as Row[]).filter((r) => Array.isArray(r.pairs) && usablePairs(r.pairs)).map((r) => {
    const occ = Array.isArray(r.occupations) ? r.occupations[0] : r.occupations;
    return {
      socCode: r.soc_code,
      title: occ?.title ?? r.soc_code,
      underwaterShare: underwaterShare(r.pairs, level),
      horizonMonths: horizonMonths(tide, r.pairs, "trend"),
    };
  });
  return { measuredAt: tide.measuredAt, jobs };
}

async function currentTide(db: SupabaseClient) {
  const { data } = await db.from("tide_configs").select("h50_hours, measured_at, reliability, source")
    .order("measured_at", { ascending: false }).order("id", { ascending: false }).limit(1).maybeSingle();
  return tideFromRow(data);
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: CORS });
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);

  const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
    auth: { persistSession: false },
  });
  const jwt = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
  const { data: auth, error: authError } = await db.auth.getUser(jwt);
  if (authError || !auth.user) return json({ error: "unauthorized" }, 401);

  let body: { soc?: unknown; list?: unknown };
  try {
    body = await req.json();
  } catch {
    return json({ error: "bad_json" }, 400);
  }
  if (body.list === true) return json(await rankings(db));

  const soc = String(body.soc ?? "").trim();
  if (!/^\d{2}-\d{4}\.\d{2}$/.test(soc)) return json({ error: "bad_soc" }, 422);

  const { data: occupation } = await db.from("occupations").select("soc_code, title").eq("soc_code", soc).maybeSingle();
  if (!occupation) return json({ error: "not_found" }, 404);

  const { data: onetRows } = await db.from("onet_tasks").select("task_id, soc_code, task, beta, automation_tier")
    .eq("soc_code", soc).limit(80);
  const onet = (onetRows ?? []) as OnetTask[];
  if (onet.length === 0) return json({ error: "no_tasks" }, 422);
  const onetById = new Map(onet.map((t) => [t.task_id, t]));

  const { data: cached } = await db.from("occupation_islands").select("tasks")
    .eq("soc_code", soc).eq("prompt_id", PROMPT_ID).maybeSingle();

  // A cached week that fails the check (an early build had 2 tasks and 16 h) is rebuilt.
  const reuse = Array.isArray(cached?.tasks) ? usableWeek(cached.tasks as LlmTask[]) : null;
  let llmTasks: LlmTask[];
  if (reuse && !reuse.problem) {
    llmTasks = reuse.tasks;
  } else {
    const since = new Date(Date.now() - 24 * 3600 * 1000).toISOString();
    const { count } = await db.from("atlas_events").select("id", { count: "exact", head: true })
      .eq("user_id", auth.user.id).gte("created_at", since);
    if ((count ?? 0) >= MAX_NEW_PER_DAY) return json({ error: "rate_limited" }, 429);
    await db.from("atlas_events").insert({ user_id: auth.user.id });

    const content = `Occupation: ${occupation.title} (O*NET ${soc})
O*NET task statements:
${onet.map((t) => `${t.task_id}: ${t.task}`).join("\n")}`;
    try {
      let week = usableWeek(await reportWeek(SYSTEM, content));
      if (week.problem) {
        console.warn(`atlas ${soc}: retrying, first answer had ${week.problem}`);
        week = usableWeek(await reportWeek(SYSTEM,
          `${content}\n\nA previous answer had ${week.problem}. Report 5 to 8 tasks that together fill about 40 hours.`));
      }
      if (week.problem) throw new Error(`atlas ${soc}: unusable week, ${week.problem}`);
      llmTasks = week.tasks;
    } catch (e) {
      console.error(e);
      return json({ error: "model_unavailable" }, 502);
    }
    await db.from("occupation_islands").upsert({
      soc_code: soc, tasks: llmTasks, prompt_id: PROMPT_ID, created_at: new Date().toISOString(),
    });
  }

  const tide = await currentTide(db);
  const tasks = assembleTasks(llmTasks, onetById, tide);
  if (tasks.length < 2) return json({ error: "not_enough_tasks" }, 422);

  const pairs = tasks.map((t) => [t.elevation, t.hoursPerWeek] as [number, number]);
  // Best effort: rankings read these; elevation doesn't depend on the tide.
  await db.from("occupation_islands").update({ pairs }).eq("soc_code", soc).eq("prompt_id", PROMPT_ID);
  return json({
    socCode: soc,
    title: occupation.title,
    tide,
    waterLevel: waterLevel(tide),
    underwaterShare: underwaterShare(pairs, waterLevel(tide)),
    horizonMonths: horizonMonths(tide, pairs, "trend"),
    tasks: tasks.map((t) => ({
      id: `${soc}-${t.position}`,
      name: t.name,
      hoursPerWeek: t.hoursPerWeek,
      elevation: t.elevation,
      factors: t.factors,
      onetTaskId: t.onetTaskId,
      onetTask: t.onetTaskId != null ? onetById.get(t.onetTaskId)?.task ?? null : null,
      move: t.move,
    })),
  });
});
