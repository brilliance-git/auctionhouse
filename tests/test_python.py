"""Offline tests for the Python helpers. No API key or network needed.

    python3 -m unittest discover -s tests -p 'test_*.py' -v
"""
import argparse
import math
import re
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(ROOT / "scripts"))
import disenchant as de
import wowapi as w

COLS = ["item_id", "min_price", "qty", "lots", "fill_price", "sold_qty", "gone_qty", "gone_value",
        "new_qty", "taken_qty"]


def snap(epoch, rows, gap=3600, diffed=True):
    """A cached snapshot tuple as wowapi.load_cache returns it."""
    full = []
    for r in rows:
        d = dict(item_id=r[0], min_price=r[1], qty=r[2], lots=1, fill_price=r[1], sold_qty=None,
                 gone_qty=0 if diffed else None, gone_value=0, new_qty=0, taken_qty=r[3] if diffed else None)
        d.update(r[4] if len(r) > 4 else {})
        full.append([d[c] for c in COLS])
    return (epoch, {"columns": COLS, "rows": full}, gap)


class Basics(unittest.TestCase):
    def test_gold(self):
        self.assertEqual(w.gold(123456), "12g 34s 56c")
        self.assertEqual(w.gold(-150), "-1s 50c")
        self.assertEqual(w.gold(7), "7c")
        self.assertEqual(w.gold(None), "-")

    def test_est_sold(self):
        self.assertEqual(w.est_sold({"sold_qty": 3, "taken_qty": 2}), 5)
        self.assertEqual(w.est_sold({"sold_qty": None, "taken_qty": 4}), 4)    # gear: taken_qty only
        self.assertEqual(w.est_sold({}), 0)

    def test_find_items_empty_catalog_does_not_download(self):
        self.assertEqual(w.find_items("x", catalog={}), [])

    def test_ah_units_per_hour(self):
        self.assertAlmostEqual(w.ah_units_per_hour(240, 0.10, 1), 24)
        self.assertAlmostEqual(w.ah_units_per_hour(240, 0.10, 24), 1)


class Deposits(unittest.TestCase):
    def test_runecloth_sale_mail(self):
        # Forever sale mail: 3 Runecloth (vendor 4s each) -> 60c deposit, refunded on sale
        self.assertAlmostEqual(w.DEPOSIT_2H * 400 * 3, 60)

    def test_only_expired_postings_cost(self):
        self.assertEqual(w.lost_deposit(10000, 1), 0)                 # sold on the first posting
        self.assertAlmostEqual(w.lost_deposit(10000, 3), 2 * 500)     # two expired 2-hour postings

    def test_posts_per_sale(self):
        self.assertAlmostEqual(w.posts_per_sale({"new_d": 84, "sold_d": 10}), 8.4)
        self.assertEqual(w.posts_per_sale({"new_d": 5, "sold_d": 10}), 1.0)
        self.assertEqual(w.posts_per_sale({"new_d": 5, "sold_d": 0}), w.MAX_POSTS)

    def test_ah_net(self):
        m = {"new_d": 30, "sold_d": 10}                               # 3 postings per sale
        self.assertAlmostEqual(w.ah_net(10000, 2000, m, repost_secs=0), 9500 - 2 * 100)

    def test_speed(self):
        m = {"new_d": 30, "sold_d": 10, "qty": 40, "lots": 2}            # 3 postings, 20 a listing
        c = w.sell_costs(10000, 0, m, repost_secs=36, time_gph=100)
        self.assertAlmostEqual(c["chance"], 1 / 3)
        self.assertAlmostEqual(c["hours"], 6)
        # 2 reposts x 36 s = 0.02 h x 100 g/h = 2g per listing, shared by 20 units
        self.assertAlmostEqual(c["time"], 2 * 36 / 3600 * 100 * 10000 / 20)
        fast = w.sell_costs(10000, 0, {"new_d": 10, "sold_d": 10}, repost_secs=36, time_gph=100)
        self.assertEqual(fast["time"], 0)                                 # sells first time: no cost


