"""Shuffle scanner: craft -> disenchant (or sell, or vendor) for every recipe, priced on the Horde AH.

    python3 scripts/fetch_snapshots.py             # first: cache snapshots, catalog, recipes
    python3 scripts/shuffle_scan.py                # top 30 by gold per hour (g/h)
    python3 scripts/shuffle_scan.py --route de     # only craft -> disenchant
    python3 scripts/shuffle_scan.py --route vendor # craft -> vendor flips (no demand cap)
    python3 scripts/shuffle_scan.py --profession Leatherworking --top 50
    python3 scripts/shuffle_scan.py --item "Mender's Leather Shoulders"   # show the breakdown

Works offline from data/. Horde AH only.

Prices: median fill_price over the last --hours snapshots (default 72), the realistic price
when buying or selling volume. Reagents a vendor sells cost the vendor price. An intermediate
(bar, bolt, cured hide...) costs the cheaper of its AH price and its own recipe, two levels deep.
Reagents with no AH price and no recipe (BoP raid mats, quest items) make the recipe "unpriced".

Routes, per craft (the best one is chosen):
  de      expected disenchant mats x their price after the 5% cut. Uses the Classic disenchant
          table by quality, item level and armor/weapon (not exposed by the API; game knowledge).
          Blue gear gives one shard; green gives dust/essence/shard at 75/20/5% (weapons swap
          dust and essence); epics give 2-4 shards or a Nexus Crystal.
  ah      the crafted item's own AH price after the cut, when it trades (BoE only, obviously).
  vendor  the crafted item's vendor price. No demand cap, but check the margin.

Demand cap: crafts per day = min over output mats (and over AH reagents) of
sold/day x share / units per craft, share = 10% by default (--share). profit/day = profit x cap.

Gold per hour (the ranking, as for every value in this repo): one hour of crafting a day,
  g/h = profit x min(crafts per hour, crafts per day cap)
  crafts per hour = 3600 / (--cast, plus --de-cast for the de route); defaults 5 s and 3 s.
The API has no cast times: set them from your tooltips. Buying and posting time isn't counted.
Vendor sales have no output cap; only the reagent supply caps them.

Left out by default: Season of Discovery recipes (category "SEASON OF DISCOVERY" in
/v1/recipes; probably not in Forever, --include-sod), cooldown crafts (transmutes and
Mooncloth, --include-cooldowns; never used as cheap intermediates), and selling crafted gear on
the AH (--gear-ah), because gear prices are asking prices and its sales can't be seen.
Routes with no demand cap (vendor) are capped at --max-crafts per day (default 100) for ranking.

Not modelled: buying the recipe, skill to craft it, the Enchanting skill needed to disenchant,
cooldowns (tanning rack etc.), crafting procs, and deposits.
"""
import argparse
import json
import statistics as st
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))
import wowapi as w

DATA = ROOT / "data"
CUT = 0.95
NO_DE = {"Shirt", "Tabard", "Non-equippable", "Relic"}
SOD = "SEASON OF DISCOVERY"


def is_cooldown(r):
    return "Transmut" in r["category"] or r["name"] == "Mooncloth"


def allowed(r, args):
    return (args.include_sod or r["category"] != SOD) and (args.include_cooldowns or not is_cooldown(r))

