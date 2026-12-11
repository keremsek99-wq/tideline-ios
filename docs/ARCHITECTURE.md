# Above Water (codename Tideline) — architecture

Above Water draws a person's working week as an island. Every task is a peak; its height
(*elevation*) is how hard the task is for AI to take over. The water is the frontier's
measured capability and rises with every frontier release.

```
iOS app (SwiftUI, iOS 17)          Supabase                         Data
───────────────────────────        ─────────────────────────        ──────────────────────────
Onboarding → Scan → Reveal   ──▶   functions/scan  ── Claude ──▶    onet_tasks (19,265)
Island · Forecast · You             (anonymous auth, RLS)            occupations (923)
IslandModel (marching squares)     functions/tide  ── APNs          tide_configs (METR)
TideModel (forecasts on device)    Postgres + pg_trgm               pipeline/ (Python, CI)
StoreKit 2 (Pro)
```

## The model

One scale for tasks and water: **doublings of autonomous task length** (log2 minutes),
mapped to 0–100 where 100 is one work-year (2,000 h). One doubling = 100 / log2(120,000) ≈ **5.93 points**.

**Elevation of a task** (scan time, `functions/_shared/model.ts`):

| Term | Doublings |
| --- | --- |
| log2(unit minutes): one self-contained unit of the task, done end to end | base |
| physical (0–1): hands, body, presence at a place | + 7 × physical |
| trust (0–1): value depends on a human relationship | + 3 × trust |
| accountability (0–1): someone signs off and carries responsibility | + 2 × accountability |
| ambiguity (0–1): contested goals, novel judgment | + 1.5 × ambiguity |
| O*NET β (Eloundou et al.): 1 / 0.5 / 0 | − 1 / 0 / + 2 |
| O*NET automation tier: T0 / T3 / T4 | + 0.5 / − 0.5 / − 1 |

The factors come from Claude (tool-use JSON, untrusted, clamped). β and the tier come from the
matched O*NET task. Move kinds are derived from the result, not from the model's wording:
underwater → delegate (β = 1 or T3/T4) or augment; shoreline → prepare; high ground → climb; summit → hold.

**Water level**: `5.93 × log2(h50 × 60 × reliability)`. `h50` is METR's 50%-success time horizon
(27 h, 2026-11-20), `reliability` = 0.25 (dependable hand-off ≈ a quarter of the 50% horizon).
Both live in `tide_configs`; a new row is a new tide, no app release needed.

**Scenarios**: horizon doubling every 7 mo (Drift), 3.6 mo (Trend, METR combined suite), 1.65 mo
(FOOM, METR verifiable subset). `level(t) = level₀ + 5.93 × t / doubling`.

**Statuses**: underwater (below the water), shoreline (floods within 6 months on Trend),
summit (the highest task), high ground (the rest). **Horizon** = months on Trend until more than
half the week's hours are underwater.

`model/test_vectors.json` pins Python (`pipeline/tideline_model.py`), TypeScript and Swift to the
same numbers. Change the model in Python, run `python pipeline/make_fixtures.py`, then make the
other two pass.

## Scan stability

- The model scores each task on fixed scales: `unit_minutes` from a 17-step ladder (5 … 9600) and the
  four premiums from five anchored levels (0, 0.25, 0.5, 0.75, 1), with reference tasks from roles
  outside our eval set. Off-scale values are snapped (`scan_logic.ts`). `temperature` is not accepted
  by the current model, so the scales do the stabilising.
- Physical scale (2026-12-04): "must be done in person on site" is at least 0.5, with shop-floor and
  patient-exam reference tasks. Without it the model rated in-person service work as screen work.
- Identical input returns identical scoring: `scan_cache` keys the model's tool output by
  SHA-256(model, prompt, tool schema, role, week), case- and whitespace-insensitive, for 30 days.
  Changing the prompt or model starts a fresh cache. Scoring is re-applied to the current tide on every hit.
- Eval (2026-12-04, 3 runs each, before → after scales): accountant share 64% → 64% with most tasks now
  identical run to run; nurse 21% → 21%; product marketing 30–45% → 45–57% (tasks near the waterline flip);
  software engineer 93–100% underwater after.

## Atlas

`functions/atlas` builds the typical 40-hour week of an O*NET occupation from its task statements with the
same prompt scales as the scan, stores the model's task list in `occupation_islands` (one row per occupation
and prompt version, public read) and re-scores it against the current tide on every call. New builds are
capped at 20 per user per day (`atlas_events`). The app's popular list is pre-built after each prompt change.

