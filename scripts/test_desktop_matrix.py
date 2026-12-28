"""Synthetic fixtures for the PDF assembler only. No native parity claims."""
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from PIL import Image
from pypdf import PdfReader


class MatrixTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.pdf = self.root / "test.pdf"
        self.states = ["top-gallery", "gallery-images", "gallery-videos", "top-mail", "mail-sent",
                       "contact", "contact-ready", "contact-sending", "contact-error", "contact-received",
                       "vm-inventory", "vm-inventory-scrolled",
                       "top-chat", "chat-tools-expanded", "chat-tools-compact"]
        for index, directory in enumerate(("macos/swift", "macos/flutter-macos", "linux", "windows")):
            target = self.root / directory
            target.mkdir(parents=True)
            scale = 2 if index < 2 else 1
            for n, state in enumerate(self.states):
                with Image.new("RGB", (400 * scale, 280 * scale), (index * 40, n * 14, 100)) as sample:
                    sample.save(target / f"{state}.png")
            (self.root / directory.split("/")[0] / "manifest.json").write_text(json.dumps({
                "states": self.states, "logical_window_size": {"width": 400, "height": 280}
            }))

    def assemble(self, error=None):
        result = subprocess.run([sys.executable, Path(__file__).with_name("assemble-auth-matrix.py"),
                                 self.root, self.pdf], capture_output=True, text=True)
        if error:
            self.assertNotEqual(result.returncode, 0)
            self.assertIn(error, result.stderr)
            self.assertFalse(self.pdf.exists())
        else:
            self.assertEqual(result.returncode, 0, result.stderr)

    def test_native_sizes_and_order(self):
        self.assemble()
        pdf = PdfReader(self.pdf)
        self.assertEqual(len(pdf.outline), len(self.states))
        self.assertEqual(len(pdf.pages), len(self.states))
        for page in pdf.pages:
            self.assertEqual(page.extract_text().splitlines()[-4:], ["Swift", "macOS", "Linux", "Windows"])
            self.assertEqual(sorted(img.image.width for img in page.images), [400, 400, 800, 800])

    def test_stuck_tools_panel(self):
        path = self.root / "macos/swift"
        (path / "chat-tools-compact.png").write_bytes((path / "chat-tools-expanded.png").read_bytes())
        self.assemble("chat-tools-compact")

    def test_wrong_size(self):
        Image.new("RGB", (380, 280)).save(self.root / "linux/top-gallery.png")
        self.assemble("Screenshot scale")

    def test_stuck_filter(self):
        path = self.root / "windows"
        (path / "gallery-images.png").write_bytes((path / "top-gallery.png").read_bytes())
        self.assemble("did not leave All photos")

    def test_stuck_mailbox(self):
        path = self.root / "macos/swift"
        (path / "mail-sent.png").write_bytes((path / "top-mail.png").read_bytes())
        self.assemble("did not leave Inbox")

    def test_receipt_still_showing_error(self):
        path = self.root / "macos/flutter-macos"
        (path / "contact-received.png").write_bytes((path / "contact-error.png").read_bytes())
        self.assemble("repeated contact-error for contact-received")

    def test_stuck_vm_inventory(self):
        path = self.root / "macos/swift"
        (path / "vm-inventory-scrolled.png").write_bytes((path / "vm-inventory.png").read_bytes())
        self.assemble("Swift did not scroll vm-inventory")

    def test_duplicate_platform(self):
        for file in (self.root / "linux").glob("*.png"):
            (self.root / "windows" / file.name).write_bytes(file.read_bytes())
        self.assemble("Identical capture sets")


if __name__ == "__main__":
    unittest.main()
