# EA-only strategy lanes (SMC, MSNR, S/R limit, ICT FVG)

Date: 2026-12-16
Status: approved design

## Goal

Every new signal comes from an MT5 EA on the yourmom VPS, with no AI gate.
Next to the three BBMA lanes (`bbma`, `bbma_m15`, `bbma_h4`), add four more
gold (XAUUSD) lanes: SMC, MSNR, S/R limit and ICT FVG. Turn off the engine's
1h AI lane.

## Decisions

- **EA only, gold only.** The engine stops creating signals. It keeps running
  every 15 minutes because it still settles open signals (expiry and outcomes).
- **One EA per strategy, with shared code.** The parts every EA needs move into
  `mt5/KiarosCommon.mqh`: HTTP posting, chart screenshot upload, chart pins,
  level lines, the status comment, the ATR risk check and R-multiple targets.
  Each strategy EA keeps only its own detection rules. BBMA and SMC keep their
  own copies of that code for now, and moving them onto the shared file is out
  of scope.
- **Timeframe.** Every new lane enters on H1 and uses an H4 bias, like SMC.
  ICT FVG moves from 1m/5m to H1, because costs made it lose on low timeframes
  (docs/ict-fvg-backtest-results.md).
- **No gold backtest exists** for any of these. The only profitable backtests
  in this repo are BBMA re-entry and S/R limit, both measured on crypto.
  Running the MT5 Strategy Tester on gold before going live is optional, and
  only done if the user asks for it.

## Lanes

| Strategy | EA | Lane (`timeframe`) | `indicators.strategy` | Site tab |
|---|---|---|---|---|
| SMC | `KiarosSMC.mq5` (exists, v1.01) | `smc` (exists) | `ict_smc` | SMC (exists) |
| MSNR | `KiarosMSNR.mq5` (new) | `msnr` | `msnr` | MSNR (was coming soon) |
| S/R limit | `KiarosSRLimit.mq5` (new) | `sr_limit` | `sr_limit` | S/R (renamed from Supply & Demand) |
| ICT FVG | `KiarosICTFVG.mq5` (new) | `ict_fvg` | `ict_fvg` | ICT (was coming soon) |

For each new lane, the site and engine need what `bbma_h4` got in #9:
- `MT5_LIVE_TIMEFRAMES` and `STRATEGY_LANE` in `web/src/lib/mt5-signal.ts`
- a lane filter in `web/src/lib/signals.ts` (its own tab), excluded from the
  AI/default lanes
- a label in `format.ts`
- `PENDING_CHART_TFS` and the pending-chart period map (60 minutes)
- `TIMEFRAME_MINUTES` and `BROKER_INTERVAL` (`1h`)
- an `AUXILIARY_SESSIONS` entry (14-day expiry) in `signals/models.py`

Telegram uses topic 3, through the existing `/api/mt5/chart` path.

## Strategy rules (ported from the Python detectors)

The Python detectors are the reference for the MQL5 ports. Constants carry over
unchanged unless listed here.

- **MSNR** (`signals/strategies/msnr/detector.py`). Zones come from clustered
  pivot *bodies*, and fresh zones are preferred. Entries are a rejection at a
  fresh body zone, or a break-and-retest (RBS / SBR). The H4 trend decides
  direction: up means longs only, down means shorts only, and a range allows
  either side.
- **S/R limit** (`signals/strategies/sr_limit/detector.py` plus the
  `sr_zone` clustering). Zones are built only from bars *before* the bar that
  filled. A long fires when the just-closed H1 bar opened above a support
  zone's upper edge and traded down into it, with entry at that edge (or at
  the open if the bar gapped through). Shorts mirror this. Signals that go
  against the H4 trend are skipped. The signal posts at that bar's close, the
  same as the backtest model, and `indicators.entry_style = "limit"` marks it.
- **ICT FVG** (`signals/strategies/ict_fvg/detector.py`). Only the classic
  tier is ported: liquidity sweep, then CHoCH, then a retest of the unfilled
  FVG tied to the CHoCH displacement. The two fallback tiers (sweep + CHoCH
  without an FVG, and sweep reclaim alone) are left out. Without them it
  differs clearly from SMC, which is sweep + CHoCH. TP multiples become
  1R/2R/3R like the other EA lanes, not the scalper's 0.5/1/2.
- **SMC** is unchanged and only deployed.

All EAs share the same behaviour:
- they act only on a closed bar
- one post per bar
- on start-up they pin history without posting it
- a `LaneId` input is checked in `OnInit`
- `WebhookSecret` is set only in chart inputs on the VPS, never in git

## AI lane off

- Set `MARKET_SCANNER_ENABLED=false` in `engine.yml`. The engine then skips
  symbol scans but still runs expiry, outcome tracking, chart backfill and
  retention. `swing` stays in `TRADING_SESSIONS`: moving it would rewrite about
  15 test files for the same result. `session-healthcheck.yml` gets the same
  flag, and the healthcheck skips when it is set, so a deliberately silent 1h
  session doesn't raise alerts.
- Site: `HIDE_AI_SCANNER` now defaults to true in code, which hides the AI tab
  and sends `?tab=ai` to All. Setting `NEXT_PUBLIC_HIDE_AI_SCANNER=false`
  brings the tab back. Past AI signals stay in All and in the track record.
- The `confluence` session needs 2+ engine strategies open at once, so it goes
  quiet. It stays registered so open rows settle.

## Delivery (separate PRs, in order)

1. AI lane off, plus SMC deployed on yourmom (H1 chart, H4 bias, lane `smc`).
2. `KiarosCommon.mqh` plus the MSNR EA and its lane.
3. S/R limit EA and lane, with the tab renamed to "S/R".
4. ICT FVG EA and lane.

For each step: the site and engine merge and deploy first, then the EA goes on
yourmom. Before that, back up the EA files and the `KiarosBBMA` profile, close
MT5.1 gracefully, add the chart, restart, and check the journal and EA log. If
the site went last, the site would reject the first signals.

## Testing

- Python: lane timeframe and broker-interval tests (like `test_smc_session.py`),
  plus a test that the healthcheck skips when the scanner is disabled.
- Web: `parseMt5SignalBody` accepts each strategy on its lane and rejects it on
  other lanes; tab URL filters; the AI tab is gone.
- EA: MetaEditor compiles with 0 errors. The history pins on the VPS look
  sensible (some setups, not zero and not hundreds per week). There are no
  4006 or 1003 errors after restart.

## Out of scope

- Moving BBMA and SMC onto `KiarosCommon.mqh`.
- Crypto EA lanes.
- Pending-order signal lifecycle. S/R limit posts after the fill, as above.
