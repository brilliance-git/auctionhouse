# Shuffle markets: craft → disenchant — 2026-12-03

> **Update 2026-12-16** (`docs/review-fixes-2026-12-16.md`): the scanner now works per craft, in g/h with 1-minute crafts, and counts sales over every hour (several markets below were overstated). Current numbers are in `docs/review-fixes-2026-12-16.md`.

**Question:** is the Leatherworking → disenchant "shuffle" from a Reddit post (r/classicwow,
late 2026) still profitable on our server? And are there other shuffle markets nobody talks
about?

A *shuffle* means crafting items for their disenchant materials rather than to use or sell
them. The WotLK version was the Saronite shuffle: prospect, craft rings, disenchant. In the
post, the author crafts bind-on-pickup blue Leatherworking gear and disenchants it into shards
(only the Enchanting profession is needed, not its skill level). A commenter points out that
this should stay profitable because it's tedious, just at lower margins.

**Source for every number below, unless marked otherwise:** Horde AH (house 114), medians of the
last 72 hourly snapshots, **30 Nov 19:26 – 3 Dec 20:04 UTC 2026**. Computed by
`scripts/shuffle_scan.py` from the `snapshot_items` tables cached in `data/`. Recipes, the catalog
and vendor goods come from `/v1/recipes`, `/v1/items` and `/v1/vendor-goods`, pulled 2026-12-03.
Prices are still settling after the 4 Nov launch. Re-run before acting:
```sh
python3 scripts/fetch_snapshots.py
python3 scripts/shuffle_scan.py --top 40
python3 scripts/shuffle_scan.py --item "Mender's Leather Shoulders"   # one recipe's breakdown
```

---

## 1. Method (`scripts/shuffle_scan.py`)

- **Material cost** for each of the 2,484 recipes in `/v1/recipes`:
  - reagents a vendor sells cost the vendor price;
  - everything else costs its median `fill_price`, the realistic price when buying volume;
  - an intermediate (bar, bolt, cured hide…) costs whichever is cheaper: its AH price or its
    own recipe, two levels deep. Curing your own hides (hide + vendor Salt) saves ~2s per
    Cured Heavy Hide.
- **What a craft is worth**, taking the best of three routes:
  - **de:** expected disenchant mats × their price after the 5% cut.
  - **ah:** the crafted item's own price after the cut. Commodities only by default (`--gear-ah`
    adds gear, but gear prices are asking prices and gear sales can't be seen).
  - **vendor:** the item's vendor price.
- **Disenchant yields are not in the API.** The script uses the Classic disenchant table:
  - **blue gear:** 1 shard (item level 41–45 → Small Radiant, 46–50 → Large Radiant,
    26–30 → Large Glimmering, and so on);
  - **green gear:** dust, essence or shard at 75/20/5% (weapons swap the dust and essence
    chances);
  - **epics:** 2–4 shards at item level 40–55; 1 Nexus Crystal at 56–60; **1–2 Nexus Crystals
    at 61+**.

  This matches the Reddit post's shard list (boots, ilvl 45 → Small Radiant; shoulders, ilvl 47
  → Large Radiant; helms, ilvl 30 → Large Glimmering). The epic yields are **unverified in
  Forever**; see section 4.
- **Demand cap:** crafts per day = min over the output mats (and the AH-bought reagents) of
  sold/day × share ÷ units per craft. **Share = 10%** (`--share`), the same assumption as
  `docs/farm-leaderboard-2026-11-23.md`. Routes with no demand cap (vendor) are capped at
  100 crafts a day (`--max-crafts`).
