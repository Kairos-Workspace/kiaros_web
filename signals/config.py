"""Configuration loaded from environment / .env file."""
import os
from dataclasses import dataclass

from dotenv import load_dotenv


@dataclass(frozen=True)
class Config:
    supabase_url: str
    supabase_service_key: str
    # Optional: alerts are skipped when either is empty.
    telegram_bot_token: str = ""
    telegram_channel_id: str = ""
    telegram_topic_id: int | None = None
    # Separate ops chat for session-healthcheck alerts — deliberately not the
    # public signals channel, so "a session went silent" doesn't show up
    # next to trade calls. Healthcheck alerts are skipped when unset.
    telegram_alerts_chat_id: str = ""
    symbols: tuple = ("BTCUSD", "ETHUSD", "XAUUSD")
    timeframe: str = "1h"
    candle_limit: int = 201  # one extra: the last fetched candle is still forming and gets dropped


def load_config() -> Config:
    load_dotenv()
    supabase_url = os.environ.get("SUPABASE_URL", "")
    supabase_service_key = os.environ.get("SUPABASE_SERVICE_ROLE_KEY", "")
    if not supabase_url:
        raise SystemExit("SUPABASE_URL is not set (copy .env.example to .env)")
    if not supabase_service_key:
        raise SystemExit(
            "SUPABASE_SERVICE_ROLE_KEY is not set (copy .env.example to .env)"
        )
    topic_raw = os.environ.get("TELEGRAM_TOPIC_ID", "").strip()
    topic_id = int(topic_raw) if topic_raw.isdigit() else None
    return Config(
        supabase_url=supabase_url.rstrip("/"),
        supabase_service_key=supabase_service_key,
        telegram_bot_token=os.environ.get("TELEGRAM_BOT_TOKEN", "").strip(),
        # Prefer CHANNEL_ID; fall back to legacy CHAT_ID if unset.
        telegram_channel_id=(
            os.environ.get("TELEGRAM_CHANNEL_ID", "").strip()
            or os.environ.get("TELEGRAM_CHAT_ID", "").strip()
        ),
        telegram_topic_id=topic_id,
        telegram_alerts_chat_id=os.environ.get("TELEGRAM_ALERTS_CHAT_ID", "").strip(),
    )
