import { describe, expect, it } from "vitest";

import {
  PUBLIC_SIGNAL_RATIONALE,
  sanitizePublicRationale,
} from "@/lib/public-signal-brand";

describe("sanitizePublicRationale", () => {
  it("replaces strategy-heavy copy with the public default", () => {
    expect(sanitizePublicRationale("Taught BBMA reentry (MT5 EA, live, no AI gate)")).toBe(
      PUBLIC_SIGNAL_RATIONALE,
    );
    expect(sanitizePublicRationale("ICT sweep + CHoCH + FVG")).toBe(PUBLIC_SIGNAL_RATIONALE);
  });

  it("keeps benign rationale text", () => {
    expect(sanitizePublicRationale("Momentum aligned with session open")).toBe(
      "Momentum aligned with session open",
    );
  });
});
