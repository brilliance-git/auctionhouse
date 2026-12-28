"""Price a KiwiFarm farm log with Horde AH data, and print or save a farm-log row.

    python3 scripts/kiwifarm_report.py KiwiFarm.lua             # last session, from SavedVariables
    python3 scripts/kiwifarm_report.py export.txt               # or from a /kfarm export paste
    python3 scripts/kiwifarm_report.py KiwiFarm.lua --last 3    # last 3 sessions
    python3 scripts/kiwifarm_report.py KiwiFarm.lua --list      # list sessions, no pricing
    python3 scripts/kiwifarm_report.py KiwiFarm.lua --append    # also add the rows to docs/farm-log.md
    python3 scripts/kiwifarm_report.py KiwiFarm.lua --zones     # g/hr and run-to-run spread per zone, all sessions
    python3 scripts/kiwifarm_report.py KiwiFarm.lua --csv runs.csv   # one row per run, all sessions

Shuffle sessions (/kfarm shuffle, 2.26-ah15) are valued by the change in gold plus bags, which counts
the materials spent; crafts and each disenchant's results are listed next to the disenchant table.
Observed disenchant odds over all casts: scripts/kiwifarm_disenchants.py.

Input: WTF/Account/<ACCOUNT>/SavedVariables/KiwiFarm.lua, written by the modified addon in
addon/KiwiFarm on logout or /reload, or the text from `/kfarm export` (starts with "KFX1 ").

Items are valued at max(vendor price, AH median of the last 7 days after the 5% cut). Items never
listed on the Horde AH (BoP dungeon gear) are valued at vendor. Consumables used (items that left
your bags) are costed at what it takes to replace them: the vendor's price if a vendor sells them,
otherwise the AH median before the cut.
"""
import argparse
import csv
import json
import math
import re
import statistics as st
import sys
import time
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))
import wowapi as w
import disenchant as dz

AH_CUT = w.AH_CUT
FARM_LOG = ROOT / "docs" / "farm-log.md"
NPC_DOCS = ROOT / "docs"


def known_npcs():
    """{npc id: (name, is_boss)} from the Wowhead drop-table docs ("**Name** (trash), npc 123")."""
    out = {}
    for f in NPC_DOCS.glob("wowhead-drops-*.md"):
        for name, tag, npc in re.findall(r"\*\*([^*]+)\*\*(?: \(([^)]+)\))?,? npc (\d+)", f.read_text(encoding="utf-8")):
            out[int(npc)] = (name, tag not in ("trash",))
    return out


QUALITY = {-1: "?", 0: "grey", 1: "white", 2: "green", 3: "blue", 4: "epic", 5: "legendary"}


# ---------------------------------------------------------------- input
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
    """Lua array table (dict with int keys) or JSON list -> Python list."""
    if isinstance(t, list):
        return t
    if not isinstance(t, dict):
        return []
    return [t[k] for k in sorted(k for k in t if isinstance(k, int))]


def as_dict(t):
    """Lua/JSON table keyed by item id -> {int: value}. Empty tables may arrive as []."""
    if isinstance(t, dict):
        return {int(k): v for k, v in t.items()}
    return {}


def load(path):
    """Return [(profile, [session, ...])] from a SavedVariables file or a /kfarm export paste."""
    text = Path(path).read_text(encoding="utf-8", errors="replace")
    m = re.search(r"KFX1\s+(\{.*\})", text, re.S)
    if m:
        data = json.loads(m.group(1).replace("||", "|"))
        return [(data.get("char", "export"), as_list(data.get("sessions")))]
    db = parse_saved_variables(text).get("KiwiFarmDB") or {}
    return [(k, as_list(cfg["history"])) for k, cfg in db.items()
            if isinstance(cfg, dict) and isinstance(cfg.get("history"), (dict, list))]


