/** VPS TickPush claims TP/SL/BE here. Telegram text is sent by the EA after
 * a won claim; this helper only re-runs the tick rules and persists. */
import { applyTickEvents } from "./outcome-apply";
import { checkTickOutcome, type SignalRow } from "./outcome-rules";

export type VpsQuote = {
  bid: number;
  ask: number;
  time: number;
};

export type VpsOutcomeDeps = {
  updateSignalOutcomeClaim: (
    id: string,
    status: string,
    at: string,
    opts: { terminal: boolean; expectedStatus: string },
  ) => Promise<boolean>;
  sendTelegramMessage: (text: string, botToken: string, chatId: string) => Promise<void>;
};

export async function applyVpsOutcome(
  row: SignalRow,
  quote: VpsQuote,
  deps: VpsOutcomeDeps,
): Promise<{ claimed: boolean; alerts: string[]; row: SignalRow }> {
  if (row.closed_at) {
    return { claimed: false, alerts: [], row };
  }
  const closedAtIso = new Date(quote.time * 1000).toISOString();
  const events = checkTickOutcome(
    row,
    { bid: quote.bid, ask: quote.ask },
    closedAtIso,
  );
  if (events.length === 0) {
    return { claimed: false, alerts: [], row };
  }
  const applied = await applyTickEvents(row, events, {
    updateSignalOutcomeClaim: deps.updateSignalOutcomeClaim,
    sendTelegramMessage: deps.sendTelegramMessage,
    telegramBotToken: "",
    telegramChannelId: "",
  });
  return {
    claimed: applied.latest !== null,
    alerts: applied.alerts,
    row: applied.row,
  };
}
