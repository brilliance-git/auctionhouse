-- The "disenchant or sell?" tooltip line (2.26-ah6/ah7): placed right after the Sell Price
-- (money) line, and added only once, whatever order and number of times the hooks fire; with
-- the money line first and no shownMoneyFrames flag (Forever, ah7), added with no timer.
--   lua5.1 tests/kiwifarm/tooltip.lua        (from the repo root)
local dir = (arg[0]:match("^(.*)[/\\]") or ".") .. "/"
dofile(dir .. "mock.lua")

-- hooksecurefunc and SetTooltipMoney that run the addon's post-hooks
local posthooks = {}
function hooksecurefunc(name, fn) posthooks[name] = posthooks[name] or {}; table.insert(posthooks[name], fn) end
local function runhooks(name, ...) for _, fn in ipairs(posthooks[name] or {}) do fn(...) end end
local MONEY_TEXT = "Sell Price: 4g 3s 7c"

-- a GameTooltip with lines, scripts and a money frame
local function NewTooltip(name)
  local tt = { lines = {}, scripts = {}, shown = false }
  function tt:GetName() return name end
  function tt:HasScript(s) return s=="OnTooltipSetItem" or s=="OnTooltipCleared" or s=="OnHide" end
  function tt:HookScript(s, fn) self.scripts[s] = self.scripts[s] or {}; table.insert(self.scripts[s], fn) end
  function tt:Fire(s) for _, fn in ipairs(self.scripts[s] or {}) do fn(self) end end
  function tt:GetItem() return self.itemName, self.link end
  function tt:NumLines() return #self.lines end
  function tt:AddLine(text) table.insert(self.lines, text); _G[name.."TextLeft"..#self.lines] = { GetText=function() return text end } end
  function tt:Show() self.shown = true end
  function tt:IsShown() return self.shown end
  function tt:Clear()
    for i=1,#self.lines do _G[name.."TextLeft"..i] = nil end
    self.lines, self.shownMoneyFrames = {}, nil
    self:Fire("OnTooltipCleared")
  end
  -- what the client does for an item: name line, OnTooltipSetItem, then the Sell Price line
  -- moneyFirst: the order seen on Forever (2.26-ah7): the Sell Price line is already there when
  -- OnTooltipSetItem fires, and the client doesn't set tooltip.shownMoneyFrames
  function tt:SetItemMoneyFirst(itemName, link)
    self:Clear(); self:AddLine(itemName)
    SetTooltipMoney(self, 40307); self.shownMoneyFrames = nil
    self.itemName, self.link = itemName, link
    self:Fire("OnTooltipSetItem")
    self:Show()
  end
  function tt:SetItem(itemName, link, refreshOnly)
    if not refreshOnly then self:Clear(); self:AddLine(itemName) end
    self.itemName, self.link = itemName, link
    self:Fire("OnTooltipSetItem")
    if not refreshOnly then SetTooltipMoney(self, 40307) end
    self:Show()
  end
  _G[name] = tt
  return tt
end
function SetTooltipMoney(tt, money)
  tt:AddLine(MONEY_TEXT); tt.shownMoneyFrames = 1
  runhooks("SetTooltipMoney", tt, money)
end
local GT = NewTooltip("GameTooltip")
-- C_Timer.After only counts its calls: the money-first case must not need the next-frame fallback
TIMER_CALLS = 0
C_Timer.After = function() TIMER_CALLS = TIMER_CALLS + 1 end

dofile(dir .. "../../addon/KiwiFarm/Prices.lua")
assert(loadfile(dir .. "../../addon/KiwiFarm/KiwiFarm.lua"))("KiwiFarm")
local addon = KiwiFarm
local function ev(e, ...) addon.scripts.OnEvent(addon, e, ...) end
ev("ADDON_LOADED", "KiwiFarm")
ev("PLAYER_ENTERING_WORLD")
assert(GT.scripts.OnTooltipSetItem, "OnTooltipSetItem hooked")
assert(posthooks.SetTooltipMoney, "SetTooltipMoney post-hook registered")

-- a soulbound blue (plate legs, ilvl 63, sells for 4g 3s 7c): it gets a DE line
MOCK_ITEMS[900001] = {"Legplates", 3, 40307, 63, 4, 4, 1, "INVTYPE_LEGS"}
local link = "|cff0070dd|Hitem:900001::::::::58:::::|h[Legplates]|h|r"
local function count(tt)
  local n, at = 0, nil
  for i, l in ipairs(tt.lines) do if l:find("|cFF7FFF72DE|r ", 1, true)==1 then n, at = n + 1, i end end
  return n, at
end
local function moneyAt(tt) for i, l in ipairs(tt.lines) do if l==MONEY_TEXT then return i end end end

-- 1. OnTooltipSetItem fires before SetTooltipMoney: the line waits, then lands after Sell Price
GT:SetItem("Legplates", link)
local n, at = count(GT)
assert(n==1, "DE line added once (got "..n..")")
assert(moneyAt(GT) and at==moneyAt(GT)+1, "DE line right after the Sell Price line")
print("  1st show: " .. table.concat(GT.lines, " / "))

-- 2. a refresh: OnTooltipSetItem again for the same link, no rebuild: still one line
GT:SetItem("Legplates", link, true)
n = count(GT)
assert(n==1, "refresh: still one DE line (got "..n..")")

-- 3. the bag tooltip rebuilds itself (cleared, set again): one line, after Sell Price again
GT:SetItem("Legplates", link)
n, at = count(GT)
assert(n==1 and at==moneyAt(GT)+1, "rebuild: one DE line after Sell Price")

-- 4. an item without a sell price: no wait, the line is added at once
MOCK_ITEMS[900002] = {"Unsellable Bracers", 3, 0, 50, 4, 4, 2, "INVTYPE_WRIST"}
GT:Clear(); GT:AddLine("Unsellable Bracers"); GT.itemName, GT.link = "Unsellable Bracers", "item:900002"
GT:Fire("OnTooltipSetItem")
n = count(GT)
assert(n==1, "no sell price: DE line added at once (got "..n..")")
-- 5. (2.26-ah7) money first, no shownMoneyFrames flag: the line is added in the same call,
--    under Sell Price, with no next-frame timer
GT:Fire("OnHide"); GT.shown = false -- a fresh show
TIMER_CALLS = 0
GT:SetItemMoneyFirst("Legplates", link)
n, at = count(GT)
assert(n==1, "money first: DE line added in the same call (got "..n..")")
assert(at==moneyAt(GT)+1, "money first: DE line right after Sell Price")
assert(TIMER_CALLS==0, "money first: no C_Timer.After fallback needed (got "..TIMER_CALLS..")")

-- 6. a refresh: cleared and rebuilt with the same link, OnHide not fired: at once, once, after Sell Price
GT:SetItemMoneyFirst("Legplates", link)
n, at = count(GT)
assert(n==1 and at==moneyAt(GT)+1, "money-first refresh: one DE line after Sell Price")
assert(TIMER_CALLS==0, "money-first refresh: no timer (got "..TIMER_CALLS..")")
GT:SetItem("Legplates", link, true) -- and an in-place refresh on top
assert(count(GT)==1, "money-first refresh: still one line after an in-place refresh")
print("  money first: " .. table.concat(GT.lines, " / "))
print("ALL OK tooltip")
