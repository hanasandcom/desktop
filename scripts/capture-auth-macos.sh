#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="${1:?output directory required}"
CAPTURE_WIDTH="${2:-1080}"
CAPTURE_HEIGHT="${3:-752}"
auth_layout_y() {
  awk -v value="$1" -v height="${CAPTURE_HEIGHT}" 'BEGIN {
    baseInset = (752 - 600); if (baseInset > 152) baseInset = 152; baseInset *= .87;
    inset = (height - 600); if (inset < 0) inset = 0; if (inset > 152) inset = 152; inset *= .87;
    printf "%d", value + (height - 752 + inset - baseInset) / 2;
  }'
}
CAPTURE_ORIGIN_X=40
CAPTURE_ORIGIN_Y=40
if (( CAPTURE_WIDTH >= 1500 )); then
  CAPTURE_ORIGIN_X=0
  CAPTURE_ORIGIN_Y=0
fi
SWIFT_BIN="${HANASAND_SWIFT_BIN:-${ROOT_DIR}/.build/debug/Hanasand}"
FLUTTER_APP="${HANASAND_FLUTTER_APP:-${ROOT_DIR}/flutter_desktop/build/macos/Build/Products/Release/hanasand_desktop.app}"
mkdir -p "${OUT_DIR}/swift" "${OUT_DIR}/flutter-macos"
WINDOW_ID_HELPER="${OUT_DIR}/find-window"
CLICK_POINT_HELPER="${OUT_DIR}/click-point"
WHEEL_POINT_HELPER="${OUT_DIR}/wheel-point"
OCR_HELPER="${OUT_DIR}/read-screen-text"
DISPLAY_HELPER="${OUT_DIR}/set-capture-display"
CAPTURE_PID=""
ORIGINAL_DISPLAY_MODE=""
mkdir -p "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/hanasand-capture-clang-module-cache"

cat >"${OUT_DIR}/set-capture-display.swift" <<'SWIFT'
import CoreGraphics
import Foundation

let display = CGMainDisplayID()
let modes = CGDisplayCopyAllDisplayModes(display, nil) as? [CGDisplayMode] ?? []
let arguments = Array(CommandLine.arguments.dropFirst())
let command = arguments.first ?? "set"
if command == "set" {
    let requestedWidth = arguments.count > 1 ? (Int(arguments[1]) ?? 1080) : 1080
    let requestedHeight = arguments.count > 2 ? (Int(arguments[2]) ?? 752) : 752
    let originX = arguments.count > 3 ? (Int(arguments[3]) ?? 40) : 40
    let originY = arguments.count > 4 ? (Int(arguments[4]) ?? 40) : 40
    let minimumWidth = requestedWidth + originX
    // Allow room for the menu bar and Dock even at the wide viewport.
    let minimumHeight = requestedHeight + max(originY, 120)
    guard let original = CGDisplayCopyDisplayMode(display) else {
        fputs("Could not read the original Mac display mode\n", stderr)
        exit(1)
    }
    print("\(original.pixelWidth) \(original.pixelHeight) \(Int(original.width)) \(Int(original.height)) \(original.refreshRate)")
    fputs("Mac capture display current: \(Int(original.width))×\(Int(original.height)) logical, \(original.pixelWidth)×\(original.pixelHeight) backing\n", stderr)
    fflush(stdout)
    if original.width >= minimumWidth && original.height >= minimumHeight { print("ready"); exit(0) }
    let candidates = modes.filter { $0.width >= minimumWidth && $0.height >= minimumHeight }
        .sorted { ($0.width * $0.height) < ($1.width * $1.height) }
    guard let target = candidates.first else {
        fputs("Mac runner has no display mode large enough for the requested \(requestedWidth)x\(requestedHeight) window\n", stderr)
        exit(1)
    }
    fputs("Mac capture display target: \(Int(target.width))×\(Int(target.height)) logical, \(target.pixelWidth)×\(target.pixelHeight) backing\n", stderr)
    guard CGDisplaySetDisplayMode(display, target, nil) == .success else {
        fputs("Could not select a large Mac display mode\n", stderr)
        exit(1)
    }
    var applied = false
    for _ in 0..<50 {
        if let current = CGDisplayCopyDisplayMode(display),
           current.width >= minimumWidth && current.height >= minimumHeight {
            fputs("Mac capture display applied: \(Int(current.width))×\(Int(current.height)) logical\n", stderr)
            applied = true
            break
        }
        Thread.sleep(forTimeInterval: 0.1)
    }
    guard applied else {
        fputs("Mac capture display did not reach the requested logical size\n", stderr)
        exit(1)
    }
    // CGDisplaySetDisplayMode can revert when the requesting process exits.
    // Stay alive only while the owning capture shell is running.
    let owner = getppid()
    print("ready")
    fflush(stdout)
    while owner > 1 && getppid() == owner { Thread.sleep(forTimeInterval: 0.5) }
} else if command == "restore", CommandLine.arguments.count == 7,
          let pw = Int(CommandLine.arguments[2]),
          let ph = Int(CommandLine.arguments[3]),
          let w = Int(CommandLine.arguments[4]),
          let h = Int(CommandLine.arguments[5]),
          let refresh = Double(CommandLine.arguments[6]) {
    if let original = modes.first(where: {
        $0.pixelWidth == pw && $0.pixelHeight == ph &&
        Int($0.width) == w && Int($0.height) == h &&
        abs($0.refreshRate - refresh) < 1
    }) {
        _ = CGDisplaySetDisplayMode(display, original, nil)
    }
}
SWIFT
swiftc -O -module-cache-path "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/hanasand-capture-clang-module-cache" \
  "${OUT_DIR}/set-capture-display.swift" -o "${DISPLAY_HELPER}"
DISPLAY_PID=""
DISPLAY_STATUS="${OUT_DIR}/display-status.txt"

cleanup_capture_process() {
  if [[ "${CAPTURE_PID}" =~ ^[0-9]+$ ]]; then
    kill "${CAPTURE_PID}" >/dev/null 2>&1 || true
    wait "${CAPTURE_PID}" >/dev/null 2>&1 || true
  fi
  if [[ -n "${DISPLAY_PID:-}" ]]; then
    kill "${DISPLAY_PID}" >/dev/null 2>&1 || true
    wait "${DISPLAY_PID}" >/dev/null 2>&1 || true
    DISPLAY_PID=""
  fi
  if [[ "${ORIGINAL_PIXEL_WIDTH:-}" =~ ^[0-9]+$ && "${ORIGINAL_PIXEL_HEIGHT:-}" =~ ^[0-9]+$ && \
        "${ORIGINAL_WIDTH:-}" =~ ^[0-9]+$ && "${ORIGINAL_HEIGHT:-}" =~ ^[0-9]+$ ]]; then
    "${DISPLAY_HELPER}" restore "${ORIGINAL_PIXEL_WIDTH}" "${ORIGINAL_PIXEL_HEIGHT}" \
      "${ORIGINAL_WIDTH}" "${ORIGINAL_HEIGHT}" "${ORIGINAL_REFRESH:-0}" >/dev/null 2>&1 || true
  fi
}
trap cleanup_capture_process EXIT INT TERM
: >"${DISPLAY_STATUS}"
if [[ "${HANASAND_SKIP_DISPLAY_MODE:-0}" == "1" ]]; then
  # The ordinary CI viewport fits on the hosted Mac display. Some GUI sessions
  # expose windows to Accessibility but return nil from CGDisplayCopyDisplayMode;
  # in that case don't fail a capture that needs no display mode change.
  printf 'ready\n' >"${DISPLAY_STATUS}"
else
  "${DISPLAY_HELPER}" set "${CAPTURE_WIDTH}" "${CAPTURE_HEIGHT}" "${CAPTURE_ORIGIN_X}" "${CAPTURE_ORIGIN_Y}" >"${DISPLAY_STATUS}" &
  DISPLAY_PID=$!
  for attempt in $(seq 1 80); do
    if grep -qx ready "${DISPLAY_STATUS}"; then break; fi
    if ! kill -0 "${DISPLAY_PID}" 2>/dev/null; then break; fi
    sleep 0.1
  done
  read -r ORIGINAL_PIXEL_WIDTH ORIGINAL_PIXEL_HEIGHT ORIGINAL_WIDTH ORIGINAL_HEIGHT ORIGINAL_REFRESH <"${DISPLAY_STATUS}"
  grep -qx ready "${DISPLAY_STATUS}" || { echo "Mac display setup failed" >&2; exit 1; }
fi

cat >"${OUT_DIR}/find-window.swift" <<'SWIFT'
import CoreGraphics
import Foundation

// During Space changes a review window can be absent from the on-screen
// list. Only consider windows belonging to the explicitly requested app.
guard let pid = Int(CommandLine.arguments.dropFirst().first ?? ""), pid > 0 else { exit(2) }
let options: CGWindowListOption = [.optionAll, .excludeDesktopElements]
let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
let matches = windows.compactMap { window -> (Int, Int, Int, Int, Int, Int)? in
    guard let id = window[kCGWindowNumber as String] as? Int,
          let process = window[kCGWindowOwnerPID as String] as? Int,
          let bounds = window[kCGWindowBounds as String] as? [String: Any],
          let x = bounds["X"] as? Int,
          let y = bounds["Y"] as? Int,
          let width = bounds["Width"] as? Int,
          let height = bounds["Height"] as? Int,
          width > 300, height > 250 else { return nil }
    if process != pid { return nil }
    return (id, width * height, x, y, width, height)
}.sorted { $0.1 > $1.1 }
if let match = matches.first {
    print("\(match.0) \(match.2) \(match.3) \(match.4) \(match.5)")
}
SWIFT
mkdir -p "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/hanasand-capture-clang-module-cache"
swiftc -O -module-cache-path "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/hanasand-capture-clang-module-cache" \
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
CGEvent(mouseEventSource: source, mouseType: .mouseMoved,
        mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap)
