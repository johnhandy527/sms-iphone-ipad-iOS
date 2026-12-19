#!/usr/bin/env python3
"""Collect the RVZ converter's dependency license texts for the app bundle."""
import argparse
import json
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    metadata = json.loads(subprocess.check_output([
        "cargo", "metadata", "--locked", "--format-version", "1",
        "--manifest-path", str(ROOT / "rvz/Cargo.toml")
    ], text=True))
    parts = ["License notices for the Sunshine RVZ converter and its Rust dependencies.\n"]
    for package in sorted(metadata["packages"], key=lambda p: (p["name"], p["version"])):
        if not package["source"]:
            continue
        directory = Path(package["manifest_path"]).parent
        files = list(directory.glob("LICENSE*")) + list(directory.glob("COPYING*"))
        for pattern in ("bzip2-*/LICENSE", "xz/COPYING*", "zstd/LICENSE", "zlib/LICENSE"):
            files += list(directory.glob(pattern))
        if package["name"] == "nod":
            files.append(ROOT / "rvz/LICENSE-NOD-MIT")
        parts.append(f"\n==== {package['name']} {package['version']} ({package['license']}) ====\n")
        for file in sorted(set(files)):
            if file.is_file():
                parts.append(f"\n-- {file.name} --\n{file.read_text(encoding='utf-8', errors='replace')}\n")
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text("".join(parts), encoding="utf-8")


if __name__ == "__main__":
    main()
