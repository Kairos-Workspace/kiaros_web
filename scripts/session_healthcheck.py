"""Session healthcheck — no-op after AI scanner removal (EA-only signals).

Kept so cron-job.org / GitHub Actions dispatch stays green without rewriting
external schedules. Exits 0 always.

Usage: .venv/bin/python -m scripts.session_healthcheck
"""
import sys


def main() -> int:
    print("EA-only mode — session healthcheck skipped (no AI scan sessions).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
