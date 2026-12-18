/** Pure helpers for Admin → Scans (engine_runs history). */

export type EngineOutcome = {
  symbol: string;
  timeframe: string | null;
  status: string;
  extra: string;
};

export type EngineRunSummary = {
  id: string;
  runId: string;
  timeframe: string;
  storedCount: number;
  outcomes: EngineOutcome[];
  finishedAt: string;
};

export function parseEngineOutcomes(raw: unknown): EngineOutcome[] {
  if (!Array.isArray(raw)) return [];
  return raw.flatMap((item) => {
    if (!item || typeof item !== "object") return [];
    const row = item as Record<string, unknown>;
    const symbol = typeof row.symbol === "string" ? row.symbol : "";
    if (!symbol) return [];
    return [
      {
        symbol,
        timeframe:
          typeof row.timeframe === "string" && row.timeframe
            ? row.timeframe
            : null,
        status: typeof row.status === "string" ? row.status : "UNKNOWN",
        extra: typeof row.extra === "string" ? row.extra : "",
      },
    ];
  });
}

export function countOutcomesByStatus(
  outcomes: EngineOutcome[],
): Record<string, number> {
  const counts: Record<string, number> = {};
  for (const o of outcomes) {
    counts[o.status] = (counts[o.status] ?? 0) + 1;
  }
  return counts;
}

