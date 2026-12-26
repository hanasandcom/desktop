"""Check the unsigned Hanasand package before handing it to a Store owner."""
import argparse
import base64
import hashlib
from pathlib import Path
import re
import struct
import xml.etree.ElementTree as ET
from zipfile import ZipFile


def require(ok, message):
    if not ok:
        raise ValueError(message)


def check_blocks(package):
    block_map = ET.fromstring(package.read("AppxBlockMap.xml"))
    require(block_map.get("HashMethod") == "http://www.w3.org/2001/04/xmlenc#sha256",
            "Expected SHA-256 block map")
    names = package.namelist()
    require(len(names) == len(set(n.casefold() for n in names)), "Ambiguous paths")
    remaining = set(names) - {"AppxBlockMap.xml", "[Content_Types].xml"}
    for entry in block_map.findall("{*}File"):
        path = entry.attrib["Name"].replace("\\", "/")
        require(path in remaining, f"Unexpected block map path {path}")
        remaining.remove(path)
        require(package.getinfo(path).file_size == int(entry.attrib["Size"]), path)
        with package.open(path) as data:
            for block in entry.findall("{*}Block"):
                content = data.read(65536)
                digest = base64.b64encode(hashlib.sha256(content).digest()).decode()
                require(content and digest == block.attrib["Hash"], f"Bad block in {path}")
            require(not data.read(1), f"Missing block in {path}")
    require(not remaining, f"Unmapped files {remaining}")


def verify(args):
    with ZipFile(args.package) as package:
        check_blocks(package)
        manifest = ET.fromstring(package.read("AppxManifest.xml"))
        identity = manifest.find("{*}Identity")
        publisher_name = manifest.findtext("{*}Properties/{*}PublisherDisplayName")
        actual = (identity.attrib["Name"], identity.attrib["Publisher"], publisher_name)
        test = ("Example.HanasandDesktopTest", "CN=Example Test Publisher", "Example Test Publisher")
        expected = (args.identity, args.publisher, args.publisher_display_name)
        if args.test_identity:
            require(not any(expected) and actual == test, "Expected test identity only")
        else:
            require(actual == expected and all(a and a != b for a, b in zip(actual, test)),
                    "Supply all three matching Partner Center values. Test identities are excluded.")
        spec = (Path(__file__).resolve().parents[1] / "pubspec.yaml").read_text()
        version = re.search(r"^version:\s*(\d+\.\d+\.\d+)", spec, re.M)[1] + ".0"
        require(identity.get("Version") == version and identity.get("ProcessorArchitecture") == "x64",
                "Version or architecture mismatch")
        app = manifest.find("{*}Applications/{*}Application")
        exe = app.attrib["Executable"].replace("\\", "/")
        require(exe == "App/hanasand_desktop.exe", "Unexpected executable")
        for path in [exe, "App/flutter_windows.dll", "App/pdfium.dll"]:
            data = package.read(path)
            offset = struct.unpack_from("<I", data, 60)[0]
            require(data[:2] == b"MZ" and data[offset:offset + 6] == b"PE\0\0\x64\x86", path)
        for path in ["App/data/app.so", "App/data/icudtl.dat", "Assets/Logo150.png",
                     "Assets/Logo44.png", "Assets/Logo50.png"]:
            require(package.getinfo(path).file_size > 0, path)
        print(f"Verified unsigned {actual[0]} {version} x64 package and SHA-256 block map")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("package", type=Path)
    parser.add_argument("--test-identity", action="store_true")
    parser.add_argument("--identity")
    parser.add_argument("--publisher")
    parser.add_argument("--publisher-display-name")
    verify(parser.parse_args())
