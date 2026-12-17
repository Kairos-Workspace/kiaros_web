# MT5 Telegram Captions + Outcome ChartScreenShot Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Compact Telegram captions for setup + outcomes, and replace Python-drawn XAU terminal outcome charts with MT5 `ChartScreenShot` via TickPush pending queue.

**Architecture:** Reformat shared caption helpers (TS + Python). On MT5 tick path, skip text alerts for terminal outcomes (`tp3_hit` / `tp_hit` / `sl_hit`); TickPush polls `GET /api/mt5/charts/pending?kind=outcome`, screenshots levels on a live chart, uploads `kind=outcome`, and `/api/mt5/chart` sends the photo. Python cron skips matplotlib attach for XAU / MT5-live rows.

**Tech Stack:** Next.js API routes, Vitest, MQL5 (`KiarosTickPush.mq5`), Python `signals/outcomes` + `signals/clients/telegram.py`, Supabase REST.

**Spec:** `docs/superpowers/specs/2026-12-18-mt5-telegram-format-outcome-charts-design.md`

---

## File map

| File | Responsibility |
|------|----------------|
| `web/src/lib/outcome-alert.ts` | Compact `formatSignalAlert` + `formatOutcomeAlert` |
| `web/src/lib/outcome-apply.ts` | Skip Telegram text on terminal outcomes |
| `web/src/lib/supabase/admin.ts` | `listPendingOutcomeCharts`; `getSignalAlertRow` includes `status` |
| `web/src/app/api/mt5/charts/pending/route.ts` | `?kind=outcome` branch |
| `web/src/app/api/mt5/chart/route.ts` | First outcome upload → Telegram photo |
| `web/tests/lib/outcome-alert.test.ts` | Caption snapshots |
| `web/tests/lib/mt5-signal.test.ts` | Update `formatSignalAlert` expectations |
| `web/tests/lib/outcome-apply.test.ts` | Terminal = no text alert |
| `signals/clients/telegram.py` | Compact Python formatters (parity) |
| `tests/core/test_telegram.py` | Update expectations |
| `signals/outcomes/tracker.py` | Skip XAU / MT5-live matplotlib outcome charts |
| `tests/core/test_outcome.py` | Assert skip for XAU |
| `mt5/KiarosTickPush.mq5` | Poll outcome pending; upload `kind=outcome` |
| `web/public/tools/KiarosTickPush.mq5` | Keep in sync with `mt5/` |

---

### Task 1: Compact TypeScript caption formatters

**Files:**
- Modify: `web/src/lib/outcome-alert.ts`
- Modify: `web/tests/lib/outcome-alert.test.ts`
- Modify: `web/tests/lib/mt5-signal.test.ts`

- [ ] **Step 1: Rewrite failing caption tests**

Replace / extend tests so they expect the compact shapes from the spec:

```ts
// web/tests/lib/outcome-alert.test.ts
it("formats a long TP1 hit compactly", () => {
  const text = formatOutcomeAlert(row({ take_profit_1: 110 }), "tp1_hit");
  expect(text).toContain("TP1 HIT");
  expect(text).toContain("BTCUSDT");
  expect(text).toContain("LONG");
  expect(text).toContain("Next: TP2");
  expect(text).not.toContain("━━━━━━━━");
});

it("formats TP3 without next-hint", () => {
  const text = formatOutcomeAlert(
    row({ take_profit_3: 120, take_profit: 120 }),
    "tp3_hit",
  );
  expect(text).toContain("TP3 HIT");
  expect(text).not.toContain("Next:");
});
```

```ts
// web/tests/lib/mt5-signal.test.ts — formatSignalAlert block
expect(text).toContain("LONG · XAUUSD · 1h");
expect(text).toContain("Entry");
expect(text).toContain("TP1");
expect(text).toContain("after TP1 move SL → entry");
expect(text).toContain("Taught BBMA");
expect(text).not.toContain("LONG SIGNAL");
expect(text).not.toContain("████");
```

- [ ] **Step 2: Run tests — expect FAIL**

