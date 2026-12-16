"""Download every home (Horde) snapshot's item table into data/snapshots/<epoch>.json,
plus the item catalog, vendor goods and recipes (data/items.json, vendor_goods.json, recipes.json).

    python3 scripts/fetch_snapshots.py           # skips snapshots already present

About 0.3 MB per hourly snapshot (~200 MB for a month). data/ is git-ignored.
Each file is written to a .tmp file and renamed when complete, so an interrupted run never
leaves a half-written file behind; just run it again.
"""
import json
import os
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))
import wowapi as w


def save(path, obj):
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(json.dumps(obj))
    os.replace(tmp, path)


def main():
    out = ROOT / "data" / "snapshots"
    out.mkdir(parents=True, exist_ok=True)
    for stale in out.glob("*.tmp"):
        stale.unlink()
    save(ROOT / "data" / "items.json", w.items())
    save(ROOT / "data" / "vendor_goods.json", w.vendor_goods())
    save(ROOT / "data" / "recipes.json", w.recipes())
    snaps = w.snapshots()
    for i, s in enumerate(snaps, 1):
        f = out / f"{s['epoch']}.json"
        if f.exists():
            continue
        save(f, w.snapshot_items(s["epoch"]))
        print(f"[{i}/{len(snaps)}] {s['modified']}")
    print(f"{len(snaps)} snapshots in {out}")


if __name__ == "__main__":
    w.cli(main)
