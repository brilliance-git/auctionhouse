# KiwiFarm, modified for farm testing

A copy of KiwiFarm 2.26 by MiCHaeL (CurseForge project 350500, GPLv3), with a **farm log**
added so that test runs can be priced against the Horde AH with `scripts/kiwifarm_report.py`.
Everything the original addon does still works the same way.

## What was added (version 2.26-ah8)

### The farm log
One record per session in the SavedVariables (`history`, the last 300 sessions), with one entry
per instance run inside it. Each session and each run holds:

| Data | Notes |
|---|---|
| Time | Start, end, session time (pauses excluded); minutes inside the instance per run |
| Coin, quest gold | From your own "You loot ..." messages |
| Every item looted | By **item ID**, with name, quality, quantity and the game's vendor price |
| Kills, deaths | Deaths from `PLAYER_DEAD` |
| Time in combat | The rest of the session is resting, walking and resetting |
| Boss kills | By name, from `ENCOUNTER_END` |
| **Boss loot vs trash** | Coin and items looted within 60 s of a boss kill count as that boss's |
| **Loot sources** | Each corpse or object looted (Wowhead npc/object ID, and the name if it was your target), with its coin and items. Best effort: if Forever hides the IDs, this stays empty |
| Repairs | Paid at a merchant while the session is open, or up to 15 minutes after it finished |
| **Bag change** | Bags are counted at the start and the finish, and the difference is kept: it shows consumables used and loot the log missed |
| Character | Class, level at start and end, average item level, durability at start and end |
| Bag gold | At the start and the end, as a cross-check |
| Hidden messages | Loot and coin messages the client hid from addons (`skippedLoot`, `skippedMoney`) |
| Notes | From `/kfarm note` |

**Pausing** (`/kfarm stop`, or logging out) really pauses: run time, combat, kills, loot and
bag changes stop counting until `/kfarm start`, and a session finished while paused ends at the
moment it was paused. If you fight while paused, the addon reminds you in chat.

A new run starts after an instance reset, a logout or another instance. A corpse run or a /reload
stays in the same run.

### Quality of life
- **`/kfarm export [n|open]`** opens a window with the last n sessions (default 1) as text, already
  selected: press Ctrl+C and paste it into a chat. `open` exports the session in progress.
- **Auto-finish after 20 idle minutes** (no loot, kill, combat or zone change). The idle time is
  left out of the session. `/kfarm idle <minutes>` changes it, `/kfarm idle 0` turns it off.
- A **warning when you log out** with a session still open, and a **reminder at login** if a
  session was left unfinished.
- **Live AH prices in game.** `Prices.lua` holds the Horde AH price of every item (median lowest
  price over 7 days, after the 5% cut) and adds a "Horde AH" price source. The first time the
  file loads, it's switched on for white quality and up, so the on-screen "Gold items" and
  "Gold/hour" use max(vendor, AH): the same rule as the report script. `/kfarm prices` shows the
  file's age, and the addon warns at login when it's more than 7 days old.
- Ships complete: the upstream `Libs` (minimap icon) and `Localization` (translations) folders
  are in the repo and the zip. The addon still runs if they're missing (English texts, no icon).
- `/kfarm log [n]` prints the last sessions in chat; `/kfarm note <text>` adds a note to the
  session in progress, or to the last one.
- Two small fixes: the daily-reset list was capped on the wrong list, and `/kfarm resetpos`
  didn't reset the vertical position.


### Disenchant or sell? (new in 2.26-ah5; Auctionator prices and the new row in 2.26-ah8)
Green, blue and epic **armor and weapons** get one extra tooltip row, right under "Sell Price"
(bags, links in chat, loot, anywhere the game shows an item tooltip). It's a two-column row,
like Auctionator's:

    Disenchant (Large Brilliant Shard)              1g 71s 00c     (coin icons in game)

- **Left: the most likely result.** The single highest-chance result for the item's quality and
  item level, with its quantity: `Disenchant (Large Brilliant Shard)`,
  `Disenchant (1-2 Illusion Dust)`, `Disenchant (2-4 Small Radiant Shard)`.
- **Colour = verdict.** Green when disenchanting pays most; grey when vendoring or selling the
  item on the AH pays more. The rule: the highest of the DE value (below), the vendor price and
  the item's own AH price. Values within 5% of the best count as a tie, and a tie goes to the
  least effort: Vendor, then AH, then Disenchant.
- **Right: the most likely result's value** (2.26-ah14): its average quantity x its AH price, so
  `Disenchant (1-2 Illusion Dust)` shows 1.5 dust. Rarer results don't count: a 20% Greater Eternal
  Essence or a 1.3% Nexus Crystal doesn't lift the row. `/kfarm de check` also prints the weighted
  average over every result (each result x its chance x its average quantity x its AH price; `>=` if
  a rarer result has no price). If the most likely result has no AH price, the item gets no row.
