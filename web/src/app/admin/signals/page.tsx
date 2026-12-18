import { getTranslations } from "@/lib/i18n/server";

import { T } from "@/components/i18n/T";
import type { Metadata } from "next";

import { DeleteSignalButton } from "@/components/admin/DeleteSignalButton";
import { ExportSignalsMenu } from "@/components/admin/ExportSignalsMenu";
import { SignalCard } from "@/components/dashboard/SignalsGrid";
import { Pagination } from "@/components/shared/Pagination";
import {
  SignalsBrowseFilter,
} from "@/components/signals/SignalsBrowseFilter";
import { requireAdminPage } from "@/lib/admin-guard";
import {
  getSignalsPaginated,
  getStats,
} from "@/lib/signals";
import { ADMIN_SIGNAL_FILTER_OPTIONS } from "@/lib/signals-browse-tabs";
import { serviceRoleToken } from "@/lib/supabase/admin";

export async function generateMetadata(): Promise<Metadata> {
  const { t } = await getTranslations();
  return {
    title: t("Admin · Signals"),
  };
}

export const revalidate = 30;

type SignalsTab =
  | "all"
  | "swing"
  | "bbma"
  | "smc"
  | "msnr"
  | "sr"
  | "ict";

function parseTab(tab: string | undefined): SignalsTab {
  if (tab === "swing") return "swing";
  if (tab === "bbma") return "bbma";
  if (tab === "smc") return "smc";
  if (tab === "msnr") return "msnr";
  if (tab === "sr") return "sr";
  if (tab === "ict") return "ict";
  return "all";
}

export default async function AdminSignals({
  searchParams,
}: {
  searchParams: Promise<{ tab?: string; page?: string }>;
}) {
  await requireAdminPage();
  const { tab, page: pageParam } = await searchParams;

  const currentTab = parseTab(tab);
  const isBbmaTab = currentTab === "bbma";
  const timeframe =
    currentTab === "swing"
      ? "1h"
      : currentTab === "bbma"
        ? "bbma"
        : currentTab === "smc" || currentTab === "msnr"
          ? currentTab
          : currentTab === "sr"
            ? "sr_limit"
            : currentTab === "ict"
              ? "ict_fvg"
              : undefined;
  const page = Math.max(1, parseInt(pageParam ?? "1", 10) || 1);

  const token = serviceRoleToken();
  const [pageData, stats] = await Promise.all([
    getSignalsPaginated(
      page,
      token,
      isBbmaTab ? undefined : timeframe,
      undefined,
      isBbmaTab ? "bbma" : "default",
    ),
    getStats(
      token,
      isBbmaTab ? "bbma" : timeframe,
      isBbmaTab ? "bbma" : "default",
    ),
  ]);
  const { signals, total, totalPages, pageSize } = pageData;
  const exportableCount = stats.tpHits + stats.partialWins + stats.slHits;

  const extraParams: Record<string, string> =
    currentTab !== "all" ? { tab: currentTab } : {};

  const exportTab =
    currentTab === "swing" ||
    currentTab === "smc"
      ? currentTab
      : "all";

  const title = "Signals";
  const subtitle =
    "Manage and view all stored signals. Export includes TP/SL hits only.";

  return (
    <div className="flex w-full flex-col gap-6">
      <div className="flex flex-wrap items-start justify-between gap-4">
        <div>
          <h1 className="text-2xl font-black tracking-tight text-zinc-950"><T>{title}</T> ({total})</h1>
          <p className="mt-1 text-xs text-zinc-500"><T>{subtitle}</T></p>
        </div>
        <ExportSignalsMenu tab={exportTab} disabled={exportableCount === 0} />
      </div>

      <div>
        <SignalsBrowseFilter
          tab={currentTab}
          basePath="/admin/signals"
          options={ADMIN_SIGNAL_FILTER_OPTIONS}
          label="Filter"
        />
      </div>

      {signals.length > 0 ? (
        <>
          <div className="grid grid-cols-1 gap-5 md:grid-cols-2 lg:grid-cols-3">
            {signals.map((s) => (
              <SignalCard
                key={s.id}
                signal={s}
                adminSlot={
                  <DeleteSignalButton
                    id={s.id}
                    triggerClassName="text-[10px] font-bold uppercase tracking-wider text-short hover:underline bg-short/10 px-2 py-1 rounded z-10 relative"
                  />
                }
              />
            ))}
          </div>
          <Pagination
            page={page}
            totalPages={totalPages}
            total={total}
            pageSize={pageSize}
            basePath="/admin/signals"
            extraParams={extraParams}
          />
        </>
      ) : (
        <p className="mt-8 text-sm text-slate">
          <T>{"No signals found for this category."}</T>
        </p>
      )}
    </div>
  );
}
