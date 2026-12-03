#!/usr/bin/env python3
"""Email the owner about one failed systemd unit, through Sender.net.

`wacla-alert@.service` runs this after the journal line is written. Email is
off until the owner sets ALERT_EMAIL_TO in stack.env. The same unchanged
problems are emailed at most once every six hours, so a unit that fails every
minute does not become a mailbox flood.
"""
from __future__ import annotations

import json
import os
from pathlib import Path
import sys
import time
import urllib.error
import urllib.request

SENDER_NET_ENDPOINT = "https://api.sender.net/v2/message/send"
CONFIG_PATH = "/etc/wacla/stack.env"
STATE_PATH = "/var/lib/wacla-alert"
REPORT_PATH = "/var/lib/wacla"
RESEND_AFTER_SECONDS = 6 * 3600
REPORT_MAX_AGE_SECONDS = 600


def read_env(path: Path) -> dict[str, str]:
    data = {}
    for line in path.read_text().splitlines():
        stripped = line.strip()
        if not stripped or stripped.startswith("#"):
            continue
        key, separator, value = stripped.partition("=")
        if separator:
            data[key.strip()] = value.strip()
    return data


def recent_problems(unit: str, config: dict[str, str]) -> list[str]:
    if unit != "wacla-monitor.service":
        return []
    state = Path(config.get("WACLA_STATE") or os.environ.get("WACLA_STATE", REPORT_PATH))
    try:
        report = json.loads((state / "monitor-last-report.json").read_text())
        if time.time() - float(report["at"]) >= REPORT_MAX_AGE_SECONDS:
            return []
        return sorted({str(problem) for problem in report["problems"]})
    except (OSError, ValueError, KeyError, TypeError):
        return []


def message(unit: str, problems: list[str], site: str) -> str:
    codes = "\n".join(problems) if problems else "no details recorded"
    return (
        f"A part of the Wassla server failed: {unit}\n\n"
        f"Problem codes:\n{codes}\n\n"
        f"Time (UTC): {time.strftime('%Y-%m-%d %H:%M:%SZ', time.gmtime())}\n"
        f"Site: {site or 'unknown'}\n\n"
        "Ask Claude to check the server, or run: vps health"
    )


def send(config: dict[str, str], recipient: str, unit: str, problems: list[str]) -> bool:
    secrets = json.loads((Path(config["SECRETS_DIR"]) / "app.json").read_text())
    body = {
        "from": {
            "email": config.get("EMAIL_FROM_ADDR", ""),
            "name": config.get("EMAIL_FROM_NAME", "Wassla"),
        },
        "to": {"email": recipient},
        "subject": f"Wassla server alert: {unit}",
        "text": message(unit, problems, config.get("SITE_ADDRESS", "")),
    }
    request = urllib.request.Request(
        SENDER_NET_ENDPOINT,
        data=json.dumps(body).encode("utf-8"),
        headers={
            "Authorization": f"Bearer {secrets['SENDER_NET_API_TOKEN']}",
            "Accept": "application/json",
            "Content-Type": "application/json",
        },
        method="POST",
    )
    try:
        with urllib.request.urlopen(request, timeout=10) as response:
            status = response.status
            answer = json.loads(response.read().decode("utf-8"))
    except urllib.error.HTTPError as error:
        # Never the token and never the answer body.
        print(f"alert send failed: HTTP {error.code}", file=sys.stderr)
        return False
    except (OSError, ValueError) as error:
        print(f"alert send failed: {type(error).__name__}", file=sys.stderr)
        return False
    if not 200 <= status < 300 or answer.get("success") is not True:
        print(f"alert send failed: HTTP {status}", file=sys.stderr)
        return False
    return True


def main(argv: list[str]) -> int:
    unit = argv[0]
    config_path = Path(os.environ.get("WACLA_CONFIG", CONFIG_PATH))
    config = read_env(config_path)
    recipient = config.get("ALERT_EMAIL_TO", "")
    if not recipient:
        print(f"alert email off; {unit} failed")
        return 0
    problems = recent_problems(unit, config)
    key = f"{unit}|{','.join(problems)}"
    state = Path(os.environ.get("STATE_DIRECTORY", STATE_PATH))
    state_file = state / f"{unit}.json"
    try:
        previous = json.loads(state_file.read_text())
        if previous.get("key") == key and time.time() - float(previous["sent_at"]) < RESEND_AFTER_SECONDS:
            print("alert unchanged; not resent")
            return 0
    except (OSError, ValueError, KeyError, TypeError):
        pass
    if not send(config, recipient, unit, problems):
        return 1
    state.mkdir(parents=True, exist_ok=True)
    state_file.write_text(json.dumps({"key": key, "sent_at": time.time()}))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
