# MT5 deployment setup

The EAs connect to `https://kairos-fx-ai.vercel.app`:

| EA | Version | Default endpoints |
| --- | --- | --- |
| KiarosTickPush | 1.32 | `/api/mt5/tick`, `/api/mt5/candles`, `/api/mt5/charts/pending`, `/api/mt5/chart`, `/api/mt5/open`, `/api/mt5/outcome` |
| KiarosBBMA | 1.09 | `/api/mt5/signal`, `/api/mt5/chart` |
| KiarosSMC | 1.02 | `/api/mt5/signal`, `/api/mt5/chart` |
| KiarosMSNR | 1.01 | `/api/mt5/signal`, `/api/mt5/chart` |
| KiarosSRLimit | 1.01 | `/api/mt5/signal`, `/api/mt5/chart` |
| KiarosICTFVG | 1.01 | `/api/mt5/signal`, `/api/mt5/chart` |

1. Copy the updated `.mq5` files and `KiarosTelegram.mqh` into the terminal's `MQL5/Experts` folder and compile them in MetaEditor.
2. In **Tools → Options → Expert Advisors**, enable **Allow WebRequest for listed URL** and add `https://kairos-fx-ai.vercel.app` and `https://api.telegram.org`.
3. Reattach each EA or open its inputs. Existing chart settings and saved `.set` presets can retain the old URLs, so reset the inputs to the new defaults or update every API URL manually.
4. Set `WebhookSecret` to the `MT5_WEBHOOK_SECRET` configured in the Vercel production project. This value is intentionally absent from the distributed source. An EA with a missing or too-short key stops initialization before making requests.
5. Set `TelegramBotToken`, `TelegramChannelId`, and `TelegramTopicId` on every EA. Live text alerts are sent from the VPS. If MT5 blocks `https://api.telegram.org`, the EA queues the text and the VPS watcher posts it. Chart photos still upload to the site.
6. Keep KiarosTickPush attached to the broker's gold chart for tick and candle delivery. Run BBMA, SMC, MSNR, S/R limit and ICT FVG on their own charts as before.
7. KiarosMSNR (and the later strategy EAs) `#include "KiarosCommon.mqh"`: copy that file and `KiarosTelegram.mqh` into the same `Experts` folder before compiling.

Ship the web APIs first (`GET /api/mt5/open`, `POST /api/mt5/outcome`). Then compile and reattach the EAs. Until Telegram inputs are set, Vercel still sends live outcome text and setup photos.

The copies in `web/public/tools/` must stay identical to the sources in this directory. Changing deployment URLs does not change the strategy rules or the market data sent to the API.

The previously distributed source contained the webhook key. Rotate it in Vercel when all running EA inputs can be updated together; removing it from these files does not invalidate earlier copies.
