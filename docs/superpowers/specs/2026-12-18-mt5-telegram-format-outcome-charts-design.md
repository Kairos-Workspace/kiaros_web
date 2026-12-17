# MT5 Telegram captions + outcome charts from ChartScreenShot

## Goal

1. Tighten Telegram HTML for **setup** and **outcome** alerts (less noise, clearer ladder).
2. For XAU / MT5-live terminal results (`tp3_hit`, `tp_hit`, `sl_hit`), stop rendering
   Python matplotlib outcome charts. Use a real **MT5 `ChartScreenShot`** instead
   (TickPush pending-queue path), then send that image as the Telegram photo.

Setup publish timing stays unchanged: signal POST → ChartScreenShot → Telegram photo.

## Decisions (approved)

- **Captions:** reformat both setup (`formatSignalAlert`) and outcomes
  (`formatOutcomeAlert` / Python `format_outcome_alert`) to the same compact style.
- **Outcome image source (Approach A):** TickPush polls pending outcome rows,
  opens an MT5 chart, draws Entry/SL/TP lines, screenshots, uploads
  `kind: "outcome"`. No Python `render_outcome_chart` for XAUUSD / MT5-live lanes.
- **When to photo:** terminal only — `tp3_hit`, `tp_hit`, `sl_hit`. Partial
  `tp1_hit` / `tp2_hit` stay text-only (immediate).
- **Terminal Telegram:** one photo message when the MT5 outcome chart lands
  (do **not** send a text-only TP3/SL alert first on the MT5 tick path). TP1/TP2
  still alert immediately as text.
- **Crypto / non-MT5:** keep existing Python outcome-chart path for now.
- **Web card:** still store `outcome_chart_url` from the MT5 upload so the
  dashboard shows the same screenshot.

## Out of scope

- Changing EA detection timing (H1 close / CHoCH window).
- Sending setup Telegram before the setup chart lands.
- Outcome charts for TP1/TP2 or `expired`.
- Replacing historical Python outcome PNGs already stored.
- Turning TickPush pending **setup** charting back on for gold (EA strategy
  EAs already upload their own setup shots).

## Caption format

Shared rules: HTML parse mode, topic unchanged (`TELEGRAM_TOPIC_ID`), caption
≤1000 chars for photos, fewer decorative emoji / divider lines.

### Setup (photo caption)

```
🟢 LONG · XAUUSD · smc
Entry  <code>…</code> · SL  <code>…</code>
TP1 <code>…</code> · TP2 <code>…</code> · TP3 <code>…</code>
R:R 1 : n · after TP1 move SL → entry
<i>rationale…</i>
```

- Direction emoji: long 🟢 / short 🔴.
- Timeframe shown as stored lane id (`smc`, `bbma`, `bbma_m15`, …).
- Confidence bar removed from caption (still stored on the row).

### Outcome (text TP1/TP2; photo caption for terminal)

```
✅ TP1 HIT · XAUUSD · LONG
Entry <code>…</code> → <code>…</code>  (+n.nn)
<i>Next: TP2</i>
```

Terminal example:

```
🏆 TP3 HIT · XAUUSD · LONG
Entry <code>…</code> → <code>…</code>  (+n.nn)
```

Keep parity between TypeScript (`web/src/lib/outcome-alert.ts`) and Python
(`signals/clients/telegram.py`) formatters so crypto cron alerts match.

## Architecture

### A. Pending outcome charts API

Extend the MT5 charts pending surface so TickPush can pull closed XAU rows that
still need an outcome screenshot:

- Existing: `GET /api/mt5/charts/pending` → open/recent rows missing `chart_url`
  (setup). Leave as-is for non-EA consumers; gold EA setups already self-upload.
- Extend the same route with `?kind=outcome` (default remains setup). Outcome
  mode calls `listPendingOutcomeCharts` instead of setup pending.

Return the same flat fields TickPush already understands (`id`, levels,
`period_minutes`, direction, annotations when useful) plus `kind: "outcome"`.

Admin helper: `listPendingOutcomeCharts(symbol, { limit })` —
`status in (tp3_hit, tp_hit, sl_hit)`, `outcome_chart_url` is null, symbol match,
newest closed first.

### B. TickPush upload path

In `mt5/KiarosTickPush.mq5` (and `web/public/tools` copy):

- Enable polling for **outcome** pending rows (dedicated flag or reuse
  `UploadPendingCharts` scoped to outcomes so we do not resurrect gold setup
  polling).
- Reuse `ProcessOnePending`: draw Entry/SL/TP1–3 on a shot chart →
  `ChartScreenShot` → `POST /api/mt5/chart` with
  `"kind":"outcome","tight_frame":false`.
- Poll interval stays ~`ChartPollSec` (default 20s).

### C. Chart upload → Telegram

`POST /api/mt5/chart` today sends Telegram only for first **setup** upload.
Extend:

- First **outcome** upload (`kind === "outcome"` && no previous
  `outcome_chart_url`): load alert row, `formatOutcomeAlert(row, status)`,
  `sendTelegramPhoto(url, caption, …)`.
- Persist URL via existing `setSignalChartUrl(..., "outcome")`.

### D. MT5 tick path — skip text on terminal

`web/src/lib/outcome-apply.ts` currently texts every alertable event, including
TP3/SL, while `outcome_chart_url` is always null on live hits.

Change: for terminal alertable outcomes (`tp3_hit`, `tp_hit`, `sl_hit`), **do
not** call `sendTelegramMessage`. TickPush + chart route own the photo alert.
TP1/TP2 unchanged (immediate text).

If the outcome chart never uploads (VPS down), operator can re-enable text
fallback later; out of scope for v1 (prefer one clean photo message).

### E. Python cron — skip XAU render

In `signals/outcomes/tracker.py` `_attach_and_store_chart` / backfill:

- If the row is XAUUSD (or `indicators.source === "mt5_ea"` / MT5 live
  timeframe set), **skip** `attach_outcome_chart` (matplotlib). Leave
  `outcome_chart_url` null so TickPush pending queue can fill it.
- Crypto and other non-MT5 symbols keep the Python render path.

## Data flow

```
TP3/SL hit (TickPush ticks → /api/mt5/tick)
  → claim outcome in DB (status terminal, outcome_chart_url null)
  → no Telegram yet

TickPush poll → pending outcome
  → MT5 ChartScreenShot + levels
  → POST /api/mt5/chart kind=outcome
  → store outcome_chart_url
  → Telegram photo + compact caption
```

Setup path unchanged:

```
EA Detect → POST /api/mt5/signal → ChartScreenShot → POST /api/mt5/chart kind=setup
  → Telegram photo + compact setup caption
```

## Error handling

- Screenshot / upload failure: leave `outcome_chart_url` null; next poll retries.
- Telegram photo failure after URL stored: log only (URL still on row for web).
- Unknown `period_minutes`: skip that pending row (same as setup pending).

## Testing

- Unit: new caption snapshots for setup + each outcome status (TS + Python).
- Unit: `outcome-apply` does not text terminal outcomes; still texts TP1/TP2.
- Unit/API: pending-outcome listing filters + chart route telegrams on first
  outcome upload only.
- Manual on VPS: force a closed row without `outcome_chart_url`, confirm
  TickPush uploads and Telegram shows MT5 screenshot.

## Deploy notes

1. Ship web API + caption changes.
2. Deploy updated `KiarosTickPush.mq5` to yourmom with outcome chart polling on
   and `WebhookSecret` set.
3. Confirm WebRequest allowlist still includes
   `https://kairos-fx-ai.vercel.app`.
