"use client";

import { useTranslation } from "@/components/i18n/LanguageProvider";

import { T } from "@/components/i18n/T";

import { formatDateTime } from "@/lib/format";
import type { CronWorkflowStatus, WorkflowRunSummary } from "@/lib/github-engine";

type Props = {
  statuses: CronWorkflowStatus[];
  alertsConfigured: boolean;
};

function runTone(run: WorkflowRunSummary): string {
  if (run.status === "in_progress" || run.status === "queued") {
    return "text-amber-700 bg-amber-50 border-amber-200";
  }
  switch (run.conclusion) {
    case "success":
      return "text-emerald-700 bg-emerald-50 border-emerald-200";
    case "failure":
    case "timed_out":
    case "startup_failure":
      return "text-rose-700 bg-rose-50 border-rose-200";
    case "cancelled":
      return "text-zinc-600 bg-zinc-100 border-zinc-200";
    default:
      return "text-zinc-800 bg-zinc-100 border-zinc-200";
  }
}

function runLabel(run: WorkflowRunSummary): string {
  if (run.status === "in_progress") return "RUNNING";
  if (run.status === "queued") return "QUEUED";
  return (run.conclusion ?? run.status ?? "UNKNOWN").toUpperCase();
}

export function AdminCronSections({
  statuses,
  alertsConfigured,
}: Props) {
  const { t, locale } = useTranslation();

  const healthyPipelines = statuses.filter(
    (s) => s.runs[0]?.conclusion === "success",
  ).length;

  return (
    <div className="flex w-full flex-col gap-6">
      <div className="flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between border-b border-zinc-200 pb-4">
        <div className="inline-flex items-center gap-2.5 rounded-xl bg-zinc-100 px-4 py-2 text-xs font-bold border border-zinc-200/80 shadow-inner text-zinc-950">
          <svg
            className="h-4 w-4"
            viewBox="0 0 24 24"
            fill="none"
            stroke="currentColor"
            strokeWidth="2"
            strokeLinecap="round"
            strokeLinejoin="round"
          >
            <polyline points="22 12 18 12 15 21 9 3 6 12 2 12" />
          </svg>
          <span><T>{"Workflow Pipelines"}</T></span>
          <span className="rounded-full px-2 py-0.5 font-mono text-[10px] font-bold bg-zinc-950 text-white">
            {statuses.length}
          </span>
        </div>

        <div className="flex items-center gap-2">
          <span className="rounded-full border border-zinc-200 bg-white px-3 py-1 font-mono text-[10px] font-bold text-zinc-600">
            {healthyPipelines}/{statuses.length} <T>{"healthy"}</T>
          </span>
          <span
            className={`rounded-full border px-3 py-1 font-mono text-[10px] font-bold ${
              alertsConfigured
                ? "border-emerald-200 bg-emerald-50 text-emerald-800"
                : "border-amber-200 bg-amber-50 text-amber-800"
            }`}
          >
            <T>{alertsConfigured ? "Alerts ON" : "Alerts OFF"}</T>
          </span>
        </div>
      </div>

      <section className="flex flex-col gap-6">
        {statuses.map((wf) => (
          <div key={wf.key} className="card-surface p-6 sm:p-7">
            <div className="border-b border-zinc-100 pb-4 mb-5 flex flex-col sm:flex-row sm:items-start sm:justify-between gap-3">
              <div>
                <h3 className="text-lg font-black tracking-tight text-zinc-950">
                  <T>{wf.label}</T>
                </h3>
                <p className="mt-1 text-xs text-zinc-500 font-mono">
                  {wf.file} · {wf.trigger}
                </p>
                {wf.error ? (
                  <p className="mt-2 text-xs text-rose-600">{wf.error}</p>
                ) : null}
              </div>
            </div>

            {wf.runs.length === 0 ? (
              <p className="text-xs text-zinc-500 font-mono">
                <T>{"No recent runs."}</T>
              </p>
            ) : (
              <ul className="space-y-2">
                {wf.runs.map((run) => (
                  <li
                    key={run.id}
                    className="flex flex-wrap items-center justify-between gap-2 rounded-lg border border-zinc-100 bg-zinc-50/80 px-3 py-2"
                  >
                    <div className="flex items-center gap-2 min-w-0">
                      <span
                        className={`shrink-0 rounded-full border px-2 py-0.5 font-mono text-[10px] font-bold ${runTone(run)}`}
                      >
                        {runLabel(run)}
                      </span>
                      <a
                        href={run.html_url}
                        target="_blank"
                        rel="noopener noreferrer"
                        className="truncate text-xs font-semibold text-zinc-800 hover:underline"
                      >
                        #{run.run_number} · {run.event}
                      </a>
                    </div>
                    <span className="font-mono text-[10px] text-zinc-500">
                      {formatDateTime(run.created_at, locale)}
                    </span>
                  </li>
                ))}
              </ul>
            )}
          </div>
        ))}
      </section>
    </div>
  );
}
