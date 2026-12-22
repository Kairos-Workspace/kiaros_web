import { NextResponse } from "next/server";

import { applyVpsOutcome } from "@/lib/mt5-vps-outcome";
import {
  getSignalOutcomeRow,
  invalidateOpenSignalsCache,
  updateSignalOutcomeClaim,
} from "@/lib/supabase/admin";
import { authorizedBySecret } from "@/lib/webhook-guard";

export const dynamic = "force-dynamic";

type Body = {
  id?: string;
  bid?: number;
  ask?: number;
  time?: number;
};

export async function POST(request: Request) {
  if (!authorizedBySecret(request, "MT5_WEBHOOK_SECRET")) {
    return NextResponse.json({ error: "Unauthorized" }, { status: 401 });
  }

  let id: string;
  let bid: number;
  let ask: number;
  let time: number;
  try {
    const body = (await request.json()) as Body;
    id = String(body.id ?? "").trim();
    bid = Number(body.bid);
    ask = Number(body.ask);
    time = Number(body.time);
    if (
      !id ||
      !Number.isFinite(bid) ||
      !Number.isFinite(ask) ||
      !Number.isFinite(time)
    ) {
      throw new Error("invalid body");
    }
    if (ask < bid) {
      const swap = bid;
      bid = ask;
      ask = swap;
    }
  } catch {
    return NextResponse.json({ error: "Bad request" }, { status: 400 });
  }

  const row = await getSignalOutcomeRow(id);
  if (!row) {
    return NextResponse.json({ error: "Signal not found" }, { status: 404 });
  }

  const result = await applyVpsOutcome(
    row,
    { bid, ask, time },
    {
      updateSignalOutcomeClaim,
      sendTelegramMessage: async () => {},
    },
  );

  if (result.claimed) {
    invalidateOpenSignalsCache(row.symbol);
  }

  return NextResponse.json({
    ok: true,
    claimed: result.claimed,
    alerts: result.alerts,
    status: result.row.status ?? row.status ?? "open",
    closed: Boolean(result.row.closed_at),
  });
}
