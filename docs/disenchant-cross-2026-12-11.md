# Shards vs vendor vs raw coin, per soloable dungeon (2026-12-11)

> **Update 2026-12-16** (`docs/review-fixes-2026-12-16.md`): 56+ blues no longer double-count the Nexus Crystal, shards are demand-capped, and shard prices have moved.

> **Update 2026-12-28: boss blues are mostly worth more vendored.** The "disenchant 41–50 and 56+"
> verdict below compares shards with the model's *conservative* vendor value (0.56x the
> Krol'dok-anchored curve). Both real samples match the anchored curve instead: Krol'dok's blues
> average 1.24g at ilvl 45.5 (conservative 0.69g), and the Razorfen Kraul log's 10 boss blues
> (ilvl 32–35) sold for 0.46g each (anchored ~0.53g, conservative ~0.30g). At the anchored curve and
> 7-day median shard prices (net: Small Radiant 0.78g, Large Radiant 0.94g, Small Brilliant 0.71g,
> Large Brilliant 1.87g, Nexus Crystal 44.65g), vendoring beats disenchanting at every item level
> from 39 to 65; the closest is ilvl 56 (2.43g against 2.61g). The scale in the model is unchanged.
> Also: `--median` prices the shards at the median over the **whole** history (since mid-November),
> not the last 7 days, so it overstates shards whose price has fallen (Large Radiant 1.75g against a
> 7-day 0.98g, Large Brilliant 2.76g against 1.97g, before the cut).

**Question:** with current Horde AH shard prices, which dungeons can a level-60 prot warrior
solo for the most gold per hour? For each dungeon, is it better to vendor the boss blues or
disenchant them? And how much does the raw coin from mobs add?

**How:** `scripts/disenchant_cross.py` reuses the dungeon model (`scripts/dungeon_farm_model.py`:
boss blues per run and item levels from real Wowhead Forever drop tables, routes and timings).
It prices each blue two ways:
- **Vendor:** the model's conservative vendor value.
- **Disenchant:** one shard per blue at the Horde AH min price, minus the 5% cut.

It then keeps the better of the two for each boss. Data comes from 567 Horde AH snapshots, the
latest at 13:29 GMT on Fri 11 Dec 2026, run in the cloud session. All numbers are **estimates**
until runs are timed (`docs/farm-log.md`).

## Short answer
- **Raw coin is small everywhere:** 4–13 g/hr. The best are Zul'Farrak (~12–13) and the SM
  Cathedral and Armory (~10–11). No farm makes its money from coin.
- **Disenchant by item level:**
  - **41–50 blues (Radiant shards):** disenchant at normal prices.
  - **56+ blues (Large Brilliant):** disenchant.
  - **51–55 blues (Small Brilliant):** vendor them. The shard is oddly cheap (~0.70–0.77g).
- **Best reliable farm with disenchanting:** **Zul'Farrak graveyard + pyramid (15 min)**,
  **~48 g/hr at today's prices and ~63 at median shard prices**. That puts it level with or
  above Krol'dok (~50 at both) and Maraudon (~42, vendor its blues).
- **Dire Maul East gains the most:** its 56+ blues make it **~86 g/hr now and ~97 at median**,
  up from ~58 vendoring. It's still "maybe" (test first), and the best reason to test it.
