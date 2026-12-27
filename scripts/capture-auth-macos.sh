#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="${1:?output directory required}"
SWIFT_BIN="${HANASAND_SWIFT_BIN:-${ROOT_DIR}/.build/release/Hanasand}"
FLUTTER_APP="${HANASAND_FLUTTER_APP:-${ROOT_DIR}/flutter_desktop/build/macos/Build/Products/Release/hanasand_desktop.app}"
mkdir -p "${OUT_DIR}/swift" "${OUT_DIR}/flutter-macos"
WINDOW_ID_HELPER="${OUT_DIR}/find-window"
CLICK_POINT_HELPER="${OUT_DIR}/click-point"

cat >"${OUT_DIR}/find-window.swift" <<'SWIFT'
import CoreGraphics
import Foundation

let pid = Int(CommandLine.arguments.dropFirst().first ?? "")
let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
let matches = windows.compactMap { window -> (Int, Int)? in
    guard let id = window[kCGWindowNumber as String] as? Int,
          let process = window[kCGWindowOwnerPID as String] as? Int,
          let bounds = window[kCGWindowBounds as String] as? [String: Any],
          let width = bounds["Width"] as? Int,
          let height = bounds["Height"] as? Int,
          width > 300, height > 250 else { return nil }
    if let pid, process != pid { return nil }
    return (id, width * height)
}.sorted { $0.1 > $1.1 }
if let match = matches.first { print(match.0) }
SWIFT
mkdir -p "${OUT_DIR}/clang-module-cache"
swiftc -O -module-cache-path "${OUT_DIR}/clang-module-cache" \
  "${OUT_DIR}/find-window.swift" -o "${WINDOW_ID_HELPER}"

cat >"${OUT_DIR}/click-point.swift" <<'SWIFT'
import CoreGraphics
import Foundation

guard CommandLine.arguments.count == 3,
      let x = Double(CommandLine.arguments[1]),
      let y = Double(CommandLine.arguments[2]) else {
    fputs("usage: click-point <screen-x> <screen-y>\n", stderr)
    exit(2)
}
let point = CGPoint(x: x, y: y)
guard let source = CGEventSource(stateID: .combinedSessionState),
      let down = CGEvent(mouseEventSource: source, mouseType: .leftMouseDown,
                         mouseCursorPosition: point, mouseButton: .left),
      let up = CGEvent(mouseEventSource: source, mouseType: .leftMouseUp,
                       mouseCursorPosition: point, mouseButton: .left) else {
    fputs("could not create mouse events\n", stderr)
    exit(1)
}
down.post(tap: .cghidEventTap)
Thread.sleep(forTimeInterval: 0.08)
up.post(tap: .cghidEventTap)
SWIFT
swiftc -O -module-cache-path "${OUT_DIR}/clang-module-cache" \
  "${OUT_DIR}/click-point.swift" -o "${CLICK_POINT_HELPER}"

window_id() {
  "${WINDOW_ID_HELPER}" "${1:-}" 2>/dev/null
}

activate_and_size() {
  local pid="$1"
  osascript - "$pid" <<'OSA'
on run argv
  set targetPID to (item 1 of argv) as integer
  tell application "System Events"
    set targetProcess to first application process whose unix id is targetPID
    tell targetProcess
      set frontmost to true
      repeat 30 times
        if exists window 1 then exit repeat
        delay 0.2
      end repeat
      if exists window 1 then
        set position of window 1 to {40, 40}
        set size of window 1 to {1080, 752}
      end if
    end tell
  end tell
end run
OSA
}

