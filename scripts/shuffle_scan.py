"""Shuffle scan: which recipes turn AH materials into more gold than they cost?

    python3 scripts/shuffle_scan.py                     # every profession, top 15 per exit
    python3 scripts/shuffle_scan.py --prof Leatherworking --prof Blacksmithing
    python3 scripts/shuffle_scan.py --cast 3 --batch 50 --top 30
    python3 scripts/shuffle_scan.py --include-sod       # also Season of Discovery recipes

Each recipe's output is valued at the best of three exits:
  disenchant  expected value of the mats (Classic disenchant table, see DE below), after the 5% cut
  vendor      the item's vendor price
  AH          the item's own AH price after the 5% cut (only if it sold >= --min-sold a day)

Prices: the median of each item's lowest AH price over the last --hours snapshots (default 24,
so one spike doesn't count). Reagents a vendor sells without limit use the cheaper of vendor
and AH. Horde AH only.

Columns:
  cost / value / profit   per craft
  g/h                     THE ranking number: gold per hour of crafting, for one hour a day.
                          It is profit x crafts per hour you can actually sell. Crafts per hour =
                          3600 / (--cast + --de-cast for the disenchant exit), capped for the AH
                          and disenchant exits at --share (default 10%) of what that market sells
                          per day. The API has no cast times: --cast defaults to 5 s, --de-cast
                          to 3 s; set them from your tooltips. Buying and selling time is not counted.
  depth                   how many crafts the reagents listed right now cover (thinnest reagent)
  seen                    "yes" if the crafted item was listed in the window; "?" if not, which
                          can mean a BoP item, a vendor-only exit, or a recipe not in the game.
                          Check the pattern exists before you buy anything.

Left out by default:
  - Season of Discovery recipes (category "SEASON OF DISCOVERY" in /v1/recipes): the API lists
    them, but they are not on Forever.
  - Cooldown crafts (Mooncloth, transmutes, ...) are shown in their own list, since you can make
    only one per cooldown.
The disenchant table is Classic's; Forever may differ. Check a few real disenchants first.
"""
import argparse
import statistics as st
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import wowapi as w

