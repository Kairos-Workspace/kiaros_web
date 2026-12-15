import { NextResponse } from "next/server";

import { authorizedBySecret } from "@/lib/webhook-guard";

export const dynamic = "force-dynamic";

/**
 * The XAU 1m scalper is paused, so its heartbeat is always stale. Answer 200
 * without restarting it or sending a "heartbeat stale" Telegram alert.
 */
export async function GET(request: Request) {
  if (!authorizedBySecret(request, "ENGINE_CRON_SECRET", { allowQuerySecret: true })) {
    return NextResponse.json({ error: "Unauthorized" }, { status: 401 });
  }
  return NextResponse.json({ ok: true, action: "paused", job: "xau-watchdog" });
}

export async function POST(request: Request) {
  return GET(request);
}
