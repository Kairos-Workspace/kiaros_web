"""scripts.session_healthcheck stays quiet when the scanner is switched off."""
from types import SimpleNamespace

import scripts.session_healthcheck as hc


def test_skips_check_when_market_scanner_disabled(monkeypatch):
    monkeypatch.setattr(hc, "load_config", lambda: SimpleNamespace(
        market_scanner_enabled=False, supabase_url="u", supabase_service_key="k",
        telegram_bot_token="t", telegram_alerts_chat_id="c",
    ))
    called = []
    monkeypatch.setattr(hc, "check_session_health", lambda *a, **k: called.append(1) or [])
    monkeypatch.setattr(hc, "send_message", lambda *a, **k: called.append(2))
    assert hc.main() == 0
    assert called == []
