import { describe, expect, it } from "vitest";

import {
  comingSoonFilterOption,
  isComingSoonTab,
  parseAiSignalStrategy,
  parseSignalsBrowseTab,
  SIGNAL_FILTER_OPTIONS,
  ADMIN_SIGNAL_FILTER_OPTIONS,
} from "@/lib/signals-browse-tabs";

describe("parseSignalsBrowseTab", () => {
  it("accepts the live SMC lane", () => {
    expect(parseSignalsBrowseTab("smc")).toBe("smc");
  });

  describe("parseAiSignalStrategy", () => {
    it("falls back to all for removed scalping strategies", () => {
      expect(parseAiSignalStrategy("scalping")).toBe("all");
      expect(parseAiSignalStrategy("super-scalping")).toBe("all");
    });
  });

  it("keeps coming-soon strategy ids so the page can open them", () => {
    expect(parseSignalsBrowseTab("ict")).toBe("ict");
    expect(parseSignalsBrowseTab("sr")).toBe("sr");
    expect(parseSignalsBrowseTab("supply-demand")).toBe("sr");
    expect(parseSignalsBrowseTab("crt")).toBe("crt");
    expect(parseSignalsBrowseTab("msnr")).toBe("msnr");
  });

  it("falls back to all for unknown ids", () => {
    expect(parseSignalsBrowseTab("unknown")).toBe("all");
    expect(parseSignalsBrowseTab(undefined)).toBe("all");
  });
});

describe("coming soon strategies", () => {
  it("marks CRT as coming soon but selectable", () => {
    for (const id of ["crt"] as const) {
      const opt = SIGNAL_FILTER_OPTIONS.find((o) => o.id === id);
      expect(opt).toBeDefined();
      expect(opt?.comingSoon).toBe(true);
      expect(opt?.disabled).toBeFalsy();
    }
  });

  it("identifies coming-soon tabs and looks up their labels", () => {
    expect(isComingSoonTab("ict")).toBe(false);
    expect(isComingSoonTab("crt")).toBe(true);
    expect(isComingSoonTab("smc")).toBe(false);
    expect(isComingSoonTab("msnr")).toBe(false);
    expect(comingSoonFilterOption("crt")?.label).toBe("CRT");
    expect(comingSoonFilterOption("ai")).toBeUndefined();
  });
});

describe("SIGNAL_FILTER_OPTIONS", () => {
  it("lists S/R as a live EA strategy in place of Supply & Demand", () => {
    const sr = SIGNAL_FILTER_OPTIONS.find((o) => o.id === "sr");
    expect(sr?.label).toBe("S/R");
    expect(sr?.comingSoon).toBeFalsy();
    expect(SIGNAL_FILTER_OPTIONS.some((o) => o.id === "supply-demand")).toBe(false);
  });

  it("lists ICT as a live EA strategy", () => {
    const ict = SIGNAL_FILTER_OPTIONS.find((o) => o.id === "ict");
    expect(ict?.comingSoon).toBeFalsy();
    expect(ict?.hint).toBe("XAU Live EA");
  });

  it("lists MSNR as a live EA strategy", () => {
    const msnr = SIGNAL_FILTER_OPTIONS.find((o) => o.id === "msnr");
    expect(msnr).toBeDefined();
    expect(msnr?.comingSoon).toBeFalsy();
    expect(msnr?.hint).toBe("XAU Live EA");
  });

  it("lists SMC as a selectable strategy", () => {
    const smc = SIGNAL_FILTER_OPTIONS.find((o) => o.id === "smc");
    expect(smc).toBeDefined();
    expect(smc?.disabled).toBeFalsy();
    expect(smc?.comingSoon).toBeFalsy();
  });

  it("does not expose scalping strategy filters", () => {
    expect(SIGNAL_FILTER_OPTIONS.map((option) => option.id)).not.toContain("scalping");
    expect(SIGNAL_FILTER_OPTIONS.map((option) => option.id)).not.toContain("super-scalping");
  });
});

describe("ADMIN_SIGNAL_FILTER_OPTIONS", () => {
  it("includes an SMC admin filter", () => {
    const smc = ADMIN_SIGNAL_FILTER_OPTIONS.find((o) => o.id === "smc");
    expect(smc).toBeDefined();
    expect(smc?.disabled).toBeFalsy();
  });

  it("does not expose scalping admin filters", () => {
    expect(ADMIN_SIGNAL_FILTER_OPTIONS.map((option) => option.id)).not.toContain("scalping");
    expect(ADMIN_SIGNAL_FILTER_OPTIONS.map((option) => option.id)).not.toContain("super-scalping");
  });
});

describe("AI tab is retired (EA-only signals)", () => {
  it("is not offered and ?tab=ai falls back to all", () => {
    expect(SIGNAL_FILTER_OPTIONS.some((o) => o.id === "ai")).toBe(false);
    expect(parseSignalsBrowseTab("ai")).toBe("all");
  });
});
