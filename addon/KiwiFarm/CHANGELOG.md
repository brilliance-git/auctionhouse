# Kiwi Farm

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
