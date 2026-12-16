#!/usr/bin/env python3
"""Inventory selected macOS bundle metadata and hash disk image files."""

import argparse
import hashlib
import json
import os
import plistlib
import re
import stat
import subprocess
from itertools import islice
from pathlib import Path
from xml.parsers.expat import ExpatError


MAX_PLIST_BYTES = 1024 * 1024
MAX_COMPONENT_ENTRIES = 256
COMPONENT_DIRECTORIES = (
    "Frameworks",
    "Helpers",
    "PlugIns",
    "XPCServices",
    "Library/LoginItems",
    "Library/SystemExtensions",
)
COMPONENT_SUFFIXES = {
    ".app", ".appex", ".bundle", ".docktileplugin", ".dylib", ".framework", ".plugin", ".systemextension", ".xpc",
}
USAGE_DESCRIPTION_KEY = re.compile(r"NS[A-Za-z0-9]+UsageDescription(?:-[A-Za-z0-9]+)?")
BUNDLE_FIELDS = (
    ("CFBundleIdentifier", "bundle_id"),
    ("CFBundleShortVersionString", "version"),
    ("CFBundleVersion", "build"),
    ("LSMinimumSystemVersion", "minimum_macos"),
)


def bundle_child(bundle, relative_path):
    child = bundle
    for part in relative_path.split("/"):
        child /= part
        if child.is_symlink():
            raise ValueError(f"Skipped symbolic link at {child.relative_to(bundle)}")
    return child


def read_info_plist(bundle):
    path = bundle_child(bundle, "Contents/Info.plist")
    if not path.is_file():
        raise ValueError("Contents/Info.plist must be a regular file")
    with path.open("rb") as stream:
        data = stream.read(MAX_PLIST_BYTES + 1)
    if len(data) > MAX_PLIST_BYTES:
        raise ValueError("Contents/Info.plist exceeded the 1 MiB limit")
    try:
        info = plistlib.loads(data)
    except (ExpatError, OverflowError, RecursionError, ValueError, plistlib.InvalidFileException) as exc:
        raise ValueError("Contents/Info.plist could not be parsed") from exc
    if not isinstance(info, dict):
        raise ValueError("Contents/Info.plist must contain a property dictionary")
    return info


def executable_architectures(bundle, executable):
    if not isinstance(executable, str) or not executable or executable in {".", ".."} or "/" in executable:
        raise ValueError("CFBundleExecutable must name one file in Contents/MacOS")
    path = bundle_child(bundle, f"Contents/MacOS/{executable}")
    if not path.is_file():
        raise ValueError("The declared main executable is missing or is not a regular file")
    try:
        result = subprocess.run(
            ["/usr/bin/lipo", "-archs", str(path)],
            capture_output=True,
            check=True,
            text=True,
            timeout=5,
        )
    except (OSError, subprocess.SubprocessError) as exc:
        raise ValueError("The main executable architecture could not be read by lipo") from exc
    return sorted(set(result.stdout.split()))


def component_inventory(bundle, warnings):
    components = {}
    for folder in COMPONENT_DIRECTORIES:
        try:
            directory = bundle_child(bundle, f"Contents/{folder}")
            if not directory.exists():
                continue
            with os.scandir(directory) as directory_entries:
                entries = list(islice(directory_entries, MAX_COMPONENT_ENTRIES + 1))
        except (OSError, ValueError):
            warnings.append(f"Could not read Contents/{folder} without following links")
            continue
        if len(entries) > MAX_COMPONENT_ENTRIES:
            warnings.append(f"Contents/{folder} exceeded the {MAX_COMPONENT_ENTRIES} entry limit")
        names = []
        for entry in entries[:MAX_COMPONENT_ENTRIES]:
            if Path(entry.name).suffix.lower() not in COMPONENT_SUFFIXES:
                continue
            if entry.is_symlink():
                warnings.append(f"Skipped symbolic link at Contents/{folder}/{entry.name}")
            elif entry.is_dir(follow_symlinks=False) or entry.is_file(follow_symlinks=False):
                names.append(entry.name)
        if names:
            components[folder] = sorted(names)
    return components


def inspect_bundle(bundle):
    if not bundle.is_dir():
        raise ValueError("The .app target must be a directory")
    info = read_info_plist(bundle)
    warnings = []
    result = {"kind": "app", "warnings": warnings}
    for key, label in BUNDLE_FIELDS:
        value = info.get(key)
        if isinstance(value, str):
            result[label] = value
    result["privacy_usage_keys"] = sorted(
        key for key in info if isinstance(key, str) and USAGE_DESCRIPTION_KEY.fullmatch(key)
    )
    try:
        result["architectures"] = executable_architectures(bundle, info.get("CFBundleExecutable"))
    except ValueError as exc:
        result["architectures"] = []
        warnings.append(str(exc))
    result["components"] = component_inventory(bundle, warnings)
    result["coverage"] = {
        "status": "partial" if warnings else "complete-within-scope",
        "scope": "Selected main Info.plist fields and privacy key names, main executable architecture, direct components in standard directories",
        "component_directories": list(COMPONENT_DIRECTORIES),
        "max_entries_per_component_directory": MAX_COMPONENT_ENTRIES,
    }
    return result


def inspect_disk_image(path):
    if not path.is_file():
        raise ValueError("The .dmg target must be a regular file")
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        before = os.fstat(stream.fileno())
        if not stat.S_ISREG(before.st_mode):
            raise ValueError("The .dmg target must be a regular file")
        bytes_read = 0
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
            bytes_read += len(chunk)
        after = os.fstat(stream.fileno())
    if before.st_size != bytes_read or before.st_size != after.st_size or before.st_mtime_ns != after.st_mtime_ns:
        raise ValueError("The disk image changed while it was being read")
    return {
        "kind": "dmg",
        "size_bytes": bytes_read,
        "sha256": digest.hexdigest(),
        "coverage": {"status": "complete-within-scope", "scope": "File bytes for size and SHA-256"},
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("targets", nargs="+", type=Path, metavar="APP_OR_DMG")
    args = parser.parse_args()
    items = []
    for target in args.targets:
        try:
            suffix = target.suffix.lower()
            if suffix not in {".app", ".dmg"}:
                raise ValueError("Expected an .app bundle or a .dmg file")
            path = target.expanduser().resolve(strict=True)
            observations = inspect_bundle(path) if suffix == ".app" else inspect_disk_image(path)
            items.append({"target": target.name, **observations})
        except (OSError, ValueError) as exc:
            items.append({"target": target.name, "error": str(exc)})
    print(json.dumps(items, indent=2))
    return int(any("error" in item for item in items))


if __name__ == "__main__":
    raise SystemExit(main())
