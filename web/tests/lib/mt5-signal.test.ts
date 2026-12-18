import { describe, expect, it } from "vitest";

import { parseMt5ChartBody, parseMt5SignalBody } from "@/lib/mt5-signal";
import { formatSignalAlert } from "@/lib/outcome-alert";

const valid = {
  symbol: "XAUUSD",
  timeframe: "bbma",
  direction: "long" as const,
  entry: 2650,
  stop_loss: 2640,
  take_profit: 2665,
  take_profit_2: 2680,
  take_profit_3: 2695,
  confidence: 80,
  rationale: "Taught BBMA reentry",
  indicators: { strategy: "bbma_reentry", trigger: "csm", htf_bias: "up" },
};

describe("parseMt5SignalBody", () => {
  it("accepts a valid XAUUSD long", () => {
    const out = parseMt5SignalBody(valid);
    expect("error" in out).toBe(false);
    if ("error" in out) return;
    expect(out.symbol).toBe("XAUUSD");
    expect(out.indicators.source).toBe("mt5_ea");
    expect(out.indicators.doctrine).toBe("taught_mtf");
  });

  it("rejects non-gold symbols", () => {
    const out = parseMt5SignalBody({ ...valid, symbol: "BTCUSD" });
    expect(out).toEqual(expect.objectContaining({ error: expect.any(String) }));
  });

  it("rejects inverted long levels", () => {
    const out = parseMt5SignalBody({
      ...valid,
      stop_loss: 2660,
    });
    expect("error" in out).toBe(true);
  });

  it("rejects unknown strategy", () => {
    const out = parseMt5SignalBody({
      ...valid,
      indicators: { strategy: "ema_cross" },
    });
    expect("error" in out).toBe(true);
  });

  it("accepts a taught SMC sweep+CHoCH from the EA", () => {
    const base = { ...valid };
    delete (base as Record<string, unknown>).rationale;
    const out = parseMt5SignalBody({
      ...base,
      timeframe: "smc",
      indicators: {
        strategy: "ict_smc",
        structure: "bullish_choch",
        sweep_level: 2642,
        choch_level: 2655,
      },
    });
    expect("error" in out).toBe(false);
    if ("error" in out) return;
    expect(out.timeframe).toBe("smc");
    expect(out.indicators.strategy).toBe("ict_smc");
    expect(out.indicators.source).toBe("mt5_ea");
    expect(out.rationale).toBe("Algorithmic Intelligence confirmed setup");
    expect(out.rationale).not.toContain("SMC");
  });

  it("rejects SMC strategy on the BBMA lane and BBMA strategy on SMC", () => {
    expect("error" in parseMt5SignalBody({
      ...valid,
      timeframe: "bbma",
      indicators: { strategy: "ict_smc" },
    })).toBe(true);
    expect("error" in parseMt5SignalBody({
      ...valid,
      timeframe: "smc",
      indicators: { strategy: "bbma_reentry" },
    })).toBe(true);
  });

  it("accepts BBMA strategy on the M15 lane", () => {
    const out = parseMt5SignalBody({
      ...valid,
      timeframe: "bbma_m15",
      indicators: { strategy: "bbma_reentry", trigger: "csm", htf_bias: "up" },
    });
    expect("error" in out).toBe(false);
    if ("error" in out) return;
    expect(out.timeframe).toBe("bbma_m15");
    expect(out.indicators.strategy).toBe("bbma_reentry");
  });

  it("accepts BBMA strategy on the H4 lane", () => {
    const out = parseMt5SignalBody({
      ...valid,
      timeframe: "bbma_h4",
      indicators: { strategy: "bbma_reentry", trigger: "csm", htf_bias: "up" },
    });
    expect("error" in out).toBe(false);
    if ("error" in out) return;
    expect(out.timeframe).toBe("bbma_h4");
  });

  it("accepts MSNR strategy on the msnr lane only", () => {
    const msnr = {
      ...valid,
      timeframe: "msnr",
      indicators: { strategy: "msnr", entry_mode: "rejection" },
    };
    const out = parseMt5SignalBody(msnr);
    expect("error" in out).toBe(false);
    if ("error" in out) return;
    expect(out.timeframe).toBe("msnr");
    expect(out.indicators.strategy).toBe("msnr");
    expect("error" in parseMt5SignalBody({ ...msnr, timeframe: "smc" })).toBe(true);
  });

  it("accepts S/R limit strategy on the sr_limit lane only", () => {
    const sr = {
      ...valid,
      timeframe: "sr_limit",
      indicators: { strategy: "sr_limit", entry_style: "limit" },
    };
    const out = parseMt5SignalBody(sr);
    expect("error" in out).toBe(false);
    if ("error" in out) return;
    expect(out.timeframe).toBe("sr_limit");
    expect("error" in parseMt5SignalBody({ ...sr, timeframe: "msnr" })).toBe(true);
  });

  it("accepts ICT FVG strategy on the ict_fvg lane only", () => {
    const ict = {
      ...valid,
      timeframe: "ict_fvg",
      indicators: { strategy: "ict_fvg", structure: "bullish_choch_fvg" },
    };
    const out = parseMt5SignalBody(ict);
    expect("error" in out).toBe(false);
    if ("error" in out) return;
    expect(out.timeframe).toBe("ict_fvg");
    expect("error" in parseMt5SignalBody({ ...ict, timeframe: "smc" })).toBe(true);
  });
});