# (ilvl_lo, ilvl_hi, dust, avg dust, essence, avg essence, shard). Greens: armor 75% dust /
# 20% essence / 5% shard, weapons 20% / 75% / 5%. Blues: one shard.
DE = [
    (5, 15, "Strange Dust", 1.5, "Lesser Magic Essence", 1.5, "Small Glimmering Shard"),
    (16, 20, "Strange Dust", 2.5, "Greater Magic Essence", 1.5, "Small Glimmering Shard"),
    (21, 25, "Strange Dust", 5, "Lesser Astral Essence", 1.5, "Small Glimmering Shard"),
    (26, 30, "Soul Dust", 1.5, "Greater Astral Essence", 1.5, "Large Glimmering Shard"),
    (31, 35, "Soul Dust", 3.5, "Lesser Mystic Essence", 1.5, "Small Glowing Shard"),
    (36, 40, "Vision Dust", 1.5, "Greater Mystic Essence", 1.5, "Large Glowing Shard"),
    (41, 45, "Vision Dust", 3.5, "Lesser Nether Essence", 1.5, "Small Radiant Shard"),
    (46, 50, "Dream Dust", 1.5, "Greater Nether Essence", 1.5, "Large Radiant Shard"),
    (51, 55, "Dream Dust", 3.5, "Lesser Eternal Essence", 1.5, "Small Brilliant Shard"),
    (56, 60, "Illusion Dust", 1.5, "Greater Eternal Essence", 1.5, "Large Brilliant Shard"),
    (61, 65, "Illusion Dust", 3.5, "Greater Eternal Essence", 2.5, "Large Brilliant Shard"),
]
COOLDOWN = ("Mooncloth", "Transmute:", "Refined Deeprock Salt", "Cured Rugged Hide")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--hours", type=int, default=24, help="snapshots used for prices (default 24)")
    ap.add_argument("--cast", type=float, default=5.0, help="seconds per craft (default 5)")
    ap.add_argument("--de-cast", type=float, default=3.0, help="seconds per disenchant (default 3)")
    ap.add_argument("--share", type=float, default=0.10, help="share of a market's daily sales you can take")
    ap.add_argument("--batch", type=int, default=20, help="crafts you plan to make, for the depth check")
    ap.add_argument("--top", type=int, default=15, help="rows per exit")
    ap.add_argument("--min-roi", type=float, default=0.10, help="minimum profit / cost (default 0.10)")
    ap.add_argument("--min-sold", type=float, default=10, help="AH exit: minimum sold per day")
    ap.add_argument("--prof", action="append", default=[], help="only these professions")
    ap.add_argument("--include-sod", action="store_true", help="include Season of Discovery recipes")
    a = ap.parse_args()

    cat = w.items()
    rec = w.recipes()
    vg = set(w.vendor_goods())
    ID = {v["name"]: int(k) for k, v in cat.items()}
    snaps = w.snapshots()[-a.hours:]
    hist, sold, cur = {}, {}, {}
    for s in snaps:
        t = w.snapshot_items(s["epoch"])
        for r in t["rows"]:
            d = dict(zip(t["columns"], r))
            i = d["item_id"]
            if d["min_price"]:
                hist.setdefault(i, []).append(d["min_price"])
            sold[i] = sold.get(i, 0) + (d.get("sold_qty") or 0) + (d.get("taken_qty") or 0)
            cur[i] = d["qty"] or 0  # last snapshot wins
    per_day = 24 / max(len(snaps), 1)

    def ah(i):
        h = hist.get(i)
        return st.median(h) if h and len(h) >= max(1, len(snaps) // 3) else None

    def net(i):
        p = ah(i)
        return p * 0.95 if p else 0

    def buy(i):
        v = cat.get(str(i), {})
        opts = [p for p in (ah(i), v.get("purchase_price") if i in vg else None) if p]
        return min(opts) if opts else None

    def de_value(item):
        q, lvl, cls = item.get("quality"), item.get("level") or 0, item.get("item_class")
        if cls not in ("Armor", "Weapon") or q not in ("Uncommon", "Rare"):
            return None
        for lo, hi, dust, dn, ess, en, shard in DE:
            if lo <= lvl <= hi:
                if q == "Rare":
                    return net(ID[shard]), f"1 {shard}", sold.get(ID[shard], 0) * per_day
                pd, pe = (0.20, 0.75) if cls == "Weapon" else (0.75, 0.20)
                v = pd * dn * net(ID[dust]) + pe * en * net(ID[ess]) + 0.05 * net(ID[shard])
                main = ID[dust] if pd > pe else ID[ess]
                return v, f"{dust} / {ess} / {shard}", sold.get(main, 0) * per_day
        return None

    rows = []
    for r in rec.values():
        if r.get("category") == "SEASON OF DISCOVERY" and not a.include_sod:
            continue
        if a.prof and r["profession"] not in a.prof:
            continue
        prod = r["item"]
        item = cat.get(str(prod))
        if not item:
            continue
        cost, depth, ok = 0, 10 ** 9, True
        for rid, n in r["reagents"]:
            p = buy(rid)
            if p is None:
                ok = False
                break
            cost += p * n
            if rid not in vg:
                depth = min(depth, int(cur.get(rid, 0) // n))
        qty = r.get("qty") or 1
        if not ok or cost <= 0:
            continue
        cost /= qty
        exits = {}
        dv = de_value(item)
        if dv:
            exits["disenchant"] = dv
        if item.get("sell_price"):
            exits["vendor"] = (item["sell_price"], "vendor", None)
        if ah(prod) and sold.get(prod, 0) * per_day >= a.min_sold:
            exits["AH"] = (net(prod), f"~{sold[prod] * per_day:.0f} sold/day", sold[prod] * per_day)
        if not exits:
            continue
        best = max(exits, key=lambda k: exits[k][0])
        val, how, market = exits[best]
        profit = val - cost
        secs = a.cast + (a.de_cast * qty if best == "disenchant" else 0)
        per_h = 3600 / secs * qty
        if market is not None:
            per_h = min(per_h, market * a.share)  # what the market absorbs in a day of selling
        if profit <= 0 or profit / cost < a.min_roi:
            continue
        rows.append(dict(name=r["name"], prof=r["profession"], ilvl=item.get("level"), cost=cost,
                         val=val, profit=profit, roi=profit / cost, best=best, how=how,
                         gph=profit * per_h, depth=depth,
                         seen="yes" if prod in hist else "?",
                         cooldown=r["name"].startswith(COOLDOWN)))

    def show(title, sel):
        print(f"\n=== {title} ({len(sel)}) ===")
        print(f"{'recipe':40} {'profession':14} {'cost':>12} {'value':>12} {'profit':>11} {'roi':>5} "
              f"{'g/h':>7} {'depth':>6} seen  exit")
        for x in sel[:a.top]:
            flag = "" if x["depth"] >= a.batch else f" (only {x['depth']} crafts listed)"
            print(f"{x['name'][:40]:40} {x['prof'][:14]:14} {w.gold(x['cost']):>12} {w.gold(x['val']):>12} "
                  f"{w.gold(x['profit']):>11} {x['roi'] * 100:4.0f}% {x['gph'] / 10000:6.0f}g {x['depth']:6} "
                  f"{x['seen']:4}  {x['best']}: {x['how']}{flag}")

    rows.sort(key=lambda x: -x["gph"])
    for mode in ("vendor", "disenchant", "AH"):
        show(f"craft -> {mode}, by g/h", [x for x in rows if x["best"] == mode and not x["cooldown"]])
    show("cooldown crafts (one per cooldown; profit is per use, ignore g/h)",
         sorted([x for x in rows if x["cooldown"]], key=lambda x: -x["profit"]))
    print(f"\nPrices: median lowest price over {len(snaps)} snapshots. g/h: {a.cast:g} s per craft, "
          f"{a.de_cast:g} s per disenchant, capped at {a.share:.0%} of each market's daily sales.")


if __name__ == "__main__":
    main()
