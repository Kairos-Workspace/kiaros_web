import { render, screen } from "@testing-library/react";
import { describe, expect, it } from "vitest";

import { SlidingPillNav } from "@/components/shared/SlidingPillNav";
import { SignalsBrowseFilter } from "@/components/signals/SignalsBrowseFilter";
import { SIGNAL_FILTER_OPTIONS } from "@/lib/signals-browse-tabs";

describe("public strategy navigation", () => {
  it("only exposes All on the session rail (no strategy brands)", () => {
    render(
      <SlidingPillNav
        ariaLabel="Sessions"
        activeId="all"
        options={SIGNAL_FILTER_OPTIONS}
        hrefFor={(id) => (id === "all" ? "/signals" : `/signals?tab=${id}`)}
      />,
    );

    expect(screen.getByRole("link", { name: "All" }).getAttribute("href")).toBe("/signals");
    expect(screen.queryByRole("link", { name: "ICT" })).toBeNull();
    expect(screen.queryByRole("link", { name: "BBMA" })).toBeNull();
    expect(screen.queryByRole("link", { name: "SMC" })).toBeNull();
  });

  it("session filter only offers All publicly", () => {
    render(<SignalsBrowseFilter tab="all" basePath="/signals" showLabel={false} />);
    expect(screen.getByRole("button", { name: "Sessions" })).toBeDefined();
    expect(SIGNAL_FILTER_OPTIONS.map((o) => o.id)).toEqual(["all"]);
  });
});
