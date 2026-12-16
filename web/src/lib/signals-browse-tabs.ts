export const COMING_SOON_TABS = ["crt"] as const;

export type ComingSoonTab = (typeof COMING_SOON_TABS)[number];

export type SignalsBrowseTab = "all" | "ai" | "bbma" | "smc" | "msnr" | "sr" | "ict" | ComingSoonTab;

/** Sub-filter within the AI Signal tab — one strategy or every strategy. */
export type AiSignalStrategy = "all" | "swing";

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

// The AI scan lane is off (EA-only signals since 2026-12-16). Set
// NEXT_PUBLIC_HIDE_AI_SCANNER=false to bring the tab back for old signals.
export const HIDE_AI_SCANNER =
  (process.env.NEXT_PUBLIC_HIDE_AI_SCANNER ?? process.env.HIDE_AI_SCANNER ?? "true") !==
  "false";

export function parseSignalsBrowseTab(tab: string | undefined): SignalsBrowseTab {
  if (tab === "ai") return HIDE_AI_SCANNER ? "all" : "ai";
  if (tab === "bbma") return "bbma";
  if (tab === "smc") return "smc";
  if (tab === "msnr") return "msnr";
  if (tab === "ict") return "ict";
  // "supply-demand" was the coming-soon placeholder this tab replaced.
  if (tab === "sr" || tab === "supply-demand") return "sr";
  if (isComingSoonTab(tab)) return tab;
  return "all";
}

export function parseAiSignalStrategy(
  strategy: string | undefined,
): AiSignalStrategy {
  if (strategy === "swing") return "swing";
  return "all";
}

const BASE_SIGNAL_FILTER_OPTIONS: SignalFilterOption[] = [
  { id: "all", label: "All", hint: "All sessions", code: "ALL" },
  { id: "ai", label: "AI Signal", hint: "AI Confirmed", code: "AI" },
  { id: "bbma", label: "BBMA", hint: "XAU Live EA", code: "BBMA" },
  { id: "ict", label: "ICT", hint: "XAU Live EA", code: "ICT" },
  { id: "smc", label: "SMC", hint: "XAU Live EA", code: "SMC" },
  { id: "sr", label: "S/R", hint: "XAU Live EA", code: "S/R" },
  { id: "crt", label: "CRT", hint: "Coming Soon", code: "CRT", comingSoon: true },
  { id: "msnr", label: "MSNR", hint: "XAU Live EA", code: "MSNR" },
];

export const SIGNAL_FILTER_OPTIONS: SignalFilterOption[] = HIDE_AI_SCANNER
  ? BASE_SIGNAL_FILTER_OPTIONS.filter((o) => o.id !== "ai")
  : BASE_SIGNAL_FILTER_OPTIONS;

/** Sub-strategy pills shown inside the AI Signal tab. */
export const AI_SIGNAL_STRATEGY_OPTIONS: SignalFilterOption[] = [
  { id: "all", label: "All", hint: "All AI Strategies", code: "ALL" },
  { id: "swing", label: "Swing", hint: "1h AI Confirmed", code: "1H" },
];

export const ADMIN_SIGNAL_FILTER_OPTIONS: SignalFilterOption[] = [
  { id: "all", label: "All", hint: "Every stored signal", code: "ALL" },
  { id: "llm", label: "LLM", hint: "AI Confirmed", code: "LLM" },
  { id: "swing", label: "Swing (1h)", hint: "AI-confirmed", code: "1H" },
  { id: "bbma", label: "BBMA", hint: "XAU live EA", code: "BBMA" },
  { id: "smc", label: "SMC", hint: "XAU live EA", code: "SMC" },
  { id: "msnr", label: "MSNR", hint: "XAU live EA", code: "MSNR" },
  { id: "sr", label: "S/R Limit", hint: "XAU live EA", code: "S/R" },
  { id: "ict", label: "ICT FVG", hint: "XAU live EA", code: "ICT" },
];
