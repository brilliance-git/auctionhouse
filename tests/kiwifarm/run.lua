-- Smoke test for the farm log in addon/KiwiFarm, outside the game (mocked WoW API).
--   lua5.1 tests/kiwifarm/run.lua            (from the repo root)
-- Writes tests/kiwifarm/KiwiFarm.lua (git-ignored), a SavedVariables file that
-- scripts/kiwifarm_report.py can read.
local dir = (arg[0]:match("^(.*)[/\\]") or ".") .. "/"
dofile(dir .. "mock.lua")
local chunk = assert(loadfile(arg[1] or (dir .. "../../addon/KiwiFarm/KiwiFarm.lua")))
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
ev("CHAT_MSG_LOOT", "You receive loot: "..link(14047)..".")
ev("CHAT_MSG_LOOT", "You receive loot: "..link(2589).."x4.")
ev("ENCOUNTER_END", 1, "Warlord Krol", 1, 5, 1)
advance(600)
INST.inside=false; ev("ZONE_CHANGED_NEW_AREA")
ev("CHAT_MSG_SYSTEM", "Krol'dok Stronghold has been reset.")
advance(60)
-- run 2
INST.inside=true; ev("ZONE_CHANGED_NEW_AREA")
ev("CHAT_MSG_LOOT", "You receive loot: "..link(999).."x2.")
advance(300)
-- corpse run, no reset: same run
INST.inside=false; ev("ZONE_CHANGED_NEW_AREA"); advance(120)
INST.inside=true; ev("ZONE_CHANGED_NEW_AREA"); advance(200)
ev("CHAT_MSG_MONEY", "You loot 55 Silver")
INST.inside=false; ev("ZONE_CHANGED_NEW_AREA")
-- repair at a vendor
REPAIR = 23456; ev("MERCHANT_SHOW"); REPAIR = 0; MONEY = MONEY - 23456; ev("UPDATE_INVENTORY_DURABILITY"); ev("PLAYER_MONEY"); ev("MERCHANT_CLOSED")
SlashCmdList.KIWIFARM("note No Deaths, 2 runs")
SlashCmdList.KIWIFARM("finish")
SlashCmdList.KIWIFARM("log")
local h = cfg.history[1]
assert(#cfg.history==1 and cfg.curLog==nil)
assert(h.cash==12005+5500, h.cash)
assert(h.items[14047].qty==1 and h.items[2589].qty==4 and h.items[999].qty==2)
assert(h.vendor==1000+4*13+2*250)
assert(h.repairs==23456, h.repairs)
assert(#h.runs==2, #h.runs)
assert(h.runs[1].inside==600 and h.runs[1].cash==12005 and h.runs[1].bosses["Warlord Krol"]==1)
assert(h.runs[2].inside==500 and h.runs[2].cash==5500 and h.runs[2].items[999].qty==2, h.runs[2].inside)
assert(h.duration==1280, h.duration)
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
local f = io.open(dir .. "KiwiFarm.lua","w"); f:write("\nKiwiFarmDB = "..ser(KiwiFarmDB,"").."\n"); f:close()
