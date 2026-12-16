"""Disenchant vs vendor, next to raw coin: a cross analysis of the soloable dungeon farms.

    python3 scripts/disenchant_cross.py            # reliable and maybe farms
    python3 scripts/disenchant_cross.py --all      # every farm in the model
    python3 scripts/disenchant_cross.py --median   # shards at their median min price, not the latest

Uses the farms, boss blues per run and item levels from scripts/dungeon_farm_model.py, and
prices the enchanting shards live on the Horde AH (never the neutral house).

Per farm and hour:
  coin/h     raw gold: trash coin (the model's coin(); bosses' own coin isn't modelled)
  vendor/h   boss blues vendored (the model's conservative blue(ilvl))
  DE/h       the same blues disenchanted at the latest Horde AH min price x 0.95, shards
             demand-capped: past share x sold/day / hours a day, extra shards count at 0
  best/h     per boss, whichever of vendor or DE is higher
  total      the model's conservative total with the blues valued at best/h instead of vendor

Disenchant tiers for blue (rare) armour and weapons (disenchant.py), checked on Wowhead Forever's
"disenchanted from" lists (11 Dec 2026): ilvl 41-45 Small Radiant Shard, 46-50 Large Radiant
Shard, 51-55 Small Brilliant Shard, 56+ Large Brilliant Shard 98.7% or Nexus Crystal 1.3%.
Wowhead has no disenchant data for Forever-only items; they're assumed to follow the same tiers.
Needs an enchanter with enough skill for the item level (check the requirement in game).
Boss greens and their dust and essences are left out: under ~0.3 per boss on most farms.
"""
import argparse
import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import disenchant as de
import dungeon_farm_model as m
import item_report as ir
import wowapi as w

SHARDS = de.SHARDS


def blue_mats(ilvl):
    """[(material, expected units)] for disenchanting one blue at a (possibly fractional) mean
    item level, split between its two neighbouring integer levels."""
    lo, frac = math.floor(ilvl), ilvl - math.floor(ilvl)
    out = {}
    for lvl, wgt in ((lo, 1 - frac), (lo + 1, frac)):
        if wgt > 0:
            for mat, units in de.expected("Rare", lvl):
                out[mat] = out.get(mat, 0) + wgt * units
    return list(out.items())


def prices(use_median=False):
    """{shard: dict(net g after the 5% cut, listed now, est. sold per day)} from the Horde AH.
    Latest min price by default; the median min price over the cached history with use_median."""
    cat = w.items()
    out = {}
    for name in SHARDS:
        hits = w.find_items(name, cat, exact=True)
        s = ir.summarize(hits[0][0]) if hits else None
        if not s or not s["last"]:
            out[name] = dict(net=0.0, listed=0, sold_d=0.0, missing=True)
            continue
        now = w.item_listings(hits[0][0]).get("listings") or []
        out[name] = dict(net=s["median" if use_median else "last"] * w.AH_CUT / 10000, listed=sum(q for _, q in now),
                         sold_d=s["sold_d"], missing=False)
    return out


def de_value(ilvl, p):
    """Net g for disenchanting one blue (no demand cap)."""
    return sum(u * p[mat]["net"] for mat, u in blue_mats(ilvl))


def boss_blues(f):
    """[(blues per run, mean ilvl)] for a farm."""
    if f.get("boss_list"):
        return [(m.FOREVER_BOSSES[b][0], m.FOREVER_BOSSES[b][1]) for b in f["boss_list"]]
    if f["real_boss"] is not None:          # Krol'dok: 6 BoP blues, mean ilvl ~45.5
        return [(f["bosses"], 45.5)]
    return [(f["bosses"], f["ilvl"])]


def cross(f, p, ah, share=w.SHARE, hours_per_day=w.HOURS_PER_DAY):
    ev = m.evaluate(f, m.CONSERVATIVE, ah)
    runs = ev["runs"]
    vend = best = 0.0
    shards = {}
    per_boss = []
    for n, ilvl in boss_blues(f):
        v1 = m.KROL_BLUE if f["real_boss"] is not None else m.blue(ilvl, m.CONSERVATIVE)
        vend += runs * n * v1
        per_boss.append((runs * n, v1, blue_mats(ilvl)))
        for mat, u in blue_mats(ilvl):
            shards[mat] = shards.get(mat, 0) + runs * n * u
    # demand cap: shards past the market's share per hour of farming are worth nothing extra
    keep = {mat: min(1.0, w.ah_units_per_hour(p[mat]["sold_d"], share, hours_per_day) / q) if q else 1.0
            for mat, q in shards.items()}
    de_total = 0.0
    for blues, v1, mats in per_boss:
        d1 = sum(u * p[mat]["net"] * keep[mat] for mat, u in mats)
        de_total += blues * d1
        best += blues * max(v1, d1)
    total = ev["total"] - vend + best      # for Krol'dok, vend is only the blues part of real_boss
    return dict(tier=m.tier(f)[0], coin=ev["trash_h"], vend=vend, de=de_total, best=best,
                other=ev["other_h"], total=total, total_vendor=ev["total"], shards=shards,
                capped=[k for k, v in keep.items() if v < 1])


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--all", action="store_true", help="include the 'unlikely' farms")
    ap.add_argument("--median", action="store_true", help="price shards at their median min price")
    ap.add_argument("--share", type=float, default=w.SHARE, help="share of shard sales you can take (default 0.10)")
    ap.add_argument("--hours-per-day", type=float, default=w.HOURS_PER_DAY,
                    help=f"hours a day you farm (default {w.HOURS_PER_DAY:g})")
    a = ap.parse_args()
    p = prices(a.median)
    print(f"Horde AH shard prices ({'median' if a.median else 'latest'} min price, net of the 5% cut):")
    for name in SHARDS:
        s = p[name]
        if s["missing"]:
            print(f"  {name:24} no listings in history")
        else:
            print(f"  {name:24} {s['net']:6.2f}g  listed now {s['listed']:5}  "
                  f"est. sold/day {s['sold_d']:6.1f}")
    ah, src = m.ah_values(a.hours_per_day)
    print(f"\nOther AH drops: {src}.")
    rows = []
    for f in m.FARMS:
        c = cross(f, p, ah, a.share, a.hours_per_day)
        if c["tier"] == "unlikely" and not a.all:
            continue
        rows.append((f, c))
    rows.sort(key=lambda r: (m.TIER_ORDER[r[1]["tier"]], -r[1]["total"]))
    print(f"\n{'tier':9} {'farm':62} {'coin/h':>6} {'vend/h':>6} {'DE/h':>6} {'best':>5} "
          f"{'other':>5} {'total':>6} {'(vend)':>6}  shards/h")
    for f, c in rows:
        sh = ", ".join(f"{v:.1f} {k.replace(' Shard', '')}" for k, v in c["shards"].items() if v >= 0.05)
        sh += " (capped: " + ", ".join(c["capped"]) + ")" if c["capped"] else ""
        print(f"{c['tier']:9} {f['name'][:62]:62} {c['coin']:6.1f} {c['vend']:6.1f} {c['de']:6.1f} "
              f"{c['best']:5.1f} {c['other']:5.1f} {c['total']:6.1f} {c['total_vendor']:6.1f}  {sh}")


if __name__ == "__main__":
    w.cli(main)
