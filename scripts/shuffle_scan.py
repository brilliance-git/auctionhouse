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

Everything is per craft: a recipe that makes 4 counts 4 units of value against one set of reagents.

Selling costs, per unit sold on the AH (wowapi.sell_costs), from that market's history:
  cut      5% of the price
  deposit  2-hour deposits lost on postings that expire unsold (Forever: 5% of the vendor price per
           posting, refunded on sale). Disenchant mats (1c vendor price) cost ~0; gear costs more.
  time     reposting expired listings: (postings per sale - 1) x --repost-secs (10) at --time-gph
           (50 g/h), shared over the market's usual listing size
postings per sale = 1 / sell chance, sell chance = units sold / units posted per 2-hour posting.
Slow sellers lose value, so the route choice (sell the item or disenchant it) weighs speed. The
"sell cost" column is the chosen route's total per craft; --item shows each part.

Routes (the one with the best g/h is chosen):
  de      expected disenchant mats (chance x mean qty, disenchant.py) x their price after the
          5% cut. Blue gear gives one shard (plus 1.3% Nexus Crystal at 56+); green gives
          dust/essence/shard (weapons mostly essence); epics give shards or Nexus Crystals.
  ah      the crafted item's own AH price after the cut (stackables; gear with --gear-ah).
  vendor  the crafted item's vendor price. No demand cap.

Demand cap: crafts per day = min over output mats and AH-bought reagents of
sold/day x share / units per craft (share 10%, --share). sold/day counts every hour of the
window, including hours the item wasn't listed (wowapi.market).

Gold per hour, the ranking (README, Conventions):
  crafts per hour you can sell = min(3600 / (--cast + --de-cast for de), crafts/day cap / --hours-per-day)
  g/h = profit per craft x crafts per hour you can sell
--cast defaults to 60 s (one minute per craft, buying and posting included), --de-cast to 0
(the minute covers it), --hours-per-day to 1. min/d is the crafting time the daily cap fills.

Left out by default: Season of Discovery recipes (category "SEASON OF DISCOVERY" in
/v1/recipes; not in Forever, --include-sod), cooldown crafts (transmutes and Mooncloth,
--include-cooldowns; never used as cheap intermediates), and selling crafted gear on the AH
(--gear-ah): gear prices are asking prices, and gear sales are only seen as taken_qty.

