// POST /functions/v1/tide   (admin only: header x-tideline-admin: $TIDE_ADMIN_TOKEN)
// Body: { h50Hours, measuredAt, source, headline?, reliability?, dryRun? }
// Records a new frontier measurement, re-scores every island against it and sends
// "The tide rose" pushes to people whose horizon moved.

import { createClient } from "npm:@supabase/supabase-js@2";
import { apnsConfigFromEnv, sendAlert } from "../_shared/apns.ts";
import { horizonMonths, type TideConfig, underwaterShare, waterLevel } from "../_shared/model.ts";
import { tideFromRow } from "../_shared/scan_logic.ts";

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json" } });

function sameToken(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

function summary(tide: TideConfig, pairs: Array<[number, number]>) {
  const level = waterLevel(tide);
  return { share: underwaterShare(pairs, level), horizon: horizonMonths(tide, pairs, "trend"), level };
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  // Admin only: the dedicated token if one is set, otherwise the project's service role key.
  const given = req.headers.get("x-tideline-admin") ?? "";
  const accepted = [Deno.env.get("TIDE_ADMIN_TOKEN"), Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")]
    .filter((t): t is string => Boolean(t));
  if (!given || !accepted.some((t) => sameToken(given, t))) {
    return json({ error: "forbidden" }, 403);
  }
  const body = await req.json().catch(() => null);
  const h50 = Number(body?.h50Hours);
  if (!Number.isFinite(h50) || h50 <= 0 || !/^\d{4}-\d{2}-\d{2}$/.test(String(body?.measuredAt ?? "")) || !body?.source) {
    return json({ error: "need h50Hours > 0, measuredAt YYYY-MM-DD and source" }, 422);
  }
  const dryRun = body.dryRun !== false;

  const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
    auth: { persistSession: false },
  });
  const { data: prevRow } = await db.from("tide_configs").select("h50_hours, measured_at, reliability, source")
    .order("measured_at", { ascending: false }).order("id", { ascending: false }).limit(1).maybeSingle();
  const before = tideFromRow(prevRow);
  const after = tideFromRow({
    h50_hours: h50,
    measured_at: body.measuredAt,
    reliability: Number(body.reliability ?? before.reliability),
    source: String(body.source),
  });

  if (!dryRun) {
    const { error } = await db.from("tide_configs").insert({
      h50_hours: after.h50Hours,
      measured_at: after.measuredAt,
      reliability: after.reliability,
      source: after.source,
      headline: body.headline ? String(body.headline).slice(0, 200) : null,
    });
    if (error) return json({ error: "insert_failed", detail: error.message }, 500);
  }

  const apns = apnsConfigFromEnv();
  let profiles = 0, notified = 0, failed = 0;
  const pageSize = 200;
  for (let from = 0; ; from += pageSize) {
    // Page over profiles, then load each page's tasks, so no island is split across pages.
    const { data: page, error: pageError } = await db.from("profiles").select("id").order("id")
      .range(from, from + pageSize - 1);
    if (pageError) return json({ error: "read_failed", detail: pageError.message }, 500);
    if (!page?.length) break;
    const { data: rows, error } = await db.from("user_tasks").select("profile_id, elevation, hours_per_week, name")
      .in("profile_id", page.map((p) => p.id));
    if (error) return json({ error: "read_failed", detail: error.message }, 500);
    const byProfile = new Map<string, Array<{ e: number; h: number; name: string }>>();
    for (const r of rows ?? []) {
      const list = byProfile.get(r.profile_id) ?? [];
      list.push({ e: r.elevation, h: r.hours_per_week, name: r.name });
      byProfile.set(r.profile_id, list);
    }
    for (const [profileId, tasks] of byProfile) {
      profiles++;
      const pairs = tasks.map((t) => [t.e, t.h] as [number, number]);
      const was = summary(before, pairs), now = summary(after, pairs);
      if (now.level <= was.level) continue;
      const newlyUnder = tasks.filter((t) => t.e >= was.level && t.e < now.level).map((t) => t.name);
      const title = "The tide rose overnight.";
      const message = newlyUnder.length
        ? `${newlyUnder.slice(0, 2).join(" and ")} went underwater. ${Math.round(now.share * 100)}% of your week is now under.`
        : `Your waterline moved from ${Math.round(was.level)} to ${Math.round(now.level)}. Your high ground still holds.`;
      if (dryRun || !apns) continue;
      const { data: tokens } = await db.from("push_tokens").select("token, environment").eq("profile_id", profileId);
      for (const t of tokens ?? []) {
        const res = await sendAlert(apns, t.token, t.environment, { title, body: message }, { screen: "tide" });
        if (res.status === 200) notified++;
        else {
          failed++;
          if (res.status === 410 || res.reason === "BadDeviceToken") {
            await db.from("push_tokens").delete().eq("profile_id", profileId).eq("token", t.token);
          }
        }
      }
    }
    if (page.length < pageSize) break;
  }

  return json({
    dryRun,
    pushConfigured: Boolean(apns),
    level: { before: waterLevel(before), after: waterLevel(after) },
    profiles,
    notified,
    failed,
  });
});
