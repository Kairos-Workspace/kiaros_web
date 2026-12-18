"""Engine orchestration: settle open-signal outcomes (EA-only; no AI scans)."""
import uuid
from datetime import datetime, timezone

import requests

from signals.config import load_config
from signals.models import TRADING_SESSIONS
from signals.outcomes.tracker import backfill_missing_outcome_charts, track_open_signals
from signals.persistence.events import save_engine_run
from signals.persistence.locks import release_engine_lock, try_acquire_engine_lock
from signals.persistence.mt5 import expire_drifted_open_gold_signals
from signals.pipeline.dedup import with_retry
from signals.pipeline.market_data import resolve_gold_live_price
from signals.retention import run_retention_cleanup

OUTCOME_LABELS = {
    "tp_hit": "TP HIT",
    "tp1_hit": "TP1 HIT",
    "tp2_hit": "TP2 HIT",
    "tp3_hit": "TP3 HIT",
    "sl_hit": "SL HIT",
    "expired": "EXPIRED",
}


def main(sessions=None):
    """Run outcome housekeeping once.

    `sessions` is accepted for workflow compatibility but ignored — live
    signals come from MT5 EAs; this job only settles TP/SL and backfills charts.
    """
    cfg = load_config()
    db_session = requests.Session()
    run_id = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    if not try_acquire_engine_lock(
        run_id, cfg.supabase_url, cfg.supabase_service_key, session=db_session,
    ):
        print(f"Another engine run holds the lock; skipping this trigger ({run_id}).")
        return

    trading_sessions = tuple(sessions) if sessions is not None else TRADING_SESSIONS
    session_label = "+".join(s.timeframe for s in trading_sessions) if trading_sessions else "outcomes"
    outcomes: list[dict] = []
    try:
        try:
            live, source = resolve_gold_live_price(
                cfg, session=db_session, require_mt5=False,
            )
            n = expire_drifted_open_gold_signals(
                live, cfg.supabase_url, cfg.supabase_service_key,
                session=db_session,
            )
            if n:
                print(f"[XAUUSD] expired {n} drifted open signal(s) "
                      f"vs {source} {live:.2f}")
        except Exception as exc:
            print(f"[XAUUSD] drift expire skipped ({type(exc).__name__})")

        print("[engine] EA-only mode — skipping AI/market symbol scans.")

        for row, outcome in track_open_signals(cfg, prefetched={}, session=db_session):
            entry = {
                "symbol": row["symbol"],
                "status": OUTCOME_LABELS.get(outcome, outcome.upper()),
                "extra": f"{row['direction'].upper()} closed",
            }
            if row.get("timeframe"):
                entry["timeframe"] = row["timeframe"]
            outcomes.append(entry)

        try:
            backfill_missing_outcome_charts(cfg, session=db_session)
        except Exception as exc:
            print(f"chart backfill failed ({type(exc).__name__}), continuing")

        run_retention_cleanup(cfg, session=db_session)
        try:
            with_retry(lambda: save_engine_run(
                {
                    "id": str(uuid.uuid4()),
                    "run_id": run_id,
                    "timeframe": session_label,
                    "stored_count": 0,
                    "outcomes": outcomes,
                    "finished_at": datetime.now(timezone.utc).isoformat(),
                },
                cfg.supabase_url,
                cfg.supabase_service_key,
                session=db_session,
            ))
        except Exception as exc:
            print(f"Failed to store engine run heartbeat ({type(exc).__name__}), continuing")
        print(f"Done. Settled {len(outcomes)} outcome(s).")
    finally:
        release_engine_lock(
            run_id, cfg.supabase_url, cfg.supabase_service_key, session=db_session,
        )
