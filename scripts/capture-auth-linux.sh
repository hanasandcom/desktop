#!/usr/bin/env bash
set -euo pipefail

APP="${HANASAND_FLUTTER_BIN:-$PWD/build/linux/x64/release/bundle/hanasand_desktop}"
OUT="${1:?output directory required}"
WIDTH="${2:-1080}"
HEIGHT="${3:-752}"
# The auth surface is vertically centered and adds a capped top inset; its
# controls do not scale linearly with window height. Preserve the measured
# 752-point coordinates and translate them by the actual centering delta.
layout_y() {
  awk -v value="$1" -v height="${HEIGHT}" 'BEGIN {
    baseInset = (752 - 600); if (baseInset > 152) baseInset = 152; baseInset *= .87;
    inset = (height - 600); if (inset < 0) inset = 0; if (inset > 152) inset = 152; inset *= .87;
    printf "%d", value + (height - 752 + inset - baseInset) / 2;
  }'
}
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
  local review_route=""
  local arg
  for arg in "$@"; do
    if [[ "${arg}" == --hanasand-review-route=* ]]; then
      review_route="${arg#--hanasand-review-route=}"
    fi
  done
  local app_log="${OUT}/${review_route:-signed-out}-application.log"
  local scroll_log="${OUT}/${review_route}-scroll-timings.log"
  HANASAND_REVIEW_ROUTE="${review_route}" \
    HANASAND_REVIEW_SCROLL_LOG="${scroll_log}" \
    "${APP}" "$@" >"${app_log}" 2>&1 &
  APP_PID="$!"
  for _ in $(seq 1 100); do
    WINDOW_ID="$(wmctrl -lp | awk 'tolower($0) ~ /hanasand/ {print $1; exit}')"
    if [[ -n "${WINDOW_ID}" ]]; then
      wmctrl -ir "${WINDOW_ID}" -b remove,maximized_vert,maximized_horz || true
      # Match Swift's minimum app window as rendered by the macOS capture runner.
      wmctrl -ir "${WINDOW_ID}" -e "0,40,40,${WIDTH},${HEIGHT}"
      xdotool windowactivate --sync "${WINDOW_ID}"
      sleep 1
      return 0
    fi
    sleep 0.2
  done
  echo "Hanasand window did not appear" >&2
  return 1
}

report_scroll_timings() {
  local route="$1"
  local log="${OUT}/${route}-scroll-timings.log"
  local timing="" label="${route^^}"
  label="${label//-/_}"
  timing="$(grep 'VISUAL_SCROLL_FRAME_TIMINGS ' "${log}" | tail -n 1 || true)"
  if [[ -z "${timing}" ]]; then
    echo "Scroll timing probe did not record frames for ${route} (${log})" >&2
    return 1
  fi
  [[ "${timing}" =~ frames=[1-9][0-9]* ]] || {
    echo "Scroll timing probe saw no rendered frames for ${route}: ${timing}" >&2
    return 1
  }
  printf 'NATIVE_%s %s\n' "${label}" "${timing}"
}
capture() {
  local name="$1"
  local geometry window_x window_y width height
  geometry="$(xdotool getwindowgeometry --shell "${WINDOW_ID}")"
  read -r window_x window_y width height <<<"$(awk -F= '
    /^X=/ { x = $2 }
    /^Y=/ { y = $2 }
    /^WIDTH=/ { w = $2 }
    /^HEIGHT=/ { h = $2 }
    END { print x, y, w, h }
  ' <<<"${geometry}")"
  printf 'CAPTURE_GEOMETRY state=%s client=%sx%s+%s+%s\n' \
    "${name}" "${width}" "${height}" "${window_x}" "${window_y}"
  import -window "${WINDOW_ID}" "${OUT}/${name}.png"
  local captured
  captured="$(identify -format '%wx%h' "${OUT}/${name}.png")"
  [[ "${captured}" == "${WIDTH}x${HEIGHT}" ]] || {
    echo "Unexpected native-window capture size: ${captured}; expected ${WIDTH}x${HEIGHT}" >&2
    return 1
  }
  [[ "${captured}" == "${width}x${height}" ]] || {
    echo "Unexpected native-window capture size: ${captured}" >&2
    return 1
  }
  test -s "${OUT}/${name}.png"
}
click_window_point() {
  local x="$1" y="$2"
  xdotool windowactivate --sync "${WINDOW_ID}"
  xdotool mousemove --window "${WINDOW_ID}" "${x}" "${y}" click 1
}
wheel_window_point() {
  local x="$1" y="$2" button="$3" count="${4:-12}"
  xdotool windowactivate --sync "${WINDOW_ID}"
  xdotool mousemove --window "${WINDOW_ID}" "${x}" "${y}"
  xdotool click --repeat "${count}" --delay 25 "${button}"
}
stop_app() {
  kill "${APP_PID}" >/dev/null 2>&1 || true
  wait "${APP_PID}" >/dev/null 2>&1 || true
  APP_PID=""
  WINDOW_ID=""
}