Run: `cd web && npx vitest run tests/lib/outcome-alert.test.ts tests/lib/mt5-signal.test.ts`
Expected: FAIL on new string expectations.

- [ ] **Step 3: Implement compact formatters**

In `web/src/lib/outcome-alert.ts`, replace `formatOutcomeAlert` and `formatSignalAlert` bodies:

```ts
export function formatOutcomeAlert(row: SignalRow, outcome: string): string {
  const entry = row.entry;
  const direction = row.direction;
  const [emoji, title, nextHint] =
    OUTCOME_META[outcome] ?? ["•", outcome.toUpperCase().replace(/_/g, " "), ""];

  let exitPrice: number;
  if (outcome === "sl_hit") {
    exitPrice = row.stop_loss;
  } else {
    const tpMap: Record<string, number | null | undefined> = {
      tp1_hit: row.take_profit_1 ?? row.take_profit,
      tp2_hit: row.take_profit_2,
      tp3_hit: row.take_profit_3,
      tp_hit: row.take_profit_3 ?? row.take_profit,
    };
    exitPrice = tpMap[outcome] ?? row.take_profit ?? 0;
  }

  let move = exitPrice - entry;
  if (direction === "short") move = -move;
  const moveStr = `${move >= 0 ? "+" : ""}${move.toFixed(2)}`;

  const lines = [
    `${emoji} <b>${title}</b> · <b>${esc(row.symbol)}</b> · <b>${esc(direction.toUpperCase())}</b>`,
    `Entry ${price(entry)} → ${price(exitPrice)}  (${moveStr})`,
  ];
  if (nextHint) {
    // Map old verbose hints to short "Next: TPn"
    if (outcome === "tp1_hit") lines.push(`<i>Next: TP2</i>`);
    else if (outcome === "tp2_hit") lines.push(`<i>Next: TP3</i>`);
  }
  return lines.join("\n");
}

export function formatSignalAlert(opts: {
  symbol: string;
  timeframe: string;
  direction: string;
  entry: number;
  stopLoss: number;
  takeProfit: number;
  takeProfit2: number;
  takeProfit3: number;
  confidence: number;
  rationale: string;
}): string {
  const dot = directionDot(opts.direction);
  const risk = Math.abs(opts.entry - opts.stopLoss);
  const reward = Math.abs(opts.takeProfit3 - opts.entry);
  const rr = risk > 0 ? (reward / risk).toFixed(2) : "—";
  return [
    `${dot} <b>${esc(opts.direction.toUpperCase())}</b> · <b>${esc(opts.symbol)}</b> · <code>${esc(opts.timeframe)}</code>`,
    `Entry  ${price(opts.entry)} · SL  ${price(opts.stopLoss)}`,
    `TP1 ${price(opts.takeProfit)} · TP2 ${price(opts.takeProfit2)} · TP3 ${price(opts.takeProfit3)}`,
    `R:R 1 : ${rr} · after TP1 move SL → entry`,
    `<i>${esc(opts.rationale)}</i>`,
  ].join("\n");
}
```

Update `OUTCOME_META` nextHint strings if still used, or leave unused for terminal titles only:

```ts
const OUTCOME_META: Record<string, [emoji: string, title: string, nextHint: string]> = {
  sl_hit: ["🛑", "STOP LOSS", ""],
  tp1_hit: ["✅", "TP1 HIT", "next"],
  tp2_hit: ["✅", "TP2 HIT", "next"],
  tp3_hit: ["🏆", "TP3 HIT", ""],
  tp_hit: ["🏆", "TAKE PROFIT", ""],
};
```

Remove unused `DIVIDER` / confidence-bar helpers if nothing else references them.

- [ ] **Step 4: Run tests — expect PASS**

