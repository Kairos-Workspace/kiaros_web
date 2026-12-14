"use client";

import { useSyncExternalStore } from "react";
import { useTranslation } from "@/components/i18n/LanguageProvider";
import { formatRelativeTime } from "@/lib/format";
import { relativeTime } from "@/lib/relative-time";

type RelativeTimeProps = {
  iso: string;
  /** Coarser buckets (just now / Nh / Nd) used by track-record. */
  coarse?: boolean;
  className?: string;
};

/** Deterministic SSR/first-paint label (no locale / timezone drift). */
function stableDate(iso: string): string {
  const value = Date.parse(iso);
  if (Number.isNaN(value)) return "—";
  return new Date(value).toISOString().slice(0, 10);
}

const noopSubscribe = () => () => {};

/** False during SSR and hydration, true on every client render after. */
function useHydrated(): boolean {
  return useSyncExternalStore(noopSubscribe, () => true, () => false);
}

export function RelativeTime({ iso, coarse = false, className }: RelativeTimeProps) {
  const { locale } = useTranslation();
  const hydrated = useHydrated();

  const label = !hydrated
    ? stableDate(iso)
    : coarse
      ? relativeTime(iso, locale)
      : formatRelativeTime(iso, new Date(), locale);

  return <span className={className}>{label}</span>;
}
