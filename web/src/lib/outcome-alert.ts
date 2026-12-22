/** Outcome (TP/SL hit) Telegram copy. Live hits may send text first;
 * MT5 ChartScreenShot captions reuse the same formatter once the chart is up. */
import { escapeHtml } from "./format";
import {
  formatPublicTimeframe,
  sanitizePublicRationale,
} from "./public-signal-brand";
import type { SignalRow } from "./outcome-rules";

const OUTCOME_META: Record<string, [emoji: string, title: string]> = {
  sl_hit: ["🛑", "STOP LOSS"],
  be_hit: ["⚪", "BREAKEVEN"],
  tp1_hit: ["✅", "TP1 HIT"],
  tp2_hit: ["✅", "TP2 HIT"],
  tp3_hit: ["🏆", "TP3 HIT"],
  tp_hit: ["🏆", "TAKE PROFIT"],
};

/** Closed TP1/TP2 rows are breakeven trail-outs, not a fresh TP alert. */
export function telegramOutcomeForRow(row: {
  status?: string | null;
  closed_at?: string | null;
}): string {
  const status = (row.status ?? "").trim() || "tp3_hit";
  if ((status === "tp1_hit" || status === "tp2_hit") && row.closed_at) {
    return "be_hit";
  }
  return status;
}

const esc = escapeHtml;

function price(value: number): string {
  return `<code>${value}</code>`;
}

function directionDot(direction: string): string {
  return direction === "long" ? "🟢" : "🔴";
}

export function formatOutcomeAlert(row: SignalRow, outcome: string): string {
  const entry = row.entry;
  const direction = row.direction;
  const [emoji, title] =
    OUTCOME_META[outcome] ?? ["•", outcome.toUpperCase().replace(/_/g, " ")];

  let exitPrice: number;
  if (outcome === "sl_hit") {
    exitPrice = row.stop_loss;
  } else if (outcome === "be_hit") {
    exitPrice = entry;
  } else {
    const tpMap: Record<string, number | null | undefined> = {
      tp1_hit: row.take_profit_1 ?? row.take_profit,
      tp2_hit: row.take_profit_2,
      tp3_hit: row.take_profit_3,
      tp_hit: row.take_profit_3 ?? row.take_profit,
    };
    exitPrice = tpMap[outcome] ?? row.take_profit ?? 0;
  }

  let move = exitPrice - entry;
  if (direction === "short") move = -move;
  const moveStr = `${move >= 0 ? "+" : ""}${move.toFixed(2)}`;
  const lane = formatPublicTimeframe(row.timeframe ?? "");
  const head =
    lane && lane !== "—"
      ? `${emoji} <b>${title}</b> · <b>${esc(row.symbol)}</b> · <code>${esc(lane)}</code> · <b>${esc(direction.toUpperCase())}</b>`
      : `${emoji} <b>${title}</b> · <b>${esc(row.symbol)}</b> · <b>${esc(direction.toUpperCase())}</b>`;

  const lines = [
    head,
    `Entry ${price(entry)} → ${price(exitPrice)}  (${moveStr})`,
  ];
  if (outcome === "tp1_hit") lines.push(`<i>Next: TP2</i>`);
  else if (outcome === "tp2_hit") lines.push(`<i>Next: TP3</i>`);
  return lines.join("\n");
}

/** Ported from signals/telegram_client.py:format_alert — live signal publish. */
export function formatSignalAlert(opts: {
  symbol: string;
  timeframe: string;
  direction: string;
  entry: number;
  stopLoss: number;
  takeProfit: number;
  takeProfit2: number;
  takeProfit3: number;
  confidence: number;
  rationale: string;
}): string {
  const dot = directionDot(opts.direction);
  const risk = Math.abs(opts.entry - opts.stopLoss);
  const reward = Math.abs(opts.takeProfit3 - opts.entry);
  const rr = risk > 0 ? (reward / risk).toFixed(2) : "—";
  const tf = formatPublicTimeframe(opts.timeframe);
  const rationale = sanitizePublicRationale(opts.rationale);
  return [
    `${dot} ${esc(opts.direction.toUpperCase())} · ${esc(opts.symbol)} · ${esc(tf)}`,
    `Entry  ${price(opts.entry)} · SL  ${price(opts.stopLoss)}`,
    `TP1 ${price(opts.takeProfit)} · TP2 ${price(opts.takeProfit2)} · TP3 ${price(opts.takeProfit3)}`,
    `R:R 1 : ${rr} · after TP1 move SL → entry`,
    `<i>${esc(rationale)}</i>`,
  ].join("\n");
}

/** Forum topic for signal posts. Matches the engine (engine.yml defaults
 * TELEGRAM_TOPIC_ID to 3), so EA signals land in the same topic. */
export function signalTopicId(): number {
  const raw = process.env.TELEGRAM_TOPIC_ID?.trim() ?? "";
  return /^\d+$/.test(raw) ? Number(raw) : 3;
}

export async function sendTelegramMessage(
  text: string,
  botToken: string,
  chatId: string,
): Promise<void> {
  const response = await fetch(`https://api.telegram.org/bot${botToken}/sendMessage`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      chat_id: chatId,
      message_thread_id: signalTopicId(),
      text,
      parse_mode: "HTML",
    }),
  });
  if (!response.ok) {
    let detail = "";
    try {
      const body = (await response.json()) as { description?: string };
      detail = body.description ?? "";
    } catch {
      detail = (await response.text()).slice(0, 200);
    }
    throw new Error(
      `${response.status} Telegram message failed` + (detail ? `: ${detail}` : ""),
    );
  }
}

/** Send a signal alert as a photo caption (MT5 ChartScreenShot path). */
export async function sendTelegramPhoto(
  photoUrl: string,
  caption: string,
  botToken: string,
  chatId: string,
): Promise<void> {
  // Telegram caption limit is 1024; keep headroom for HTML entities.
  const trimmed = caption.length > 1000 ? caption.slice(0, 997) + "…" : caption;
  const response = await fetch(`https://api.telegram.org/bot${botToken}/sendPhoto`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      chat_id: chatId,
      message_thread_id: signalTopicId(),
      photo: photoUrl,
      caption: trimmed,
      parse_mode: "HTML",
    }),
  });
  if (!response.ok) {
    let detail = "";
    try {
      const body = (await response.json()) as { description?: string };
      detail = body.description ?? "";
    } catch {
      detail = (await response.text()).slice(0, 200);
    }
    throw new Error(
      `${response.status} Telegram photo failed` + (detail ? `: ${detail}` : ""),
    );
  }
}
