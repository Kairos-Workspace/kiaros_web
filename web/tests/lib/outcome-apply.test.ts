import { describe, expect, it, vi } from "vitest";

import { applyTickEvents } from "@/lib/outcome-apply";
import type { OutcomeEvent, SignalRow } from "@/lib/outcome-rules";

function row(overrides: Partial<SignalRow> = {}): SignalRow {
  return {
    id: "sig-1",
    symbol: "XAUUSD",
    direction: "long",
    entry: 100.0,
    stop_loss: 95.0,
    take_profit_1: 105.0,
    take_profit_2: 110.0,
    take_profit_3: 115.0,
    status: "open",
    ...overrides,
  };
}

function deps(claimResults: boolean[]) {
  let i = 0;
  const claims: Array<{ status: string; expectedStatus: string }> = [];
  const alerts: string[] = [];
  return {
    updateSignalOutcomeClaim: vi.fn(async (_id, status, _at, opts) => {
      claims.push({ status, expectedStatus: opts.expectedStatus });
      return claimResults[i++];
    }),
    sendTelegramMessage: vi.fn(async (text: string) => {
      alerts.push(text);
    }),
    telegramBotToken: "bot-token",
    telegramChannelId: "chat-id",
    claims,
    alerts,
  };
}

describe("applyTickEvents", () => {
  it("texts immediately on terminal sl_hit", async () => {
    const d = deps([true]);
    const { latest } = await applyTickEvents(row(), [["sl_hit", "2026-08-04T12:00:00Z"]], d);
    expect(latest).toBe("sl_hit");
    expect(d.alerts).toHaveLength(1);
    expect(d.alerts[0]).toContain("STOP LOSS");
  });

  it("texts immediately on tp3_hit", async () => {
    const d = deps([true]);
    const { latest } = await applyTickEvents(row(), [["tp3_hit", "2026-08-04T12:00:00Z"]], d);
    expect(latest).toBe("tp3_hit");
    expect(d.alerts).toHaveLength(1);
    expect(d.alerts[0]).toContain("TP3 HIT");
  });

  it("still texts immediate tp1_hit", async () => {
    const d = deps([true]);
    await applyTickEvents(row(), [["tp1_hit", "2026-08-04T12:00:00Z"]], d);
    expect(d.alerts).toHaveLength(1);
    expect(d.alerts[0]).toContain("TP1 HIT");
  });

  it("stops applying further events and skips the alert once a claim fails", async () => {
    const d = deps([true, false]);
    const events: OutcomeEvent[] = [
      ["tp1_hit", "2026-08-04T12:00:00Z"],
      ["tp2_hit", "2026-08-04T12:05:00Z"],
    ];

    const { row: finalRow, latest } = await applyTickEvents(row(), events, d);

    expect(latest).toBe("tp1_hit");
    expect(finalRow.status).toBe("tp1_hit");
    expect(d.claims).toEqual([
      { status: "tp1_hit", expectedStatus: "open" },
      { status: "tp2_hit", expectedStatus: "tp1_hit" },
    ]);
    expect(d.alerts).toHaveLength(1); // tp2_hit never alerted -- lost the race
  });

  it("reclassifies a stop after TP1 as a win and texts breakeven", async () => {
    const d = deps([true, true]);
    const events: OutcomeEvent[] = [
      ["tp1_hit", "2026-08-04T12:00:00Z"],
      ["sl_hit", "2026-08-04T12:05:00Z"],
    ];

    const { row: finalRow, latest } = await applyTickEvents(row(), events, d);

    // sl_hit after TP1 is banked freezes as tp1_hit (a win), not a loss.
    expect(latest).toBe("tp1_hit");
    expect(finalRow.status).toBe("tp1_hit");
    expect(d.claims[1].status).toBe("tp1_hit");
    expect(d.alerts).toHaveLength(2);
    expect(d.alerts[0]).toContain("TP1 HIT");
    expect(d.alerts[1]).toContain("BREAKEVEN");
    expect(d.alerts[1]).not.toContain("STOP LOSS");
    expect(d.alerts[1]).not.toContain("TP1 HIT");
  });

  it("texts breakeven when a later tick stops out after TP1 was already banked", async () => {
    const d = deps([true]);
    const banked = row({ status: "tp1_hit", tp1_hit_at: "2026-08-04T12:00:00Z" });
    const { latest } = await applyTickEvents(
      banked,
      [["sl_hit", "2026-08-04T12:05:00Z"]],
      d,
    );
    expect(latest).toBe("tp1_hit");
    expect(d.alerts).toHaveLength(1);
    expect(d.alerts[0]).toContain("BREAKEVEN");
  });

  it("returns latest=null and makes no claim when there are no events", async () => {
    const d = deps([]);
    const { latest } = await applyTickEvents(row(), [], d);
    expect(latest).toBeNull();
    expect(d.claims).toEqual([]);
    expect(d.alerts).toEqual([]);
  });
});
