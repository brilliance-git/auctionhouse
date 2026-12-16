# Repo review and fixes (2026-12-16)

A full read-only review of the repo (scripts, `wowapi.py`, the KiwiFarm addon, tests and docs)
found 20 issues. This doc lists what was fixed, the numbers that changed, and which older docs
those changes affect. **Source for every number:** Horde AH (house 114), the cached snapshots
(687, 17 Nov – 16 Dec 2026), run on 2026-12-16 with the default assumptions below.

## Default assumptions (now shared, in `wowapi.py`)
| Setting | Value | Override |
|---|---|---|
| AH cut | 5% (`AH_CUT = 0.95`) | — |
| Your share of an item's daily sales | 10% (`SHARE`) | `--share` |
| Hours a day spent on one activity | **1** (`HOURS_PER_DAY`) | `--hours-per-day` |
| Time per craft, all-in | **1 minute** | `shuffle_scan.py --cast` |

g/h of the player's time = min(your rate, share × sold/day ÷ hours a day) × net price. Before
this, the farm scripts capped AH drops per clock hour (as if you farmed 24 hours a day), while the
shuffle scanner assumed 1 hour a day. Both now use the same setting.

## Bugs fixed
1. **Sales per day were overstated for items listed only part of the time.** An item with
   nothing listed has no row in a snapshot. The scripts divided sales by the hours the item *was*
   listed. Example: Flask of Natural Aggression showed 182 sold/day against ~43 over the calendar;
   Swiftstrike Shot 408 against 34. `wowapi.market()` now divides by every diffed hour in the
   window. Fixed in `shuffle_scan.py` and `farm_leaderboard.py` (and through them
   `dungeon_farm_model.py`).
2. **Shuffle maths mixed per-item and per-craft numbers** for recipes that make several items
   (115 recipes, e.g. Goldthorn Tea ×4). Everything is per craft now.
3. **Gear sales were never counted**, so `shuffle_scan.py --gear-ah` did nothing. Gear rows have
   `sold_qty` null but `taken_qty` set; `/openapi.json` confirms `taken_qty` covers gear. The README,
   `wowapi.est_sold` and the scanner said otherwise; all corrected.
4. **`fetch_snapshots.py` could leave a half-written file** that broke every offline script. It now
   writes `.tmp` files and renames them when complete. The offline scripts also warn when the
   newest cached snapshot is over 2 hours old.
5. **Crashes on bad arguments** (`dungeon_drops.py --help`, `item_report.py --file` with no path) and
   raw tracebacks on API errors. Both scripts use argparse now, and every script prints a one-line
   error via `wowapi.cli`.
6. **Three disenchant tables that disagreed.** `disenchant.py` is now the only Python copy, identical
   to the addon's sourced table. `tests/test_python.py` checks they match. Two errors went:
   weapon greens at 51+ are now .22/.75/.03 (was .20/.75/.05). `disenchant_cross.py` no longer adds
   1.3% Nexus Crystal *on top of* a whole Large Brilliant Shard (it is 98.7% shard or 1.3% Nexus).
7. Smaller fixes: `find_items(catalog={})` no longer re-downloads the catalog. A stored fallback of
   0.0 is no longer treated as missing in `dungeon_farm_model.ah_values`. `kiwifarm_report.py`
   dates are UTC by default (`--tz` to change), so the farm log doesn't depend on the machine.
   The farm model's Spawn of Hakkar comment now matches the code.

## Rule gaps fixed (everything in g/h)
- **`farm_leaderboard.py`** ranks by **max g/h** (g/day × share ÷ hours a day): the most the AH pays
  per hour of farming that item, whatever your rate. The whole-market g/day stays as a column.
- **`shuffle_scan.py`**: the g/h column used to equal profit/day under a new name, because the
  default craft limit was always below crafts per hour. Now g/h = profit per craft × min(crafts per
  hour, daily cap ÷ hours a day), and routes are chosen by g/h. `min/d` shows the crafting time
  that fills the daily cap.
- **`disenchant_cross.py`** caps shards at the same market share; past it, extra shards count at 0.
- **Krol'dok** is "maybe" instead of "reliable" until a full clear is logged: the only measured run
  (`docs/farm-log.md`, 2026-12-03) died on a 6-mob trash pack at 9.3 g/h.

