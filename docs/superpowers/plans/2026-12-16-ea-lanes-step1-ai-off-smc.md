# EA lanes step 1: AI lane off + SMC live: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Stop the engine from creating AI signals while it keeps settling
open signals, hide the AI tab, and put the existing KiarosSMC EA live on
yourmom.

**Architecture:** The engine already has a scanner kill switch:
`MARKET_SCANNER_ENABLED=false` skips symbol scans but still runs expiry,
outcome tracking, chart backfill and retention. We set it in `engine.yml`
instead of moving the `swing` session out of `TRADING_SESSIONS`, which about
15 test files depend on. This differs from the spec, and the spec is updated
in Task 4. The session healthcheck learns the same switch so it stops
alerting on a deliberately silent 1h session. On the site, the AI tab is
hidden by defaulting `HIDE_AI_SCANNER` to true. SMC already has its lane
(`smc`), tab and API support, so it only needs deploying on the VPS.

**Tech Stack:** Python 3.12 + pytest, Next.js + Vitest, GitHub Actions, MT5
(MQL5) on Windows over SSH.

Spec: `docs/superpowers/specs/2026-12-16-ea-strategy-lanes-design.md`

---

### Task 1: Healthcheck respects the scanner switch

**Files:**
- Modify: `scripts/session_healthcheck.py`
- Test: `tests/core/test_session_healthcheck_script.py` (create)

- [ ] **Step 1: Write the failing test**

```python
"""scripts.session_healthcheck stays quiet when the scanner is switched off."""
from types import SimpleNamespace

import scripts.session_healthcheck as hc


def test_skips_check_when_market_scanner_disabled(monkeypatch):
    monkeypatch.setattr(hc, "load_config", lambda: SimpleNamespace(
        market_scanner_enabled=False, supabase_url="u", supabase_service_key="k",
        telegram_bot_token="t", telegram_alerts_chat_id="c",
    ))
    called = []
    monkeypatch.setattr(hc, "check_session_health", lambda *a, **k: called.append(1) or [])
    monkeypatch.setattr(hc, "send_message", lambda *a, **k: called.append(2))
    assert hc.main() == 0
    assert called == []
```

- [ ] **Step 2: Run it and check that it fails**

Run: `.venv/bin/python -m pytest tests/core/test_session_healthcheck_script.py -v`
Expected: FAIL. The current code calls `check_session_health` (or errors on the namespace).

- [ ] **Step 3: Implement**

In `main()` of `scripts/session_healthcheck.py`, directly after `cfg = load_config()`:

```python
    if not getattr(cfg, "market_scanner_enabled", True):
        # The AI scan sessions are switched off on purpose (EA-only signals),
        # so a silent session is expected, not a crash.
        print("Market scanner disabled - session healthcheck skipped.")
        return 0
```

- [ ] **Step 4: Run it and check that it passes**

Run: `.venv/bin/python -m pytest tests/core/test_session_healthcheck_script.py -v` → PASS

### Task 2: Switch the AI scanner off in the workflows

**Files:**
- Modify: `.github/workflows/engine.yml` (env of the `python -m signals.run` step)
- Modify: `.github/workflows/session-healthcheck.yml` (env of the healthcheck step)

- [ ] **Step 1:** Add this to both env blocks:

```yaml
          # EA-only signals (2026-12-16): no AI scans; the engine still settles
          # open signals. See docs/superpowers/specs/2026-12-16-ea-strategy-lanes-design.md
          MARKET_SCANNER_ENABLED: "false"
```

- [ ] **Step 2:** Check that `signals/config.py` no longer needs SEA-LION keys
  when the scanner is off: `if market_scanner_enabled and not keys:` already
  guards this, so no change is needed.

### Task 3: Hide the AI tab

**Files:**
- Modify: `web/src/lib/signals-browse-tabs.ts:33-35`
- Test: `web/tests/lib/signals-browse-tabs.test.ts`

- [ ] **Step 1: Failing test.** Add:

```ts
import { parseSignalsBrowseTab, SIGNAL_FILTER_OPTIONS } from "@/lib/signals-browse-tabs";

describe("AI tab is retired (EA-only signals)", () => {
  it("is not offered and ?tab=ai falls back to all", () => {
    expect(SIGNAL_FILTER_OPTIONS.some((o) => o.id === "ai")).toBe(false);
    expect(parseSignalsBrowseTab("ai")).toBe("all");
  });
});
```

- [ ] **Step 2:** Run `cd web && npx vitest run tests/lib/signals-browse-tabs.test.ts` → FAIL.

- [ ] **Step 3: Implement.** Replace the `HIDE_AI_SCANNER` definition with:

```ts
// The AI scan lane is off (EA-only signals since 2026-12-16). Set
// NEXT_PUBLIC_HIDE_AI_SCANNER=false to bring the tab back for old signals.
export const HIDE_AI_SCANNER =
  (process.env.NEXT_PUBLIC_HIDE_AI_SCANNER ?? process.env.HIDE_AI_SCANNER ?? "true") !==
  "false";
```

- [ ] **Step 4:** Run the file again → PASS. Then run the full suite, `npx vitest run`, plus eslint and `tsc --noEmit`.

### Task 4: Spec note, full checks, PR

- [ ] Update the "AI lane off" section of the spec. It should say we use
  `MARKET_SCANNER_ENABLED=false` in `engine.yml` and `session-healthcheck.yml`,
  and that `swing` stays in `TRADING_SESSIONS`.
- [ ] Run `.venv/bin/python -m pytest -q tests` (all pass).
- [ ] Commit the spec, this plan, the code and the tests. Push the branch
  `feat/ea-only-ai-off-smc`, open a PR, wait for CI, merge (user approval),
  and wait for the Vercel deploy.

### Task 5: Deploy KiarosSMC on yourmom (after the merge)

**Files (VPS):** `C:\ProgramData\Kiaros\smcdeploy.ps1`, which is uploaded together with `mt5/KiarosSMC.mq5`.

- [ ] **Step 1: Inspect chart01.chr.** Read its `<expert>`/`<inputs>` layout and
  any `<indicator>` blocks (BBMA plots), with `WebhookSecret` redacted, so the
  clone drops the BBMA plots and the BBMA-only inputs.
- [ ] **Step 2: Script.** The script does the following, in order:
  1. Back up `Experts\Kiaros` and the KiarosBBMA profile to
     `C:\ProgramData\Kiaros\smc-backup-<stamp>`.
  2. Copy `KiarosSMC.mq5` to `Experts\Kiaros` and compile it with
     MetaEditor64. Stop if it doesn't report 0 errors.
  3. Close MT5.1 gracefully with `close-mt51.ps1`. Stop if it times out.
  4. Write `chart05.chr`, cloned from chart01: `id=26121605`, H1
     (`period_type=1`, `period_size=1`), the expert renamed to KiarosSMC with
     path `Experts\Kiaros\KiarosSMC.ex5`, the inputs block set to
     `AppSymbol=XAUUSD` plus chart01's `WebhookSecret`, and the BBMA
     `<indicator>` blocks removed.
  5. Start MT5.1 as bunkh, wait 45 seconds, and print the journal and EA log
     lines since the start.
- [ ] **Step 3: Verify.** Check for:
  - `expert KiarosSMC (XAUUSDm,H1) loaded successfully`
  - `KiarosSMC: ... history pins` with no push
  - BBMA ×3 and TickPush still loaded
  - ticks still fresh in `mt5_last_ticks`
