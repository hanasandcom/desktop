#!/usr/bin/env bash
set -euo pipefail

APP="${HANASAND_FLUTTER_BIN:-$PWD/build/linux/x64/release/bundle/hanasand_desktop}"
OUT="${1:?output directory required}"
mkdir -p "${OUT}"
export XDG_CONFIG_HOME="$(mktemp -d)"
export XDG_DATA_HOME="$(mktemp -d)"
openbox >/dev/null 2>&1 &
WM_PID="$!"
for _ in $(seq 1 100); do
  if wmctrl -m >/dev/null 2>&1 && wmctrl -l >/dev/null 2>&1; then break; fi
  if ! kill -0 "${WM_PID}" >/dev/null 2>&1; then
    echo "Openbox exited before it became ready" >&2
    exit 1
  fi
  sleep 0.15
done
wmctrl -m >/dev/null 2>&1 && wmctrl -l >/dev/null 2>&1 || {
  echo "Openbox did not publish its EWMH window-manager state" >&2
  exit 1
}
cleanup() {
  if [[ -n "${APP_PID:-}" ]]; then kill "${APP_PID}" >/dev/null 2>&1 || true; fi
  kill "${WM_PID}" >/dev/null 2>&1 || true
  rm -rf "${XDG_CONFIG_HOME}" "${XDG_DATA_HOME}"
}
trap cleanup EXIT

start_app() {
  "${APP}" >/dev/null 2>&1 &
  APP_PID="$!"
  for _ in $(seq 1 100); do
    WINDOW_ID="$(wmctrl -lp | awk 'tolower($0) ~ /hanasand/ {print $1; exit}')"
    if [[ -n "${WINDOW_ID}" ]]; then
      wmctrl -ir "${WINDOW_ID}" -b remove,maximized_vert,maximized_horz || true
      # Match the full outer-window capture size used by the Swift, macOS and
      # Windows captures. Openbox adds 2 px horizontally and 25 px vertically.
      wmctrl -ir "${WINDOW_ID}" -e 0,40,40,858,775
      xdotool windowactivate --sync "${WINDOW_ID}"
      sleep 1
      return 0
    fi
    sleep 0.2
  done
  echo "Hanasand window did not appear" >&2
  return 1
}
capture() {
  local name="$1"
  local extents geometry left right top bottom window_x window_y width height
  extents="$(xprop -id "${WINDOW_ID}" _NET_FRAME_EXTENTS)"
  read -r left right top bottom <<<"$(sed -nE \
    's/.*= ([0-9]+), ([0-9]+), ([0-9]+), ([0-9]+).*/\1 \2 \3 \4/p' \
    <<<"${extents}")"
  if [[ -z "${left:-}" || -z "${right:-}" || -z "${top:-}" || -z "${bottom:-}" ]]; then
    echo "The window manager did not report native frame extents for ${WINDOW_ID}: ${extents}" >&2
    return 1
  fi
  geometry="$(xdotool getwindowgeometry --shell "${WINDOW_ID}")"
  read -r window_x window_y width height <<<"$(awk -F= '
    /^X=/ { x = $2 }
    /^Y=/ { y = $2 }
    /^WIDTH=/ { w = $2 }
    /^HEIGHT=/ { h = $2 }
    END { print x, y, w, h }
  ' <<<"${geometry}")"
  local frame_x=$((window_x - left))
  local frame_y=$((window_y - top))
  local frame_width=$((width + left + right))
  local frame_height=$((height + top + bottom))
  printf 'CAPTURE_GEOMETRY state=%s client=%sx%s+%s+%s frame=%sx%s+%s+%s extents=%s,%s,%s,%s\n' \
    "${name}" "${width}" "${height}" "${window_x}" "${window_y}" \
    "${frame_width}" "${frame_height}" "${frame_x}" "${frame_y}" \
    "${left}" "${right}" "${top}" "${bottom}"
  import -window root -crop "${frame_width}x${frame_height}+${frame_x}+${frame_y}" \
    +repage "${OUT}/${name}.png"
  local captured
  captured="$(identify -format '%wx%h' "${OUT}/${name}.png")"
  [[ "${captured}" == "${frame_width}x${frame_height}" ]] || {
    echo "Unexpected native-window capture size: ${captured}" >&2
    return 1
  }
  test -s "${OUT}/${name}.png"
}
stop_app() {
  kill "${APP_PID}" >/dev/null 2>&1 || true
  wait "${APP_PID}" >/dev/null 2>&1 || true
  APP_PID=""
  WINDOW_ID=""
}

start_app
capture sign-in
xdotool key --clearmodifiers Tab Tab Return
sleep 0.5
capture sign-in-empty-error
stop_app

start_app
xdotool key --clearmodifiers Tab Tab Tab Tab Tab Return
sleep 1
capture sign-up
stop_app

start_app
xdotool key --clearmodifiers Tab Tab Tab Tab Tab Tab Return
sleep 1
capture recovery-code
stop_app

cat >"${OUT}/manifest.json" <<JSON
{"capture_surface":"native application window including WM frame","capture_size":{"width":860,"height":800},"client_size":{"width":858,"height":775},"states":["sign-in","sign-in-empty-error","sign-up","recovery-code"]}
JSON
