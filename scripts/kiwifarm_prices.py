"""Write addon/KiwiFarm/Prices.lua: Horde AH prices for the KiwiFarm "Horde AH" price source.

    python3 scripts/kiwifarm_prices.py              # last 7 days, writes addon/KiwiFarm/Prices.lua
    python3 scripts/kiwifarm_prices.py --days 3

Each price is the median of the item's lowest listed price over the period (sampled from up
to 28 snapshots), after the 5% AH cut, in copper. The addon values a looted item at
max(vendor, this price), the same rule as scripts/kiwifarm_report.py. Copy the file into
Interface/AddOns/KiwiFarm/ and /reload; `/kfarm prices` shows its age.
"""
import argparse
import statistics as st
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))
import wowapi as w

AH_CUT = w.AH_CUT


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--days", type=float, default=7)
    ap.add_argument("--samples", type=int, default=28, help="snapshots to sample (default 28)")
    ap.add_argument("--out", default=str(ROOT / "addon" / "KiwiFarm" / "Prices.lua"))
    args = ap.parse_args()

    since = int(time.time() - args.days * 86400)
    snaps = [s["epoch"] for s in w.snapshots(since=since)]
    if not snaps:
        sys.exit("no snapshots in that period")
    step = max(1, len(snaps) // args.samples)
    picked = snaps[::step][-args.samples:]
    if picked[-1] != snaps[-1]:
        picked.append(snaps[-1])

    prices = {}
    for n, epoch in enumerate(picked, 1):
        t = w.snapshot_items(epoch)
        cols = t["columns"]
        i_id, i_min = cols.index("item_id"), cols.index("min_price")
        for row in t["rows"]:
            if row[i_min]:
                prices.setdefault(row[i_id], []).append(row[i_min])
        print(f"\rsnapshot {n}/{len(picked)}", end="", file=sys.stderr)
    print(file=sys.stderr)

    updated = picked[-1]
    lines = [
        "-- Horde AH prices for KiwiFarm, written by scripts/kiwifarm_prices.py. Do not edit.",
        f"-- {len(prices)} items: median lowest price over {args.days:g} days "
        f"({len(picked)} snapshots), after the 5% AH cut, in copper.",
        f"-- Latest snapshot: {time.strftime('%Y-%m-%d %H:%M UTC', time.gmtime(updated))}",
        "KiwiFarmPrices = {",
        f"\tupdated = {updated},",
    ]
    for iid in sorted(prices):
        lines.append(f"\t[{iid}] = {int(st.median(prices[iid]) * AH_CUT)},")
    lines.append("}")
    Path(args.out).write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"wrote {args.out}: {len(prices)} items")


if __name__ == "__main__":
    w.cli(main)