# ---------------------------------------------------------------- pricing
class Pricer:
    def __init__(self):
        self.catalog = w.items()
        self.vendor_sells = set(w.vendor_goods())
        self.cache = {}

    def market(self, item_id):
        """(AH median lowest price over 7 days or None, avg listed)."""
        if item_id not in self.cache:
            med, avg_qty = None, 0
            if str(item_id) in self.catalog:
                rows = w.rows_as_dicts(w.item_history(item_id, since=int(time.time()) - 7 * 86400))
                mp = [r["min_price"] for r in rows if r["min_price"]]
                if mp:
                    med, avg_qty = st.median(mp), st.mean(r["qty"] or 0 for r in rows)
            self.cache[item_id] = (med, avg_qty)
        return self.cache[item_id]

    def value(self, item_id, vendor):
        """(unit value, 'AH'|'vendor', AH net or None)."""
        med, _ = self.market(item_id)
        net = med * AH_CUT if med else None
        return (net, "AH", net) if net and net > vendor else (vendor, "vendor", net)

    def replace_cost(self, item_id):
        """What it costs to buy one back: vendor price if a vendor sells it, else AH median."""
        info = self.catalog.get(str(item_id)) or {}
        if item_id in self.vendor_sells and info.get("purchase_price"):
            return info["purchase_price"], "vendor"
        med, _ = self.market(item_id)
        return (med, "AH") if med else (0, "unknown")


def g(copper):
    return w.gold(round(copper or 0))


def gph(copper, seconds):
    return copper / 10000 / (seconds / 3600) if seconds else 0.0


# ---------------------------------------------------------------- analysis
def analyse(pricer, h):
    """Everything the report, the farm-log row, --zones and --csv need for one session."""
    items = as_dict(h.get("items"))
    rows = []
    for iid, it in items.items():
        qty, vendor = it.get("qty", 0), it.get("vendor", 0) or 0
        unit, src, ah_net = pricer.value(iid, vendor)
        rows.append({"id": iid, "name": it.get("name", "?"), "q": it.get("q", -1), "qty": qty,
                     "vendor": vendor, "unit": unit, "src": src, "ah_net": ah_net, "total": unit * qty})
    rows.sort(key=lambda r: -r["total"])
    unit_of = {r["id"]: r["unit"] for r in rows}

    def items_value(d):
        out = 0
        for iid, qty in as_dict(d).items():
            if iid not in unit_of:
                unit_of[iid] = pricer.value(iid, 0)[0]
            out += unit_of[iid] * (qty if isinstance(qty, (int, float)) else qty.get("qty", 0))
        return out

    # bags: consumables used, other items that left (sold, turned in), and items that reached
    # the bags without a loot message. Only the Consumable item class counts as used up.
    used, gone, unlogged = [], [], []
    for iid, b in as_dict(h.get("bagDiff")).items():
        d, q = b.get("d", 0), b.get("q")
        name = b.get("name") or (pricer.catalog.get(str(iid)) or {}).get("name") or f"item {iid}"
        info = pricer.catalog.get(str(iid)) or {}
        if d < 0 and q != 0 and info.get("item_class") == "Consumable":
            cost, src = pricer.replace_cost(iid)
            used.append({"id": iid, "name": name, "qty": -d, "cost": cost * -d, "src": src})
        elif d < 0:
            gone.append({"id": iid, "name": name, "qty": -d})
        elif d > 0:
            extra = d - items.get(iid, {}).get("qty", 0) - as_dict(h.get("crafted")).get(iid, {}).get("qty", 0)
            if extra > 0:
                unlogged.append({"id": iid, "name": name, "qty": extra})
    used.sort(key=lambda r: -r["cost"])

    coin = h.get("cash", 0) or 0
    loot = sum(r["total"] for r in rows)
    repairs = h.get("repairs", 0) or 0
    consumables = sum(r["cost"] for r in used)
    boss = {}
    for name, b in (h.get("bossLoot") or {}).items():
        boss[name] = {"kills": (h.get("bosses") or {}).get(name, 0), "cash": b.get("cash", 0),
                      "loot": items_value(b.get("items"))}
    runs = []
    for run in as_list(h.get("runs")):
        rv = items_value({k: v.get("qty", 0) for k, v in as_dict(run.get("items")).items()})
        rb = sum(b.get("cash", 0) + items_value(b.get("items")) for b in (run.get("bossLoot") or {}).values())
        runs.append({"zone": run.get("zone"), "inside": run.get("inside", 0), "kills": run.get("kills", 0),
                     "deaths": run.get("deaths", 0), "combat": run.get("combat", 0), "cash": run.get("cash", 0),
                     "loot": rv, "boss_value": rb, "bosses": sum((run.get("bosses") or {}).values()),
                     "value": run.get("cash", 0) + rv})
    sources, npcs = [], known_npcs()
    for key, s in (h.get("sources") or {}).items():
        npc = npcs.get(int(key[1:])) if key[:1] == "c" and key[1:].isdigit() else None
        sources.append({"key": key, "name": s.get("name") or (npc and npc[0]) or key, "corpses": s.get("corpses", 0),
                        "cash": s.get("cash", 0), "loot": items_value(s.get("items")), "boss": bool(npc and npc[1])})
    sources.sort(key=lambda s: -(s["cash"] + s["loot"]))
    dur = h.get("duration") or 0
    net = coin + loot - repairs - consumables
    shuffle = analyse_shuffle(pricer, h)
    if shuffle and shuffle["worth"] is not None and h.get("kind") == "shuffle":
        net = shuffle["worth"]   # a shuffle spends materials: gold + bag change is the only honest total
    return {"shuffle": shuffle, "h": h, "rows": rows, "used": used, "gone": gone, "unlogged": unlogged, "coin": coin, "loot": loot,
            "vendor_all": sum(r["vendor"] * r["qty"] for r in rows), "repairs": repairs,
            "consumables": consumables, "net": net, "dur": dur, "boss": boss, "runs": runs,
            "sources": sources, "cheap": sum(r["total"] for r in rows if r["q"] in (0, 1))}