class Market(unittest.TestCase):
    def test_rate_counts_unlisted_hours(self):
        # 24 diffed hours; item 1 is listed (and sells 6) in only 2 of them -> 6 per day, not 72
        snaps = [snap(0, [(2, 100, 5, 0)], gap=None)]
        for h in range(1, 25):
            rows = [(2, 100, 5, 0)]
            if h in (5, 6):
                rows.append((1, 100, 10, 3))
            snaps.append(snap(h * 3600, rows))
        m = w.market(snaps)
        self.assertAlmostEqual(m[1]["sold_d"], 6.0)
        self.assertAlmostEqual(m[1]["hours"], 24.0)

    def test_undiffed_snapshots_are_left_out(self):
        snaps = [snap(0, [(1, 100, 5, 0)], gap=None),
                 snap(3600, [(1, 100, 5, 2)]),
                 snap(7200, [(1, 100, 5, 0)], diffed=False)]
        self.assertAlmostEqual(w.market(snaps)[1]["sold_d"], 48.0)

    def test_gear_sales_count(self):
        gear = {"sold_qty": None}           # gear rows: sold_qty is null, taken_qty is not
        snaps = [snap(0, [(9, 5000, 1, 0, gear)], gap=None), snap(3600, [(9, 5000, 1, 1, gear)])]
        self.assertAlmostEqual(w.market(snaps)[9]["sold_d"], 24.0)


class Disenchant(unittest.TestCase):
    def test_matches_addon_table(self):
        lua = (ROOT / "addon/KiwiFarm/KiwiFarm.lua").read_text()
        block = lua[lua.index("[2] = { min ="):lua.index("[STRANGE] = \"Strange Dust\"")]
        quals = {2: "Uncommon", 3: "Rare", 4: "Epic"}
        parts = re.split(r"\[(\d)\] = \{ min = (\d+),", block)[1:]
        res = re.compile(r"\{(\w+),([\d.]+),(\d+),(\d+)\}")
        for q, low, body in zip(parts[::3], parts[1::3], parts[2::3]):
            want_low, tiers = de.TABLE[quals[int(q)]]
            self.assertEqual(int(low), want_low)
            got = re.findall(r"\{ (\d+), a = \{ (.*?) \}(?:,\s*w = \{ (.*?) \})? \}", body, re.S)
            self.assertEqual(len(got), len(tiers), quals[int(q)])
            for (top, a, wpn), (ptop, pa, pw) in zip(got, tiers):
                conv = lambda s: [(getattr(de, n), float(p), int(lo), int(hi)) for n, p, lo, hi in res.findall(s)]
                self.assertEqual(int(top), ptop)
                self.assertEqual(conv(a), [(m, float(p), lo, hi) for m, p, lo, hi in pa])
                self.assertEqual(conv(wpn) if wpn else None,
                                 [(m, float(p), lo, hi) for m, p, lo, hi in pw] if pw else None)

    def test_blue_56_plus_is_not_double_counted(self):
        e = dict(de.expected("Rare", 60))
        self.assertAlmostEqual(e[de.LBRIL] + e[de.NEXUS], 1.0)

    def test_weapon_green(self):
        e = dict(de.expected("Uncommon", 58, weapon=True))
        self.assertAlmostEqual(e[de.GETERNAL], 0.75 * 1.5)
        self.assertAlmostEqual(e[de.LBRIL], 0.03)

    def test_epic_61_gives_one_nexus(self):
        self.assertEqual(de.expected("Epic", 61), [(de.NEXUS, 1.0)])

    def test_not_disenchantable(self):
        self.assertIsNone(de.expected("Uncommon", 3))
        self.assertIsNone(de.expected("Common", 60))

    def test_value(self):
        price = {de.SRAD: 100}.get
        self.assertAlmostEqual(de.value("Rare", 43, False, price), 100)


class FarmLeaderboard(unittest.TestCase):
    def test_capped_gph(self):
        import farm_leaderboard as fl
        s = {"sold_d": 240, "net": 10000, "vendor": 1000}
        gph, ah = fl.capped_gph(s, rate=30, share=0.10, hours_per_day=1)
        self.assertAlmostEqual(ah, 24)                       # market takes 24 of the 30
        self.assertAlmostEqual(gph, (24 * 10000 + 6 * 1000) / 10000)
        gph24, ah24 = fl.capped_gph(s, rate=30, share=0.10, hours_per_day=24)
        self.assertAlmostEqual(ah24, 1)


