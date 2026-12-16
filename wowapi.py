"""Minimal client for the WoW: Forever auction house API (https://wow-api.skyl3lazer.com/docs).

No dependencies. The key is read from the WOW_API_KEY environment variable or a
.env file next to this module, and sent in the X-API-Key header.
Prices are in copper (1g = 10000c).

Routes follow the API as of 2026-11-23: /history, /items and /listings. Only the
home (Horde) auction house is used; the /v1/neutral/... routes are never called.
The old /prices and /book routes are deprecated upstream; the old function names
below are kept as aliases on the new routes.
"""
import json
import os
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path


def _load_env():
    env = Path(__file__).with_name(".env")
    if env.exists():
        for line in env.read_text().splitlines():
            line = line.strip()
            if line and not line.startswith("#") and "=" in line:
                k, v = line.split("=", 1)
                os.environ.setdefault(k.strip(), v.strip())


_load_env()
BASE = os.environ.get("WOW_API_BASE", "https://wow-api.skyl3lazer.com").rstrip("/")
RETRIES = 3  # for HTTP 429 (rate limit) and 503 (snapshot being replaced / busy)


def _open(url, accept_json, timeout):
    req = urllib.request.Request(url)
    if accept_json:
        req.add_header("Accept", "application/json")
    key = os.environ.get("WOW_API_KEY")
    if key:
        req.add_header("X-API-Key", key)
    for attempt in range(RETRIES + 1):
        try:
            with urllib.request.urlopen(req, timeout=timeout) as r:
                return r.read()
        except urllib.error.HTTPError as e:
            if e.code not in (429, 503) or attempt == RETRIES:
                raise
            try:
                wait = float(e.headers.get("Retry-After") or 0)
            except ValueError:
                wait = 0
            time.sleep(min(max(wait, 2 ** attempt), 60))


def _get(path, **params):
    params = {k: v for k, v in params.items() if v is not None}
    url = BASE + path + ("?" + urllib.parse.urlencode(params) if params else "")
    return json.loads(_open(url, True, 120))


def _get_bytes(path):
    return _open(BASE + path, False, 300)


# --- one function per endpoint ---------------------------------------------

def status():
    """What the API serves: house ids, snapshot count and span. Use the home `house` fields."""
    return _get("/v1/status")


# Home house

def snapshots(since=None, until=None):
    """Home snapshots on record, oldest first: [{epoch, modified, diffed}]."""
    return _get("/v1/snapshots", since=since, until=until)


def snapshot_items(snapshot="latest"):
    """Every item's row in one home snapshot: {epoch, columns, rows}."""
    return _get(f"/v1/snapshots/{snapshot}/items")


def item_history(item_id, since=None, until=None):
    """One item's row in every home snapshot: {item_id, columns, rows}."""
    return _get(f"/v1/items/{item_id}/history", since=since, until=until)


def item_listings(item_id):
    """Current home listings: {item_id, epoch, listings: [[unit_price, qty], ...]}, cheapest first."""
    return _get(f"/v1/items/{item_id}/listings")


# The neutral house (/v1/neutral/...) is deliberately not wrapped: price checks
# use only the home (Horde) auction house.


# Raw files

def snapshot_archive(snapshot="latest"):
    """One snapshot's raw auction files, zipped (bytes). Kept 30 days. Use only the home
    files (commodities.json, items.json); ignore the neutral_*.json files.
    Counts as 20 requests against the rate limit."""
    return _get_bytes(f"/v1/snapshots/{snapshot}/archive")


# Items, crafting, studies

def items():
    """Every item that has been listed or appears in a recipe:
    {id: {name, sell_price, purchase_price, quality, ...}}."""
    return _get("/v1/items")


def item(item_id):
    return _get(f"/v1/items/{item_id}")


def tooltips():
    """Tooltip lines (binding, stats, ...) for items the server has looked up so far."""
    return _get("/v1/tooltips")


def vendor_goods():
    """Item ids a vendor sells without limit (for the home house's faction)."""
    return _get("/v1/vendor-goods")


def recipes():
    return _get("/v1/recipes")


def buyouts():
    """The service's study of past buyouts and price jumps."""
    return _get("/v1/buyouts")


# --- deprecated names, kept working on the new routes ----------------------

snapshot_prices = snapshot_items
item_prices = item_history


def item_book(item_id):
    """Old shape {item_id, epoch, home}, from the home (Horde) /listings route only.
    The neutral house is never checked."""
    home = item_listings(item_id)
    return {"item_id": item_id, "epoch": home.get("epoch"), "home": home.get("listings", [])}


# --- helpers ---------------------------------------------------------------

def rows_as_dicts(table):
    cols = table["columns"]
    return [dict(zip(cols, r)) for r in table["rows"]]


