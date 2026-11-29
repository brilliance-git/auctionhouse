"""Price a KiwiFarm farm log with Horde AH data and print a farm-log row.

    python3 scripts/kiwifarm_report.py path/to/KiwiFarm.lua            # last session
    python3 scripts/kiwifarm_report.py path/to/KiwiFarm.lua --last 3   # last 3 sessions
    python3 scripts/kiwifarm_report.py path/to/KiwiFarm.lua --list     # list sessions only

The file is WTF/Account/<ACCOUNT>/SavedVariables/KiwiFarm.lua, written by the modified
addon in addon/KiwiFarm (it adds `history`, one record per session with its runs).
WoW writes it on logout or /reload.

Each item is valued at max(vendor price, AH median of the last 7 days after the 5% cut).
Items never listed on the Horde AH (BoP dungeon gear) are valued at vendor.
"""
import argparse
import re
import statistics as st
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import wowapi as w

AH_CUT = 0.95
QUALITY = {-1: "?", 0: "grey", 1: "white", 2: "green", 3: "blue", 4: "epic", 5: "legendary"}


# ---------------------------------------------------------------- Lua parsing
_TOKEN = re.compile(r"""
    \s+ | --\[\[.*?\]\] | --[^\n]* |                  # whitespace and comments
    (?P<str>"(?:[^"\\]|\\.)*") |
    (?P<num>-?(?:0x[0-9a-fA-F]+|\d+\.?\d*(?:[eE][-+]?\d+)?|\.\d+)) |
    (?P<name>[A-Za-z_]\w*) |
    (?P<sym>[{}\[\]=,;])
""", re.S | re.X)

_ESC = {"n": "\n", "t": "\t", "r": "\r", "\\": "\\", '"': '"', "'": "'", "\n": "\n"}


def _unescape(s):
    def sub(m):
        e = m.group(1)
        if e[0].isdigit():
            return chr(int(e))
        return _ESC.get(e, e)
    return re.sub(r"\\(\d{1,3}|.)", sub, s[1:-1], flags=re.S)


def _tokens(text):
    pos = 0
    while pos < len(text):
        m = _TOKEN.match(text, pos)
        if not m:
            raise ValueError(f"cannot parse SavedVariables near: {text[pos:pos + 40]!r}")
        pos = m.end()
        kind = m.lastgroup
        if kind:
            yield kind, m.group(kind)


def parse_saved_variables(text):
    """Return {global_name: value} for a WoW SavedVariables file."""
    toks = list(_tokens(text))
    i = 0

    def value():
        nonlocal i
        kind, tok = toks[i]
        i += 1
        if kind == "str":
            return _unescape(tok)
        if kind == "num":
            return int(tok, 0) if re.fullmatch(r"-?(0x[0-9a-fA-F]+|\d+)", tok) else float(tok)
        if kind == "name":
            return {"true": True, "false": False, "nil": None}[tok]
        if tok == "{":
            return table()
        raise ValueError(f"unexpected token {tok!r}")

    def table():
        nonlocal i
        out, n = {}, 1
        while toks[i][1] != "}":
            if toks[i][1] == "[":
                i += 1
                key = value()
                i += 2  # ] =
                out[key] = value()
            elif toks[i][0] == "name" and toks[i + 1][1] == "=":
                key = toks[i][1]
                i += 2
                out[key] = value()
            else:
                out[n] = value()
                n += 1
            if toks[i][1] in ",;":
                i += 1
        i += 1
        return out

    result = {}
    while i < len(toks):
        name = toks[i][1]
        i += 2  # name =
        result[name] = value()
    return result


def as_list(t):
    """Lua array table -> Python list."""
    if not isinstance(t, dict):
        return []
    return [t[k] for k in sorted(k for k in t if isinstance(k, int))]


def find_histories(db):
    """Yield (profile_key, history list) for every profile that has a farm log."""
    for key, cfg in (db or {}).items():
        if isinstance(cfg, dict) and isinstance(cfg.get("history"), dict):
            yield key, as_list(cfg["history"])


# ---------------------------------------------------------------- pricing
class Pricer:
    def __init__(self):
        self.catalog = w.items()
        self.cache = {}

    def price(self, item_id, vendor):
        """(unit value, source, AH net or None, avg listed) for one item."""
        if item_id in self.cache:
            return self.cache[item_id]
        ah_net, avg_qty = None, 0
        if str(item_id) in self.catalog or item_id in self.catalog:
            since = int(time.time()) - 7 * 86400
            rows = w.rows_as_dicts(w.item_history(item_id, since=since))
            mp = [r["min_price"] for r in rows if r["min_price"]]
            if mp:
                ah_net = st.median(mp) * AH_CUT
                avg_qty = st.mean(r["qty"] or 0 for r in rows)
        if ah_net is not None and ah_net > vendor:
            out = (ah_net, "AH", ah_net, avg_qty)
        else:
            out = (vendor, "vendor", ah_net, avg_qty)
        self.cache[item_id] = out
        return out


def g(copper):
    return w.gold(round(copper or 0))


def items_of(t):
    return {int(k): v for k, v in (t.get("items") or {}).items()}


