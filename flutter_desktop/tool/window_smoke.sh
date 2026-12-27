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
  if [[ "$width" == 1280 ]]; then
    xmessage -title CaptureShortcutFixture "Synthetic capture test display" &
    fixture=$!
    fixture_id=$(timeout 10 xdotool search --sync --onlyvisible --name '^CaptureShortcutFixture$' | head -1)
    xdotool windowactivate --sync "$fixture_id"
    # Let the activated window settle before sending the global accelerator.
    sleep 1.2
    xdotool mousemove 500 400 key ctrl+shift+s
    echo "CAPTURE_SHORTCUT_SENT window=$id fixture=$fixture_id"

    # The app window covers the entire Xvfb display when capture opens.
    for attempt in {1..100}; do
      state=$(xprop -id "$id" _NET_WM_STATE)
      if [[ "$state" == *"_NET_WM_STATE_FULLSCREEN"* ]]; then break; fi
      sleep 0.1
    done
    echo "CAPTURE_OPEN_STATE=$state"
    geometry=$(xdotool getwindowgeometry --shell "$id")
    echo "CAPTURE_OPEN_GEOMETRY=$geometry"
    [[ "$state" == *"_NET_WM_STATE_FULLSCREEN"* ]]
    grep -qx "WIDTH=1600" <<< "$geometry"
    grep -qx "HEIGHT=1000" <<< "$geometry"
    xdotool windowactivate --sync "$id"
    echo "CAPTURE_ESCAPE_ACTIVE_WINDOW=$(xdotool getactivewindow)"
    xdotool key Escape
    for attempt in {1..100}; do
      state=$(xprop -id "$id" _NET_WM_STATE)
      geometry=$(xdotool getwindowgeometry --shell "$id")
      if [[ "$state" != *"_NET_WM_STATE_FULLSCREEN"* ]] &&
         grep -qx "WIDTH=1280" <<< "$geometry"; then break; fi
      sleep 0.1
    done
    echo "CAPTURE_RESTORE_STATE=$state"
    echo "CAPTURE_RESTORE_GEOMETRY=$geometry"
    [[ "$state" != *"_NET_WM_STATE_FULLSCREEN"* ]]
    grep -qx "WIDTH=1280" <<< "$geometry"
    grep -qx "HEIGHT=720" <<< "$geometry"
    kill "$fixture"
    wait "$fixture" || true
    next=860
  else
    next=1340
  fi
  if [[ "$width" != "$next" ]]; then xdotool windowsize --sync "$id" "$next" 720; fi
  sleep 0.4
  wmctrl -i -c "$id"
  wait "$app"
done