def est_sold(row):
    """Estimated units sold in a snapshot row: sold_qty + taken_qty (None-safe).
    sold_qty (partly bought commodity stacks) is null for gear. taken_qty covers both
    commodities and gear: a listing that vanished, unless a cheaper identical copy stayed up
    (see /openapi.json). gone_qty also counts cancellations, so it is not a sales figure."""
    return (row.get("sold_qty") or 0) + (row.get("taken_qty") or 0)


def gold(copper):
    if copper is None:
        return "-"
    sign, copper = ("-" if copper < 0 else ""), abs(int(round(copper)))
    g, rest = divmod(copper, 10000)
    s, c = divmod(rest, 100)
    return sign + (f"{g}g {s:02d}s {c:02d}c" if g else (f"{s}s {c:02d}c" if s else f"{c}c"))


def find_items(name, catalog=None, exact=False):
    if catalog is None:
        catalog = items()
    n = name.lower()
    return [(int(k), v) for k, v in catalog.items()
            if (v["name"].lower() == n if exact else n in v["name"].lower())]


# --- shared conventions (README, Conventions) --------------------------------

AH_CUT = 0.95          # the AH keeps 5% of every sale
SHARE = 0.10           # share of an item's daily sales one seller can expect to win
HOURS_PER_DAY = 1.0    # hours a day spent on one activity; an AH market's daily share is
                       # spread over them, so g/h = min(your rate, share x sold/day / hours) x net

# AH deposit, WoW Forever, confirmed from an in-game sale mail (2026-12-16): 3 Runecloth (vendor 4s
# each) cost a 60c deposit = 5% of vendor price x quantity, and the deposit came back with the sale.
# The rate is taken as the 2-hour listing's (the repo always assumes 2-hour listings).
# So a deposit only costs you on listings that expire unsold.
DEPOSIT_2H = 0.05
MAX_POSTS = 24         # cap on postings per sale for items that hardly sell

DATA = Path(__file__).with_name("data")


def ah_units_per_hour(sold_per_day, share=SHARE, hours_per_day=HOURS_PER_DAY):
    """Units of one item the AH absorbs per hour of the player's time."""
    return sold_per_day * share / hours_per_day


def load_cache(hours=None, warn_after=2 * 3600):
    """Offline cache written by scripts/fetch_snapshots.py.

    Returns (catalog, vendor_ids, recipes, snapshots), snapshots = [(epoch, table, gap_s)],
    oldest first, the last `hours` of them (all when None). gap_s is the time since the
    previous cached snapshot (None for the first file). Warns on stderr when the newest
    snapshot is older than warn_after seconds: the cache is stale or still downloading."""
    import sys
    snap_dir = DATA / "snapshots"
    need = [DATA / n for n in ("items.json", "vendor_goods.json", "recipes.json")]
    files = sorted(snap_dir.glob("*.json"), key=lambda f: int(f.stem)) if snap_dir.exists() else []
    if not files or not all(f.exists() for f in need):
        sys.exit("No cached data: run scripts/fetch_snapshots.py first.")
    age = time.time() - int(files[-1].stem)
    if age > warn_after:
        print(f"warning: newest cached snapshot is {age / 3600:.1f} h old; "
              "run scripts/fetch_snapshots.py to refresh.", file=sys.stderr)
    epochs = [int(f.stem) for f in files]
    start = 0 if hours is None else max(0, len(files) - hours)
    snaps = []
    for i in range(start, len(files)):
        try:
            t = json.loads(files[i].read_text())
        except ValueError:
            sys.exit(f"Corrupt cache file {files[i]}: delete it and re-run scripts/fetch_snapshots.py.")
        snaps.append((epochs[i], t, epochs[i] - epochs[i - 1] if i else None))
    cat, vendor, recipes = (json.loads(f.read_text()) for f in need)
    return cat, set(vendor), recipes, snaps


def is_diffed(table):
    """True when a snapshot carries change columns (it was compared with the one before)."""
    ci = table["columns"].index("gone_qty")
    return any(r[ci] is not None for r in table["rows"])


