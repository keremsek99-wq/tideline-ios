# Above Water

*Codename Tideline. The App Store already has a "Tideline" (tide forecasts), so the product ships as Above Water; code, targets and this repo keep the codename.*

**The water is rising.** Above Water turns your week into an island and shows which tasks AI can
already do on its own (underwater), which are next (shoreline) and where your high ground is.
Every frontier release raises the tide; the app re-scores your island and tells you what to do this week.

| Path | What |
| --- | --- |
| `Tideline/`, `Shared/` | SwiftUI app (iOS 17). XcodeGen: `xcodegen generate` |
| `TidelineTests/` | Model parity and island tests |
| `backend/supabase/` | Postgres schema + RLS, `scan` and `tide` edge functions (Deno) |
| `pipeline/` | Scoring model reference (Python), O*NET seed builder, fixtures |
| `model/` | Shared fixtures: test vectors, sample island, default tide |
| `docs/ARCHITECTURE.md` | The model, setup, open calibration questions |

## Run

```
xcodegen generate && open Tideline.xcodeproj
```

Without a backend (`AppConfig.supabaseURL` empty) the scan shows a sample island and says so.

Debug launch arguments: `-seedState sample|empty`, `-screen onboarding|scan|reveal|main`,
`-tab island|forecast|you`, `-proOverride YES`.

## Tests

```
python -m pytest -q pipeline/tests
cd backend/supabase/functions && deno test --allow-read _shared/ && deno check scan/index.ts tide/index.ts
```

iOS unit tests run in CI (`.github/workflows/build.yml`), which also pushes simulator
screenshots to the `ci-screenshots` branch.

## License

The source is public so the work can be followed; it is **not** open source.
© 2026 Kerem Sekerci. All rights reserved. Third-party data and fonts keep their own licenses (below).

## Data

O*NET task statements and exposure labels: Eloundou, Manning, Mishkin, Rock (2023),
"GPTs are GPTs", github.com/openai/GPTs-are-GPTs (MIT). Frontier time horizon: METR.
This product includes information from the O*NET 27.2 Database by the U.S. Department of Labor,
Employment and Training Administration (USDOL/ETA), used under the CC BY 4.0 license. O*NET® is a
trademark of USDOL/ETA. Above Water has modified all or some of this information. USDOL/ETA has not
approved, endorsed, or tested these modifications.
Instrument Serif: SIL Open Font License (`Tideline/Resources/Fonts/OFL.txt`).
