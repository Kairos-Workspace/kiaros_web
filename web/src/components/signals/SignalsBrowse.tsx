import { T } from "@/components/i18n/T";
import { SignalsGrid } from "@/components/dashboard/SignalsGrid";
import { Pagination } from "@/components/shared/Pagination";
import { SignalsBrowseFilter } from "@/components/signals/SignalsBrowseFilter";
import { SignalsSessionRail } from "@/components/signals/SignalsSessionRail";
import { getSignalsPaginated } from "@/lib/signals";
import {
  comingSoonFilterOption,
  type SignalsBrowseTab,
} from "@/lib/signals-browse-tabs";

const ALL_PAGE_SIZE = 20;

export type { SignalsBrowseTab };
export { parseSignalsBrowseTab } from "@/lib/signals-browse-tabs";

function ComingSoonStrategy({
  label,
  hint,
}: {
  label: string;
  hint: string;
}) {
  return (
    <section className="space-y-5">
      <div>
        <h2 className="text-xl font-extrabold tracking-tight text-ink"><T>{label}</T></h2>
        <p className="mt-1 text-sm text-slate"><T>{hint}</T></p>
      </div>
      <div className="rounded-2xl border border-dashed border-line bg-card/60 p-12 text-center backdrop-blur-md">
        <div className="mx-auto flex h-12 w-12 items-center justify-center rounded-full bg-card text-ink mb-3">
          <span className="h-4 w-4 rounded-full border-2 border-line-highlight border-t-transparent animate-spin" />
        </div>
        <p className="text-sm font-bold text-ink">
          <T values={{ strategy: label }}>{"Strategy {strategy} Coming Soon"}</T></p>
        <p className="mx-auto mt-1.5 max-w-sm text-xs text-slate">
          <T>{"Signals will appear here when this quantitative model is deployed."}</T></p>
      </div>
    </section>
  );
}

export async function SignalsBrowse({
  tab,
  page = 1,
  accessToken,
  basePath,
  hideFilter = false,
}: {
  tab: SignalsBrowseTab;
  page?: number;
  accessToken?: string;
  basePath: string;
  hideFilter?: boolean;
}) {
  const comingSoon = comingSoonFilterOption(tab);

  const allPage = comingSoon
    ? null
    : await getSignalsPaginated(page, accessToken, undefined, ALL_PAGE_SIZE);

  return (
    <div className="w-full space-y-8">
      {hideFilter ? (
        <SignalsSessionRail tab={tab} basePath={basePath} />
      ) : (
        <SignalsBrowseFilter tab={tab} basePath={basePath} showLabel={false} compact />
      )}

      {comingSoon ? (
        <ComingSoonStrategy label={comingSoon.label} hint={comingSoon.hint} />
      ) : allPage ? (
        <section className="space-y-5">
          {allPage.signals.length > 0 ? (
            <>
              <SignalsGrid signals={allPage.signals} />
              <Pagination
                page={allPage.page}
                totalPages={allPage.totalPages}
                total={allPage.total}
                pageSize={allPage.pageSize}
                basePath={basePath}
              />
            </>
          ) : (
            <div className="rounded-xl border border-dashed border-line bg-card px-6 py-14 text-center">
              <p className="text-sm font-semibold text-ink"><T>{"No signals available yet"}</T></p>
              <p className="mx-auto mt-1.5 max-w-sm text-sm text-slate">
                <T>{"New trade setups will appear here as sessions activate."}</T></p>
            </div>
          )}
        </section>
      ) : null}
    </div>
  );
}