start_app
capture sign-in
# The globe is centered in the signed-out footer. Capture the actual popup,
# not a widget fixture, at each requested logical viewport.
click_window_point "$((WIDTH / 2))" "$(layout_y 692)"
sleep 0.35
capture language-menu
menu_delta="$(compare -metric AE -crop "220x140+$((WIDTH / 2 - 110))+$(layout_y 550)" \
  "${OUT}/sign-in.png" "${OUT}/language-menu.png" null: 2>&1 || true)"
awk -v value="${menu_delta}" 'BEGIN { exit !((value + 0) > 500) }' || {
  echo "Language popup did not visibly open (changed pixels: ${menu_delta})" >&2
  exit 1
}
xdotool key Escape
sleep 0.15
click_window_point "$((WIDTH / 2))" "$(layout_y 323)"
xdotool key --clearmodifiers Tab Tab Return
sleep 0.5
capture sign-in-empty-error
stop_app

start_app
# Use the account icon instead of tab-order assumptions; platform focus order
# differs and the old sequence opened SSO on Linux while claiming signup.
click_window_point "$((WIDTH / 2 - 184))" "$(layout_y 614)"
sleep 0.5
capture sign-up
stop_app

start_app
click_window_point "$((WIDTH / 2 + 184))" "$(layout_y 614)"
sleep 0.5
capture recovery-code
stop_app

for state in sign-up recovery-code; do
  changed="$(compare -metric AE "${OUT}/sign-in.png" "${OUT}/${state}.png" null: 2>&1 || true)"
  awk -v value="${changed}" 'BEGIN { exit !((value + 0) > 1000) }' || {
    echo "${state} capture did not visibly differ from sign-in (changed pixels: ${changed})" >&2
    exit 1
  }
  printf 'AUTH_STATE_CHANGED_PIXELS state=%s pixels=%s\n' "${state}" "${changed}"
done

for state in \
  top-chat top-mail top-shared-album top-file-preview top-gallery gallery-recent gallery-images gallery-favorites gallery-videos gallery-trash gallery-no-matches gallery-loading top-infra top-overview sidebar-search-empty sidebar-search-mail \
  top-workspace top-updates top-control top-explore top-team top-org-settings \
  top-repositories top-projects top-support top-notes top-documents top-cases top-findings \
  top-logs top-articles top-help top-activity top-api-reference top-status top-ai-metrics top-rate-limits top-traffic top-traffic-loaded \
  top-settings top-subscription subscription-active subscription-analytics subscription-weekly; do
  start_app "--hanasand-review-route=${state}"
  xdotool mousemove --window "${WINDOW_ID}" 3 3
  if [[ "${state}" == gallery-* || "${state}" == top-traffic-loaded ]]; then sleep 0.9; else sleep 0.35; fi
  capture "${state}"
  changed="$(compare -metric AE "${OUT}/sign-in.png" "${OUT}/${state}.png" null: 2>&1 || true)"
  awk -v value="${changed}" 'BEGIN { exit !((value + 0) > 1000) }' || {
    echo "Top-level destination did not visibly open: ${state} (changed pixels: ${changed})" >&2
    exit 1
  }
  printf 'TOP_LEVEL_DESTINATION_CHANGED_PIXELS state=%s pixels=%s\n' "${state}" "${changed}"
  stop_app
done

