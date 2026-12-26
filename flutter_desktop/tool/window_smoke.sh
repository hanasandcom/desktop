#!/usr/bin/env bash
set -euo pipefail
openbox &
manager=$!
trap 'kill "$manager" 2>/dev/null || true' EXIT
for attempt in {1..50}; do
  if wmctrl -m >/dev/null 2>&1; then break; fi
  sleep 0.1
done
wmctrl -m
for width in 1280 860 1340; do
  build/linux/x64/release/bundle/hanasand_desktop &
  app=$!
  id=$(timeout 25 xdotool search --sync --all --onlyvisible --pid "$app" --name '^Hanasand$' | head -1)
  sleep 0.5
  geometry=$(xdotool getwindowgeometry --shell "$id")
  echo "$geometry"
  grep -qx "WIDTH=$width" <<< "$geometry"
  grep -qx "HEIGHT=720" <<< "$geometry"
  if [[ "$width" == 1280 ]]; then next=860; else next=1340; fi
  if [[ "$width" != "$next" ]]; then xdotool windowsize --sync "$id" "$next" 720; fi
  sleep 0.4
  wmctrl -i -c "$id"
  wait "$app"
done
