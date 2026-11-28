#!/usr/bin/env bash
# cbar: Displays OpenAI Codex usage limits from local Codex session metadata.
# deps: python3
# env: CBAR_CODEX_SHOW_SECONDARY, CBAR_CODEX_COLORS, CBAR_CODEX_SHOW_RESET, CBAR_CODEX_SHOW_BARS
#
# CBAR_CODEX_SHOW_SECONDARY controls the second rate limit window (when Codex
# reports one). CBAR_CODEX_SHOW_7D is still accepted as a legacy alias.

set -u

export SHOW_SECONDARY="${CBAR_CODEX_SHOW_SECONDARY:-${CBAR_CODEX_SHOW_7D:-${VAR_SHOW_7D:-true}}}"
export COLORS="${CBAR_CODEX_COLORS:-${VAR_COLORS:-true}}"
export SHOW_RESET="${CBAR_CODEX_SHOW_RESET:-${VAR_SHOW_RESET:-true}}"
export SHOW_BARS="${CBAR_CODEX_SHOW_BARS:-${VAR_SHOW_BARS:-true}}"

EDIT_ENV="Edit cbar env | bash=/bin/bash param1=-lc param2='mkdir -p \"\$HOME/.config/cbar\" && touch \"\$HOME/.config/cbar/env\" && if command -v cosmic-edit >/dev/null 2>&1; then cosmic-edit \"\$HOME/.config/cbar/env\" >/dev/null 2>&1 & elif command -v xdg-open >/dev/null 2>&1; then xdg-open \"\$HOME/.config/cbar/env\" >/dev/null 2>&1 & fi'"
export EDIT_ENV

python3 -I - "${HOME}/.codex" <<'PY'
import base64, json, math, os, sys, time
from datetime import datetime
from pathlib import Path

codex_dir = Path(sys.argv[1])
env = os.environ
flag = lambda k: env.get(k, "true") == "true"
SHOW_SECONDARY, COLORS = flag("SHOW_SECONDARY"), flag("COLORS")
SHOW_RESET, SHOW_BARS = flag("SHOW_RESET"), flag("SHOW_BARS")
MAX_SESSIONS = 30  # newest session files searched for rate limit data
now = time.time()

CODEX_ICON = "iVBORw0KGgoAAAANSUhEUgAAABIAAAASCAYAAABWzo5XAAAABGdBTUEAALGPC/xhBQAAACBjSFJNAAB6JgAAgIQAAPoAAACA6AAAdTAAAOpgAAA6mAAAF3CculE8AAAAeGVYSWZNTQAqAAAACAAEARoABQAAAAEAAAA+ARsABQAAAAEAAABGASgAAwAAAAEAAgAAh2kABAAAAAEAAABOAAAAAAAAAJAAAAABAAAAkAAAAAEAA6ABAAMAAAABAAEAAKACAAQAAAABAAAAEqADAAQAAAABAAAAEgAAAABIJAr0AAAACXBIWXMAABYlAAAWJQFJUiTwAAADc0lEQVQ4EW2UW2hcVRSGv73PZWaEkqQ3xGjQTm1orFqh3mNRkajtg9AqqDG+9KKRoogP9kUd8aUPgo2CYhovL9I+aEGoaBWlqUV9iLZIUIvGVqmRCkmqtc7lzDnbf5+ZVCrdcObsM2utf631r39vw/nW9lNdlOIBCDfh0lswRGAOYswYWe0jKh2z/w8z5/xRcSGmvgVjn8AEvbgMsmbLxYbCkrvLfsaxExe9RsW0jTKdBar8uRBTHCWIN5Kl0EggaFv1iW3vQxUXyJA03oXaI/PVtYC2uoiLqruJSxtp1DAOBq8KuPUyS105D/6SMfmHo9Z0TM3I6KMKRSWr72V68n5G1yStPN31R4laINQFcnVA72LDM580+XHWsb0/4L6Vlqf7Q56/PST2UUpIWNjAhSs3+1oNnthi4Qg26iFJWN9rGb42ZPiDhKduDPnttGPf0ZRVSy2fHcsYvi5gSuC7j6jfgtpMG1NQXxNSKqzLQcTJOoEMqZqZqqOnw+DUgg8auTviwPGMgeUhM/84+pbKoA5JPY+FMhl3Wpzboicnc0NfQGW8yWxVNIqbtT2WFYvgpzmHVezIlymn1fqlnYZYxeTLT9bZzX6m/fmI5Riq91NqvUM83nCxZe/3KTv2p9gFKfsfiulbYnhJYA1nGVhh2fedQEI/UtfvaVN9QtH3VycyHlZrL37R5OZLDFeohSULTQ564i/HW+LltmWWw9MZ5a52e3mPRAIyh7DShXZ7JjPuEU/bRPZOZZ5QwKebYgavbAmqoQICxd9Rtnx7skUHXqi4QxaTjUnJebupHL1exg6nDK4O6FtsefLDhPd/SKlKQ15TQ9LXyb8d45pgLlivdmN2GSpznVCcIIjK1BO23RTQvcDw5jcpXSXDenERyvdlVTh0jeX3M/DO1+LBk231kyW/UiuulovWs2eGiS94laaYVsUPKuv13YaSEJYvMrwt0Mv1zmR84UCKistpJdJUmvXHea74Sgto64SOyKo9xFKqV+zZowhlTcpP0AtzXFrySsmPSOyPSPU9pksPMGqSFpCvyh9aiq8TxfeSqvRMw/RLVOSP9/ScB2rHaNPUOUM3RftK+Q9IPvhrhPpjWH+N2GV5+nOuEQ3FpUd1lYzgCrvOf414oPnlq7PFuwSkA+nWippEVXyu/RtUqx+zo3Nu3nX+/S9FI1GiDAig5wAAAABJRU5ErkJggg=="


