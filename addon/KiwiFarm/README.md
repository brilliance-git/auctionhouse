# KiwiFarm, modified for farm testing

A copy of KiwiFarm 2.26 by MiCHaeL (CurseForge project 350500, GPLv3), with a **farm log**
added so that test runs can be priced against the Horde AH with `scripts/kiwifarm_report.py`.
Everything the original addon does still works the same way.

## What was added (version 2.26-ah1)
- **Farm log** (`history` in the SavedVariables): one record per session, kept for the last
  300 sessions. Each record holds:
  - start, end and session time (pauses excluded), zone, and notes;
  - coin looted, quest gold, kills, and the bag gold at the start and end;
  - every item looted, **by item ID**, with name, quality, quantity and the game's vendor price;
  - **repairs** paid at a merchant (see below);
  - **boss kills** from `ENCOUNTER_END`, by name;
  - a count of loot and coin messages the client hid (`skippedLoot`, `skippedMoney`). If
    this is above 0, some loot wasn't counted;
  - **one entry per instance run**: minutes inside, coin, items, kills and bosses. Leaving
    and coming back without a reset (a corpse run, a /reload) stays in the same run.
    An instance reset, logging out or entering another instance starts a new one.
- Repairs are counted while a session is open, or up to 15 minutes after it is finished
  (so you can finish, then repair).
- `/kfarm log [n]` prints the last n sessions in chat, and `/kfarm note <text>` adds a note to the
  open session (or the last one if none is open), e.g. `/kfarm note 1 death, Zarmok skipped`.
- Two small fixes: the daily-reset list was capped on the wrong list, and `/kfarm resetpos`
  didn't reset the vertical position.

## Install
1. Install KiwiFarm from CurseForge or Wago as usual. This copy doesn't include its `Libs`
   and `Localization` folders.
2. Copy `KiwiFarm.lua` and `KiwiFarm.toc` from this folder over the ones in
   `Interface/AddOns/KiwiFarm/` in your Forever client folder.
3. **Turn off automatic updates for KiwiFarm** in the CurseForge or Wago app, or an update
   will overwrite the changes. The version on the AddOns screen should read `2.26-ah1`.

## How to record a test
1. At the instance entrance: `/kfarm start`. Don't use the "farm zones" auto-start: it pauses
   the clock whenever you leave the instance, and that leaves the reset time out of g/hr.
2. Do the runs and the resets as normal. The 5-per-hour cap is part of the real rate.
3. Repair, then `/kfarm finish` (or finish first and repair within 15 minutes).
4. Optionally `/kfarm note ...` for deaths, skipped bosses or anything unusual.
5. `/reload` or log out so WoW writes the file, then price it:

```sh
python3 scripts/kiwifarm_report.py "<WoW>/WTF/Account/<ACCOUNT>/SavedVariables/KiwiFarm.lua"
```

`--last 3` reports the last three sessions and `--list` lists them all. The report gives the
item table, g/hr at AH value and if everything were vendored, each run, the bosses and a
row ready to paste into `docs/farm-log.md`.

## Limits
- On Forever the client hides unit IDs, so the original per-mob kill list stays empty. Kills
  are only counted. Boss names come from `ENCOUNTER_END`. If no bosses show up after a
  run, the event doesn't fire for that dungeon: add the boss kills with `/kfarm note`.
- The file only changes on logout or /reload. Paste it, or upload it to a chat, after that.
- Coin is read from your own "You loot ..." messages, which is right for solo farming.

## Test (outside the game)
`lua5.1 tests/kiwifarm/run.lua` runs the addon against a mocked WoW API and plays out a
two-run session: a corpse run, a reset, a repair, a boss kill and a hidden loot message.