describe("parseMt5ChartBody", () => {
  // Minimal valid 1x1 PNG
  const png = Buffer.from(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==",
    "base64",
  );
  const signalId = "a1b2c3d4-e5f6-7890-abcd-ef1234567890";

  it("accepts a setup PNG upload", () => {
    const out = parseMt5ChartBody({
      signal_id: signalId,
      kind: "setup",
      image_base64: png.toString("base64"),
    });
    expect("error" in out).toBe(false);
    if ("error" in out) return;
    expect(out.signalId).toBe(signalId);
    expect(out.kind).toBe("setup");
    expect(out.png.equals(png)).toBe(true);
    expect(out.tightFrame).toBe(false);
  });

  it("accepts data-URL and outcome kind", () => {
    const out = parseMt5ChartBody({
      signal_id: signalId,
      kind: "outcome",
      image_base64: `data:image/png;base64,${png.toString("base64")}`,
    });
    expect("error" in out).toBe(false);
    if ("error" in out) return;
    expect(out.kind).toBe("outcome");
    expect(out.tightFrame).toBe(false);
  });

  it("parses tight_frame flag", () => {
    const out = parseMt5ChartBody({
      signal_id: signalId,
      kind: "setup",
      tight_frame: true,
      image_base64: png.toString("base64"),
    });
    expect("error" in out).toBe(false);
    if ("error" in out) return;
    expect(out.tightFrame).toBe(true);
  });

  it("rejects non-uuid signal_id", () => {
    const out = parseMt5ChartBody({
      signal_id: "not-a-uuid",
      image_base64: png.toString("base64"),
    });
    expect(out).toEqual(expect.objectContaining({ error: expect.any(String) }));
  });

  it("rejects non-PNG bytes", () => {
    const out = parseMt5ChartBody({
      signal_id: signalId,
      image_base64: Buffer.from("not-a-png").toString("base64"),
    });
    expect(out).toEqual(expect.objectContaining({ error: expect.any(String) }));
  });
});

describe("formatSignalAlert", () => {
  it("includes setup levels and breakeven instruction", () => {
    const text = formatSignalAlert({
      symbol: "XAUUSD",
      timeframe: "1h",
      direction: "long",
      entry: 2650,
      stopLoss: 2640,
      takeProfit: 2665,
      takeProfit2: 2680,
      takeProfit3: 2695,
      confidence: 80,
      rationale: "Taught BBMA",
    });
    expect(text).toContain("LONG · XAUUSD · H1");
    expect(text).toContain("Entry");
    expect(text).toContain("TP1");
    expect(text).toContain("after TP1 move SL → entry");
    expect(text).toContain("Algorithmic Intelligence");
    expect(text).not.toContain("Taught BBMA");
    expect(text).not.toContain("BBMA");
    expect(text).not.toContain("LONG SIGNAL");
    expect(text).not.toContain("████");
  });
});