- **You need an enchanter** (yours or an alt's) with enough skill. Without one, only the vendor
  column applies and the old ranking stands.

## Shard prices (Horde AH, 11 Dec 2026)
| Shard | From blue ilvl | Latest (net) | Median min (net) | Listed now | Est. sold/day |
|---|---|---|---|---|---|
| Small Radiant Shard | 41–45 | 0.78g | 0.71g | 936 | 675 |
| Large Radiant Shard | 46–50 | **1.21g (dip)** | **1.80g** | 750 | 542 |
| Small Brilliant Shard | 51–55 | 0.73g | 0.66g | 213 | 213 |
| Large Brilliant Shard | 56+ | 2.42g | 2.83g | 1,975 | 806 |
| Nexus Crystal | 56+ (~1.3% per blue) | 43.61g | 50.35g | 114 | 39 |

"Net" means after the 5% AH cut. Small Glimmering, Large Glimmering, Small Glowing and Large
Glowing (blues below ilvl 41) are 0.04–0.49g, so vendor those.

**Disenchant tiers**, checked on Wowhead Forever's "disenchanted from" lists, are the same as
Classic. Wowhead has no disenchant data for Forever-only items (Krol'dok, Alcaz, the Drowned
City), so they're assumed to follow the same tiers.

**Large Radiant is in a dip:** 1.27g now, against a 1.90g median. That understates
disenchanting for Krol'dok, ZF and Uldaman, so the median column matters. Run
`disenchant_cross.py --median` to price at medians.

## Soloable farms: reliable and maybe (gold per hour)
| Farm | Tier | Raw coin | Blues vendored | Blues disenchanted (now) | Total, best of both: now | Total at median shards | Do |
|---|---|---|---|---|---|---|---|
| Krol'dok Stronghold | reliable | 7.9 | 37.2 | 29.8 | **49.7** | ~50 | Either (about even at median) |
| Zul'Farrak graveyard + pyramid (15 min) | reliable | 12.7 | 21.1 | 29.8 | **48.1** | **~63** | **Disenchant** |
| Maraudon Princess loop (12 min) | reliable | 5.6 | 29.6 | 18.3 | **42.2** | 42.2 | **Vendor** (Small Brilliant is cheap) |
| Uldaman back-door loop (15 min) | reliable | 4.8 | 18.0 | 26.7 | 31.7 | ~41 | Disenchant |
| Razorfen Downs full clear (12 min) | reliable | 6.0 | 16.7 | 23.8 | 30.7 | ~29 | Disenchant |
| SM Cathedral mass pull (12 min) | reliable | 10.3 | 9.6 | 12.6 | 28.8 | ~28 | Disenchant |
| The Drowned City full clear (10 min) | reliable | 6.8 | 14.3 | 14.1 | 23.6 | ~24 | Mixed: vendor the ilvl 39–40 blues |
| SM Armory full clear (12 min) | reliable | 11.1 | 3.2 | 4.6 | 18.1 | ~18 | Coin is most of it |
| Razorfen Kraul, City of Dalaran, SM Library, SM Graveyard, Ruins of Lordaeron | reliable | 2–7 | – | – | 8–16 | – | Vendor; not worth the time, except Razorfen Kraul: **measured 31–34 on 2026-12-19** (2 runs, `farm-log.md`) |
| **Dire Maul East: Pusillin + lashers + Alzzin (12 min)** | **maybe** | 3.9 | 38.0 | 65.3 | **85.6** | **~97** | **Disenchant** |
| BRD entrance loop (12 min) | maybe | 7.2 | 25.5 | 15.0 | 33.6 | 33.6 | Vendor |
| Alcaz Prison full clear (15 min) | maybe | 8.3 | 23.4 | 14.2 | 29.1 | 29.1 | Vendor |
| Sunken Temple: trolls > Jammal'an + Ogom | maybe | 6.6–7.0 | 12.5–13.0 | 7.2 | ~20 | ~20 | Vendor |

**Column notes:**
- "Total" includes the farm's other loot (cloth, leather, recipes, BoE drops; live AH, capped by
  demand). "Maybe" farms also have 2.5 g/hr of consumables taken off.
- The median totals are this doc's hand recalculation from the median prices above.
- **Krol'dok's blues** average ilvl ~45.5, so about half give Small Radiant and half Large
  Radiant. If most of them are 46+, disenchanting wins clearly.

**Unlikely solo** (for later): Stratholme ~95–124 g/hr with disenchanting (vs ~75–105
vendoring). LBRS ~89–91, Shaper's Terrace ~65–83, DM North ~80 and Scholomance ~72 all gain
10–20 g/hr from disenchanting. Run `disenchant_cross.py --all` for the full list.

## Can the AH absorb the shards?
| Shard | Farm makes per hour | Sold per day | 3 hours a day as a share of sales |
|---|---|---|---|
| Large Radiant | ~25–30 (Krol'dok, ZF) | 542 | ~15% |
| Large Brilliant | ~22 (DME) | 806 | ~8% |
| Small Radiant | ~30 (RFD) | 675 | ~14% |

Large Brilliant and both Radiant shards are deep enough. Selling more than ~15% of a day's
volume will press the price, so list in batches rather than all at once. A Nexus Crystal from
DME (one every ~3–4 hours) sells at ~44–50g, but only ~39 sell a day.

## What this changes
1. **If you have an enchanter, ZF moves up** to level with or above Krol'dok, and has the
   best raw coin of the reliable farms. Disenchant on ZF, Uldaman and RFD.
2. **Maraudon: keep vendoring.** Its ilvl 51–55 blues give a shard worth less than their
   vendor price.
3. **Dire Maul East is the biggest prize:** ~86–97 g/hr if it can be soloed. The measured
   Krol'dok run (died to a 6-mob pack, ranged mobs) says to fix self-healing first
   (`docs/farming-gear-2026-11-25.md`), then test one DME pack.
4. **Raw coin doesn't change the ranking.** At 4–13 g/hr it's a floor, not a farm.

Re-run with `WOW_API_KEY=proxy-injected python3 scripts/disenchant_cross.py [--median] [--all]`
after caching `data/` with `scripts/fetch_snapshots.py`.