A week is only used if, after dropping tasks under half an hour, it has 5+ tasks and 30 to 50 hours
(`usableWeek`). The model gets one retry with the problem named; a cached week that fails is rebuilt, and the
rankings skip islands whose pairs fail the same check (`usablePairs`).

"Underwater now" is a threshold count, so two similar jobs can read 0% and 38% when their lowest tasks sit a
few points either side of the waterline (Marketing Managers' lowest task is 3 points above it: about two months
on Trend). Read it with the horizon, which is the less jumpy number. Don't tune the reference tasks to move a
particular job.

## Calibration notes (open)

- `reliability` and the premiums are judgement calls. Watch scan results across occupations before launch;
  everything above is tunable without an app update except the premiums (server-side at scan time) —
  stored elevations would need a re-score job.
- Occupation matching is trigram similarity on O*NET titles. Add O*NET *Alternate Titles* (CI can
  download it from onetcenter.org) before launch; generic titles ("nurse") match poorly today.
- Anthropic Economic Index observed usage (`onet_tasks.aei_share`) is not used yet. Plan: lower
  elevation by up to one doubling for tasks with high automated usage share.

## Backend (live)

Project `above-water` (ref `svskntiqbuwqpywcelxu`, org Site Fabrikası, free plan). Done on 2026-12-04:

- Schema and grants applied from the SQL editor; recorded in `supabase_migrations.schema_migrations`
  so `supabase db push` continues from here.
- O*NET seed loaded with `backend/supabase/seed/load_from_github.sql` (923 occupations, 19,265 tasks).
- Anonymous sign-ins on. App uses the publishable key (`AppConfig.swift`).
- `scan` and `tide` deployed from `backend/supabase/dist/` (single-file bundles,
  `python backend/scripts/bundle_functions.py`), legacy JWT verification off for both.
- `ANTHROPIC_API_KEY` set (Şirvanlı org key, expires 2027-01-03: renew before then or scan answers 502).
- `scan_cache` table: `migrations/20261204000200_scan_cache.sql`.

Later changes deploy through `.github/workflows/deploy-backend.yml` once the
`SUPABASE_ACCESS_TOKEN` Actions secret exists. Optional secrets: `ANTHROPIC_MODEL`,
`TIDE_ADMIN_TOKEN` (otherwise tide accepts the service role key), `APNS_*` for pushes.

Releasing a new tide (dry run by default):

```
curl -X POST "$SUPABASE_URL/functions/v1/tide" -H "x-tideline-admin: $TIDE_ADMIN_TOKEN" \
  -H "content-type: application/json" \
  -d '{"h50Hours": 34, "measuredAt": "2027-01-15", "source": "METR …", "dryRun": true}'
```

## App Store Connect

- Bundle id `com.keremsekerci.abovewater`, App Store name "Above Water" (subtitle: "Your AI job forecast").
- Subscription group *Above Water Pro*: `abovewater.pro.yearly` ($79.99, 1-week free trial), `abovewater.pro.monthly` ($12.99).
- TestFlight: `.github/workflows/testflight.yml` (manual), API key "Above Water CI" (Admin). Build 2 (commit 064c776) is the first submittable build.
- Listing copy, review notes and privacy answers: `store/listing_en-US.md`. Free app, 174 countries (no China mainland), categories Business / Productivity, 4+.
- Pro unlocks the Forecast tab only. The paywall lists only that; push alerts and what-if roles are Week 2 and must not be advertised until they ship.

## Week 2

Push registration (APNs entitlement + `push_tokens`), Tide report screen, Moves (Climb or Sail),
lock-screen widget, share-card variants, privacy policy hosting.

## App Store screenshots

`scripts/panorama_store_shots.py` builds the store set from the raw captures on the `store-screenshots` branch
(push to `store-shots` to recapture): one panorama across seven frames, with a waterline that rises from the
first frame to the last, real captures in large phones, and cards that repeat the sample week's real numbers.
Output in `store/screenshots-panorama` (6.9" 1320x2868 and 6.3" 1206x2622). Keep text cards inside their own
frame: the App Store shows frames with gaps, so a card cut at an edge reads as broken. Screenshots belong to a
version; the submit workflow replaces the English sets when its commit message contains `[screenshots]`.