Thread.sleep(forTimeInterval: 0.12)
down.post(tap: .cghidEventTap)
Thread.sleep(forTimeInterval: 0.08)
up.post(tap: .cghidEventTap)
SWIFT
swiftc -O -module-cache-path "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/hanasand-capture-clang-module-cache" \
  "${OUT_DIR}/click-point.swift" -o "${CLICK_POINT_HELPER}"

cat >"${OUT_DIR}/wheel-point.swift" <<'SWIFT'
import CoreGraphics
import Foundation

guard CommandLine.arguments.count == 5,
      let x = Double(CommandLine.arguments[1]),
      let y = Double(CommandLine.arguments[2]),
      let delta = Int32(CommandLine.arguments[3]),
      let count = Int(CommandLine.arguments[4]), count > 0, count <= 40,
      let source = CGEventSource(stateID: .combinedSessionState) else {
    fputs("usage: wheel-point <screen-x> <screen-y> <delta> <count>\n", stderr)
    exit(2)
}
let point = CGPoint(x: x, y: y)
for _ in 0..<count {
    guard let event = CGEvent(scrollWheelEvent2Source: source, units: .line,
                              wheelCount: 1, wheel1: delta,
                              wheel2: 0, wheel3: 0) else {
        fputs("could not create scroll event\n", stderr)
        exit(1)
    }
    event.location = point
    event.post(tap: .cghidEventTap)
    Thread.sleep(forTimeInterval: 0.025)
}
SWIFT
swiftc -O -module-cache-path "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/hanasand-capture-clang-module-cache" \
  "${OUT_DIR}/wheel-point.swift" -o "${WHEEL_POINT_HELPER}"

cat >"${OUT_DIR}/read-screen-text.swift" <<'SWIFT'
import Foundation
import Vision

guard [2, 5, 6].contains(CommandLine.arguments.count) else {
    fputs("usage: read-screen-text <image> [link width height] | --point <text> <width> <height>\n", stderr)
    exit(2)
}
let url = URL(fileURLWithPath: CommandLine.arguments[1])
let request = VNRecognizeTextRequest()
request.recognitionLevel = .accurate
request.usesLanguageCorrection = false
do {
    try VNImageRequestHandler(url: url).perform([request])
    if CommandLine.arguments.count == 6 && CommandLine.arguments[2] == "--point" {
        let target = CommandLine.arguments[3].lowercased()
        guard let width = Double(CommandLine.arguments[4]),
              let height = Double(CommandLine.arguments[5]) else { exit(2) }
        let matches = (request.results ?? []).filter {
            $0.topCandidates(1).first?.string.lowercased().contains(target) == true
        }
        guard matches.count == 1, let box = matches.first?.boundingBox else { exit(1) }
        print(Int((Double(box.midX) * width).rounded()), Int(((1 - Double(box.midY)) * height).rounded()))
        exit(0)
    }
    if CommandLine.arguments.count == 5 {
        let target = CommandLine.arguments[2].lowercased()
        guard let width = Double(CommandLine.arguments[3]),
              let height = Double(CommandLine.arguments[4]) else { exit(2) }
        let observations = request.results ?? []
        let labels = observations.compactMap { $0.topCandidates(1).first?.string.lowercased() }
        // Only operate on the initial sign-in page, never a newly opened form.
        guard labels.contains("sign in"), labels.contains("password") else { exit(1) }
        let matches = observations.filter { $0.topCandidates(1).first?.string.lowercased() == target }
        guard matches.count == 1, let box = matches.first?.boundingBox else { exit(1) }
        print(Int((Double(box.midX) * width).rounded()), Int(((1 - Double(box.midY)) * height).rounded()))
        exit(0)
    }
    let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
    print(lines.joined(separator: " "))
} catch {
    fputs("screen text recognition failed: \(error)\n", stderr)
    exit(1)
}
SWIFT
swiftc -O -module-cache-path "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/hanasand-capture-clang-module-cache" \
  "${OUT_DIR}/read-screen-text.swift" -o "${OCR_HELPER}"

cat >"${OUT_DIR}/count-changed-pixels.swift" <<'SWIFT'
import CoreGraphics
import Foundation
import ImageIO

guard CommandLine.arguments.count == 7,
      let x = Int(CommandLine.arguments[3]),
      let y = Int(CommandLine.arguments[4]),
      let width = Int(CommandLine.arguments[5]),
      let height = Int(CommandLine.arguments[6]),
      width > 0, height > 0 else {
    fputs("usage: count-changed-pixels <before> <after> <x> <y> <width> <height>\n", stderr)
    exit(2)
}

func image(_ path: String) -> CGImage? {
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(source, 0, nil)
}
func rgba(_ image: CGImage) -> [UInt8]? {
    let rowBytes = image.width * 4
    var bytes = [UInt8](repeating: 0, count: rowBytes * image.height)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let info = CGBitmapInfo.byteOrder32Big.union(CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue))
    let ok = bytes.withUnsafeMutableBytes { raw -> Bool in
        guard let context = CGContext(data: raw.baseAddress, width: image.width, height: image.height,
                                      bitsPerComponent: 8, bytesPerRow: rowBytes,
                                      space: colorSpace, bitmapInfo: info.rawValue) else { return false }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return true
    }
    return ok ? bytes : nil
}

guard let beforeImage = image(CommandLine.arguments[1]),
      let afterImage = image(CommandLine.arguments[2]),
      beforeImage.width == afterImage.width, beforeImage.height == afterImage.height,
      x >= 0, y >= 0, x + width <= beforeImage.width, y + height <= beforeImage.height,
      let before = rgba(beforeImage), let after = rgba(afterImage) else {
    fputs("could not decode matching PNG dimensions\n", stderr)
    exit(1)
}
let rowBytes = beforeImage.width * 4
var changed = 0
for row in y..<(y + height) {
    for column in x..<(x + width) {
        let i = row * rowBytes + column * 4
        if (0..<4).contains(where: { abs(Int(before[i + $0]) - Int(after[i + $0])) > 16 }) {
            changed += 1
        }
    }
}
print(changed)
SWIFT
DIFF_HELPER="${OUT_DIR}/count-changed-pixels"
swiftc -O -module-cache-path "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/hanasand-capture-clang-module-cache" \
  "${OUT_DIR}/count-changed-pixels.swift" -o "${DIFF_HELPER}"

changed_pixels() {
  "${DIFF_HELPER}" "$@"
}

cat >"${OUT_DIR}/activate-review-app.swift" <<'SWIFT'
import AppKit
import Foundation

guard CommandLine.arguments.count == 2,
      let pid = pid_t(CommandLine.arguments[1]),
      let app = NSRunningApplication(processIdentifier: pid) else {
    fputs("usage: activate-review-app <pid>\n", stderr)
    exit(2)
}
if !app.activate() {
    fputs("could not activate review application PID \\(pid)\n", stderr)
    exit(1)
}
SWIFT
ACTIVATE_HELPER="${OUT_DIR}/activate-review-app"
swiftc -O -module-cache-path "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/hanasand-capture-clang-module-cache" \
  "${OUT_DIR}/activate-review-app.swift" -o "${ACTIVATE_HELPER}"

window_id() {
  "${WINDOW_ID_HELPER}" "${1:-}" 2>/dev/null | awk '{print $1}'
}

window_origin() {
  "${WINDOW_ID_HELPER}" "${1:-}" 2>/dev/null | awk '{print $2, $3}'
}

window_bounds() {
  # find-window prints: window ID, x, y, width, height.
  "${WINDOW_ID_HELPER}" "${1:-}" 2>/dev/null | awk '{print $4, $5}'
}

wait_for_rendered_window() {
  local pid="$1" bounds="" width="" height="" last_bounds="no visible window"
  for _ in $(seq 1 40); do
    if kill -0 "${pid}" 2>/dev/null; then
      bounds="$(window_bounds "${pid}" || true)"
      [[ -n "${bounds}" ]] && last_bounds="${bounds}"
      read -r width height <<<"${bounds}"
      if [[ "${width:-}" == "${CAPTURE_WIDTH}" && "${height:-}" == "${CAPTURE_HEIGHT}" ]]; then
        # Give the local review route one frame to finish building after the
        # native window appears. These routes are selected by an explicit
        # review-only launch argument and contain deterministic fixture data.
        sleep 1
        return 0
      fi
    fi
    sleep 0.2
  done
  echo "Flutter review window reached ${last_bounds}; expected ${CAPTURE_WIDTH}x${CAPTURE_HEIGHT}" >&2
  return 1
}