def value_items(pricer, items):
    rows = []
    for iid, it in items.items():
        qty, vendor = it.get("qty", 0), it.get("vendor", 0) or 0
        unit, src, ah_net, avg_qty = pricer.price(iid, vendor)
        rows.append({"id": iid, "name": it.get("name", "?"), "q": it.get("q", -1), "qty": qty,
                     "vendor": vendor, "unit": unit, "src": src, "ah_net": ah_net,
                     "avg_qty": avg_qty, "total": unit * qty})
    rows.sort(key=lambda r: -r["total"])
    return rows


def report(pricer, h, level):
    dur = h.get("duration") or 0
    hours = dur / 3600 if dur else 0
    runs = as_list(h.get("runs"))
    rows = value_items(pricer, items_of(h))
    coin, repairs = h.get("cash", 0), h.get("repairs", 0) or 0
    vendor_all = sum(r["vendor"] * r["qty"] for r in rows)
    best_all = sum(r["total"] for r in rows)
    cheap = sum(r["total"] for r in rows if r["q"] in (0, 1))
    net = coin + best_all - repairs
    start = time.strftime("%Y-%m-%d %H:%M", time.localtime(h.get("start", 0)))
    bosses = h.get("bosses") or {}

    print(f"\n=== {start}  {h.get('zone', '?')}  {dur / 60:.0f} min, {len(runs)} runs, "
          f"{h.get('kills', 0)} kills ===")
    if h.get("notes"):
        print(f"notes: {h['notes']}")
    missed = (h.get("skippedLoot") or 0) + (h.get("skippedMoney") or 0)
    if missed:
        print(f"WARNING: {missed} loot/coin messages were hidden by the client and not counted")
    print(f"{'item':34} {'qual':6} {'qty':>4} {'vendor ea':>12} {'AH net ea':>12} {'valued':>7} {'total':>12}")
    for r in rows:
        ah = g(r["ah_net"]) if r["ah_net"] is not None else "never listed"
        print(f"{r['name'][:34]:34} {QUALITY.get(r['q'], '?'):6} {r['qty']:>4} {g(r['vendor']):>12} "
              f"{ah:>12} {r['src']:>7} {g(r['total']):>12}")
    print(f"\ncoin {g(coin)}  +  loot {g(best_all)} (all at vendor: {g(vendor_all)})  "
          f"-  repairs {g(repairs)}  =  {g(net)}")
    if hours:
        print(f"g/hr: {net / 10000 / hours:.1f} net  |  {(coin + vendor_all - repairs) / 10000 / hours:.1f} "
              f"if everything is vendored  |  session clock {dur / 60:.0f} min")
    if "moneyStart" in h and "moneyEnd" in h:
        print(f"bag gold change during session: {g(h['moneyEnd'] - h['moneyStart'])} "
              f"(includes vendor sales and purchases)")
    if bosses:
        print("bosses: " + ", ".join(f"{k} x{v}" for k, v in sorted(bosses.items())))
    for n, run in enumerate(runs, 1):
        rr = value_items(pricer, items_of(run))
        rb = run.get("bosses") or {}
        print(f"  run {n}: {run.get('inside', 0) / 60:5.1f} min inside, {run.get('kills', 0)} kills, "
              f"coin {g(run.get('cash'))}, loot {g(sum(r['total'] for r in rr))}"
              + (f", bosses {sum(rb.values())}" if rb else ""))

    loot = ", ".join(f"{r['name']}{' x' + str(r['qty']) if r['qty'] > 1 else ''} ({g(r['total'])} {r['src']})"
                     for r in rows if r["q"] not in (0, 1))
    note = f"net {g(net)} after repairs {g(repairs)}" + (f", {net / 10000 / hours:.1f} g/hr" if hours else "")
    if h.get("notes"):
        note += f"; {h['notes']}"
    print("\nfarm-log row:")
    print(f"| {start[:10]} | {level} | {h.get('zone', '?')} | {len(runs)} | {dur / 60:.0f} | "
          f"{g(coin + cheap)} | {loot or '-'} | {note} |")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("file", help="SavedVariables/KiwiFarm.lua")
    ap.add_argument("--last", type=int, default=1, help="how many recent sessions to report (default 1)")
    ap.add_argument("--list", action="store_true", help="list the saved sessions without pricing them")
    ap.add_argument("--level", default="60")
    args = ap.parse_args()

    data = parse_saved_variables(Path(args.file).read_text(encoding="utf-8", errors="replace"))
    found = list(find_histories(data.get("KiwiFarmDB")))
    if not found:
        sys.exit("no farm log in this file: is the modified addon installed, and was a session finished "
                 "(/kfarm finish) before logging out or /reload?")
    pricer = None
    for key, history in found:
        print(f"# profile {key}: {len(history)} sessions")
        if args.list:
            for n, h in enumerate(history, 1):
                start = time.strftime("%Y-%m-%d %H:%M", time.localtime(h.get("start", 0)))
                print(f"  {n:3}. {start} {h.get('zone', '?'):28} {(h.get('duration') or 0) / 60:5.0f} min "
                      f"{len(as_list(h.get('runs')))} runs")
            continue
        pricer = pricer or Pricer()
        for h in history[-args.last:]:
            report(pricer, h, args.level)


if __name__ == "__main__":
    main()