for state in shared-album file-preview help service-status; do
  start_app "--hanasand-review-route=${state}"
  sleep 0.7
  capture "${state}"
  changed="$(compare -metric AE "${OUT}/sign-in.png" "${OUT}/${state}.png" null: 2>&1 || true)"
  awk -v value="${changed}" 'BEGIN { exit !((value + 0) > 1000) }' || {
    echo "${state} review route did not visibly open (changed pixels: ${changed})" >&2
    exit 1
  }
  printf 'PUBLIC_REVIEW_STATE_CHANGED_PIXELS state=%s pixels=%s\n' "${state}" "${changed}"
  stop_app
done

start_app "--hanasand-review-route=gallery-scrolled"
xdotool mousemove --window "${WINDOW_ID}" 3 3
sleep 0.9
capture gallery-scrolled
changed="$(compare -metric AE "${OUT}/top-gallery.png" "${OUT}/gallery-scrolled.png" null: 2>&1 || true)"
awk -v value="${changed}" 'BEGIN { exit !((value + 0) > 1000) }' || {
  echo "Automatically paginated Gallery state did not differ from the initial viewport (changed pixels: ${changed})" >&2
  exit 1
}
printf 'GALLERY_AUTO_PAGINATION_CHANGED_PIXELS platform=linux pixels=%s\n' "${changed}"
stop_app

# Exercise actual wheel input rather than a route-provided initial offset.
for surface in sidebar-wheel sidebar-help-wheel history-wheel; do
  start_app "--hanasand-review-route=${surface}"
  sleep 0.7
  capture "${surface}-before"
  wheel_window_point 150 420 5 3
  sleep 1.5
  capture "${surface}"
  sidebar_width="$(( WIDTH < 360 ? WIDTH : 360 ))"
  sidebar_height="$(( HEIGHT > 180 ? HEIGHT - 180 : HEIGHT ))"
  changed="$(compare -metric AE -crop "${sidebar_width}x${sidebar_height}+0+90" \
    "${OUT}/${surface}-before.png" "${OUT}/${surface}.png" null: 2>&1 || true)"
  awk -v value="${changed}" 'BEGIN { exit !((value + 0) > 500) }' || {
    echo "Native wheel input did not move the sidebar (changed pixels: ${changed})" >&2
    exit 1
  }
  printf 'NATIVE_WHEEL_SCROLL_PASS surface=%s platform=linux changed_pixels=%s\n' "${surface}" "${changed}"
  # Reverse direction for the warm pass. The first burst can reach the end
  # of a short sidebar even though the initial view showed scroll overflow.
  wheel_window_point 150 420 4 3
  sleep 1.5
  capture "${surface}-warm"
  warm_changed="$(compare -metric AE -crop "${sidebar_width}x${sidebar_height}+0+90" \
    "${OUT}/${surface}.png" "${OUT}/${surface}-warm.png" null: 2>&1 || true)"
  awk -v value="${warm_changed}" 'BEGIN { exit !((value + 0) > 500) }' || {
    echo "Warm native wheel input did not move the sidebar (changed pixels: ${warm_changed})" >&2
    exit 1
  }
  printf 'NATIVE_WARM_WHEEL_SCROLL_PASS surface=%s platform=linux changed_pixels=%s\n' "${surface}" "${warm_changed}"
  report_scroll_timings "${surface}"
  stop_app
done

start_app "--hanasand-review-route=top-help"
sleep 0.7
capture content-wheel-before
wheel_window_point "$(( WIDTH * 2 / 3 ))" "$(( HEIGHT / 2 ))" 5 3
sleep 1.5
capture content-wheel
content_left=360
content_width="$(( WIDTH - content_left ))"
content_height="$(( HEIGHT > 180 ? HEIGHT - 180 : HEIGHT ))"
changed="$(compare -metric AE -crop "${content_width}x${content_height}+${content_left}+90" \
  "${OUT}/content-wheel-before.png" "${OUT}/content-wheel.png" null: 2>&1 || true)"
awk -v value="${changed}" 'BEGIN { exit !((value + 0) > 500) }' || {
  echo "Native wheel input did not move page content (changed pixels: ${changed})" >&2
  exit 1
}
printf 'NATIVE_WHEEL_SCROLL_PASS surface=content platform=linux changed_pixels=%s\n' "${changed}"
# Reverse direction for the warm pass to guarantee live movement after the
# first gesture, even when it reached a scroll boundary.
wheel_window_point "$(( WIDTH * 2 / 3 ))" "$(( HEIGHT / 2 ))" 4 3
sleep 1.5
capture content-wheel-warm
warm_changed="$(compare -metric AE -crop "${content_width}x${content_height}+${content_left}+90" \
  "${OUT}/content-wheel.png" "${OUT}/content-wheel-warm.png" null: 2>&1 || true)"