QUALITY_NAME = {2: "Uncommon", 3: "Rare", 4: "Epic"}


def analyse_shuffle(pricer, h):
    """Crafts, disenchants and the change in gold + bags of a session (2.26-ah15), or None."""
    crafted, de, de_items = as_dict(h.get("crafted")), as_list(h.get("de")), as_dict(h.get("deItems"))
    if not (crafted or de or h.get("kind") == "shuffle"):
        return None
    # gold + bags: what came in is worth what it sells for, what went out what it costs to replace
    worth, bags = None, []
    if "moneyStart" in h and "moneyEnd" in h:
        worth = h["moneyEnd"] - h["moneyStart"]
        for iid, b in as_dict(h.get("bagDiff")).items():
            d = b.get("d", 0)
            info = pricer.catalog.get(str(iid)) or {}
            name = b.get("name") or info.get("name") or f"item {iid}"
            if d > 0:
                unit, src, _ = pricer.value(iid, info.get("sell_price") or 0)
            else:
                unit, src = pricer.replace_cost(iid)
            bags.append({"id": iid, "name": name, "d": d, "unit": unit, "src": src, "total": unit * d})
            worth += unit * d
        bags.sort(key=lambda r: r["total"])
    # disenchants: per item, casts and the materials they gave, next to the table
    per_item = {}
    for e in de:
        iid = int(e.get("id", 0))
        it = per_item.setdefault(iid, {"casts": 0, "mats": {}})
        it["casts"] += 1
        for mid, qty in as_dict(e.get("mats")).items():
            m = it["mats"].setdefault(mid, {"casts": 0, "qty": 0})
            m["casts"] += 1
            m["qty"] += qty
    de_rows, de_value = [], 0
    for iid, it in per_item.items():
        meta = de_items.get(iid, {})
        got = 0
        for mid, m in it["mats"].items():
            m["name"] = (pricer.catalog.get(str(mid)) or {}).get("name") or f"item {mid}"
            m["unit"] = pricer.value(mid, 0)[0]
            got += m["unit"] * m["qty"]
        de_value += got
        table = dz.results(QUALITY_NAME.get(meta.get("q")), meta.get("ilvl"), meta.get("cls") == 2)
        de_rows.append({"id": iid, "name": meta.get("name") or f"item {iid}", "q": meta.get("q"),
                        "ilvl": meta.get("ilvl"), "casts": it["casts"], "mats": it["mats"], "value": got,
                        "table": table})
    de_rows.sort(key=lambda r: -r["casts"])
    craft_rows = [{"id": iid, "name": c.get("name", "?"), "qty": c.get("qty", 0)} for iid, c in crafted.items()]
    craft_rows.sort(key=lambda r: -r["qty"])
    return {"worth": worth, "bags": bags, "de": de_rows, "de_casts": len(de), "de_value": de_value,
            "crafts": craft_rows}