## Addon
- **The tooltip's disenchant value is a weighted average** since 2.26-ah10 (decided after the
  review): each result counts at its chance, so the 1.3% Nexus Crystal adds ~0.62g to a 56+ blue,
  not ~47g. Before that, 2.26-ah9 showed only the most likely result.

## Not changed
- **Unsold sell-outs:** when an item's last listings sell, the next snapshot has no row, so those
  sales are never seen. It's an API limit (README, Known gaps).

## Re-run numbers (2026-12-16, defaults above)

**Shuffles** (`shuffle_scan.py`, 72-snapshot medians, 1-minute crafts, per craft):

| # | Craft → route | Profit per craft | Crafts/day cap | g/h |
|---|---|---|---|---|
| 1 | Ironfeather Leggings → DE (Nexus Crystal) | 29.0g | 5 | 157 |
| 2 | Warbear Helm → DE (Nexus Crystal) | 28.6g | 5 | 155 |
| 3 | Elemental Sharpening Stone → AH | 1.37g | 95 | 82 (craft speed caps it at 60/h) |
| 4 | Wild Leather Armor Kit → AH | 3.47g | 24 | 82 |
| 5 | Robe of the Archmage → DE | 11.6g | 5 | 56 |
| 6 | Flask of Natural Precision → AH | 4.86g | 10 | 48 |

Rows 1, 2 and 5 share one Nexus Crystal market: the caps don't add up. Flask of Natural
Aggression (#5 at 50 g/h before) drops out: its demand was the most overstated (bug 1).

**Farms** (`dungeon_farm_model.py`, conservative / anchored g/h; 3 h a day in brackets):

| Tier | Farm | g/h |
|---|---|---|
| reliable | Maraudon Princess loop (12 min) | 57 / 80 (57 / 80) |
| reliable | Zul'Farrak graveyard + pyramid (15 min) | 39 / 56 |
| maybe | Dire Maul East, Pusillin + lashers + Alzzin (12 min) | 105 / 134 (89 / 119) |
| maybe | Krol'dok | 47 / 47 |
| unlikely | Stratholme Living, Willey + Galford (15 min) | 191 / 219 (138 / 165) |
| unlikely | Stratholme Undead, ziggurats + Ramstein (15 min) | 105 / 134 |

The order is the same at 1, 3 or 24 hours a day; only the AH-drop part changes size. DME's
lashers (Living Essence, Heart of the Wild) and Strat's Righteous Orbs (~7.6g net, 16/h all
absorbed at 1 h a day) gain most.

**Leaderboard** (`farm_leaderboard.py`, whole history, max g/h at 10% for 1 h a day): Black Lotus
544, Essence of Water 456, Greater Eternal Essence 418, Dreamfoil 393, Arcane Crystal 334,
Rugged Leather 319. These are market ceilings: your own rate caps you first (Runecloth at
40/h is 1.9 g/h).

## Older docs this changes
- `farm-leaderboard-2026-11-23.md`: its "≤ g/day ÷ 240 per hour" assumed farming 24 h a day; at
  1 h a day the ceiling is g/day ÷ 10.
- `shuffle-markets-2026-12-03.md`, `findings-2026-11-22.md`: g/day figures used the inflated sales
  rate; convert with `shuffle_scan.py` / `farm_leaderboard.py` for current g/h.
- `dungeon-farms-viability-2026-11-23.md`, `classic-dungeons-real-drops-2026-11-25.md`,
  `dungeon-farms-prot-warrior-2026-11-23.md`: Krol'dok is "maybe" now, and Maraudon is the best
  reliable farm. "Raid gear after 9 Dec": that date has passed.
- `disenchant-cross-2026-12-11.md`: shard prices have moved (Large Radiant ~0.95g net now), and
  56+ blues no longer double-count the Nexus Crystal.

## Later the same day: epics at 61-65 give one Nexus Crystal
Wowhead Forever's "disenchants into" tab for Ironfeather Leggings (ilvl 61, item 252486) shows 50 of
50 disenchants giving a single Nexus Crystal, not Classic's 1-2. `disenchant.py` and the addon
(2.26-ah11) now use 1. That removes the top three shuffles above: Ironfeather Leggings and Warbear
Helm make ~4g per craft (~9% margin, below the scanner's 10% minimum), and Robe of the Archmage
loses money. Buying Ironfeather Leggings on the AH (~52g) to disenchant loses ~4.50g each.
The best shuffles are now Wild Leather Armor Kit and Elemental Sharpening Stone, ~81-82 g/h each.
