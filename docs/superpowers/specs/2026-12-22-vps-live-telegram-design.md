# VPS live Telegram and outcome checks

Date: 2026-12-22
Status: approved

## Goal

The Windows MT5 VPS sends live Telegram text and checks TP/SL/BE on each gold tick.
Vercel and Supabase keep the website, storage, and chart photos.

## Decisions

- Text first. Chart photos stay a follow-up from `/api/mt5/chart`.
- Strategy EAs send the setup text immediately after a successful `/api/mt5/signal` publish.
- TickPush refreshes open XAUUSD rows, checks bid/ask locally, then claims the outcome through `/api/mt5/outcome`.
- Telegram fires from the VPS only after the claim wins.
- `/api/mt5/tick` stays as a backup settler and still texts if it wins the claim (old EA / VPS miss).
- Bot token, channel id, and topic id live only in EA inputs, never in git.

## APIs

- `GET /api/mt5/open?symbol=XAUUSD` — open / tp1 / tp2 rows for TickPush.
- `POST /api/mt5/outcome` — `{ id, bid, ask, time }`. Server re-runs the same tick rules, claims, returns `alerts` (`tp1_hit`, `be_hit`, `sl_hit`, …). No Telegram on this route.

## Deploy

1. Ship web APIs.
2. Compile updated EAs on the VPS, allow `https://api.telegram.org`, set Telegram inputs, reattach.