Run: `cd web && npx vitest run tests/lib/outcome-alert.test.ts tests/lib/mt5-signal.test.ts`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add web/src/lib/outcome-alert.ts web/tests/lib/outcome-alert.test.ts web/tests/lib/mt5-signal.test.ts
git commit -m "feat(telegram): compact setup and outcome captions"
```

---

### Task 2: Skip terminal text alerts on MT5 tick path

**Files:**
- Modify: `web/src/lib/outcome-apply.ts`
- Modify: `web/tests/lib/outcome-apply.test.ts`

- [ ] **Step 1: Update tests for terminal = no text**

Change the `sl_hit` test to expect **zero** alerts. Add an explicit TP3 case and keep TP1 alerting:

```ts
it("claims terminal sl_hit but does not text-alert (MT5 photo owns it)", async () => {
  const d = deps([true]);
  const { latest } = await applyTickEvents(row(), [["sl_hit", "2026-08-04T12:00:00Z"]], d);
  expect(latest).toBe("sl_hit");
  expect(d.alerts).toHaveLength(0);
});

it("claims tp3_hit but does not text-alert", async () => {
  const d = deps([true]);
  const { latest } = await applyTickEvents(row(), [["tp3_hit", "2026-08-04T12:00:00Z"]], d);
  expect(latest).toBe("tp3_hit");
  expect(d.alerts).toHaveLength(0);
});

it("still texts immediate tp1_hit", async () => {
  const d = deps([true]);
  await applyTickEvents(row(), [["tp1_hit", "2026-08-04T12:00:00Z"]], d);
  expect(d.alerts).toHaveLength(1);
  expect(d.alerts[0]).toContain("TP1 HIT");
});
```

- [ ] **Step 2: Run — expect FAIL on sl_hit / tp3 cases**

Run: `cd web && npx vitest run tests/lib/outcome-apply.test.ts`
Expected: FAIL (still alerts on terminal)

- [ ] **Step 3: Gate telegram on non-terminal alertables only**

In `web/src/lib/outcome-apply.ts`:

```ts
const PHOTO_DEFERRED = new Set(["tp3_hit", "tp_hit", "sl_hit"]);

// inside loop, replace alert condition:
if (
  !freezeOnly &&
  ALERTABLE.has(outcome) &&
  !PHOTO_DEFERRED.has(outcome) &&
  deps.telegramBotToken &&
  deps.telegramChannelId
) {
  try {
    await deps.sendTelegramMessage(
      formatOutcomeAlert(row, outcome),
      deps.telegramBotToken,
      deps.telegramChannelId,
    );
  } catch {
    // best-effort
  }
}
```

- [ ] **Step 4: Run — expect PASS**

Run: `cd web && npx vitest run tests/lib/outcome-apply.test.ts`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add web/src/lib/outcome-apply.ts web/tests/lib/outcome-apply.test.ts
git commit -m "fix(mt5): defer terminal outcome Telegram to chart upload"
```

---

### Task 3: `listPendingOutcomeCharts` + alert row status

**Files:**
- Modify: `web/src/lib/supabase/admin.ts`
- Create or extend: `web/tests/lib/pending-outcome-charts.test.ts` (mock `fetch`) — only if the repo already mocks admin REST; otherwise cover via route test in Task 4.

- [ ] **Step 1: Extend `SignalAlertRow` + `getSignalAlertRow` select**

```ts
export type SignalAlertRow = {
  // ...existing fields...
  status: string | null;
  outcome_chart_url?: string | null;
};

// in getSignalAlertRow select string, append:
// `,status,outcome_chart_url`
```

- [ ] **Step 2: Add `listPendingOutcomeCharts`**

Place after `listPendingSetupCharts`:

```ts
const PENDING_OUTCOME_STATUSES = ["tp3_hit", "tp_hit", "sl_hit"] as const;
const PENDING_OUTCOME_MAX_AGE_HOURS = 72;

export type PendingOutcomeChart = PendingSetupChart & {
  status: string;
  closed_at: string | null;
};

export async function listPendingOutcomeCharts(
  symbol: string,
  opts: { limit?: number } = {},
): Promise<PendingOutcomeChart[] | null> {
  const cfg = config();
  if (!cfg) return null;
  const canon = symbol.trim().toUpperCase();
  if (!canon) return null;
  const limit = Math.min(Math.max(opts.limit ?? 5, 1), 20);
  const since = new Date(
    Date.now() - PENDING_OUTCOME_MAX_AGE_HOURS * 60 * 60 * 1000,
  ).toISOString();

  try {
    const response = await fetch(
      `${cfg.url}/rest/v1/signals?symbol=eq.${encodeURIComponent(canon)}` +
        `&outcome_chart_url=is.null&shadow=is.false` +
        `&status=in.(${PENDING_OUTCOME_STATUSES.join(",")})` +
        `&closed_at=gte.${encodeURIComponent(since)}` +
        `&select=id,symbol,timeframe,direction,entry,stop_loss,take_profit,` +
        `take_profit_2,take_profit_3,indicators,created_at,status,closed_at` +
        `&order=closed_at.desc&limit=${limit}`,
      { headers: headers(cfg.serviceKey), ...READ_CACHE },
    );
    if (!response.ok) return null;
    const rows = (await response.json()) as PendingOutcomeChart[];
    return Array.isArray(rows) ? rows : [];
  } catch {
    return null;
  }
}
```

Note: if some rows lack `closed_at`, also allow `created_at=gte` OR filter in JS — prefer DB filter on `closed_at` as written; TickPush only needs recent terminals.

- [ ] **Step 3: Commit**

```bash
git add web/src/lib/supabase/admin.ts
git commit -m "feat(mt5): list pending outcome charts for TickPush"
```

---

### Task 4: Pending route `?kind=outcome`

**Files:**
- Modify: `web/src/app/api/mt5/charts/pending/route.ts`

- [ ] **Step 1: Branch on kind**

```ts
import { listPendingOutcomeCharts, listPendingSetupCharts } from "@/lib/supabase/admin";

// inside GET, after auth + symbol parse:
const kind = (url.searchParams.get("kind") ?? "setup").trim().toLowerCase();

if (kind === "outcome") {
  const rows = await listPendingOutcomeCharts(symbol, {
    limit: Number.isFinite(limitRaw) ? limitRaw : 5,
  });
  if (rows === null) {
    return NextResponse.json({ error: "Storage unavailable" }, { status: 503 });
  }
  const pending = rows.map((r) => {
    const periodMinutes = PERIOD_MINUTES[r.timeframe] ?? null;
    const annotations = buildChartAnnotations(r.indicators, { periodMinutes });
    return {
      id: r.id,
      kind: "outcome" as const,
      symbol: r.symbol,
      timeframe: r.timeframe,
      direction: r.direction,
      entry: r.entry,
      stop_loss: r.stop_loss,
      take_profit: r.take_profit,
      take_profit_2: r.take_profit_2,
      take_profit_3: r.take_profit_3,
      period_minutes: periodMinutes,
      status: r.status,
      ...annotations,
      created_at: r.created_at,
    };
  });
  return NextResponse.json({ ok: true, pending });
}

// existing setup path unchanged; optionally add kind: "setup" on each item
```

- [ ] **Step 2: Smoke-check types / lint**

Run: `cd web && npx tsc --noEmit -p tsconfig.json` (or project’s usual check)
Expected: no errors in touched files.

- [ ] **Step 3: Commit**

```bash
git add web/src/app/api/mt5/charts/pending/route.ts
git commit -m "feat(api): pending charts kind=outcome for MT5 screenshots"
```

---

### Task 5: Chart upload sends outcome Telegram photo

**Files:**
- Modify: `web/src/app/api/mt5/chart/route.ts`

- [ ] **Step 1: After successful `setSignalChartUrl`, branch by kind**