def shuffle_report(sh, dur, is_shuffle):
    print("\nshuffle" + ("" if is_shuffle else " activity (session not started with /kfarm shuffle)") + ":")
    if sh["crafts"]:
        print("  crafted: " + ", ".join(f"{r['name']} x{r['qty']}" for r in sh["crafts"]))
    if sh["de"]:
        print(f"  disenchanted {sh['de_casts']} items, materials worth {g(sh['de_value'])}"
              + (f" ({g(sh['de_value'] / sh['de_casts'])} a cast)" if sh["de_casts"] else ""))
        for r in sh["de"]:
            got = ", ".join(f"{m['name']} {m['qty']} in {m['casts']}/{r['casts']} casts"
                            for m in sorted(r["mats"].values(), key=lambda m: -m["casts"]))
            print(f"    {r['name'][:30]:30} {QUALITY.get(r['q'], '?'):6} ilvl {r['ilvl'] or '?':>3} x{r['casts']:<3} {got}")
            if r["table"]:
                print("      table: " + ", ".join(f"{m} {p:.0%} x{q:g}" for m, p, q in r["table"]))
    if sh["worth"] is not None:
        print("  gold + bags (in: sale value; out: cost to replace):")
        for b in sh["bags"]:
            print(f"    {b['name'][:34]:34} {b['d']:>+5} x {g(b['unit']):>10} ({b['src']}) = {g(b['total']):>12}")
        line = f"  net worth change {g(sh['worth'])}"
        if dur:
            line += f" = {gph(sh['worth'], dur):.1f} g/h over {dur / 60:.0f} min"
        print(line)
        print("  (posted but unsold items count as gone: finish the session before posting results)")


TZ = timezone.utc   # --tz sets it; the default keeps farm-log dates the same on every machine


def start_str(h, fmt="%Y-%m-%d %H:%M"):
    t = datetime.fromtimestamp(h.get("start", 0), TZ).strftime(fmt)
    return t + (f" {TZ.key if hasattr(TZ, 'key') else 'UTC'}" if "%H" in fmt else "")


def farm_log_row(a, level=None):
    h = a["h"]
    lvl = level or h.get("levelEnd") or h.get("levelStart") or "?"
    loot = ", ".join(f"{r['name']}{' x' + str(r['qty']) if r['qty'] > 1 else ''} ({g(r['total'])} {r['src']})"
                     for r in a["rows"] if r["q"] not in (0, 1))
    parts = [f"net {g(a['net'])}" + (f", {gph(a['net'], a['dur']):.1f} g/hr" if a["dur"] else ""),
             f"repairs {g(a['repairs'])}"]
    if a["consumables"]:
        parts.append(f"consumables {g(a['consumables'])}")
    if h.get("deaths"):
        parts.append(f"{h['deaths']} deaths")
    if h.get("bosses"):
        parts.append(f"{sum(h['bosses'].values())} bosses")
    if h.get("notes"):
        parts.append(h["notes"])
    return (f"| {start_str(h, '%Y-%m-%d')} | {lvl} | {h.get('zone', '?')} | {len(a['runs'])} | {a['dur'] / 60:.0f} | "
            f"{g(a['coin'] + a['cheap'])} | {loot or '-'} | {'; '.join(parts)} |")


