import { describe, expect, it, vi } from "vitest";

import { applyVpsOutcome } from "@/lib/mt5-vps-outcome";
import type { SignalRow } from "@/lib/outcome-rules";

function row(overrides: Partial<SignalRow> = {}): SignalRow {
  return {
    id: "sig-1",
    symbol: "XAUUSD",
    timeframe: "bbma_m15",
    direction: "short",
    entry: 100,
    stop_loss: 105,
    take_profit: 95,
    take_profit_1: 95,
    take_profit_2: 90,
    take_profit_3: 85,
    status: "open",
    ...overrides,
  };
}

describe("applyVpsOutcome", () => {
  it("claims a short SL and returns sl_hit without sending Telegram", async () => {
    const sendTelegramMessage = vi.fn();
    const updateSignalOutcomeClaim = vi.fn(async () => true);
    const result = await applyVpsOutcome(
      row(),
      { bid: 105.1, ask: 105.2, time: 1_766_400_000 },
      { updateSignalOutcomeClaim, sendTelegramMessage },
    );
    expect(result.claimed).toBe(true);
    expect(result.alerts).toEqual(["sl_hit"]);
    expect(sendTelegramMessage).not.toHaveBeenCalled();
  });

  it("returns be_hit when a banked TP1 trade stops at entry", async () => {
    const result = await applyVpsOutcome(
      row({ status: "tp1_hit", tp1_hit_at: "2026-12-22T15:30:00Z" }),
      { bid: 100.0, ask: 100.1, time: 1_766_400_100 },
      {
        updateSignalOutcomeClaim: vi.fn(async () => true),
        sendTelegramMessage: vi.fn(),
      },
    );
    expect(result.claimed).toBe(true);
    expect(result.alerts).toEqual(["be_hit"]);
    expect(result.row.status).toBe("tp1_hit");
  });

  it("does not reclaim a trade that is already closed", async () => {
    const updateSignalOutcomeClaim = vi.fn(async () => true);
    const result = await applyVpsOutcome(
      row({
        status: "tp1_hit",
        tp1_hit_at: "2026-12-22T15:30:00Z",
        closed_at: "2026-12-22T15:40:00Z",
      }),
      { bid: 100.0, ask: 100.1, time: 1_766_400_200 },
      { updateSignalOutcomeClaim, sendTelegramMessage: vi.fn() },
    );
    expect(result.claimed).toBe(false);
    expect(result.alerts).toEqual([]);
    expect(updateSignalOutcomeClaim).not.toHaveBeenCalled();
  });

  it("returns claimed=false when the quote has not hit a level", async () => {
    const updateSignalOutcomeClaim = vi.fn(async () => true);
    const result = await applyVpsOutcome(
      row(),
      { bid: 99.5, ask: 99.6, time: 1_766_400_000 },
      { updateSignalOutcomeClaim, sendTelegramMessage: vi.fn() },
    );
    expect(result.claimed).toBe(false);
    expect(result.alerts).toEqual([]);
    expect(updateSignalOutcomeClaim).not.toHaveBeenCalled();
  });
});