```ts
import { formatOutcomeAlert, formatSignalAlert, sendTelegramPhoto } from "@/lib/outcome-alert";
import type { SignalRow } from "@/lib/outcome-rules";

// replace the setup-only telegram block with:

let telegram = false;
if (!patched.previousUrl) {
  const botToken = process.env.TELEGRAM_BOT_TOKEN?.trim() ?? "";
  const chatId =
    (process.env.TELEGRAM_CHANNEL_ID || process.env.TELEGRAM_CHAT_ID)?.trim() ?? "";
  if (botToken && chatId) {
    try {
      const row = await getSignalAlertRow(parsed.signalId);
      if (row) {
        if (parsed.kind === "setup") {
          const tp1 = row.take_profit_1 ?? row.take_profit;
          const tp2 = row.take_profit_2 ?? tp1;
          const tp3 = row.take_profit_3 ?? tp2;
          await sendTelegramPhoto(
            url,
            formatSignalAlert({
              symbol: row.symbol,
              timeframe: row.timeframe,
              direction: row.direction,
              entry: row.entry,
              stopLoss: row.stop_loss,
              takeProfit: tp1,
              takeProfit2: tp2,
              takeProfit3: tp3,
              confidence: row.confidence,
              rationale: row.rationale,
            }),
            botToken,
            chatId,
          );
          telegram = true;
        } else if (parsed.kind === "outcome") {
          const status = (row.status ?? "").trim() || "tp3_hit";
          const signalRow: SignalRow = {
            id: row.id,
            symbol: row.symbol,
            direction: row.direction === "short" ? "short" : "long",
            entry: row.entry,
            stop_loss: row.stop_loss,
            take_profit: row.take_profit,
            take_profit_1: row.take_profit_1,
            take_profit_2: row.take_profit_2,
            take_profit_3: row.take_profit_3,
            status,
          };
          await sendTelegramPhoto(
            url,
            formatOutcomeAlert(signalRow, status),
            botToken,
            chatId,
          );
          telegram = true;
        }
      }
    } catch (err) {
      console.error("[mt5/chart] telegram photo failed", err);
    }
  }
}
```

- [ ] **Step 2: Commit**

```bash
git add web/src/app/api/mt5/chart/route.ts web/src/lib/supabase/admin.ts
git commit -m "feat(api): Telegram photo on first MT5 outcome chart upload"
```

---

### Task 6: Python caption parity + skip XAU matplotlib

**Files:**
- Modify: `signals/clients/telegram.py`
- Modify: `tests/core/test_telegram.py`
- Modify: `signals/outcomes/tracker.py`
- Modify: `tests/core/test_outcome.py` (or add focused test)

- [ ] **Step 1: Update Python formatter tests to compact shape**

Align `test_format_outcome_alert_*` and main `format_alert` body expectations with Task 1 (keep confluence/lane **prefix** lines if present; compact the trade body). Example outcome:

```python
assert "TP1 HIT" in text
assert "BTCUSD" in text or "BTCUSDT" in text
assert "Next: TP2" in text
assert "━━━━━━━━" not in text
```

- [ ] **Step 2: Implement compact Python formatters**

Mirror TS strings in `format_outcome_alert`. For `format_alert`, keep `_confluence_badge` / lane prefix, then compact body matching TS (no confidence bar / heavy dividers).

- [ ] **Step 3: Skip MT5-live outcome chart render**

In `signals/outcomes/tracker.py`:

```python
_MT5_LIVE_TFS = frozenset({
    "bbma", "bbma_m15", "bbma_h4", "smc", "msnr", "sr_limit", "ict_fvg",
})

def _uses_mt5_outcome_chart(row: dict) -> bool:
    if str(row.get("symbol", "")).upper() == "XAUUSD":
        return True
    tf = str(row.get("timeframe", "")).lower()
    if tf in _MT5_LIVE_TFS:
        return True
    indicators = row.get("indicators") or {}
    if isinstance(indicators, dict) and indicators.get("source") == "mt5_ea":
        return True
    return False

def _attach_and_store_chart(...):
    if _uses_mt5_outcome_chart(row):
        return None
    # existing attach_outcome_chart path
```

Also skip inside `backfill_missing_outcome_charts` loop when `_uses_mt5_outcome_chart(row)`.

- [ ] **Step 4: Test skip**

```python
def test_attach_skips_xau_for_mt5_screenshot(monkeypatch):
    called = []
    monkeypatch.setattr(outcome_tracker, "attach_outcome_chart",
                        lambda *a, **k: called.append(1) or "http://x")
    url = outcome_tracker._attach_and_store_chart(
        {"id": "1", "symbol": "XAUUSD", "timeframe": "smc"},
        "tp3_hit", [], _Cfg(),
    )
    assert url is None
    assert called == []
```

