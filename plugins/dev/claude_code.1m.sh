#!/usr/bin/env bash
# cbar: Displays Claude Code plan usage limits (5h / 7d) and token consumption.
# deps: python3
# env: CBAR_CLAUDE_SHOW_7D, CBAR_CLAUDE_COLORS, CBAR_CLAUDE_SHOW_RESET, CBAR_CLAUDE_SHOW_BARS, CBAR_CLAUDE_SHOW_TOKENS
#
# Claude Code only exposes plan usage percentages to its status line command, so
# this script doubles as that command:
#   claude_code.1m.sh                     cbar plugin output (default)
#   claude_code.1m.sh --statusline        status line bridge: caches the JSON from stdin
#   claude_code.1m.sh --setup-statusline  adds the bridge to Claude Code settings.json
# The popup offers the setup action and never replaces an existing status line.
# Token totals are summed from local Claude Code transcripts.

set -u

export SHOW_7D="${CBAR_CLAUDE_SHOW_7D:-true}"
export COLORS="${CBAR_CLAUDE_COLORS:-true}"
export SHOW_RESET="${CBAR_CLAUDE_SHOW_RESET:-true}"
export SHOW_BARS="${CBAR_CLAUDE_SHOW_BARS:-true}"
export SHOW_TOKENS="${CBAR_CLAUDE_SHOW_TOKENS:-true}"

EDIT_ENV="Edit cbar env | bash=/bin/bash param1=-lc param2='mkdir -p \"\$HOME/.config/cbar\" && touch \"\$HOME/.config/cbar/env\" && if command -v cosmic-edit >/dev/null 2>&1; then cosmic-edit \"\$HOME/.config/cbar/env\" >/dev/null 2>&1 & elif command -v xdg-open >/dev/null 2>&1; then xdg-open \"\$HOME/.config/cbar/env\" >/dev/null 2>&1 & fi'"
export EDIT_ENV

if ! command -v python3 >/dev/null 2>&1; then
  [ "${1:-}" = "--statusline" ] && exit 0
  echo "! | color=#CC0000"
  echo "---"
  echo "python3 is required"
  exit 0
fi

SELF="$(readlink -f "${BASH_SOURCE[0]}")"
CACHE_FILE="${XDG_CACHE_HOME:-$HOME/.cache}/cbar/claude-usage.json"
CLAUDE_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"

PY_SCRIPT="$(cat <<'PY'
import base64, json, math, os, shlex, sys, tempfile, time
from datetime import datetime
from pathlib import Path

mode, self_path, cache_path, claude_dir = sys.argv[1], sys.argv[2], Path(sys.argv[3]), Path(sys.argv[4])
settings_path = claude_dir / "settings.json"
bridge_command = f"{shlex.quote(self_path)} --statusline"
env = os.environ
now = time.time()


def write_json_atomic(path, data, mode_bits=None):
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=path.parent, prefix=f".{path.name}.")
    with os.fdopen(fd, "w", encoding="utf-8") as fh:
        json.dump(data, fh, indent=2 if mode_bits else None)
        fh.write("\n")
    if mode_bits:
        os.chmod(tmp, mode_bits)
    os.replace(tmp, path)