click_accessible_button() {
  local pid="$1" name="$2"
  osascript - "$pid" "$name" <<'OSA'
on run argv
  set targetPID to (item 1 of argv) as integer
  set targetName to item 2 of argv
  tell application "System Events"
    set targetProcess to first application process whose unix id is targetPID
    set frontmost of targetProcess to true
    set lastError to "button was not exposed by Accessibility"
    repeat 6 times
      if exists window 1 of targetProcess then
        try
          -- SwiftUI often nests controls several containers below its top-level
          -- window. Looking only at `buttons of window 1` misses these controls
          -- even though VoiceOver exposes them to users.
          set candidateElements to entire contents of window 1 of targetProcess
          repeat with candidateButton in candidateElements
            set candidateName to ""
            set candidateDescription to ""
            set candidateRole to ""
            try
              set candidateRole to role of candidateButton
            end try
            if candidateRole is not "AXButton" then
              -- Some SwiftUI buttons are bridged as generic AX elements.
              -- Their accessible label is still authoritative, so inspect it.
              set candidateRole to ""
            end if
            try
              set candidateName to name of candidateButton
            end try
            try
              set candidateDescription to description of candidateButton
            end try
            ignoring case
              set matchesTarget to candidateName is targetName or candidateDescription is targetName
            end ignoring
            if matchesTarget and (candidateRole is "AXButton" or candidateName is not "" or candidateDescription is not "") then
              try
                perform action "AXPress" of candidateButton
                return
              on error actionError
                set lastError to actionError
              end try
              try
                click candidateButton
                return
              on error clickError
                set lastError to clickError
              end try
            end if
          end repeat
        on error lookupError
          set lastError to lookupError
        end try
      end if
      delay 0.2
    end repeat
  end tell
  error "Could not activate accessible button " & targetName & ": " & lastError
end run
OSA
}

activate_auth_button() {
  local pid="$1" owner="$2" name="$3" x="" y=""
  if click_accessible_button "${pid}" "${name}" >/dev/null 2>&1; then
    return 0
  fi
  # Some SwiftUI controls are missing from System Events' AX tree on hosted
  # macOS. Use the same fixed 1080x752 native window and click the measured
  # control center; no credentials or network requests are entered.
  activate_and_size "${pid}"
  case "${owner}:${name}" in
    "Swift Hanasand:Sign in") x=540; y=420 ;;
    "Swift Hanasand:Create an account") x=386; y=574 ;;
    "Swift Hanasand:Forgot password?") x=690; y=574 ;;
    "Flutter macOS:Sign in") x=540; y=383 ;;
    "Flutter macOS:Create an account") x=356; y=550 ;;
    "Flutter macOS:Forgot password?") x=724; y=550 ;;
    *) echo "No measured control fallback for auth action: ${name}" >&2; return 1 ;;
  esac
  "${CLICK_POINT_HELPER}" "$((40 + x))" "$((40 + y))"
  sleep 0.35
}

capture_state() {
  local owner="$1" pid="$2" path="$3"
  local id=""
  for _ in $(seq 1 40); do
    if ! kill -0 "${pid}" 2>/dev/null; then
      echo "${owner} exited before a window appeared" >&2
      return 1
    fi
    id="$(window_id "$pid" || true)"
    [[ -n "${id}" ]] && break
    sleep 0.25
  done
  [[ -n "${id}" ]] || { echo "No visible window for ${owner}" >&2; return 1; }
  activate_and_size "${pid}"
  sleep 0.5
  screencapture -x -o -l"${id}" "${path}"
  test -s "${path}"
}

capture_checked() {
  local owner="$1" pid="$2" path="$3" log="$4"
  if capture_state "${owner}" "${pid}" "${path}"; then
    return 0
  fi
  echo "Capture diagnostics for ${owner} (pid ${pid}):" >&2
  ps -p "${pid}" -o pid=,stat=,command= >&2 || true
  if [[ -s "${log}" ]]; then
    cat "${log}" >&2
  else
    echo "Application log is empty." >&2
  fi
  return 1
}