def market(snaps, ids=None):
    """Per item over cached snapshots [(epoch, table, gap_s)]:
    {item_id: {price, min, fill, sold_d, sure_d, new_d, gone_d, qty, lots, rows, listed}}.

    Rates are per calendar day: totals over every diffed snapshot in the window divided by the
    hours those snapshots cover, including hours when the item was not listed at all (it has no
    row then, and sold nothing). price = median fill_price, else min_price, over listed rows.
    rows = [(epoch, row dict)] for callers that need the series."""
    import statistics as st
    hours = 0.0
    per = {}
    for ep, t, gap in snaps:
        diffed = gap is not None and is_diffed(t)
        if diffed:
            hours += gap / 3600
        cols = t["columns"]
        for r in t["rows"]:
            if ids is not None and r[0] not in ids:
                continue
            d = dict(zip(cols, r))
            e = per.setdefault(r[0], {"rows": [], "sold": 0, "sure": 0, "new": 0, "gone": 0})
            e["rows"].append((ep, d))
            if diffed:
                e["sold"] += est_sold(d)
                e["sure"] += d.get("sold_qty") or 0
                e["new"] += d.get("new_qty") or 0
                e["gone"] += d.get("gone_qty") or 0
    rate = (lambda x: x / hours * 24) if hours else (lambda x: 0.0)
    out = {}
    for iid, e in per.items():
        rows = [d for _, d in e["rows"]]
        mins = [d["min_price"] for d in rows if d["min_price"]]
        fills = [d["fill_price"] for d in rows if d["fill_price"]]
        vals = [d["fill_price"] or d["min_price"] for d in rows if d["min_price"]]
        out[iid] = {
            "price": st.median(vals) if vals else None,
            "min": st.median(mins) if mins else None,
            "fill": st.median(fills) if fills else None,
            "sold_d": rate(e["sold"]), "sure_d": rate(e["sure"]),
            "new_d": rate(e["new"]), "gone_d": rate(e["gone"]),
            "qty": st.median(d["qty"] or 0 for d in rows),
            "lots": st.median(d["lots"] or 0 for d in rows),
            "listed": len(mins) / len(snaps), "hours": hours, "rows": e["rows"],
        }
    return out


# Selling speed (estimates, change per run): seconds of your time to repost one expired listing
# (mailbox + post), and what an hour of your time is worth elsewhere (near the best reliable farm).
# The first posting is part of the activity's own time (a craft's minute, a farm's hour).
REPOST_SECS = 10.0
TIME_GPH = 50.0


def posts_per_sale(m):
    """Estimated 2-hour postings per unit sold: units posted per day / units sold per day in the
    market (all sellers, every duration; an estimate), between 1 and MAX_POSTS."""
    if not m or m.get("new_d") is None:
        return 1.0                       # no posting data: assume it sells first time
    if not m.get("sold_d"):
        return MAX_POSTS
    return min(max(m["new_d"] / m["sold_d"], 1.0), MAX_POSTS)


def lost_deposit(vendor_unit, posts):
    """Expected deposit lost per unit sold (copper): each expired 2-hour posting forfeits
    DEPOSIT_2H x vendor price; the posting that sells gets its deposit back."""
    return DEPOSIT_2H * (vendor_unit or 0) * (posts - 1)


def sell_chance(m):
    """Historical chance that one 2-hour posting sells: units sold / units posted (0-1)."""
    return 1 / posts_per_sale(m)


def units_per_listing(m):
    """Typical listing size in that market (median qty / median lots), at least 1."""
    if not m or not m.get("lots"):
        return 1.0
    return max((m.get("qty") or 0) / m["lots"], 1.0)


def sell_costs(price, vendor_unit, m, repost_secs=None, time_gph=None):
    """Costs per unit sold on the AH (copper): the 5% cut, deposits lost on expired 2-hour postings,
    and the time spent reposting them (repost_secs at time_gph, shared over the listing's units).
    Also the historical sell chance per posting, postings per sale and hours to sell."""
    secs = REPOST_SECS if repost_secs is None else repost_secs
    gph = TIME_GPH if time_gph is None else time_gph
    posts = posts_per_sale(m)
    return {"cut": price * (1 - AH_CUT), "deposit": lost_deposit(vendor_unit, posts),
            "time": (posts - 1) * secs / 3600 * gph * 10000 / units_per_listing(m),
            "posts": posts, "chance": 1 / posts, "hours": posts * 2}


def ah_net(price, vendor_unit, m, repost_secs=None, time_gph=None):
    """What one unit sold on the AH really pays: price minus the cut, lost deposits and reposting time."""
    c = sell_costs(price, vendor_unit, m, repost_secs, time_gph)
    return price - c["cut"] - c["deposit"] - c["time"]


def cli(main, *args):
    """Run a script's main(); turn API and network errors into a one-line message."""
    import sys
    try:
        return main(*args)
    except urllib.error.HTTPError as e:
        hint = {401: "check WOW_API_KEY", 403: "check WOW_API_KEY", 404: "not found",
                429: "rate limited; wait a minute", 503: "snapshot being replaced; retry shortly"}
        sys.exit(f"API error {e.code} on {e.url}: {hint.get(e.code, e.reason)}")
    except urllib.error.URLError as e:
        sys.exit(f"Network error reaching {BASE}: {e.reason}")
