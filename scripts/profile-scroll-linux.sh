#!/usr/bin/env bash
set -euo pipefail

APP="${HANASAND_FLUTTER_BIN:-$PWD/build/linux/x64/release/bundle/hanasand_desktop}"
OUT="${1:?output directory required}"
WIDTH="${2:-1080}"
HEIGHT="${3:-752}"
mkdir -p "$OUT"
export XDG_CONFIG_HOME="$(mktemp -d)"
export XDG_DATA_HOME="$(mktemp -d)"
export LIBGL_ALWAYS_SOFTWARE=1
WM_LOG="$(mktemp)"
WM_PID=""
APP_PID=""
WINDOW_ID=""

cleanup() {
  if [[ -n "$APP_PID" ]]; then
    kill "$APP_PID" >/dev/null 2>&1 || true
    wait "$APP_PID" >/dev/null 2>&1 || true
  fi
  if [[ -n "$WM_PID" ]]; then
    kill "$WM_PID" >/dev/null 2>&1 || true
    wait "$WM_PID" >/dev/null 2>&1 || true
  fi
  rm -rf "$XDG_CONFIG_HOME" "$XDG_DATA_HOME"
  rm -f "$WM_LOG"
}
trap cleanup EXIT

for attempt in 1 2 3; do
  openbox --sm-disable >"$WM_LOG" 2>&1 &
  WM_PID="$!"
  ready=0
  for _ in $(seq 1 40); do
    if wmctrl -m >/dev/null 2>&1 && wmctrl -l >/dev/null 2>&1; then
      ready=1
      break
    fi
    if ! kill -0 "$WM_PID" >/dev/null 2>&1; then break; fi
    sleep 0.15
  done
  [[ "$ready" == 1 ]] && break
  kill "$WM_PID" >/dev/null 2>&1 || true
  wait "$WM_PID" >/dev/null 2>&1 || true
  WM_PID=""
  sleep 0.25
done
[[ -n "$WM_PID" ]] || { cat "$WM_LOG" >&2; exit 1; }

stop_app() {
  if [[ -n "$APP_PID" ]]; then
    kill "$APP_PID" >/dev/null 2>&1 || true
    wait "$APP_PID" >/dev/null 2>&1 || true
  fi
  APP_PID=""
  WINDOW_ID=""
}

profile_target() {
  local label="$1" route="$2" x="$3" y="$4" direction="$5"
  local log="$OUT/$label.log" before="$OUT/$label-before.png" after="$OUT/$label-after.png"
  : >"$log"
  HANASAND_SCROLL_PROBE="$label" HANASAND_REVIEW_ROUTE="$route" "$APP" "--hanasand-review-route=$route" >>"$log" 2>&1 &
  APP_PID="$!"
  for _ in $(seq 1 100); do
    WINDOW_ID="$(wmctrl -lp | awk 'tolower($0) ~ /hanasand/ {print $1; exit}')"
    if [[ -n "$WINDOW_ID" ]]; then break; fi
    sleep 0.2
  done
  [[ -n "$WINDOW_ID" ]] || { echo "No app window for $label" >&2; return 1; }
  wmctrl -ir "$WINDOW_ID" -b remove,maximized_vert,maximized_horz || true
  wmctrl -ir "$WINDOW_ID" -e "0,40,40,$WIDTH,$HEIGHT"
  xdotool windowactivate --sync "$WINDOW_ID"
  xdotool mousemove --window "$WINDOW_ID" "$x" "$y"
  sleep 1.3
  import -window "$WINDOW_ID" "$before"
  printf 'SCROLL_BEGIN target=%s route=%s\n' "$label" "$route" >>"$log"
  for _ in $(seq 1 24); do
    xdotool click "$direction"
    sleep 0.025
  done
  sleep 1.2
  printf 'SCROLL_END target=%s route=%s\n' "$label" "$route" >>"$log"
  import -window "$WINDOW_ID" "$after"
  local changed
  changed="$(compare -metric AE "$before" "$after" null: 2>&1 || true)"
  awk -v value="$changed" 'BEGIN { exit !((value + 0) > 1000) }' || {
    echo "Scroll did not visibly change $label (changed pixels: $changed)" >&2
    return 1
  }
  printf 'SCROLL_VISIBLE target=%s changed_pixels=%s\n' "$label" "$changed"
  stop_app
}

# Button 5 is wheel down; each route is isolated to avoid carrying scroll
# position or cached state from one surface to another.
profile_target navigation-sidebar top-mail 180 440 5
profile_target chat-history-sidebar chat-history-scrolled 180 440 5
# Library starts at the newest row at the bottom, so scroll up.
profile_target gallery-library top-gallery 720 440 4
profile_target vm-inventory vm-inventory 620 440 5
profile_target chat-vm-results chat-vm-targets 620 500 5

python3 - "$OUT" <<'PY'
import math
import re
import statistics
import sys
from pathlib import Path

root = Path(sys.argv[1])
for log_path in sorted(root.glob("*.log")):
    label = log_path.stem
    inside = False
    totals: list[int] = []
    builds: list[int] = []
    rasters: list[int] = []
    distance = 0.0
    expected_depth = 1 if label == "chat-vm-results" else 0
    for line in log_path.read_text(errors="replace").splitlines():
        if line.startswith("SCROLL_BEGIN "):
            inside = True
            continue
        if line.startswith("SCROLL_END "):
            inside = False
            continue
        if not inside:
            continue
        moved = re.search(r"SCROLL_POSITION pixels=\S+ delta=(\S+) depth=(\d+)", line)
        if moved and int(moved.group(2)) == expected_depth:
            distance += abs(float(moved.group(1)))
        match = re.search(r"build_us=(\d+) raster_us=(\d+) total_us=(\d+)", line)
        if match:
            builds.append(int(match.group(1)))
            rasters.append(int(match.group(2)))
            totals.append(int(match.group(3)))
    if distance < 50:
        raise SystemExit(f"Only {distance:.1f} logical pixels scrolled for {label}")
    if len(totals) < 10:
        raise SystemExit(f"Only {len(totals)} scroll frames measured for {label}")
    ordered = sorted(totals)
    p95 = ordered[max(0, math.ceil(len(ordered) * 0.95) - 1)]
    over_16 = sum(value > 16_667 for value in totals)
    over_33 = sum(value > 33_334 for value in totals)
    print(
        "SCROLL_FRAME_SUMMARY "
        f"target={label} frames={len(totals)} "
        f"distance_px={distance:.1f} build_p50_ms={statistics.median(builds)/1000:.2f} "
        f"raster_p50_ms={statistics.median(rasters)/1000:.2f} "
        f"p50_ms={statistics.median(totals) / 1000:.2f} "
        f"p95_ms={p95 / 1000:.2f} max_ms={max(totals) / 1000:.2f} "
        f"over_16_67ms={over_16} over_33_33ms={over_33}"
    )
PY
