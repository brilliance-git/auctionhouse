"""Download every snapshot's item table into data/snapshots/<epoch>.json
(home AH) and data/neutral_snapshots/<epoch>.json (neutral AH).

    python3 scripts/fetch_snapshots.py           # skips files already present
    python3 scripts/fetch_snapshots.py --home    # home AH only
Roughly 9 MB per day of hourly snapshots per house. data/ is git-ignored.
"""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))
import wowapi as w

(ROOT / "data").mkdir(exist_ok=True)
(ROOT / "data" / "items.json").write_text(json.dumps(w.items()))
houses = [("snapshots", False)] + ([] if "--home" in sys.argv else [("neutral_snapshots", True)])
for folder, neutral in houses:
    out = ROOT / "data" / folder
    out.mkdir(parents=True, exist_ok=True)
    snaps = w.snapshots(neutral=neutral)
    for i, s in enumerate(snaps, 1):
        f = out / f"{s['epoch']}.json"
        if f.exists():
            continue
        f.write_text(json.dumps(w.snapshot_items(s["epoch"], neutral=neutral)))
        print(f"[{folder} {i}/{len(snaps)}] {s['modified']}")
    print(f"{len(snaps)} snapshots in {out}")
