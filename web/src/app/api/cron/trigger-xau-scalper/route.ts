import { NextResponse } from "next/server";

import { authorizedBySecret } from "@/lib/webhook-guard";

export const dynamic = "force-dynamic";

/**
 * The XAU 1m scalper is paused (xau-scalper.yml is disabled). cron-job.org may
 * still call this hourly, so answer 200 without dispatching anything.
 */
export async function GET(request: Request) {
  if (!authorizedBySecret(request, "ENGINE_CRON_SECRET", { allowQuerySecret: true })) {
    return NextResponse.json({ error: "Unauthorized" }, { status: 401 });
  }
  return NextResponse.json({ ok: true, action: "paused", job: "xau-scalper" });
}

export async function POST(request: Request) {
  return GET(request);
}