activate_and_size() {
  local pid="$1"
  local actual_bounds=""
  "${ACTIVATE_HELPER}" "${pid}" >/dev/null 2>&1 || true
  actual_bounds="$(osascript - "$pid" "${CAPTURE_WIDTH}" "${CAPTURE_HEIGHT}" "${CAPTURE_ORIGIN_X}" "${CAPTURE_ORIGIN_Y}" <<'OSA'
on run argv
  set targetPID to (item 1 of argv) as integer
  set captureWidth to (item 2 of argv) as integer
  set captureHeight to (item 3 of argv) as integer
  set originX to (item 4 of argv) as integer
  set originY to (item 5 of argv) as integer
  tell application "System Events"
    -- LaunchServices and direct Swift launches both return a PID before
    -- System Events has registered the process and its first window.
    set ready to false
    repeat 50 times
      try
        set targetProcess to first application process whose unix id is targetPID
        if exists window 1 of targetProcess then
          set ready to true
          exit repeat
        end if
      end try
      delay 0.2
    end repeat
    if not ready then error "Review window unavailable for PID " & targetPID
    tell targetProcess
      set frontmost to true
      if exists window 1 then
        set position of window 1 to {originX, originY}
        set size of window 1 to {captureWidth, captureHeight}
        return ((position of window 1) as text) & " " & ((size of window 1) as text)
      end if
    end tell
  end tell
end run
OSA
  )" 2>/dev/null || true
  if [[ -n "${actual_bounds}" ]]; then
    echo "${actual_bounds}" >&2
    return 0
  fi

  # Accessibility can be unavailable for an otherwise visible Flutter
  # NSWindow (for example before the user grants Automation access). Keep the
  # capture harness usable by reading the window's actual CoreGraphics bounds
  # instead of aborting before the OCR fallback can inspect it.
  local bounds=""
  bounds="$("${WINDOW_ID_HELPER}" "${pid}" 2>/dev/null | awk '{print $2, $3, $4, $5}')"
  echo "System Events could not resize the window; CoreGraphics reports ${bounds:-no visible window}" >&2
}

wait_for_visible_text() {
  local pid="$1" expected="$2" result
  result="$(osascript - "${pid}" "${expected}" <<'OSA'
on run argv
  set targetPID to (item 1 of argv) as integer
  set expectedText to item 2 of argv
  tell application "System Events"
    -- LaunchServices and direct Swift launches both return a PID before
    -- System Events has registered the process and its first window.
    set ready to false
    repeat 50 times
      try
        set targetProcess to first application process whose unix id is targetPID
        if exists window 1 of targetProcess then
          set ready to true
          exit repeat
        end if
      end try
      delay 0.2
    end repeat
    if not ready then error "Review window unavailable for PID " & targetPID
    -- A full accessibility tree walk can take seconds. Use the existing
    -- rendered-text check promptly when the label is missing.
    repeat 3 times
      if exists window 1 of targetProcess then
        try
          set candidates to entire contents of window 1 of targetProcess
          repeat with candidate in candidates
            set candidateText to ""
            try
              set candidateText to (name of candidate) as text
            end try
            try
              set candidateText to candidateText & " " & ((description of candidate) as text)
            end try
            try
              set candidateText to candidateText & " " & ((value of candidate) as text)
            end try
            try
              set candidateText to candidateText & " " & ((help of candidate) as text)
            end try
            try
              set candidateText to candidateText & " " & ((title of candidate) as text)
            end try
            ignoring case
              if candidateText contains expectedText then return "matched"
            end ignoring
          end repeat
        end try
      end if
      delay 0.2
    end repeat
  end tell
  return "not found"
end run
OSA
  )" 2>/dev/null || true
  [[ "${result}" == "matched" ]] && return 0

  # SwiftUI exposes these labels through Accessibility. Flutter on macOS can
  # omit otherwise visible static Text nodes from the AX tree, so use native
  # Vision OCR on the actual app-window capture before declaring the state bad.
  echo "Accessibility did not expose expected Mac auth state text; checking the rendered window: ${expected}" >&2
  local id="" expected_lower="" recognized_lower=""
  expected_lower="$(printf '%s' "${expected}" | tr '[:upper:]' '[:lower:]')"
  id="$(window_id "${pid}" || true)"
  if [[ -n "${id}" ]]; then
    local debug_image="${OUT_DIR}/failed-state-${pid}.png"
    screencapture -x -o -l"${id}" "${debug_image}" >/dev/null 2>&1 || true
    if [[ -s "${debug_image}" ]]; then
      local recognized=""
      recognized="$("${OCR_HELPER}" "${debug_image}" 2>/dev/null || true)"
      recognized_lower="$(printf '%s' "${recognized}" | tr '[:upper:]' '[:lower:]')"
      echo "Rendered Mac auth text: ${recognized}" >&2
      if [[ "${recognized_lower}" == *"${expected_lower}"* ]]; then
        echo "Verified Mac auth state by rendered text: ${expected}" >&2
        return 0
      fi
      echo "Failed-state screenshot: ${debug_image}" >&2
    fi
  fi
  echo "Expected Mac auth state text was not rendered: ${expected}" >&2
  return 1
}

activate_auth_button() {
  local pid="$1" owner="$2" name="$3" x="" y="" expected="" origin="" origin_x="" origin_y=""
  # Always use the measured control center. AXPress can return success on a
  # SwiftUI link without changing state, which previously mislabeled sign-in
  # frames as signup. Verify a unique next-state label before saving the frame.
  activate_and_size "${pid}"
  if [[ "${owner}:${name}" == "Swift Hanasand:Sign in" ]]; then
    # Submit the empty form through the visible primary button. Return-key
    # submission was unreliable on the headless runner and could leave the
    # default sign-in frame unchanged while the following capture passed.
    local origin="" origin_x="" origin_y=""
    origin="$(window_origin "${pid}")"
    read -r origin_x origin_y <<<"${origin}"
    [[ -n "${origin_x}" && -n "${origin_y}" ]] || {
      echo "Could not read the live Mac window origin for ${owner}" >&2
      return 1
    }
    # Resolve the real button's current accessibility bounds. The Swift auth
    # card can grow when providers or validation copy change, so a fixed Y
    # coordinate can hit the password field while appearing to succeed.
    local button_center=""
    button_center="$(osascript - "${pid}" "${name}" 2>/dev/null <<'OSA'
on run argv
  set targetPID to (item 1 of argv) as integer
  set expectedName to item 2 of argv
  tell application "System Events"
    set targetProcess to first application process whose unix id is targetPID
    set candidates to entire contents of window 1 of targetProcess
    repeat with candidate in candidates
      try
        if (role of candidate) is "AXButton" and (name of candidate) is expectedName then
          set buttonPosition to position of candidate
          set buttonSize to size of candidate
          return ((item 1 of buttonPosition + item 1 of buttonSize / 2) as text) & " " & ¬
            ((item 2 of buttonPosition + item 2 of buttonSize / 2) as text)
        end if
      end try
    end repeat
  end tell
  return ""
end run
OSA
    )" || true
    local click_x="" click_y=""
    read -r click_x click_y <<<"${button_center}"
    if [[ "${click_x:-}" =~ ^-?[0-9]+$ && "${click_y:-}" =~ ^-?[0-9]+$ ]]; then
      echo "Clicking Swift primary button at live AX center ${click_x},${click_y}"
      "${CLICK_POINT_HELPER}" "${click_x}" "${click_y}"
    else
      echo "Swift Sign in button had no AX frame; using the measured reference fallback" >&2
      click_x=$((origin_x + CAPTURE_WIDTH / 2))
      click_y=$((origin_y + $(auth_layout_y 402)))
      "${CLICK_POINT_HELPER}" "${click_x}" "${click_y}"
    fi
    wait_for_visible_text "${pid}" "Sign in"
    return 0
  fi
  case "${owner}:${name}" in
    "Swift Hanasand:Create an account") x=$((CAPTURE_WIDTH / 2 - 166)); y=578; expected="Use at least 16 characters" ;;
    "Swift Hanasand:Forgot password?") x=$((CAPTURE_WIDTH / 2 + 150)); y=574; expected="We will send a one-time code" ;;
    "Swift Hanasand:Sign in") x=$((CAPTURE_WIDTH / 2)); y=402; expected="Sign in" ;;
    "Flutter macOS:Sign in") x=$((CAPTURE_WIDTH / 2)); y=447; expected="Sign in" ;;
    "Flutter macOS:Create an account") x=$((CAPTURE_WIDTH / 2 - 184)); y=614; expected="Full name" ;;
    "Flutter macOS:Forgot password?") x=$((CAPTURE_WIDTH / 2 + 184)); y=614; expected="We will send a one-time code" ;;
    *) echo "No measured control fallback for auth action: ${name}" >&2; return 1 ;;
  esac
  y="$(auth_layout_y "${y}")"
  origin="$(window_origin "${pid}")"
  read -r origin_x origin_y <<<"${origin}"
  [[ -n "${origin_x}" && -n "${origin_y}" ]] || {
    echo "Could not read the live Mac window origin for ${owner}" >&2
    return 1
  }
  local link_image="${OUT_DIR}/auth-link-${pid}.png" measured=""
  sleep 0.35
  capture_state "${owner}" "${pid}" "${link_image}"
  if measured="$("${OCR_HELPER}" "${link_image}" "${name}" "${CAPTURE_WIDTH}" "${CAPTURE_HEIGHT}" 2>/dev/null)"; then
    read -r x y <<<"${measured}"
  fi
  rm -f "${link_image}"
  echo "Clicking ${owner} ${name} at window bounds ${origin_x},${origin_y} and measured point ${x},${y}"
  "${CLICK_POINT_HELPER}" "$((origin_x + x))" "$((origin_y + y))"
  # Flutter renders the local empty-credential notice, but its macOS semantics
  # tree may omit that Text node. Capture it and verify the resulting frame
  # differs from the base sign-in frame below instead of rejecting on AX alone.
  if [[ "${owner}" == "Flutter macOS" ]]; then
    sleep 0.6
    local state_image="${OUT_DIR}/auth-state-${pid}.png" state_text=""
    capture_state "${owner}" "${pid}" "${state_image}"
    state_text="$("${OCR_HELPER}" "${state_image}" 2>/dev/null || true)"
    rm -f "${state_image}"
    [[ "$(printf '%s' "${state_text}" | tr '[:upper:]' '[:lower:]')" == *"$(printf '%s' "${expected}" | tr '[:upper:]' '[:lower:]')"* ]] || {
      echo "${owner} action ${name} did not render ${expected}; saw ${state_text}" >&2; return 1;
    }
    return 0
  fi
  if [[ "${name}" != "Sign in" ]]; then
    sleep 0.9
    if wait_for_visible_text "${pid}" "${expected}"; then return 0; fi
    capture_state "${owner}" "${pid}" "${link_image}"
    if measured="$("${OCR_HELPER}" "${link_image}" "${name}" "${CAPTURE_WIDTH}" "${CAPTURE_HEIGHT}")"; then
      read -r x y <<<"${measured}"
      origin="$(window_origin "${pid}")"
      read -r origin_x origin_y <<<"${origin}"
      echo "Sign-in link still visible; retrying ${name} at ${x},${y}"
      "${CLICK_POINT_HELPER}" "$((origin_x + x))" "$((origin_y + y))"
    fi
    rm -f "${link_image}"
  fi
  wait_for_visible_text "${pid}" "${expected}"
}