(Adapt `_Cfg` / import names to match existing test helpers.)

- [ ] **Step 5: Run Python tests**

Run: `pytest tests/core/test_telegram.py tests/core/test_outcome.py -q`
Expected: PASS

- [ ] **Step 6: Commit**

```bash
git add signals/clients/telegram.py signals/outcomes/tracker.py tests/core/test_telegram.py tests/core/test_outcome.py
git commit -m "feat(telegram): compact captions; skip XAU matplotlib outcome charts"
```

---

### Task 7: TickPush polls and uploads outcome screenshots

**Files:**
- Modify: `mt5/KiarosTickPush.mq5`
- Modify: `web/public/tools/KiarosTickPush.mq5` (copy same changes)

- [ ] **Step 1: Add outcome-only input; keep setup poll off for gold**

```mq5
input bool   UploadPendingCharts = false; // legacy setup poll (gold EAs self-upload)
input bool   UploadOutcomeCharts = true;  // TP3/SL ChartScreenShot → Telegram
```

- [ ] **Step 2: Pass kind into upload body**

Change `ProcessOnePending` upload JSON to read kind from the pending block (default setup):

```mq5
string kind = ExtractJsonString(block, "kind");
if(StringLen(kind) < 3) kind = "setup";
// ...
string body = "{\"signal_id\":\"" + id +
              "\",\"kind\":\"" + kind +
              "\",\"tight_frame\":false,\"image_base64\":\"" + b64 + "\"}";
```

- [ ] **Step 3: Poll outcome endpoint**

```mq5
void MaybeUploadPendingCharts()
  {
   if(!UploadPendingCharts && !UploadOutcomeCharts) return;
   // ... throttle same as today ...

   if(UploadOutcomeCharts)
     {
      string url = ChartPendingUrl + "?symbol=" + AppSymbol + "&kind=outcome&limit=3";
      string resp = "";
      int status = HttpGet(url, resp);
      if(status == 200)
        {
         // same id-block loop calling ProcessOnePending(block)
        }
      else if(status == -1)
         Print("KiarosTickPush: outcome pending WebRequest err ", GetLastError());
     }

   if(UploadPendingCharts)
     {
      // existing setup poll URL without kind= (or kind=setup)
     }
  }
```

Bump `#property version` (e.g. `1.31`).

- [ ] **Step 4: Sync public tools copy**

Copy the modified file to `web/public/tools/KiarosTickPush.mq5`.

- [ ] **Step 5: Commit**

```bash
git add mt5/KiarosTickPush.mq5 web/public/tools/KiarosTickPush.mq5
git commit -m "feat(mt5): TickPush uploads outcome ChartScreenShot for TP3/SL"
```

---

### Task 8: Deploy checklist (manual)

- [ ] **Step 1: Deploy web** to Vercel (`kairos-fx-ai`) so pending + chart routes are live.

- [ ] **Step 2: Compile + attach** updated `KiarosTickPush.mq5` on yourmom with `UploadOutcomeCharts=true`, `WebhookSecret` set.

- [ ] **Step 3: Verify**
  - Open a closed XAU row with `outcome_chart_url` null (or wait for next TP3/SL).
  - Experts log shows outcome poll / upload.
  - Telegram receives **MT5** screenshot (candles look like terminal, not matplotlib).
  - Caption matches compact format.
  - TP1 still texts immediately without photo.

---

## Spec coverage check

| Spec requirement | Task |
|------------------|------|
| Compact setup + outcome captions (TS) | 1 |
| Compact captions (Python parity) | 6 |
| Skip terminal text on MT5 tick path | 2 |
| `?kind=outcome` pending API | 3, 4 |
| Chart route Telegram on outcome upload | 5 |
| Skip Python XAU matplotlib | 6 |
| TickPush outcome ChartScreenShot | 7 |
| Setup timing unchanged | (no change to signal→chart path) |
| Deploy yourmom | 8 |
