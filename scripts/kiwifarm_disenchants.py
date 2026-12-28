"""Observed disenchant odds from KiwiFarm (2.26-ah15+), next to the table the scripts assume.

    python3 scripts/kiwifarm_disenchants.py KiwiFarm.lua     # SavedVariables (every character)
    python3 scripts/kiwifarm_disenchants.py export.txt       # or a /kfarm export paste ("KFX1 ...")
    python3 scripts/kiwifarm_disenchants.py KiwiFarm.lua --items   # also one line per item

The addon records every disenchant, in a session or not, in config.deStats: per item, the casts,
and per material how many casts gave it and how many units. This groups the casts by the
disenchant tier in disenchant.py (quality, item level band, armor or weapon) and prints, per
material, the share of casts that gave it with a 95% interval, and the mean quantity when it
dropped, next to the table's chance and mean quantity. Rows where the table falls outside the
interval are marked "<- check": the table may be wrong for WoW: Forever (most of it is Classic,
unverified). No API calls.
"""
import argparse
import json
import math
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(ROOT / "scripts"))
import disenchant as dz
from kiwifarm_report import as_dict, parse_saved_variables

QUALITY_NAME = {2: "Uncommon", 3: "Rare", 4: "Epic"}


def load(path):
    """[(profile, deStats)] from a SavedVariables file or a /kfarm export paste."""
    text = Path(path).read_text(encoding="utf-8", errors="replace")
    m = re.search(r"KFX1\s+(\{.*\})", text, re.S)
    if m:
        data = json.loads(m.group(1).replace("||", "|"))
        return [(data.get("char", "export"), as_dict(data.get("deStats")))]
    db = parse_saved_variables(text).get("KiwiFarmDB") or {}
    return [(k, as_dict(cfg.get("deStats"))) for k, cfg in db.items()
            if isinstance(cfg, dict) and cfg.get("deStats")]


def wilson(k, n, z=1.96):
    """95% interval for a share k/n."""
    if not n:
        return 0.0, 1.0
    p = k / n
    d = 1 + z * z / n
    c = (p + z * z / (2 * n)) / d
    h = z * math.sqrt(p * (1 - p) / n + z * z / (4 * n * n)) / d
    return max(0.0, c - h), min(1.0, c + h)


def tier_of(q, ilvl, weapon):
    """(label, table rows) of the disenchant tier, or (label, None) when the table has none."""
    qname = QUALITY_NAME.get(q)
    low, tiers = dz.TABLE.get(qname, (None, None))
    if tiers is None or ilvl is None or ilvl < low:
        return f"{qname or q} ilvl {ilvl} (not in the table)", None
    prev = low - 1
    for top, armor, wpn in tiers:
        if ilvl <= top:
            break
        prev = top
    else:
        top, armor, wpn = tiers[-1]
    rows = wpn if weapon and wpn else armor
    kind = " weapon" if weapon and wpn else (" armor" if wpn else "")
    return f"{qname} {prev + 1}-{top}{kind}", [(m, p, (lo + hi) / 2) for m, p, lo, hi in rows]


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("file", help="SavedVariables/KiwiFarm.lua, or a text file holding a /kfarm export")
    ap.add_argument("--items", action="store_true", help="also list every item disenchanted")
    args = ap.parse_args()
    found = [(k, st) for k, st in load(args.file) if st]
    if not found:
        sys.exit("no disenchants recorded: KiwiFarm 2.26-ah15 or later records them (in or out of a session)")

    tiers = {}  # label -> {"table", "casts", "mats": {name: [casts, qty]}, "items": [...]}
    for _, stats in found:
        for iid, s in stats.items():
            label, table = tier_of(s.get("q"), s.get("ilvl"), s.get("cls") == 2)
            t = tiers.setdefault(label, {"table": table, "casts": 0, "mats": {}, "items": [], "ilvl": s.get("ilvl") or 0})
            n = s.get("n", 0)
            t["casts"] += n
            t["items"].append((s.get("name") or f"item {iid}", s.get("ilvl"), n))
            for mid, m in as_dict(s.get("mats")).items():
                x = t["mats"].setdefault(m.get("name") or f"item {mid}", [0, 0])
                x[0] += m.get("casts", 0)
                x[1] += m.get("qty", 0)

    total = sum(t["casts"] for t in tiers.values())
    print(f"{total} disenchants recorded ({', '.join(k for k, _ in found)})")
    for label, t in sorted(tiers.items(), key=lambda kv: (kv[0].split()[0], kv[1]["ilvl"])):
        n = t["casts"]
        print(f"\n{label}: {n} casts")
        print(f"  {'material':26} {'got in':>8} {'share':>6} {'95% interval':>14} {'table':>6} {'qty':>5} {'table':>6}")
        table = {m: (p, q) for m, p, q in (t["table"] or [])}
        for name in sorted(set(t["mats"]) | set(table), key=lambda m: -(t["mats"].get(m, [0])[0])):
            k, qty = t["mats"].get(name, [0, 0])
            lo, hi = wilson(k, n)
            tp, tq = table.get(name, (None, None))
            flag = "  <- check" if tp is not None and not lo <= tp <= hi else ("  <- not in the table" if tp is None else "")
            print(f"  {name[:26]:26} {k:>8} {k / n if n else 0:>6.1%} {lo:>6.1%}-{hi:<6.1%} "
                  f"{'' if tp is None else format(tp, '.1%'):>6} {qty / k if k else 0:>5.2f} "
                  f"{'' if tq is None else format(tq, 'g'):>6}{flag}")
        if args.items:
            for name, ilvl, c in sorted(t["items"], key=lambda r: -r[2]):
                print(f"    {name[:34]:34} ilvl {ilvl or '?':>3} x{c}")
    if total < 100:
        print("\nfew casts so far: the intervals are wide; a 5% result needs a few hundred casts to pin down")


if __name__ == "__main__":
    main()
