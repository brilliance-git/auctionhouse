-- The addon must also load and record a session with no Libs or Localization folders
-- (a fresh install of only this modified copy).
--   lua5.1 tests/kiwifarm/standalone.lua
local dir = (arg[0]:match("^(.*)[/\\]") or ".") .. "/"
dofile(dir .. "mock.lua")
LibStub = nil
dofile(dir .. "../../addon/KiwiFarm/Prices.lua")
assert(loadfile(dir .. "../../addon/KiwiFarm/KiwiFarm.lua"))("KiwiFarm")
local addon = KiwiFarm
local function ev(e, ...) addon.scripts.OnEvent(addon, e, ...) end
ev("ADDON_LOADED", "KiwiFarm")
ev("PLAYER_ENTERING_WORLD")
SlashCmdList.KIWIFARM("start")
ev("CHAT_MSG_MONEY", "You loot 3 Silver")
ev("CHAT_MSG_LOOT", "You receive loot: |cff0070dd|Hitem:2589:0:0:0|h[x]|h|rx2.")
advance(60)
SlashCmdList.KIWIFARM("minimap")
SlashCmdList.KIWIFARM("finish")
local h = KiwiFarmDB["Realm"].history[1]
assert(h.cash==300 and h.items[2589].qty==2)
print("STANDALONE OK")
