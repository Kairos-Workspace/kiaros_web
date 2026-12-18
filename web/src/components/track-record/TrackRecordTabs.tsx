"use client";

import { DailyPnLCalendar } from "@/components/shared/DailyPnLCalendar";
import type { DailyPnL } from "@/lib/signals";
import type { BreakdownRow, Summary } from "@/lib/track-record";

export type TrackRecordTabsProps = {
  summary?: Summary;
  bySymbol?: BreakdownRow[];
  dailyPnL: DailyPnL[];
};

export function TrackRecordTabs({
  dailyPnL = [],
  summary,
  bySymbol,
}: TrackRecordTabsProps) {
  return (
    <div className="w-full">
      <DailyPnLCalendar
        data={dailyPnL}
        summary={summary}
        bySymbol={bySymbol}
        description={null}
      />
    </div>
  );
}