def footer():
    print("---")
    print("Refresh | refresh=true")
    print(env["EDIT_ENV"])


def fail(msg):
    print(f"! | image={CODEX_ICON}")
    print("---")
    print(msg)
    footer()
    print("Open Codex Docs | href=https://developers.openai.com/codex")
    sys.exit(0)


# ---------- read session data ----------
def parse_ts(value):
    try:
        return datetime.fromisoformat(str(value).replace("Z", "+00:00")).timestamp()
    except Exception:
        return None


def scan_session(path):
    """Return the last rate limit snapshot in a session file, or None."""
    found = None
    meta = {"model": "", "cli_version": ""}
    with path.open("r", encoding="utf-8", errors="replace") as fh:
        for line in fh:
            if '"session_meta"' not in line and '"turn_context"' not in line and '"token_count"' not in line:
                continue
            try:
                item = json.loads(line)
            except Exception:
                continue
            payload = item.get("payload") or {}
            kind = item.get("type")
            if kind == "session_meta":
                meta["cli_version"] = payload.get("cli_version") or meta["cli_version"]
            elif kind == "turn_context":
                meta["model"] = payload.get("model") or meta["model"]
            elif kind == "event_msg" and payload.get("type") == "token_count":
                rl = payload.get("rate_limits")
                if isinstance(rl, dict):
                    found = {"rate_limits": rl, "ts": parse_ts(item.get("timestamp"))}
    if found:
        found.update(meta)
    return found


sessions_dir = codex_dir / "sessions"
try:
    files = sorted(
        (p for p in sessions_dir.rglob("*.jsonl") if p.is_file()),
        key=lambda p: p.stat().st_mtime,
        reverse=True,
    )
except OSError:
    files = []
if not files:
    fail("No Codex session files found in ~/.codex/sessions")

# The newest session may not have a token_count yet (e.g. just started); fall back to older ones.
snapshot = None
for path in files[:MAX_SESSIONS]:
    try:
        snapshot = scan_session(path)
    except OSError:
        continue
    if snapshot:
        snapshot["ts"] = snapshot["ts"] or path.stat().st_mtime
        break
if not snapshot:
    fail("Could not find Codex rate limits in recent sessions")

rl = snapshot["rate_limits"]
plan_type = rl.get("plan_type") or ""
if not plan_type:
    try:
        auth = json.loads((codex_dir / "auth.json").read_text(encoding="utf-8"))
        token = (auth.get("tokens") or {}).get("access_token") or ""
        part = token.split(".")[1]
        part += "=" * (-len(part) % 4)
        claims = json.loads(base64.urlsafe_b64decode(part))
        plan_type = (claims.get("https://api.openai.com/auth") or {}).get("chatgpt_plan_type") or ""
    except Exception:
        pass


# ---------- windows ----------
def window_label(minutes):
    known = {300: "5h", 1440: "24h", 10080: "7d"}
    if minutes in known:
        return known[minutes]
    return f"{minutes // 60}h" if minutes >= 60 and minutes % 60 == 0 else f"{minutes}m"


