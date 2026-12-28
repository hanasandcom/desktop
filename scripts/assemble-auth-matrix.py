#!/usr/bin/env python3
"""Assemble one four-platform screenshot page for every captured app state.

The manifests define the available state coverage. This script deliberately
does not infer or claim that the manifests cover every screen in the app.
"""

from __future__ import annotations

import hashlib
import io
import json
import sys
from pathlib import Path

from PIL import Image, ImageCms, ImageChops, ImageStat
from reportlab.lib.utils import ImageReader, simpleSplit
from reportlab.pdfgen.canvas import Canvas


PADDING = 24
HEADER_HEIGHT = 148
BACKGROUND = "#101110"
PANEL_BACKGROUND = "#181918"
TEXT = "#eff1ed"
MUTED = "#adb5ae"


def read_manifest(path: Path) -> dict:
    with path.open(encoding="utf-8-sig") as stream:
        value = json.load(stream)
    if not isinstance(value, dict) or not isinstance(value.get("states"), list):
        raise ValueError(f"Invalid capture manifest: {path}")
    return value


def native_image(path: Path, logical_size: tuple[int, int]) -> Image.Image:
    if not path.is_file() or path.stat().st_size == 0:
        raise FileNotFoundError(f"Missing native capture: {path}")
    with Image.open(path) as source:
        width, height = source.size
        scale_x = width / logical_size[0]
        scale_y = height / logical_size[1]
        if scale_x != scale_y or scale_x not in (1, 2):
            raise ValueError(
                f"Screenshot scale does not match its logical viewport: {path} "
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


def gallery_sample(image: Image.Image) -> Image.Image:
    # Only inspect the grid, excluding navigation, toolbar, and edge controls.
    w, h = image.size
    sample = image.crop((w // 2, h // 3, w * 9 // 10, h * 4 // 5)).convert("L").resize((96, 64))
    if ImageStat.Stat(sample).stddev[0] < 12:
        raise ValueError("Library capture has no visible photo detail")
    return sample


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
    document = Canvas(str(output), pageCompression=1)
    document.setTitle("Hanasand Desktop | Partial native comparison")
    page_count = 0
    expected_states: list[str] | None = None
    for root in roots:
        mac_manifest = read_manifest(root / "macos" / "manifest.json")
        linux_manifest = read_manifest(root / "linux" / "manifest.json")
        windows_manifest = read_manifest(root / "windows" / "manifest.json")
        states = mac_manifest["states"]
        if states != linux_manifest["states"] or states != windows_manifest["states"]:
            raise ValueError(f"Native capture state lists differ in {root}")
        if (not states or any(not isinstance(state, str) or not state for state in states)
                or len(set(states)) != len(states)):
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
        gallery_samples = {}
        fingerprints: dict[str, dict[str, bytes]] = {name: {} for name, _ in platform_roots}
        for state in states:
            # Keep native image pixels and searchable headings. The previous
            # raster-page list retained every uncompressed page until save.
            page_count += 1
            width, height = panel_size
            page_width = PADDING * 5 + width * 4
            page_height = PADDING + HEADER_HEIGHT + height
            document.setPageSize((page_width, page_height))
            document.setFillColor(BACKGROUND)
            document.rect(0, 0, page_width, page_height, fill=1, stroke=0)
            title = state.removeprefix("top-").replace("-", " ").capitalize()
            viewport = f"{width} × {height}"
            key = f"screen-{page_count}"
            document.bookmarkPage(key)
            document.addOutlineEntry(f"{title} | {viewport}", key)
            document.setFillColor(TEXT)
            document.setFont("Helvetica-Bold", 36)
            document.drawString(PADDING, page_height - 48, title)
            document.setFont("Helvetica", 22)
            document.setFillColor(MUTED)
            document.drawRightString(page_width - PADDING, page_height - 46,
                                     f"Partial comparison   /   {viewport}   /   {page_count:03}")
            note = mac_manifest.get("state_notes", {}).get(state)
            if note:
                document.setFont("Helvetica", 20)
                document.drawString(PADDING, page_height - 82, note)
            exceptions = mac_manifest.get("not_applicable", {})
            for index, (name, folder) in enumerate(platform_roots):
                x = PADDING + index * (width + PADDING)
                document.setFont("Helvetica-Bold", 26)
                document.setFillColor(TEXT)
                document.drawString(x, height + PADDING + 16, name)
                reason = exceptions.get(name.lower(), {}).get(state)
                if reason:
                    document.setFillColor(PANEL_BACKGROUND)
                    document.rect(x, PADDING, width, height, fill=1, stroke=0)
                    document.setFillColor(MUTED)
                    document.setFont("Helvetica", 24)
                    lines = simpleSplit(reason, "Helvetica", 24, width - 80)
                    for line_index, line in enumerate(lines):
                        y = PADDING + height / 2 + (len(lines) - 1) * 16 - line_index * 32
                        document.drawCentredString(x + width / 2, y, line)
                    continue
                with native_image(folder / f"{state}.png", panel_size) as image:
                    if state in ("gallery-populated", "gallery-oldest"):
                        sample = gallery_sample(image)
                        if name in gallery_samples:
                            delta = ImageChops.difference(sample, gallery_samples[name])
                            if ImageStat.Stat(delta).mean[0] < 5:
                                raise ValueError(f"{name} Library grid did not move in {root}")
                        gallery_samples[name] = sample
                    fingerprints[name][state] = hashlib.sha256(image.tobytes()).digest()
                    document.drawImage(ImageReader(image), x, PADDING, width, height)
            document.showPage()
        # Identical individual screens are possible. A whole duplicated
        # platform set needs provenance review before it can be used.
        for index, (name, _) in enumerate(platform_roots):
            current = fingerprints[name]
            for other, _ in platform_roots[:index]:
                common = current.keys() & fingerprints[other].keys()
                if len(common) >= 3 and all(current[k] == fingerprints[other][k] for k in common):
                    raise ValueError(f"Identical capture sets for {name} and {other} in {root}")
            for start, scrolled in (
                ("top-chat", "chat-history-scrolled"),
                ("vm-inventory", "vm-inventory-scrolled"),
                ("chat-vm-targets", "chat-vm-targets-scrolled"),
            ):
                if scrolled in current and current[scrolled] == current.get(start):
                    raise ValueError(f"{name} did not scroll {start} in {root}")
            if "mail-sent" in current and current["mail-sent"] == current.get("top-mail"):
                raise ValueError(f"{name} did not leave Inbox for Sent in {root}")
            for family in (
                ("top-mail", "mail-sent", "mail-unread", "mail-starred", "mail-selected", "mail-multiselect", "mail-search"),
                ("top-chat", "chat-tools-expanded", "chat-tools-compact"),
                ("contact", "contact-ready", "contact-sending", "contact-error", "contact-received"),
                ("top-help", "faq-alerts", "faq-empty"),
                ("policy-privacy", "policy-cookies", "policy-security", "policy-terms"),
            ):
                seen = {}
                for state in family:
                    if state not in current:
                        continue
                    digest = current[state]
                    if digest in seen:
                        raise ValueError(f"{name} repeated {seen[digest]} for {state} in {root}")
                    seen[digest] = state
            if "top-gallery" in current:
                for state in current:
                    if state.startswith("gallery-") and current[state] == current["top-gallery"]:
                        raise ValueError(f"{name} did not leave All photos for {state} in {root}")
    document.save()
    print(
        f"DESKTOP_MATRIX_PDF_OK captured_states={len(expected_states or [])} "
        f"viewports={len(roots)} pages={page_count} output={output}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
