"""Price/vendor/liquidity report for items by name.

    python3 scripts/item_report.py "Flask of Mojo" "Righteous Orb"
    python3 scripts/item_report.py --file names.txt      # one name per line

Exact name match first, falls back to substring match. Items never seen on the
AH are reported as missing (for dungeon gear this usually means bind-on-pickup).

For each item it prints the home AH history (median, trend, flow per day), what is
listed right now, and the same for the neutral AH (Booty Bay etc.).
"""
import statistics as st
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import wowapi as w


def summarize(item_id, neutral=False):
    rows = w.rows_as_dicts(w.item_history(item_id, neutral=neutral))
    if not rows:
        return None
    days = max((rows[-1]["epoch"] - rows[0]["epoch"]) / 86400, 1e-9)
    mp = [r["min_price"] for r in rows if r["min_price"]]
    third = max(1, len(mp) // 3)
    tot = lambda k: sum(r[k] or 0 for r in rows)
    return {
        "snaps": len(rows), "listed": len(mp),
        "median": st.median(mp) if mp else None, "last": mp[-1] if mp else None,
        "early": st.median(mp[:third]) if mp else None,
        "late": st.median(mp[-third:]) if mp else None,
        "avg_qty": st.mean(r["qty"] or 0 for r in rows),
        "sold_d": tot("sold_qty") / days, "gone_d": tot("gone_qty") / days,
        "new_d": tot("new_qty") / days,
    }


def now(item_id, neutral=False):
    """Current listings: (lowest unit price, total qty, auctions)."""
    book = w.item_listings(item_id, neutral=neutral)
    return (book[0][0] if book else None), sum(q for _, q in book), len(book)


def print_house(label, item_id, vendor, neutral=False):
    s = summarize(item_id, neutral)
    low, qty, lots = now(item_id, neutral)
    print(f"  [{label}] now: lowest {w.gold(low)}, {qty} listed in {lots} auctions"
          + (f"; net after 5% cut {w.gold(low * 0.95)} vs vendor {w.gold(vendor)}" if low else ""))
    if not s or not s["median"]:
        print("    no listings in history")
        return
    print(f"    min-price median {w.gold(s['median'])}  last {w.gold(s['last'])}  "
          f"early→late {w.gold(s['early'])} → {w.gold(s['late'])}")
    print(f"    listed in {s['listed']}/{s['snaps']} snapshots, avg qty {s['avg_qty']:.0f}, "
          f"per day: sold {s['sold_d']:.1f}, gone {s['gone_d']:.0f}, new {s['new_d']:.0f}")


def main(names):
    cat = w.items()
    for name in names:
        hits = w.find_items(name, cat, exact=True) or w.find_items(name, cat)[:5]
        if not hits:
            print(f"{name}: never seen on the AH")
            continue
        for iid, v in hits:
            print(f"\n{v['name']} (id {iid}, {v['quality']}) vendor {w.gold(v['sell_price'])}")
            print_house("home", iid, v["sell_price"])
            print_house("neutral", iid, v["sell_price"], neutral=True)


if __name__ == "__main__":
    args = sys.argv[1:]
    if args[:1] == ["--file"]:
        args = [l.strip() for l in Path(args[1]).read_text().splitlines() if l.strip()]
    if not args:
        sys.exit(__doc__)
    main(args)
