export const COMING_SOON_TABS = ["crt"] as const;

export type ComingSoonTab = (typeof COMING_SOON_TABS)[number];

export type SignalsBrowseTab = "all" | "bbma" | "smc" | "msnr" | "sr" | "ict" | ComingSoonTab;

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
  // Legacy "ai" query param → All (AI scanner removed).
  if (tab === "ai") return "all";
  if (tab === "bbma") return "bbma";
  if (tab === "smc") return "smc";
  if (tab === "msnr") return "msnr";
  if (tab === "ict") return "ict";
  // "supply-demand" was the coming-soon placeholder this tab replaced.
  if (tab === "sr" || tab === "supply-demand") return "sr";
  if (isComingSoonTab(tab)) return tab;
  return "all";
}

export const SIGNAL_FILTER_OPTIONS: SignalFilterOption[] = [
  { id: "all", label: "All", hint: "All sessions", code: "ALL" },
  { id: "bbma", label: "BBMA", hint: "XAU Live EA", code: "BBMA" },
  { id: "ict", label: "ICT", hint: "XAU Live EA", code: "ICT" },
  { id: "smc", label: "SMC", hint: "XAU Live EA", code: "SMC" },
  { id: "sr", label: "S/R", hint: "XAU Live EA", code: "S/R" },
  { id: "crt", label: "CRT", hint: "Coming Soon", code: "CRT", comingSoon: true },
  { id: "msnr", label: "MSNR", hint: "XAU Live EA", code: "MSNR" },
];

export const ADMIN_SIGNAL_FILTER_OPTIONS: SignalFilterOption[] = [
  { id: "all", label: "All", hint: "Every stored signal", code: "ALL" },
  { id: "swing", label: "Swing (1h)", hint: "XAU H1 EA", code: "1H" },
  { id: "bbma", label: "BBMA", hint: "XAU live EA", code: "BBMA" },
  { id: "smc", label: "SMC", hint: "XAU live EA", code: "SMC" },
  { id: "msnr", label: "MSNR", hint: "XAU live EA", code: "MSNR" },
  { id: "sr", label: "S/R Limit", hint: "XAU live EA", code: "S/R" },
  { id: "ict", label: "ICT FVG", hint: "XAU live EA", code: "ICT" },
];