# Classic disenchant table. (lo, hi): list of (mat, chance, avg qty). Armor greens; weapons swap
# the dust and essence chances.
GREEN = [
    ((5, 15), [("Strange Dust", .80, 1.5), ("Lesser Magic Essence", .20, 1.5)]),
    ((16, 20), [("Strange Dust", .75, 2.5), ("Greater Magic Essence", .20, 1.5), ("Small Glimmering Shard", .05, 1)]),
    ((21, 25), [("Strange Dust", .75, 5), ("Lesser Astral Essence", .15, 1.5), ("Small Glimmering Shard", .10, 1)]),
    ((26, 30), [("Soul Dust", .75, 1.5), ("Greater Astral Essence", .20, 1.5), ("Large Glimmering Shard", .05, 1)]),
    ((31, 35), [("Soul Dust", .75, 3.5), ("Lesser Mystic Essence", .20, 1.5), ("Small Glowing Shard", .05, 1)]),
    ((36, 40), [("Vision Dust", .75, 1.5), ("Greater Mystic Essence", .20, 1.5), ("Large Glowing Shard", .05, 1)]),
    ((41, 45), [("Vision Dust", .75, 3.5), ("Lesser Nether Essence", .20, 1.5), ("Small Radiant Shard", .05, 1)]),
    ((46, 50), [("Dream Dust", .75, 1.5), ("Greater Nether Essence", .20, 1.5), ("Large Radiant Shard", .05, 1)]),
    ((51, 55), [("Dream Dust", .75, 3.5), ("Lesser Eternal Essence", .20, 1.5), ("Small Brilliant Shard", .05, 1)]),
    ((56, 60), [("Illusion Dust", .75, 1.5), ("Greater Eternal Essence", .20, 1.5), ("Large Brilliant Shard", .05, 1)]),
    ((61, 65), [("Illusion Dust", .75, 3.5), ("Greater Eternal Essence", .20, 2.5), ("Large Brilliant Shard", .05, 1)]),
]
BLUE = [((11, 25), "Small Glimmering Shard"), ((26, 30), "Large Glimmering Shard"),
        ((31, 35), "Small Glowing Shard"), ((36, 40), "Large Glowing Shard"),
        ((41, 45), "Small Radiant Shard"), ((46, 50), "Large Radiant Shard"),
        ((51, 55), "Small Brilliant Shard"), ((56, 65), "Large Brilliant Shard")]
EPIC = [((40, 45), [("Small Radiant Shard", 1, 3)]), ((46, 50), [("Large Radiant Shard", 1, 3)]),
        ((51, 55), [("Small Brilliant Shard", 1, 3)]), ((56, 60), [("Nexus Crystal", 1, 1)]),
        ((61, 80), [("Nexus Crystal", 1, 1.5)])]


def de_table(quality, level, weapon):
    """[(mat name, expected units per disenchant)] or None if not disenchantable."""
    def pick(table):
        for (lo, hi), v in table:
            if lo <= level <= hi:
                return v
    if quality == "Uncommon":
        rows = pick(GREEN)
        if not rows:
            return None
        if weapon and len(rows) >= 2:      # weapons: dust and essence chances swap
            (d, pd, qd), (e, pe, qe), *rest = rows
            rows = [(d, pe, qd), (e, pd, qe), *rest]
        return [(m, p * q) for m, p, q in rows]
    if quality == "Rare":
        shard = pick(BLUE)
        return [(shard, 1.0)] if shard else None
    if quality == "Epic":
        rows = pick(EPIC)
        return [(m, p * q) for m, p, q in rows] if rows else None
    return None


def load(hours):
    snaps = sorted((DATA / "snapshots").glob("*.json"), key=lambda f: int(f.stem))
    if not snaps or not (DATA / "recipes.json").exists():
        sys.exit("Run scripts/fetch_snapshots.py first.")
    cat = json.loads((DATA / "items.json").read_text())
    vendor = set(json.loads((DATA / "vendor_goods.json").read_text()))
    recipes = json.loads((DATA / "recipes.json").read_text())
    rows = {}
    for f in snaps[-hours:]:
        t = json.loads(f.read_text())
        cols = t["columns"]
        for r in t["rows"]:
            rows.setdefault(r[0], []).append(dict(zip(cols, r)))
    market = {}
    for iid, rr in rows.items():
        prices = [r["fill_price"] or r["min_price"] for r in rr if r["min_price"]]
        sales = [r for r in rr if r["sold_qty"] is not None]
        market[iid] = {
            "price": st.median(prices) if prices else None,
            "sold_d": sum(w.est_sold(r) for r in sales) / len(sales) * 24 if sales else 0.0,
            "qty": st.median(r["qty"] or 0 for r in rr),
        }
    return cat, vendor, recipes, market, len(snaps[-hours:])