def report(a):
    h, dur = a["h"], a["dur"]
    print(f"\n=== {start_str(h)}  {h.get('zone', '?')}  {dur / 60:.0f} min, {len(a['runs'])} runs, "
          f"{h.get('kills', 0)} kills, {h.get('deaths', 0)} deaths ===")
    who = [str(x) for x in (h.get("class"), h.get("levelStart") and f"level {h['levelStart']}",
                            h.get("ilvl") and f"avg ilvl {h['ilvl']}") if x]
    if who:
        print(", ".join(who) + (f"; durability {h['durStart']}% -> {h['durEnd']}%" if h.get("durEnd") is not None else ""))
    if h.get("combat") and dur:
        print(f"in combat {h['combat'] / 60:.0f} min ({100 * h['combat'] / dur:.0f}% of the session)")
    resumed = [p for p in as_list(h.get("pauses")) if p.get("start")]
    if resumed:
        print(f"paused and resumed {len(resumed)} time(s); pauses are left out of the clock, runs and bags")
    elif h.get("v", 1) < 3 and h.get("stop", 0) - h.get("start", 0) > (h.get("duration") or 0) + 600:
        print("WARNING: recorded by an older addon version and paused for a while: run times, bag changes and "
              "combat include the paused time")
    if h.get("notes"):
        print(f"notes: {h['notes']}")
    missed = (h.get("skippedLoot") or 0) + (h.get("skippedMoney") or 0)
    if missed:
        print(f"WARNING: {missed} loot/coin messages were hidden by the client and not counted")

    print(f"\n{'item':34} {'qual':6} {'qty':>4} {'vendor ea':>12} {'AH net ea':>12} {'valued':>7} {'total':>12}")
    for r in a["rows"]:
        ah = g(r["ah_net"]) if r["ah_net"] is not None else "never listed"
        print(f"{r['name'][:34]:34} {QUALITY.get(r['q'], '?'):6} {r['qty']:>4} {g(r['vendor']):>12} "
              f"{ah:>12} {r['src']:>7} {g(r['total']):>12}")

    print(f"\ncoin {g(a['coin'])}  +  loot {g(a['loot'])}  -  repairs {g(a['repairs'])}  "
          f"-  consumables {g(a['consumables'])}  =  {g(a['net'])}")
    if dur:
        vend = a["coin"] + a["vendor_all"] - a["repairs"] - a["consumables"]
        print(f"g/hr: {gph(a['net'], dur):.1f} net  |  {gph(vend, dur):.1f} if every item is vendored  |  "
              f"session clock {dur / 60:.0f} min")
    if "moneyStart" in h and "moneyEnd" in h:
        print(f"bag gold change: {g(h['moneyEnd'] - h['moneyStart'])} (includes vendor sales and purchases)")

    boss_src = [s for s in a["sources"] if s["boss"]]
    if boss_src:
        bt = sum(s["cash"] + s["loot"] for s in boss_src)
        total = a["coin"] + a["loot"]
        print(f"\nboss vs trash (from the corpse each item came from): boss {g(bt)}, trash {g(total - bt)}"
              + (f" = {gph(total - bt, dur):.1f} g/hr trash" if dur else ""))
        for s in boss_src:
            print(f"  {s['name']:30} x{s['corpses']}  coin {g(s['cash']):>12}  loot {g(s['loot']):>12}")
    elif a["boss"]:
        bt = sum(b["cash"] + b["loot"] for b in a["boss"].values())
        total = a["coin"] + a["loot"]
        print(f"\nboss vs trash (loot within 60 s of a boss kill counts as the boss's): "
              f"boss {g(bt)}, trash {g(total - bt)}"
              + (f" = {gph(total - bt, dur):.1f} g/hr trash" if dur else ""))
        for name, b in sorted(a["boss"].items(), key=lambda kv: -(kv[1]["cash"] + kv[1]["loot"])):
            print(f"  {name:30} x{b['kills']}  coin {g(b['cash']):>12}  loot {g(b['loot']):>12}")
    elif h.get("bosses"):
        print("bosses: " + ", ".join(f"{k} x{v}" for k, v in sorted(h["bosses"].items())))
    if a["sources"]:
        print("\nby loot source (corpse or object; IDs are Wowhead npc/object ids; names from docs/wowhead-drops-*):")
        for s in a["sources"][:15]:
            per = (s["cash"] + s["loot"]) / s["corpses"] if s["corpses"] else 0
            print(f"  {s['name'][:28]:28} {s['key']:>9}  x{s['corpses']:<3} coin {g(s['cash']):>12}  "
                  f"loot {g(s['loot']):>12}  per corpse {g(per)}")
    if a["used"]:
        print("\nconsumables used (left your bags):")
        for r in a["used"]:
            print(f"  {r['name'][:34]:34} x{r['qty']:<4} {g(r['cost']):>12} ({r['src']})")
    if a["gone"]:
        print("\nother items that left your bags (sold, turned in or destroyed; not counted as a cost):")
        print("  " + ", ".join(f"{r['name']} x{r['qty']}" for r in a["gone"]))
    if a["unlogged"]:
        print("\nin your bags but not in the loot log (missed loot, quest rewards or purchases):")
        for r in a["unlogged"]:
            print(f"  {r['name'][:34]:34} x{r['qty']}")
    if a["shuffle"]:
        shuffle_report(a["shuffle"], dur, h.get("kind") == "shuffle")
    if h.get("merchant"):
        print("note: a merchant was visited during the session, so sales and purchases are in the bag numbers")
    if a["runs"]:
        print()
        for n, r in enumerate(a["runs"], 1):
            print(f"  run {n}: {r['inside'] / 60:5.1f} min inside, {r['kills']} kills, {r['deaths']} deaths, "
                  f"coin {g(r['cash'])}, loot {g(r['loot'])}" + (f", bosses {r['bosses']}" if r["bosses"] else ""))
    print("\nfarm-log row:")
    print(farm_log_row(a))


