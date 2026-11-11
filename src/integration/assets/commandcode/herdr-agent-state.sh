#!/bin/sh
# installed by herdr
# managed by herdr; reinstalling or updating the integration overwrites this file.
# add custom hooks beside this file instead of editing it.
# HERDR_INTEGRATION_ID=command-code
# HERDR_INTEGRATION_VERSION=2

set -eu

action="${1:-}"
case "$action" in
    session|stop) ;;
    *) exit 0 ;;
esac

[ "${HERDR_ENV:-}" = "1" ] || exit 0
[ -n "${HERDR_PANE_ID:-}" ] || exit 0
[ -n "${HERDR_SOCKET_PATH:-}" ] || exit 0

if [ -n "${HERDR_BIN_PATH:-}" ]; then
    [ -x "$HERDR_BIN_PATH" ] || exit 0
else
    command -v herdr >/dev/null 2>&1 || exit 0
fi
command -v python3 >/dev/null 2>&1 || exit 0

# SessionStart stdout injects context into the turn, so every path stays silent.
# SessionStart announces the id before a transcript exists, so the same id is
# reported again on Stop, where the session is already persisted.
HERDR_HOOK_ACTION="$action" python3 -c '
import json
import os
import subprocess
import sys
import time

EXPECTED_EVENT = {"session": "SessionStart", "stop": "Stop"}

try:
    action = os.environ.get("HERDR_HOOK_ACTION", "")
    expected_event = EXPECTED_EVENT.get(action)
    if expected_event is None:
        raise ValueError("unsupported action")

    content = sys.stdin.read().strip()
    payload = json.loads(content) if content else {}
    event_name = payload.get("hook_event_name") or os.environ.get("COMMANDCODE_HOOK_EVENT")
    if event_name and event_name != expected_event:
        raise ValueError("event mismatch")

    session_id = payload.get("session_id") or os.environ.get("COMMANDCODE_SESSION_ID")
    if not isinstance(session_id, str) or not session_id or len(session_id) > 256:
        raise ValueError("invalid session_id")
    if any(ord(c) < 32 or ord(c) == 127 for c in session_id):
        raise ValueError("control char in session_id")

    command = os.environ.get("HERDR_BIN_PATH") or "herdr"
    args = [
        command, "pane", "report-agent-session", os.environ["HERDR_PANE_ID"],
        "--source", "herdr:command-code", "--agent", "command-code",
        "--agent-session-id", session_id, "--seq", str(time.time_ns()),
    ]
    if action == "session":
        source_val = payload.get("source")
        start_source = source_val if isinstance(source_val, str) and source_val in ("startup", "resume", "clear", "compact", "branch", "new", "fork") else None
        if start_source:
            args.extend(["--session-start-source", start_source])

    subprocess.run(
        args,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        timeout=1,
        check=False,
    )
except Exception:
    pass
' 2>/dev/null || true