launch_app() {
  local app_bin="$1" log="$2" pid=""
  if [[ "${app_bin}" == */Contents/MacOS/* ]]; then
    local app_bundle="${app_bin%%/Contents/MacOS/*}"
    if ! open -n "${app_bundle}" >/dev/null 2>"${log}"; then
      echo "LaunchServices could not open Flutter macOS app: ${app_bundle}" >&2
      return 1
    fi
    for _ in $(seq 1 40); do
      pid="$(osascript -e 'tell application "System Events" to get unix id of first application process whose bundle identifier is "com.hanasand.hanasandDesktop"' 2>/dev/null || true)"
      if [[ "${pid}" =~ ^[0-9]+$ ]] && kill -0 "${pid}" 2>/dev/null; then
        CAPTURE_PID="${pid}"
        return 0
      fi
      pid=""
      sleep 0.25
    done
    echo "Could not find launched Flutter macOS process" >&2
    return 1
  fi
  "${app_bin}" >"${log}" 2>&1 &
  CAPTURE_PID="$!"
}

capture_three_states() {
  local app_bin="$1" owner="$2" out="$3"
  local pid=""
  local log="${out}/application.log"
  : >"${log}"
  launch_app "${app_bin}" "${log}"
  pid="${CAPTURE_PID}"
  capture_checked "${owner}" "${pid}" "${out}/sign-in.png" "${log}"
  # Click the named primary action; an empty form only shows local validation.
  activate_auth_button "${pid}" "${owner}" "Sign in"
  sleep 0.5
  capture_checked "${owner}" "${pid}" "${out}/sign-in-empty-error.png" "${log}"
  kill "${pid}" >/dev/null 2>&1 || true
  wait "${pid}" >/dev/null 2>&1 || true

  : >"${log}"
  launch_app "${app_bin}" "${log}"
  pid="${CAPTURE_PID}"
  activate_auth_button "${pid}" "${owner}" "Create an account"
  sleep 0.8
  capture_checked "${owner}" "${pid}" "${out}/sign-up.png" "${log}"
  kill "${pid}" >/dev/null 2>&1 || true
  wait "${pid}" >/dev/null 2>&1 || true

  : >"${log}"
  launch_app "${app_bin}" "${log}"
  pid="${CAPTURE_PID}"
  activate_auth_button "${pid}" "${owner}" "Forgot password?"
  sleep 0.8
  capture_checked "${owner}" "${pid}" "${out}/recovery-code.png" "${log}"
  kill "${pid}" >/dev/null 2>&1 || true
  wait "${pid}" >/dev/null 2>&1 || true

  for state in sign-in-empty-error sign-up recovery-code; do
    if cmp -s "${out}/sign-in.png" "${out}/${state}.png"; then
      echo "Swift/Flutter auth capture did not reach ${state}" >&2
      return 1
    fi
  done
}

if [[ ! -x "${SWIFT_BIN}" ]]; then
  SWIFT_BIN="$(find "${ROOT_DIR}/.build" -path '*/release/Hanasand' -type f -perm -111 -print -quit)"
fi
test -x "${SWIFT_BIN}"
test -d "${FLUTTER_APP}"
capture_three_states "${SWIFT_BIN}" "Swift Hanasand" "${OUT_DIR}/swift"
capture_three_states "${FLUTTER_APP}/Contents/MacOS/hanasand_desktop" "Flutter macOS" "${OUT_DIR}/flutter-macos"

cat >"${OUT_DIR}/manifest.json" <<JSON
{
  "capture_surface": "native application window",
  "logical_window_size": {"width": 1080, "height": 752},
  "states": ["sign-in", "sign-in-empty-error", "sign-up", "recovery-code"],
  "images": [
    "swift/sign-in.png", "flutter-macos/sign-in.png",
    "swift/sign-in-empty-error.png", "flutter-macos/sign-in-empty-error.png",
    "swift/sign-up.png", "flutter-macos/sign-up.png",
    "swift/recovery-code.png", "flutter-macos/recovery-code.png"
  ]
}
JSON
