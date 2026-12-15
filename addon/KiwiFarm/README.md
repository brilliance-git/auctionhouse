# KiwiFarm, modified for farm testing

A copy of KiwiFarm 2.26 by MiCHaeL (CurseForge project 350500, GPLv3), with a **farm log**
added so that test runs can be priced against the Horde AH with `scripts/kiwifarm_report.py`.
Everything the original addon does still works the same way.

## What was added (version 2.26-ah7)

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


### Disenchant or sell? (new in 2.26-ah5, fixed in 2.26-ah6 and 2.26-ah7)
Green, blue and epic **armor and weapons** get one extra tooltip line (bags, links in chat,
loot, anywhere the game shows an item tooltip):

    DE ~1.80g | Vendor 0.52g | AH 2.10g -> Sell on AH

- **DE** is the expected disenchant value: for each possible result, chance x average quantity
  x the material's Horde AH price. The disenchant tables (dust, essence and shard by quality and
  item level, armor and weapons apart for greens) are one commented table near the top of the
  "Disenchant or sell?" block in `KiwiFarm.lua`, with their sources, so they're easy to fix.
- **Vendor** is the game's sell price. **AH** is the item's own Horde AH price; it only shows
  for items that get listed (BoE). Bind-on-pickup and quest items never show an AH price.
- **The verdict** is whichever of the three pays most. Values within 5% of the best count as a
  tie, and a tie goes to the least effort: Vendor, then AH, then Disenchant.
- **`DE >=`** instead of `DE ~` means a possible material has no price in `Prices.lua`: the value
  counts only the priced ones, so it's a lower bound (and the verdict may undersell DE).
- All AH prices (materials and items) come from `Prices.lua`, the same file as the "Horde AH"
  price source (median lowest price over 7 days, after the 5% cut). Refresh it to keep the
  verdicts right.
- Items with no data (not disenchantable, not cached by the client yet, or no material priced)
  get no line. The line doesn't check your Enchanting skill: make sure it's high enough
  for the item level.
- **`/kfarm de`** lists the items in your bags where disenchanting beats both vendor and AH, and
  how much more it pays.
- **The line sits right under "Sell Price".** If the tooltip has no money line yet when the item
  is set, the DE line waits for it and is added the moment the client adds "Sell Price" (or on
  the next frame if it never comes). Both tooltip hook paths are used (the newer
  `TooltipDataProcessor` and the classic `OnTooltipSetItem`), and the line is added at most once
  however often the tooltip refreshes.
- **`/kfarm de check`** (hover an item while you type it, or `/kfarm de check [item link]`) says
  why an item gets a line or not: the installed version, the age of `Prices.lua`, which hook paths
  are active, the item's quality, item level, class, bind type and sell price, and then the DE
  result or the exact reason there's none (not cached yet, wrong class or quality, no DE tier, no
  priced material). An error inside the tooltip code is printed once per session in chat; `check`
  repeats the last one.

Limits: the tooltip can't tell a soulbound BoE item (equipped once) from an unbound one, so it
may show an AH price for it; `/kfarm de` does check the bag slot's bound flag. Items that are never
listed have no AH price, which is how most bound items drop out. Forever-only items are assumed to
follow the Classic tables.

## Install
1. Download **`dist/KiwiFarm.zip`** from the repo (on GitHub: open the file, then "Download raw file").
2. Close WoW, or be at the character screen.
3. Unzip it into `Interface/AddOns/` in your Forever client folder. It holds one folder,
   `KiwiFarm/`, with everything the addon needs (libraries and translations included), so it
   works as a fresh install. If KiwiFarm is already installed, let it overwrite the files.
4. **Turn off automatic updates for KiwiFarm** in the CurseForge or Wago app, or an update will
   overwrite the changes. The version on the AddOns screen should read `2.26-ah7`.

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