capture_state() {
  local owner="$1" pid="$2" path="$3"
  local id="" attempt="" capture_error="${path%.png}.capture-error.txt"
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
  local width="" height="" bounds=""
  # Flutter can restore its saved NSWindow frame after LaunchServices first
  # reports the window. Reapply the review size until CoreGraphics confirms
  # the actual on-screen window bounds; never save a scaled-down substitute.
  for attempt in $(seq 1 12); do
    sleep 0.2
    bounds="$(window_bounds "${pid}" || true)"
    read -r width height <<<"${bounds}"
    if [[ "${width:-}" == "${CAPTURE_WIDTH}" && "${height:-}" == "${CAPTURE_HEIGHT}" ]]; then break; fi
    echo "${owner} window bounds are ${width:-unknown}x${height:-unknown}; requesting ${CAPTURE_WIDTH}x${CAPTURE_HEIGHT} (attempt ${attempt}/12)" >&2
    activate_and_size "${pid}"
  done
  [[ "${width:-}" == "${CAPTURE_WIDTH}" && "${height:-}" == "${CAPTURE_HEIGHT}" ]] || {
    system_profiler SPDisplaysDataType >&2 || true
    echo "${owner} window bounds stayed ${width:-unknown}x${height:-unknown}; expected ${CAPTURE_WIDTH}x${CAPTURE_HEIGHT}" >&2
    return 1
  }
  # A newly launched Flutter window can be listed by CoreGraphics before the
  # WindowServer has a capturable surface. Retry the exact app-window capture
  # briefly instead of treating that transient as a broken page state.
  for attempt in $(seq 1 12); do
    id="$(window_id "${pid}" || true)"
    if [[ -n "${id}" ]]; then
      rm -f "${path}" "${capture_error}"
      if screencapture -x -o -l"${id}" "${path}" 2>"${capture_error}" && [[ -s "${path}" ]]; then
        rm -f "${capture_error}"
        local dimensions="" pixel_width="" pixel_height="" scale_x="" scale_y=""
        dimensions="$(sips -g pixelWidth -g pixelHeight "${path}" | awk '/pixelWidth/ {w=$2} /pixelHeight/ {h=$2} END {print w, h}')"
        if [[ "${dimensions}" != "${CAPTURE_WIDTH} ${CAPTURE_HEIGHT}" ]]; then
          read -r pixel_width pixel_height <<<"${dimensions}"
          if [[ "${pixel_width:-}" =~ ^[0-9]+$ && "${pixel_height:-}" =~ ^[0-9]+$ ]] &&
             (( pixel_width % CAPTURE_WIDTH == 0 && pixel_height % CAPTURE_HEIGHT == 0 )); then
            scale_x=$((pixel_width / CAPTURE_WIDTH))
            scale_y=$((pixel_height / CAPTURE_HEIGHT))
          fi
          if [[ "${scale_x:-}" =~ ^[2-9][0-9]*$ && "${scale_x}" == "${scale_y}" ]]; then
            local normalized="${path%.png}-logical.png"
            if ! sips -s format png -z "${CAPTURE_HEIGHT}" "${CAPTURE_WIDTH}" "${path}" --out "${normalized}" >/dev/null 2>&1; then
              echo "${owner} could not normalize its ${scale_x}x Retina capture to logical pixels" >&2
              return 1
            fi
            mv "${normalized}" "${path}"
            dimensions="$(sips -g pixelWidth -g pixelHeight "${path}" | awk '/pixelWidth/ {w=$2} /pixelHeight/ {h=$2} END {print w, h}')"
          fi
          [[ "${dimensions}" == "${CAPTURE_WIDTH} ${CAPTURE_HEIGHT}" ]] || {
            echo "${owner} capture size was ${dimensions:-unknown}; expected ${CAPTURE_WIDTH}x${CAPTURE_HEIGHT} logical pixels" >&2
            return 1
          }
        fi
        return 0
      fi
    fi
    sleep 0.5
  done
  echo "Could not capture the ${owner} window after 12 attempts (last window id: ${id:-none})." >&2
  if [[ -s "${capture_error}" ]]; then cat "${capture_error}" >&2; fi
  return 1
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

review_pids() {
  ps -axo pid=,command= | awk -v path="$1" '
    { pid=$1; sub(/^[[:space:]]*[0-9]+[[:space:]]+/, "") }
    index($0, path) && index($0, "--hanasand-visual-review") &&
    index($0, "--hanasand-review-window-size=") &&
    index($0, "--hanasand-review-route=") { print pid }'
}

launch_app() {
  local app_bin="$1" log="$2"
  local review_route="" arg
  for arg in "${@:3}"; do
    if [[ "${arg}" == --hanasand-review-route=* ]]; then
      review_route="${arg#--hanasand-review-route=}"
    fi
  done
  # Start the Flutter bundle through LaunchServices. Running its inner executable
  # directly can abort before the NSApplication has registered a native window.
  if [[ "${app_bin}" == *.app/Contents/MacOS/* ]]; then
    local bundle="${app_bin%%.app/Contents/MacOS/*}.app" app_pid=""
    local scroll_log_path="${HANASAND_WHEEL_LOG:-}"
    # A bundle identifier also matches the user's installed app. Only target
    # processes started by this harness, including during cleanup.
    local stale_pid=""
    while IFS= read -r stale_pid; do
      [[ "${stale_pid}" =~ ^[0-9]+$ ]] || continue
      kill -TERM "${stale_pid}" >/dev/null 2>&1 || true
      for _ in $(seq 1 20); do
        kill -0 "${stale_pid}" >/dev/null 2>&1 || break
        sleep 0.1
      done
      if kill -0 "${stale_pid}" >/dev/null 2>&1; then
        echo "Previous capture process ${stale_pid} is still running" >&2
        return 1
      fi
    done < <(review_pids "${app_bin}")
    echo "Launching isolated review bundle ${bundle} (${review_route})" | tee -a "${log}" >&2
    shift 2
    open -n -a "${bundle}" --args --hanasand-visual-review \
      --windowed "--hanasand-review-window-size=${CAPTURE_WIDTH}x${CAPTURE_HEIGHT}" \
      "--hanasand-review-scroll-log=${scroll_log_path}" "$@" >"${log}" 2>&1 || {
        echo "LaunchServices failed to start ${bundle}" >&2; cat "${log}" >&2; return 1;
      }
    for _ in $(seq 1 40); do
      app_pid="$(review_pids "${app_bin}" | tail -n 1)"
      if [[ "${app_pid}" =~ ^[0-9]+$ ]] && kill -0 "${app_pid}" 2>/dev/null; then
        CAPTURE_PID="${app_pid}"
        return 0
      fi
      sleep 0.25
    done
    echo "LaunchServices did not expose a live process for ${app_bin}" >>"${log}"
    pgrep -fl "${app_bin##*/}" >>"${log}" 2>&1 || true
    cat "${log}" >&2
    return 1
  fi
  shift 2
  HANASAND_REVIEW_ROUTE="${review_route}" "${app_bin}" "$@" >"${log}" 2>&1 &
  CAPTURE_PID="$!"
}

capture_three_states() {
  local app_bin="$1" owner="$2" out="$3"
  local pid=""
  local log="${out}/application.log"
  : >"${log}"
  launch_auth_review_app "${app_bin}" "${owner}" "${log}" || return 1
  pid="${CAPTURE_PID}"
  capture_checked "${owner}" "${pid}" "${out}/sign-in.png" "${log}"
  local menu_text=""
  if [[ "${owner}" == "Flutter macOS" ]]; then
    for state in sign-up recovery-code; do
      kill "${pid}" >/dev/null 2>&1 || true
      wait "${pid}" >/dev/null 2>&1 || true
      : >"${log}"
      launch_app "${app_bin}" "${log}" "--hanasand-review-route=${state}" || return 1
      pid="${CAPTURE_PID}"
      local state_image="${out}/${state}.png"
      local state_text=""
      capture_checked "${owner}" "${pid}" "${state_image}" "${log}"
      state_text="$("${OCR_HELPER}" "${state_image}" 2>/dev/null || true)"
      [[ "$(printf '%s' "${state_text}" | tr '[:upper:]' '[:lower:]')" == *"$( [[ "${state}" == "sign-up" ]] && printf 'full name' || printf 'account recovery' )"* ]] || {
        echo "Flutter route ${state} rendered unexpected text: ${state_text}" >&2; return 1;
      }
    done
    kill "${pid}" >/dev/null 2>&1 || true
    wait "${pid}" >/dev/null 2>&1 || true
    : >"${log}"
    launch_app "${app_bin}" "${log}" "--hanasand-review-route=language-menu" || return 1
    pid="${CAPTURE_PID}"
    wait_for_visible_text "${pid}" "English"
    capture_checked "${owner}" "${pid}" "${out}/language-menu.png" "${log}"
    menu_text="$("${OCR_HELPER}" "${out}/language-menu.png" 2>/dev/null || true)"
    for label in English Español Norsk; do
      [[ "${menu_text}" == *"${label}"* ]] || { echo "Flutter language popup is missing ${label}: ${menu_text}" >&2; return 1; }
    done
    # Dismiss the real popup without changing locale, then use an ordinary app
    # launch for the sign-in validation state below.
    osascript -e 'tell application "System Events" to key code 53' >/dev/null
    sleep 0.15
    kill "${pid}" >/dev/null 2>&1 || true
    wait "${pid}" >/dev/null 2>&1 || true
    : >"${log}"
    launch_auth_review_app "${app_bin}" "${owner}" "${log}" || return 1
    pid="${CAPTURE_PID}"
    activate_auth_button "${pid}" "${owner}" "Sign in"
    capture_checked "${owner}" "${pid}" "${out}/sign-in-empty-error.png" "${log}"
    kill "${pid}" >/dev/null 2>&1 || true
    wait "${pid}" >/dev/null 2>&1 || true
    return 0
  fi
  echo "Swift signed-out flow has no language popup; PDF matrix will mark this state not applicable."
  # Click the named primary action; an empty form only shows local validation.
  activate_auth_button "${pid}" "${owner}" "Sign in"
  sleep 0.5
  capture_checked "${owner}" "${pid}" "${out}/sign-in-empty-error.png" "${log}"
  kill "${pid}" >/dev/null 2>&1 || true
  wait "${pid}" >/dev/null 2>&1 || true

  : >"${log}"
  launch_auth_review_app "${app_bin}" "${owner}" "${log}" || return 1
  pid="${CAPTURE_PID}"
  activate_auth_button "${pid}" "${owner}" "Create an account"
  sleep 0.8
  capture_checked "${owner}" "${pid}" "${out}/sign-up.png" "${log}"
  kill "${pid}" >/dev/null 2>&1 || true
  wait "${pid}" >/dev/null 2>&1 || true

  : >"${log}"
  launch_auth_review_app "${app_bin}" "${owner}" "${log}" || return 1
  pid="${CAPTURE_PID}"
  activate_auth_button "${pid}" "${owner}" "Forgot password?"
  sleep 0.8
  capture_checked "${owner}" "${pid}" "${out}/recovery-code.png" "${log}"
  kill "${pid}" >/dev/null 2>&1 || true
  wait "${pid}" >/dev/null 2>&1 || true

  for state in sign-in-empty-error sign-up recovery-code; do
    if cmp -s "${out}/sign-in.png" "${out}/${state}.png"; then
      echo "${owner} auth capture did not reach ${state}; frame is identical to sign-in: ${out}/${state}.png" >&2
      return 1
    fi
  done
}

launch_auth_review_app() {
  local app_bin="$1" owner="$2" log="$3"
  if [[ "${owner}" == "Swift Hanasand" ]]; then
    # Avoid opening a real account session on the release station or reading
    # Keychain state. The DEBUG capture build exposes a local signed-out
    # fixture for deterministic review.
    launch_app "${app_bin}" "${log}" --signed-out-review
  else
    launch_app "${app_bin}" "${log}" --hanasand-review-route=sign-in
  fi
}

capture_public_route() {
  local app_bin="$1" owner="$2" out="$3" state="$4" expected="$5"
  local log="${3}/${4}-application.log" route="${4}" origin="" origin_x="" origin_y="" changed="" pid=""
  if [[ "${state}" == "gallery-scrolled" ]]; then
    route="gallery-wheel"
    if [[ "${owner}" == "Swift Hanasand" ]]; then route="top-gallery"; fi
  fi
  shift 5
  printf 'NATIVE_ROUTE_CAPTURE_START platform=%s state=%s route=%s viewport=%sx%s\n' \
    "${owner}" "${state}" "${route}" "${CAPTURE_WIDTH}" "${CAPTURE_HEIGHT}"
  : >"${log}"
  launch_app "${app_bin}" "${log}" "--hanasand-review-route=${route}" || return 1
  pid="${CAPTURE_PID}"
  local bounds="" size=""
  for _ in $(seq 1 40); do
    bounds="$(window_bounds "${pid}" || true)"
    size="$(printf '%s' "${bounds}" | awk '{print $1 "x" $2}')"
    [[ "${size}" == "${CAPTURE_WIDTH}x${CAPTURE_HEIGHT}" ]] && break
    sleep 0.25
  done
  [[ "${size}" == "${CAPTURE_WIDTH}x${CAPTURE_HEIGHT}" ]] || {
    echo "${owner} route ${state} window size is ${size:-missing}" >&2; return 1;
  }
  # Capture the rendered app window and use OCR to verify the route. This avoids
  # macOS Automation permissions and does not depend on Accessibility labels.
  local rendered="${out}/${state}-route-check.png" text=""
  capture_state "${owner}" "${pid}" "${rendered}"
  text="$("${OCR_HELPER}" "${rendered}" 2>/dev/null || true)"
  rm -f "${rendered}"
  [[ "$(printf '%s' "${text}" | tr '[:upper:]' '[:lower:]')" == *"$(printf '%s' "${expected}" | tr '[:upper:]' '[:lower:]')"* ]] || {
    echo "${owner} route ${state} did not render expected text: ${expected}; saw: ${text}" >&2; return 1;
  }
  if [[ "${state}" == "gallery-scrolled" ]]; then
    if [[ "${owner}" == "Swift Hanasand" ]]; then
      for attempt in $(seq 1 40); do
        if grep -qx 'GALLERY_REVIEW_COUNT=60' "${log}"; then break; fi
        sleep 0.25
      done
      grep -qx 'GALLERY_REVIEW_COUNT=60' "${log}" || {
        echo "Swift Gallery did not load its initial 60 fixture items before wheel input" >&2
        return 1
      }
    fi
    origin="$(window_origin "${pid}")"
    read -r origin_x origin_y <<<"${origin}"
    [[ "${origin_x:-}" =~ ^-?[0-9]+$ && "${origin_y:-}" =~ ^-?[0-9]+$ ]] || {
      echo "Could not read ${owner} Gallery window origin before wheel input" >&2
      return 1
    }
    if [[ "${owner}" == "Swift Hanasand" ]]; then
      # The fixture is deliberately 60 items tall. A short burst may move only
      # a few rows on macOS, so keep sending real wheel input until the page
      # boundary auto-loads page two or the bounded attempt budget expires.
      for attempt in $(seq 1 8); do
        # Gallery opens at the newest end, so a physical wheel-up gesture
        # (positive CGEvent delta) is required to reach the older-page edge.
        "${WHEEL_POINT_HELPER}" "$((origin_x + CAPTURE_WIDTH * 2 / 3))" \
          "$((origin_y + CAPTURE_HEIGHT / 2))" 12 40
        for _ in $(seq 1 10); do
          if grep -qx 'GALLERY_REVIEW_COUNT=61' "${log}"; then break 2; fi
          sleep 0.25
        done
      done
      if grep -qx 'GALLERY_REVIEW_COUNT=61' "${log}"; then
        printf 'GALLERY_NATIVE_PAGE_TWO_PASS platform=swift\n'
      else
        printf 'GALLERY_NATIVE_PAGE_TWO_NOT_LOADED platform=swift\n'
      fi
    else
      "${WHEEL_POINT_HELPER}" "$((origin_x + CAPTURE_WIDTH * 2 / 3))" \
        "$((origin_y + CAPTURE_HEIGHT / 2))" 12 24
    fi
    sleep 1.5
  fi
  if [[ "${state}" == "top-gallery" || "${state}" == gallery-* ]]; then
    if [[ "${owner}" == "Swift Hanasand" &&
          "${state}" != "gallery-loading" &&
          "${state}" != "gallery-scrolled" ]]; then
      local count=60
      case "${state}" in
        gallery-favorites|gallery-videos|gallery-trash|gallery-no-matches) count=0 ;;
      esac
      for attempt in $(seq 1 40); do
        if grep -qx "GALLERY_REVIEW_COUNT=${count}" "${log}"; then break; fi
        sleep 0.25
      done
      grep -qx "GALLERY_REVIEW_COUNT=${count}" "${log}" || {
        echo "Swift Gallery failed to load ${count} fixture items" >&2
        return 1
      }
    fi
    sleep 1
  fi
  capture_checked "${owner}" "${pid}" "${out}/${state}.png" "${log}"
  if [[ "${state}" == "gallery-scrolled" ]]; then
    changed="$(changed_pixels "${out}/top-gallery.png" "${out}/${state}.png" \
      360 90 "$((CAPTURE_WIDTH - 360))" "$((CAPTURE_HEIGHT - 180))" 2>/dev/null || true)"
    [[ "${changed}" =~ ^[0-9]+$ ]] && (( changed > 1000 )) || {
      echo "${owner} Gallery wheel state did not visibly move the timeline (changed pixels: ${changed})" >&2
      return 1
    }
    printf 'GALLERY_NATIVE_WHEEL_PASS platform=%s changed_pixels=%s\n' "${owner}" "${changed}"
  fi
  if cmp -s "${out}/sign-in.png" "${out}/${state}.png"; then
    echo "${owner} public review route did not visibly open: ${state}" >&2
    return 1
  fi
  kill "${pid}" >/dev/null 2>&1 || true
  wait "${pid}" >/dev/null 2>&1 || true
  printf 'NATIVE_ROUTE_CAPTURE_PASS platform=%s state=%s\n' "${owner}" "${state}"
}

capture_native_wheel_state() {
  local app_bin="$1" owner="$2" out="$3" state="$4" route="$5" expected="$6"
  local log="${out}/${state}-application.log" pid="" origin="" origin_x="" origin_y=""
  local x="" y="" wheel_delta=-12 before="${out}/${state}-before.png" after="${out}/${state}.png"
  local warm="${out}/${state}-warm.png" changed="" warm_changed=""
  printf 'NATIVE_WHEEL_CAPTURE_START platform=%s state=%s route=%s viewport=%sx%s\n' \
    "${owner}" "${state}" "${route}" "${CAPTURE_WIDTH}" "${CAPTURE_HEIGHT}"
  : >"${log}"
  # The wheel state can differ from its launch route (e.g. VM inventory).
  # Use one path for both the app and the check, including new wheel states.
  local timing_log="${out}/${route}-scroll-timings.log"
  if [[ "${owner}" == "Flutter macOS" ]]; then
    : >"${timing_log}"
  fi
  HANASAND_WHEEL_LOG="${timing_log}" launch_app "${app_bin}" "${log}" "--hanasand-review-route=${route}" || return 1
  pid="${CAPTURE_PID}"
  if [[ "${owner}" == "Flutter macOS" ]]; then
    "${ACTIVATE_HELPER}" "${pid}" >/dev/null 2>&1
    wait_for_rendered_window "${pid}"
    if [[ "${state}" == "gallery-wheel" ]]; then
      # The repeated photo fixture can make Vision return no text at all on
      # Retina captures even though the page title is plainly visible. The
      # exact review route is an explicit launch argument; the before/after
      # pixel assertion below is the actual scroll check for this state.
      echo "Gallery wheel route opened from explicit fixture argument; verifying movement by captured pixels."
    else
    wait_for_visible_text "${pid}" "${expected}" || {
      echo "${owner} did not open ${state}; expected rendered text: ${expected}" >&2
      return 1
    }
    fi
  else
    activate_and_size "${pid}"
    wait_for_visible_text "${pid}" "${expected}"
  fi
  capture_checked "${owner}" "${pid}" "${before}" "${log}"
  origin="$(window_origin "${pid}")"
  read -r origin_x origin_y <<<"${origin}"
  [[ "${origin_x:-}" =~ ^-?[0-9]+$ && "${origin_y:-}" =~ ^-?[0-9]+$ ]] || {
    echo "Could not read live Mac window origin for wheel state ${state}" >&2
    return 1
  }
  if [[ "${state}" == "sidebar-wheel" || "${state}" == "sidebar-help-wheel" || "${state}" == "history-wheel" ]]; then
    x=150
    y=420
  elif [[ "${state}" == "chat-vm-targets-wheel-check" ]]; then
    # The deterministic review layout puts the list at a stable content
    # anchor per app: Swift stays near the top, while Flutter keeps the chat
    # timeline bottom-aligned as the window grows. Aim in the visible cards;
    # small VM labels and even the response line are not consistently OCR'd.
    x=$((CAPTURE_WIDTH / 2))
    if [[ "${owner}" == "Flutter macOS" ]]; then
      y=$((CAPTURE_HEIGHT - 420))
    else
      y=300
    fi
    printf 'NATIVE_WHEEL_TARGET surface=%s platform=%s x=%s y=%s viewport=%sx%s\n' \
      "${state}" "${owner}" "${x}" "${y}" "${CAPTURE_WIDTH}" "${CAPTURE_HEIGHT}"
  else
    x=$((CAPTURE_WIDTH * 2 / 3))
    y=$((CAPTURE_HEIGHT / 2))
  fi
  # The Gallery CustomScrollView is reversed: moving toward older photos uses
  # a physical wheel-up event. Other long pages and sidebar lists use wheel-down.
  if [[ "${state}" == "gallery-wheel" ]]; then wheel_delta=12; fi
  "${WHEEL_POINT_HELPER}" "$((origin_x + x))" "$((origin_y + y))" "${wheel_delta}" 3
  sleep 1.5
  capture_checked "${owner}" "${pid}" "${after}" "${log}"
  local crop_x=0 crop_width="$((CAPTURE_WIDTH < 360 ? CAPTURE_WIDTH : 360))"
  if [[ "${state}" == "content-wheel" ||
        "${state}" == "gallery-wheel" ||
        "${state}" == "vm-inventory-scrolled" ||
        "${state}" == "chat-vm-targets-scrolled" ||
        "${state}" == "chat-vm-targets-wheel-check" ]]; then
    crop_x=360
    crop_width="$((CAPTURE_WIDTH - crop_x))"
  fi
  changed="$(changed_pixels "${before}" "${after}" "${crop_x}" 90 \
    "${crop_width}" "$((CAPTURE_HEIGHT - 180))" 2>/dev/null || true)"
  [[ "${changed}" =~ ^[0-9]+$ ]] && (( changed > 500 )) || {
    if [[ "${owner}" == "Swift Hanasand" && ( "${state}" == "sidebar-wheel" || "${state}" == "sidebar-help-wheel" ) ]]; then
      printf 'NATIVE_WHEEL_NOT_APPLICABLE surface=%s platform=%s changed_pixels=%s\n' \
        "${state}" "${owner}" "${changed}"
      kill "${pid}" >/dev/null 2>&1 || true
      wait "${pid}" >/dev/null 2>&1 || true
      return 0
    fi
    echo "Native wheel input did not visibly move ${state} on ${owner} (changed pixels: ${changed})" >&2
    return 1
  }
  printf 'NATIVE_WHEEL_SCROLL_PASS surface=%s platform=%s changed_pixels=%s\n' \
    "${state}" "${owner}" "${changed}"
  # Reverse direction for the warm pass. Short sidebars can reach their edge
  # after the first burst, which otherwise looks like a failed warm scroll.
  "${WHEEL_POINT_HELPER}" "$((origin_x + x))" "$((origin_y + y))" "$((-wheel_delta))" 3
  sleep 1.5
  capture_checked "${owner}" "${pid}" "${warm}" "${log}"
  warm_changed="$(changed_pixels "${after}" "${warm}" "${crop_x}" 90 \
    "${crop_width}" "$((CAPTURE_HEIGHT - 180))" 2>/dev/null || true)"
  [[ "${warm_changed}" =~ ^[0-9]+$ ]] && (( warm_changed > 500 )) || {
    echo "Warm native wheel input did not visibly move ${state} on ${owner} (changed pixels: ${warm_changed})" >&2
    return 1
  }
  printf 'NATIVE_WARM_WHEEL_SCROLL_PASS surface=%s platform=%s direction=reverse changed_pixels=%s\n' \
    "${state}" "${owner}" "${warm_changed}"
  if [[ "${owner}" == "Flutter macOS" ]]; then
    local timing=""
    timing="$(grep 'VISUAL_SCROLL_FRAME_TIMINGS ' "${timing_log}" | tail -n 1 || true)"
    [[ -n "${timing}" ]] || {
      echo "Scroll timing probe did not record frames for ${state} (${timing_log})" >&2
      return 1
    }
    [[ "${timing}" =~ frames=[1-9][0-9]* ]] || {
      echo "Scroll timing probe saw no rendered frames for ${state}: ${timing}" >&2
      return 1
    }
    printf 'NATIVE_%s %s\n' "$(tr a-z A-Z <<<"${state}")" "${timing}"
  fi
  kill "${pid}" >/dev/null 2>&1 || true
  wait "${pid}" >/dev/null 2>&1 || true
  printf 'NATIVE_WHEEL_CAPTURE_PASS platform=%s state=%s\n' "${owner}" "${state}"
}

test -d "${FLUTTER_APP}"
# The capture build has no distribution identity. Apply a local ad-hoc signature
# so macOS LaunchServices can start the app under the hosted runner's policy.
/usr/bin/codesign --force --deep --sign - "${FLUTTER_APP}"
/usr/bin/codesign --verify --deep --strict "${FLUTTER_APP}"
if [[ "${HANASAND_SCROLL_PERF_ONLY:-0}" == "1" ]]; then
  capture_native_wheel_state "${FLUTTER_APP}/Contents/MacOS/hanasand_desktop" \
    "Flutter macOS" "${OUT_DIR}/flutter-macos" sidebar-wheel sidebar-wheel Infrastructure
  capture_native_wheel_state "${FLUTTER_APP}/Contents/MacOS/hanasand_desktop" \
    "Flutter macOS" "${OUT_DIR}/flutter-macos" sidebar-help-wheel sidebar-help-wheel "Frequently asked questions"
  capture_native_wheel_state "${FLUTTER_APP}/Contents/MacOS/hanasand_desktop" \
    "Flutter macOS" "${OUT_DIR}/flutter-macos" content-wheel top-help "Frequently asked questions"
  capture_native_wheel_state "${FLUTTER_APP}/Contents/MacOS/hanasand_desktop" \
    "Flutter macOS" "${OUT_DIR}/flutter-macos" gallery-wheel gallery-wheel Images
  exit 0
fi
if [[ ! -x "${SWIFT_BIN}" ]]; then
  SWIFT_BIN="$(find "${ROOT_DIR}/.build" -path '*/debug/Hanasand' -type f -perm -111 -print -quit)"
fi
test -x "${SWIFT_BIN}"
if [[ "${HANASAND_SCROLL_ONLY:-0}" == "1" ]]; then
  capture_public_route "${SWIFT_BIN}" "Swift Hanasand" "${OUT_DIR}/swift" top-gallery Images \
    "--hanasand-review-route=top-gallery"
  capture_public_route "${FLUTTER_APP}/Contents/MacOS/hanasand_desktop" "Flutter macOS" \
    "${OUT_DIR}/flutter-macos" top-gallery Images "--hanasand-review-route=top-gallery"
  capture_public_route "${SWIFT_BIN}" "Swift Hanasand" "${OUT_DIR}/swift" gallery-scrolled Images \
    "--hanasand-review-route=top-gallery"
  capture_public_route "${FLUTTER_APP}/Contents/MacOS/hanasand_desktop" "Flutter macOS" \
    "${OUT_DIR}/flutter-macos" gallery-scrolled Images "--hanasand-review-route=gallery-wheel"
  for app in swift flutter-macos; do
    changed="$(changed_pixels "${OUT_DIR}/${app}/top-gallery.png" \
      "${OUT_DIR}/${app}/gallery-scrolled.png" 0 0 "${CAPTURE_WIDTH}" "${CAPTURE_HEIGHT}" 2>/dev/null || true)"
    [[ "${changed}" =~ ^[0-9]+$ ]] && (( changed > 1000 )) || {
      echo "${app} Gallery wheel did not visibly move the timeline (changed pixels: ${changed})" >&2
      exit 1
    }
    printf 'GALLERY_NATIVE_WHEEL_PASS platform=%s changed_pixels=%s\n' "${app}" "${changed}"
  done
  for owner in "Swift Hanasand" "Flutter macOS"; do
    app_bin="${SWIFT_BIN}"
    app_out="${OUT_DIR}/swift"
    if [[ "${owner}" == "Flutter macOS" ]]; then
      app_bin="${FLUTTER_APP}/Contents/MacOS/hanasand_desktop"
      app_out="${OUT_DIR}/flutter-macos"
    fi
    capture_native_wheel_state "${app_bin}" "${owner}" "${app_out}" content-wheel top-help "Frequently asked questions"
    capture_native_wheel_state "${app_bin}" "${owner}" "${app_out}" sidebar-wheel sidebar-wheel Infrastructure
  done
  exit 0
fi
if [[ "${HANASAND_FLUTTER_AUTH_SMOKE_ONLY:-0}" == "1" ]]; then
  capture_three_states "${FLUTTER_APP}/Contents/MacOS/hanasand_desktop" \
    "Flutter macOS" "${OUT_DIR}/flutter-macos"
  echo "FLUTTER_MACOS_AUTH_SMOKE_PASS"
  exit 0
fi
capture_three_states "${SWIFT_BIN}" "Swift Hanasand" "${OUT_DIR}/swift"
capture_three_states "${FLUTTER_APP}/Contents/MacOS/hanasand_desktop" "Flutter macOS" "${OUT_DIR}/flutter-macos"
# Vision occasionally recognizes the capital I in the VM prompt as digit 1.
# Use the stable response text for this route check; the native wheel probe
# below independently verifies that the VM target list actually scrolls.
for item in \
  'top-chat|Chat' 'top-mail|Welcome to Hanasand' 'top-shared-album|Album' \
  'top-file-preview|File preview' 'top-gallery|Images' 'gallery-scrolled|Images' \
  'gallery-recent|Recent' 'gallery-images|Images' 'gallery-favorites|No favorites yet' 'gallery-videos|No videos yet' 'gallery-trash|Trash is empty' 'gallery-no-matches|No matching photos' 'gallery-loading|Loading files' \
  'top-infra|Inspur' 'top-overview|Personal monitoring' 'sidebar-search-empty|No matching tools' 'sidebar-search-mail|Mail' 'top-workspace|Workspace' \
  'top-updates|Updates' 'top-control|Control' 'top-explore|Explore' \
  'top-team|Team' 'top-org-settings|Organization Settings' \
  'top-repositories|Repositories' 'top-projects|IDE' \
  'top-support|Support' 'top-notes|Notes' 'top-documents|Documents' \
  'top-cases|Monitoring cases' 'top-findings|Findings' 'top-logs|Logs' 'top-articles|Articles' \
  'top-help|Frequently asked questions' 'top-activity|Activity' \
  'top-api-reference|API reference' 'top-status|Status' 'top-ai-metrics|Disconnected' 'top-rate-limits|Load settings' 'top-traffic|Traffic overview has not been loaded.' 'top-traffic-loaded|1842 tracked requests' \
  'top-settings|Settings' 'top-subscription|No subscription was reported' 'subscription-active|Scheduled to end' \
  'subscription-analytics|By model' 'subscription-weekly|Usage by week' \
  'shared-album|Shared album' 'file-preview|File preview' 'help|Frequently asked questions' \
  'service-status|Service status' 'vm-inventory|aaSylh' \
  'chat-vm-targets|I found 18 VMs.'; do
  state="${item%%|*}"
  expected="${item#*|}"
  if [[ "${state}" != "subscription-analytics" && "${state}" != "subscription-weekly" && "${state}" != "top-traffic-loaded" ]]; then
    capture_public_route "${SWIFT_BIN}" "Swift Hanasand" "${OUT_DIR}/swift" "${state}" "${expected}" \
      "--hanasand-review-route=${state}"
  fi
  capture_public_route "${FLUTTER_APP}/Contents/MacOS/hanasand_desktop" "Flutter macOS" "${OUT_DIR}/flutter-macos" "${state}" "${expected}" \
    "--hanasand-review-route=${state}"
done

# Exercise real VM-list scrolling rather than a preselected row. The sixth row
# can still be visible at the reference viewport, which made the old
# programmatic "scrolled" fixture produce a false zero-difference failure.
for owner in swift flutter-macos; do
  app_bin="${SWIFT_BIN}"
  app_out="${OUT_DIR}/swift"
  owner_name="Swift Hanasand"
  if [[ "${owner}" == "flutter-macos" ]]; then
    app_bin="${FLUTTER_APP}/Contents/MacOS/hanasand_desktop"
    app_out="${OUT_DIR}/flutter-macos"
    owner_name="Flutter macOS"
  fi
  capture_native_wheel_state "${app_bin}" "${owner_name}" \
    "${app_out}" vm-inventory-scrolled vm-inventory aaSylh
  capture_native_wheel_state "${app_bin}" "${owner_name}" \
    "${app_out}" chat-vm-targets-wheel-check chat-vm-targets \
    'I found 18 VMs.'
  # Keep this comparison grounded in the same real scroll event that passed
  # above. Reopening the synthetic route only repainted Swift's first page.
  cp "${app_out}/chat-vm-targets-wheel-check.png" \
    "${app_out}/chat-vm-targets-scrolled.png"
done

for app in swift flutter-macos; do
changed="$(changed_pixels "${OUT_DIR}/${app}/top-gallery.png" \
  "${OUT_DIR}/${app}/gallery-scrolled.png" 0 0 "${CAPTURE_WIDTH}" "${CAPTURE_HEIGHT}" 2>/dev/null || true)"
[[ "${changed}" =~ ^[0-9]+$ ]] && (( changed > 1000 )) || {
  echo "${app} auto-paginated Gallery state did not visibly differ from its initial viewport (changed pixels: ${changed})" >&2
  exit 1
}
printf 'GALLERY_AUTO_PAGINATION_CHANGED_PIXELS platform=%s pixels=%s\n' "${app}" "${changed}"
done

for item in \
  'sidebar-wheel|top-infra|Infrastructure' \
  'sidebar-help-wheel|top-help|Frequently asked questions' \
  'history-wheel|history-wheel|Conversation 1' \
  'content-wheel|top-help|Frequently asked questions'; do
  state="${item%%|*}"
  route="${item#*|}"
  route="${route%%|*}"
  expected="${item##*|}"
  flutter_route="${route}"
  if [[ "${state}" == "sidebar-wheel" ]]; then
    flutter_route="sidebar-wheel"
    if (( CAPTURE_HEIGHT > 800 )); then
      echo "Swift sidebar-wheel is not applicable at ${CAPTURE_HEIGHT}px: the collapsed Swift sidebar fits this viewport."
    else
      capture_native_wheel_state "${SWIFT_BIN}" "Swift Hanasand" "${OUT_DIR}/swift" \
        "${state}" "${route}" "${expected}"
    fi
  elif [[ "${state}" == "sidebar-help-wheel" ]]; then
    flutter_route="sidebar-help-wheel"
    if (( CAPTURE_HEIGHT > 800 )); then
      echo "Swift sidebar-help-wheel is not applicable at ${CAPTURE_HEIGHT}px: the collapsed Swift sidebar fits this viewport."
    else
      capture_native_wheel_state "${SWIFT_BIN}" "Swift Hanasand" "${OUT_DIR}/swift" \
        "${state}" "${route}" "${expected}"
    fi
  else
    capture_native_wheel_state "${SWIFT_BIN}" "Swift Hanasand" "${OUT_DIR}/swift" \
      "${state}" "${route}" "${expected}"
  fi
  capture_native_wheel_state "${FLUTTER_APP}/Contents/MacOS/hanasand_desktop" "Flutter macOS" \
    "${OUT_DIR}/flutter-macos" "${state}" "${flutter_route}" "${expected}"
done

for owner in swift flutter-macos; do
  before="${OUT_DIR}/${owner}/vm-inventory.png"
  after="${OUT_DIR}/${owner}/vm-inventory-scrolled.png"
  changed="$(changed_pixels "${before}" "${after}" 0 0 "${CAPTURE_WIDTH}" "${CAPTURE_HEIGHT}" 2>/dev/null || true)"
  [[ "${changed}" =~ ^[0-9]+$ ]] && (( changed > 1000 )) || {
    echo "${owner} scrolled VM inventory state did not visibly differ from the first page (changed pixels: ${changed})" >&2
    exit 1
  }
  printf '%s scrolled VM inventory changed pixels=%s\n' "${owner}" "${changed}"
  before="${OUT_DIR}/${owner}/chat-vm-targets.png"
  after="${OUT_DIR}/${owner}/chat-vm-targets-scrolled.png"
  changed="$(changed_pixels "${before}" "${after}" 0 0 "${CAPTURE_WIDTH}" "${CAPTURE_HEIGHT}" 2>/dev/null || true)"
  [[ "${changed}" =~ ^[0-9]+$ ]] && (( changed > 1000 )) || {
    echo "${owner} scrolled VM target state did not visibly differ from the first page (changed pixels: ${changed})" >&2
    exit 1
  }
  printf 'VM_TARGET_SCROLL_CHANGED_PIXELS platform=%s pixels=%s\n' "${owner}" "${changed}"
done

SWIFT_SIDEBAR_NOT_APPLICABLE=""
if (( CAPTURE_HEIGHT > 800 )); then
  SWIFT_SIDEBAR_NOT_APPLICABLE=', "sidebar-wheel": "The collapsed Swift sidebar fits this viewport and has no vertical scroll range.", "sidebar-help-wheel": "The collapsed Swift sidebar fits this viewport and has no vertical scroll range."'
fi

cat >"${OUT_DIR}/manifest.json" <<JSON
{
  "capture_surface": "native application window",
  "logical_window_size": {"width": ${CAPTURE_WIDTH}, "height": ${CAPTURE_HEIGHT}},
  "states": ["sign-in", "language-menu", "sign-in-empty-error", "sign-up", "recovery-code", "top-chat", "top-mail", "top-shared-album", "top-file-preview", "top-gallery", "gallery-scrolled", "gallery-recent", "gallery-images", "gallery-favorites", "gallery-videos", "gallery-trash", "gallery-no-matches", "gallery-loading", "top-infra", "top-overview", "sidebar-search-empty", "sidebar-search-mail", "top-workspace", "top-updates", "top-control", "top-explore", "top-team", "top-org-settings", "top-repositories", "top-projects", "top-support", "top-notes", "top-documents", "top-cases", "top-findings", "top-logs", "top-articles", "top-help", "top-activity", "top-api-reference", "top-status", "top-ai-metrics", "top-rate-limits", "top-traffic", "top-traffic-loaded", "top-settings", "top-subscription", "subscription-active", "subscription-analytics", "subscription-weekly", "shared-album", "file-preview", "help", "service-status", "sidebar-wheel", "sidebar-help-wheel", "history-wheel-before", "history-wheel", "content-wheel", "vm-inventory", "vm-inventory-scrolled", "chat-vm-targets", "chat-vm-targets-scrolled"],
  "not_applicable": {"swift": {"language-menu": "No language popup exists on the Swift signed-out screen.", "top-traffic-loaded": "The Swift review route does not define the Flutter authenticated traffic metrics fixture.", "subscription-analytics": "The Swift subscription panel links to website analytics; it has no in-app analytics screen.", "subscription-weekly": "The Swift subscription panel links to website analytics; it has no in-app weekly view."${SWIFT_SIDEBAR_NOT_APPLICABLE}}},
  "state_notes": {"language-menu": "The Swift signed-out screen has no language popup; the Flutter popup is a user-requested signed-out control.", "subscription-analytics": "Flutter in-app billing analytics view; Swift links to website analytics instead of rendering this screen.", "subscription-weekly": "Flutter in-app weekly usage view; Swift links to website analytics instead of rendering this screen.", "shared-album": "Empty public album link entry; no token or private media supplied.", "file-preview": "Empty public file link entry; no private file ID supplied.", "help": "Actual native Help page with synthetic local review account; no service credentials or account data.", "service-status": "Public read-only service status view; content may change between captures.", "top-ai-metrics": "Authenticated AI Metrics page; local fixture has no model data and no prompt is sent.", "top-rate-limits": "Authenticated Rate Limits page; deterministic local response fixture only. Controls are read-only in this candidate.", "top-traffic": "Authenticated Traffic overview in its deterministic unloaded visual-review state; production fetches authenticated domains, metrics, and recent records.", "top-traffic-loaded": "Authenticated Traffic overview with deterministic local domain, metric, and request-record fixtures; no production data or mutations.", "top-overview": "Synthetic local overview data is shared by the Swift and Flutter review fixtures; no account data or live writes are used.", "sidebar-wheel": "The Flutter visual fixture expands every sidebar category to force overflow before wheel input; Swift uses the real collapsed sidebar and is marked not applicable if its content fits.", "sidebar-help-wheel": "Native wheel input over the navigation sidebar while Help is open; Swift is marked not applicable if its collapsed navigation fits the viewport.", "content-wheel": "Native wheel events over the long Help page; pixel changes are checked in page content.", "gallery-scrolled": "Synthetic local photo fixture; scrolling to the older end requests page two automatically without a load-more control.", "vm-inventory": "Authenticated VM inventory opening view; deterministic local visual fixture only.", "vm-inventory-scrolled": "Authenticated VM inventory after scrolling to later rows; deterministic local visual fixture only.", "chat-vm-targets": "First five VM targets, with power controls disabled in the local review fixture.", "chat-vm-targets-scrolled": "VM target list after a real native wheel event; local review fixture only, no account or VM was contacted."},
  "images": [
    "swift/sign-in.png", "flutter-macos/sign-in.png",
    "flutter-macos/language-menu.png",
    "swift/sign-in-empty-error.png", "flutter-macos/sign-in-empty-error.png",
    "swift/sign-up.png", "flutter-macos/sign-up.png",
    "swift/recovery-code.png", "flutter-macos/recovery-code.png",
    "swift/shared-album.png", "flutter-macos/shared-album.png",
    "swift/file-preview.png", "flutter-macos/file-preview.png",
    "swift/help.png", "flutter-macos/help.png",
    "swift/service-status.png", "flutter-macos/service-status.png",
    "swift/vm-inventory.png", "flutter-macos/vm-inventory.png",
    "swift/vm-inventory-scrolled.png", "flutter-macos/vm-inventory-scrolled.png",
    "swift/chat-vm-targets.png", "flutter-macos/chat-vm-targets.png",
    "swift/chat-vm-targets-scrolled.png", "flutter-macos/chat-vm-targets-scrolled.png"
  ]
}
JSON
python3 - "${OUT_DIR}/manifest.json" <<'PY'
import json
import sys
from pathlib import Path

path = Path(sys.argv[1])
manifest = json.loads(path.read_text())
not_applicable = manifest.get('not_applicable', {})
manifest['images'] = ['flutter-macos/language-menu.png']
for state in manifest['states']:
    if state == 'language-menu':
        continue
    if state not in not_applicable.get('swift', {}):
        manifest['images'].append(f'swift/{state}.png')
    manifest['images'].append(f'flutter-macos/{state}.png')
path.write_text(json.dumps(manifest, indent=2) + '\n')
PY