def zones_summary(analyses):
    by_zone = {}
    for a in analyses:
        by_zone.setdefault(a["h"].get("zone", "?"), []).append(a)
    print(f"\n{'zone':28} {'sessions':>8} {'hours':>6} {'runs':>5} {'net g/hr':>9} {'g/run':>8} {'sd/run':>8} "
          f"{'runs for ±10%':>13}")
    for zone, lst in sorted(by_zone.items()):
        secs = sum(a["dur"] for a in lst)
        net = sum(a["net"] for a in lst)
        vals = [r["value"] / 10000 for a in lst for r in a["runs"]]
        mean = st.mean(vals) if vals else 0
        sd = st.stdev(vals) if len(vals) > 1 else 0
        need = math.ceil((1.96 * sd / (0.1 * mean)) ** 2) if mean and sd else "-"
        print(f"{zone[:28]:28} {len(lst):>8} {secs / 3600:>6.1f} {len(vals):>5} {gph(net, secs):>9.1f} "
              f"{mean:>8.1f} {sd:>8.1f} {need!s:>13}")
    print("g/run = coin + loot per run, before repairs; 'runs for ±10%': runs needed before the mean "
          "is within 10% at 95% confidence")


def write_csv(path, analyses):
    with open(path, "w", newline="") as f:
        out = csv.writer(f)
        out.writerow(["session_start", "zone", "run", "minutes_inside", "kills", "deaths", "combat_min",
                      "coin_g", "loot_g", "boss_value_g", "bosses"])
        for a in analyses:
            for n, r in enumerate(a["runs"], 1):
                out.writerow([start_str(a["h"]), r["zone"], n, round(r["inside"] / 60, 1), r["kills"], r["deaths"],
                              round(r["combat"] / 60, 1), round(r["cash"] / 1e4, 2), round(r["loot"] / 1e4, 2),
                              round(r["boss_value"] / 1e4, 2), r["bosses"]])
    print(f"wrote {path}")


def append_rows(rows):
    text = FARM_LOG.read_text(encoding="utf-8")
    lines = text.rstrip("\n").split("\n")
    lines = [l for l in lines if not re.fullmatch(r"\|(\s*\|){8}", l.strip())]  # drop the empty placeholder row
    added = 0
    for row in rows:
        if row not in lines:
            lines.append(row)
            added += 1
    FARM_LOG.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"added {added} row(s) to {FARM_LOG.relative_to(ROOT)}" + (" (others already there)" if added < len(rows) else ""))


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("file", help="SavedVariables/KiwiFarm.lua, or a text file holding a /kfarm export")
    ap.add_argument("--last", type=int, default=1, help="how many recent sessions to report (default 1)")
    ap.add_argument("--list", action="store_true", help="list the saved sessions without pricing them")
    ap.add_argument("--append", action="store_true", help="add the reported sessions to docs/farm-log.md")
    ap.add_argument("--zones", action="store_true", help="per-zone g/hr and run spread over ALL sessions")
    ap.add_argument("--csv", metavar="PATH", help="write one row per run, ALL sessions")
    ap.add_argument("--level", help="override the level column")
    ap.add_argument("--tz", help="time zone for dates and times, e.g. America/Chicago (default UTC)")
    args = ap.parse_args()
    if args.tz:
        global TZ
        from zoneinfo import ZoneInfo
        TZ = ZoneInfo(args.tz)

    found = load(args.file)
    if not any(h for _, h in found):
        sys.exit("no farm log in this file: is the modified addon installed, and was a session finished "
                 "(/kfarm finish) before logging out or /reload?")
    pricer, all_an, rows = None, [], []
    for key, history in found:
        print(f"# {key}: {len(history)} sessions")
        if args.list:
            for n, h in enumerate(history, 1):
                print(f"  {n:3}. {start_str(h)} {h.get('zone', '?'):28} {(h.get('duration') or 0) / 60:5.0f} min "
                      f"{len(as_list(h.get('runs')))} runs")
            continue
        pricer = pricer or Pricer()
        if args.zones or args.csv:
            all_an += [analyse(pricer, h) for h in history]
        for h in history[-args.last:]:
            a = analyse(pricer, h)
            report(a)
            rows.append(farm_log_row(a, args.level))
    if args.zones:
        zones_summary(all_an)
    if args.csv:
        write_csv(args.csv, all_an)
    if args.append and rows:
        append_rows(rows)


if __name__ == "__main__":
    w.cli(main)
