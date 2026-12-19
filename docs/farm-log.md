# Farm log

Measured runs. One row per run; an hour-long session can be one row with runs = 5.
Gold is gold gained, counting coin and vendored greys. List blues and BoE items under Loot,
and price them with `scripts/item_report.py`.

Easiest: record the session with the modified KiwiFarm addon (`addon/KiwiFarm/README.md`), then run
`scripts/kiwifarm_report.py <SavedVariables or /kfarm export paste> --append`. It adds the row here.

| Date | Level | Instance | Runs | Minutes | Gold gained | Loot kept or sold (blues, recipes, BoEs) | Notes |
|---|---|---|---|---|---|---|---|
| 2026-12-03 | 60 | Krol'dok Stronghold | 1 | 18 | 2g 21s 25c | Chain of Binding (52s 16c vendor), Glyphed Mitts (24s 42c AH) | **Partial run, 1 of 6 bosses.** Net 2g 85s 68c = 9.3 g/hr (KiwiFarm, 44 kills, 11 min in combat). Trash 8.0 g/hr measured, matching the model's estimate; Grox dropped Chain of Binding. 1 death; durability 100% → 87%, not yet repaired, so not in the net. Consumables 12s. Prot warrior, avg ilvl 53.7: died on a 6-mob trash pack after Grox, a 4-pack almost killed them, ranged mobs are the problem, never reached the second boss. Idea: try Fury. |
| 2026-12-19 | 60 | Razorfen Kraul | 2 | 26 | 5g 6s 9c | Vendor: 10 BoP boss blues (4g 55s 94c). AH after the cut: Blueprint: Arcane Salvager (9g 92s 75c), Sword of Decay (4g 1s 75c), Pattern: Filigreed Shadow Circlet (43s 22c) | **31.1 g/hr with everything vendored** (13g 37s 8c: coin 2g 47s 68c, loot 10g 89s 40c). **33.8 g/hr planning number:** best of vendor and AH, without the two lucky drops (blueprint left out, sword at vendor). 65.2 g/hr if everything sells. AH prices: `Prices.lua`, 7-day median to 2026-12-16; nothing sold yet. Runs 14:14 (57 kills, 4 named bosses) and 11:21 (38 kills, 5 named bosses plus Blind Hunter); no Roogug in either, no Aggem in the first. No deaths, 15 min in combat, durability 99.9% → 96.2%, not yet repaired, so not in the net. Prot warrior, avg ilvl 61.9. Two runs is a small sample. |
