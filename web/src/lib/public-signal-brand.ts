/** User-facing copy for live signals — never expose internal strategy / EA lane names. */

export const PUBLIC_ENGINE_LABEL = "Algorithmic Intelligence";

export const PUBLIC_SIGNAL_RATIONALE = `${PUBLIC_ENGINE_LABEL} confirmed setup`;

/** Lane / timeframe ids stored in DB → public clock labels only. */
export function formatPublicTimeframe(timeframe: string): string {
  const tf = (timeframe || "").trim().toLowerCase();
  if (tf === "bbma" || tf === "smc" || tf === "msnr" || tf === "sr_limit" || tf === "ict_fvg") {
    return "H1";
  }
  if (tf === "bbma_m15") return "M15";
  if (tf === "bbma_h4") return "H4";
  if (tf === "1h") return "H1";
  if (tf === "15m") return "M15";
  if (tf === "5m") return "M5";
  if (tf === "1m") return "M1";
  if (tf === "4h") return "H4";
  if (!tf) return "—";
  return timeframe;
}

const STRATEGY_LEAK_RE =
  /\b(BBMA|SMC|MSNR|ICT|FVG|CHoCH|BOS|Oma\s*Ally|Malaysian|Super\s*Scalp|sr[_ ]?limit|ict[_ ]?fvg|ict[_ ]?smc|bbma[_ ]?(?:reentry|extreme|m15|h4)|Taught\s+BBMA|no\s+AI\s+gate|MT5\s+EA|Expert\s+Advisor)\b/gi;

/** Strip methodology tokens from rationale before Telegram / UI display. */
export function sanitizePublicRationale(text: string | null | undefined): string {
  const raw = (text ?? "").trim();
  if (!raw) return PUBLIC_SIGNAL_RATIONALE;
  const hadLeak = STRATEGY_LEAK_RE.test(raw);
  STRATEGY_LEAK_RE.lastIndex = 0;
  const cleaned = raw
    .replace(STRATEGY_LEAK_RE, " ")
    .replace(/[·|()[\]]+/g, " ")
    .replace(/\s{2,}/g, " ")
    .trim();
  if (!cleaned || cleaned.length < 6) return PUBLIC_SIGNAL_RATIONALE;
  // If we had to scrub brands, only keep the remainder when it still reads as
  // a full sentence — otherwise fall back to the public default.
  if (hadLeak) {
    const letters = cleaned.replace(/[^a-zA-Z]/g, "");
    if (letters.length < 24) return PUBLIC_SIGNAL_RATIONALE;
  }
  return cleaned;
}
