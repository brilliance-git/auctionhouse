"""Demand-capped farm leaderboard: farmable commodities ranked by the most gold per hour (g/h)
the Horde AH pays you for farming them, not by price alone.

    python3 scripts/fetch_snapshots.py                      # first: cache the snapshots in data/
    python3 scripts/farm_leaderboard.py                     # top 30, whole market, no level filter
    python3 scripts/farm_leaderboard.py --top 50 --min-level 55 --class herb --class metal
    python3 scripts/farm_leaderboard.py --rate "Thick Leather=40" --rate "Mageweave Cloth=60"
    python3 scripts/farm_leaderboard.py --avoid             # only oversupplied / falling markets
    python3 scripts/farm_leaderboard.py --tsv > out.tsv     # every item, tab-separated

Works offline from data/ (no API calls), so it can be re-run freely. Horde AH only.

Item set: stackable items that are not sold by vendors, not ammo or keys, and not crafted-only.
"Crafted-only" means the output of a recipe, except:
  - smelted bars (Mining), which a miner farms;
  - base leathers (Light/Medium/Heavy/Thick/Rugged), which Leatherworking can also make
    but which come from Skinning and mob drops;
  - elemental essences and Elemental Fire, which Alchemy can transmute but which drop.
Refined Deeprock Salt is also left out: a Salt Shaker makes it, not a recipe.
Use --include-crafted to see crafted goods too (marked "crafted").

Per item, over the whole history:
  value      median fill_price (the realistic price when selling volume); median min_price
             if an item never had a fill_price
  net        value after the 5% AH cut
  posts      2-hour postings per sale = units posted / units sold per day (an estimate)
  fee net    net minus the 2-hour deposits lost on expired postings (Forever: 5% of the vendor
             price per posting, refunded on sale) and the time to repost them (--repost-secs at
             --time-gph, per listing): what a unit you sell really pays (wowapi.ah_net)
  sell%      historical chance one 2-hour posting sells = units sold / units posted
  sold/day   estimated units sold = sold_qty + taken_qty (wowapi.est_sold), summed over every
             diffed snapshot and divided by all the hours they cover, including hours the item
             wasn't listed (wowapi.market)
  sure/day   sold_qty only (sales certain from partly-bought listings); a floor for sold/day
  g/day      market gold per day = net x sold/day (the whole market, every seller)
  max g/h    the most the AH pays per hour of your farming, whatever your rate:
             max(fee net, vendor) x sold/day x share / hours a day you farm (wowapi.HOURS_PER_DAY = 1, --hours-per-day).
             This is the ranking.
  new/gone   units posted per day / units leaving per day (bought or cancelled)
  trend      value in the last third of the history vs the first third
  flag       "oversupplied" when new/gone is >= 1.5x the market-wide median ratio (about 2,
             because expired listings are never counted as gone), or above the median while
             the listed qty grew 50%+ (first vs last third); "falling" when the trend
             is -15% or worse; "rising" at +15% or better; "vendor" when net is within 5% of
             the vendor price (vendor it); "smelt" for bars; "quest" for quest-class items

--rate "Item=units_per_hour" adds a demand-capped gold per hour for that item:
  ah_units/h = min(rate, sold/day x share / hours a day)   share 0.10 (--share), 1 h (--hours-per-day)
  g/h        = ah_units/h x net + (rate - ah_units/h) x vendor price
so units the market cannot absorb are vendored instead of piling up on the AH.
"""
import argparse
import statistics as st
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))
import wowapi as w

CUT = w.AH_CUT
SKIP_CLASSES = {"Projectile", "Key", "Quiver", "Container", "Recipe"}
# Recipe outputs that are also farmed directly (see module docstring).
ALSO_DROPS = {2318, 2319, 4234, 4304, 8170,                    # base leathers
              7068, 7076, 7078, 7080, 7082, 12803, 12808}       # Elemental Fire, essences
# Made by using another item rather than by a recipe, so the recipe list misses them.
NOT_FARMABLE = {15409}                                          # Refined Deeprock Salt (Salt Shaker)


def load():
    cat, vendor, recipes, snaps = w.load_cache()
    crafted = {}
    for r in recipes.values():
        crafted.setdefault(r["item"], r["profession"])
    return cat, vendor, crafted, snaps


def candidates(cat, vendor, crafted, include_crafted):
    """{item_id: tag} for farmable commodities. tag is '', 'smelt' or 'crafted'."""
    out = {}
    for k, v in cat.items():
        iid = int(k)
        if (not v.get("is_stackable") or v.get("item_class") in SKIP_CLASSES or iid in vendor
                or iid in NOT_FARMABLE):
            continue
        prof = crafted.get(iid)
        if prof is None or iid in ALSO_DROPS:
            out[iid] = ""
        elif prof == "Mining":
            out[iid] = "smelt"
        elif include_crafted:
            out[iid] = "crafted"
    return out


