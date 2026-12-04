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

## Calibration notes (open)

- `reliability` and the premiums are judgement calls. Watch scan results across occupations before launch;
  everything above is tunable without an app update except the premiums (server-side at scan time) —
  stored elevations would need a re-score job.
- Occupation matching is trigram similarity on O*NET titles. Add O*NET *Alternate Titles* (CI can
  download it from onetcenter.org) before launch; generic titles ("nurse") match poorly today.
- Anthropic Economic Index observed usage (`onet_tasks.aei_share`) is not used yet. Plan: lower
  elevation by up to one doubling for tasks with high automated usage share.

## Backend setup

1. Create a Supabase project. Enable **Anonymous sign-ins** (Authentication → Providers).
2. `supabase link --project-ref <ref>` from `backend/`, then `supabase db push` (runs the migration).
3. `DATABASE_URL=… backend/supabase/load_seed.sh` (O*NET occupations and tasks).
4. Secrets: `supabase secrets set ANTHROPIC_API_KEY=… TIDE_ADMIN_TOKEN=…` and, for pushes,
   `APNS_KEY_P8 APNS_KEY_ID APNS_TEAM_ID APNS_TOPIC=com.keremsekerci.abovewater`.
5. `supabase functions deploy scan` and `supabase functions deploy tide --no-verify-jwt`
   (tide authenticates with its own admin header).
6. Put the project URL and anon key in `Tideline/Logic/AppConfig.swift`.

Releasing a new tide (dry run by default):

```
curl -X POST "$SUPABASE_URL/functions/v1/tide" -H "x-tideline-admin: $TIDE_ADMIN_TOKEN" \
  -H "content-type: application/json" \
  -d '{"h50Hours": 34, "measuredAt": "2027-01-15", "source": "METR …", "dryRun": true}'
```

## App Store Connect

- Bundle id `com.keremsekerci.abovewater`, App Store name "Above Water" (subtitle: "Your AI job forecast").
- Subscription group *Above Water Pro*: `abovewater.pro.yearly` ($79.99, 1-week free trial), `abovewater.pro.monthly` ($12.99).
- TestFlight: `.github/workflows/testflight.yml`, same secrets as Serum (`ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8`).

## Week 2

Push registration (APNs entitlement + `push_tokens`), Tide report screen, Moves (Climb or Sail),
lock-screen widget, share-card variants, privacy policy hosting.