awk -v value="${warm_changed}" 'BEGIN { exit !((value + 0) > 500) }' || {
  echo "Warm native wheel input did not move page content (changed pixels: ${warm_changed})" >&2
  exit 1
}
printf 'NATIVE_WARM_WHEEL_SCROLL_PASS surface=content platform=linux changed_pixels=%s\n' "${warm_changed}"
report_scroll_timings top-help
stop_app

start_app "--hanasand-review-route=gallery-wheel"
sleep 0.7
capture gallery-wheel-before
wheel_window_point "$(( WIDTH * 2 / 3 ))" "$(( HEIGHT / 2 ))" 5 3
sleep 1.5
capture gallery-wheel
content_left=360
content_width="$(( WIDTH - content_left ))"
content_height="$(( HEIGHT > 180 ? HEIGHT - 180 : HEIGHT ))"
changed="$(compare -metric AE -crop "${content_width}x${content_height}+${content_left}+90" \
  "${OUT}/gallery-wheel-before.png" "${OUT}/gallery-wheel.png" null: 2>&1 || true)"
awk -v value="${changed}" 'BEGIN { exit !((value + 0) > 500) }' || {
  echo "Gallery wheel input did not move the photo timeline (changed pixels: ${changed})" >&2
  exit 1
}
printf 'NATIVE_WHEEL_SCROLL_PASS surface=gallery platform=linux changed_pixels=%s\n' "${changed}"
# Reverse direction for the warm pass so it measures live scrolling, not a
# correctly stationary list at the edge reached by the first burst.
wheel_window_point "$(( WIDTH * 2 / 3 ))" "$(( HEIGHT / 2 ))" 4 3
sleep 1.5
capture gallery-wheel-warm
warm_changed="$(compare -metric AE -crop "${content_width}x${content_height}+${content_left}+90" \
  "${OUT}/gallery-wheel.png" "${OUT}/gallery-wheel-warm.png" null: 2>&1 || true)"
awk -v value="${warm_changed}" 'BEGIN { exit !((value + 0) > 500) }' || {
  echo "Warm Gallery wheel input did not move the photo timeline (changed pixels: ${warm_changed})" >&2
  exit 1
}
printf 'NATIVE_WARM_WHEEL_SCROLL_PASS surface=gallery platform=linux direction=reverse changed_pixels=%s\n' "${warm_changed}"
report_scroll_timings gallery-wheel
stop_app

start_app "--hanasand-review-route=vm-inventory"
sleep 0.7
capture vm-inventory
changed="$(compare -metric AE "${OUT}/service-status.png" "${OUT}/vm-inventory.png" null: 2>&1 || true)"
awk -v value="${changed}" 'BEGIN { exit !((value + 0) > 1000) }' || {
  echo "VM inventory review route did not visibly open (changed pixels: ${changed})" >&2
  exit 1
}
printf 'SIGNED_IN_REVIEW_STATE_CHANGED_PIXELS state=vm-inventory pixels=%s\n' "${changed}"
stop_app

start_app "--hanasand-review-route=vm-inventory-scrolled"
sleep 0.7
capture vm-inventory-scrolled
changed="$(compare -metric AE "${OUT}/vm-inventory.png" "${OUT}/vm-inventory-scrolled.png" null: 2>&1 || true)"
awk -v value="${changed}" 'BEGIN { exit !((value + 0) > 1000) }' || {
  echo "Scrolled VM inventory review state did not visibly change (changed pixels: ${changed})" >&2
  exit 1
}
printf 'SIGNED_IN_REVIEW_STATE_CHANGED_PIXELS state=vm-inventory-scrolled pixels=%s\n' "${changed}"
stop_app