def title_label(minutes):
    return {1440: "day", 10080: "W"}.get(minutes) or window_label(minutes)


def window(key):
    w = rl.get(key)
    if not isinstance(w, dict):
        return None
    try:
        minutes = int(w.get("window_minutes") or 0)
    except (TypeError, ValueError):
        minutes = 0
    if minutes <= 0 or w.get("used_percent") is None:
        return None  # Codex sends null / empty windows when it tracks a single limit
    reset = w.get("resets_at")
    try:
        reset = float(reset) if reset not in (None, "") else None
    except (TypeError, ValueError):
        reset = None
    expired = reset is not None and reset <= now
    return {
        "label": window_label(minutes),
        "title": title_label(minutes),
        # After the reset, usage recorded before it no longer applies.
        "pct": 0 if expired else round(float(w["used_percent"])),
        "reset": reset,
        "expired": expired,
    }


wins = [w for w in (window("primary"), window("secondary") if SHOW_SECONDARY else None) if w]
if not wins:
    fail("Codex session has no rate limit windows")


def color(pct):
    if COLORS and pct >= 90:
        return "#CC0000"
    if COLORS and pct >= 70:
        return "#CC8800"
    return ""


def bar_fill(pct):
    if COLORS and pct >= 90:
        return "#f85149"
    if COLORS and pct >= 70:
        return "#f59e0b"
    return "#ffffff"


def bars_svg(pcts):
    rects = []
    height = 20 if len(pcts) > 1 else 11
    for r, pct in enumerate(pcts):
        y = 3 + r * 9
        filled = 0 if pct <= 0 else max(1, min(10, math.ceil(pct / 10)))
        for i in range(10):
            on = i < filled
            rects.append(
                f'<rect x="{2 + i * 3.6:.1f}" y="{y}" width="3" height="5" rx="1" '
                f'fill="{bar_fill(pct) if on else "#ffffff"}" fill-opacity="{1 if on else 0.26}"/>'
            )
    svg = (f'<svg xmlns="http://www.w3.org/2000/svg" width="40" height="{height}" '
           f'viewBox="0 0 40 {height}">{"".join(rects)}</svg>')
    return base64.b64encode(svg.encode()).decode()


def until(ts):
    secs = ts - now
    d, h, m = int(secs // 86400), int(secs % 86400 // 3600), int(secs % 3600 // 60)
    return f"{d}d {h}h" if d else (f"{h}h {m}m" if h else f"{m}m")


def ago(ts):
    secs = max(int(now - ts), 0)
    d, h, m = secs // 86400, secs % 86400 // 3600, secs % 3600 // 60
    return f"{d}d {h}h ago" if d else (f"{h}h {m}m ago" if h else f"{m}m ago")


# ---------- output ----------
pcts = [w["pct"] for w in wins]
title_color = color(max(pcts))
color_attr = f" color={title_color}" if title_color else ""

if SHOW_BARS:
    print(f" | image={bars_svg(pcts)}{color_attr}")
else:
    title = " ".join(f"{w['title']}:{w['pct']}%" for w in wins)
    print(f"{title} | image={CODEX_ICON}{color_attr}")

for w in wins:
    print("---")
    c = color(w["pct"])
    suffix = " (reset)" if w["expired"] else ""
    print(f"{w['label']}: {w['pct']}%{suffix}" + (f" | color={c}" if c else ""))
    if SHOW_RESET and w["reset"] and not w["expired"]:
        print(f"Reset in: {until(w['reset'])} | color=#888888")
        print(f"Reset at: {datetime.fromtimestamp(w['reset']).strftime('%Y-%m-%d %H:%M')} | color=#888888")

if rl.get("rate_limit_reached_type"):
    print("---")
    print(f"Limit reached: {rl['rate_limit_reached_type']} | color=#CC0000")

print("---")
plan = (plan_type or "unknown").upper()
print(f"{plan} · {snapshot['model']}" if snapshot["model"] else plan)
info = f"CLI {snapshot['cli_version']} · " if snapshot["cli_version"] else ""
print(f"{info}updated {ago(snapshot['ts'])} | color=#888888")

credits = rl.get("credits")
if isinstance(credits, dict):
    if credits.get("unlimited"):
        print("---")
        print("Credits: unlimited | color=#888888")
    elif credits.get("has_credits"):
        print("---")
        balance = credits.get("balance")
        print(f"Credits balance: {balance} | color=#888888" if balance not in (None, "") else "Credits: enabled | color=#888888")

footer()
PY
