"""Write addon/KiwiFarm/Prices.lua: Horde AH prices for the KiwiFarm "Horde AH" price source.

    python3 scripts/kiwifarm_prices.py              # last 7 days, writes addon/KiwiFarm/Prices.lua
    python3 scripts/kiwifarm_prices.py --days 3

Each price is the median of the item's lowest listed price over the period (sampled from up
to 28 snapshots), after the 5% AH cut, in copper. The addon values a looted item at
max(vendor, this price), the same rule as scripts/kiwifarm_report.py. Copy the file into
Interface/AddOns/KiwiFarm/ and /reload; `/kfarm prices` shows its age.

It also writes the selling-speed history the addon uses to weigh selling an item against
disenchanting it:
  KiwiFarmPosts  2-hour postings per sale = units posted / units sold in the sampled snapshots
                 (wowapi.posts_per_sale; 1 / the chance a posting sells), items above 1.05
  KiwiFarmLot    the usual listing size (median qty / median lots), items above 1.5
The addon takes off the deposits lost on expired postings (Forever: 5% of the vendor price per
posting, refunded on sale) and the time to repost them (/kfarm de repost, /kfarm de gph).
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

    prices, new, sold, qtys, lots = {}, {}, {}, {}, {}
    for n, epoch in enumerate(picked, 1):
        t = w.snapshot_items(epoch)
        cols = t["columns"]
        i_id, i_min = cols.index("item_id"), cols.index("min_price")
        diffed = w.is_diffed(t)
        for row in t["rows"]:
            if row[i_min]:
                prices.setdefault(row[i_id], []).append(row[i_min])
                d0 = dict(zip(cols, row))
                qtys.setdefault(row[i_id], []).append(d0["qty"] or 0)
                lots.setdefault(row[i_id], []).append(d0["lots"] or 0)
            if diffed:
                d = dict(zip(cols, row))
                new[row[i_id]] = new.get(row[i_id], 0) + (d["new_qty"] or 0)
                sold[row[i_id]] = sold.get(row[i_id], 0) + w.est_sold(d)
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
    posts, lot = {}, {}
    for iid in sorted(prices):
        if new.get(iid):
            pps = w.posts_per_sale({"new_d": new[iid], "sold_d": sold.get(iid, 0)})
            if pps > 1.05:
                posts[iid] = pps
        size = w.units_per_listing({"qty": st.median(qtys[iid]), "lots": st.median(lots[iid])})
        if size > 1.5:
            lot[iid] = size
    lines += ["-- 2-hour postings per sale (units posted / units sold; 1 / the chance a posting sells).",
              f"-- Forever deposit: {w.DEPOSIT_2H:.0%} of vendor price per posting, refunded on sale.",
              "KiwiFarmPosts = {"]
    lines += [f"\t[{iid}] = {v:.1f}," for iid, v in posts.items()]
    lines += ["}", "-- usual listing size (median qty / median lots)", "KiwiFarmLot = {"]
    lines += [f"\t[{iid}] = {v:.0f}," for iid, v in lot.items()]
    lines.append("}")
    Path(args.out).write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"wrote {args.out}: {len(prices)} items, {len(posts)} with postings per sale, {len(lot)} listing sizes")


if __name__ == "__main__":
    w.cli(main)