start_app "--hanasand-review-route=chat-vm-targets"
sleep 0.7
capture chat-vm-targets
changed="$(compare -metric AE "${OUT}/vm-inventory.png" "${OUT}/chat-vm-targets.png" null: 2>&1 || true)"
awk -v value="${changed}" 'BEGIN { exit !((value + 0) > 1000) }' || {
  echo "VM target list review route did not visibly open (changed pixels: ${changed})" >&2
  exit 1
}
printf 'SIGNED_IN_REVIEW_STATE_CHANGED_PIXELS state=chat-vm-targets pixels=%s\n' "${changed}"
stop_app

start_app "--hanasand-review-route=chat-vm-targets-scrolled"
sleep 0.7
capture chat-vm-targets-scrolled
changed="$(compare -metric AE "${OUT}/chat-vm-targets.png" "${OUT}/chat-vm-targets-scrolled.png" null: 2>&1 || true)"
awk -v value="${changed}" 'BEGIN { exit !((value + 0) > 1000) }' || {
  echo "Scrolled VM target review state did not visibly change (changed pixels: ${changed})" >&2
  exit 1
}
printf 'SIGNED_IN_REVIEW_STATE_CHANGED_PIXELS state=chat-vm-targets-scrolled pixels=%s\n' "${changed}"
stop_app

cat >"${OUT}/manifest.json" <<JSON
{"capture_surface":"native application canvas","capture_size":{"width":${WIDTH},"height":${HEIGHT}},"states":["sign-in","language-menu","sign-in-empty-error","sign-up","recovery-code","top-chat","top-mail","top-shared-album","top-file-preview","top-gallery","gallery-scrolled","gallery-recent","gallery-images","gallery-favorites","gallery-videos","gallery-trash","gallery-no-matches","gallery-loading","top-infra","top-overview","sidebar-search-empty","sidebar-search-mail","top-workspace","top-updates","top-control","top-explore","top-team","top-org-settings","top-repositories","top-projects","top-support","top-notes","top-documents","top-cases","top-findings","top-logs","top-articles","top-help","top-activity","top-api-reference","top-status","top-ai-metrics","top-rate-limits","top-traffic","top-traffic-loaded","top-settings","top-subscription","subscription-active","subscription-analytics","subscription-weekly","shared-album","file-preview","help","service-status","sidebar-wheel","sidebar-help-wheel","history-wheel-before","history-wheel","content-wheel","vm-inventory","vm-inventory-scrolled","chat-vm-targets","chat-vm-targets-scrolled"],"state_notes":{"language-menu":"The Swift signed-out screen has no language popup; the Flutter popup is a user-requested signed-out control.","shared-album":"Empty public album link entry; no token or private media supplied.","file-preview":"Empty public file link entry; no private file ID supplied.","help":"Actual Help page in the native application, launched with an isolated local visual-review fixture.","service-status":"Public read-only service status view; content may change between captures.","top-ai-metrics":"Authenticated AI Metrics page; local fixture has no model data and no prompt is sent.","top-rate-limits":"Authenticated Rate Limits page; deterministic local response fixture only. Controls are read-only in this candidate.","top-traffic":"Authenticated Traffic overview in its deterministic unloaded visual-review state; production fetches authenticated domains, metrics, and recent records.","top-traffic-loaded":"Authenticated Traffic overview with deterministic local domain, metric, and request-record fixtures; no production data or mutations.","top-overview":"Synthetic local overview data is shared by the Swift and Flutter review fixtures; no account data or live writes are used.","sidebar-wheel":"Native wheel test in the Flutter visual fixture with every sidebar category expanded so the list must overflow; pixel changes are checked only in the sidebar region.","sidebar-help-wheel":"Native wheel test over the navigation sidebar with Help open; every Flutter sidebar category is expanded so the list must overflow.","content-wheel":"After native wheel events over the long Help page; pixel changes are checked only in page content.","gallery-scrolled":"Synthetic local photo fixture; scrolling to the older end requests page two automatically without a load-more control.","vm-inventory":"Authenticated VM inventory opening view; deterministic local review fixture only.","vm-inventory-scrolled":"Authenticated VM inventory after scrolling to later rows; deterministic local review fixture only.","chat-vm-targets":"First five VM targets, with a visible scrollbar and power controls disabled in the local review fixture.","chat-vm-targets-scrolled":"The second page of the VM target list, positioned at target six by a deterministic local review fixture; no account or VM was contacted."}}
JSON