class Pricer:
    def __init__(self, cat, vendor, recipes, market, args):
        self.cat, self.vendor, self.market = cat, vendor, market
        self.by_output = {}
        for r in recipes.values():
            if r["category"] != SOD and not is_cooldown(r):     # never cheap intermediates
                self.by_output.setdefault(r["item"], []).append(r)
        self.memo = {}

    def unit_cost(self, iid, depth=0):
        """(copper per unit, source) for buying or making one reagent; (None, '?') if unknown."""
        if (iid, depth) in self.memo:
            return self.memo[(iid, depth)]
        v = self.cat.get(str(iid), {})
        best = (None, "?")
        if iid in self.vendor and v.get("purchase_price"):
            best = (v["purchase_price"], "vendor")
        else:
            m = self.market.get(iid)
            if m and m["price"]:
                best = (m["price"], "AH")
            if depth < 2:
                for r in self.by_output.get(iid, []):
                    c = self.recipe_cost(r, depth + 1)[0]
                    if c is not None and (best[0] is None or c / r["qty"] < best[0]):
                        best = (c / r["qty"], "made")
        self.memo[(iid, depth)] = best
        return best

    def recipe_cost(self, r, depth=0):
        total, parts = 0, []
        for iid, q in r["reagents"]:
            c, src = self.unit_cost(iid, depth)
            if c is None:
                return None, parts + [(iid, q, None, src)]
            total += c * q
            parts.append((iid, q, c, src))
        return total, parts


