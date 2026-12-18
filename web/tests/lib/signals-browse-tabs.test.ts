import { describe, expect, it } from "vitest";

import {
  comingSoonFilterOption,
  isComingSoonTab,
  parseSignalsBrowseTab,
  SIGNAL_FILTER_OPTIONS,
  ADMIN_SIGNAL_FILTER_OPTIONS,
} from "@/lib/signals-browse-tabs";

describe("parseSignalsBrowseTab", () => {
  it("maps legacy strategy tabs to all (public browse hides lanes)", () => {
    expect(parseSignalsBrowseTab("smc")).toBe("all");
    expect(parseSignalsBrowseTab("bbma")).toBe("all");
    expect(parseSignalsBrowseTab("msnr")).toBe("all");
    expect(parseSignalsBrowseTab("ict")).toBe("all");
    expect(parseSignalsBrowseTab("sr")).toBe("all");
    expect(parseSignalsBrowseTab("ai")).toBe("all");
  });

  it("keeps coming-soon strategy ids so the page can open them", () => {
    expect(parseSignalsBrowseTab("crt")).toBe("crt");
  });

  it("falls back to all for unknown ids", () => {
    expect(parseSignalsBrowseTab("unknown")).toBe("all");
    expect(parseSignalsBrowseTab(undefined)).toBe("all");
  });
});

describe("coming soon strategies", () => {
  it("identifies CRT as coming soon even when not listed in the public rail", () => {
    expect(isComingSoonTab("crt")).toBe(true);
    expect(isComingSoonTab("smc")).toBe(false);
    // CRT is not on the public filter rail (strategy brands hidden).
    expect(comingSoonFilterOption("crt")).toBeUndefined();
  });
});

describe("SIGNAL_FILTER_OPTIONS", () => {
  it("only exposes All publicly — no strategy lane brands", () => {
    expect(SIGNAL_FILTER_OPTIONS.map((o) => o.id)).toEqual(["all"]);
    expect(SIGNAL_FILTER_OPTIONS[0]?.hint).toBe("Algorithmic Intelligence");
    for (const brand of ["BBMA", "SMC", "MSNR", "ICT", "S/R"]) {
      expect(SIGNAL_FILTER_OPTIONS.some((o) => o.label === brand || o.code === brand)).toBe(false);
    }
  });
});

describe("ADMIN_SIGNAL_FILTER_OPTIONS", () => {
  it("keeps internal lane filters with opaque labels", () => {
    const smc = ADMIN_SIGNAL_FILTER_OPTIONS.find((o) => o.id === "smc");
    expect(smc).toBeDefined();
    expect(smc?.label).toBe("Lane B");
  });
});
