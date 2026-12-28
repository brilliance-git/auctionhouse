-- Smoke test for the farm log in addon/KiwiFarm, outside the game (mocked WoW API).
--   lua5.1 tests/kiwifarm/run.lua            (from the repo root)
-- Writes tests/kiwifarm/KiwiFarm.lua (git-ignored), a SavedVariables file that
-- scripts/kiwifarm_report.py can read.
local dir = (arg[0]:match("^(.*)[/\\]") or ".") .. "/"
dofile(dir .. "mock.lua")
local chunk = assert(loadfile(arg[1] or (dir .. "../../addon/KiwiFarm/KiwiFarm.lua")))
dofile(dir .. "../../addon/KiwiFarm/Prices.lua") -- loaded first, as in the .toc
chunk("KiwiFarm")
local addon = KiwiFarm
local function ev(e, ...) addon.scripts.OnEvent(addon, e, ...) end
ev("ADDON_LOADED", "KiwiFarm")
local db = KiwiFarmDB
local cfg = db["Realm"]
ev("PLAYER_ENTERING_WORLD")
local link = function(id) return "|cff0070dd|Hitem:"..id..":0:0:0|h[x]|h|r" end
SlashCmdList.KIWIFARM("start")
-- run 1
ev("UNIT_DIED", "SECRETGUID"); ev("UNIT_DIED", "SECRETGUID"); ev("CHAT_MSG_LOOT", "SECRET")
ev("CHAT_MSG_MONEY", "You loot 1 Gold 20 Silver 5 Copper")
ev("PLAYER_REGEN_DISABLED"); advance(90); ev("PLAYER_REGEN_ENABLED")
ev("ENCOUNTER_END", 1, "Warlord Krol", 1, 5, 1)
-- loot the boss: the corpse GUID is readable, the boss is targeted
local bossGUID = "Creature-0-4372-0-2-9001-0000ABCD"
TARGET = bossGUID
LOOT = { {guid=bossGUID, link=link(14047)}, {guid=bossGUID} }
ev("LOOT_OPENED"); ev("LOOT_OPENED") -- opened twice: the corpse counts once
ev("CHAT_MSG_LOOT", "You receive loot: "..link(14047)..".")
ev("CHAT_MSG_MONEY", "You loot 2 Silver")
BAGS[14047] = 1
advance(120) -- boss window over: trash loot
ev("CHAT_MSG_LOOT", "You receive loot: "..link(2589).."x4.")
BAGS[2589] = 4
ev("PLAYER_DEAD")
advance(480)
INST.inside=false; ev("ZONE_CHANGED_NEW_AREA")
ev("CHAT_MSG_SYSTEM", "Krol'dok Stronghold has been reset.")
advance(60)
-- run 2
INST.inside=true; ev("ZONE_CHANGED_NEW_AREA")
ev("CHAT_MSG_LOOT", "You receive loot: "..link(999).."x2.")
BAGS[999] = 2
BAGS[118] = 3       -- 2 potions drunk
BAGS[4306] = 3      -- looted, but the chat message was hidden
advance(300)
-- corpse run, no reset: same run
INST.inside=false; ev("ZONE_CHANGED_NEW_AREA"); advance(120)
INST.inside=true; ev("ZONE_CHANGED_NEW_AREA"); advance(200)
ev("CHAT_MSG_MONEY", "You loot 55 Silver")
INST.inside=false; ev("ZONE_CHANGED_NEW_AREA")
-- repair at a vendor
DUR = 80
REPAIR = 23456; ev("MERCHANT_SHOW"); REPAIR = 0; MONEY = MONEY - 23456; ev("UPDATE_INVENTORY_DURABILITY"); ev("PLAYER_MONEY"); ev("MERCHANT_CLOSED")
SlashCmdList.KIWIFARM("note No Deaths, 2 runs")
SlashCmdList.KIWIFARM("finish")
SlashCmdList.KIWIFARM("log")
local h = cfg.history[1]
assert(#cfg.history==1 and cfg.curLog==nil)
assert(h.cash==12005+200+5500, h.cash)
assert(h.items[14047].qty==1 and h.items[2589].qty==4 and h.items[999].qty==2)
assert(h.vendor==1000+4*13+2*250)
assert(h.repairs==23456, h.repairs)
assert(#h.runs==2, #h.runs)
assert(h.runs[1].inside==690 and h.runs[1].cash==12205 and h.runs[1].bosses["Warlord Krol"]==1)
assert(h.runs[2].inside==500 and h.runs[2].cash==5500 and h.runs[2].items[999].qty==2, h.runs[2].inside)
assert(h.duration==1370, h.duration)
assert(h.notes=="No Deaths, 2 runs", h.notes)
assert(h.moneyEnd - h.moneyStart == -23456)
print("ALL OK")
assert(h.kills==2 and h.runs[1].kills==2 and h.skippedLoot==1)
print("ALL OK 2")
-- write SavedVariables like WoW does
local function ser(v, ind)
  if type(v)=="table" then
    local out = {"{\n"}
    local n = #v
    for i=1,n do out[#out+1] = ind.."\t"..ser(v[i], ind.."\t")..", -- ["..i.."]\n" end
    for k,x in pairs(v) do
      if not (type(k)=="number" and k>=1 and k<=n and k%1==0) then
        local ks = type(k)=="string" and string.format("[%q]", k) or "["..tostring(k).."]"
        out[#out+1] = ind.."\t"..ks.." = "..ser(x, ind.."\t")..",\n"
      end
    end
    out[#out+1] = ind.."}"
    return table.concat(out)
  elseif type(v)=="string" then return string.format("%q", v)
  else return tostring(v) end
end
-- v2 checks
assert(h.v==3 and h.class=="WARRIOR" and h.levelStart==60 and h.levelEnd==60)
assert(h.deaths==1 and h.runs[1].deaths==1, h.deaths)
assert(h.combat==90 and h.runs[1].combat==90, h.combat)
local bl = h.bossLoot["Warlord Krol"]
assert(bl and bl.cash==200 and bl.items[14047]==1 and not bl.items[2589], "boss loot")
local src = h.sources["c9001"]
assert(src and src.name=="Warlord Krol" and src.corpses==1 and src.items[14047]==1 and src.cash==200, "sources")
assert(h.bagDiff[118].d==-2 and h.bagDiff[4306].d==3 and h.bagDiff[14047].d==1, "bag diff")
assert(h.bagsStart==nil and h.merchant==true)
assert(h.durStart==100 and h.durEnd==80 and h.ilvl==50, tostring(h.durEnd))
-- export
SlashCmdList.KIWIFARM("export")
assert(EDITBOX.text:sub(1,6)=="KFX1 {", EDITBOX.text:sub(1,20))
local ef = io.open(dir .. "export.txt","w"); ef:write((EDITBOX.text:gsub("||","|"))); ef:close()
-- idle auto-finish: a second session that goes idle
SlashCmdList.KIWIFARM("start")
INST.inside=true; ev("ZONE_CHANGED_NEW_AREA")
ev("CHAT_MSG_MONEY", "You loot 3 Silver")
advance(300)
ev("CHAT_MSG_MONEY", "You loot 4 Silver")   -- last activity
advance(19*60); for _,fn in ipairs(TICKERS) do fn() end
assert(cfg.curLog~=nil, "not idle long enough yet")
advance(2*60); for _,fn in ipairs(TICKERS) do fn() end
assert(cfg.curLog==nil and #cfg.history==2, "auto-finished")
local h2 = cfg.history[2]
assert(h2.duration==300, h2.duration)
assert(h2.stop - h2.start==300, h2.stop - h2.start)
assert(h2.runs[1].inside==300, h2.runs[1].inside)
SlashCmdList.KIWIFARM("idle 0"); assert(cfg.idleFinish==0)
-- paused session (the 2026-12-03 case): start, 3 min of farming, /kfarm stop, then fighting,
-- quest turn-ins and selling while paused, and /kfarm finish much later. Nothing after the pause counts.
INST.inside=true; ev("ZONE_CHANGED_NEW_AREA")
BAGS = { [118]=5, [12840]=28 }
SlashCmdList.KIWIFARM("start")
local t0 = time()
ev("PLAYER_REGEN_DISABLED"); advance(60); ev("PLAYER_REGEN_ENABLED")
ev("UNIT_DIED", "SECRETGUID")
ev("CHAT_MSG_LOOT", "You receive loot: "..link(2589).."x2."); BAGS[2589] = 2
advance(120)
SlashCmdList.KIWIFARM("stop")
local tPause = time()
advance(600); ev("PLAYER_REGEN_DISABLED"); advance(100); ev("PLAYER_REGEN_ENABLED") -- fighting while paused
ev("UNIT_DIED", "SECRETGUID")
advance(2000); INST.inside=false; ev("ZONE_CHANGED_NEW_AREA")
BAGS[12840] = nil; BAGS[2589] = nil                                       -- turned in and sold while paused
ev("MERCHANT_SHOW"); ev("MERCHANT_CLOSED")
advance(3000)
SlashCmdList.KIWIFARM("finish")
local p = cfg.history[#cfg.history]
assert(p.duration==180, p.duration)
assert(p.stop==tPause and p.stop-p.start==180, p.stop-p.start)
assert(p.runs[1].inside==180, p.runs[1].inside)
assert(p.combat==60 and p.kills==1, p.combat)
assert(p.bagDiff[2589].d==2 and p.bagDiff[12840]==nil, "bag change only while running")
assert(not p.merchant)
assert(#p.pauses==1 and p.pauses[1].stop==tPause)
-- pause and resume: both active parts count, the gap does not
INST.inside=true; ev("ZONE_CHANGED_NEW_AREA")
BAGS = { [118]=5 }
SlashCmdList.KIWIFARM("start")
advance(300); BAGS[118] = 4
SlashCmdList.KIWIFARM("stop"); advance(900); BAGS[118] = 1        -- potions used while paused: not counted
SlashCmdList.KIWIFARM("start"); advance(200); BAGS[118] = 0
ev("CHAT_MSG_MONEY", "You loot 1 Silver")
SlashCmdList.KIWIFARM("finish")
local r = cfg.history[#cfg.history]
assert(r.duration==500, r.duration)
assert(r.runs[1].inside==500 and #r.runs==1, r.runs[1].inside)
assert(r.bagDiff[118].d==-2, r.bagDiff[118] and r.bagDiff[118].d)
assert(#r.pauses==2 and r.pauses[1].start)
print("ALL OK pauses")
assert(cfg.priceByQuality[2]["AH:Repo"] and cfg.priceByQuality[0]["AH:Repo"]==nil, "AH prices on by default for white+")
SlashCmdList.KIWIFARM("prices")
-- disenchant or sell? (2.26-ah6): /kfarm de check explains the result for a linked item
do
  -- a Forever-only soulbound blue: plate legs, ilvl 63, sells for 4g 3s 7c. Added to the mock's
  -- item table: the addon holds its own local GetItemInfo, so a replaced global isn't seen.
  MOCK_ITEMS[900001] = {"Legplates", 3, 40307, 63, 4, 4, 1, "INVTYPE_LEGS"}
  local out, write = {}, io.write
  io.write = function(...) out[#out+1] = table.concat({...}); return write(...) end
  SlashCmdList.KIWIFARM("de check |cff0070dd|Hitem:900001::::::::58:::::|h[Legplates]|h|r")
  SlashCmdList.KIWIFARM("de check item:14047")
  SlashCmdList.KIWIFARM("de check")
  SlashCmdList.KIWIFARM("de")
  io.write = write
  MOCK_ITEMS[900001] = nil
  local all = table.concat(out, "\n")
  assert(all:find("DE tooltip hooks: ", 1, true), "hooks listed")
  assert(all:find("bindType 1, sellPrice 40307", 1, true), "item fields printed")
  assert(all:find("vendor 40307, AH none (copper)", 1, true), "DE result for the blue, no AH price (soulbound)")
  assert(all:find("Disenchant (Large Brilliant Shard)", 1, true), "the row names the likely result")
  assert(all:find("item AH price: none (bound)", 1, true), "bound: no item AH price")
  assert(all:find("no DE line: wrong class", 1, true) or all:find("no DE line: wrong quality", 1, true), "reason for Runecloth")
  assert(all:find("no item: hover an item", 1, true), "no tooltip in the mock")
  print("ALL OK disenchant")
end
-- AH prices from Auctionator (2.26-ah8): a fake Auctionator.API.v1; /kfarm de check shows the values
do
  -- a BoE blue at item level 50: disenchants to one Large Radiant Shard, so DE = the shard's price
  MOCK_ITEMS[900003] = {"Test Bracers", 3, 100, 50, 4, 4, 2, "INVTYPE_WRIST"}
  local LRAD, ITEM = 11178, 900003
  local keepShard, keepItem = KiwiFarmPrices[LRAD], KiwiFarmPrices[ITEM]
  KiwiFarmPrices[LRAD], KiwiFarmPrices[ITEM] = 12000, 30000 -- Prices.lua (already net of the 5% cut)
  KiwiFarmPosts, KiwiFarmLot = nil, nil -- (ah13) no sell-speed costs here; the deposit cases below set their own
  local ATR = { price = {}, age = {} }
  local api = {
    GetAuctionPriceByItemID = function(caller, id)
      assert(type(caller)=="string" and caller~="", "callerID must be a string")
      if ATR.fail then error("Contact the maintainer of KiwiFarm ...") end
      return ATR.price[id]
    end,
    GetAuctionAgeByItemID = function(caller, id) return ATR.age[id] end,
  }
  local function check(cmd)
    local out, write = {}, io.write
    io.write = function(...) out[#out+1] = table.concat({...}); return write(...) end
    SlashCmdList.KIWIFARM(cmd or "de check item:900003")
    io.write = write
    return table.concat(out, "\n")
  end
  local FILE = "DE ~12000, vendor 100, AH 30000 (copper)"
  -- no Auctionator: Prices.lua
  Auctionator = nil
  local s = check()
  assert(s:find("Auctionator not detected", 1, true), "no Atr detected")
  assert(s:find(FILE, 1, true), "no Atr: Prices.lua prices")
  assert(s:find("12000 (file)", 1, true), "no Atr: material source file")
  -- Auctionator loaded, its database not yet: Prices.lua
  Auctionator = { API = { v1 = api } }
  assert(check():find(FILE, 1, true), "Atr without prices: Prices.lua")
  -- fresh Auctionator prices win, x 0.95 (Auctionator's are before the 5% cut)
  ATR.price[LRAD], ATR.age[LRAD] = 20000, 2
  ATR.price[ITEM], ATR.age[ITEM] = 40000, 0
  s = check()
  assert(s:find("Auctionator detected", 1, true), "Atr detected")
  assert(s:find("DE ~19000, vendor 100, AH 38000 (copper)", 1, true), "fresh Atr x 0.95")
  assert(s:find("19000 (Atr, 2 days old)", 1, true), "material source Atr with its age")
  assert(not s:find("[Atr", 1, true), "no source tag on the row by default")
  check("de tag on")
  assert(check():find("[Atr 2d]", 1, true), "tag on: [Atr 2d], the oldest age")
  -- mix: the shard from Auctionator, the item from Prices.lua
  ATR.price[ITEM] = nil
  s = check()
  assert(s:find("DE ~19000, vendor 100, AH 30000 (copper)", 1, true), "mix values")
  assert(s:find("[mix]", 1, true), "tag [mix]")
  -- stale: older than maxage (7 days) falls back to Prices.lua
  ATR.price[ITEM] = 40000
  ATR.age[LRAD], ATR.age[ITEM] = 10, 10
  s = check()
  assert(s:find(FILE, 1, true), "stale Atr: Prices.lua")
  assert(s:find("[file]", 1, true), "tag [file]")
  -- a longer maxage takes them again; Auctionator's nil age (over 21 days) never does
  check("de maxage 14")
  assert(check():find("DE ~19000, vendor 100, AH 38000 (copper)", 1, true), "maxage 14: Atr again")
  ATR.age[LRAD], ATR.age[ITEM] = nil, nil
  assert(check():find(FILE, 1, true), "no Atr age: Prices.lua")
  check("de maxage 7")
  -- source=file ignores fresh Auctionator prices
  ATR.age[LRAD], ATR.age[ITEM] = 1, 1
  check("de source file")
  assert(check():find(FILE, 1, true), "source file: Prices.lua")
  check("de source auctionator")
  assert(check():find("DE ~19000, vendor 100, AH 38000 (copper)", 1, true), "source auctionator: Atr again")
  -- an error inside Auctionator's API is caught: Prices.lua
  ATR.fail = true
  assert(check():find(FILE, 1, true), "Atr error: Prices.lua")
  ATR.fail = nil
  -- by-link functions present (Auctionator stores gear per item level): the item's own price
  -- comes from them; the materials always use the by-ID functions
  local linkCalls, idCalls = {}, {}
  local byID, ageByID = api.GetAuctionPriceByItemID, api.GetAuctionAgeByItemID
  api.GetAuctionPriceByItemID = function(c, id) idCalls[#idCalls+1] = id; return byID(c, id) end
  api.GetAuctionAgeByItemID = function(c, id) return ageByID(c, id) end
  api.GetAuctionPriceByItemLink = function(caller, link)
    assert(type(caller)=="string" and caller~="", "callerID must be a string")
    assert(type(link)=="string", "link must be a string")
    linkCalls[#linkCalls+1] = link
    return 50000
  end
  api.GetAuctionAgeByItemLink = function(caller, link) return 1 end
  s = check()
  assert(s:find("DE ~19000, vendor 100, AH 47500 (copper)", 1, true), "item AH price by link x 0.95")
  assert(#linkCalls>=1, "by-link used for the item")
  for _, l in ipairs(linkCalls) do assert(l:find("item:900003", 1, true), "by-link only for the item, got "..l) end
  local sawShard, sawItem = false, false
  for _, id in ipairs(idCalls) do sawShard = sawShard or id==LRAD; sawItem = sawItem or id==ITEM end
  assert(sawShard, "material by ID")
  assert(not sawItem, "item not by ID when by-link exists")
  -- only one of the pair present: back to the by-ID functions for the item
  api.GetAuctionAgeByItemLink = nil
  linkCalls, idCalls = {}, {}
  assert(check():find("DE ~19000, vendor 100, AH 38000 (copper)", 1, true), "no age-by-link: item by ID")
  assert(#linkCalls==0, "by-link not used without its age function")
  api.GetAuctionPriceByItemLink = nil
  api.GetAuctionPriceByItemID, api.GetAuctionAgeByItemID = byID, ageByID
  assert(check():find("DE ~19000, vendor 100, AH 38000 (copper)", 1, true), "no by-link: item by ID")
  -- (2.26-ah12) lost 2-hour deposits: item 900003 (vendor 100c), 3 postings per sale -> 2 x 5% x 100 = 10c
  local before = check()
  local ahBefore = tonumber(strmatch(before, "AH (%d+) %(copper%)"))
  KiwiFarmPosts = { [900003] = 3.0 }
  check("de repost 0")
  s = check()
  assert(ahBefore and s:find("AH "..(ahBefore - 10).." (copper), after 10 lost deposits and 0 reposting time (sells on 33% of 2-hour postings)", 1, true), "deposit: "..s)
  -- reposting time: 2 reposts x 10 s at 50 g/h = 2778c
  check("de repost 10")
  s = check()
  assert(s:find("AH "..(ahBefore - 10 - 2778).." (copper), after 10 lost deposits and 2778 reposting time", 1, true), "repost time: "..s)
  check("de gph 100")
  assert(check():find("and 5556 reposting time", 1, true), "your time at 100 g/h")
  check("de gph 50")
  -- a slow-selling material is worth less in the disenchant value: Large Radiant Shard (the ilvl 50
  -- blue's result), 2 postings
  -- per sale in stacks of 1 -> 1 repost x 10 s at 50 g/h = 1389c off each shard
  local deBefore = tonumber(strmatch(before, "DE ~(%d+)"))
  KiwiFarmPosts = { [11178] = 2.0 }
  local deAfter = tonumber(strmatch(check(), "DE ~(%d+)"))
  assert(deBefore and deAfter and deAfter < deBefore, "slow material lowers DE: "..tostring(deBefore).." -> "..tostring(deAfter))
  KiwiFarmPosts = nil
  KiwiFarmPosts = { [900003] = 1.0 }
  assert(check():find("AH "..ahBefore.." (copper) ->", 1, true), "one posting per sale: no deposit lost")
  KiwiFarmPosts = nil
  -- (2.26-ah14) the value is the most likely result's; check also prints the average. A green ilvl 60 armor piece:
  -- 75% 1-2 Illusion Dust, 20% 1-2 Greater Eternal Essence, 5% Large Brilliant Shard.
  MOCK_ITEMS[900004] = {"Test Gloves", 2, 100, 60, 4, 4, 2, "INVTYPE_HAND"}
  local ILL, GET, LBRIL = 16204, 16203, 14344
  local keepMats = { [ILL] = KiwiFarmPrices[ILL], [GET] = KiwiFarmPrices[GET], [LBRIL] = KiwiFarmPrices[LBRIL] }
  ATR.price, ATR.age = {}, {}
  KiwiFarmPrices[ILL], KiwiFarmPrices[GET], KiwiFarmPrices[LBRIL] = 1000, 9000, 50000
  -- the dust: 1.5 x 1000; the average .75 x 1.5 x 1000 + .20 x 1.5 x 9000 + .05 x 1 x 50000 = 6325
  s = check("de check item:900004")
  assert(s:find("DE ~1500 (average over every result ~6325), vendor 100", 1, true), "most likely + average: "..s)
  assert(not s:find(">=", 1, true), "every result priced: not a lower bound")
  -- the verdict uses the likely value: an item AH-priced at 3000 beats the dust (1500), though not the average
  local keepG = KiwiFarmPrices[900004]
  KiwiFarmPrices[900004] = 3000
  assert(check("de check item:900004"):find("-> best: Sell on AH", 1, true), "verdict on the likely value")
  KiwiFarmPrices[900004] = keepG
  -- the dust from Auctionator, the rarer results from Prices.lua: the tag is [Atr], not [mix]
  ATR.price[ILL], ATR.age[ILL] = 2000, 0 -- (the tag is on since the [Atr 2d] case above)
  s = check("de check item:900004")
  assert(s:find("DE ~2850 (average over every result ~7338)", 1, true), "dust from Atr: 1.5 x 1900: "..s)
  assert(s:find("[Atr]", 1, true) and not s:find("[mix]", 1, true), "tag from the likely material only: "..s)
  -- a rarer result unpriced: counted as 0, shown as a lower bound
  ATR.price[ILL] = nil
  KiwiFarmPrices[LBRIL] = nil
  s = check("de check item:900004")
  assert(s:find("DE ~1500 (average over every result >=3825)", 1, true), "unpriced shard: average is a lower bound, row isn't: "..s)
  KiwiFarmPrices[LBRIL] = 50000
  -- the most likely result unpriced, rarer ones priced: no row
  KiwiFarmPrices[ILL] = nil
  s = check("de check item:900004")
  assert(s:find("no AH price for the most likely result (Illusion Dust)", 1, true), "unpriced likely result: "..s)
  assert(not s:find("Row: ", 1, true), "no row when the most likely result has no price")
  for id, p in pairs(keepMats) do KiwiFarmPrices[id] = p end
  MOCK_ITEMS[900004] = nil
  -- settings printed when given with no argument
  s = check("de source")
  assert(s:find("source auctionator", 1, true) and s:find("max age 7 days", 1, true) and s:find("source tag on the row on", 1, true), "settings printed")
  check("de tag off")
  Auctionator = nil
  KiwiFarmPrices[LRAD], KiwiFarmPrices[ITEM] = keepShard, keepItem
  MOCK_ITEMS[ITEM] = nil
  print("ALL OK auctionator")
end
-- shuffles (2.26-ah15): crafts and disenchants
do
  local LEGS, SHARD = 900010, 11178
  MOCK_ITEMS[LEGS] = {"Test Leggings", 3, 1500, 50, 4, 4, 1, "INVTYPE_LEGS"}
  MOCK_ITEMS[SHARD] = {"Large Radiant Shard", 2, 1}
  SlashCmdList.KIWIFARM("finish")
  local before = #(cfg.history or {})
  SlashCmdList.KIWIFARM("shuffle")
  assert(cfg.curLog and cfg.curLog.kind=="shuffle", "shuffle session started and marked")
  -- craft: "You create:" is a craft, not loot
  ev("CHAT_MSG_LOOT", "You create: "..link(LEGS)..".")
  BAGS[LEGS] = 1
  assert(cfg.curLog.crafted[LEGS].qty==1, "craft recorded")
  assert(not cfg.curLog.items[LEGS], "the crafted item is not loot")
  ev("CHAT_MSG_LOOT", "You create: "..link(LEGS).."x2.")
  assert(cfg.curLog.crafted[LEGS].qty==3, "craft x2 recorded")
  -- disenchant: cast locks the item, succeeds, the loot window opens from the item
  advance(5)
  LOCKED = LEGS
  ev("UNIT_SPELLCAST_START", "player", "cast-1", 13262)
  advance(3)
  ev("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-1", 13262)
  LOCKED = nil; BAGS[LEGS] = nil
  LOOT = { { guid = "Item-1-0-4000ABC", link = link(SHARD), name = "Large Radiant Shard", qty = 1 } }
  ev("LOOT_OPENED")
  ev("CHAT_MSG_LOOT", "You receive loot: "..link(SHARD)..".")
  BAGS[SHARD] = 1
  local log = cfg.curLog
  assert(#log.de==1 and log.de[1].id==LEGS and log.de[1].mats[SHARD]==1, "disenchant recorded with its result")
  assert(log.deItems[LEGS].ilvl==50 and log.deItems[LEGS].q==3 and log.deItems[LEGS].cls==4, "item level, quality, class kept")
  assert(log.items[SHARD] and log.items[SHARD].qty==1, "the shard is still counted as loot")
  ev("LOOT_OPENED") -- the same window again: counted once
  assert(#log.de==1, "one loot window, one disenchant")
  -- an interrupted cast, then a corpse: not a disenchant
  LOCKED = LEGS; BAGS[LEGS] = 1
  ev("UNIT_SPELLCAST_START", "player", "cast-2", 13262)
  ev("UNIT_SPELLCAST_INTERRUPTED", "player", "cast-2", 13262)
  LOCKED = nil
  LOOT = { { guid = "Creature-0-1-2-3-4-1234-0000", link = link(SHARD), qty = 1 } }
  ev("LOOT_OPENED")
  assert(#log.de==1, "interrupted cast: nothing recorded")
  -- another player's cast and another spell are ignored
  LOCKED = LEGS
  ev("UNIT_SPELLCAST_START", "party1", "c", 13262); ev("UNIT_SPELLCAST_SUCCEEDED", "party1", "c", 13262)
  ev("UNIT_SPELLCAST_START", "player", "c", 2061); ev("UNIT_SPELLCAST_SUCCEEDED", "player", "c", 2061)
  LOOT = { { guid = "Item-1-0-4000ABD", link = link(SHARD), qty = 1 } }
  ev("LOOT_OPENED")
  assert(#log.de==1, "other units and spells: nothing recorded")
  -- a loot window long after the cast is not its loot
  ev("UNIT_SPELLCAST_START", "player", "cast-3", 13262)
  advance(30)
  ev("LOOT_OPENED")
  assert(#log.de==1, "too late: nothing recorded")
  LOCKED = nil
  advance(60)
  SlashCmdList.KIWIFARM("finish")
  local h = cfg.history[#cfg.history]
  assert(#cfg.history==before+1 and h.kind=="shuffle" and #h.de==1 and h.crafted[LEGS].qty==3, "shuffle session saved")
  assert(h.bagDiff[SHARD] and h.bagDiff[SHARD].d==1 and h.bagDiff[LEGS].d==1, "bags: +1 shard, +1 legs")
  -- outside a session: deStats still counts, no session log
  local n0 = cfg.deStats[LEGS].n
  LOCKED = LEGS
  ev("UNIT_SPELLCAST_START", "player", "cast-4", 13262); ev("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-4", 13262)
  LOCKED = nil
  LOOT = { { guid = "Item-1-0-4000ABE", link = link(SHARD), name = "Large Radiant Shard", qty = 2 } }
  ev("LOOT_OPENED")
  local st = cfg.deStats[LEGS]
  assert(st.n==n0+1 and st.mats[SHARD].casts==2 and st.mats[SHARD].qty==3 and st.mats[SHARD].name=="Large Radiant Shard", "deStats outside a session")
  assert(not cfg.curLog, "no session opened by a disenchant")
  -- the export carries deStats
  SlashCmdList.KIWIFARM("export")
  LOOT, BAGS[LEGS], BAGS[SHARD] = {}, nil, nil
  print("ALL OK shuffle")
end
print("ALL OK v2")
local f = io.open(dir .. "KiwiFarm.lua","w"); f:write("\nKiwiFarmDB = "..ser(KiwiFarmDB,"").."\n"); f:close()
