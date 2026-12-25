#!/usr/bin/env python3
"""Validate the iPhone app with embedded Watch companion and package an unsigned IPA."""

from __future__ import annotations

import hashlib
import plistlib
import sys
import zipfile
from pathlib import Path


def read_info(bundle: Path) -> dict:
    info_path = bundle / "Info.plist"
    if not info_path.is_file():
        raise SystemExit(f"Missing Info.plist in {bundle}")
    with info_path.open("rb") as handle:
        return plistlib.load(handle)


def main() -> int:
    if len(sys.argv) != 3:
        print(f"usage: {sys.argv[0]} <App.app> <output.ipa>", file=sys.stderr)
        return 2

    app = Path(sys.argv[1]).resolve()
    destination = Path(sys.argv[2]).resolve()
    if not app.is_dir():
        raise SystemExit(f"Missing app bundle: {app}")

    phone = read_info(app)
    if phone.get("CFBundleSupportedPlatforms") != ["iPhoneOS"]:
        raise SystemExit(f"Expected iPhoneOS physical-device bundle, got {phone.get('CFBundleSupportedPlatforms')!r}")

    watches = sorted((app / "Watch").glob("*.app"))
    if len(watches) != 1:
        raise SystemExit(f"Expected exactly one embedded Watch app, found {len(watches)}")
    watch = watches[0]
    watch_info = read_info(watch)
    if watch_info.get("CFBundleSupportedPlatforms") != ["WatchOS"]:
        raise SystemExit(f"Expected WatchOS physical-device bundle, got {watch_info.get('CFBundleSupportedPlatforms')!r}")

    phone_id = phone.get("CFBundleIdentifier")
    watch_id = watch_info.get("CFBundleIdentifier")
    if watch_info.get("WKCompanionAppBundleIdentifier") != phone_id:
        raise SystemExit("Watch WKCompanionAppBundleIdentifier does not match the iPhone bundle ID")
    if not isinstance(phone_id, str) or not isinstance(watch_id, str) or not watch_id.startswith(phone_id + "."):
        raise SystemExit("Watch bundle ID is not a child of the iPhone bundle ID")

    for key in ("CFBundleShortVersionString", "CFBundleVersion"):
        if phone.get(key) != watch_info.get(key):
            raise SystemExit(f"Version mismatch for {key}")

    for bundle, info in ((app, phone), (watch, watch_info)):
        executable = info.get("CFBundleExecutable")
        if not isinstance(executable, str) or not (bundle / executable).is_file():
            raise SystemExit(f"Missing executable {executable!r} in {bundle}")

    destination.parent.mkdir(parents=True, exist_ok=True)
    destination.unlink(missing_ok=True)
    with zipfile.ZipFile(destination, "w", zipfile.ZIP_DEFLATED) as archive:
        for file in sorted(app.rglob("*")):
            if file.is_symlink():
                raise SystemExit(f"Refusing to package symlink: {file}")
            if file.is_file():
                archive.write(file, "Payload/" + app.name + "/" + file.relative_to(app).as_posix())

    digest = hashlib.sha256(destination.read_bytes()).hexdigest()
    destination.with_name(destination.name + ".sha256").write_text(
        f"{digest}  {destination.name}\n", encoding="utf-8"
    )
    print(f"{destination} {digest}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
