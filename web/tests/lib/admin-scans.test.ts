import { describe, expect, it } from "vitest";

import {
  countOutcomesByStatus,
  parseEngineOutcomes,
} from "@/lib/admin-scans";

describe("parseEngineOutcomes", () => {
  it("maps valid outcome rows", () => {
    const outcomes = parseEngineOutcomes([
      {
        symbol: "BTCUSDT",
        timeframe: "5m",
        status: "NO SIGNAL",
        extra: "no FVG",
      },
      { symbol: "ETHUSDT", status: "SKIPPED", extra: "dedup" },
    ]);
    expect(outcomes).toEqual([
      {
        symbol: "BTCUSDT",
        timeframe: "5m",
        status: "NO SIGNAL",
        extra: "no FVG",
      },
      {
        symbol: "ETHUSDT",
        timeframe: null,
        status: "SKIPPED",
        extra: "dedup",
      },
    ]);
  });

  it("ignores malformed entries", () => {
    expect(parseEngineOutcomes(null)).toEqual([]);
    expect(parseEngineOutcomes([{ status: "ERROR" }])).toEqual([]);
  });
});

describe("countOutcomesByStatus", () => {
  it("counts statuses", () => {
    expect(
      countOutcomesByStatus([
        { symbol: "A", timeframe: "5m", status: "SKIPPED", extra: "" },
        { symbol: "B", timeframe: "5m", status: "NO SIGNAL", extra: "" },
        { symbol: "C", timeframe: "15m", status: "SKIPPED", extra: "" },
      ]),
    ).toEqual({ SKIPPED: 2, "NO SIGNAL": 1 });
  });
});

