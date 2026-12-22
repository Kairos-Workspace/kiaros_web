import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

import {
  formatOutcomeAlert,
  sendTelegramMessage,
  sendTelegramPhoto,
  telegramOutcomeForRow,
} from "@/lib/outcome-alert";
import type { SignalRow } from "@/lib/outcome-rules";

function row(overrides: Partial<SignalRow> = {}): SignalRow {
  return {
    id: "sig-1",
    symbol: "BTCUSDT",
    direction: "long",
    entry: 100.0,
    stop_loss: 95.0,
    take_profit: 110.0,
    status: "open",
    ...overrides,
  };
}

describe("formatOutcomeAlert", () => {
  it("formats a long TP hit with a positive move", () => {
    const text = formatOutcomeAlert(row(), "tp_hit");
    expect(text).toContain("TAKE PROFIT");
    expect(text).toContain("<b>BTCUSDT</b>");
    expect(text).toContain("LONG");
    expect(text).toContain("+10.00");
    expect(text).toContain("Entry <code>100</code> → <code>110</code>");
    expect(text).not.toContain("━━━━━━━━");
  });

  it("formats a long TP1 hit compactly", () => {
    const text = formatOutcomeAlert(row({ take_profit_1: 110 }), "tp1_hit");
    expect(text).toContain("TP1 HIT");
    expect(text).toContain("BTCUSDT");
    expect(text).toContain("LONG");
    expect(text).toContain("Next: TP2");
    expect(text).not.toContain("━━━━━━━━");
  });

  it("includes a public clock lane (not strategy brand) so TP/SL is attributable", () => {
    const text = formatOutcomeAlert(
      row({ timeframe: "msnr", take_profit_1: 110 }),
      "tp1_hit",
    );
    expect(text).toContain("<code>H1</code>");
    expect(text).not.toContain("msnr");
    expect(text).toMatch(/TP1 HIT[\s\S]*BTCUSDT[\s\S]*H1[\s\S]*LONG/);
  });

  it("formats TP3 without next-hint", () => {
    const text = formatOutcomeAlert(
      row({ take_profit_3: 120, take_profit: 120 }),
      "tp3_hit",
    );
    expect(text).toContain("TP3 HIT");
    expect(text).not.toContain("Next:");
  });

  it("formats a short SL hit with a negative move", () => {
    const r = row({ direction: "short", stop_loss: 105.0, take_profit: 90.0 });
    const text = formatOutcomeAlert(r, "sl_hit");
    expect(text).toContain("STOP LOSS");
    expect(text).toContain("<b>BTCUSDT</b>");
    expect(text).not.toContain("━━━━━━━━");
  });

  it("formats a breakeven close at entry with a flat move", () => {
    const text = formatOutcomeAlert(
      row({ timeframe: "bbma_m15", status: "tp1_hit", closed_at: "2026-08-04T12:05:00Z" }),
      "be_hit",
    );
    expect(text).toContain("BREAKEVEN");
    expect(text).toContain("<code>M15</code>");
    expect(text).toContain("Entry <code>100</code> → <code>100</code>");
    expect(text).toContain("+0.00");
    expect(text).not.toContain("STOP LOSS");
    expect(text).not.toContain("TP1 HIT");
    expect(text).not.toContain("Next:");
  });
});

describe("telegramOutcomeForRow", () => {
  it("maps a closed TP1/TP2 row to breakeven for the chart follow-up", () => {
    expect(
      telegramOutcomeForRow({
        status: "tp1_hit",
        closed_at: "2026-08-04T12:05:00Z",
      }),
    ).toBe("be_hit");
    expect(
      telegramOutcomeForRow({
        status: "tp2_hit",
        closed_at: "2026-08-04T12:05:00Z",
      }),
    ).toBe("be_hit");
  });

  it("keeps terminal SL/TP3 statuses unchanged", () => {
    expect(telegramOutcomeForRow({ status: "sl_hit", closed_at: "t" })).toBe("sl_hit");
    expect(telegramOutcomeForRow({ status: "tp3_hit", closed_at: "t" })).toBe("tp3_hit");
    expect(telegramOutcomeForRow({ status: "tp1_hit", closed_at: null })).toBe("tp1_hit");
  });
});

describe("signal Telegram sends go to the signals topic", () => {
  const fetchMock = vi.fn(async () => new Response("{}", { status: 200 }));

  beforeEach(() => {
    vi.stubGlobal("fetch", fetchMock);
  });

  afterEach(() => {
    vi.unstubAllEnvs();
    vi.unstubAllGlobals();
    fetchMock.mockClear();
  });

  const sentBody = () =>
    JSON.parse((fetchMock.mock.calls[0] as unknown as [string, RequestInit])[1].body as string);

  it("defaults to topic 3 like the engine", async () => {
    vi.stubEnv("TELEGRAM_TOPIC_ID", "");
    await sendTelegramMessage("hi", "tok", "-100");
    expect(sentBody()).toMatchObject({ chat_id: "-100", message_thread_id: 3 });
  });

  it("uses TELEGRAM_TOPIC_ID for photos when set", async () => {
    vi.stubEnv("TELEGRAM_TOPIC_ID", "7");
    await sendTelegramPhoto("https://x/p.png", "cap", "tok", "-100");
    expect(sentBody()).toMatchObject({ photo: "https://x/p.png", message_thread_id: 7 });
  });
});
