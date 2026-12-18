export const COMING_SOON_TABS = ["crt"] as const;

export type ComingSoonTab = (typeof COMING_SOON_TABS)[number];

/** Public browse only exposes All — strategy lanes stay internal (admin). */
export type SignalsBrowseTab = "all" | ComingSoonTab;

export type SignalFilterOption = {
  id: string;
  label: string;
  hint: string;
  /** Compact lane code for the session rail (e.g. 5M). */
  code?: string;
  /** Placeholder strategy — selectable, but the page shows a coming-soon message. */
  comingSoon?: boolean;
  /** Shown but not selectable. */
  disabled?: boolean;
};

export function isComingSoonTab(tab: string | undefined): tab is ComingSoonTab {
  return COMING_SOON_TABS.includes(tab as ComingSoonTab);
}

export function comingSoonFilterOption(
  tab: string | undefined,
): SignalFilterOption | undefined {
  if (!isComingSoonTab(tab)) return undefined;
  return SIGNAL_FILTER_OPTIONS.find((o) => o.id === tab);
}

export function parseSignalsBrowseTab(tab: string | undefined): SignalsBrowseTab {
  // Legacy strategy / AI tabs → All (do not expose methodology lanes publicly).
  if (isComingSoonTab(tab)) return tab;
  return "all";
}

export const SIGNAL_FILTER_OPTIONS: SignalFilterOption[] = [
  { id: "all", label: "All", hint: "Algorithmic Intelligence", code: "ALL" },
];

/** Admin-only filters — real lane ids for ops; not shown on the public site. */
export const ADMIN_SIGNAL_FILTER_OPTIONS: SignalFilterOption[] = [
  { id: "all", label: "All", hint: "Every stored signal", code: "ALL" },
  { id: "swing", label: "Swing (1h)", hint: "Internal H1 lane", code: "1H" },
  { id: "bbma", label: "Lane A", hint: "Internal", code: "A" },
  { id: "smc", label: "Lane B", hint: "Internal", code: "B" },
  { id: "msnr", label: "Lane C", hint: "Internal", code: "C" },
  { id: "sr", label: "Lane D", hint: "Internal", code: "D" },
  { id: "ict", label: "Lane E", hint: "Internal", code: "E" },
];