- The disenchant tables (dust, essence and shard by quality and item level, armor and weapons apart
  for greens) are one commented table near the top of the "Disenchant or sell?" block in
  `KiwiFarm.lua`, with their sources, so they're easy to fix.
- **AH fees** (2.26-ah12): the item's AH price is after the 5% cut and after the 2-hour deposits you'd
  expect to lose. A Forever posting costs 5% of the vendor price and is refunded when it sells, so
  only expired postings cost: deposit x (postings per sale - 1), postings per sale from Prices.lua.
  Disenchant materials have a 1c vendor price, so posting them costs ~nothing.
- **Selling speed** (2.26-ah12): Prices.lua carries each item's history of how often a 2-hour posting
  sells and its usual listing size. Every expected repost costs your time, 10 s at 50 g/h by default
  (`/kfarm de repost <seconds>`, `/kfarm de gph <gold>`), shared over the listing. That comes off the
  item's AH value and off each disenchant material's price, so the verdict weighs how fast each
  option turns into gold. `/kfarm de check` prints the sell chance and both costs.
- The item's own AH price only counts for items that can be listed: bind-on-pickup and quest items
  never have one. The vendor price is the game's (the "Sell Price" line above).
- Items with no data (not disenchantable, not cached by the client yet, or no material priced) get
  no row. The row doesn't check your Enchanting skill: make sure it's high enough for the item level.

**Where the AH prices come from**, for every material and for the item itself, one by one:
1. **Auctionator's latest scan** (the default), if Auctionator is loaded, has a price for the item
   and last saw it at most `maxage` days ago (default 7). Auctionator's price is the min buyout
   before the AH's 5% cut, so it's taken **x 0.95**.
2. Otherwise **`Prices.lua`**: the median lowest Horde AH price over 7 days, already after the 5%
   cut (the same file as the "Horde AH" price source).
3. Otherwise no price.

**Caveat: Auctionator records whatever auction house you scan.** A scan at a neutral AH (Booty Bay,
Gadgetzan, Everlook) feeds neutral prices into the row. You trade on the Horde AH only, so scan in
Orgrimmar, Undercity or Thunder Bluff.

**Settings** (kept per character in the SavedVariables; each prints its value when given no argument):
- `/kfarm de source auctionator|file`: Auctionator first (default), or `Prices.lua` only.
- `/kfarm de maxage <days>`: the oldest Auctionator scan to use (default 7; Auctionator itself
  gives no age past 21 days, so 21 is the most).
- `/kfarm de tag on|off`: add a grey `[Atr]`, `[file]` or `[mix]` (some prices from each) to the
  row's left text (default off). When every price is from Auctionator, the oldest age shows too
  when it's 1 day or more: `[Atr 2d]`.

**Commands:**
- **`/kfarm de`** lists the items in your bags where disenchanting beats both vendor and AH, and
  how much more it pays.
- **`/kfarm de check`** (hover an item while you type it, or `/kfarm de check [item link]`) says
  why an item gets a row or not: the installed version, the age of `Prices.lua`, which hook paths
  are active, the price source settings and whether Auctionator was detected, the item's quality,
  item level, class, bind type and sell price, then the DE value, vendor price, AH price and the
  best option in words, and every material and the item's AH price with its value, source and age.
  Without a row it gives the exact reason (not cached yet, wrong class or quality, no DE tier, no
  priced material). An error inside the tooltip code is printed once per session in chat; `check`
  repeats the last one.

**Placement:** the row sits right under "Sell Price". If the tooltip has no money line yet when the
item is set, the row waits for it and is added the moment the client adds "Sell Price" (or on the
next frame if it never comes). Both tooltip hook paths are used (the newer `TooltipDataProcessor`
and the classic `OnTooltipSetItem`), and the row is added at most once however often the tooltip
refreshes.

Limits: the tooltip can't tell a soulbound BoE item (equipped once) from an unbound one, so it
may count an AH price for it; `/kfarm de` does check the bag slot's bound flag. Items that are never
listed have no AH price, which is how most bound items drop out. Forever-only items are assumed to
follow the Classic tables.

### Avoid duplicate prices
Auctionator adds its own "Vendor" line, which repeats the game's "Sell Price". Turn it off:
type `/atr config vendor_tooltips false`, or press Esc → **Options** → **AddOns** →
**Auctionator** → **Tooltips** and untick **"Show vendor sell prices in item tooltips"**.
(`/atr config` on its own only prints every Auctionator setting.) Keep its "Auction" line: it
shows the item's AH price from your scans, which the KiwiFarm row no longer repeats.

## Install
1. Download **`dist/KiwiFarm.zip`** from the repo (on GitHub: open the file, then "Download raw file").
2. Close WoW, or be at the character screen.
3. Unzip it into `Interface/AddOns/` in your Forever client folder. It holds one folder,
   `KiwiFarm/`, with everything the addon needs (libraries and translations included), so it
   works as a fresh install. If KiwiFarm is already installed, let it overwrite the files.
