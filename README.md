# Kiaros Signals

Live XAUUSD signals come from MT5 Expert Advisors (BBMA, SMC, MSNR, S/R, ICT FVG)
posting to the web app (`/api/mt5/signal`). The Python engine settles open-signal
outcomes (TP/SL), backfills charts, and runs retention — it does **not** call an LLM.

Part of the Kiaros platform rebuild (formerly FinhubKH, ThinkTrade).

## Setup

```bash
python3 -m venv .venv
.venv/bin/pip install -r requirements.txt
cp .env.example .env   # then fill in your API keys
```

Keys required:
- `SUPABASE_URL` + `SUPABASE_SERVICE_ROLE_KEY` — Supabase Dashboard →
  Project Settings → API

Optional: `TELEGRAM_BOT_TOKEN` + `TELEGRAM_CHANNEL_ID` for Python-side alerts.

**One-time Supabase setup:** create a free project at https://supabase.com,
then run `supabase/schema.sql` in the SQL Editor (Dashboard → SQL Editor)
to create the `signals` table with its read-only public policy.

## Run

```bash
.venv/bin/python -m signals.run
```

Settles open signals and backfills outcome charts. New setups are published by
the MT5 EAs, not this process.

## Tests

```bash
.venv/bin/pytest -q
```

## Web

See `web/` for the Next.js app (Vercel). Configure `web/.env.local` from
`web/.env.example` (Supabase, MT5 webhook, Telegram, R2).