Not modelled: buying the recipe, skill to craft it, the Enchanting skill needed to disenchant,
cooldowns (tanning rack etc.), crafting procs, and deposits.
"""
import argparse
import math
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))
import disenchant
import wowapi as w

CUT = w.AH_CUT
NO_DE = {"Shirt", "Tabard", "Non-equippable", "Relic"}
SOD = "SEASON OF DISCOVERY"


def is_cooldown(r):
    return "Transmut" in r["category"] or r["name"] == "Mooncloth"


def allowed(r, args):
    return (args.include_sod or r["category"] != SOD) and (args.include_cooldowns or not is_cooldown(r))

def load(hours):
    cat, vendor, recipes, snaps = w.load_cache(hours)
    return cat, vendor, recipes, w.market(snaps), len(snaps)


class Pricer:
    def __init__(self, cat, vendor, recipes, market, args):
        self.cat, self.vendor, self.market = cat, vendor, market
        self.by_output = {}
        for r in recipes.values():
            if r["category"] != SOD and not is_cooldown(r):     # never cheap intermediates
                self.by_output.setdefault(r["item"], []).append(r)
        self.memo = {}
        self.ids = {v["name"]: int(k) for k, v in cat.items()}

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


def evaluate(r, pr, args):
    """Per-craft cost, and per route (value per craft, crafts/day cap, detail)."""
    cat, market, share = pr.cat, pr.market, args.share
    out = cat.get(str(r["item"]))
    if not out:
        return None
    n = r["qty"] or 1
    cost, parts = pr.recipe_cost(r)
    res = {"recipe": r, "name": out["name"], "prof": r["profession"], "level": out.get("level") or 0,
           "quality": out.get("quality"), "n": n, "cost": cost, "parts": parts, "routes": {}}
    if cost is None:
        return res
    # supply cap (crafts/day) from AH-bought reagents
    supply = min([market[i]["sold_d"] * share / q for i, q, c, s in parts
                  if s == "AH" and q and market.get(i)] + [args.max_crafts or math.inf])
    if out.get("sell_price"):
        res["routes"]["vendor"] = (out["sell_price"] * n, supply, [])
    if out.get("item_class") in ("Armor", "Weapon") and out.get("inventory_type") not in NO_DE:
        mats = disenchant.expected(out.get("quality"), out.get("level") or 0, out.get("item_class") == "Weapon")
        if mats:
            val, cap, detail, fees = 0, supply, [], 0
            for name, units in mats:
                units *= n
                mid = pr.ids.get(name)
                m = market.get(mid) or {}
                gross = m.get("price") or 0
                p = max(w.ah_net(gross, (cat.get(str(mid)) or {}).get("sell_price"), m), 0) if gross else 0
                fees += (gross - p) * units
                val += p * units
                if units >= 0.2:       # main results only; a 5% shard doesn't cap the craft
                    cap = min(cap, (m.get("sold_d") or 0) * share / units)
                detail.append((name, units, p))
            res["routes"]["de"] = (val, cap, detail)
            res.setdefault("fees", {})["de"] = fees
    m = market.get(r["item"])
    if m and m["price"] and (out.get("is_stackable") or args.gear_ah):
        net = w.ah_net(m["price"], out.get("sell_price"), m)
        c = w.sell_costs(m["price"], out.get("sell_price"), m)
        res["routes"]["ah"] = (net * n, min(supply, m["sold_d"] * share / n), [])
        res["sell"] = (f"sells on {c['chance']:.0%} of 2-hour postings (~{c['posts']:.1f} postings, "
                       f"~{c['hours']:.0f} h listed per sale); per unit: cut {w.gold(c['cut'])}, "
                       f"lost deposits {w.gold(c['deposit'])}, reposting time {w.gold(c['time'])}")
        res.setdefault("fees", {})["ah"] = (m["price"] - net) * n
    best = None
    for k in res["routes"]:
        b = route_stats(res, k, args)
        if best is None or (b["gph"], b["profit"]) > (best["gph"], best["profit"]):
            best = b
    res["best"] = best
    return res


def route_stats(res, k, args):
    val, cap, _ = res["routes"][k]
    profit = val - res["cost"]
    secs = args.cast + (args.de_cast if k == "de" else 0)
    per_h = min(3600 / secs, cap / args.hours_per_day)
    return {"route": k, "value": val, "profit": profit, "cap": cap, "secs": secs,
            "gph": max(profit, 0) * per_h, "fees": res.get("fees", {}).get(k, 0)}


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--top", type=int, default=30)
    ap.add_argument("--cast", type=float, default=60.0, help="seconds per craft, all-in (default 60)")
    ap.add_argument("--de-cast", type=float, default=0.0, help="extra seconds per disenchant (default 0)")
    ap.add_argument("--hours-per-day", type=float, default=w.HOURS_PER_DAY,
                    help=f"hours a day you spend on this (default {w.HOURS_PER_DAY:g})")
    ap.add_argument("--hours", type=int, default=72, help="price window in snapshots (~hours), default 72")
    ap.add_argument("--share", type=float, default=w.SHARE, help="share of daily sales you can take (default 0.10)")
    ap.add_argument("--route", choices=["de", "ah", "vendor"], help="only this route")
    ap.add_argument("--profession", help="only this profession (substring)")
    ap.add_argument("--min-margin", type=float, default=0.10, help="minimum profit / cost (default 0.10)")
    ap.add_argument("--max-crafts", type=float, help="most crafts a day you'd make (default: no limit)")
    ap.add_argument("--include-sod", action="store_true", help="include Season of Discovery recipes")
    ap.add_argument("--include-cooldowns", action="store_true", help="include transmutes and Mooncloth")
    ap.add_argument("--gear-ah", action="store_true", help="also price selling crafted gear on the AH")
    ap.add_argument("--item", help="print the cost and route breakdown for crafted items matching this name")
    ap.add_argument("--repost-secs", type=float, default=w.REPOST_SECS,
                    help=f"seconds of your time per repost of an expired listing (default {w.REPOST_SECS:g})")
    ap.add_argument("--time-gph", type=float, default=w.TIME_GPH,
                    help=f"what an hour of your time is worth, g/h (default {w.TIME_GPH:g})")
    args = ap.parse_args()
    w.REPOST_SECS, w.TIME_GPH = args.repost_secs, args.time_gph

    cat, vendor, recipes, market, n = load(args.hours)
    pr = Pricer(cat, vendor, recipes, market, args)
    results = [x for x in (evaluate(r, pr, args)
                           for r in recipes.values() if args.item or allowed(r, args)) if x]

    if args.item:
        for x in results:
            if args.item.lower() in x["name"].lower():
                print(f"\n{x['name']} x{x['n']:g} ({x['prof']}, ilvl {x['level']}, {x['quality']})  "
                      f"cost per craft {w.gold(x['cost'])}")
                for iid, q, c, src in x["parts"]:
                    print(f"  {q:g} x {cat.get(str(iid), {}).get('name', iid)} @ {w.gold(c)} ({src})")
                for k in x["routes"]:
                    b = route_stats(x, k, args)
                    extra = "; ".join(f"{u:.2f} {nm} @ {w.gold(p)}" for nm, u, p in x["routes"][k][2])
                    print(f"  route {k:6} value {w.gold(b['value']):>12}  profit {w.gold(b['profit']):>12}  "
                          f"sell cost {w.gold(b['fees']):>10}  cap/day {b['cap']:.0f}  g/h {b['gph'] / 10000:.1f}  {extra}")
                if x.get("sell"):
                    print(f"  the item on the AH: {x['sell']}")
                if {"ah", "de"} <= set(x["routes"]):
                    a, d = route_stats(x, "ah", args), route_stats(x, "de", args)
                    print(f"  selling costs saved by disenchanting instead of posting the item: "
                          f"{w.gold(a['fees'] - d['fees'])} per craft")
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
            best = route_stats(x, args.route, args)
        else:
            best = x["best"]
        if best["profit"] <= 0 or best["profit"] < x["cost"] * args.min_margin:
            continue
        rows.append((x, best))
    rows.sort(key=lambda t: (-t[1]["gph"], -t[1]["profit"]))
    print(f"Horde AH, prices = median of the last {n} snapshots. share {args.share:.0%}, "
          f"min margin {args.min_margin:.0%}. {len(rows)} profitable recipes. Values are per craft.")
    print(f"{'#':>3} {'crafted item':32} {'profession':14} {'ilv':>3} {'qual':4} {'cost':>12} {'route':6} "
          f"{'value':>12} {'sell cost':>10} {'profit':>12} {'margin':>6} {'crafts/d':>8} {'min/d':>6} {'g/h':>7}")
    for i, (x, b) in enumerate(rows[:args.top], 1):
        cap = "-" if math.isinf(b["cap"]) else f"{b['cap']:.0f}"
        mins = "-" if math.isinf(b["cap"]) else f"{b['cap'] * b['secs'] / 60:.0f}"
        name = x["name"] + (f" x{x['n']:g}" if x["n"] > 1 else "")
        print(f"{i:>3} {name[:32]:32} {x['prof'][:14]:14} {x['level']:>3} {(x['quality'] or '')[:4]:4} "
              f"{w.gold(x['cost']):>12} {b['route']:6} {w.gold(b['value']):>12} {w.gold(b['fees']):>10} {w.gold(b['profit']):>12} "
              f"{b['profit'] / x['cost'] * 100:>5.0f}% {cap:>8} {mins:>6} {b['gph'] / 10000:>6.1f}g")
    print(f"g/h = profit x min(3600 / {args.cast:g} s per craft (+{args.de_cast:g} s to disenchant), "
          f"crafts/d / {args.hours_per_day:g} h a day). min/d = crafting time that fills the daily cap.\n"
          f"value is after selling costs: the 5% AH cut, 2-hour deposits ({w.DEPOSIT_2H:.0%} of vendor price) lost "
          f"on postings that expire, and reposting time ({w.REPOST_SECS:g} s each at {w.TIME_GPH:g} g/h).")


if __name__ == "__main__":
    w.cli(main)
