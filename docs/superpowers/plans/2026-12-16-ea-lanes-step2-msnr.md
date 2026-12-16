# EA lanes step 2: KiarosCommon + MSNR EA: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A live `msnr` lane on gold H1, published by a new KiarosMSNR EA that
is built on a shared `KiarosCommon.mqh`.

**Architecture:** `mt5/KiarosCommon.mqh` holds everything strategy-agnostic:
the shared inputs, HTTP post, chart screenshot upload, pins and level lines,
Wilder ATR, the H4 EMA9/21 bias, pivots, R targets, publishing, history pins
and the closed-bar `OnTick` loop. An EA defines `KIAROS_EA`, `KIAROS_LANE` and
`KIAROS_STRATEGY`, then implements
`bool KDetect(const int shift, KSetup &setup)`, and the loop calls it. The site
and engine learn the `msnr` lane the same way `bbma_h4` did (#9), and the MSNR
tab goes from coming-soon to live.

**Tech Stack:** MQL5 (MetaEditor64 on the VPS), Python 3.12 + pytest, Next.js + Vitest.

Spec: `docs/superpowers/specs/2026-12-16-ea-strategy-lanes-design.md`
Reference detector: `signals/strategies/msnr/detector.py`

---

### Task 1: Engine knows the `msnr` lane

**Files:** `signals/models.py`, `tests/core/test_smc_session.py`

- [ ] Add failing asserts to `test_smc_timeframe_does_not_collide_with_swing`:
  `broker_interval("msnr") == "1h"` and `TIMEFRAME_MINUTES["msnr"] == 60`.
  Run `.venv/bin/python -m pytest tests/core/test_smc_session.py -q` → FAIL.
- [ ] Add `"msnr": 60` to `TIMEFRAME_MINUTES` and `"msnr": "1h"` to `BROKER_INTERVAL`.
  Add an `AUXILIARY_SESSIONS` entry: `TradingSession(name="msnr_ea",
  timeframe="msnr", max_open_days=14, strategy="msnr")`, with a comment
  saying it is the MSNR EA lane with no AI gate. Run the test → PASS. Then run
  the full pytest suite.

### Task 2: API accepts `msnr` on the `msnr` lane

**Files:** `web/src/lib/mt5-signal.ts`, `web/tests/lib/mt5-signal.test.ts`

- [ ] Failing tests: `parseMt5SignalBody({...valid, timeframe: "msnr",
  indicators: { strategy: "msnr", entry_mode: "rejection" }})` is accepted,
  and the same body with `timeframe: "smc"` is rejected (`"error" in out`).
- [ ] Implement:
  - add `"msnr"` to `MT5_LIVE_TIMEFRAMES` and `MT5_LIVE_STRATEGIES`
  - `STRATEGY_LANE.msnr = "msnr"`
  - make the rationale fallback name MSNR for `strategy === "msnr"`. Read the
    existing ternary at the `strategy === "ict_smc"` line and extend it.

### Task 3: Site lane plumbing + live MSNR tab

**Files:**
- `web/src/lib/signals.ts`: add `&timeframe=neq.msnr` to `EXCLUDE_EA_LANES`
- `web/src/lib/format.ts`: `if (timeframe === "msnr") return "MSNR";`
- `web/src/lib/supabase/admin.ts`: `PENDING_CHART_TFS` adds `"msnr"`
- `web/src/app/api/mt5/charts/pending/route.ts`: `msnr: 60`
- `web/src/lib/signals-browse-tabs.ts`:
  - remove `"msnr"` from `COMING_SOON_TABS`
  - add it to `SignalsBrowseTab`
  - `parseSignalsBrowseTab` returns `"msnr"`
  - the option becomes `{ id: "msnr", label: "MSNR", hint: "XAU Live EA", code: "MSNR" }`
  - add an admin option too
- `web/src/components/signals/SignalsBrowse.tsx`: an `MSNR_SESSION` constant
  (timeframe `msnr`, lane `default`, subtitle "XAU H1 — Malaysian S/R body
  zones, direct MT5 EA, no AI filter") and a `tab === "msnr"` `SessionBlock`
  branch next to SMC
- Tests:
  - `signals.test.ts`: the AI lane excludes `timeframe=neq.msnr`
  - `signals-browse-tabs.test.ts`: `parseSignalsBrowseTab("msnr") === "msnr"`,
    `isComingSoonTab("msnr") === false`, and the option isn't `comingSoon`

- [ ] Write the tests, see them fail, implement, then run vitest, eslint and `tsc --noEmit`.

### Task 4: `mt5/KiarosCommon.mqh`

The code is taken from `KiarosSMC.mq5` and generalised:
- Shared inputs: AppSymbol, SignalApiUrl, ChartApiUrl, WebhookSecret,
  SignalPeriod=H1, BiasPeriod=H4, UploadChartShot, ChartWidth, ChartHeight,
  ShowSignalPins, HistoryPinBars, Confidence, MinBars.
- `struct KSetup`, with these fields:
  - `direction`, `entry`, `stop`, `tp1`, `tp2`, `tp3`, `atr`, `bias`
  - `label` (the pin text)
  - `zoneLow`, `zoneHigh`, `zoneTime` (optional level lines)
  - `indicatorsJson` (strategy-specific JSON members, no braces)
  - `rationale`
- Helpers: `KCopy1`, `KWilderAtr(rates, n, period)` (the same seed and
  smoothing as `signals/analysis/indicators.py:atr`), `KHtfBiasAt(shift)`
  (EMA9/21 on the last BiasPeriod bar closed by the signal bar's close),
  `KPivotLows` and `KPivotHighs(rates, n, left, right, idxs)`,
  `KFillRTargets`, `KRiskOk(entry, stop, atr, maxStopAtr)`.
- Chart: `KPinsClear`, `KLevelLine`, `KPinSignal(setup, shift, withLevels)`,
  `KUploadSetupChart(id)`.
- Publish: `KPublish(setup)` posts `timeframe=KIAROS_LANE`,
  `indicators={"strategy":KIAROS_STRATEGY, <indicatorsJson>,
  "htf_trend":..., "source":"mt5_ea"}`. It returns `1` on 200, `0` on 409
  (treated as done, so no retry), and `-1` on failure.
- Loop: `KOnInit()` (checks the secret and creates the H4 EMA handles),
  `KOnDeinit()`, and `KOnTick()`. `KOnTick` pins history once with no push,
  then on each new closed SignalPeriod bar calls `KDetect(1, setup)`. It pins
  and publishes when a setup is found, and retries a failed publish every 15s
  for the same bar.

### Task 5: `mt5/KiarosMSNR.mq5` (port of the MSNR detector)

- Inputs: the detector constants as inputs, with the same names and defaults
  as `detector.py` (StructureLookback 120, PivotLeft/Right 2, ZoneAtrFraction
  0.45, MinZoneAtr 0.08, MinRejectionWickAtr 0.12, MaxPierceAtr 0.55,
  StopAtrBuffer 0.45, MaxStopAtr 3.0, MaxBarsAfterBreak 12,
  MaxUnfreshTouches 1).
- `KDetect(shift, setup)`:
  1. CopyRates `StructureLookback` closed bars ending at `shift`, ascending.
  2. Wilder ATR is computed over `StructureLookback + 100` bars.
  3. Body-zone clustering over the pivot lows and highs, including freshness
     and touches, which exclude the signal bar.
  4. Detectors in priority order: rejection long, rejection short, RBS long,
     SBR short. Each mirrors the Python function of the same name, including
     the bias gates (`bias<0` blocks longs and `bias>0` blocks shorts).
- `indicatorsJson`: `entry_mode`, `side`, `zone_low`, `zone_high`,
  `zone_fresh`, `zone_touches`, `atr`.
- Copy it to `web/public/tools/` next to the other EAs.

### Task 6: PR, compile on the VPS, merge, deploy

- [ ] Run full pytest + vitest + lint. Commit and push the branch
  `feat/ea-msnr-lane`, then open the PR.
- [ ] Before the merge, upload `KiarosCommon.mqh` and `KiarosMSNR.mq5` to
  `C:\ProgramData\Kiaros\build\` and compile with MetaEditor64. Fix the code
  until it reports 0 errors, then push the fixes to the PR.
- [ ] Merge (user approval) and wait for the Vercel deploy.
- [ ] VPS deploy script `msnrdeploy.ps1` does the following, in order:
  1. Back up the EA folder and the profile.
  2. Copy both files to `Experts\Kiaros` and compile.
  3. Close MT5.1 gracefully.
  4. Write `chart06.chr`: a clone of chart05 with the expert swapped to
     KiarosMSNR, H1, and `id=26121606`.
  5. Start MT5.1 and print the journal and EA log.
- [ ] Verify:
  - the KiarosMSNR (XAUUSDm,H1) EA loads
  - `history pins:N (no push)` shows a sensible N (between 1 and about 60
    over 300 bars)
  - no new errors appear
  - ticks are fresh
