import { NextResponse } from "next/server";

import { getOpenSignalsForSymbol } from "@/lib/supabase/admin";
import { authorizedBySecret } from "@/lib/webhook-guard";

export const dynamic = "force-dynamic";

export async function GET(request: Request) {
  if (!authorizedBySecret(request, "MT5_WEBHOOK_SECRET")) {
    return NextResponse.json({ error: "Unauthorized" }, { status: 401 });
  }

  const symbol = (new URL(request.url).searchParams.get("symbol") ?? "")
    .trim()
    .toUpperCase();
  if (!symbol) {
    return NextResponse.json({ error: "symbol required" }, { status: 400 });
  }

  const rows = await getOpenSignalsForSymbol(symbol, { bypassCache: true });
  if (rows === null) {
    return NextResponse.json({ error: "Storage unavailable" }, { status: 503 });
  }

  return NextResponse.json({
    ok: true,
    signals: rows.map((row) => ({
      id: row.id,
      symbol: row.symbol,
      timeframe: row.timeframe ?? "",
      direction: row.direction,
      entry: row.entry,
      stop_loss: row.stop_loss,
      take_profit: row.take_profit ?? row.take_profit_1 ?? null,
      take_profit_1: row.take_profit_1 ?? row.take_profit ?? null,
      take_profit_2: row.take_profit_2 ?? null,
      take_profit_3: row.take_profit_3 ?? null,
      status: row.status ?? "open",
      tp1_hit_at: row.tp1_hit_at ?? null,
      tp2_hit_at: row.tp2_hit_at ?? null,
      tp3_hit_at: row.tp3_hit_at ?? null,
    })),
  });
}
