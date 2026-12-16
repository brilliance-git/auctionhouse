# Kiwi Farm

## 2.26-ah11 (2026-12-16, modified copy for the auctionhouse repo)

- Fixes the tooltip stutter on the Auction House. AH tooltips have no Sell Price line, so the disenchant row waited one frame for it on every refresh; the AH refreshes its tooltip many times a second, so the row dropped out and came back and the tooltip jumped. Once a tooltip has shown an item with no Sell Price line, its refreshes add the row at once (forgotten when the tooltip hides).
- The disenchant row is cached for 5 seconds per item (and per `/kfarm de` setting), so refreshes no longer repeat the Auctionator lookups for every material.

## 2.26-ah10 (2026-12-16, modified copy for the auctionhouse repo)

- The disenchant row shows the **weighted average** again: each result x its chance x its average quantity x its AH price. A rare roll counts only at its chance, so the 1.3% Nexus Crystal adds about 0.65g to a 56+ blue (Large Brilliant Shard ~1.71g -> ~2.31g with Nexus at ~47.50g net, 16 Dec Horde AH), not its whole ~50g price. The verdict colour uses the same value.
- A rarer result with no AH price counts as 0 and the value is marked `>=` (a lower bound). If the most likely result has no price there is still no row.
- The source tag counts every priced material again, since every one of their prices is used.

## 2.26-ah9 (2026-12-17, modified copy for the auctionhouse repo)

- The disenchant row now shows what you would most likely get: the most likely result's quantity x its AH price, not the average over every result. A 56+ blue used to show about 2.37g (a Large Brilliant Shard plus 1.3% of a Nexus Crystal) when the shard alone is about 1.75g; it now shows the shard. The colour (DE vs vendor vs AH) uses the same value, so DE no longer wins on a rare high roll. No `>=` any more: if the most likely result has no price, there is no row.
- The source tag (`/kfarm de tag on`) also counts only the most likely result's price (and the item's own AH price), so a rarer material from another source no longer turns `[Atr]` into `[mix]`.

## 2.26-ah8 (2026-12-17, modified copy for the auctionhouse repo)

- The "disenchant or sell?" tooltip line is now one two-column row, like Auctionator's: "Disenchant (most likely result)" on the left, the expected value with coin icons on the right. The left text is green when disenchanting pays most (same rule: ties within 5% go to Vendor, then AH, then DE), grey when vendor or AH pays more. The vendor and AH prices and the verdict word are no longer on the row.  
- AH prices (materials and the item) prefer Auctionator's latest scan, x 0.95 for the AH cut, when it's at most `maxage` days old; otherwise Prices.lua. New settings: `/kfarm de source auctionator|file`, `/kfarm de maxage <days>`, `/kfarm de tag on|off` (a grey [Atr], [file] or [mix] on the row).  
- `/kfarm de check` also shows the price settings, whether Auctionator was detected, and every material and the item AH price with its value, source and age.  
- README: how to turn off Auctionator's duplicate vendor-price line.  

## 2.26-ah7 (2026-12-16, modified copy for the auctionhouse repo)

- Fixed the DE tooltip line jittering on bag tooltips. Bags refresh their tooltip every second or so; on Forever the Sell Price line was already there but not flagged, so the DE line waited a frame on each refresh and the tooltip jumped by one line. The Sell Price line is now also found by its money frame or its text, so the DE line is added in the same call. On a refresh with no Sell Price line yet, the line is added by the SetTooltipMoney hook in that same call, still under Sell Price; only without that hook is it added at once.  

## 2.26-ah6 (2026-12-16, modified copy for the auctionhouse repo)

- The "disenchant or sell?" line didn't show in game. Both tooltip hook paths are now registered (TooltipDataProcessor and OnTooltipSetItem on GameTooltip, ItemRefTooltip and the compare tooltips), and the line is added at most once per tooltip.  
- The line now sits directly under "Sell Price": it waits for the money line (SetTooltipMoney hook, next-frame fallback).  
- `/kfarm de check [link]` explains why an item gets a line or not; tooltip errors are printed once per session.  

## 2.26-ah5 (2026-12-15, modified copy for the auctionhouse repo)

- "Disenchant or sell?" tooltip line on green, blue and epic armor and weapons: expected disenchant value, vendor price and Horde AH price (all from Prices.lua), and the best of the three. Ties within 5% go to Vendor, then AH, then Disenchant.  
- `/kfarm de` lists the bag items where disenchanting beats both vendor and AH.  

## [2.26](https://github.com/michaelnpsp/KiwiFarm/tree/2.26) (2026-09-25)
[Full Changelog](https://github.com/michaelnpsp/KiwiFarm/compare/2.25...2.26) [Previous Releases](https://github.com/michaelnpsp/KiwiFarm/releases)

- More Classic Forever fixes.  
- Compatibility with Classic Forever.  
