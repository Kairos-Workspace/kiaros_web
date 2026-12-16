# EA lanes step 4: ICT FVG EA: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A live `ict_fvg` lane on gold H1, published by KiarosICTFVG, on the
ICT tab (which was coming soon until now).

**Architecture:** The same shape as steps 2 and 3. KiarosICTFVG includes
`KiarosCommon.mqh` and implements `KDetect`. The site, API and engine learn
the `ict_fvg` lane. The lane id is distinct from the paused 1m/5m `ict_fvg`
scalping sessions: they share the strategy name but not the timeframe.

**Tech Stack:** MQL5, Python 3.12 + pytest, Next.js + Vitest.

## Rules being ported (classic tier of `signals/strategies/ict_fvg/detector.py`)

- Window: 80 closed H1 bars ending at the signal bar. Pivots use left/right
  2, and ATR is Wilder 14.
- Sweep: scan the newest bars first, within the last 30 bars and excluding
  the signal bar. A long sweep takes out the latest prior pivot low with a
  wick at least 0.1 ATR beyond it, and the bar closes back above it. Shorts
  mirror this.
- CHoCH: the first close above the latest pivot high before the sweep,
  within 20 bars of it, and no more than 20 bars before the signal bar.
- FVG: an unfilled bullish 3-candle gap in
  `[max(sweep+1, choch-2), signal bar]`, ranked by `(|i - choch|, |mid - entry|)`.
- **Changes from Python:**
  - It fires only when the signal bar is the FIRST retest of that FVG.
    Python fires on any bar up to 12 bars after the retest, and on an EA
    that would repeat the same setup bar after bar.
  - The two fallback tiers are dropped (sweep + CHoCH without an FVG, and
    sweep reclaim alone).
  - The H4 trend vetoes the opposite side. Python only orders the search.
  - TPs are 1R/2R/3R (Python used 0.5/1/2).
- Stop: the sweep extreme ∓ 0.25 ATR, which must be between 0.15 and 4 ATR
  from entry.

## Tasks

1. Engine, test first: `ict_fvg` uses 1h candles (60 min), and an
   `ict_fvg_ea` auxiliary session has a 14-day expiry.
2. API, test first: `ict_fvg` is accepted on `ict_fvg` and rejected on
   `smc`. The rationale fallback is "ICT sweep + CHoCH + FVG retest".
3. Site, test first:
   - ICT is no longer coming soon (only CRT is left)
   - `ICT_SESSION` (timeframe `ict_fvg`)
   - admin `ict` tab mapped to timeframe `ict_fvg`
   - the AI lane excludes `ict_fvg`
   - label "ICT FVG"
   - pending charts (60)
4. `mt5/KiarosICTFVG.mq5` v1.00 plus the `web/public/tools` copy and a
   README row. It compiles in the VPS `build\` folder with 0 errors.
   (MQL5 can't choose between arrays with `?:` in a call, so those are
   explicit branches.)
5. PR, CI, merge (user approval), deploy, then
   `eadeploy.ps1 -EaName KiarosICTFVG -Chart chart08 -ChartId 26121608`
   and verify.
