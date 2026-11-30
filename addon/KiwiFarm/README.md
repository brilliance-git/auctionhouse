# KiwiFarm, modified for farm testing

A copy of KiwiFarm 2.26 by MiCHaeL (CurseForge project 350500, GPLv3), with a **farm log**
added so that test runs can be priced against the Horde AH with `scripts/kiwifarm_report.py`.
Everything the original addon does still works the same way.

## What was added (version 2.26-ah2)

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
- `/kfarm log [n]` prints the last sessions in chat; `/kfarm note <text>` adds a note to the
  session in progress, or to the last one.
- Two small fixes: the daily-reset list was capped on the wrong list, and `/kfarm resetpos`
  didn't reset the vertical position.

## Install
1. Install KiwiFarm from CurseForge or Wago as usual. This copy doesn't include its `Libs`
   and `Localization` folders.
2. Copy `KiwiFarm.lua`, `KiwiFarm.toc` and `Prices.lua` from this folder over the ones in
   `Interface/AddOns/KiwiFarm/` in your Forever client folder.
3. **Turn off automatic updates for KiwiFarm** in the CurseForge or Wago app, or an update
   will overwrite the changes. The version on the AddOns screen should read `2.26-ah2`.
4. To refresh the AH prices: `python3 scripts/kiwifarm_prices.py`, then copy `Prices.lua` again
   and /reload.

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
`lua5.1 tests/kiwifarm/run.lua` runs the addon against a mocked WoW API. It plays out a two-run
session (a corpse run, a reset, a boss kill with its loot, a death, combat, potions used, a
hidden loot message, a repair), an export, and a second session that auto-finishes when idle.