- **Left out by default:**
  - **Season of Discovery recipes:** 287 recipes whose `/v1/recipes` category is
    `SEASON OF DISCOVERY` (Scarlet Infiltrator's/Huntsman's/Soldier's sets, Devilcore…). They
    are probably not in Forever, and the only big vendor flips came from them
    (`--include-sod` adds them back).
  - **Cooldown crafts:** transmutes and Mooncloth. These are daily or multi-day cooldowns, not
    shuffles, and they're never used as cheap intermediates (`--include-cooldowns` adds them).
- **Not counted:**
  - buying the recipe;
  - the skill to craft it;
  - the Enchanting skill to disenchant it (the post says unlevelled Enchanting worked);
  - the tanning-rack and other crafting-station cooldowns;
  - AH deposits.

---

## 2. The Reddit Leatherworking shuffle: still profitable, shoulders only

All 24 items in the post exist in `/v1/recipes`. Its "Shoulder" items are named "Shoulders" in
game, except Skulker's Leather Shoulder.

| Line | Shard (after cut) | Material cost | Profit per craft | Curing your own hides | Verdict |
|---|---|---|---|---|---|
| **Shoulders → Large Radiant**: Mender's (Leather and Mail), Skirmisher's Mail, Skycaller's (Leather and Mail), Prowler's, Skulker's | 1g 93s 77c | 1g 60s–1g 68s | **26s–34s** | **32s–40s** | **do it** (20–26% margin) |
| Boots → Small Radiant: Mender's (Leather Shoes, Mail Boots), Skirmisher's, Skycaller's, Prowler's, Skulker's | 66s 23c | 50s–55s | 11s–16s | 14s–19s | small |
| Helms → Large Glimmering: Trapper's, Defender's | 35s 44c | ~26s | ~10s | ~12s | small |
| Helms: Wisdom's, Brawler's | 35s 44c | 30s–32s | 3s–5s | 6s–8s | not worth it |
| **Lose money:** Stalker's (Elemental Air ~70s), Warden's (Elemental Earth ~36s), Stormrider's (Cerulean Dye ~81s), Totemic (Sulfuric Acid) | | | **−3s to −2g 31s** | | **avoid** |

**Shard markets over 16 days** (median `fill_price`, first third vs last third of 17 Nov – 3 Dec):

| Shard | Then → now | Sold/day (est.) | Certain sales/day | Listed |
|---|---|---|---|---|
| Large Radiant Shard | 1g 80s → 1g 98s (+10%) | ~694 | ~195 | ~460 |
| Small Radiant Shard | 75s → 70s (−7%) | ~998 | ~339 | ~800 |
| Large Glimmering Shard | 41s → 36s (−12%) | ~1,069 | ~206 | ~1,770 |

**Scale is the limit, not the margin.** The post's 140-craft batch is 20–70% of a day's Large
Radiant sales. At a 10% share, the shoulders, boots and helms together make roughly
**35–45g a day**. The post's "4,500g" needs a much larger share or a busier realm.

**Material supply** (listed on the AH, last 3 days): Thick Leather ~11,500, Pristine Hide
~2,900 and Pristine Leather ~1,600 are deep. Iridescent Pearl, Citrine and Jade are only ~400
each, and 140 Mender's Shoulders alone would need 420 pearls. Spread batches across the gem
variants. Skycaller's (Elemental Water, ~1,400 listed) is the deepest.

---

## 3. Every shuffle market, totalled per disenchant mat

Many recipes feed the same shard, so the real limit is the shard market. This table takes the
best recipe for each mat and caps it at a 10% share of that mat's daily sales.

| Disenchant output (after cut) | Best recipes (profession, item level) | Profit per craft | Mats absorbed per day (10% share) | ≈ g/day |
|---|---|---|---|---|
| **Nexus Crystal** (55g 10s) | Ironfeather Leggings, Warbear Helm, Invulnerable Mail (LW epics, 61–63) | 25g–31g | ~2.5 crystals → ~1.7 crafts | **~50**, **if** 1.5 crystals per epic (section 4) |
| **Large Radiant Shard** (1g 94s) | **Green Lens** (Engineering, 49): 54s, 39% margin, but its Jade and Aquamarine cap it at ~28/day; then the LW shoulders (32–40s) | 32s–54s | ~69 | **~30** |
| Small Radiant Shard (66s) | LW boots: Mender's, Skycaller's, Prowler's | 14s–19s | ~100 | ~17 |
| Large Glimmering Shard (35s) | Trapper's and Defender's Leather Helm (LW), **Acolyte's Chain Helm** (Blacksmithing, 11s) | 11s–12s | ~107 | ~13 |
| Greater Nether Essence (1g 33s) | Dreambough Wand (Enchanting, 48) | 19s | ~50 | ~10 |
| Strange Dust, Lesser and Greater Astral Essence | Heavy Linen Gloves, Greater Magic Wand, Hillman's Shoulders | under 4s | | under 3 each |

**Total:** about **90–120g a day** across all shuffle markets at a 10% share, and that needs
Leatherworking, Engineering, Blacksmithing and Enchanting. **Leatherworking + Enchanting only
(the post's setup): ~45g a day, or ~95g if the Nexus yield holds.**

### Hidden markets that aren't disenchanting
| Market | What | Profit | ≈ g/day at 10% share | Needs |
|---|---|---|---|---|
| **Smelting Dark Iron** | 8 Dark Iron Ore (20s 94c each) → Dark Iron Bar sold at 2g 11s 85c after cut | 44s per bar (26%) | ~23 | Mining, plus the Black Forge in Blackrock Depths |
| Engineering explosives | EZ-Thro Grenade (21s per craft, 184%), Goblin Sapper Charge (13s), SAF-T Clever Dynamite (66s) | | ~5–6 each | Engineering |
| Leatherworking kits | Mystic and Forceful Thick Armor Kits | 9s–12s | ~5–7 each | Leatherworking |
| Vendor flips | Raptor Hide Harness (5s) and pennies on a few Engineering parts | | under 6 | |

The only large vendor flips (crafting something that vendors for more than its materials) were
Season of Discovery recipes, such as Scarlet Infiltrator's Bracers: 8 Rugged Leather →
2g 07s vendor price, 60s per craft. Check in game whether these recipes exist in Forever before
counting on them.

---

## 4. Verify before investing

1. **Epic disenchant yield.** Disenchant one item-level 61+ crafted epic and note how many Nexus
   Crystals it gives. With exactly 1 crystal, Ironfeather Leggings make ~3g 50s and Warbear
   Helm ~1g 90s instead of ~30g, which drops the Nexus line out of the table.
2. **Disenchant skill.** Confirm that unlevelled Enchanting really disenchants item-level 45–49
   blues (the post says it does).
3. **Recipe access and cost.** Ironfeather Leggings and Invulnerable Mail are rare pattern
   drops. Warbear Helm needs Timbermaw reputation. The post's shoulder patterns need Friendly
   with the Commerce Authority. Green Lens is an Engineering recipe.
4. **Season of Discovery recipes.** Are the Scarlet sets learnable in Forever? If so, rerun with
   `--include-sod`.

---

## 5. What this changes

- The character's plan (README part 2) is unchanged. These are profession side income, and
  the character has neither Leatherworking nor Enchanting recorded in the docs.
- With Leatherworking + Enchanting on an alt: craft the **Mender's, Skirmisher's, Skycaller's and
  Prowler's Shoulders** (Large Radiant), cure your own hides, and list about 70 shards a day.
  Fill the rest of the day with boots and helms. Skip Stalker's, Warden's, Stormrider's and
  Totemic.
- Add Engineering for Green Lens, the best single shuffle at 54s per craft.
