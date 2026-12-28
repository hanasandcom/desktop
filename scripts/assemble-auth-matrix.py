#!/usr/bin/env python3
"""Assemble one four-platform screenshot page for every captured app state.

The manifests define the available state coverage. This script deliberately
does not infer or claim that the manifests cover every screen in the app.
"""

from __future__ import annotations

import io
import json
import sys
from pathlib import Path

from PIL import Image, ImageCms, ImageDraw, ImageFont, ImageOps


PADDING = 24
HEADER_HEIGHT = 58
BACKGROUND = (16, 17, 16)
PANEL_BACKGROUND = (24, 25, 24)
TEXT = (239, 241, 237)
MUTED = (157, 160, 155)


def read_manifest(path: Path) -> dict:
    with path.open(encoding="utf-8-sig") as stream:
        value = json.load(stream)
    if not isinstance(value, dict) or not isinstance(value.get("states"), list):
        raise ValueError(f"Invalid capture manifest: {path}")
    return value


def load_font(size: int) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    candidates = (
        "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
        "/System/Library/Fonts/Supplemental/Arial.ttf",
        "C:/Windows/Fonts/arial.ttf",
    )
    for candidate in candidates:
        if Path(candidate).is_file():
            return ImageFont.truetype(candidate, size=size)
    return ImageFont.load_default()


def contain(path: Path, logical_size: tuple[int, int]) -> Image.Image:
    if not path.is_file() or path.stat().st_size == 0:
        raise FileNotFoundError(f"Missing native capture: {path}")
    with Image.open(path) as source:
        width, height = source.size
        scale_x = width / logical_size[0]
        scale_y = height / logical_size[1]
        if abs(scale_x - scale_y) > 0.02:
            raise ValueError(
                f"Screenshot aspect ratio does not match its logical viewport: {path} "
                f"pixels={source.size} logical={logical_size}"
            )
        profile = source.info.get("icc_profile")
        if profile:
            try:
                image = ImageCms.profileToProfile(
                    source.convert("RGB"),
                    ImageCms.ImageCmsProfile(io.BytesIO(profile)),
                    ImageCms.createProfile("sRGB"),
                    outputMode="RGB",
                )
            except ImageCms.PyCMSError as error:
                raise ValueError(
                    f"Cannot normalize screenshot color profile: {path}"
                ) from error
        else:
            # Flutter's Linux and Windows capture APIs emit untagged sRGB PNGs.
            image = source.convert("RGB")
    return ImageOps.contain(image, logical_size, method=Image.Resampling.LANCZOS)


def manifest_size(manifest: dict, path: Path) -> tuple[int, int]:
    value = manifest.get("logical_window_size") or manifest.get("capture_size")
    if not isinstance(value, dict):
        raise ValueError(f"Capture manifest has no viewport size: {path}")
    width, height = value.get("width"), value.get("height")
    if not isinstance(width, int) or not isinstance(height, int) or width <= 0 or height <= 0:
        raise ValueError(f"Invalid capture viewport size: {path}")
    return width, height


def main() -> int:
    if len(sys.argv) < 3:
        raise SystemExit(
            "usage: assemble-auth-matrix.py <capture-root> [<capture-root> ...] <output.pdf>"
        )
    roots = [Path(value) for value in sys.argv[1:-1]]
    output = Path(sys.argv[-1])
    font = load_font(28)
    small = load_font(20)
    pages: list[Image.Image] = []
    expected_states: list[str] | None = None
    for root in roots:
        mac_manifest = read_manifest(root / "macos" / "manifest.json")
        linux_manifest = read_manifest(root / "linux" / "manifest.json")
        windows_manifest = read_manifest(root / "windows" / "manifest.json")
        states = mac_manifest["states"]
        if states != linux_manifest["states"] or states != windows_manifest["states"]:
            raise ValueError(f"Native capture state lists differ in {root}")
        if not states or any(not isinstance(state, str) or not state for state in states):
            raise ValueError(f"Capture manifest has no valid states in {root}: {states!r}")
        if expected_states is None:
            expected_states = states
        elif states != expected_states:
            raise ValueError(f"Capture roots use different state lists: {root}")

        expected_size = manifest_size(mac_manifest, root / "macos" / "manifest.json")
        if manifest_size(linux_manifest, root / "linux" / "manifest.json") != expected_size:
            raise ValueError(f"macOS and Linux logical capture sizes differ in {root}")
        if manifest_size(windows_manifest, root / "windows" / "manifest.json") != expected_size:
            raise ValueError(f"macOS and Windows logical capture sizes differ in {root}")

        panel_size = expected_size
        platform_roots = (
            ("Swift", root / "macos" / "swift"),
            ("macOS", root / "macos" / "flutter-macos"),
            ("Linux", root / "linux"),
            ("Windows", root / "windows"),
        )
        for state in states:
            images: list[tuple[Image.Image | None, str | None]] = []
            not_applicable = mac_manifest.get("not_applicable", {})
            for platform, folder in platform_roots:
                reason = None
                if isinstance(not_applicable, dict):
                    platform_states = not_applicable.get(platform.lower())
                    if isinstance(platform_states, dict):
                        value = platform_states.get(state)
                        if isinstance(value, str) and value:
                            reason = value
                images.append((
                    None if reason else contain(folder / f"{state}.png", panel_size),
                    reason,
                ))
            page_width = PADDING * 5 + panel_size[0] * 4
            page_height = PADDING * 2 + HEADER_HEIGHT + panel_size[1]
            page = Image.new("RGB", (page_width, page_height), BACKGROUND)
            draw = ImageDraw.Draw(page)
            draw.text(
                (PADDING, 10),
                f"Desktop comparison · captured state · {state} · {panel_size[0]}×{panel_size[1]}",
                font=font,
                fill=TEXT,
            )
            note = mac_manifest.get("state_notes", {}).get(state)
            if isinstance(note, str) and note:
                draw.text((PADDING, 42), note, font=small, fill=MUTED)
            y = PADDING + HEADER_HEIGHT
            for index, (name, _) in enumerate(platform_roots):
                x = PADDING + index * (panel_size[0] + PADDING)
                draw.text((x + 4, PADDING), name, font=small, fill=MUTED)
                image, reason = images[index]
                panel = Image.new("RGB", panel_size, PANEL_BACKGROUND)
                if image is None:
                    assert reason is not None
                    message = "Not present in this Swift state\n\n" + reason
                    panel_draw = ImageDraw.Draw(panel)
                    bounds = panel_draw.multiline_textbbox(
                        (0, 0), message, font=small, spacing=8, align="center"
                    )
                    text_width = bounds[2] - bounds[0]
                    text_height = bounds[3] - bounds[1]
                    panel_draw.multiline_text(
                        ((panel_size[0] - text_width) / 2,
                         (panel_size[1] - text_height) / 2),
                        message,
                        font=small,
                        fill=MUTED,
                        spacing=8,
                        align="center",
                    )
                else:
                    panel.paste(image, (0, 0))
                page.paste(panel, (x, y))
            pages.append(page)

    output.parent.mkdir(parents=True, exist_ok=True)
    pages[0].save(output, "PDF", resolution=120, save_all=True,
                  append_images=pages[1:])
    print(
        f"DESKTOP_MATRIX_PDF_OK captured_states={len(expected_states or [])} "
        f"viewports={len(roots)} pages={len(pages)} output={output}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
