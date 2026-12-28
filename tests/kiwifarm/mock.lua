-- Minimal WoW API mock for tests/kiwifarm/run.lua. Only what KiwiFarm touches at load and in the test.
local NOW = 1764400000
date = os.date
function time() return NOW end
function advance(s) NOW = NOW + s end
local function stub() local t; t = setmetatable({}, {__index=function(_,k) return function() return t end end, __call=function() return t end}); return t end
local frames = {}
function CreateFrame(ftype, name)
  local f = setmetatable({scripts={}, ftype=ftype}, {__index=function(t,k) return function() end end})
  if ftype=="EditBox" then f.SetText = function(self,t) self.text=t end; EDITBOX = f end
  f.SetScript = function(self,k,fn) self.scripts[k]=fn end
  f.IsVisible = function() return false end
  f.CreateFontString = function() return stub() end
  f.CreateAnimationGroup = function() local a = stub(); a.IsPlaying = function() return false end; a.CreateAnimation=function() return stub() end; return a end
  if name then _G[name]=f end
  frames[#frames+1]=f
  return f
end
UIParent = stub()
function GetBuildInfo() return "1.60.1", "1", "", 16001 end
function GetAddOnMetadata() return "2.26" end
function GetAddOnInfo() return "KiwiFarm", "KiwiFarm" end
function UnitGUID() return "Player-1" end
function GetRealmName() return "Realm" end
function UnitName() return "Tank" end
function UnitLevel() return 60 end
function GetExpansionLevel() return 0 end
function UnitXP() return 0 end
function UnitXPMax() return 0 end
function GetLocale() return "enUS" end
ITEM_QUALITY_COLORS = {}
for i=0,7 do ITEM_QUALITY_COLORS[i] = {r=1,g=1,b=1,hex="|cffffffff"} end
strmatch, gsub, strfind, strlower, format, strsub = string.match, string.gsub, string.find, string.lower, string.format, string.sub
tinsert, tremove = table.insert, table.remove
function wipe(t) for k in pairs(t) do t[k]=nil end return t end
function strsplit(sep, s, n) local r={} for p in (s..sep):gmatch("(.-)"..sep) do r[#r+1]=p end
  if n and #r>n then local rest = table.concat(r, sep, n); for i=#r,n,-1 do r[i]=nil end; r[n]=rest end return unpack(r) end
function strtrim(s) return (s:gsub("^%s+",""):gsub("%s+$","")) end
bit = {band=function(a,b) return 1 end}
function hooksecurefunc() end
COPPER_PER_GOLD, COPPER_PER_SILVER = 10000, 100
GOLD_AMOUNT, SILVER_AMOUNT, COPPER_AMOUNT = "%d Gold", "%d Silver", "%d Copper"
LOOT_ITEM_SELF = "You receive loot: %s."
LOOT_ITEM_SELF_MULTIPLE = "You receive loot: %sx%d."
LOOT_ITEM_PUSHED_SELF = "You receive item: %s."
LOOT_ITEM_PUSHED_SELF_MULTIPLE = "You receive item: %sx%d."
INSTANCE_RESET_SUCCESS = "%s has been reset."
INSTANCE_RESET_FAILED = "Cannot reset %s.  There are players still inside the instance."
local L = setmetatable({}, {__index=function(_,k) return k end})
local libs = { ["AceLocale-3.0"] = {GetLocale=function() return L end}, ["LibDBIcon-1.0"]=stub(), ["LibDataBroker-1.1"]=stub() }
function LibStub(n) return libs[n] end
function IsLoggedIn() return true end
INST = {name="Krol'dok Stronghold", type="party", inside=true}
function IsInInstance() return INST.inside, INST.inside and "party" or "none" end
function GetInstanceInfo() if INST.inside then return INST.name, INST.type end return "Badlands", "none" end
function GetZoneText() return INST.inside and INST.name or "Badlands" end
MONEY = 100000
function GetMoney() return MONEY end
REPAIR = 0
function GetRepairAllCost() return REPAIR, REPAIR>0 end
local ITEMS = { [14047]={"Runecloth",1,1000}, [2589]={"Linen Cloth",1,13}, [999]={"Broken Tooth",0,250} }
ITEMS[118] = {"Minor Healing Potion",1,15}
-- ITEMS[id] = {name, quality, sellPrice [, ilvl, classID, subclassID, bindType, equipLoc]}.
-- MOCK_ITEMS lets a test add items: the addon keeps its own local GetItemInfo, so replacing
-- the global function after load has no effect.
MOCK_ITEMS = ITEMS
function GetItemInfo(link) local id = tonumber(link) or tonumber(link:match("item:(%d+)")); local i = ITEMS[id]; if not i then return nil end
  return i[1], link, i[2], i[4] or 50, i[4] or 50, "", "", 1, i[8] or "", "", i[3], i[5] or 4, i[6] or 0, i[7] end
function IsInGroup() return false end
function print(...) io.write(table.concat({...}," ").."\n") end
FRAMES = frames
StaticPopupDialogs = {}
SlashCmdList = {}
for i=0,7 do _G["ITEM_QUALITY"..i.."_DESC"]="Q"..i end
function IsInRaid() return false end
function GetNumGroupMembers() return 0 end
function canaccessvalue(v) return not (type(v)=="string" and v:find("SECRET")) end
function issecretvalue(v) return v=="SECRETGUID" end

-- added for the v2 farm log
function UnitClass() return "Warrior", "WARRIOR" end
function GetInventoryItemLink(_, slot) return slot<=2 and "|Hitem:14047:0|h" or nil end
function GetInventoryItemDurability(slot) if slot==1 then return DUR, 100 end end
DUR = 100
BAGS = { [118]=5 }
C_Container = { GetContainerNumSlots=function(bag) return bag==0 and 20 or 0 end,
  GetContainerItemInfo=function(bag, slot)
    local i = 0
    for id, n in pairs(BAGS) do i = i + 1; if i==slot then return {stackCount=n, itemID=id, isLocked=(id==LOCKED) or nil, hyperlink="item:"..id} end end
  end }
LOOT = {}
function GetNumLootItems() return #LOOT end
function GetLootSourceInfo(slot) return LOOT[slot].guid end
function GetLootSlotLink(slot) return LOOT[slot].link end
function GetLootSlotInfo(slot) return nil, LOOT[slot].name, LOOT[slot].qty or 1 end
LOOT_ITEM_CREATED_SELF = "You create: %s."
LOOT_ITEM_CREATED_SELF_MULTIPLE = "You create: %sx%d."
function GetLootSlotType(slot) return LOOT[slot].link and 1 or 2 end
TARGET = nil
function UnitGUID(unit) if unit=="player" then return "Player-1" end if unit=="target" then return TARGET end end
function UnitName(unit) if unit=="target" then return "Warlord Krol" end return "Tank" end
TICKERS = {}
C_Timer = { NewTicker=function(_, fn) TICKERS[#TICKERS+1]=fn end }
UISpecialFrames = {}