def third_medians(vals):
    n = max(1, len(vals) // 3)
    return st.median(vals[:n]), st.median(vals[-n:])


def stats(m):
    """Market stats for one item from a wowapi.market() entry."""
    if not m or not m["min"]:
        return None
    rows = [r for _, r in m["rows"]]
    value_series = [r["fill_price"] or r["min_price"] for r in rows if r["min_price"]]
    early, late = third_medians(value_series)
    q_early, q_late = third_medians([r["qty"] or 0 for r in rows])
    return {
        "min": m["min"], "fill": m["fill"], "value": m["fill"] or m["min"],
        "sold_d": m["sold_d"], "sure_d": m["sure_d"], "new_d": m["new_d"], "gone_d": m["gone_d"],
        "hours": m["hours"], "trend": (late / early - 1) if early else 0.0, "early": early, "late": late,
        "qty": m["qty"], "lots": m["lots"], "q_growth": (q_late / q_early - 1) if q_early else 0.0,
        "listed_share": m["listed"],
    }


def flags(s, vendor_price, base_ratio):
    """base_ratio: the market-wide median of new/gone. new_qty counts every fresh listing
    (reposts too) while gone_qty leaves out expiries, so new/gone is ~2 for a balanced
    market; compare each item with the market rather than with 1."""
    f = []
    ratio = s["new_d"] / s["gone_d"] if s["gone_d"] else 0
    if ratio >= 1.5 * base_ratio or (ratio >= base_ratio and s["q_growth"] >= 0.5):
        f.append("oversupplied")
    if s["trend"] <= -0.15:
        f.append("falling")
    elif s["trend"] >= 0.15:
        f.append("rising")
    if vendor_price and s["net"] <= vendor_price * 1.05:
        f.append("vendor")
    return f


def build(args):
    cat, vendor, crafted, snaps = load()
    tags = candidates(cat, vendor, crafted, args.include_crafted)
    epochs = [ep for ep, _, _ in snaps]
    mk = w.market(snaps, set(tags))
    share = getattr(args, "share", w.SHARE)
    hpd = getattr(args, "hours_per_day", w.HOURS_PER_DAY)
    table = []
    for iid, tag in tags.items():
        s = stats(mk.get(iid))
        if not s:
            continue
        v = cat[str(iid)]
        s.update(id=iid, name=v["name"], level=v.get("level") or 0, cls=v.get("item_class"),
                 sub=v.get("item_subclass"), vendor=v.get("sell_price") or 0, tag=tag)
        s["net"] = s["value"] * CUT
        s["posts"] = w.posts_per_sale(s)
        s["fee_net"] = w.ah_net(s["value"], s["vendor"], s)
        s["sell_chance"] = 1 / s["posts"]
        s["gday"] = s["net"] * s["sold_d"] / 10000
        s["gday_sure"] = s["net"] * s["sure_d"] / 10000
        s["max_gph"] = max(s["fee_net"], s["vendor"]) * s["sold_d"] / 10000 * share / hpd
        table.append(s)
    ratios = [s["new_d"] / s["gone_d"] for s in table if s["sold_d"] >= 50 and s["gone_d"]]
    base = st.median(ratios) if ratios else 2.0
    for s in table:
        s["flags"] = flags(s, s["vendor"], base) + ([s["tag"]] if s["tag"] else []) \
            + (["quest"] if s["cls"] == "Quest" else [])
    return table, epochs, base


def capped_gph(s, rate, share=w.SHARE, hours_per_day=w.HOURS_PER_DAY):
    """(g/h, AH units/h) for farming `rate` units an hour, `hours_per_day` hours a day."""
    ah = min(rate, w.ah_units_per_hour(s["sold_d"], share, hours_per_day))
    sell = max(s.get("fee_net", s["net"]), s["vendor"])   # never list below the vendor price
    return (ah * sell + (rate - ah) * s["vendor"]) / 10000, ah


def g(c):
    return w.gold(c) if c is not None else "-"


def fmt_row(i, s, extra=""):
    nv = f"{s['new_d']:.0f}/{s['gone_d']:.0f}"
    return (f"{i:>3} {s['name'][:28]:28} {s['level']:>3} {(s['sub'] or '')[:13]:13} "
            f"{g(s['net']):>12} {g(s['vendor']):>10} {s['sold_d']:>8.0f} {s['sure_d']:>7.0f} "
            f"{s['gday']:>8.1f} {s['max_gph']:>7.1f} {s['qty']:>7.0f} {s['lots']:>5.0f} {nv:>13} "
            f"{s['trend']*100:>+5.0f}% {','.join(s['flags'])}{extra}")


HEADER = (f"{'#':>3} {'item':28} {'ilv':>3} {'subclass':13} {'net (5% cut)':>12} {'vendor':>10} "
          f"{'sold/d':>8} {'sure/d':>7} {'g/day':>8} {'max g/h':>7} {'qty':>7} {'lots':>5} {'new/gone d':>13} "
          f"{'trend':>6} flags")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--top", type=int, default=30, help="rows to show (0: only the --rate table)")
    ap.add_argument("--min-level", type=int, help="minimum item level (default: none)")
    ap.add_argument("--max-level", type=int, help="maximum item level (default: none)")
    ap.add_argument("--class", dest="classes", action="append", default=[],
                    help="item class or subclass substring, e.g. herb, metal, cloth, leather (repeatable)")
    ap.add_argument("--rate", action="append", default=[], metavar="ITEM=UNITS_PER_HOUR",
                    help="your measured farm rate; adds demand-capped gold/hour (repeatable)")
    ap.add_argument("--share", type=float, default=w.SHARE,
                    help="share of the item's daily sales you can expect to win (default 0.10)")
    ap.add_argument("--hours-per-day", type=float, default=w.HOURS_PER_DAY,
                    help=f"hours a day you farm (default {w.HOURS_PER_DAY:g}); the daily share is spread over them")
    ap.add_argument("--min-sold", type=float, default=1.0, help="hide items selling fewer per day (default 1)")
    ap.add_argument("--avoid", action="store_true", help="list only oversupplied or falling markets")
    ap.add_argument("--include-crafted", action="store_true", help="also show crafted-only goods")
    ap.add_argument("--tsv", action="store_true", help="print every matching item as tab-separated values")
    ap.add_argument("--repost-secs", type=float, default=w.REPOST_SECS,
                    help=f"seconds of your time per repost of an expired listing (default {w.REPOST_SECS:g})")
    ap.add_argument("--time-gph", type=float, default=w.TIME_GPH,
                    help=f"what an hour of your time is worth, g/h (default {w.TIME_GPH:g})")
    args = ap.parse_args()
    w.REPOST_SECS, w.TIME_GPH = args.repost_secs, args.time_gph

    table, epochs, base = build(args)
    rows = [s for s in table
            if (args.min_level is None or s["level"] >= args.min_level)
            and (args.max_level is None or s["level"] <= args.max_level)
            and (not args.classes or any(c.lower() in f"{s['cls']} {s['sub']}".lower() for c in args.classes))
            and s["sold_d"] >= args.min_sold]
    if args.avoid:
        rows = [s for s in rows if {"oversupplied", "falling"} & set(s["flags"])]
    rows.sort(key=lambda s: -s["max_gph"])

    if args.tsv:
        keys = ["id", "name", "level", "cls", "sub", "min", "fill", "value", "net", "vendor", "posts", "sell_chance", "fee_net", "sold_d",
                "sure_d", "gday", "gday_sure", "max_gph", "qty", "lots", "new_d", "gone_d", "trend", "hours", "listed_share"]
        print("\t".join(keys + ["flags"]))
        for s in rows:
            print("\t".join(str(round(s[k], 4) if isinstance(s[k], float) else s[k]) for k in keys)
                  + "\t" + ",".join(s["flags"]))
        return

    days = (epochs[-1] - epochs[0]) / 86400
    if args.top > 0:
        print_board(rows, args.top, epochs, days, base, args)
    if args.rate:
        print_rates(table, args.rate, args.share, args.hours_per_day)


def print_board(rows, top, epochs, days, base, args):
    print(f"Horde AH, {len(epochs)} snapshots over {days:.1f} days (to epoch {epochs[-1]}). "
          f"g/day = net x sold/day (whole market); max g/h = g/day x {args.share:.0%} share / "
          f"{args.hours_per_day:g} h a day. Market median new/gone = {base:.2f}.")
    print(HEADER)
    for i, s in enumerate(rows[:top], 1):
        print(fmt_row(i, s))


def print_rates(table, specs, share, hpd):
    by_name = {s["name"].lower(): s for s in table}
    print(f"\nDemand-capped gold per hour (share of the market = {share:.0%}, {hpd:g} h a day):")
    print(f"  {'item':28} {'rate/h':>7} {'AH/h':>7} {'vendored/h':>10} {'g/hour':>8}  uncapped g/h")
    for spec in specs:
        name, _, rate = spec.rpartition("=")
        s = by_name.get(name.strip().lower())
        if not s:
            print(f"  {name}: not in the farmable set (check the name, or try --include-crafted)")
            continue
        try:
            rate = float(rate)
        except ValueError:
            sys.exit(f'Bad --rate "{spec}": use "Item name=units_per_hour"')
        gph, ah = capped_gph(s, rate, share, hpd)
        print(f"  {s['name'][:28]:28} {rate:>7.0f} {ah:>7.1f} {rate - ah:>10.1f} {gph:>8.2f}  "
              f"{rate * max(s['net'], s['vendor']) / 10000:.2f}")


if __name__ == "__main__":
    w.cli(main)