def evaluate(r, pr, share, max_crafts, gear_ah):
    cat, market = pr.cat, pr.market
    out = cat.get(str(r["item"]))
    if not out:
        return None
    cost, parts = pr.recipe_cost(r)
    res = {"recipe": r, "name": out["name"], "prof": r["profession"], "level": out.get("level") or 0,
           "quality": out.get("quality"), "cost": cost, "parts": parts, "routes": {}}
    if cost is None:
        return res
    cost /= r["qty"]
    res["cost"] = cost
    # supply cap from AH-bought reagents
    supply = min([market[i]["sold_d"] * share / q for i, q, c, s in parts
                  if s == "AH" and market.get(i)] + [max_crafts])
    # vendor
    if out.get("sell_price"):
        res["routes"]["vendor"] = (out["sell_price"], supply, [])
    # disenchant
    if out.get("item_class") in ("Armor", "Weapon") and out.get("inventory_type") not in NO_DE:
        mats = de_table(out.get("quality"), out.get("level") or 0, out.get("item_class") == "Weapon")
        if mats:
            val, cap, detail = 0, supply, []
            for name, units in mats:
                mid = next((int(k) for k, v in cat.items() if v["name"] == name), None)
                m = market.get(mid) or {}
                p = (m.get("price") or 0) * CUT
                val += p * units
                if units >= 0.2 and m.get("sold_d"):
                    cap = min(cap, m["sold_d"] * share / units)
                detail.append((name, units, p))
            res["routes"]["de"] = (val, cap, detail)
    # sell the crafted item itself
    m = market.get(r["item"])
    if m and m["price"] and (out.get("is_stackable") or gear_ah):
        res["routes"]["ah"] = (m["price"] * CUT, min(supply, m["sold_d"] * share), [])
    best = None
    for k, (val, cap, _) in res["routes"].items():
        profit = val - cost
        per_day = profit * cap
        if best is None or (profit > 0 and (per_day, profit) > (best[3], best[2])) or best[2] <= 0 < profit:
            best = (k, val, profit, per_day, cap)
    res["best"] = best
    return res


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--top", type=int, default=30)
    ap.add_argument("--cast", type=float, default=5.0, help="seconds per craft (default 5)")
    ap.add_argument("--de-cast", type=float, default=3.0, help="seconds per disenchant (default 3)")
    ap.add_argument("--hours", type=int, default=72, help="price window in snapshots (~hours), default 72")
    ap.add_argument("--share", type=float, default=0.10, help="share of daily sales you can take (default 0.10)")
    ap.add_argument("--route", choices=["de", "ah", "vendor"], help="only this route")
    ap.add_argument("--profession", help="only this profession (substring)")
    ap.add_argument("--min-margin", type=float, default=0.10, help="minimum profit / cost (default 0.10)")
    ap.add_argument("--max-crafts", type=float, default=100, help="crafts per day you can do (default 100)")
    ap.add_argument("--include-sod", action="store_true", help="include Season of Discovery recipes")
    ap.add_argument("--include-cooldowns", action="store_true", help="include transmutes and Mooncloth")
    ap.add_argument("--gear-ah", action="store_true", help="also price selling crafted gear on the AH")
    ap.add_argument("--item", help="print the cost and route breakdown for crafted items matching this name")
    args = ap.parse_args()

    cat, vendor, recipes, market, n = load(args.hours)
    pr = Pricer(cat, vendor, recipes, market, args)
    results = [x for x in (evaluate(r, pr, args.share, args.max_crafts, args.gear_ah)
                           for r in recipes.values() if args.item or allowed(r, args)) if x]

    if args.item:
        for x in results:
            if args.item.lower() in x["name"].lower():
                print(f"\n{x['name']} ({x['prof']}, ilvl {x['level']}, {x['quality']})  cost {w.gold(x['cost'])}")
                for iid, q, c, src in x["parts"]:
                    print(f"  {q:g} x {cat.get(str(iid), {}).get('name', iid)} @ {w.gold(c)} ({src})")
                for k, (val, cap, detail) in x["routes"].items():
                    extra = "; ".join(f"{u:.2f} {nm} @ {w.gold(p)}" for nm, u, p in detail)
                    print(f"  route {k:6} value {w.gold(val):>12}  profit {w.gold(val - x['cost']):>12}  "
                          f"cap/day {cap:.0f}  {extra}")
        return

    rows = []
    for x in results:
        if x["cost"] is None or not x["routes"]:
            continue
        if args.profession and args.profession.lower() not in x["prof"].lower():
            continue
        if args.route:
            if args.route not in x["routes"]:
                continue
            val, cap, _ = x["routes"][args.route]
            profit = val - x["cost"]
            best = (args.route, val, profit, profit * cap, cap)
        else:
            best = x["best"]
        if best[2] <= 0 or best[2] < x["cost"] * args.min_margin:
            continue
        rows.append((x, best))
    def gph(x, best):
        k, _, profit, _, cap = best
        per_h = 3600 / (args.cast + (args.de_cast if k == "de" else 0))
        return profit * min(per_h, cap)

    rows.sort(key=lambda t: (-gph(*t), -t[1][2]))
    print(f"Horde AH, prices = median of the last {n} snapshots. share {args.share:.0%}, "
          f"min margin {args.min_margin:.0%}. {len(rows)} profitable recipes.")
    print(f"{'#':>3} {'crafted item':32} {'profession':14} {'ilv':>3} {'qual':4} {'cost':>12} {'route':6} "
          f"{'value':>12} {'profit':>12} {'margin':>6} {'crafts/d':>8} {'profit/d':>9} {'g/h':>7}")
    for i, (x, (k, val, profit, per_day, cap)) in enumerate(rows[:args.top], 1):
        pd = f"{per_day / 10000:.1f}g"
        cd = f"{cap:.0f}"
        print(f"{i:>3} {x['name'][:32]:32} {x['prof'][:14]:14} {x['level']:>3} {(x['quality'] or '')[:4]:4} "
              f"{w.gold(x['cost']):>12} {k:6} {w.gold(val):>12} {w.gold(profit):>12} "
              f"{profit / x['cost'] * 100:>5.0f}% {cd:>8} {pd:>9} {gph(x, (k, val, profit, per_day, cap)) / 10000:>6.1f}g")
    print(f"g/h = one hour of crafting a day: {args.cast:g} s per craft (+{args.de_cast:g} s to disenchant), "
          f"capped at crafts/d.")


if __name__ == "__main__":
    main()
