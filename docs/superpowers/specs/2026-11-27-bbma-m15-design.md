# BBMA M15 Live Lane Design

**Status:** Approved  
**Date:** 2026-11-27

## Goal

Run taught BBMA live on **XAUUSD M15** alongside existing **H1** BBMA, via a second MT5 EA instance (no AI gate).

## Decision

- Keep H1 BBMA as `timeframe=bbma` (unchanged behavior).
- Add M15 BBMA as `timeframe=bbma_m15`.
- Same EA binary with inputs: `SignalPeriod` (default H1), `BiasPeriod` (default H4), `LaneId` (default `bbma`).
- M15 instance: SignalPeriod=M15, BiasPeriod=H1, LaneId=`bbma_m15`.

## Mapping

| Instance | Chart | Entry | Bias | Published TF |
|----------|-------|-------|------|--------------|
| H1 (existing) | XAUUSD,H1 | H1 | H4 | `bbma` |
| M15 (new) | XAUUSD,M15 | M15 | H1 | `bbma_m15` |

Open-signal uniqueness is per `(symbol, timeframe)`, so H1 BBMA, M15 BBMA, and scalp `15m` do not collide.

## Scope

**In**
- Parameterize `KiarosBBMA.mq5` (+ public tools copy)
- API allowlist + outcome minutes + auxiliary session
- BBMA browse tab includes both lanes
- Deploy second chart on yourmom

**Out**
- Python engine BBMA scan
- Changing scalp `cloud_mss`
- Replacing H1 BBMA

## Success

- H1 EA still publishes `bbma`
- M15 EA publishes `bbma_m15` and appears under BBMA tab
- Tick/outcome tracking uses 15m bars for `bbma_m15`
