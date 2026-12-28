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
  # Flutter can briefly expose a native host window while replacing its
  # initial surface. Pick only a live, visible Hanasand window owned by this
  # process, and require the same geometry twice before driving it.
  id=''
  previous_id=''
  previous_geometry=''
  for attempt in {1..100}; do
    candidates=$(xdotool search --onlyvisible --pid "$app" --name '^Hanasand$' 2>/dev/null || true)
    for candidate in $candidates; do
      name=$(xdotool getwindowname "$candidate" 2>/dev/null || true)
      pid=$(xdotool getwindowpid "$candidate" 2>/dev/null || true)
      geometry=$(xdotool getwindowgeometry --shell "$candidate" 2>/dev/null || true)
      if [[ "$name" != 'Hanasand' || "$pid" != "$app" || -z "$geometry" ]]; then
        continue
      fi
      if [[ "$candidate" == "$previous_id" && "$geometry" == "$previous_geometry" ]]; then
        id=$candidate
        break 2
      fi
      previous_id=$candidate
      previous_geometry=$geometry
    done
    sleep 0.1
  done
  if [[ -z "$id" ]]; then
    echo "Could not find a stable Hanasand window for process $app" >&2
    wmctrl -lpG || true
    exit 1
  fi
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
