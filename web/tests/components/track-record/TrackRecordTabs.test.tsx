import { render, screen } from "@testing-library/react";
import { describe, expect, it } from "vitest";

import { TrackRecordTabs } from "@/components/track-record/TrackRecordTabs";
import type { DailyPnL } from "@/lib/signals";
import type { BreakdownRow } from "@/lib/track-record";

const bySymbol: BreakdownRow[] = [{ name: "XAUUSD", winRate: 66, netR: 5, count: 8 }];
const today = new Date();
const todayStr = [
  today.getFullYear(),
  String(today.getMonth() + 1).padStart(2, "0"),
  String(today.getDate()).padStart(2, "0"),
].join("-");
const dailyPnL: DailyPnL[] = [{ date: todayStr, wins: 2, losses: 1, net: 1 }];

function setup() {
  return render(
    <TrackRecordTabs
      bySymbol={bySymbol}
      dailyPnL={dailyPnL}
    />,
  );
}

describe("TrackRecordTabs", () => {
  it("renders the performance calendar directly without tabs or recent trades", () => {
    setup();
    expect(screen.queryByText("Overview")).toBeNull();
    expect(screen.queryByText("Trades")).toBeNull();
    expect(screen.queryByText("Recent Trades")).toBeNull();
    expect(screen.getByText("2 TP")).toBeDefined();
    expect(screen.getByText("1 SL")).toBeDefined();
  });
});