class ShuffleScan(unittest.TestCase):
    def setUp(self):
        import shuffle_scan as ss
        self.ss = ss
        self.args = argparse.Namespace(share=0.10, max_crafts=None, gear_ah=False, cast=60.0, de_cast=0.0,
                                       hours_per_day=1.0)

    def pricer(self, market, recipe):
        cat = {"1": {"name": "Mat", "is_stackable": True},
               "2": {"name": "Tea", "is_stackable": True, "sell_price": 0}}
        return self.ss.Pricer(cat, set(), {"r": recipe}, market, self.args)

    def test_multi_output_is_per_craft(self):
        recipe = {"item": 2, "qty": 4, "reagents": [[1, 1]], "category": "x", "name": "Tea", "profession": "Cooking"}
        market = {1: {"price": 100, "sold_d": 1e9}, 2: {"price": 100, "sold_d": 400}}
        x = self.ss.evaluate(recipe, self.pricer(market, recipe), self.args)
        b = x["best"]
        self.assertEqual(b["route"], "ah")
        self.assertAlmostEqual(x["cost"], 100)                        # one Mat per craft
        self.assertAlmostEqual(b["value"], 4 * 100 * w.AH_CUT)          # four Teas per craft
        self.assertAlmostEqual(b["cap"], 400 * 0.10 / 4)               # 40 Teas a day = 10 crafts
        self.assertAlmostEqual(b["gph"], (4 * 95 - 100) * 10)

    def test_craft_speed_caps_gph(self):
        recipe = {"item": 2, "qty": 1, "reagents": [[1, 1]], "category": "x", "name": "Tea", "profession": "Cooking"}
        market = {1: {"price": 100, "sold_d": 1e9}, 2: {"price": 1000, "sold_d": 1e6}}
        b = self.ss.evaluate(recipe, self.pricer(market, recipe), self.args)["best"]
        self.assertAlmostEqual(b["gph"], (950 - 100) * 60)             # 60 crafts an hour


class KiwiFarmShuffle(unittest.TestCase):
    """Shuffle sessions and disenchant odds from KiwiFarm 2.26-ah15 logs."""

    class Pricer:
        catalog = {"10": {"name": "Shard", "sell_price": 1}, "20": {"name": "Leather", "sell_price": 5}}

        def value(self, iid, vendor):
            return ({10: 20000}.get(iid, vendor), "AH", None)

        def replace_cost(self, iid):
            return ({20: 3000}.get(iid, 0), "AH")

    def test_worth_counts_materials_spent(self):
        import kiwifarm_report as kr
        h = {"kind": "shuffle", "moneyStart": 100000, "moneyEnd": 90000,        # 1g spent at the AH
             "bagDiff": {"10": {"d": 3}, "20": {"d": -4}},                          # +3 shards, -4 leather
             "crafted": {"30": {"name": "Shoulders", "qty": 3}},
             "de": [{"id": 30, "mats": {"10": 1}}] * 3, "deItems": {"30": {"name": "Shoulders", "q": 3, "ilvl": 50, "cls": 4}}}
        sh = kr.analyse_shuffle(self.Pricer(), h)
        self.assertEqual(sh["worth"], -10000 + 3 * 20000 - 4 * 3000)
        self.assertEqual(sh["de_casts"], 3)
        self.assertEqual(sh["de"][0]["mats"][10]["qty"], 3)
        self.assertEqual(sh["de"][0]["table"], [("Large Radiant Shard", 1, 1.0)])
        self.assertIsNone(kr.analyse_shuffle(self.Pricer(), {"moneyStart": 0, "moneyEnd": 0}))

    def test_tiers_and_interval(self):
        import kiwifarm_disenchants as kd
        label, rows = kd.tier_of(2, 58, True)
        self.assertEqual(label, "Uncommon 56-60 weapon")
        self.assertEqual(rows[0][0], de.ILLUSION)
        self.assertEqual(kd.tier_of(3, 61, False)[0], "Rare 56-65")
        lo, hi = kd.wilson(5, 100)
        self.assertTrue(lo < 0.05 < hi and hi < 0.12)


if __name__ == "__main__":
    unittest.main()
