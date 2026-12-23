"""Writes Info.plist and the merged translations of a locally built app bundle."""
import json
import plistlib
import re
import subprocess
import sys
from pathlib import Path

# Texts naming the project the taskbar code came from describe features this app does not have.
BRAND = re.compile(r"tungsten|钨极|moonbai", re.IGNORECASE)

official, repo, app = map(Path, sys.argv[1:4])
resources = app / "Contents/Resources"

info = plistlib.loads((official / "Contents/Info.plist").read_bytes())
version = re.search(r"<sparkle:shortVersionString>([^<]+)", (repo / "appcast.xml").read_text())[1]
if info["CFBundleShortVersionString"] != version:
    print(f"warning: resources come from DockDoor {info['CFBundleShortVersionString']}, but the source is {version}", file=sys.stderr)
commit = subprocess.run(["git", "-C", repo, "describe", "--always", "--dirty"], capture_output=True, text=True).stdout.strip()
info.update(
    CFBundleIdentifier="com.oat1122.DockDoor",
    CFBundleName="DockDoor Taskbar",
    CFBundleDisplayName="DockDoor Taskbar",
    CFBundleShortVersionString=version,
    CFBundleVersion=f"{version}.1",
    DockDoorForkCommit=commit or "unknown",
    NSAppleEventsUsageDescription="DockDoor uses AppleEvents to fetch music info from Music and Spotify, and to work with Finder and the Trash from the taskbar.",
    SUEnableAutomaticChecks=False,
    SUAutomaticallyUpdate=False,
)
# The upstream feed would replace this fork with the official build.
for key in ("SUFeedURL", "SUPublicEDKey", "SUEnableInstallerLauncherService", "SUEnableDownloaderService"):
    info.pop(key, None)
(app / "Contents/Info.plist").write_bytes(plistlib.dumps(info))
(app / "Contents/PkgInfo").write_text("APPL????")

catalog = repo / "Packages/WindowTaskbar/Resources/Localizable.xcstrings"
if catalog.exists():
    tables = {}
    for key, entry in json.loads(catalog.read_text())["strings"].items():
        for language, value in entry.get("localizations", {}).items():
            unit = value.get("stringUnit")
            if unit and language != "en" and not BRAND.search(key) and not BRAND.search(unit["value"]):
                tables.setdefault(language, {})[key] = unit["value"]
    for language, extra in tables.items():
        folder = resources / f"{language}.lproj"
        if not folder.is_dir():
            continue
        path = folder / "Localizable.strings"
        merged = {}
        if path.exists():
            merged = json.loads(subprocess.run(["plutil", "-convert", "json", "-o", "-", path], capture_output=True, check=True).stdout)
        path.write_bytes(plistlib.dumps({**extra, **merged}))
