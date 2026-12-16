# EA lanes step 3: S/R limit EA: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A live `sr_limit` lane on gold H1, published by KiarosSRLimit, on
the "S/R" tab (which replaces the "Supply & Demand" coming-soon tab).

**Architecture:** This is the same shape as step 2 (#11). KiarosSRLimit
includes `KiarosCommon.mqh` and implements `KDetect`, porting
`signals/strategies/sr_limit/detector.py` together with
`sr_zone._cluster_zones`. The site, API and engine learn the `sr_limit` lane.
The tab id becomes `sr`, and the old `?tab=supply-demand` links resolve to it.

**Tech Stack:** MQL5, Python 3.12 + pytest, Next.js + Vitest.

## Rules being ported

- Window: the last 120 closed H1 bars ending at the signal bar. `prior` is
  every bar except the signal bar. ATR is Wilder 14 at the signal bar.
- Zones: pivots (left/right 2) of `prior`. Support uses pivot lows and
  resistance uses pivot highs. Prices are sorted and single-linkage clustered
  at 0.5 ATR (each price is compared with the previous price in its group).
  Only zones with at least 2 touches are kept. Each zone keeps
  `low`, `high` and `touches`.
- Long: support zones with `bar.low <= z.high < bar.open`, and the H4 trend
  is not down. Take the zone with the highest `high`; on a tie, the first
  one. Entry is `min(z.high, bar.open)` and the stop is `z.low - 0.5 ATR`.
  It needs `stop < entry` and a risk of at most 2.5 ATR. If that fails, fall
  through to the short check.
- Short mirrors it: resistance zones with `bar.high >= z.low > bar.open`, and
  the trend is not up. Take the lowest `low`. Entry is `max(z.low, bar.open)`
  and the stop is `z.high + 0.5 ATR`.
- Indicators: `side` (support/resistance), `zone_low`, `zone_high`,
  `touches`, `entry_style: "limit"`.

## Tasks

1. Engine (`signals/models.py`, `tests/core/test_smc_session.py`), test
   first: `broker_interval("sr_limit") == "1h"` and
   `TIMEFRAME_MINUTES["sr_limit"] == 60`. Implement the lane maps, plus an
   `AUXILIARY_SESSIONS` entry
   `TradingSession(name="sr_limit_ea", timeframe="sr_limit", max_open_days=14, strategy="sr_limit")`.
2. API (`web/src/lib/mt5-signal.ts`, `web/tests/lib/mt5-signal.test.ts`), test
   first: `sr_limit` is accepted on `sr_limit` and rejected on `msnr`.
   Implement the lane/strategy sets, `STRATEGY_LANE` and the rationale
   fallback "S/R limit at zone edge (MT5 EA, live, no AI gate)".
3. Site, test first:
   - `signals-browse-tabs.ts`: `COMING_SOON_TABS = ["ict", "crt"]`; the tab
     type gains `"sr"`; `parseSignalsBrowseTab` maps both `"sr"` and
     `"supply-demand"` to `"sr"`; the option is
     `{ id: "sr", label: "S/R", hint: "XAU Live EA", code: "S/R" }`, replacing
     Supply & Demand. Add an admin option `{ id: "sr", label: "S/R Limit", ... }`.
   - `SignalsBrowse.tsx`: an `SR_SESSION` constant (timeframe `sr_limit`) and
     a `tab === "sr"` branch.
   - `admin/signals/page.tsx`: tab `sr` mapped to timeframe `sr_limit`.
   - Exclude `sr_limit` from the AI lane in `signals.ts`. Add the label
     `"S/R Limit"` in `format.ts`. Add `sr_limit` to `PENDING_CHART_TFS` and
     to the pending route map (60).
   - Tests: tab parsing (including the legacy id), the option is live, and
     the AI lane excludes `sr_limit`.
4. `mt5/KiarosSRLimit.mq5` v1.00, plus a copy in `web/public/tools/`. Update the README table.
5. Compile in the VPS `build\` folder (0 errors). Then run the full
   pytest/vitest/lint/tsc, open the PR, check CI, merge (user approval), and
   wait for the deploy.
6. VPS: `eadeploy.ps1 -EaName KiarosSRLimit -Chart chart07 -ChartId 26121607`,
   then check that the EA loads, that `history pins:N` looks sensible, and
   that no new errors appear.
