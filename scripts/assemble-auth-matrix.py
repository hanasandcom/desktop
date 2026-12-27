#!/usr/bin/env python3
"""Assemble the initial signed-out native screenshot comparison PDF."""

from __future__ import annotations

import json
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont, ImageOps


PLATFORMS = ("swift", "macOS", "Linux", "Windows")
PANEL_SIZE = (1080, 752)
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


def contain(path: Path) -> Image.Image:
    if not path.is_file() or path.stat().st_size == 0:
        raise FileNotFoundError(f"Missing native capture: {path}")
    with Image.open(path) as source:
        image = source.convert("RGB")
    return ImageOps.contain(image, PANEL_SIZE, method=Image.Resampling.LANCZOS)


def main() -> int:
    if len(sys.argv) != 3:
        raise SystemExit("usage: assemble-auth-matrix.py <capture-root> <output.pdf>")
    root = Path(sys.argv[1])
    output = Path(sys.argv[2])
    mac_manifest = read_manifest(root / "macos" / "manifest.json")
    linux_manifest = read_manifest(root / "linux" / "manifest.json")
    windows_manifest = read_manifest(root / "windows" / "manifest.json")
    states = mac_manifest["states"]
    if states != linux_manifest["states"] or states != windows_manifest["states"]:
        raise ValueError("Native capture state lists differ across platforms")
    expected_states = ["sign-in", "sign-in-empty-error", "sign-up", "recovery-code"]
    if states != expected_states:
        raise ValueError(f"Unexpected signed-out auth state list: {states!r}")

    font = load_font(28)
    small = load_font(20)
    pages: list[Image.Image] = []
    page_width = PADDING * 5 + PANEL_SIZE[0] * 4
    page_height = PADDING * 2 + HEADER_HEIGHT + PANEL_SIZE[1]
    roots = (
        root / "macos" / "swift",
        root / "macos" / "flutter-macos",
        root / "linux",
        root / "windows",
    )

    for state in states:
        page = Image.new("RGB", (page_width, page_height), BACKGROUND)
        draw = ImageDraw.Draw(page)
        draw.text((PADDING, 10), f"Signed-out auth comparison · {state}",
                  font=font, fill=TEXT)
        y = PADDING + HEADER_HEIGHT
        for index, (name, folder) in enumerate(zip(PLATFORMS, roots, strict=True)):
            x = PADDING + index * (PANEL_SIZE[0] + PADDING)
            draw.text((x + 4, PADDING), name, font=small, fill=MUTED)
            image = contain(folder / f"{state}.png")
            panel = Image.new("RGB", PANEL_SIZE, PANEL_BACKGROUND)
            panel.paste(image, ((PANEL_SIZE[0] - image.width) // 2,
                                (PANEL_SIZE[1] - image.height) // 2))
            page.paste(panel, (x, y))
        pages.append(page)

    output.parent.mkdir(parents=True, exist_ok=True)
    pages[0].save(output, "PDF", resolution=120, save_all=True,
                  append_images=pages[1:])
    print(f"AUTH_MATRIX_PREVIEW_PDF_OK states={len(states)} output={output}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
