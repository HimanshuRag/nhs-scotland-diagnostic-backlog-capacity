#!/usr/bin/env python3
"""Download Public Health Scotland diagnostic waiting-time files and verify the pinned release."""
from __future__ import annotations

import argparse
import hashlib
import json
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RAW = ROOT / "data" / "raw"
MANIFEST = ROOT / "data" / "reference" / "source_manifest.json"


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def count_rows(path: Path) -> int:
    import csv
    # The qualifier lookup contains legacy-encoded bytes; read as latin-1 only for counting.
    with path.open(encoding="utf-8-sig", errors="replace", newline="") as f:
        return sum(1 for _ in csv.reader(f)) - 1


def verify_file(path: Path, meta: dict) -> None:
    if not path.exists():
        raise SystemExit(f"Missing {path.name}; run python scripts/download_data.py")
    if sha256(path) != meta["sha256"]:
        raise SystemExit(f"Checksum mismatch for {path.name}. The published file may have been revised.")
    rows = count_rows(path)
    if rows != meta["rows"]:
        raise SystemExit(f"{path.name}: expected {meta['rows']} rows, found {rows}")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--verify", action="store_true", help="verify existing files without downloading")
    args = parser.parse_args()
    RAW.mkdir(parents=True, exist_ok=True)
    manifest = json.loads(MANIFEST.read_text(encoding="utf-8"))
    for meta in manifest["files"]:
        path = RAW / meta["file"]
        if not path.exists() and not args.verify:
            print(f"Downloading {meta['url']}")
            req = urllib.request.Request(meta["url"], headers={"User-Agent": "Mozilla/5.0 (portfolio analysis)"})
            tmp = path.with_suffix(".part")
            try:
                with urllib.request.urlopen(req, timeout=120) as response:
                    tmp.write_bytes(response.read())
                verify_file(tmp, meta)
                tmp.replace(path)
            finally:
                if tmp.exists():
                    tmp.unlink()
        verify_file(path, meta)
        print(f"OK {path.name}")


if __name__ == "__main__":
    main()