def statusline_state():
    """Return ('ours' | 'other' | 'none' | 'invalid', current command)."""
    try:
        settings = json.loads(settings_path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        return "none", ""
    except Exception:
        return "invalid", ""
    status = settings.get("statusLine") if isinstance(settings, dict) else None
    if not status:
        return "none", ""
    command = status.get("command", "") if isinstance(status, dict) else ""
    if "--statusline" in command and os.path.basename(self_path) in command:
        return "ours", command
    return "other", command


# ---------- --statusline: bridge called by Claude Code ----------
if mode == "--statusline":
    try:
        data = json.load(sys.stdin)
    except Exception:
        sys.exit(0)
    prev = {}
    try:
        prev = json.loads(cache_path.read_text(encoding="utf-8"))
    except Exception:
        pass
    rl = data.get("rate_limits")
    has_rl = isinstance(rl, dict) and bool(rl)
    out = {
        "updated_at": int(now),
        "model": (data.get("model") or {}).get("display_name") or prev.get("model", ""),
        "version": data.get("version") or prev.get("version", ""),
        "context_pct": (data.get("context_window") or {}).get("used_percentage"),
        # rate_limits only arrives after the first API response; keep the last known value.
        "rate_limits": rl if has_rl else prev.get("rate_limits"),
        "rate_limits_at": int(now) if has_rl else prev.get("rate_limits_at"),
    }
    try:
        write_json_atomic(cache_path, out)
    except OSError:
        pass
    parts = [out["model"] or "Claude"]
    for key, label in (("five_hour", "5h"), ("seven_day", "7d")):
        win = (out["rate_limits"] or {}).get(key) or {}
        if win.get("used_percentage") is not None:
            parts.append(f"{label}:{round(win['used_percentage'])}%")
    if out["context_pct"] is not None:
        parts.append(f"ctx:{round(out['context_pct'])}%")
    print(" · ".join(parts))
    sys.exit(0)


# ---------- --setup-statusline: popup action ----------
if mode == "--setup-statusline":
    state, _ = statusline_state()
    if state != "none":
        sys.exit(0)  # never replace an existing or unreadable configuration
    settings = {}
    if settings_path.exists():
        settings = json.loads(settings_path.read_text(encoding="utf-8"))
    settings["statusLine"] = {"type": "command", "command": bridge_command}
    write_json_atomic(settings_path, settings, 0o600)
    sys.exit(0)


# ---------- plugin output ----------
flag = lambda k: env.get(k, "true") == "true"
SHOW_7D, COLORS, SHOW_RESET = flag("SHOW_7D"), flag("COLORS"), flag("SHOW_RESET")
SHOW_BARS, SHOW_TOKENS = flag("SHOW_BARS"), flag("SHOW_TOKENS")

CLAUDE_ICON = base64.b64encode(
    (
        '<svg xmlns="http://www.w3.org/2000/svg" width="18" height="18" viewBox="0 0 18 18">'
        '<g stroke="#D97757" stroke-width="2.2" stroke-linecap="round">'
        + "".join(
            f'<line x1="{9 + 2.2 * math.cos(a):.2f}" y1="{9 + 2.2 * math.sin(a):.2f}" '
            f'x2="{9 + 7.5 * math.cos(a):.2f}" y2="{9 + 7.5 * math.sin(a):.2f}"/>'
            for a in (i * math.pi / 6 for i in range(12))
        )
        + "</g></svg>"
    ).encode()
).decode()


def setup_rows():
    state, command = statusline_state()
    if state == "none":
        print(f"Set up Claude Code status line | bash='{self_path}' param1=--setup-statusline refresh=true")
    elif state == "other":
        print("Status line already used by another command | color=#888888")
        print(f"--{command.replace('|', '¦')} | color=#888888 disabled=true")
        print(f"--Run {bridge_command} from it to feed cbar | color=#888888 disabled=true")
    elif state == "invalid":
        print(f"Could not parse {settings_path} | color=#CC8800")


def footer():
    print("---")
    print("Refresh | refresh=true")
    print(env["EDIT_ENV"])
    print("Open usage page | href=https://claude.ai/settings/usage")


def fail(msg, hint=None):
    print(f"! | image={CLAUDE_ICON}")
    print("---")
    print(msg)
    if hint:
        print(f"{hint} | color=#888888")
    setup_rows()
    footer()
    sys.exit(0)


try:
    cache = json.loads(cache_path.read_text(encoding="utf-8"))
except FileNotFoundError:
    fail("No Claude Code usage data yet", "Set up the status line, then send a message in Claude Code")
except Exception:
    fail("Could not read Claude Code usage cache")

rate_limits = cache.get("rate_limits") or {}
WINDOWS = [("five_hour", "5h", 5 * 3600), ("seven_day", "7d", 7 * 86400)]


def window(key):
    w = rate_limits.get(key)
    if not isinstance(w, dict) or w.get("used_percentage") is None:
        return None
    try:
        reset = float(w["resets_at"]) if w.get("resets_at") else None
    except (TypeError, ValueError):
        reset = None
    expired = reset is not None and reset <= now
    # Once the window resets, the usage cached before it no longer applies.
    return {"pct": 0 if expired else round(float(w["used_percentage"])), "reset": reset, "expired": expired}


wins = {key: window(key) for key, _, _ in WINDOWS}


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
    secs = max(int(now - float(ts)), 0)
    d, h, m = secs // 86400, secs % 86400 // 3600, secs % 3600 // 60
    return f"{d}d {h}h ago" if d else (f"{h}h {m}m ago" if h else f"{m}m ago")


def parse_ts(value):
    try:
        return datetime.fromisoformat(str(value).replace("Z", "+00:00")).timestamp()
    except Exception:
        return None


def token_totals():
    """Sum tokens per window, deduplicated by message id (one message spans several lines)."""
    starts = {}
    for key, _, length in WINDOWS:
        w = wins[key]
        if w and w["reset"] and not w["expired"]:
            starts[key] = w["reset"] - length
        else:
            starts[key] = now - length
    oldest = min(starts.values())
    totals = {key: {"input": 0, "output": 0, "cache_read": 0, "cache_write": 0} for key in starts}
    seen = set()
    projects = claude_dir / "projects"
    if not projects.is_dir():
        return totals
    for path in projects.rglob("*.jsonl"):
        try:
            if path.stat().st_mtime < oldest:
                continue
            fh = path.open("r", encoding="utf-8", errors="replace")
        except OSError:
            continue
        with fh:
            for line in fh:
                if '"usage"' not in line:
                    continue
                try:
                    item = json.loads(line)
                except Exception:
                    continue
                if item.get("type") != "assistant":
                    continue
                msg = item.get("message") or {}
                usage = msg.get("usage")
                ts = parse_ts(item.get("timestamp"))
                if not isinstance(usage, dict) or ts is None or ts < oldest:
                    continue
                mid = (msg.get("id"), item.get("requestId"))
                if mid in seen:
                    continue
                seen.add(mid)
                for key, start in starts.items():
                    if ts >= start:
                        t = totals[key]
                        t["input"] += usage.get("input_tokens") or 0
                        t["output"] += usage.get("output_tokens") or 0
                        t["cache_read"] += usage.get("cache_read_input_tokens") or 0
                        t["cache_write"] += usage.get("cache_creation_input_tokens") or 0
    return totals


def human(n):
    for unit, size in (("B", 1e9), ("M", 1e6), ("k", 1e3)):
        if n >= size:
            return f"{n / size:.1f}{unit}"
    return str(n)


shown = [(key, label) for key, label, _ in WINDOWS if wins[key] and (key != "seven_day" or SHOW_7D)]
if not shown:
    fail("No plan usage limits reported yet",
         "Limits are reported for Pro/Max plans after a message in Claude Code")

pcts = [wins[key]["pct"] for key, _ in shown]
title_color = color(max(pcts))
color_attr = f" color={title_color}" if title_color else ""

if SHOW_BARS:
    print(f" | image={bars_svg(pcts)}{color_attr}")
else:
    title = " ".join(f"{label}:{wins[key]['pct']}%" for key, label in shown)
    print(f"{title} | image={CLAUDE_ICON}{color_attr}")

totals = token_totals() if SHOW_TOKENS else {}

for key, label in shown:
    w = wins[key]
    print("---")
    c = color(w["pct"])
    suffix = " (reset)" if w["expired"] else ""
    print(f"{label}: {w['pct']}%{suffix}" + (f" | color={c}" if c else ""))
    if SHOW_RESET and w["reset"] and not w["expired"]:
        print(f"Reset in: {until(w['reset'])} | color=#888888")
        print(f"Reset at: {datetime.fromtimestamp(w['reset']).strftime('%Y-%m-%d %H:%M')} | color=#888888")
    if key in totals:
        t = totals[key]
        print(f"Tokens: {human(t['input'] + t['output'])} in/out · "
              f"{human(t['cache_read'] + t['cache_write'])} cache | color=#888888")
        print(f"--Input: {human(t['input'])} | color=#888888")
        print(f"--Output: {human(t['output'])} | color=#888888")
        print(f"--Cache read: {human(t['cache_read'])} | color=#888888")
        print(f"--Cache write: {human(t['cache_write'])} | color=#888888")

spend = rate_limits.get("spend_limit")
if isinstance(spend, dict) and spend.get("used_percentage") is not None:
    print("---")
    pct = round(float(spend["used_percentage"]))
    c = color(pct)
    print(f"Spend ({spend.get('period') or 'limit'}): {pct}%" + (f" | color={c}" if c else ""))
    if spend.get("used_usd") is not None and spend.get("limit_usd") is not None:
        print(f"${float(spend['used_usd']):.2f} / ${float(spend['limit_usd']):.2f} | color=#888888")

print("---")
print(" · ".join(x for x in ("Claude Code", cache.get("model")) if x))
if cache.get("context_pct") is not None:
    print(f"Context: {round(cache['context_pct'])}% | color=#888888")
updated = cache.get("rate_limits_at") or cache.get("updated_at")
info = f"CLI {cache['version']} · " if cache.get("version") else ""
if updated:
    print(f"{info}updated {ago(updated)} | color=#888888")
setup_rows()

footer()
PY
)"

exec python3 -I -c "$PY_SCRIPT" "${1:-}" "$SELF" "$CACHE_FILE" "$CLAUDE_DIR"
