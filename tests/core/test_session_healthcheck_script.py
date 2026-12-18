from scripts.session_healthcheck import main


def test_session_healthcheck_is_noop_in_ea_only_mode():
    assert main() == 0
