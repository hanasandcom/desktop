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

from PIL import Image, ImageCms
from reportlab.lib.utils import ImageReader, simpleSplit
from reportlab.pdfgen.canvas import Canvas


PADDING = 24
HEADER_HEIGHT = 94
BACKGROUND = (16, 17, 16)
TEXT = (239, 241, 237)
MUTED = (157, 160, 155)


def read_manifest(path: Path) -> dict:
    with path.open(encoding="utf-8-sig") as stream:
        value = json.load(stream)
    if not isinstance(value, dict) or not isinstance(value.get("states"), list):
        raise ValueError(f"Invalid capture manifest: {path}")
    return value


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
    return image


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
    output.parent.mkdir(parents=True, exist_ok=True)
    pdf = Canvas(str(output), pageCompression=1)
    pdf.setTitle("Desktop comparison · partial native capture matrix")
    page_count = 0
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
        if len(set(states)) != len(states):
            raise ValueError(f"Duplicate capture states in {root}")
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
            page_count += 1
            pdf.setPageSize((page_width, page_height))
            pdf.setFillColorRGB(*(v / 255 for v in BACKGROUND))
            pdf.rect(0, 0, page_width, page_height, stroke=0, fill=1)
            pdf.setFillColorRGB(*(v / 255 for v in TEXT))
            pdf.setFont("Helvetica-Bold", 28)
            pdf.drawString(PADDING, page_height - 34,
                           f"{page_count:03}   {state}   ·   {panel_size[0]}×{panel_size[1]}")
            pdf.bookmarkPage(f"page-{page_count}")
            pdf.addOutlineEntry(f"{state} ({panel_size[0]}×{panel_size[1]})", f"page-{page_count}")
            pdf.setFont("Helvetica", 20)
            pdf.setFillColorRGB(*(v / 255 for v in MUTED))
            note = mac_manifest.get("state_notes", {}).get(state)
            if isinstance(note, str) and note:
                pdf.drawString(PADDING, page_height - 62, note)
            for index, (name, _) in enumerate(platform_roots):
                x = PADDING + index * (panel_size[0] + PADDING)
                pdf.drawString(x, PADDING + panel_size[1] + 12, name)
                image, reason = images[index]
                if image is None:
                    assert reason is not None
                    lines = simpleSplit(reason, "Helvetica", 20, panel_size[0] - 48)
                    for line_number, line in enumerate(lines):
                        pdf.drawCentredString(x + panel_size[0] / 2,
                            PADDING + panel_size[1] / 2 - line_number * 26, line)
                else:
                    # Embed native pixels losslessly, including 2x screenshots.
                    pdf.drawImage(ImageReader(image), x, PADDING, *panel_size,
                                  preserveAspectRatio=True)
                    image.close()
            pdf.showPage()
    pdf.save()
    print(
        f"DESKTOP_MATRIX_PDF_OK captured_states={len(expected_states or [])} "
        f"viewports={len(roots)} pages={page_count} output={output}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