4. **Turn off automatic updates for KiwiFarm** in the CurseForge or Wago app, or an update will
   overwrite the changes. The version on the AddOns screen should read `2.26-ah8`.

**Updating:** download the zip again and unzip it over the folder. Your data lives in
`WTF/.../SavedVariables/KiwiFarm.lua`, not in the addon folder, so it is kept.

**Building the zip** (after changing the addon, or to refresh the AH prices):
`python3 scripts/build_addon.py --prices`, then commit `dist/KiwiFarm.zip` and
`addon/KiwiFarm/Prices.lua`.

## How to record a test
1. At the instance entrance: `/kfarm start`. Don't use the "farm zones" auto-start: it pauses
   the clock whenever you leave the instance, and that leaves the reset time out of g/hr.
2. Do the runs and the resets as normal. The 5-per-hour cap is part of the real rate.
3. **Finish before you sell anything** (repairing is fine): `/kfarm finish`. Selling greys first
   puts the sales into the bag change. Repairs up to 15 minutes after finishing still count.
4. Optionally `/kfarm note ...` for anything unusual (`/kfarm note Zarmok skipped`).
5. Get the data out, either way:
   - `/kfarm export`, Ctrl+C, and paste it into a chat (or save it as a text file); or
   - `/reload` or log out, and use `WTF/Account/<ACCOUNT>/SavedVariables/KiwiFarm.lua`.

```sh
python3 scripts/kiwifarm_report.py KiwiFarm.lua             # or export.txt
python3 scripts/kiwifarm_report.py KiwiFarm.lua --append    # also add the row to docs/farm-log.md
python3 scripts/kiwifarm_report.py KiwiFarm.lua --zones     # g/hr and run-to-run spread per zone
python3 scripts/kiwifarm_report.py KiwiFarm.lua --csv runs.csv
```

The report gives the item table, net g/hr (coin + loot - repairs - consumables), boss loot vs
trash, loot by source, consumables used, items in your bags that the log missed, each run, and a
row for `docs/farm-log.md`. `--zones` estimates how many runs a farm needs before its g/hr is
within 10% (at 95% confidence).

## How to record a shuffle (2.26-ah15)
A shuffle (craft, then disenchant) spends materials, so the farm total (coin + loot) would
count the disenchant results and ignore what they cost. A shuffle session is valued by the
change in gold plus bags instead: items that came in at what they sell for, items that went out
at what they cost to replace.
1. Put the materials in your bags (or buy them during the session), then `/kfarm shuffle`. It
   starts a session, or marks the open one, as a shuffle.
2. Craft and disenchant as normal. Every "You create: ..." is recorded as a craft (not as
   loot), and every disenchant with the item it was cast on (name, quality, item level, armor or
   weapon) and what it gave. Take your AH mail during the session so bought materials count.
3. **`/kfarm finish` before you post the results:** items on the AH have left your bags and
   count as gone.
4. Export and run the report as above: it adds a shuffle section (crafts, each item's
   disenchant results next to the disenchant table, gold + bags line by line) and its net and
   g/h use the gold + bags total.

**Disenchant odds.** Every disenchant is also added to a running total per item, in a session or
not, and it goes into every `/kfarm export`. Over many casts this checks the disenchant table,
most of which is Classic and unconfirmed on Forever:
```sh
python3 scripts/kiwifarm_disenchants.py KiwiFarm.lua    # or export.txt; --items lists every item
```
It groups casts by quality and item-level band and shows each material's share of casts with a
95% interval next to the table's chance, marking rows where the table falls outside it.
How the item is found: the bag item that the Disenchant cast locks, and the loot window that
opens within 10 seconds of the cast. An interrupted cast, another spell or a corpse's loot
window records nothing.

## Limits
- On Forever the client hides unit IDs, so the original per-mob kill list stays empty and kills
  are only counted. If the loot-source table also comes out empty, Forever hides loot sources
  too: boss vs trash then relies on the 60-second window after `ENCOUNTER_END`. If no bosses
  show up at all, that event doesn't fire for that dungeon: add the kills with `/kfarm note`.
- The 60-second boss window counts trash looted right after a boss as boss loot. Loot the boss
  first.
- Coin is read from your own "You loot ..." messages, which is right for solo farming.

## Test (outside the game)
`lua5.1 tests/kiwifarm/run.lua` runs the addon against a mocked WoW API, and
`lua5.1 tests/kiwifarm/standalone.lua` checks that it works without its libraries. It plays out a two-run
session (a corpse run, a reset, a boss kill with its loot, a death, combat, potions used, a
hidden loot message, a repair), an export, a second session that auto-finishes when idle, and
`/kfarm de check` on a soulbound blue.
