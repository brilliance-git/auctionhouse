# Kiwi Farm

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
