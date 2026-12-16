#!/usr/bin/env python3
"""Compile the default icon into the unsigned iOS game bundle."""
import argparse
from pathlib import Path
import plistlib
import tempfile

from package_local_ipa import compile_icon


def install_icon(app, artwork, platform, minimum_os):
    app = Path(app)
    plist_path = app / "Info.plist"
    with plist_path.open("rb") as stream:
        info = plistlib.load(stream)
    with tempfile.TemporaryDirectory(prefix="sunshine-icon-") as temporary:
        icons = compile_icon(Path(artwork), app, temporary, platform=platform,
                             minimum_os=minimum_os, full_bleed=True)
    for key in ("CFBundleIcons", "CFBundleIcons~ipad"):
        primary = icons.get(key, {}).get("CFBundlePrimaryIcon", {})
        if primary.get("CFBundleIconName") != "AppIcon" or not primary.get("CFBundleIconFiles"):
            raise ValueError(f"Asset compiler did not produce {key} metadata")
    if not (app / "Assets.car").is_file():
        raise ValueError("Asset compiler did not produce Assets.car")
    info.update(icons)
    with plist_path.open("wb") as stream:
        plistlib.dump(info, stream)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app", type=Path, required=True)
    parser.add_argument("--artwork", type=Path, required=True)
    parser.add_argument("--platform", choices=("iphoneos", "iphonesimulator"), required=True)
    parser.add_argument("--minimum-os", required=True)
    args = parser.parse_args()
    install_icon(args.app, args.artwork, args.platform, args.minimum_os)


if __name__ == "__main__":
    main()
