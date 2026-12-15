import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

import { GET as triggerXauScalper } from "@/app/api/cron/trigger-xau-scalper/route";
import { GET as xauWatchdog } from "@/app/api/cron/xau-watchdog/route";

const routes = [
  ["trigger-xau-scalper", triggerXauScalper],
  ["xau-watchdog", xauWatchdog],
] as const;

describe("paused XAU scalper cron routes", () => {
  const fetchMock = vi.fn();

  beforeEach(() => {
    vi.stubEnv("ENGINE_CRON_SECRET", "test-secret");
    vi.stubGlobal("fetch", fetchMock);
  });

  afterEach(() => {
    vi.unstubAllEnvs();
    vi.unstubAllGlobals();
    fetchMock.mockReset();
  });

  it.each(routes)("%s answers 'paused' without dispatching or alerting", async (_name, handler) => {
    const res = await handler(new Request("https://example.test/api/cron/x?secret=test-secret"));
    expect(res.status).toBe(200);
    expect(await res.json()).toMatchObject({ ok: true, action: "paused" });
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it.each(routes)("%s still rejects callers without the secret", async (_name, handler) => {
    const res = await handler(new Request("https://example.test/api/cron/x"));
    expect(res.status).toBe(401);
  });
});
