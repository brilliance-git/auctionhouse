-- ============================================================================
-- KiwiFarm (C) 2019 MiCHaEL
-- Modified 2026-11-29 and 2026-11-30 for the auctionhouse repo: adds a per-session,
-- per-run farm log (config.history) with repairs, bosses, boss vs trash loot, loot sources,
-- deaths, combat time, bag changes and character info; /kfarm log, note, export, idle and
-- prices; idle auto-finish; logout/login reminders; a Horde AH price source (Prices.lua);
-- runs without its optional libraries;
-- 2026-12-15: a "disenchant or sell?" tooltip line and /kfarm de;
-- 2026-12-16: sturdier tooltip hooks, the line under "Sell Price", /kfarm de check;
-- 2026-12-17: the DE row (one double line) prefers the latest Auctionator scan (/kfarm de source, maxage, tag);
-- and fixes two small bugs. Released under the GNU GPL v3, like the original (see LICENSE).
-- ============================================================================

local addonName = ...

-- main frame
local addon = CreateFrame('Frame', "KiwiFarm", UIParent, BackdropTemplateMixin and "BackdropTemplate")

-- locale
-- The libraries are optional: without the Libs and Localization folders (a standalone
-- install of this modified copy) the texts fall back to English and there is no minimap icon.
local LibStub = _G.LibStub or function() end
local L = LibStub('AceLocale-3.0', true)
L = L and L:GetLocale('KiwiFarm', true) or setmetatable( { HIGH = 'High', MEDIUM = 'Medium', LOW = 'Low' }, { __index = function(_, k) return k end } )

-- game version
local VERSION = select(4,GetBuildInfo())
local VANILA  = VERSION<30000
local CLASSIC = VERSION<90000
local RETAIL  = VERSION>=90000
local MIDNIGHT = VERSION>=120000
local FOREVER = VERSION>=16000 and VERSION<20000

-- midnight stuff
local SECRETS = MIDNIGHT or FOREVER
local issecretvalue = issecretvalue or function() return false end
local canaccessvalue = canaccessvalue or function() return true end

-- addon version
local GetAddOnInfo = C_AddOns and C_AddOns.GetAddOnInfo or GetAddOnInfo
local GetAddOnMetadata = C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata
local versionToc = GetAddOnMetadata(addonName, "Version")
local versionStr = (versionToc=='\@project-version\@' and 'Dev' or versionToc)

-- player GUID
local playerGUID = UnitGUID("player")

-- addon icon
local iconTexture = "Interface\\AddOns\\KiwiFarm\\KiwiFarm.tga"

-- database keys
local serverKey = GetRealmName()
local charKey   = UnitName("player") .. " - " .. serverKey

-- max player level by exapansion (not using game table because does not exist in Shadowlands)
local MAX_PLAYER_LEVEL_TABLE = {
	[0] = 60,  -- Vanilla
	[1] = 70,  -- TBC
	[2] = 80,  -- Wotlk
	[3] = 85,  -- Cataclism
	[4] = 90,  -- MoP
	[5] = 100, -- WoD
	[6] = 110, -- Legion
	[7] = 120, -- BoA,
	[8] = 60,  -- ShadowLands
	[9] = 70,  -- Dragonflight
	[10] = 80, -- TWW
	[11] = 90, -- Midnight
}
local isPlayerLeveling
do
	-- local isSoD = C_Seasons and C_Seasons.GetActiveSeason and C_Seasons.GetActiveSeason()==2 -- season of discovery
	local level = UnitLevel('player')
	local levelMax = (MAX_PLAYER_LEVEL_TABLE[GetExpansionLevel()] or 0)
	isPlayerLeveling = level < levelMax
end

-- default values
local RESET_MAX = VANILA and 5 or 10
local RESET_DAY = 30
local COLOR_WHITE = { 1,1,1,1 }
local COLOR_TRANSPARENT = { 0,0,0,0 }
local ITEM_QUALITY_COLORS = ITEM_QUALITY_COLORS
local FONTS = (GetLocale() == 'zhCN') and {
	Arial = 'Fonts\\ARHei.TTF',
	FrizQT = 'Fonts\\ARHei.TTF',
	Morpheus = 'Fonts\\ARHei.TTF',
	Skurri = 'Fonts\\ARHei.TTF',
	} or {
	Arial = 'Fonts\\ARIALN.TTF',
	FrizQT = 'Fonts\\FRIZQT__.TTF',
	Morpheus = 'Fonts\\MORPHEUS.TTF',
	Skurri = 'Fonts\\SKURRI.TTF',
}
local SOUNDS = {
	["Auction Window Open"] = 567482,
	["Auction Window Close"] = 567499,
	["Coin" ] = 567428,
	["Money"] = 567483,
	["Level Up"] = 569593,
	["Pick Up Gems"] = 567568,
	["Player Invite"] = 567451,
	["Put Down Gems"] = 567574,
	["PvP Enter Queue"] = 568587,
	["PvP Through Queue"] =	568011,
	["Raid Warning"] =567397,
	["Ready Check"] = 567478,
	["Quest List Open"] = 567504,
}
local BORDERS = {
	["None"] = [[]],
	["Blizzard Tooltip"] = [[Interface\Tooltips\UI-Tooltip-Border]],
	["Blizzard Party"] = [[Interface\CHARACTERFRAME\UI-Party-Border]],
	["Blizzard Dialog"] = [[Interface\DialogFrame\UI-DialogBox-Border]],
	["Blizzard Dialog Gold"] = [[Interface\DialogFrame\UI-DialogBox-Gold-Border]],
	["Blizzard Chat Bubble"] = [[Interface\Tooltips\ChatBubble-Backdrop]],
	["Blizzard Achievement Wood"] = [[Interface\AchievementFrame\UI-Achievement-WoodBorder]],
}

local DEFROOT = {
	profilePerChar = {},
}

local DEFSERVER = {
	leveling = {}, 	-- leveling info per character
	resetData = VANILA and {}, -- reset data per character for classic
	resets    = (not VANILA) and {count=0,countd=0}, -- reset data per server for retail
	resetsd   = (not VANILA) and {}, -- reset data per server for retail
}

local DEFRESET = {
	resets  = {count=0,countd=0}, -- resets per hour
	resetsd = {}, -- resets per day  (max 30, only for classic)
}

local DEFDATA = {
	-- money
	moneyCash      = 0,
	moneyItems     = 0,
	moneyQuests    = 0,
	moneyByQuality = {},
	-- items
	countItems     = 0,
	countByQuality = {},
	lootedItems    = {},
	-- mobs
	countMobs      = 0,
	killedMobs     = {},
}

-- database defaults
local DEFCONFIG = {
	-- data/stats
	session = {},
	total   = {},
	daily   = {},
	zone    = {},
	-- fields blacklists
	collect = { total = {}, daily = {}, zone = {} },
	-- reset chat notification
	resetsNotify = {},
	-- prices
	priceByItem = {},
	priceByQuality = { [0]={vendor=true}, [1]={vendor=true}, [2]={vendor=true}, [3]={vendor=true}, [4]={vendor=true}, [5]={vendor=true} },
	ignoreEnchantingMats = nil,
	-- loot notification
	notifyArea = nil,
	notify = { [1]={chat=0}, [2]={chat=0}, [3]={chat=0}, [4]={chat=0}, [5]={chat=0}, sound={} },
	-- session control, farming zones
	farmZones = nil,
	farmDisableZones = nil,
	farmAutoStart = nil,
	farmAutoFinish = nil,
	-- appearance
	visible   = true, -- main frame visibility
	moneyFmt  = nil,
	disabled  = { quality=true }, -- disabled text sections
	backColor = { 0, 0, 0, .4 },
	borderColor = { 1, 1, 1, 1 },
	borderTexture = nil,
	fontName  = nil,
	fontsize  = nil,
	frameMargin = 4,
	frameStrata = nil,
	framePos  = { anchor = 'TOPLEFT', x = 0, y = 0 },
	-- minimap icon
	minimapIcon = { hide = false },
}

-- local references
local time = time
local date = date
local type = type
local next = next
local print = print
local pairs = pairs
local ipairs = ipairs
local unpack = unpack
local tinsert = tinsert
local tremove = tremove
local tonumber = tonumber
local gsub = gsub
local strfind = strfind
local strlower = strlower
local max = math.max
local floor = math.floor
local format = string.format
local band = bit.band
local strmatch = strmatch
local GetZoneText = GetZoneText
local IsInInstance = IsInInstance
local GetInstanceInfo = GetInstanceInfo
local GetItemInfo = GetItemInfo or C_Item.GetItemInfo
local UnitXP = UnitXP
local UnitXPMax = UnitXPMax
local COPPER_PER_GOLD = COPPER_PER_GOLD
local COPPER_PER_SILVER = COPPER_PER_SILVER

-- database references
local root     -- root database table for all servers and chars
local server   -- database realtm table
local config   -- char-server data table
local session  -- config.session
local disabled -- config.disabled   texts table
local notify   -- config.notify     notifications table
local collect  -- config.collect
local leveling -- server.leveling[charKey]  leveling info
local resets   -- server.resets  | server.resetData[charKey].resets   instance resets table
local resetsd  -- server.resetsd | server.resetData[charKey].resetsd  instance resets table

-- miscellaneous variables
local inInstance
local curZoneName = ''
local combatActive
local combatCurKills = 0
local combatPreKills = 0
local timeLootedItems = 0 -- track changes in config.lootedItems table
local combatStartXP = 0
local enemyGUIDS = {}

-- main frame elements
local textl   -- left text
local textr   -- right text
local timer   -- update timer

-- ============================================================================
-- utils & misc functions
-- ============================================================================

local function InitDB(dst, src, reset, norecurse)
	if type(dst)~='table' then
		dst = {}
	elseif reset then
		wipe(dst)
	end
	if src then
		for k,v in pairs(src) do
			if type(v)=="table" and not norecurse then
				dst[k] = InitDB(dst[k] or {}, v)
			elseif dst[k]==nil then
				dst[k] = v
			end
		end
	end
	return dst
end

local function InitKeyDB(db, key, src, reset, norecurse)
	if db[key]==nil then db[key] = {}; end
	return InitDB( db[key], src, reset, norecurse )
end

local function CreateDB()
	local root   = InitKeyDB( _G, "KiwiFarmDB", DEFROOT)
	local server = InitKeyDB( root, serverKey, DEFSERVER)
	local config = InitKeyDB( root, root.profilePerChar[charKey] and charKey or serverKey, DEFCONFIG, false, true)
	InitDB(config.session, DEFDATA)
	InitDB(config.total, DEFDATA)
	if VANILA then -- move resets per realm to resets per char (due to blizzard hotfix) but only in classic version
		local char = InitKeyDB( server.resetData, charKey, DEFRESET )
		char.resetsd = server.resetsd or char.resetsd
		char.resets = server.resets or char.resets
		char.resets.count = char.resets.count or 0
		char.resets.countd = char.resets.countd or 0
		server.resets  = nil
		server.resetsd = nil
	end
	if not config.__version then
		for k,v in pairs(config.zone) do
			v.moneyQuests = v.moneyQuests or 0
		end
		for k,v in pairs(config.daily) do
			v.moneyQuests = v.moneyQuests or 0
		end
		config.__version = 1
	end
	return  root, server, config
end

local function AddDB(dst, src, blacklist)
	if dst then
		for k,v in pairs(src) do
			if not (blacklist and blacklist[k]) then
				local typ = type(v)
				if typ=="table" then
					dst[k] = AddDB(dst[k] or {}, v)
				elseif typ=='number' then
					dst[k] = (dst[k] or 0) + v
				end
			end
		end
		return dst
	end
end

local function GetZoneDB(key)
	key = key or curZoneName
	if key and key~='' then
		local data = config.zone[key]
		if not data then
			data = InitDB({ _type = 'zone', _key = key }, DEFDATA)
			config.zone[key] = data
		end
		return data
	end
end

local function GetDailyDB(datetime)
	local key  = date("%Y/%m/%d", datetime)
	local data = config.daily[key]
	if not data then
		data = InitDB({ _type = 'daily', _key = key }, DEFDATA)
		config.daily[key] = data
	end
	return data
end

local function IsDungeon()
	local _,typ = GetInstanceInfo()
	return typ=='party' or typ=='raid'
end

local ZoneTitle
do
	local strcut
	if GetLocale() == "enUS" or GetLocale() == "enGB" then -- standard cut
		local strsub = strsub
		strcut = function(s,c)
			return strsub(s,1,c)
		end
	else -- utf8 cut
		local strbyte = string.byte
		strcut = function(s, c)
			local l, i = #s, 1
			while c>0 and i<=l do
				local b = strbyte(s, i)
				if     b < 192 then	i = i + 1
				elseif b < 224 then i = i + 2
				elseif b < 240 then	i = i + 3
				else				i = i + 4
				end
				c = c - 1
			end
			return s:sub(1, i-1)
		end
	end
	ZoneTitle = setmetatable( {}, { __index = function(t,k) local v=strcut(k,18); t[k]=v; return v; end } )
end

local function GetSessionGeneralStats()
	local curtime  = time()
	local duration = curtime - (session.startTime or curtime) + (session.duration or 0)
	local total    = session.moneyCash+session.moneyItems+session.moneyQuests
	local hourly   = duration>0 and floor(total*3600/duration) or 0
	local m0, s0   = floor(duration/60), duration%60
	local h0, m0   = floor(m0/60), m0%60
	return total, hourly, session.moneyCash, session.moneyItems, session.moneyQuests, h0, m0, s0
end

-- text format functions
local function strfirstword(str)
	return strmatch(str, "^(.-) ") or str
end

local function GetItemQualityColorHex(i)
	local color = ITEM_QUALITY_COLORS[i]
	return color and color.hex or '|cFFffffff'
end

local function FmtQuality(i)
	return format( "%s%s|r", GetItemQualityColorHex(i), _G['ITEM_QUALITY'..i..'_DESC'] )
end

local function FmtDuration(seconds)
	local m,s = floor(seconds/60), seconds%60
	local h,m = floor(m/60), m%60
	local d,h = floor(h/24), h%24
	if d>0 then
		return format("%dd %dh %dm %ds",d,h,m,s)
	elseif h>0 then
		return format("%dh %dm %ds",h,m,s)
	else
		return format("%dm %ds",m,s)
	end
end

local function FmtMoney(money)
	money = money or 0
	local gold   = floor(  money / COPPER_PER_GOLD )
    local silver = floor( (money % COPPER_PER_GOLD) / COPPER_PER_SILVER )
    local copper = floor(  money % COPPER_PER_SILVER )
	return format( config.moneyFmt or "%d|cffffd70ag|r %d|cffc7c7cfs|r %d|cffeda55fc|r", gold, silver, copper)
end

local function FmtMoneyPlain(money)
	money = money or 0
	local gold   = floor(  money / COPPER_PER_GOLD )
    local silver = floor( (money % COPPER_PER_GOLD) / COPPER_PER_SILVER )
    local copper = floor(  money % COPPER_PER_SILVER )
	return format( config.moneyFmt or "%dg %ds %dc", gold, silver, copper)
end


local function FmtMoneyShort(money)
	local str    = ''
	local gold   = floor(  money / COPPER_PER_GOLD )
    local silver = floor( (money % COPPER_PER_GOLD) / COPPER_PER_SILVER )
    local copper = floor(  money % COPPER_PER_SILVER )
	if silver>0 then str = format( "%s %d|cffc7c7cfs|r", str, silver) end
	if copper>0 then str = format( "%s %d|cffeda55fc|r", str, copper) end
	if gold>0 or str=='' then str = format( "%d|cffffd70ag|r%s", gold, str)  end
	return strtrim(str)
end

local function FmtMoneyPlain(money)
	if money then
		local gold   = floor(  money / COPPER_PER_GOLD )
		local silver = floor( (money % COPPER_PER_GOLD) / COPPER_PER_SILVER )
		local copper = floor(  money % COPPER_PER_SILVER )
		return format( "%dg %ds %dc", gold, silver, copper)
	end
end

local function String2Copper(str)
	str = strlower(gsub(str,' ',''))
	if str~='' then
		local c,s,g = tonumber(strmatch(str,"([%d,.]+)c")), tonumber(strmatch(str,"([%d,.]+)s")), tonumber(strmatch(str,"([%d,.]+)g"))
		if not (c or s or g) then
			g = tonumber(str)
		end
		return floor( (c or 0) + (s or 0)*100 + (g or 0)*10000 )
	end
end

-- fonts
local function SetTextFont(widget, name, size, flags)
	widget:SetFont(name or FONTS.Arial or STANDARD_TEXT_FONT, size or 14, flags or 'OUTLINE')
	if not widget:GetFont() then
		widget:SetFont(STANDARD_TEXT_FONT, size or 14, flags or 'OUTLINE')
	end
end

-- group or raid members unit
local GetGroupRaidMembers
do
	local party = { 'party1', 'party2', 'party3', 'party4' }
	local raid  = {}
	for i=1,40 do raid[#raid+1] = 'raid'..i; end
	function GetGroupRaidMembers()
		if IsInRaid() then
			return raid
		elseif GetNumGroupMembers()>0 then
			return party
		end
	end
end

-- dialogs
do
	local DUMMY = function() end
	StaticPopupDialogs["KIWIFARM_DIALOG"] = { timeout = 0, whileDead = 1, hideOnEscape = 1, button1 = ACCEPT, button2 = CANCEL }

	function addon:ShowDialog(message, textDefault, funcAccept, funcCancel, textAccept, textCancel)
		local t = StaticPopupDialogs["KIWIFARM_DIALOG"]
		t.OnShow = function (self) if textDefault then (self.editBox or self:GetEditBox()):SetText(textDefault) end; self:SetFrameStrata("TOOLTIP") end
		t.OnHide = function(self) self:SetFrameStrata("DIALOG")	end
		t.hasEditBox = textDefault and true or nil
		t.text = message
		t.button1 = funcAccept and (textAccept or ACCEPT) or nil
		t.button2 = funcCancel and (textCancel or CANCEL) or nil
		t.OnCancel = funcCancel
		t.OnAccept = funcAccept and function (self) funcAccept( textDefault and (self.editBox or self:GetEditBox()):GetText() ) end or nil
		StaticPopup_Show ("KIWIFARM_DIALOG")
	end

	function addon:MessageDialog(message, funcAccept)
		addon:ShowDialog(message, nil, funcAccept or DUMMY)
	end

	function addon:ConfirmDialog(message, funcAccept, funcCancel, textAccept, textCancel)
		self:ShowDialog(message, nil, funcAccept, funcCancel or DUMMY, textAccept, textCancel )
	end

	function addon:EditDialog(message, text, funcAccept, funcCancel)
		self:ShowDialog(message, text or "", funcAccept, funcCancel or DUMMY)
	end
end

-- ============================================================================
-- addon specific functions
-- ============================================================================

-- send message to group
local function SendMessageToHomeGroup()
	local cfg = config.resetsNotify
	if cfg.message and IsInGroup(LE_PARTY_CATEGORY_HOME) then
		local channel
		if IsInRaid(LE_PARTY_CATEGORY_HOME) then
			if cfg['RAID_WARNING'] and not IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then
				channel = (select(2, GetRaidRosterInfo(UnitInRaid("player") or 1)))>0 and 'RAID_WARNING'
			end
			if not channel then
				channel = cfg['RAID'] and 'RAID'
			end
		else
			channel = cfg['PARTY'] and 'PARTY'
		end
		if channel then
			SendChatMessage(cfg.message, channel)
		end
	end
end

-- notification functions
local Notify, NotifyEnd
do
	local function fmtLoot(itemLink, quantity, money, pref )
		local prefix = pref and '|cFF7FFF72KiwiFarm:|r ' or ''
		if itemLink then
			return format("%s%sx%d %s", prefix, itemLink, quantity, FmtMoneyShort(money) )
		else
			return format(L["%sYou loot %s"], prefix, FmtMoneyShort(money) )
		end
	end
	local notified = {}
	local channels = {
		chat = function(itemLink, quantity, money)
			local m = fmtLoot(itemLink, quantity, money, true)
			local f = config.chatFrame and _G['ChatFrame'..config.chatFrame]
			if f then
				f:AddMessage(m)
			else
				print(m)
			end
		end,
		combat = function(itemLink, quantity, money)
			if CombatText_AddMessage then
				local text = fmtLoot(itemLink, quantity, money)
				CombatText_AddMessage(text, COMBAT_TEXT_SCROLL_FUNCTION, 1, 1, 1)
			else
				print(L['|cFF7FFF72KiwiFarm:|r Warning, Blizzard Floating Combat Text is not enabled, change the notifications setup or goto Interface Options>Combat to enable this feature.'])
			end
		end,
		crit = function(itemLink, quantity, money)
			if CombatText_AddMessage then
				local text = fmtLoot(itemLink, quantity, money)
				CombatText_AddMessage(text, COMBAT_TEXT_SCROLL_FUNCTION, 1, 1, 1, 'crit')
			else
				print(L['|cFF7FFF72KiwiFarm:|r Warning, Blizzard Floating Combat Text is not enabled, change the notifications setup or goto Interface Options>Combat to enable this feature.'])
			end
		end,
		msbt = function(itemLink, quantity, money)
			if MikSBT then
				local text = fmtLoot(itemLink, quantity, money)
				MikSBT.DisplayMessage(text, config.notifyArea or MikSBT.DISPLAYTYPE_NOTIFICATION, false, 255, 255, 255)
			else
				print(L['|cFF7FFF72KiwiFarm:|r Warning, MikScrollingCombatText addon is not installed, change the notifications setup or install MSBT.'])
			end
		end,
		parrot = function(itemLink, quantity, money)
			if Parrot then
				local text = fmtLoot(itemLink, quantity, money)
				Parrot:ShowMessage(text, config.notifyArea or "Notification")
			else
				print(L['|cFF7FFF72KiwiFarm:|r Warning, Parrot2 addon is not installed, change the notifications setup or install Parrot2.'])
			end
		end,
		sound = function(_, _, _, groupKey)
			local sound = notify.sound[groupKey]
			if sound then PlaySoundFile(sound, "master") end
		end,
	}
	function Notify(groupKey, itemLink, quantity, money)
		for channel,v in pairs(notify[groupKey]) do
			if not notified[channel] then
				local func = channels[channel]
				if func and money>=v then
					func(itemLink, quantity, money, groupKey)
					notified[channel] = true
				end
			end
		end
	end
	function NotifyEnd()
		wipe(notified)
	end
end

-- items & price functions
local IsEnchantingMat
if VERSION<30000 then -- Vanilla or Burning Crusade
	local ENCHANTING = {
		[10940] = true, [11134] = true, [16203] = true,	[11135] = true, [11174] = true,	[14344] = true,
		[11082] = true, [11137] = true,	[11083] = true,	[10998] = true,	[20725] = true,	[11138] = true,
		[11084] = true,	[11139] = true,	[11178] = true,	[10938] = true,	[11176] = true,	[14343] = true,
		[11177] = true,	[10939] = true,	[10978] = true,	[16204] = true,	[16202] = true,	[11175] = true,
	}
	function IsEnchantingMat(itemID)
		return ENCHANTING[itemID]
	end
else
	function IsEnchantingMat(_, class, subClass)
		return class==7 and subClass==12
	end
end

-- calculate item price
local GetItemPrice
do
	-- auctionator addon
	local Auctionator_GetMarketPrice, Auctionator_GetDisenchantPrice, ItemUpgradeInfo
	local function InitAuctionator()
		if VANILA and Atr_GetAuctionPrice and Atr_CalcDisenchantPrice then -- auctionator ClassicFix (GepyFix)
			ItemUpgradeInfo = LibStub('LibItemUpgradeInfo-1.0',true)
			Auctionator_GetMarketPrice = function(name, itemID)
				return Atr_GetAuctionPrice(name)
			end
			Auctionator_GetDisenchantPrice = function(itemLink, class, rarity)
				return Atr_CalcDisenchantPrice(class, rarity, ItemUpgradeInfo:GetUpgradedItemLevel(itemLink)) -- Atr_GetDisenchantValue() is bugged cannot be used
			end
		elseif Auctionator and Auctionator.API and Auctionator.API.v1 then -- Auctionator original version for retail or classic
			local GetAuctionPriceByItemID = Auctionator.API.v1.GetAuctionPriceByItemID
			local GetDisenchantAuctionPrice = Auctionator.API.v1.GetDisenchantPriceByItemLink
			ItemUpgradeInfo = true
			Auctionator_GetMarketPrice = function(_, itemID)
				return GetAuctionPriceByItemID('KiwiFarm',itemID)
			end
			Auctionator_GetDisenchantPrice = function(itemLink)
				return GetDisenchantAuctionPrice('KiwiFarm', itemLink)
			end
		end
	end
	-- aux addon
	local AuxHistory, AuxInfo, AuxDisenchant
	local function InitAuxAddon()
		if _G.require and _G.aux_frame then
			AuxHistory = _G.require('aux.core.history')
			AuxInfo = _G.require('aux.util.info')
			AuxDisenchant = _G.require('aux.core.disenchant')
		end
	end
	local function GenAuxItemKey(itemLink)
		local item_id, suffix_id = AuxInfo.parse_link(itemLink)
		return item_id .. ':'.. suffix_id
	end
	-- common code
	local function GetValue(source, itemLink, itemID, name, class, rarity, vendorPrice, userPrice)
		local price
		if source == 'user' then
			price = userPrice
		elseif source == 'vendor' then
			price = vendorPrice
		elseif source == 'Atr:DBMarket' and ItemUpgradeInfo then -- Auctionator: market
			price = Auctionator_GetMarketPrice(name, itemID)
		elseif source == 'Atr:Destroy' and ItemUpgradeInfo then -- Auctionator: disenchant
			price = Auctionator_GetDisenchantPrice(itemLink, class, rarity)
		elseif source == 'Aux:Market' and AuxHistory then
			price = AuxHistory.market_value( GenAuxItemKey(itemLink) )
		elseif source == 'Aux:MinBuyout' and AuxHistory then
			price = AuxHistory.value( GenAuxItemKey(itemLink) )
		elseif source == 'Aux:Disenchant' and AuxDisenchant then
			local item = AuxInfo.item(itemID)
			price = item and AuxDisenchant.value(item.item_id, item.slot, item.quality, item.level)
		elseif source == 'AH:Repo' then -- Horde AH medians after the 5% cut, from Prices.lua (scripts/kiwifarm_prices.py)
			price = KiwiFarmPrices and KiwiFarmPrices[itemID]
		elseif source == 'REC:Market' and RECrystallize_PriceCheck then
			price = RECrystallize_PriceCheck(itemLink)
		elseif TSM_API and TSM_API.GetCustomPriceValue then -- TSM sources
			price = TSM_API.GetCustomPriceValue(source, "i:"..itemID)
		end
		return price or 0
	end
	function GetItemPrice(itemLink)
		InitAuxAddon()
		InitAuctionator()
		GetItemPrice = function(itemLink)
			local itemID = tonumber(strmatch(itemLink, "item:(%d+):"))
			if itemID~=nil then
				local name, _, rarity, _, _, _, _, _, _, _, vendorPrice, class, subClass = GetItemInfo(itemLink)
				if not (config.ignoreEnchantingMats and IsEnchantingMat(itemID, class, subClass)) then
					local price, sources = 0, config.priceByItem[itemLink] or config.priceByQuality[rarity or 0] or {}
					for src, user in pairs(sources) do
						price = max( price, GetValue(src, itemLink, itemID, name, class, rarity, vendorPrice, user) )
					end
					return price, rarity, name
				end
			end
		end
		return GetItemPrice(itemLink)
	end
end

-- lock&resets management
local LockAddReset, LockAddInstance, LockDel, LockResetAll
do
	local function LockAddCharReset(zone, ctime, resets, resetsd)
		if VANILA then
			resetsd[#resetsd+1] = ctime -- classic to track 30/24h limit
		end
		resets.count = resets.count + 1
		for i=#resets,1,-1 do
			if resets[i].zone==zone and not resets[i].reseted then
				resets[i].time = ctime
				resets[i].reseted = ctime
				resets.countd = resets.countd - 1
				resets[zone] = nil
				return
			end
		end
		resets[#resets+1] =  { zone = zone, time = ctime, reseted = ctime}
	end
	local function CheckPartyAlts(zone, ctime) -- reset of alts in party/raid for classic
		if VANILA then
			local units = GetGroupRaidMembers()
			if units then
				for _,unit in ipairs(units) do
					if not UnitExists(unit) then break end
					local nameKey = UnitName(unit) .. " - " .. serverKey
					if charKey~=nameKey then
						local resetChar = server.resetData[nameKey]
						if resetChar then
							LockAddCharReset(zone, ctime, resetChar.resets, resetChar.resetsd, true)
						end
					end
				end
			end
		end
	end
	-- register instance reset
	function LockAddReset(zone)
		local ctime = time()
		LockAddCharReset(zone, ctime, resets, resetsd) -- current char reset
		CheckPartyAlts(zone, ctime)
	end
	-- add used instance
	function LockAddInstance(zone)
		resets[zone] = true
		resets.countd = resets.countd + 1
		resets[#resets+1] =  { zone = zone, time =  time() }
	end
	-- delete instance
	function LockDel(i)
		if resets[i].reseted then
			resets.count = resets.count - 1
		else
			resets[ resets[i].zone ] = nil
			resets.countd = resets.countd - 1
		end
		tremove(resets,i)
	end
	-- reset all used/dirty instances
	function LockResetAll()
		local ctime = time()
		local i, expire = #resets, ctime-3600
		while i>0 and resets[i].time>expire do
			if not resets[i].reseted and (not inInstance or resets[i].zone~=curZoneName) then
				resets[i].time = ctime
				resets[i].reseted = ctime
				resets.count = resets.count + 1
				resets[ resets[i].zone ] = nil
				resets.countd = resets.countd - 1
				if VANILA then
					resetsd[#resetsd+1] = ctime -- classic to track 30/24h limit
				end
			end
			i = i - 1
		end
	end
end

-- display farming info
local PrepareText, RefreshText
do
	local text_header
	local text_mask
	local data = {}
	-- prepare text
	function PrepareText()
		-- header & session duration
		text_header =              L["|cFF7FFF72KiwiFarm:|r\nSession:\n"]
		text_mask   =	           "|cFF7FFF72%s|r\n"      -- zone
		text_mask   = text_mask .. "%s%02d:%02d:%02d|r\n"  -- session duration
		-- instance reset & lock info
		if not disabled.reset then
			text_header = text_header .. L["Resets:\n"]
			if VANILA then
				text_mask   = text_mask .. "%s%d|r||%s%d|r||%s%02d:%02d|r\n"  -- last reset
			else
				text_mask   = text_mask .. "%s%d|r||%s%02d:%02d|r\n"  -- last reset
			end
		end
		-- count data
		if not disabled.count then
			-- mobs killed
			text_header = text_header .. L["Mobs killed:\n"]
			text_mask   = text_mask   .. "%d||%d\n"
			-- items looted
			text_header = text_header .. L["Items looted:\n"]
			text_mask   = text_mask   .. "%d\n"
		end
		-- gold cash & items
		if not disabled.gold then
			if not disabled.quests then
				text_header = text_header .. L["Gold quests:\n"]
				text_mask   = text_mask   .. "%s\n"  -- money quests
			end
			text_header = text_header .. L["Gold cash:\nGold items:\n"]
			text_mask   = text_mask   .. "%s\n"  -- money cash
			text_mask   = text_mask   .. "%s\n"  -- money items
			-- gold by item quality
			if not disabled.quality then
				for i=0,5 do -- gold by qualities (poor to legendary)
					text_header = text_header .. format(" %s\n",FmtQuality(i))
					text_mask   = text_mask   .. "%s\n"
				end
			end
			-- gold hour & total
			text_header = text_header .. L["Gold/hour:\nGold total:\n"]
			text_mask   = text_mask .. "%s\n" -- money per hour
			text_mask   = text_mask .. "%s\n" -- money total
		end
		-- leveling xp
		if isPlayerLeveling and not disabled.experience then
			text_header = text_header .. L["XP/hour:\nXP remaining:\nXP last pull:\nXP level up:\n"]
			text_mask  = text_mask .. "%.1fk\n" -- xp/hour
			text_mask  = text_mask .. "%.1fk\n" -- xp remain
			text_mask  = text_mask .. "%d\n"    -- xp last pull
			text_mask  = text_mask .. "%s\n"   -- xp ding time
		end
		textl:SetText(text_header)
	end
	-- refresh text
	function RefreshText()
		local curtime = time()
		local xpEnabled = isPlayerLeveling and not disabled.experience
		-- delete old data
		local exptime = curtime - 3600
		while (#resets>0 and resets[1].time<exptime) or #resets>RESET_MAX do -- remove old resets(>1hour)
			LockDel(1)
		end
		if VANILA then
			local exptime = curtime - 86400
			while (#resetsd>0 and resetsd[1]<exptime) or #resetsd>RESET_DAY do -- remove old daily resets for classic (>24hour)
				tremove(resetsd,1)
			end
		end
		-- reset old data
		wipe(data)
		-- zone text
		data[#data+1] = ZoneTitle[curZoneName]
		-- session duration
		local sSession
		if session.startTime or session.duration then
			sSession = curtime - (session.startTime or curtime) + (session.duration or 0)
			data[#data+1] = (session.startTime and '|cFF00ff00') or (session.duration and '|cFFff8000') or '|cFFff0000'
		elseif xpEnabled then
			sSession = curtime - (leveling.startTime or curtime) + (leveling.duration or 0)
			data[#data+1] = '|cFF00ffff'
		else
			sSession = 0
			data[#data+1] = '|cFFff0000'
		end
		local m0, s0 = floor(sSession/60), sSession%60
		local h0, m0 = floor(m0/60), m0%60
		data[#data+1] = h0
		data[#data+1] = m0
		data[#data+1] = s0
		-- reset data
		if not disabled.reset then
			local dirtyC   = resets.countd>0 and '|cFFff8000' or '|cFF00ff00'
			local remain   = RESET_MAX-resets.count
			local timeLock = #resets>0 and resets[1].time+3600 or nil
			local sUnlock  = timeLock and timeLock-curtime or 0
			if VANILA then
				local remaind = math.max( RESET_DAY - #resetsd, 0 )
				data[#data+1] = (remaind>5 and '|cFF00ff00') or (remaind>0 and '|cFFff8000') or '|cFFff0000'
				data[#data+1] =  remaind
			end
			-- resets remain
			data[#data+1] = (remain>resets.countd and '|cFF00ff00') or (remain>0 and '|cFFff8000') or '|cFFff0000'
			data[#data+1] = remain
			-- unlock time if all resets are spent
			data[#data+1] = (remain<=0 and '|cFFff0000') or dirtyC
			data[#data+1] = floor(sUnlock/60)
			data[#data+1] = sUnlock%60
		end
		-- count data
		if not disabled.count then
			-- mob kills
			data[#data+1] = combatCurKills or combatPreKills
			data[#data+1] = session.countMobs
			-- items looted
			data[#data+1] = session.countItems
		end
		-- gold info
		if not disabled.gold then
			if not disabled.quests then
				data[#data+1] = FmtMoney(session.moneyQuests)
			end
			data[#data+1] = FmtMoney(session.moneyCash)
			data[#data+1] = FmtMoney(session.moneyItems)
			if not disabled.quality then
				for i=0,5 do
					data[#data+1] = FmtMoney(session.moneyByQuality[i] or 0)
				end
			end
			local total = session.moneyCash+session.moneyItems+session.moneyQuests
			data[#data+1] = FmtMoney(sSession>0 and floor(total*3600/sSession) or 0)
			data[#data+1] = FmtMoney(total)
		end
		-- leveling xp info
		if xpEnabled then
		    local xpMax = UnitXPMax("player")
			local xpCur = UnitXP("player")
			if xpMax>0 then -- workaround to blizzard bug, xp functions return 0 for an instant when player is dead and click Release Spirit
				if xpCur<leveling.xpLastXP then
					leveling.xpFromXP = leveling.xpFromXP-leveling.xpMaxXP
					leveling.xpMaxXP  = xpMax
				end
				leveling.xpLastXP = xpCur
				local xpDuration = curtime - leveling.startTime + (leveling.duration or 0)
				local xpPerHour  = (xpCur - leveling.xpFromXP) / xpDuration * 3600
				local xpRemain   = xpMax - xpCur
				local minutes    = xpPerHour>0 and xpRemain / xpPerHour * 60 or 0
				data[#data+1] = xpPerHour / 1000          -- xp/hour
				data[#data+1] = xpRemain / 1000           -- remain xp to level up
				data[#data+1] = leveling.xpLastPull or 0  -- xp last pull
				data[#data+1] = minutes>=60 and format("%dh %02dm", minutes/60, minutes%60) or format("%dm", minutes)
			else -- game returned wrong data, set all zero
				data[#data+1] = 0
				data[#data+1] = 0
				data[#data+1] = 0
				data[#data+1] = 0
			end
		end
		-- set text
		textr:SetFormattedText( text_mask, unpack(data) )
		-- update timer status
		local stopped = (#resets==0 and not session.startTime) and (not xpEnabled)
		if stopped ~= not timer:IsPlaying() then
			if stopped then
				timer:Stop()
			else
				timer:Play()
			end
		end
	end
end

-- ============================================================================
-- Farm log (added for the auctionhouse repo, 2026-11-29, extended 2026-11-30)
-- One record per session in config.history, with one entry per instance run.
-- Items are stored by item id with the game's vendor price, so the session can
-- be re-priced offline (scripts/kiwifarm_report.py). Nothing here changes the
-- original KiwiFarm stats.
-- ============================================================================
local FarmLog = {} -- one table, the main chunk is close to Lua's 200-locals limit
do
	local LOG_VERSION = 3
	local LOG_MAX     = 300 -- sessions kept in config.history
	local BOSS_WINDOW = 60  -- seconds after a boss kill during which loot counts as that boss's
	local GetMoney = GetMoney
	local lootMap, lootMoney = {}, nil -- loot window contents by source, waiting for the chat message
	local corpses = {}                 -- corpse/object GUIDs already counted this session
	local bossName, bossUntil          -- open boss-loot window
	local combatStart

	local function NewTotals(t)
		t.cash, t.quests, t.vendor, t.kills, t.deaths, t.combat = 0, 0, 0, 0, 0, 0
		t.skippedLoot, t.skippedMoney = 0, 0
		t.items, t.bosses, t.bossLoot, t.sources = {}, {}, {}, {}
		return t
	end
	local function CurRun(log)
		local run = log and log.runs[#log.runs]
		return run and run.lastIn and run or nil
	end
	local function RunLeave(run, now)
		if run.lastIn then
			run.inside = run.inside + math.max(0, now - run.lastIn)
			run.lastIn = nil
		end
	end
	-- apply fn to the open session and to the run in progress
	local function Each(fn, ...)
		local log = config.curLog
		if log and session.startTime then -- nothing is recorded while the session is paused
			fn(log, ...)
			local run = CurRun(log)
			if run then fn(run, ...) end
		end
	end
	local function Activity()
		FarmLog.lastActivity = time()
	end
	FarmLog.Activity = Activity

	-- player snapshots: level, gear, durability, bags --------------------------
	local function GearInfo()
		local sum, n, cur, max = 0, 0, 0, 0
		for slot=1,18 do
			if slot~=4 then -- shirt
				local link = GetInventoryItemLink("player", slot)
				local ilvl = link and select(4, GetItemInfo(link))
				if ilvl then sum, n = sum + ilvl, n + 1 end
				local c, m = GetInventoryItemDurability(slot)
				if c and m and m>0 then cur, max = cur + c, max + m end
			end
		end
		return n>0 and floor(sum/n*10+.5)/10 or nil, max>0 and floor(cur/max*1000+.5)/10 or nil
	end
	local function BagCounts()
		local counts = {}
		local NumSlots = C_Container and C_Container.GetContainerNumSlots or GetContainerNumSlots
		local SlotInfo = C_Container and C_Container.GetContainerItemInfo or GetContainerItemInfo
		if NumSlots and SlotInfo then
			for bag=0,(NUM_BAG_SLOTS or 4) do
				for slot=1,(NumSlots(bag) or 0) do
					local a, count, _, _, _, _, _, _, _, id = SlotInfo(bag, slot)
					if type(a)=='table' then count, id = a.stackCount, a.itemID end
					if id then counts[id] = (counts[id] or 0) + (count or 1) end
				end
			end
		end
		return counts
	end

	-- runs ---------------------------------------------------------------------
	-- close the open run (left for good: reset, logout, other instance or session end)
	function FarmLog.RunsClose(now)
		local log = config.curLog
		local run = log and log.runs[#log.runs]
		if run and not run.closed then
			RunLeave(run, now or time())
			run.closed = true
		end
	end
	function FarmLog.ZoneChanged()
		local log = config.curLog
		if not log then return end
		local now = time()
		local run = log.runs[#log.runs]
		if not session.startTime then -- paused: the run clock stops too
			if run then RunLeave(run, now) end
		elseif inInstance and IsDungeon() then
			if run and run.zone==curZoneName and not run.closed then
				run.lastIn = run.lastIn or now -- back in the same instance without a reset (corpse run, reload)
			else
				if run then RunLeave(run, now); run.closed = true end
				log.runs[#log.runs+1] = NewTotals({ zone = curZoneName, enter = now, inside = 0, lastIn = now })
			end
		elseif run then
			RunLeave(run, now)
		end
		Activity()
	end
	function FarmLog.Reset(zone)
		local log = config.curLog
		local run = log and log.runs[#log.runs]
		if run and not run.closed and (run.zone==zone or not run.lastIn) then
			RunLeave(run, time())
			run.closed = true
		end
	end

	-- session start / finish -----------------------------------------------------
	-- add the bag change since log.bagsStart to log.bagAcc (bags count only while the session runs)
	local function BagSegment(log)
		if log.bagsStart then
			local acc, before, after = log.bagAcc or {}, log.bagsStart, BagCounts()
			for id in pairs(before) do after[id] = after[id] or 0 end
			for id, n in pairs(after) do
				local d = n - (before[id] or 0)
				if d~=0 then acc[id] = (acc[id] or 0) + d end
			end
			log.bagAcc, log.bagsStart = acc, nil
		end
	end
	-- session paused (/kfarm stop, logout, or just before a finish)
	function FarmLog.Pause(at)
		local log = config.curLog
		if log and not log.pausedAt then
			at = at or time()
			log.pausedAt = at
			local run = log.runs[#log.runs]
			if run then RunLeave(run, at) end
			BagSegment(log)
			combatStart = nil
			log.pauses = log.pauses or {}
			log.pauses[#log.pauses+1] = { stop = at }
		end
	end
	-- session resumed after a pause
	function FarmLog.Resume()
		local log = config.curLog
		if log and log.pausedAt then
			local now = time()
			log.pausedAt = nil
			log.bagsStart = BagCounts()
			local p = log.pauses and log.pauses[#log.pauses]
			if p then p.start = now end
			FarmLog.ZoneChanged()
		end
		Activity()
	end
	function FarmLog.Start()
		if config.curLog then
			FarmLog.Resume()
		else
			local ilvl, dur = GearInfo()
			config.curLog = NewTotals({
				v = LOG_VERSION, char = charKey, class = select(2, UnitClass("player")),
				start = time(), moneyStart = GetMoney(), repairs = 0, runs = {},
				levelStart = UnitLevel("player"), ilvl = ilvl, durStart = dur,
				bagsStart = BagCounts(),
			})
			wipe(corpses)
			FarmLog.ZoneChanged()
		end
		Activity()
	end
	-- stopTime: optional end time (auto-finish after idle uses the last activity)
	function FarmLog.Finish(duration, zoneName, stopTime)
		local log = config.curLog
		if log then
			FarmLog.Pause(stopTime) -- no-op if already paused: then the session ended when it was paused
			local now = log.pausedAt
			FarmLog.RunsClose(now)
			log.stop = now
			log.duration = duration or 0
			log.zone = zoneName or (log.runs[1] and log.runs[1].zone) or curZoneName
			log.moneyEnd = GetMoney()
			log.levelEnd = UnitLevel("player")
			log.ilvlEnd, log.durEnd = GearInfo()
			-- bag change while the session ran: only the difference is kept, with name and quality
			local diff = {}
			for id, d in pairs(log.bagAcc or {}) do
				if d~=0 then
					local name, _, q = GetItemInfo(id)
					diff[id] = { d = d, name = name, q = q }
				end
			end
			log.bagDiff, log.bagAcc, log.pausedAt = diff, nil, nil
			config.curLog = nil
			if log.cash>0 or log.vendor>0 or log.kills>0 or #log.runs>0 or log.de or log.crafted then
				local history = config.history or {}
				config.history = history
				history[#history+1] = log
				while #history>LOG_MAX do tremove(history, 1) end
			end
		end
	end

	-- loot sources (best effort: the client may hide GUIDs on Forever) -------------
	local function SourceKey(guid)
		if guid and not issecretvalue(guid) then
			local typ, id = strmatch(guid, "^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)%-")
			if typ then
				return (typ=='GameObject' and 'o' or 'c') .. id
			end
		end
	end
	local function SourceName(guid)
		for _, unit in ipairs({"target", "mouseover"}) do
			local g = UnitGUID(unit)
			if g and not issecretvalue(g) and g==guid then
				local name = UnitName(unit)
				if name and not issecretvalue(name) then return name end
			end
		end
	end
	local function GetSource(t, key, name)
		local s = t.sources[key]
		if not s then
			s = { cash = 0, corpses = 0, items = {} }
			t.sources[key] = s
		end
		s.name = s.name or name
		return s
	end
	function FarmLog.LootOpened()
		if not (config.curLog and GetLootSourceInfo and GetNumLootItems) then return end
		local now = time()
		for slot=1,GetNumLootItems() do
			local guid = GetLootSourceInfo(slot)
			local key = SourceKey(guid)
			if key then
				if not corpses[guid] then
					corpses[guid] = true
					local name = SourceName(guid)
					Each(function(t) local s = GetSource(t, key, name); s.corpses = s.corpses + 1 end)
				end
				local link = GetLootSlotLink(slot)
				if link and not issecretvalue(link) then
					lootMap[link] = { key = key, t = now }
				elseif GetLootSlotType and GetLootSlotType(slot)==2 then -- money
					lootMoney = { key = key, t = now }
				end
			end
		end
	end
	local function PopSource(link)
		local now, e = time()
		if link then
			e = lootMap[link]; lootMap[link] = nil
		else
			e = lootMoney; lootMoney = nil
		end
		return e and now - e.t <= 10 and e.key or nil
	end
	local function CurBoss()
		if bossName and time() <= bossUntil then return bossName end
	end

	-- events -------------------------------------------------------------------------
	local function AddItem(t, itemID, name, rarity, vendor, quantity, boss, src)
		local it = t.items[itemID]
		if it then
			it.qty = it.qty + quantity
		else
			t.items[itemID] = { name = name, q = rarity, vendor = vendor, qty = quantity }
		end
		t.vendor = t.vendor + vendor*quantity
		if boss then
			local b = t.bossLoot[boss] or { cash = 0, items = {} }
			t.bossLoot[boss] = b
			b.items[itemID] = (b.items[itemID] or 0) + quantity
		end
		if src then
			local s = GetSource(t, src)
			s.items[itemID] = (s.items[itemID] or 0) + quantity
		end
	end
	function FarmLog.Item(itemLink, quantity)
		local itemID = config.curLog and tonumber(strmatch(itemLink, "item:(%d+)"))
		if itemID then
			local name, _, rarity, _, _, _, _, _, _, _, vendor = GetItemInfo(itemLink)
			name, rarity, vendor = name or itemLink, rarity or -1, vendor or 0
			Each(AddItem, itemID, name, rarity, vendor, quantity, CurBoss(), PopSource(itemLink))
			Activity()
		end
	end
	function FarmLog.Cash(money)
		local boss, src = CurBoss(), PopSource()
		Each(function(t)
			t.cash = t.cash + money
			if boss then
				local b = t.bossLoot[boss] or { cash = 0, items = {} }
				t.bossLoot[boss] = b
				b.cash = b.cash + money
			end
			if src then
				local s = GetSource(t, src)
				s.cash = s.cash + money
			end
		end)
		Activity()
	end
	local function Add(field, value)
		Each(function(t) t[field] = t[field] + value end)
	end
	function FarmLog.Quest(money) Add('quests', money) end
	function FarmLog.Kill() Add('kills', 1); Activity() end
	function FarmLog.Skipped(field) Add(field, 1) end
	function FarmLog.Death() Add('deaths', 1); Activity() end
	function FarmLog.Boss(name)
		Each(function(t) t.bosses[name] = (t.bosses[name] or 0) + 1 end)
		bossName, bossUntil = name, time() + BOSS_WINDOW
		Activity()
	end
	local warnedPaused
	function FarmLog.CombatStart()
		if session.startTime then
			combatStart = time()
			warnedPaused = nil
			Activity()
		elseif config.curLog and not warnedPaused then
			warnedPaused = true
			print("|cFF7FFF72KiwiFarm|r |cFFff8000the farm session is paused: nothing is being recorded.|r |cFFffff00/kfarm start|r to resume it, or |cFFffff00/kfarm finish|r to end it.")
		end
	end
	function FarmLog.CombatEnd()
		if combatStart then
			Add('combat', time() - combatStart)
			combatStart = nil
		end
		Activity()
	end
	-- repairs paid at a merchant: added to the open session, or to the last finished
	-- session if it ended less than 15 minutes ago and no new session has started
	function FarmLog.Repair(cost)
		local log = config.curLog
		if not log then
			local history = config.history
			log = history and history[#history]
			if not (log and log.stop and time()-log.stop<900) then return end
		end
		log.repairs = (log.repairs or 0) + cost
	end
	function FarmLog.Merchant()
		if config.curLog and session.startTime then config.curLog.merchant = true end
	end
end

-- farm log: disenchants and crafts, for shuffles (2.26-ah15) ----------------------------------
-- Every disenchant is linked to the item it was cast on (the bag item locked while the cast
-- runs) and to the loot window it opened. It is added to config.deStats, per item: casts, and
-- per material how many casts gave it and how many units, whether or not a session runs, so the
-- observed disenchant odds build up over time. With a session running it is also kept in
-- log.de, one entry per cast. Crafted items ("You create: ...") go to log.crafted, not to the
-- loot. /kfarm shuffle starts (or marks) a session as a shuffle: the report then values it by
-- the change in gold plus bags, which counts the materials spent.
do
	local DE_SPELL = 13262 -- Disenchant
	local DE_MAX   = 3000  -- casts kept per session
	local WINDOW   = 10    -- seconds from the cast to its loot window
	local pending  -- { id, link, name, q, ilvl, cls, at, done }
	local deName
	local function SpellName(id)
		if C_Spell and C_Spell.GetSpellName then return C_Spell.GetSpellName(id) end
		if GetSpellInfo then return (GetSpellInfo(id)) end
	end
	local function IsDE(spellID)
		if spellID==nil or issecretvalue(spellID) then return false end
		if spellID==DE_SPELL then return true end
		deName = deName or SpellName(DE_SPELL)
		return deName~=nil and SpellName(spellID)==deName
	end
	-- the disenchantable bag item that the cast locked
	local function LockedItem()
		local NumSlots = C_Container and C_Container.GetContainerNumSlots or GetContainerNumSlots
		local SlotInfo = C_Container and C_Container.GetContainerItemInfo or GetContainerItemInfo
		if not (NumSlots and SlotInfo) then return end
		for bag=0,(NUM_BAG_SLOTS or 4) do
			for slot=1,(NumSlots(bag) or 0) do
				local a, _, locked, _, _, _, link, _, _, id = SlotInfo(bag, slot)
				if type(a)=='table' then locked, link, id = a.isLocked, a.hyperlink, a.itemID end
				if locked and id then
					local name, _, q, ilvl, _, _, _, _, _, _, _, cls = GetItemInfo(link or id)
					if q and q>=2 and q<=4 and (cls==2 or cls==4) then
						return { id = id, link = link, name = name, q = q, ilvl = ilvl, cls = cls }
					end
				end
			end
		end
	end
	function FarmLog.SpellStart(unit, spellID)
		if unit=='player' and IsDE(spellID) then
			pending = LockedItem()
			if pending then pending.at = time() end
		end
	end
	function FarmLog.SpellDone(unit, spellID)
		if unit=='player' and IsDE(spellID) then
			pending = pending or LockedItem() -- an instant cast never showed a START
			if pending then pending.at, pending.done = pending.at or time(), true end
		end
	end
	function FarmLog.SpellFailed(unit, spellID)
		if unit=='player' and pending and not pending.done and IsDE(spellID) then pending = nil end
	end
	local function Record(p, mats)
		local stats = config.deStats or {}
		config.deStats = stats
		local s = stats[p.id]
		if not s then
			s = { name = p.name, q = p.q, ilvl = p.ilvl, cls = p.cls, n = 0, mats = {} }
			stats[p.id] = s
		end
		s.n = s.n + 1
		for id, m in pairs(mats) do
			local x = s.mats[id] or { name = m.name, casts = 0, qty = 0 }
			s.mats[id] = x
			x.casts, x.qty = x.casts + 1, x.qty + m.qty
		end
		local log = config.curLog
		if log and session.startTime then
			log.de, log.deItems = log.de or {}, log.deItems or {}
			if #log.de < DE_MAX then
				local got = {}
				for id, m in pairs(mats) do got[id] = m.qty end
				log.de[#log.de+1] = { id = p.id, t = time(), mats = got }
			end
			log.deItems[p.id] = log.deItems[p.id] or { name = p.name, q = p.q, ilvl = p.ilvl, cls = p.cls }
			FarmLog.Activity()
		end
	end
	-- LOOT_OPENED: the loot of the disenchant just cast, if this is it
	function FarmLog.DELoot()
		local p = pending
		if not (p and GetNumLootItems and time() - p.at <= WINDOW) then return end
		local src = GetLootSourceInfo and GetLootSourceInfo(1)
		local fromItem = type(src)=='string' and not issecretvalue(src) and strsub(src, 1, 5)=='Item-'
		if not (p.done or fromItem) then return end
		pending = nil
		local mats, any = {}, false
		for slot=1,GetNumLootItems() do
			local link = GetLootSlotLink(slot)
			local id = link and not issecretvalue(link) and tonumber(strmatch(link, "item:(%d+)"))
			if id then
				local _, name, qty = GetLootSlotInfo(slot)
				local m = mats[id] or { name = name, qty = 0 }
				mats[id] = m
				m.qty = m.qty + (tonumber(qty) or 1)
				any = true
			end
		end
		if any then Record(p, mats) end
	end
	-- "You create: ..." (crafted items are not loot)
	local patterns = {}
	for _, fmt in ipairs({ LOOT_ITEM_CREATED_SELF_MULTIPLE or false, LOOT_ITEM_CREATED_SELF or false }) do
		if fmt then patterns[#patterns+1] = "^" .. fmt:gsub("([%.%(%)%-%+%[%]])", "%%%1"):gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)") .. "$" end
	end
	function FarmLog.Created(msg)
		for _, pat in ipairs(patterns) do
			local link, qty = strmatch(msg, pat)
			if link then
				local log = config.curLog
				local id = tonumber(strmatch(link, "item:(%d+)"))
				if id and log and session.startTime then
					local name, _, q, _, _, _, _, _, _, _, vendor = GetItemInfo(link)
					log.crafted = log.crafted or {}
					local c = log.crafted[id] or { name = name or link, q = q or -1, vendor = vendor or 0, qty = 0 }
					log.crafted[id] = c
					c.qty = c.qty + (tonumber(qty) or 1)
					FarmLog.Activity()
				end
				return true
			end
		end
	end
	-- /kfarm shuffle
	function FarmLog.Shuffle(start)
		start()
		local log = config.curLog
		if log then
			log.kind = 'shuffle'
			print( format("|cFF7FFF72KiwiFarm|r shuffle session running: crafts and disenchants are recorded (%d disenchants so far). Have the materials in your bags, take your AH mail during the session, and |cFFffff00/kfarm finish|r before you post the results: posted items count as gone.", #(log.de or {})) )
		end
	end
end

-- farm log: export as JSON in a copyable window ---------------------------------------
do
	local function json(v, out)
		local t = type(v)
		if t=='table' then
			local n = #v
			local isArray = n>0
			if isArray then
				for k in pairs(v) do
					if type(k)~='number' or k<1 or k>n or k%1~=0 then isArray = false; break end
				end
			end
			if isArray then
				out[#out+1] = '['
				for i=1,n do
					if i>1 then out[#out+1] = ',' end
					json(v[i], out)
				end
				out[#out+1] = ']'
			else
				out[#out+1] = '{'
				local first = true
				for k, x in pairs(v) do
					if type(x)~='function' then
						if not first then out[#out+1] = ',' end
						first = false
						json(tostring(k), out)
						out[#out+1] = ':'
						json(x, out)
					end
				end
				out[#out+1] = '}'
			end
		elseif t=='string' then
			out[#out+1] = '"' .. v:gsub('[%c"\\]', function(c)
				return c=='"' and '\\"' or c=='\\' and '\\\\' or format('\\u%04x', c:byte())
			end) .. '"'
		elseif t=='number' or t=='boolean' then
			out[#out+1] = tostring(v)
		else
			out[#out+1] = 'null'
		end
		return out
	end
	FarmLog.ToJSON = function(v) return table.concat(json(v, {})) end

	local frame, editBox
	local function ShowText(title, text)
		if not frame then
			frame = CreateFrame("Frame", "KiwiFarmExportFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate")
			frame:SetSize(560, 380)
			frame:SetPoint("CENTER")
			frame:SetFrameStrata("DIALOG")
			if frame.SetBackdrop then
				frame:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
					edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", tile = true, tileSize = 32, edgeSize = 32,
					insets = { left = 8, right = 8, top = 8, bottom = 8 } })
			end
			frame:EnableMouse(true)
			frame:SetMovable(true)
			frame:RegisterForDrag("LeftButton")
			frame:SetScript("OnDragStart", frame.StartMoving)
			frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
			frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
			frame.title:SetPoint("TOP", 0, -16)
			local scroll = CreateFrame("ScrollFrame", "KiwiFarmExportScroll", frame, "UIPanelScrollFrameTemplate")
			scroll:SetPoint("TOPLEFT", 18, -40)
			scroll:SetPoint("BOTTOMRIGHT", -36, 46)
			editBox = CreateFrame("EditBox", nil, scroll)
			editBox:SetMultiLine(true)
			editBox:SetFontObject(ChatFontNormal)
			editBox:SetWidth(500)
			editBox:SetAutoFocus(false)
			editBox:SetMaxLetters(0)
			editBox:SetScript("OnEscapePressed", function() frame:Hide() end)
			scroll:SetScrollChild(editBox)
			local close = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
			close:SetSize(100, 22)
			close:SetPoint("BOTTOM", 0, 16)
			close:SetText(CLOSE or "Close")
			close:SetScript("OnClick", function() frame:Hide() end)
			tinsert(UISpecialFrames, "KiwiFarmExportFrame")
		end
		frame.title:SetText(title)
		editBox:SetText((text:gsub("|", "||")))
		frame:Show()
		editBox:SetFocus()
		editBox:HighlightText()
	end

	-- /kfarm export [n|open]
	function FarmLog.Export(arg)
		local history, list = config.history or {}, {}
		if arg=='open' then
			if config.curLog then list[1] = config.curLog end
		else
			local n = math.max(1, tonumber(arg) or 1)
			for i=math.max(1, #history-n+1), #history do list[#list+1] = history[i] end
			if #list==0 and config.curLog then list[1] = config.curLog end
		end
		if #list==0 then
			print("|cFF7FFF72KiwiFarm|r nothing to export: no farm sessions saved yet.")
			return
		end
		if arg~='open' and config.curLog then
			print("|cFF7FFF72KiwiFarm|r |cFFff8000a session is still open and is not in this export.|r |cFFffff00/kfarm finish|r first, or |cFFffff00/kfarm export open|r for it.")
		end
		local text = "KFX1 " .. FarmLog.ToJSON({ char = charKey, exported = time(), sessions = list, deStats = config.deStats })
		ShowText(format("KiwiFarm export (%d session%s): Ctrl+A, Ctrl+C, then paste into chat", #list, #list>1 and "s" or ""), text)
	end
end

-- farm log: auto-finish after idle, logout and login reminders ----------------------------
do
	local DEFAULT_IDLE = 20 -- minutes
	function FarmLog.IdleMinutes()
		local m = config.idleFinish
		if m==nil then m = DEFAULT_IDLE end
		return m
	end
	-- returns seconds of idle time to cut if the session should auto-finish now
	function FarmLog.IdleCheck()
		local minutes = FarmLog.IdleMinutes()
		if minutes>0 and session.startTime and config.curLog then
			local last = math.max(FarmLog.lastActivity or 0, session.startTime)
			local idle = time() - last
			if idle >= minutes*60 then return idle end
		end
	end
	function FarmLog.LogoutWarn()
		if session.startTime then
			print("|cFF7FFF72KiwiFarm|r |cFFff8000a farm session is still open.|r Type |cFFffff00/kfarm finish|r before logging out, or it stays open (paused) until next time.")
		end
	end
	function FarmLog.LoginReminder()
		if config.curLog and not session.startTime then
			print( format("|cFF7FFF72KiwiFarm|r |cFFff8000unfinished farm session from %s.|r |cFFffff00/kfarm finish|r to save it, or |cFFffff00/kfarm start|r to continue it.",
				date("%m/%d %H:%M", config.curLog.start)) )
		end
		local p = KiwiFarmPrices
		if p and p.updated and time()-p.updated > 7*86400 then
			print( format("|cFF7FFF72KiwiFarm|r AH price file is %d days old: re-run scripts/kiwifarm_prices.py.", (time()-p.updated)/86400) )
		end
	end
end

-- ============================================================================
-- Disenchant or sell? (added in 2.26-ah5; hooks, placement and /kfarm de check in 2.26-ah6; Auctionator prices in 2.26-ah8)
-- A tooltip line on green, blue and epic armor and weapons: the most likely disenchant result's value,
-- vendor price, the item's own Horde AH price, and which of the three pays most. Every
-- AH price (the materials' and the item's) comes from Prices.lua (KiwiFarmPrices).
-- /kfarm de lists the bag items worth disenchanting. The functions hang off FarmLog
-- to keep the main chunk's locals down.
-- ============================================================================
do
	-- DE (the disenchant tables) and MAT_NAMES (material names for when the client hasn't cached
	-- them yet) are built in a function, so the 24 material IDs below don't count toward the
	-- main chunk's 200-locals limit.
	local DE, MAT_NAMES = (function()
		-- Enchanting materials by item ID (the same 24 IDs IsEnchantingMat knows).
		local STRANGE, SOUL, VISION, DREAM, ILLUSION = 10940, 11083, 11137, 11176, 16204 -- dust
		local LMAGIC, GMAGIC, LASTRAL, GASTRAL = 10938, 10939, 10998, 11082               -- essences
		local LMYSTIC, GMYSTIC, LNETHER, GNETHER, LETERNAL, GETERNAL = 11134, 11135, 11174, 11175, 16202, 16203
		local SGLIM, LGLIM, SGLOW, LGLOW = 10978, 11084, 11138, 11139                     -- shards
		local SRAD, LRAD, SBRIL, LBRIL, NEXUS = 11177, 11178, 14343, 14344, 20725

		-- DISENCHANT TABLES: easy to fix here.
		-- DE[quality] is a list of item-level tiers. Each tier is
		--   { highest item level of the tier, a = armor results, w = weapon results (nil: same as a) }
		-- and each result is { material item ID, chance, min quantity, max quantity }.
		-- The row values the highest-chance result at the mean of min and max. Items above the last tier use it.
		return {
			-- Uncommon (green). Source: the Classic "Disenchanting tables" page on warcraft.wiki.gg
			-- (Wowpedia), checked 2026-12-15. Armor gives mostly dust, weapons mostly essence.
			[2] = { min = 5, -- nothing below item level 5 can be disenchanted
				{ 15, a = { {STRANGE,.80,1,2}, {LMAGIC,.20,1,2} },
				      w = { {STRANGE,.20,1,2}, {LMAGIC,.80,1,2} } },
				{ 20, a = { {STRANGE,.75,2,3}, {GMAGIC,.20,1,2}, {SGLIM,.05,1,1} },
				      w = { {STRANGE,.20,2,3}, {GMAGIC,.75,1,2}, {SGLIM,.05,1,1} } },
				{ 25, a = { {STRANGE,.75,4,6}, {LASTRAL,.15,1,2}, {SGLIM,.10,1,1} },
				      w = { {STRANGE,.15,4,6}, {LASTRAL,.75,1,2}, {SGLIM,.10,1,1} } },
				{ 30, a = { {SOUL,.75,1,2}, {GASTRAL,.20,1,2}, {LGLIM,.05,1,1} },
				      w = { {SOUL,.20,1,2}, {GASTRAL,.75,1,2}, {LGLIM,.05,1,1} } },
				{ 35, a = { {SOUL,.75,2,5}, {LMYSTIC,.20,1,2}, {SGLOW,.05,1,1} },
				      w = { {SOUL,.20,2,5}, {LMYSTIC,.75,1,2}, {SGLOW,.05,1,1} } },
				{ 40, a = { {VISION,.75,1,2}, {GMYSTIC,.20,1,2}, {LGLOW,.05,1,1} },
				      w = { {VISION,.20,1,2}, {GMYSTIC,.75,1,2}, {LGLOW,.05,1,1} } },
				{ 45, a = { {VISION,.75,2,5}, {LNETHER,.20,1,2}, {SRAD,.05,1,1} },
				      w = { {VISION,.20,2,5}, {LNETHER,.75,1,2}, {SRAD,.05,1,1} } },
				{ 50, a = { {DREAM,.75,1,2}, {GNETHER,.20,1,2}, {LRAD,.05,1,1} },
				      w = { {DREAM,.20,1,2}, {GNETHER,.75,1,2}, {LRAD,.05,1,1} } },
				{ 55, a = { {DREAM,.75,2,5}, {LETERNAL,.20,1,2}, {SBRIL,.05,1,1} },
				      w = { {DREAM,.22,2,5}, {LETERNAL,.75,1,2}, {SBRIL,.03,1,1} } },
				{ 60, a = { {ILLUSION,.75,1,2}, {GETERNAL,.20,1,2}, {LBRIL,.05,1,1} },
				      w = { {ILLUSION,.22,1,2}, {GETERNAL,.75,1,2}, {LBRIL,.03,1,1} } },
				{ 65, a = { {ILLUSION,.75,2,5}, {GETERNAL,.20,2,3}, {LBRIL,.05,1,1} },
				      w = { {ILLUSION,.22,2,5}, {GETERNAL,.75,2,3}, {LBRIL,.03,1,1} } },
			},
			-- Rare (blue): one shard. Item levels 41 and up checked on Wowhead Forever's
			-- "disenchanted from" lists (2026-12-11, see scripts/disenchant_cross.py); 25 and
			-- below to 40 from the standard Classic table (warcraft.wiki.gg). Wowhead Forever shows
			-- about 1.3% Nexus Crystal at 56+ (the Classic page says 0.5%); taken here as one
			-- result or the other.
			[3] = { min = 1,
				{ 25, a = { {SGLIM,1,1,1} } },
				{ 30, a = { {LGLIM,1,1,1} } },
				{ 35, a = { {SGLOW,1,1,1} } },
				{ 40, a = { {LGLOW,1,1,1} } },
				{ 45, a = { {SRAD,1,1,1} } },
				{ 50, a = { {LRAD,1,1,1} } },
				{ 55, a = { {SBRIL,1,1,1} } },
				{ 65, a = { {LBRIL,.987,1,1}, {NEXUS,.013,1,1} } },
			},
			-- Epic (purple). Source: the Classic table on warcraft.wiki.gg. Epics below item
			-- level 41 are rare in Classic; they are given the 41-45 result. 61-65: one Nexus
			-- Crystal on Forever, not Classic's 1-2 (Wowhead Forever, Ironfeather Leggings ilvl 61:
			-- 50 of 50 disenchants gave a single Nexus Crystal, checked 2026-12-16).
			[4] = { min = 1,
				{ 45, a = { {SRAD,1,2,4} } },
				{ 50, a = { {LRAD,1,2,4} } },
				{ 55, a = { {SBRIL,1,2,4} } },
				{ 60, a = { {NEXUS,1,1,1} } },
				{ 65, a = { {NEXUS,1,1,1} } },
			},
		}, {
			[STRANGE] = "Strange Dust", [SOUL] = "Soul Dust", [VISION] = "Vision Dust", [DREAM] = "Dream Dust",
			[ILLUSION] = "Illusion Dust", [LMAGIC] = "Lesser Magic Essence", [GMAGIC] = "Greater Magic Essence",
			[LASTRAL] = "Lesser Astral Essence", [GASTRAL] = "Greater Astral Essence",
			[LMYSTIC] = "Lesser Mystic Essence", [GMYSTIC] = "Greater Mystic Essence",
			[LNETHER] = "Lesser Nether Essence", [GNETHER] = "Greater Nether Essence",
			[LETERNAL] = "Lesser Eternal Essence", [GETERNAL] = "Greater Eternal Essence",
			[SGLIM] = "Small Glimmering Shard", [LGLIM] = "Large Glimmering Shard", [SGLOW] = "Small Glowing Shard",
			[LGLOW] = "Large Glowing Shard", [SRAD] = "Small Radiant Shard", [LRAD] = "Large Radiant Shard",
			[SBRIL] = "Small Brilliant Shard", [LBRIL] = "Large Brilliant Shard", [NEXUS] = "Nexus Crystal",
		}
	end)()
	local TIE = 0.95 -- values within 5% of the best count as a tie: Vendor, then AH, then DE
	local DEPOSIT_2H = 0.05 -- Forever AH deposit per 2-hour posting, share of vendor price; refunded on sale

	-- AH prices for the DE line (2.26-ah8) ---------------------------------------
	-- Source order: with the source setting on "auctionator" (the default), Auctionator's
	-- latest scanned min buyout, if Auctionator is loaded, has a price and saw the item at
	-- most maxage days ago (Auctionator itself gives no age past 21 days); it's before the
	-- 5% AH cut, so it's taken x 0.95 to match Prices.lua, which is already net of the cut.
	-- Otherwise Prices.lua. Settings: config.deSource ('auctionator'|'file'), config.deMaxAge.
	local ATR_CUT, DEFAULT_MAXAGE, MAXAGE_CAP = 0.95, 7, 21
	function FarmLog.DESource()
		return config.deSource=='file' and 'file' or 'auctionator'
	end
	-- (2.26-ah12) selling speed: seconds of your time per repost of an expired 2-hour listing, and
	-- what an hour of your time is worth (gold). /kfarm de repost <s>, /kfarm de gph <gold>.
	function FarmLog.DERepostSecs() return config.deRepost or 10 end
	function FarmLog.DETimeGph() return config.deTimeGph or 50 end
	-- time cost (copper) per unit sold of reposting expired listings, from Prices.lua's history:
	-- (postings per sale - 1) x repost seconds at your g/h, shared over the usual listing size.
	-- Also the postings per sale (1 when Prices.lua lists none: it usually sells first time).
	function FarmLog.RepostCost(itemID)
		local posts = KiwiFarmPosts and itemID and KiwiFarmPosts[itemID]
		if not (posts and posts > 1) then return 0, 1 end
		local lot = KiwiFarmLot and KiwiFarmLot[itemID] or 1
		return floor((posts - 1) * FarmLog.DERepostSecs() / 3600 * FarmLog.DETimeGph() * 10000 / lot + 0.5), posts
	end
	function FarmLog.DEMaxAge()
		local m = config.deMaxAge
		if m==nil then m = DEFAULT_MAXAGE end
		return m
	end
	-- Auctionator's v1 API table, or nil if Auctionator isn't loaded (checked on every call:
	-- it may load after KiwiFarm)
	local function AtrAPI()
		local A = _G.Auctionator
		local v1 = type(A)=='table' and type(A.API)=='table' and A.API.v1
		if type(v1)=='table' and v1.GetAuctionPriceByItemID and v1.GetAuctionAgeByItemID then return v1 end
	end
	FarmLog.DEAuctionator = AtrAPI
	-- copper (net of the 5% cut), source ('Atr' or 'file') and age in days (Atr only), or nil
	-- link (optional): look the price up by item link, which finds gear Auctionator stores per item level
	function FarmLog.DEPrice(itemID, link)
		if type(itemID)~='number' then return end
		if FarmLog.DESource()=='auctionator' then
			local v1 = AtrAPI()
			if v1 then -- pcall: Auctionator raises errors (ComposeError) on bad input
				local ok1, price, ok2, age
				if type(link)=='string' and v1.GetAuctionPriceByItemLink and v1.GetAuctionAgeByItemLink then
					ok1, price = pcall(v1.GetAuctionPriceByItemLink, 'KiwiFarm', link)
					ok2, age = pcall(v1.GetAuctionAgeByItemLink, 'KiwiFarm', link)
				else
					ok1, price = pcall(v1.GetAuctionPriceByItemID, 'KiwiFarm', itemID)
					ok2, age = pcall(v1.GetAuctionAgeByItemID, 'KiwiFarm', itemID)
				end
				if ok1 and ok2 and type(price)=='number' and price>0 and type(age)=='number' and age<=FarmLog.DEMaxAge() then
					return floor(price*ATR_CUT+0.5), 'Atr', age
				end
			end
		end
		local p = KiwiFarmPrices and KiwiFarmPrices[itemID]
		if p then return p, 'file' end
	end
	-- /kfarm de source auctionator|file, /kfarm de maxage <days>: set (if given) and print
	function FarmLog.DESettings(key, value)
		value = strlower(strtrim(value or ''))
		if key=='source' then
			if value=='auctionator' or value=='file' then
				config.deSource = value
			elseif value~='' then
				print("|cFF7FFF72KiwiFarm|r usage: /kfarm de source auctionator||file")
			end
		elseif key=='maxage' then
			local d = tonumber(value)
			if d then
				config.deMaxAge = math.min(MAXAGE_CAP, math.max(0, d))
			elseif value~='' then
				print("|cFF7FFF72KiwiFarm|r usage: /kfarm de maxage <days>")
			end
		elseif key=='repost' or key=='gph' then
			local n = tonumber(value)
			if n and n >= 0 then
				if key=='repost' then config.deRepost = n else config.deTimeGph = n end
			elseif value~='' then
				print("|cFF7FFF72KiwiFarm|r usage: /kfarm de repost <seconds> or /kfarm de gph <gold per hour>")
			end
		elseif key=='tag' then
			if value=='on' or value=='off' then
				config.deTag = (value=='on') or nil
			elseif value~='' then
				print("|cFF7FFF72KiwiFarm|r usage: /kfarm de tag on||off")
			end
		end
		print( format("|cFF7FFF72KiwiFarm|r DE prices: source %s (Auctionator %s), max age %s days (Auctionator keeps ages up to %d), source tag on the row %s. Selling speed: %s s per repost, your time at %s g/h.",
			FarmLog.DESource(), AtrAPI() and "detected" or "not detected", tostring(FarmLog.DEMaxAge()), MAXAGE_CAP,
			config.deTag and "on" or "off", tostring(FarmLog.DERepostSecs()), tostring(FarmLog.DETimeGph())) )
	end

	-- (2.26-ah14) disenchant value in copper: the most likely result's mean quantity x its AH price;
	-- false (never a lower bound); the materials { {id, chance, qty, price, source, age} }; the
	-- weighted average over every result (chance x mean quantity x AH price, for /kfarm de check);
	-- and true when a rarer result had no price and counted as 0 in that average. nil and the
	-- reason if not disenchantable or the most likely result has no price.
	function FarmLog.DisenchantValue(quality, ilvl, isWeapon)
		local tiers = DE[quality]
		if not (tiers and ilvl and ilvl >= tiers.min) then
			return nil, format("no DE tier (quality %s, item level %s)", tostring(quality), tostring(ilvl))
		end
		local tier = tiers[#tiers]
		for i=1,#tiers do
			if ilvl <= tiers[i][1] then tier = tiers[i]; break end
		end
		-- (2.26-ah10) the weighted average: each result counts at its chance, so a 1.3% Nexus Crystal
		-- adds 1.3% of its price, not all of it. Ranges use the mean quantity.
		local mats, likely, value, partial = {}, nil, 0, false
		for _, r in ipairs( isWeapon and tier.w or tier.a ) do
			local qty = (r[3]+r[4]) / 2
			local p, src, age = FarmLog.DEPrice(r[1])
			-- (2.26-ah12) a material that sells slowly is worth less: its reposting time comes off
			if p then p = max(p - FarmLog.RepostCost(r[1]), 0) end
			mats[#mats+1] = { id = r[1], chance = r[2], min = r[3], max = r[4], qty = qty, price = p, source = src, age = age }
			if not likely or r[2] > likely.chance then likely = mats[#mats] end
			if p then value = value + r[2] * qty * p else partial = true end
		end
		-- (2.26-ah14) the row shows the most likely result's value: what you'd usually get. The
		-- weighted average (and whether it's a lower bound) is returned too, for /kfarm de check.
		if likely and likely.price then
			return floor(likely.qty * likely.price + 0.5), false, mats, floor(value + 0.5), partial
		end
		if likely then
			return nil, format("no AH price for the most likely result (%s): no Auctionator scan within maxage and not in Prices.lua", MAT_NAMES[likely.id] or tostring(likely.id))
		end
		return nil, (KiwiFarmPrices or AtrAPI()) and "no priced material (Auctionator or Prices.lua)" or "no priced material: no Auctionator and no Prices.lua"
	end

	-- source tag for the line: 'Atr' (with the oldest age if > 0 days), 'file' or 'mix'
	local function SourceTag(r)
		local atr, file, age = 0, 0, 0
		local function add(src, a)
			if src=='Atr' then atr, age = atr + 1, max(age, a or 0) elseif src=='file' then file = file + 1 end
		end
		-- (2.26-ah14) only the most likely material: the row's value uses no other material's price
		local likely
		for _, m in ipairs(r.mats) do
			if not likely or m.chance > likely.chance then likely = m end
		end
		if likely then add(likely.source, likely.age) end
		if r.ah then add(r.ahSource, r.ahAge) end
		if atr>0 and file>0 then return 'mix' end
		if atr>0 then return age>=1 and format("Atr %dd", floor(age)) or 'Atr' end
		return 'file'
	end

	-- { de, partial, vendor, ah, verdict } for an item link, or nil and the reason (not
	-- disenchantable, not cached yet, or no data). bound: the item is known to be soulbound.
	local function Evaluate(link, bound)
		if type(link)~='string' then return nil, "no item link" end
		if issecretvalue(link) then return nil, "the item link is a secret value" end
		local _, _, quality, ilvl, _, _, _, _, _, _, vendor, classID, _, bindType = GetItemInfo(link)
		if not quality then return nil, "not cached (GetItemInfo returned nil): hover the item again" end
		if classID==nil and GetItemInfoInstant then classID = select(6, GetItemInfoInstant(link)) end
		if not (classID==2 or classID==4) then -- 2 weapon, 4 armor
			return nil, format("wrong class: classID %s is not armor (4) or weapon (2)", tostring(classID))
		end
		if not (quality>=2 and quality<=4) then
			return nil, format("wrong quality: %s is not green, blue or epic (2-4)", tostring(quality))
		end
		local de, partial, mats, avg, avgPartial = FarmLog.DisenchantValue(quality, ilvl, classID==2)
		if not de then return nil, partial end -- partial holds the reason here
		local ah, ahSource, ahAge, deposit, repost, sellChance
		vendor = vendor or 0
		if not bound and bindType~=1 and bindType~=4 then -- 1: bind on pickup, 4: quest item
			local id = tonumber(strmatch(link, "item:(%d+)"))
			ah, ahSource, ahAge = FarmLog.DEPrice( id, link )
			-- (2.26-ah12) 2-hour deposits lost on postings that expire before one sells. Forever:
			-- 5% of the vendor price per posting, refunded on sale (in-game sale mail, 2026-12-16).
			-- Postings per sale come from Prices.lua (KiwiFarmPosts); none listed: sells first time.
			-- Disenchant materials sell for a 1c vendor price, so their deposit is ~0.
			local posts
			repost, posts = FarmLog.RepostCost(id)
			if ah and posts > 1 then
				deposit = floor(DEPOSIT_2H * vendor * (posts - 1) + 0.5)
				-- the slower it sells, the more deposits and reposting time it costs, so speed
				-- weighs on the verdict: sell the item, or disenchant it into faster-selling mats
				ah = ah - deposit - repost
				sellChance = 1 / posts
			end
		end
		local best = max(de, vendor, ah or 0)
		local verdict
		if vendor >= best*TIE then
			verdict = 'Vendor'
		elseif ah and ah >= best*TIE then
			verdict = 'Sell on AH'
		else
			verdict = 'Disenchant'
		end
		local r = { de = de, partial = partial, avg = avg, avgPartial = avgPartial, vendor = vendor, ah = ah, verdict = verdict,
			mats = mats, ahSource = ahSource, ahAge = ahAge, deposit = deposit, repost = repost,
			sellChance = sellChance }
		r.tag = SourceTag(r)
		return r
	end
	FarmLog.DisenchantEvaluate = Evaluate

	local function Gold(c)
		return c>=100 and format("%.2fg", c/10000) or format("%dc", c)
	end

	-- the tier's single most likely result, with its quantity: "1-2 Illusion Dust", "Nexus Crystal"
	local function LikelyResult(mats)
		local best
		for _, m in ipairs(mats) do
			if not best or m.chance > best.chance then best = m end
		end
		if not best then return "?" end
		local name = GetItemInfo(best.id)
		if type(name)~='string' or issecretvalue(name) then name = MAT_NAMES[best.id] or tostring(best.id) end
		if best.min==best.max then
			return best.min==1 and name or format("%d %s", best.min, name)
		end
		return format("%d-%d %s", best.min, best.max, name)
	end
	-- money with coin icons, like the game's and Auctionator's tooltip lines; plain text fallback
	local function Coins(c)
		local fn = GetMoneyString or GetCoinTextureString
		if fn then
			local ok, s = pcall(fn, c)
			if ok and type(s)=='string' and s~='' then return s end
		end
		return Gold(c)
	end

	-- The tooltip row (2.26-ah8), one AddDoubleLine styled like Auctionator's rows:
	--   left  "Disenchant (Large Brilliant Shard)": green when disenchanting is the best option
	--         by the verdict rule, grey when vendor or AH pays more; "[Atr]" etc. with /kfarm de tag on
	--   right the most likely result's value with coin icons (2.26-ah14; /kfarm de check also shows the average)
	-- The left text always starts with one of the two ROW_MARKS: that's how the row is found
	-- again (dedupe).
	local COLOR_DE, COLOR_NOT_DE = "|cFF1EFF00", "|cFF9D9D9D"
	local ROW_MARKS = { COLOR_DE .. "Disenchant (", COLOR_NOT_DE .. "Disenchant (" }
	-- (2.26-ah11) rows are cached for a few seconds per item link: the AH and bag tooltips refresh
	-- many times a second, and each evaluation calls Auctionator for every material.
	local ROW_TTL, rowCache, rowCacheSize = 5, {}, 0
	local Now = GetTime or time
	function FarmLog.DisenchantRow(link)
		local key = link .. "#" .. tostring(config.deSource) .. "#" .. tostring(config.deMaxAge) .. "#" .. tostring(config.deTag)
			.. "#" .. tostring(config.deRepost) .. "#" .. tostring(config.deTimeGph)
		local c = rowCache[key]
		local now = Now()
		if c and now - c.t < ROW_TTL then return c.left, c.right end
		local r = Evaluate(link)
		local left, right
		if r then
			left = format("%sDisenchant (%s)|r%s", r.verdict=='Disenchant' and COLOR_DE or COLOR_NOT_DE,
				LikelyResult(r.mats), config.deTag and format(" |cFF999999[%s]|r", r.tag) or "")
			right = (r.partial and ">= " or "") .. Coins(r.de)
		end
		if rowCacheSize > 500 then wipe(rowCache); rowCacheSize = 0 end
		if not c then rowCacheSize = rowCacheSize + 1 end
		rowCache[key] = { t = now, left = left, right = right }
		return left, right
	end
	function FarmLog.DisenchantCacheClear() wipe(rowCache); rowCacheSize = 0 end

	-- Tooltip hooks -------------------------------------------------------------
	-- Two paths are registered, because a client may have either or both and may not run
	-- one of them for bag items: the TooltipDataProcessor item post-call, and the
	-- OnTooltipSetItem script of each tooltip below. Dedupe: before adding, the tooltip's
	-- lines are scanned for our row (ROW_MARKS), so a second path, a repeated call, or a
	-- bag tooltip refreshing itself (it rebuilds every few frames) never adds it twice.
	-- Placement under "Sell Price": that line is a money frame added by SetTooltipMoney.
	-- If the item has a sell price and the tooltip shows no money frame yet, the line waits
	-- (pending) and is added by our SetTooltipMoney post-hook, in the same frame, right after
	-- the money line. A C_Timer.After(0) fallback adds it next frame if no money line ever
	-- comes (as long as the tooltip still shows the same item).
	local TOOLTIPS = { "GameTooltip", "ItemRefTooltip", "ShoppingTooltip1", "ShoppingTooltip2" }
	local decorated = {} -- [tooltip] = true for the tooltips we add the line to
	local pending = {}   -- [tooltip] = item link whose DE line waits for the Sell Price line
	local hookInfo = {}  -- descriptions of the registered hook paths, for /kfarm de check
	local errorShown, lastError
	local function Safe(fn, ...)
		local ok, err = pcall(fn, ...)
		if not ok then
			lastError = tostring(err)
			if not errorShown then -- once per session
				errorShown = true
				print("|cFF7FFF72KiwiFarm|r disenchant tooltip error (shown once per session, /kfarm de check repeats it): " .. lastError)
			end
		end
	end
	local function TooltipLink(tooltip)
		local _, link = tooltip:GetItem()
		if type(link)=='string' and not issecretvalue(link) then return link end
	end
	local function HasLine(tooltip)
		local name = tooltip:GetName()
		if not name then return false end
		for i=1,(tooltip:NumLines() or 0) do
			local fs = _G[name.."TextLeft"..i]
			local text = fs and fs:GetText()
			if type(text)=='string' and not issecretvalue(text)
				and (strfind(text, ROW_MARKS[1], 1, true)==1 or strfind(text, ROW_MARKS[2], 1, true)==1) then
				return true
			end
		end
		return false
	end
	-- true if the tooltip already shows its Sell Price line. shownMoneyFrames alone isn't
	-- enough: on Forever (2.26-ah6) bag tooltips that refresh themselves had the Sell Price
	-- line but no flag, so the DE line waited a frame on every refresh and the tooltip jittered.
	local function HasMoney(tooltip)
		if tooltip.shownMoneyFrames then return true end
		local name = tooltip:GetName()
		if not name then return false end
		local mf = _G[name.."MoneyFrame1"]
		if mf and mf.IsShown and mf:IsShown() then return true end
		local label = type(SELL_PRICE)=='string' and SELL_PRICE or "Sell Price"
		for i=1,(tooltip:NumLines() or 0) do
			local fs = _G[name.."TextLeft"..i]
			local text = fs and fs:GetText()
			if type(text)=='string' and not issecretvalue(text) and strfind(text, label, 1, true)==1 then
				return true
			end
		end
		return false
	end
	local lastShown = {} -- [tooltip] = link that last got a DE line, until the tooltip hides
	-- (2.26-ah11) [tooltip] = link whose tooltip showed no Sell Price line (AH browse tooltips):
	-- its refreshes add the line at once instead of waiting a frame for a money line that never
	-- comes, which made the AH tooltip jump on every refresh
	local noMoney = {}
	local moneyHooked = false -- true once our SetTooltipMoney post-hook is registered
	local function AddDE(tooltip, link)
		pending[tooltip] = nil
		if HasLine(tooltip) then return end
		local left, right = FarmLog.DisenchantRow(link)
		if left then
			tooltip:AddDoubleLine(left, right, 1, 1, 1, 1, 1, 1)
			tooltip:Show()
			lastShown[tooltip] = link
		end
	end
	local function Deferred(tooltip, link) -- C_Timer fallback: no Sell Price line came
		if pending[tooltip]==link and tooltip:IsShown() and TooltipLink(tooltip)==link then
			noMoney[tooltip] = link
			AddDE(tooltip, link)
		end
	end
	local function Handle(tooltip)
		if not decorated[tooltip] then return end
		local link = TooltipLink(tooltip)
		if not link or pending[tooltip]==link or HasLine(tooltip) then return end
		local sell = select(11, GetItemInfo(link))
		-- Wait for Sell Price only when no money line shows yet. A refresh of the same item (bags
		-- do this every second or so) waits too if our SetTooltipMoney post-hook is in: that hook
		-- adds the line in the same call, right under Sell Price, so it never drops out for a
		-- frame. Without the hook, a refresh gets the line at once (it can't be placed anyway).
		local refresh = lastShown[tooltip]==link
		if type(sell)=='number' and sell>0 and not HasMoney(tooltip) and (moneyHooked or not refresh)
			and noMoney[tooltip]~=link then
			pending[tooltip] = link -- the Sell Price line isn't there yet: wait for it
			if C_Timer and C_Timer.After then
				C_Timer.After(0, function() Safe(Deferred, tooltip, link) end)
			end
		else
			AddDE(tooltip, link)
		end
	end
	local function MoneyAdded(tooltip) -- after SetTooltipMoney: the Sell Price line is in
		local link = pending[tooltip]
		if link and TooltipLink(tooltip)==link then
			AddDE(tooltip, link)
		else
			pending[tooltip] = nil
		end
	end
	local function OnItem(tooltip) Safe(Handle, tooltip) end
	local function OnCleared(tooltip) pending[tooltip] = nil end
	local function OnHidden(tooltip) pending[tooltip], lastShown[tooltip], noMoney[tooltip] = nil, nil, nil end

	function FarmLog.TooltipInit()
		if FarmLog.tooltipHooked then return end
		FarmLog.tooltipHooked = true
		local names, cleared = {}, {}
		for _, name in ipairs(TOOLTIPS) do
			local tt = _G[name]
			if type(tt)=='table' and tt.HookScript and tt.HasScript and tt.GetItem then
				decorated[tt] = true
				if tt:HasScript("OnTooltipSetItem") then
					tt:HookScript("OnTooltipSetItem", OnItem)
					names[#names+1] = name
				end
				if tt:HasScript("OnTooltipCleared") then
					tt:HookScript("OnTooltipCleared", OnCleared)
					cleared[#cleared+1] = name
				end
				tt:HookScript("OnHide", OnHidden)
			end
		end
		if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item then
			TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, OnItem)
			hookInfo[#hookInfo+1] = "TooltipDataProcessor item post-call"
		end
		if #names>0 then hookInfo[#hookInfo+1] = "OnTooltipSetItem on " .. table.concat(names, ", ") end
		if #cleared>0 then hookInfo[#hookInfo+1] = "OnTooltipCleared on " .. table.concat(cleared, ", ") end
		if SetTooltipMoney and hooksecurefunc then
			hooksecurefunc("SetTooltipMoney", function(frame) if pending[frame] then Safe(MoneyAdded, frame) end end)
			moneyHooked = true
			hookInfo[#hookInfo+1] = "SetTooltipMoney (places the line under Sell Price)"
		end
	end

	-- /kfarm de check [link]: hook paths, and why an item gets (or doesn't get) a DE line
	function FarmLog.DisenchantCheck(args)
		local P = "|cFF7FFF72KiwiFarm|r "
		print( P .. "version " .. tostring(versionStr) .. ", Prices.lua " ..
			(KiwiFarmPrices and date("%Y-%m-%d", KiwiFarmPrices.updated or 0) or "not loaded") )
		print( P .. "DE tooltip hooks: " .. (#hookInfo>0 and table.concat(hookInfo, "; ") or "none registered") )
		if not (C_Timer and C_Timer.After) then print( P .. "no C_Timer.After: no next-frame fallback for the Sell Price wait." ) end
		if lastError then print( P .. "last tooltip error: " .. lastError ) end
		print( format("%sDE prices: source %s, max age %s days, Auctionator %s.", P, FarmLog.DESource(),
			tostring(FarmLog.DEMaxAge()), AtrAPI() and "detected" or "not detected") )
		local link, from = args and strmatch(args, "(item:[%-%d:]+)"), "the link given"
		local tt = GameTooltip
		if not link and type(tt)=='table' and tt.IsShown and tt:IsShown() and tt.GetItem then
			local _, l = tt:GetItem()
			if l~=nil and issecretvalue(l) then
				print( P .. "the item under the mouse has a secret link: the line can't be shown for it." )
				return
			end
			link, from = l, "the item under the mouse"
		end
		if not link then
			print( P .. "no item: hover an item while typing the command, or add a link: /kfarm de check [item link]" )
			return
		end
		local name, _, quality, ilvl, _, _, _, _, _, _, sellPrice, classID, subClassID, bindType = GetItemInfo(link)
		print( format("%s%s: %s, quality %s, ilvl %s, classID %s, subclassID %s, bindType %s, sellPrice %s", P, from,
			tostring(name), tostring(quality), tostring(ilvl), tostring(classID), tostring(subClassID),
			tostring(bindType), tostring(sellPrice)) )
		local r, why = Evaluate(link)
		if r then
			-- (2.26-ah14) the weighted average too, when there's more than one possible result
			local avgText = (#r.mats > 1 and r.avg) and format(" (average over every result %s%d)", r.avgPartial and ">=" or "~", r.avg) or ""
			print( format("%sDE %s%d%s, vendor %d, AH %s (copper)%s -> best: %s. Row: %s", P,
				r.partial and ">=" or "~", r.de, avgText, r.vendor, r.ah and tostring(r.ah) or "none",
				r.deposit and format(", after %d lost deposits and %d reposting time (sells on %d%% of 2-hour postings)",
					r.deposit, r.repost or 0, floor(r.sellChance * 100 + 0.5)) or "",
				r.verdict, (FarmLog.DisenchantCacheClear() or table.concat({FarmLog.DisenchantRow(link)}, " || "))) )
			local function src(p, s, a)
				if not p then return "no price" end
				return format("%d (%s%s)", p, s, (s=='Atr' and a) and format(", %s days old", tostring(a)) or "")
			end
			for _, m in ipairs(r.mats) do
				print( format("%s  %s: %d%% x %.1f, %s", P, tostring(GetItemInfo(m.id) or m.id), floor(m.chance*100+0.5), m.qty,
					src(m.price, m.source, m.age)) )
			end
			print( format("%s  item AH price: %s", P, (bindType==1 or bindType==4) and "none (bound)" or src(r.ah, r.ahSource, r.ahAge)) )
			if from=="the item under the mouse" then
				print( P .. "this tooltip " .. (HasLine(tt) and "has" or "does NOT have") .. " the DE line" ..
					(HasMoney(tt) and ", and shows a money line" or ", and no money line") .. "." )
			end
		else
			print( P .. "no DE line: " .. tostring(why) )
		end
	end

	-- /kfarm de: bag items where disenchanting beats both vendor and AH, with the gain
	function FarmLog.DisenchantList()
		local NumSlots = C_Container and C_Container.GetContainerNumSlots or GetContainerNumSlots
		local SlotLink = C_Container and C_Container.GetContainerItemLink or GetContainerItemLink
		local SlotInfo = C_Container and C_Container.GetContainerItemInfo or GetContainerItemInfo
		local n, total = 0, 0
		print("|cFF7FFF72KiwiFarm|r bag items worth disenchanting (AH prices from Auctionator or Prices.lua, see /kfarm de check):")
		if NumSlots and SlotLink then
			for bag=0,(NUM_BAG_SLOTS or 4) do
				for slot=1,(NumSlots(bag) or 0) do
					local link = SlotLink(bag, slot)
					local info = link and SlotInfo and SlotInfo(bag, slot)
					local bound = type(info)=='table' and info.isBound or nil
					local ok, r = pcall(Evaluate, link, bound)
					if ok and r and r.verdict=='Disenchant' then
						local gain = r.de - max(r.vendor, r.ah or 0)
						n, total = n + 1, total + gain
						print( format("  %s  DE %s%s, %s more than %s", link, r.partial and ">=" or "~", Gold(r.de),
							Gold(gain), (r.ah and r.ah>r.vendor) and "AH" or "vendor") )
					end
				end
			end
		end
		print( n>0 and format("  %d items, %s more in all.", n, Gold(total))
			or "  none. (Items the client hasn't cached yet are skipped: hover them and try again.)" )
	end
end

-- adjust the money stats of a looted item whose price was changed by the user.
local function AdjustLootedItemMoneyStats(itemLink)
	local data = session.lootedItems[itemLink]
	if data then
		local money, quantity = data[1], data[2]
		local newPrice, quality = GetItemPrice(itemLink)
		if newPrice then
			local newMoney = newPrice * quantity
			local moneyDiff = newMoney - money
			if moneyDiff ~= 0 then
				session.lootedItems[itemLink] = { money+moneyDiff, quantity }
				session.moneyItems = math.max(0, session.moneyItems + moneyDiff)
				session.moneyByQuality[quality] = math.max(0, session.moneyByQuality[quality] + moneyDiff)
				RefreshText()
			end
		end
	end
end

-- session start
local function SessionStart(refresh)
	if not session.startTime or refresh then
		session.startTime = session.startTime or time()
		session.endTime = nil
		FarmLog.Start()
		addon:RegisterEvent("CHAT_MSG_LOOT")
		addon:RegisterEvent("CHAT_MSG_MONEY")
		addon:RegisterEvent("QUEST_TURNED_IN")
		RefreshText()
	end
end

-- session stop
local function SessionStop(at) -- at: optional stop time (idle auto-finish)
	if session.startTime then
		local curTime = at or time()
		FarmLog.Pause(curTime)
		session.duration = (session.duration or 0) + (curTime - (session.startTime or curTime))
		session.startTime = nil
		session.endTime = curTime
		addon:UnregisterEvent("CHAT_MSG_LOOT")
		addon:UnregisterEvent("CHAT_MSG_MONEY")
		addon:UnregisterEvent("QUEST_TURNED_IN")
		return curTime
	end
	return session.endTime or time()
end

-- session finish
local function SessionFinish(idleCut) -- idleCut: seconds of idle time to leave out (auto-finish)
	if type(idleCut)~='number' then idleCut = nil end
	if session.startTime or session.duration then
		local curTime     = SessionStop(idleCut and time() - idleCut)
		local zoneName    = session.zoneName
		FarmLog.Finish(session.duration, zoneName)
		session.endTime   = nil
		session.zoneName  = nil
		if session.moneyCash>0 or session.moneyItems>0 or session.moneyQuests>0 or session.countItems>0 or session.countMobs>0 then
			AddDB(config.total, session, collect.total)
			AddDB(GetDailyDB(curTime), session, collect.daily)
			AddDB(GetZoneDB(zoneName), session, collect.zone)
		end
		InitDB(session, DEFDATA,  true)
		session.duration = nil
		timeLootedItems = curTime
		RefreshText()
	end
end

-- toggle start/stop session
local function SessionTogglePause()
	if session.startTime then
		SessionStop()
	else
		SessionStart()
	end
end

-- toggle start/finish session
local function SessionToggleFinish()
	if session.startTime then
		SessionFinish()
	else
		SessionStart()
	end
end

-- remove all stats data
local function StatsWipeAll(confirm)
	if confirm then
		addon:ConfirmDialog( L["Are you sure you want wipe all statistics ?"], StatsWipeAll )
		return
	end
	SessionFinish()
	wipe(config.zone)
	wipe(config.daily)
	InitDB(config.total, DEFDATA, true)
end

-- leveling reset xp info
local function LevelingReset()
	leveling.startTime  = time()-1
	leveling.duration   = nil
	leveling.xpMaxXP    = UnitXPMax('player')
	leveling.xpLastXP   = UnitXP('player')
	leveling.xpFromXP   = leveling.xpLastXP
	leveling.xpLastPull = nil
end

-- leveling continue
local function LevelingContinue()
	leveling.startTime = time()-1
end

-- leveling stop/pause
local function LevelingStop()
	if isPlayerLeveling then
		local curTime = time()
		leveling.duration = (leveling.duration or 0) + (curTime - (leveling.startTime or curTime))
		leveling.startTime = nil
	end
end

-- leveling init
local function LevelingInit()
	if isPlayerLeveling then -- player not max level ?
		leveling = server.leveling[charKey] or {}
		if not leveling.startTime then
			if leveling.xpLastXP~=UnitXP('player') or leveling.xpMaxXP~=UnitXPMax('player') then
				LevelingReset()
			else
				LevelingContinue()
			end
		end
	end
	server.leveling[charKey] = leveling -- assigning nil if player is at max level
end

-- restore frame strata
local function RestoreStrata()
	addon:SetFrameStrata(config.frameStrata or 'MEDIUM')
end

-- restore main frame position
local function RestorePosition()
	addon:ClearAllPoints()
	addon:SetPoint( config.framePos.anchor, UIParent, 'CENTER', config.framePos.x, config.framePos.y )
end

-- save main frame position
local function SavePosition()
	local p, cx, cy = config.framePos, UIParent:GetCenter() -- we are assuming addon frame scale=1 in calculations
	local x = (p.anchor:find("LEFT")   and addon:GetLeft())   or (p.anchor:find("RIGHT") and addon:GetRight()) or addon:GetLeft()+addon:GetWidth()/2
	local y = (p.anchor:find("BOTTOM") and addon:GetBottom()) or (p.anchor:find("TOP")   and addon:GetTop())   or addon:GetTop() -addon:GetHeight()/2
	p.x, p.y = x-cx, y-cy
end

-- frame visibility (needed to avoid visual glicth when layout is changed)
local function UpdateFrameAlpha()
	addon:SetScript('OnUpdate', nil)
	addon:SetAlpha(1)
end

-- frame sizing
local function UpdateFrameSize()
	addon:SetHeight( textl:GetHeight() + config.frameMargin*2 )
	addon:SetWidth( config.frameWidth or (textl:GetWidth() * 2.3) + config.frameMargin*2 )
	addon:SetScript('OnUpdate', UpdateFrameAlpha)
end

-- change main frame visibility: nil == toggle visibility
local function UpdateFrameVisibility(visible)
	if addon.plugin then return end
	if visible == nil then
		visible = not addon:IsShown()
	end
	addon:SetShown(visible)
	config.visible = visible
end

-- click on any launcher button
local function MinimapButtonMouseClick(button)
	if button == 'RightButton' or addon.plugin then
		addon:ShowMenu()
	else
		UpdateFrameVisibility()
	end
end

-- show tooltip on mouseover launcher button
local function MinimapButtonTooltipShow(tooltip)
	tooltip:AddDoubleLine("KiwiFarm", versionStr)
	if session.startTime or session.duration then
		local total, hourly, cash, quests, items, hh, mm = GetSessionGeneralStats()
		local cc = session.startTime and '|cFF00ff00' or '|cFFff8000'
		local ss = hh>0 and format("%s%dh %dm|r",cc,hh,mm) or format("%s%dm|r",cc,mm)
		tooltip:AddDoubleLine(L["Session:"],    ss, 1,1,1)
		tooltip:AddDoubleLine(L["Gold quests:"], FmtMoney(quests),  1,1,1, 1,1,1)
		tooltip:AddDoubleLine(L["Gold cash:"],  FmtMoney(cash),   1,1,1, 1,1,1)
		tooltip:AddDoubleLine(L["Gold items:"], FmtMoney(items),  1,1,1, 1,1,1)
		tooltip:AddDoubleLine(L["Gold/hour:"],  FmtMoney(hourly), 1,1,1, 1,1,1)
		tooltip:AddDoubleLine(L["Gold total:"], FmtMoney(total),  1,1,1, 1,1,1)
	end
	tooltip:AddLine(L["|cFFff4040Left Click|r toggle visibility\n|cFFff4040Right Click|r open menu"], 0.2, 1, 0.2)
end

local function SetBackground()
	if addon.plugin then return end
	if config.borderTexture then
		addon:SetBackdrop({
			bgFile = "Interface\\Buttons\\WHITE8X8",
			edgeFile = config.borderTexture,
			tile = true, tileSize = 8, edgeSize = 16,
			insets = { left = 4, right = 4, top = 4, bottom = 4 },
		})
		addon:SetBackdropBorderColor( unpack(config.borderColor or COLOR_WHITE) )
	else
		addon:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8" })
	end
	addon:SetBackdropColor( unpack(config.backColor or COLOR_TRANSPARENT) )
end

-- layout main frame
local function LayoutFrame()
	addon:SetAlpha(0)
	-- background
	SetBackground()
	-- text left
	textl:ClearAllPoints()
	textl:SetPoint('TOPLEFT', config.frameMargin, -config.frameMargin)
	textl:SetJustifyH('LEFT')
	textl:SetJustifyV('TOP')
	SetTextFont(textl, config.fontName, config.fontSize, 'OUTLINE')
	PrepareText()
	-- text right
	textr:ClearAllPoints()
	textr:SetPoint('TOPRIGHT', -config.frameMargin, -config.frameMargin)
	textr:SetPoint('TOPLEFT', config.frameMargin, -config.frameMargin)
	textr:SetJustifyH('RIGHT')
	textr:SetJustifyV('TOP')
	SetTextFont(textr, config.fontName, config.fontSize, 'OUTLINE')
	RefreshText()
	-- delayed frame sizing, because textl:GetHeight() returns incorrect height on first login for some fonts.
	addon:SetScript("OnUpdate", UpdateFrameSize)
end

-- ============================================================================
-- events
-- ============================================================================

-- main frame becomes visible
addon:SetScript("OnShow", function(self)
	RefreshText()
end)

-- shift+mouse click to reset instances
addon:SetScript("OnMouseUp", function(self, button)
	if button == 'RightButton' then
		addon:ShowMenu(true)
	elseif button == 'LeftButton' and IsShiftKeyDown() then -- reset instances data
		ResetInstances()
	end
end)

-- track reset instance event
-- in classic the game displays a reset failed message so we assume the reset was sucesfully in this case (github ticket #3).
local PATTERN_RESET = '^'..INSTANCE_RESET_SUCCESS:gsub("([^%w])","%%%1"):gsub('%%%%s','(.+)')..'$'
local PATTERN_RESET_FAILED = '^'..INSTANCE_RESET_FAILED:gsub("([^%w])","%%%1"):gsub('%%%%s','(.+)')..'$'
function addon:CHAT_MSG_SYSTEM(event,msg)
	if canaccessvalue(msg) then
		local zone = strmatch(msg,PATTERN_RESET) or ( VANILA and strmatch(msg,PATTERN_RESET_FAILED) )
		if zone then
			LockAddReset(zone)
			FarmLog.Reset(zone)
			if addon:IsVisible() then
				RefreshText()
			end
			SendMessageToHomeGroup()
		end
	end
end

-- looted items
do
	local loot_patterns = {
		LOOT_ITEM_SELF_MULTIPLE:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)"),
		LOOT_ITEM_PUSHED_SELF_MULTIPLE:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)"),
		LOOT_ITEM_SELF:gsub("%%s", "(.+)"),
		LOOT_ITEM_PUSHED_SELF:gsub("%%s", "(.+)"),
	}
	local function GetItemInfoFromMsg(msg)
		for _,pattern in ipairs(loot_patterns) do
			local itemLink, quantity = strmatch(msg, pattern)
			if itemLink then
				return itemLink, tonumber(quantity) or 1
			end
		end
	end
	function addon:CHAT_MSG_LOOT(event,msg)
		if session.startTime and not canaccessvalue(msg) then
			FarmLog.Skipped('skippedLoot') -- message hidden by the client, item not counted
		elseif session.startTime and FarmLog.Created(msg) then
			-- a crafted item: in the farm log's crafts, not in the loot
		elseif session.startTime then
			local itemLink, quantity = GetItemInfoFromMsg(msg)
			if itemLink then
				FarmLog.Item(itemLink, quantity)
				local price, rarity, itemName = GetItemPrice(itemLink)
				if price and rarity then
					local money = price*quantity
					-- register item looted
					local data = session.lootedItems[itemLink]
					if data then
						data[1] = data[1] + money
						data[2] = data[2] + quantity
					else
						session.lootedItems[itemLink] = { money, quantity }
						timeLootedItems = time()
					end
					-- register item money earned
					session.moneyItems = session.moneyItems + money
					session.moneyByQuality[rarity] = (session.moneyByQuality[rarity] or 0) + money
					-- register counts
					session.countItems = session.countItems + quantity
					session.countByQuality[rarity] = (session.countByQuality[rarity] or 0) + quantity
					-- register zone if necessary
					if not session.zoneName then
						session.zoneName = curZoneName
					end
					-- notifications
					if notify[rarity] then Notify(rarity,   itemLink, quantity, money) end
					if notify.price   then Notify('price',  itemLink, quantity, money) end
					NotifyEnd()
				end
			end
		end
	end
end

-- looted gold
do
	local GOLD_PTN = gsub(_G.GOLD_AMOUNT, "%%d", "(%1+)")
	local SILV_PTN = gsub(_G.SILVER_AMOUNT, "%%d", "(%1+)")
	local COPP_PTN = gsub(_G.COPPER_AMOUNT, "%%d", "(%1+)")
	function addon:CHAT_MSG_MONEY(event,msg)
		if session.startTime and not canaccessvalue(msg) then
			FarmLog.Skipped('skippedMoney') -- message hidden by the client, coin not counted
		elseif session.startTime then
			local g = strmatch(msg, GOLD_PTN) or 0
			local s = strmatch(msg, SILV_PTN) or 0
			local c = strmatch(msg, COPP_PTN) or 0
			local money = g*10000 + s*100 + c
			session.moneyCash = session.moneyCash + money
			FarmLog.Cash(money)
			-- register zone if necessary
			if not session.zoneName then
				session.zoneName = curZoneName
			end
			-- notify
			if notify.money then
				Notify('money', nil, nil, money); NotifyEnd()
			end
		end
	end
end

-- gold awarded in quests
function addon:QUEST_TURNED_IN(event,_,_,money)
	if disabled.quests or issecretvalue(money) then return end
	session.moneyQuests = session.moneyQuests + money
	FarmLog.Quest(money)
	-- register zone if necessary
	if not session.zoneName then
		session.zoneName = curZoneName
	end
	-- notify
	if notify.money then
		Notify('money', nil, nil, money); NotifyEnd()
	end
end

-- combat start
function addon:PLAYER_REGEN_DISABLED()
	FarmLog.CombatStart()
	combatActive = true
	combatPreKills = combatCurKills or combatPreKills
	combatCurKills = nil
	if isPlayerLeveling then
		combatStartXP = UnitXP('player')
	end
end

-- combat end
function addon:PLAYER_REGEN_ENABLED()
	FarmLog.CombatEnd()
	combatActive = nil
	if isPlayerLeveling then
		local pullXP = UnitXP('player') - combatStartXP
		if pullXP>0 then
			leveling.xpLastPull = pullXP
		end
	end
	wipe(enemyGUIDS)
end

-- zones management
do
	local lastZoneKey
	function addon:ZONE_CHANGED_NEW_AREA(event)
		inInstance = IsInInstance()
		local zone =  inInstance and GetInstanceInfo() or GetZoneText()
		if zone and zone~='' then
			local zoneKey = format("%s:%s",zone,tostring(inInstance))
			if zoneKey ~= lastZoneKey or (not event) then -- no event => called from config
				if inInstance and #resets>=RESET_MAX then -- locked but inside instance, means locked expired before estimated unlock time
					LockDel(1)
				end
				curZoneName = zone
				if not addon.plugin and config.farmZones and not config.farmDisableZones then
					if config.farmZones[zone] then
						if lastZoneKey or time()-(session.endTime or 0)<300 then -- continue session if logout->login < 5 minutes
							SessionStart()
						end
						self:Show()
					elseif not config.reloadUI then
						SessionStop()
						self:Hide()
					end
				end
				FarmLog.ZoneChanged()
				if config.reloadUI then -- clear reloadUI flag if set
					config.reloadUI = nil
				end
				if self:IsVisible() then
					RefreshText()
				end
				lastZoneKey = zoneKey
			end
		end
	end
	addon.PLAYER_ENTERING_WORLD = addon.ZONE_CHANGED_NEW_AREA
end

-- stop session and register automatic reset on player logout
do
	local isLogout
	hooksecurefunc("Logout", function() isLogout=true end)
	hooksecurefunc("Quit",   function() isLogout=true end)
	hooksecurefunc("CancelLogout", function() isLogout=nil end)
	function addon:PLAYER_LOGOUT()
		if isLogout then
			FarmLog.RunsClose() -- logging out resets the instance, so the run is over
			LockResetAll() -- we must reset all used instances on logout
			SessionStop()
			LevelingStop()
		end
		config.reloadUI = not isLogout or nil
	end
end

-- If we kill a npc inside instance a ResetInstance() is executed on player logout, so we need this to track
-- and save this hidden reset, see addon:PLAYER_LOGOUT()
-- addon:COMBAT_LOG_EVENT_UNFILTERED()
do
	local COMBATLOG_OBJECT_TYPE_NPC = COMBATLOG_OBJECT_TYPE_NPC
	local CombatLogGetCurrentEventInfo = CombatLogGetCurrentEventInfo
	local Events = {
		UNIT_DIED = true,
		SPELL_DAMAGE = true,
		SWING_DAMAGE = true,
		RANGE_DAMAGE = true,
		SPELL_PERIODIC_DAMAGE = true,
		SPELL_BUILDING_DAMAGE = true,
	}
	function addon:COMBAT_LOG_EVENT_UNFILTERED() -- classic
		local _, eventType,_,srcGUID,srcName,_,_,dstGUID,dstName,dstFlags = CombatLogGetCurrentEventInfo()
		if Events[eventType] then
			if eventType == 'UNIT_DIED' then
				if inInstance and not resets[curZoneName] and IsDungeon() then
					LockAddInstance(curZoneName) -- register used instance
					timer:Play()
				end
				if session.startTime and (inInstance or enemyGUIDS[dstGUID])  then
					enemyGUIDS[dstGUID] = nil
					session.countMobs = session.countMobs + 1
					session.killedMobs[dstName] = (session.killedMobs[dstName] or 0) + 1
					combatCurKills = (combatCurKills or 0) + 1
					FarmLog.Kill()
					if not session.zoneName then session.zoneName = curZoneName end
				end
			elseif srcGUID==playerGUID and enemyGUIDS[dstGUID]==nil and band(dstFlags,COMBATLOG_OBJECT_TYPE_NPC) then
				enemyGUIDS[dstGUID] = true
			end
		end
	end
	function addon:UNIT_DIED(_, dstGUID) -- for midnight
		if issecretvalue(dstGUID) then -- enemy unit if guid is secret
			if inInstance and not resets[curZoneName] and IsDungeon() then
				LockAddInstance(curZoneName) -- register used instance
				timer:Play()
			end
			if session.startTime then -- and inInstance then
				session.countMobs = session.countMobs + 1
				combatCurKills = (combatCurKills or 0) + 1
				FarmLog.Kill()
				if not session.zoneName then session.zoneName = curZoneName end
			end
		end
	end
end

-- farm log: boss kills (5-man bosses fire ENCOUNTER_END; values may be hidden by the client)
function addon:ENCOUNTER_END(_, encounterID, encounterName, difficultyID, groupSize, success)
	if session.startTime and success==1 and not issecretvalue(encounterName) and encounterName then
		FarmLog.Boss(encounterName)
	end
end

-- farm log: deaths and loot sources
function addon:PLAYER_DEAD()
	if session.startTime then FarmLog.Death() end
end
function addon:LOOT_OPENED()
	FarmLog.DELoot()
	if session.startTime then FarmLog.LootOpened() end
end
function addon:UNIT_SPELLCAST_START(_, unit, _, spellID) FarmLog.SpellStart(unit, spellID) end
function addon:UNIT_SPELLCAST_SUCCEEDED(_, unit, _, spellID) FarmLog.SpellDone(unit, spellID) end
function addon:UNIT_SPELLCAST_INTERRUPTED(_, unit, _, spellID) FarmLog.SpellFailed(unit, spellID) end
addon.UNIT_SPELLCAST_FAILED = addon.UNIT_SPELLCAST_INTERRUPTED

-- farm log: repair costs. GetRepairAllCost() drops by the amount repaired, which also
-- catches single-item repairs.
do
	local GetRepairAllCost = GetRepairAllCost
	local merchantOpen, lastCost
	local function check()
		if merchantOpen and GetRepairAllCost then
			local cost = GetRepairAllCost() or 0
			if lastCost and cost<lastCost then
				FarmLog.Repair(lastCost-cost)
			end
			lastCost = cost
		end
	end
	function addon:MERCHANT_SHOW()
		FarmLog.Merchant()
		merchantOpen = true
		lastCost = nil
		check()
	end
	function addon:MERCHANT_CLOSED()
		check()
		merchantOpen, lastCost = nil, nil
	end
	addon.UPDATE_INVENTORY_DURABILITY = check
	addon.PLAYER_MONEY = check
end

-- farm log: print the last sessions in chat
function FarmLog.Print(count)
	local history = config.history or {}
	local first = math.max(1, #history-(tonumber(count) or 5)+1)
	print("|cFF7FFF72KiwiFarm|r farm log (" .. #history .. " sessions saved):")
	for i=first,#history do
		local h = history[i]
		local bosses = 0
		for _,n in pairs(h.bosses) do bosses = bosses + n end
		print( format("%d. %s %s, %s, %d runs, %d kills, %d bosses: coin %s, items (vendor) %s, repairs %s%s",
			i, date("%m/%d %H:%M", h.start), h.zone or '?', FmtDuration(h.duration or 0), #h.runs, h.kills, bosses,
			FmtMoneyShort(h.cash), FmtMoneyShort(h.vendor), FmtMoneyShort(h.repairs or 0),
			(h.skippedLoot+h.skippedMoney>0) and format(", |cFFff0000%d loot messages missed|r", h.skippedLoot+h.skippedMoney) or '' ) )
	end
	if config.curLog then
		local h = config.curLog
		print( format("Open session%s: %d runs, %d kills, coin %s, items (vendor) %s",
			session.startTime and "" or " |cFFff8000(paused: /kfarm start to resume, /kfarm finish to end)|r",
			#h.runs, h.kills, FmtMoneyShort(h.cash), FmtMoneyShort(h.vendor)) )
	end
end

-- farm log: attach a note to the open session (or the last one)
function FarmLog.Note(text)
	local history = config.history
	local log = config.curLog or (history and history[#history])
	if log and text and text~='' then
		log.notes = (log.notes and log.notes .. '; ' or '') .. text
		print("|cFF7FFF72KiwiFarm|r note saved: " .. log.notes)
	else
		print("|cFF7FFF72KiwiFarm|r no session to attach the note to.")
	end
end

-- session control on first boot or reload UI
local function SessionRecover()
	if session.startTime then -- this is a reload UI
		SessionStart(true)
	else -- login
		if config.farmAutoFinish then -- and time()-(session.endTime or 0) > 300 then -- close last session
			SessionFinish()
		end
		if config.farmAutoStart then -- open a new session
			SessionStart(true)
		end
		FarmLog.LoginReminder()
	end
	FarmLog.Activity()
end

-- ============================================================================
-- Standalone window setup
-- ============================================================================

local function SetupStandaloneFrame()
	addon:SetMovable(true)
	addon:RegisterForDrag("LeftButton")
	addon:SetScript("OnDragStart", addon.StartMoving)
	addon:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		self:SetUserPlaced(false)
		SavePosition()
		RestorePosition()
	end )
	RestoreStrata()
	RestorePosition()
	LayoutFrame()
	SessionRecover()
	addon:SetShown( config.visible and (not config.farmZones or config.reloadUI) )
end

-- ============================================================================
-- details plugin setup
-- ============================================================================

local function SetupPluginFrame()
	if not config.details then return end
	local Details = _G.Details
	if not Details then print("KiwiFarm warning: this addon is configured as a Details plugin but Details addon is not installed!"); return; end
	local Plugin = Details:NewPluginObject("Details_KiwiFarm")
	Plugin:SetPluginDescription( C_AddOns.GetAddOnMetadata("KiwiFarm", "Notes") )
	addon.plugin = Plugin
	LayoutFrame()
	Plugin.OnDetailsEvent = function(self, event, ...)
		local instance = self:GetPluginInstance()
		if instance and (event == "SHOW" or instance == select(1,...)) then
			self.Frame:SetSize(instance:GetSize())
			addon.instance = instance
			addon:SetFrameLevel(5)
			LayoutFrame()
		end
	end
	UpdateFrameSize = function(self)
		local _, h = self.instance:GetSize()
		local th = h-config.frameMargin*2
		textl:SetHeight(th)
		textr:SetHeight(th)
		self:SetAlpha(1)
	end
	addon:SetScript("OnMouseUp", function(self, button)
		if button == 'RightButton' and not IsShiftKeyDown() then
			self.instance.windowSwitchButton:GetScript("OnMouseDown")(self.instance.windowSwitchButton, button)
		elseif button == 'LeftButton' and IsShiftKeyDown() then
			ResetInstances()
		else
			self:ShowMenu()
		end
	end)
	Details:InstallPlugin("RAID", 'KiwiFarm', iconTexture, Plugin, "DETAILS_PLUGIN_KIWIFARM", 1, C_AddOns.GetAddOnMetadata("KiwiFarm", "Author"), versionStr)
	Details:RegisterEvent(Plugin, "DETAILS_INSTANCE_ENDRESIZE")
	Details:RegisterEvent(Plugin, "DETAILS_INSTANCE_SIZECHANGED")
	Details:RegisterEvent(Plugin, "DETAILS_INSTANCE_STARTSTRETCH")
	Details:RegisterEvent(Plugin, "DETAILS_INSTANCE_ENDSTRETCH")
	Details:RegisterEvent(Plugin, "DETAILS_OPTIONS_MODIFIED")
	-- reparent frame to details frame
	addon:Hide()
	addon:SetParent(Plugin.Frame)
	addon:ClearAllPoints()
	addon:SetAllPoints()
	addon:Show()
	SessionRecover()
	return true
end

-- ============================================================================
-- addon entry point
-- ============================================================================

addon:RegisterEvent("ADDON_LOADED")
addon:RegisterEvent("PLAYER_LOGIN")
addon:SetScript("OnEvent", function(frame, event, name)
	if event == "ADDON_LOADED" and name == addonName then
		addon.__loaded = true
	end
	if not (addon.__loaded and IsLoggedIn()) then return end
	-- unregister init events
	addon:UnregisterAllEvents()
	-- main frame init
	addon:Hide()
	addon:SetSize(1,1)
	addon:EnableMouse(true)
	-- text left
	textl = addon:CreateFontString()
	-- text right
	textr = addon:CreateFontString()
	-- timer
	timer = addon:CreateAnimationGroup()
	timer.animation = timer:CreateAnimation()
	timer.animation:SetDuration(1)
	timer:SetLooping("REPEAT")
	timer:SetScript("OnLoop", RefreshText)
	-- database setup
	root, server, config = CreateDB()
	session  = config.session
	notify   = config.notify
	disabled = config.disabled
	collect  = config.collect
	resets   = server.resets  or server.resetData[charKey].resets
	resetsd  = server.resetsd or server.resetData[charKey].resetsd
	-- remove old data from database
	local key = date("%Y/%m/%d", time()-86400*7)
	for k,v in next, config.daily do
		if k<key then config.daily[k] = nil; end
	end
	-- init leveling session
	LevelingInit()
	-- compartment icon
	if AddonCompartmentFrame and AddonCompartmentFrame.RegisterAddon then
		AddonCompartmentFrame:RegisterAddon({
			text = "KiwiFarm",
			icon  = iconTexture,
			registerForAnyClick = true,
			notCheckable = true,
			func = function(_,_,_,_,button) MinimapButtonMouseClick(button) end,
		})
	end
	-- minimap icon
	local DBIcon, LDB = LibStub("LibDBIcon-1.0", true), LibStub("LibDataBroker-1.1", true)
	if DBIcon and LDB then
		DBIcon:Register(addonName, LDB:NewDataObject(addonName, {
			type  = "launcher",
			label = GetAddOnInfo( addonName, "Title"),
			icon  = iconTexture,
			OnClick = function(_, button) MinimapButtonMouseClick(button) end,
			OnTooltipShow = MinimapButtonTooltipShow,
		}) , config.minimapIcon)
	end
	-- events
	addon:SetScript('OnEvent', function(self,event,...) self[event](self,event,...) end)
	addon:RegisterEvent("PLAYER_REGEN_DISABLED")
	addon:RegisterEvent("PLAYER_REGEN_ENABLED")
	addon:RegisterEvent("ZONE_CHANGED_NEW_AREA")
	addon:RegisterEvent("PLAYER_ENTERING_WORLD")
	addon:RegisterEvent("CHAT_MSG_SYSTEM")
	addon:RegisterEvent("PLAYER_LOGOUT")
	addon:RegisterEvent("ENCOUNTER_END")
	addon:RegisterEvent("PLAYER_DEAD")
	addon:RegisterEvent("LOOT_OPENED")
	for _, e in ipairs({"UNIT_SPELLCAST_START", "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_INTERRUPTED", "UNIT_SPELLCAST_FAILED"}) do
		if addon.RegisterUnitEvent then addon:RegisterUnitEvent(e, "player") else addon:RegisterEvent(e) end
	end
	hooksecurefunc("Logout", FarmLog.LogoutWarn)
	hooksecurefunc("Quit", FarmLog.LogoutWarn)
	FarmLog.TooltipInit() -- "disenchant or sell?" tooltip line
	if C_Timer and C_Timer.NewTicker then
		C_Timer.NewTicker(30, function()
			local idle = FarmLog.IdleCheck()
			if idle then
				SessionFinish(idle)
				print( format("|cFF7FFF72KiwiFarm|r farm session finished after %d idle minutes (the idle time is not counted). /kfarm idle 0 turns this off.", idle/60) )
			end
		end)
	end
	if KiwiFarmPrices and not config.repoPricesDefaulted then -- price items at max(vendor, Horde AH) by default
		for q=1,5 do config.priceByQuality[q]['AH:Repo'] = true end
		config.repoPricesDefaulted = true
	end
	addon:RegisterEvent("MERCHANT_SHOW")
	addon:RegisterEvent("MERCHANT_CLOSED")
	addon:RegisterEvent("UPDATE_INVENTORY_DURABILITY")
	addon:RegisterEvent("PLAYER_MONEY")
	if SECRETS then
		addon:RegisterEvent('UNIT_DIED')
	else
		addon:RegisterEvent('COMBAT_LOG_EVENT_UNFILTERED')
	end
	-- mainframe setup
	if not SetupPluginFrame() then
		SetupStandaloneFrame()
	end
end)

-- ============================================================================
-- config cmdline
-- ============================================================================

SLASH_KIWIFARM1,SLASH_KIWIFARM2 = "/kfarm", "/kiwifarm"
SlashCmdList.KIWIFARM = function(args)
	local arg1,arg2,arg3 = strsplit(" ",args,3)
	arg1, arg2 = strlower(arg1 or ''), strlower(arg2 or '')
	if arg1 == 'show' then
		addon:Show()
	elseif arg1 == 'hide' then
		addon:Hide()
	elseif arg1 == 'toggle' then
		UpdateFrameVisibility()
	elseif arg1 == 'start'  then
		SessionStart()
	elseif arg1 == 'stop' then
		SessionStop()
	elseif arg1 == 'finish' then
		SessionFinish()
	elseif arg1 =='startstop' then
		SessionTogglePause()
	elseif arg1 =='startfinish' then
		SessionToggleFinish()
	elseif arg1 == 'config' then
		addon:ShowMenu()
	elseif arg1 == 'resetpos' then
		config.framePos.x, config.framePos.y = 0, 0
		RestorePosition()
	elseif arg1 == 'minimap' then
		local DBIcon = LibStub("LibDBIcon-1.0", true)
		config.minimapIcon.hide = not config.minimapIcon.hide
		if not DBIcon then
			print("|cFF7FFF72KiwiFarm|r no minimap icon: the LibDBIcon library is not installed.")
		elseif config.minimapIcon.hide then
			DBIcon:Hide(addonName)
		else
			DBIcon:Show(addonName)
		end
	elseif arg1 == 'shuffle' then
		FarmLog.Shuffle(SessionStart)
	elseif arg1 == 'export' then
		FarmLog.Export(arg2)
	elseif arg1 == 'idle' then
		local m = tonumber(arg2)
		if m then config.idleFinish = math.max(0, m) end
		local cur = FarmLog.IdleMinutes()
		print( "|cFF7FFF72KiwiFarm|r auto-finish after idle: " .. (cur>0 and cur .. " minutes" or "off") )
	elseif arg1 == 'prices' then
		local p, n = KiwiFarmPrices, 0
		if p then for k in pairs(p) do if type(k)=='number' then n = n + 1 end end end
		print( p and format("|cFF7FFF72KiwiFarm|r Prices.lua: %d items, from %s.", n, date("%Y-%m-%d %H:%M", p.updated or 0))
			or "|cFF7FFF72KiwiFarm|r no Prices.lua loaded: run scripts/kiwifarm_prices.py and copy the file into the addon folder." )
	elseif arg1 == 'log' then
		FarmLog.Print(arg2)
	elseif arg1 == 'de' then
		if arg2 == 'check' then
			FarmLog.DisenchantCheck(args)
		elseif arg2 == 'source' or arg2 == 'maxage' or arg2 == 'tag' or arg2 == 'repost' or arg2 == 'gph' then
			FarmLog.DESettings(arg2, arg3)
		else
			FarmLog.DisenchantList()
		end
	elseif arg1 == 'note' then
		FarmLog.Note( strmatch(args, "^%s*%S+%s+(.-)%s*$") )
	elseif arg1 == 'wipestats' then
		StatsWipeAll( arg2 ~= 'force')
	else
		print("Kiwi Farm:")
		print("  Right-Click to display config menu.")
		print("  Shift-Click to reset instances.")
		print("  Click&Drag to move main frame.")
		print("Commands:")
		print("  /kfarm show        -- show main window")
		print("  /kfarm hide        -- hide main window")
		print("  /kfarm toggle      -- show/hide main window")
		print("  /kfarm start       -- session start")
		print("  /kfarm stop        -- session stop")
		print("  /kfarm finish      -- session finish")
		print("  /kfarm startstop   -- session start/stop toggle")
		print("  /kfarm startfinish -- session start/finish toggle")
 		print("  /kfarm config      -- display config menu")
		print("  /kfarm minimap     -- toggle minimap icon visibility")
		print("  /kfarm resetpos    -- reset main window position")
		print("  /kfarm wipestats [force] -- wipe all statistics")
		print("  /kfarm log [n]     -- print the last n farm-log sessions")
		print("  /kfarm note <text> -- add a note to the current (or last) session")
		print("  /kfarm shuffle     -- start (or mark) a shuffle session: crafts and disenchants, valued by gold + bags")
		print("  /kfarm export [n|open] -- copyable text of the last n sessions (or the open one)")
		print("  /kfarm idle <min>  -- auto-finish after this many idle minutes (0 = off, default 20)")
		print("  /kfarm prices      -- show the age of the AH price file")
		print("  /kfarm de          -- bag items worth more disenchanted than vendored or sold")
		print("  /kfarm de check [link] -- why an item (hovered or linked) gets a DE tooltip line or not")
		print("  /kfarm de source auctionator||file -- AH prices for the DE row (default auctionator)")
		print("  /kfarm de maxage <days> -- oldest Auctionator scan to use (default 7)")
		print("  /kfarm de tag on||off -- show [Atr], [file] or [mix] on the DE row (default off)")
	end
end

-- ============================================================================
-- config popup menu
-- ============================================================================

do
	-- popup menu main frame
	local menuFrame
	-- generic & enhanced popup menu management code, reusable for other menus
	local showMenu, refreshMenu, getMenuLevel, getMenuValue
	do
		-- workaround for classic submenus bug, level 3 submenu only displays up to 8 items without this
		local function FixClassicBug(level, count)
			local name = "DropDownList"..level
			local frame = _G[name]
			for index = 1, count do
				local button = _G[ name.."Button"..index ]
				if button and frame~=button:GetParent() then
					button:SetParent(frame)
				end
			end
		end
		-- color picker management
		local function picker_get_alpha()
			local a = ColorPickerFrame.SetupColorPickerAndShow and ColorPickerFrame:GetColorAlpha() or OpacitySliderFrame:GetValue()
			return WOW_PROJECT_ID~=WOW_PROJECT_MAINLINE and 1-a or a
		end
		local function picker_get_prev_color(c)
			local r, g, b, a
			if ColorPickerFrame.SetupColorPickerAndShow then
				r, g, b, a = ColorPickerFrame:GetPreviousValues()
			else
				r, g, b, a = c.r, c.g, c.b, c.opacity
			end
			return r, g, b, (WOW_PROJECT_ID~=WOW_PROJECT_MAINLINE and 1-a or a)
		end
		-- menu initialization: special management of enhanced menuList tables, using fields not supported by the base UIDropDownMenu code.
		local function initialize( frame, level, menuList )
			if level then
				frame.menuValues[level] = UIDROPDOWNMENU_MENU_VALUE
				local init = menuList.init
				if init then -- custom initialization function for the menuList
					init(menuList, level, frame)
				end
				if CLASSIC then
					FixClassicBug(level, #menuList)
				end
				for index=1,#menuList do
					local item = menuList[index]
					if item.hidden==nil or not item.hidden(item) then
						if item.useParentValue then -- use the value of the parent popup, needed to make splitMenu() transparent
							item.value = UIDROPDOWNMENU_MENU_VALUE
						end
						if type(item.text)=='function' then -- save function text in another field for later use
							item.textf = item.text
						end
						if type(item.disabled)=='function' then
							item.disabledf = item.disabled
						end
						if item.disabledf then -- support for functions instead of only booleans
							item.disabled = item.disabledf(item, level, frame)
						end
						if item.textf then -- support for functions instead of only strings
							item.text = item.textf(item, level, frame)
						end
						if item.hasColorSwatch then -- simplified color management, only definition of get&set functions required to retrieve&save the color
							if not item.swatchFunc then
								local get, set = item.get, item.set
								item.swatchFunc  = function() local r,g,b,a = get(item); r,g,b = ColorPickerFrame:GetColorRGB(); set(item,r,g,b,a) end
								item.opacityFunc = function() local r,g,b = get(item); set(item,r,g,b,picker_get_alpha()); end
								item.cancelFunc = function(c) set(item, picker_get_prev_color(c)); end
							end
							item.r, item.g, item.b, item.opacity = item.get(item)
							item.opacity = 1 - item.opacity
						end
						item.index = index
						UIDropDownMenu_AddButton(item,level)
					end
				end
			end
		end
		-- get the MENU_LEVEL of the specified menu element ( element = DropDownList|button|nil )
		function getMenuLevel(element)
			return element and ((element.dropdown and element:GetID()) or element:GetParent():GetID()) or UIDROPDOWNMENU_MENU_LEVEL
		end
		-- get the MENU_VALUE of the specified menu element ( element = level|DropDownList|button|nil )
		function getMenuValue(element)
			return element and (UIDROPDOWNMENU_OPEN_MENU.menuValues[type(element)=='table' and getMenuLevel(element) or element]) or UIDROPDOWNMENU_MENU_VALUE
		end
		-- refresh a submenu ( element = level | button | dropdownlist )
		function refreshMenu(element, hideChilds)
			local level = type(element)=='number' and element or getMenuLevel(element)
			if hideChilds then CloseDropDownMenus(level+1) end
			local frame = _G["DropDownList"..level]
			if frame and frame:IsShown() then
				local _, anchorTo = frame:GetPoint(1)
				if anchorTo and anchorTo.menuList then
					ToggleDropDownMenu(level, getMenuValue(level), nil, nil, nil, nil, anchorTo.menuList, anchorTo)
					return true
				end
			end
		end
		-- show my enhanced popup menu
		function showMenu(menuList, menuFrame, anchor, x, y, autoHideDelay )
			menuFrame = menuFrame or CreateFrame("Frame", "KiwiFarmPopupMenu", UIParent, "UIDropDownMenuTemplate")
			menuFrame.displayMode = "MENU"
			menuFrame.menuValues = menuFrame.menuValues  or {}
			UIDropDownMenu_Initialize(menuFrame, initialize, "MENU", nil, menuList);
			ToggleDropDownMenu(1, nil, menuFrame, anchor, x, y, menuList, nil, autoHideDelay);
		end
	end
	-- menu definition helper functions
	local defMenuStart, defMenuAdd, defMenuEnd, splitMenu, wipeMenu
	do
		-- store unused tables to avoid generate garbage
		local tables = {}
		-- clear menu table, preserving special control fields
		function wipeMenu(menu)
			local init = menu.init;	wipe(menu); menu.init = init
		end
		-- split a big menu items table in several submenus
		function splitMenu(menu, fsort, fdisp)
			local count = #menu
			if count>1 then
				local max = math.ceil( count/math.ceil(count/28) )
				fsort = fsort or 'text'
				fdisp = fdisp or fsort
				table.sort(menu, function(a,b) return a[fsort]<b[fsort] end )
				local items, first, last
				if count>max then
					for i=1,count do
						if not items or #items>=max then
							if items then
								menu[#menu].text = strfirstword(first[fdisp]) .. ' - ' .. strfirstword(last[fdisp])
							end
							items = {}
							tinsert(menu, { notCheckable = true, hasArrow = true, useParentValue = true, menuList = items } )
							first = menu[1]
						end
						last = table.remove(menu,1)
						tinsert(items, last)
					end
					menu[#menu].text = strfirstword(first[fdisp]) .. ' - ' .. strfirstword(last[fdisp])
					menu._split = true
					return true
				end
			end
		end
		-- start menu definition
		function defMenuStart(menu)
			local split = menu._split
			for _,item in ipairs(menu) do
				if split and item.menuList then
					for _,item in ipairs(item.menuList) do
						tables[#tables+1] = item; wipe(item)
					end
				end
				tables[#tables+1] = item; wipe(item)
			end
			wipeMenu(menu)
		end
		-- add an item to the menu
		function defMenuAdd(menu, text, value, menuList)
			local item = tremove(tables) or {}
			item.text, item.value, item.notCheckable, item.menuList, item.hasArrow = text, value, true, menuList, (menuList~=nil) or nil
			menu[#menu+1] = item
			return item
		end
		-- end menu definition
		function defMenuEnd(menu, text)
			if #menu==0 and text then
				menu[1] = tremove(tables) or {}
				menu[1].text, menu[1].notCheckable = text, true
			end
		end
	end

	-- here starts the definition of the KiwiFrame menu
	local stats -- reference to table stats data ( = config.session | config.total | config.zone[key] | config.daily[key] )
	local stats_duration, stats_goldhour -- last submenu stats data cached
	local openedFromMain -- was the menu opened from the main window ?
	local function InitPriceSources(menu)
		for i=#menu,1,-1 do
			local arg = menu[i].arg1
			if (arg =='Atr' and not Atr_GetAuctionPrice and not Auctionator) or (arg =='TSM' and not TSM_API) or (arg == 'Aux' and not aux_frame) or (arg == 'REC' and not RECrystallize_PriceCheck) or (arg == 'Repo' and not KiwiFarmPrices) then
				tremove(menu,i)
			end
		end
		menu.init = nil -- means do not call the function anymore
	end
	local function SetWidth(info)
		config.frameWidth = info.value~=0 and math.max( (config.frameWidth or addon:GetWidth()) + info.value, 50) or nil
		LayoutFrame()
	end
	local function SetMargin(info)
		config.frameMargin = info.value~=0 and math.max( (config.frameMargin or 4) + info.value, 0) or 4
		LayoutFrame()
	end
	local function SetFontSize(info)
		config.fontSize = info.value~=0 and math.max( (config.fontSize or 14) + info.value, 5) or 14
		LayoutFrame()
	end
	local function StrataChecked(info)
		return info.value == (config.frameStrata or 'MEDIUM')
	end
	local function SetStrata(info)
		config.frameStrata = info.value~='MEDIUM' and info.value or nil
		RestoreStrata()
	end
	local function AnchorChecked(info)
		return info.value == config.framePos.anchor
	end
	local function SetAnchor(info)
		config.framePos.anchor = info.value
		SavePosition()
		RestorePosition()
	end
	local function ChatFrameIdentify()
		print('|cFF7FFF72KiwiFarm:|r This is Chat Frame: Default')
		for i=1,10 do
			local f = _G['ChatFrame'..i]
			if f then f:AddMessage( '|cFF7FFF72KiwiFarm:|r This is Chat Frame: '..i ) end
		end
	end
	local function ChatFrameChecked(info)
		return info.value == (config.chatFrame or 0)
	end
	local function SetChatFrame(info)
		config.chatFrame = info.value~=0 and info.value or nil
	end
	local function MoneyFmtChecked(info)
		return info.value == (config.moneyFmt or '')
	end
	local function SetMoneyFmt(info)
		config.moneyFmt = info.value~='' and info.value or nil
		RefreshText()
	end
	local function DisplayChecked(info)
		return not disabled[info.value]
	end
	local function SetDisplay(info)
		disabled[info.value] = (not disabled[info.value]) or nil
		LayoutFrame()
	end
	local function getSessionText()
		return (session.startTime and L['Session Pause']) or (session.duration and L['Session Resume']) or L['Session Start']
	end
	local function setSessionFinish()
		addon:ConfirmDialog( L["Are you sure you want to finish current farm session ?"], SessionFinish )
	end
	local function NotifyAreaChecked(info)
		local name = config.notifyArea or 'Notification'
		if info and info.value~='' then
			return info.value == name
		else
			return name~='Notification' and name~='Incoming' and name~='Outgoing'
		end
	end
	local function SetNotifyArea(info)
		if info.value~='' then
			config.notifyArea = (info.value~='Notification') and info.value or nil
		else
			addon:EditDialog(L['|cFF7FFF72KiwiFarm|r\nChange the MSBT/Parrot2 Scroll Area name to display KiwiFarm notifications. You can leave the field blank to use the default value.'], config.notifyArea or 'Notification', function(v)
				v = strtrim(v); config.notifyArea = (v~='Notification' and v~='') and v or nil
			end)
		end
	end
	local function GetNotifyArea(info)
		return NotifyAreaChecked() and L['Other: ']..config.notifyArea or L['Set other ...']
	end
	local function GetNotifyAreaTitle()
		if MikSBT and not Parrot then
			return L['MSBT Scroll Area']
		elseif Parrot and not MikSBT then
			return L['Parrot2 Scroll Area']
		else
			return L['MSBT/Parrot2 Scroll Area']
		end
	end
	local function isPlugin()
		return config.details~=nil
	end

	-- submenu: farmZones
	local menuZones
	do
		local function ZoneAdd()
			local zone = curZoneName
			config.farmZones = config.farmZones or {}
			config.farmZones[zone] = true
			addon:ZONE_CHANGED_NEW_AREA()
			wipeMenu(menuZones)
		end
		local function ZoneDel(info)
			config.farmZones[info.value] = nil
			if not next(config.farmZones) then config.farmZones = nil end
			addon:ZONE_CHANGED_NEW_AREA()
			wipeMenu(menuZones)
		end
		menuZones = { init = function(menu)
			if not menu[1] then
				for zone in pairs(config.farmZones or {}) do
					menu[#menu+1] = { text = '(-)'..zone, value = zone, notCheckable = true, func = ZoneDel }
				end
				menu[#menu+1] = { text = L['(+)Add Current Zone'], notCheckable = true, func = ZoneAdd }
			end
		end	}
	end

	-- submenu: resets
	local menuResets = { init = function(menu)
		defMenuStart(menu)
		for _,reset in ipairs(resets) do
			defMenuAdd(menu, format(reset.reseted and "%s - %s" or "|cFF808080%s - %s|r", date("%H:%M:%S",reset.time), reset.zone) )
		end
		if VANILA and #resetsd>0 then
			defMenuAdd(menu, format("|cFFf0f000Next Daily Unlock: |r%s", FmtDuration( math.max( resetsd[1]+86400-time(),0) ) ) )
		end
		defMenuEnd(menu, L['None'])
	end	}

	-- submenu: quality sources
	local menuQualitySources
	do
		local function checked(info)
			return config.priceByQuality[getMenuValue(info)][info.value]
		end
		local function set(info)
			local sources = config.priceByQuality[getMenuValue(info)]
			sources[info.value] = (not sources[info.value]) or nil
		end
		menuQualitySources = {
			{ text = L['Vendor Price'],                value = 'vendor',                       isNotRadio = true, keepShownOnClick = 1, checked = checked, func = set },
			{ text = L['Auctionator: Market Value'],   value = 'Atr:DBMarket',   arg1 = 'Atr', isNotRadio = true, keepShownOnClick = 1, checked = checked, func = set },
			{ text = L['Auctionator: Disenchant'],     value = 'Atr:Destroy' ,   arg1 = 'Atr', isNotRadio = true, keepShownOnClick = 1, checked = checked, func = set },
			{ text = L['TSM: Market Value'],           value = 'DBMarket',       arg1 = 'TSM', isNotRadio = true, keepShownOnClick = 1, checked = checked, func = set },
			{ text = L['TSM: Historical'],             value = 'DBHistorical',   arg1 = 'TSM', isNotRadio = true, keepShownOnClick = 1, checked = checked, func = set },
			{ text = L['TSM: Recent'],           	   value = 'DBRecent',       arg1 = 'TSM', isNotRadio = true, keepShownOnClick = 1, checked = checked, func = set },
			{ text = L['TSM: Min Buyout'],             value = 'DBMinBuyout',    arg1 = 'TSM', isNotRadio = true, keepShownOnClick = 1, checked = checked, func = set },
			{ text = L['TSM: Disenchant'],             value = 'Destroy',        arg1 = 'TSM', isNotRadio = true, keepShownOnClick = 1, checked = checked, func = set },
			{ text = L['Aux: Market Value'],           value = 'Aux:Market',     arg1 = 'Aux', isNotRadio = true, keepShownOnClick = 1, checked = checked, func = set },
			{ text = L['Aux: Min Buyout'],             value = 'Aux:MinBuyout',  arg1 = 'Aux', isNotRadio = true, keepShownOnClick = 1, checked = checked, func = set },
			{ text = L['Aux: Disenchant'],             value = 'Aux:Disenchant', arg1 = 'Aux', isNotRadio = true, keepShownOnClick = 1, checked = checked, func = set },
			{ text = L['RECrystallize: Market Value'], value = 'REC:Market',     arg1 = 'REC', isNotRadio = true, keepShownOnClick = 1, checked = checked, func = set },
			{ text = 'Horde AH (Prices.lua, after cut)', value = 'AH:Repo',     arg1 = 'Repo', isNotRadio = true, keepShownOnClick = 1, checked = checked, func = set },
			init = InitPriceSources
		}
	end

	-- submenus: item sources, price sources
	local menuPriceItems, menuItemSources
	do
		-- hackish way to refresh the price of the items in the parent buttons (quality money & item money).
		-- parent buttons must set arg2 = function that returns the text to display (see menuLootedItems init code)
		local function refreshParentButtons(info)
			local button = select(2, info:GetParent():GetPoint())
			if button and type(button.arg2) == 'function' then
				UIDropDownMenu_SetButtonText(getMenuLevel(button), button:GetID(), button.arg2(button))
				local button = select(2, button:GetParent():GetPoint())
				if button and type(button.arg2) == 'function' then
					UIDropDownMenu_SetButtonText(getMenuLevel(button), button:GetID(), button.arg2(button))
				end
			end
		end
		local function deleteItem(itemLink, confirm)
			if not confirm then
				config.priceByItem[itemLink] = nil
				wipeMenu(menuPriceItems)
				AdjustLootedItemMoneyStats(itemLink)
				return
			end
			C_Timer.After(.1,function()
				addon:ConfirmDialog( format(L["%s\nThis item has no defined price. Do you want to delete this item?"],itemLink), function() deleteItem(itemLink) end)
			end)
		end
		local function setItemPriceSource(info, itemLink, source, value)
			local sources = config.priceByItem[itemLink]
			if value then
				if not sources then
					sources = {}; config.priceByItem[itemLink] = sources
					wipeMenu(menuPriceItems)
				end
				sources[source] = value
			elseif sources then
				sources[source] = nil
				if not next(sources) then
					deleteItem(itemLink, info.arg2 )
				end
			end
			AdjustLootedItemMoneyStats(itemLink)
			refreshParentButtons(info)
		end
		local function getItemPriceSource(itemLink, source)
			local sources  = config.priceByItem[itemLink]
			return sources and sources[source]
		end
		local function checked(info)
			return getItemPriceSource(getMenuValue(info), info.value)
		end
		local function set(info)
			info.arg2 = getMenuValue(getMenuLevel(info)-1)=='specific'
			local itemLink, empty = getMenuValue(info)
			if info.value=='user' then
				local price    = FmtMoneyPlain( getItemPriceSource(itemLink,'user') ) or ''
				addon:EditDialog(L['|cFF7FFF72KiwiFarm|r\n Set a custom price for:\n'] .. itemLink, price, function(v)
					setItemPriceSource(info, itemLink, 'user', String2Copper(v))
				end)
			else
				setItemPriceSource(info, itemLink, info.value , not getItemPriceSource(itemLink, info.value))
			end
		end
		local function getText(info, level)
			local price = getItemPriceSource(getMenuValue(level),'user')
			return format( L['Price: %s'], price and FmtMoneyShort(price) or L['Not Defined'])
		end
		-- submenu: item price sources
		menuItemSources = {
			{ text = getText,	  				       value = 'user',                         isNotRadio = true, keepShownOnClick = 1, checked = checked, func = set },
			{ text = L['Vendor Price'],                value = 'vendor',                       isNotRadio = true, keepShownOnClick = 1, checked = checked, func = set },
			{ text = L['Auctionator: Market Value'],   value = 'Atr:DBMarket',   arg1 = 'Atr', isNotRadio = true, keepShownOnClick = 1, checked = checked, func = set },
			{ text = L['Auctionator: Disenchant'],     value = 'Atr:Destroy' ,   arg1 = 'Atr', isNotRadio = true, keepShownOnClick = 1, checked = checked, func = set },
			{ text = L['TSM: Market Value'],           value = 'DBMarket',       arg1 = 'TSM', isNotRadio = true, keepShownOnClick = 1, checked = checked, func = set },
			{ text = L['TSM: Historical'],             value = 'DBHistorical',   arg1 = 'TSM', isNotRadio = true, keepShownOnClick = 1, checked = checked, func = set },
			{ text = L['TSM: Recent'],           	   value = 'DBRecent',       arg1 = 'TSM', isNotRadio = true, keepShownOnClick = 1, checked = checked, func = set },
			{ text = L['TSM: Min Buyout'],             value = 'DBMinBuyout',    arg1 = 'TSM', isNotRadio = true, keepShownOnClick = 1, checked = checked, func = set },
			{ text = L['TSM: Disenchant'],             value = 'Destroy',        arg1 = 'TSM', isNotRadio = true, keepShownOnClick = 1, checked = checked, func = set },
			{ text = L['Aux: Market Value'],           value = 'Aux:Market',     arg1 = 'Aux', isNotRadio = true, keepShownOnClick = 1, checked = checked, func = set },
			{ text = L['Aux: Min Buyout'],             value = 'Aux:MinBuyout',  arg1 = 'Aux', isNotRadio = true, keepShownOnClick = 1, checked = checked, func = set },
			{ text = L['Aux: Disenchant'],             value = 'Aux:Disenchant', arg1 = 'Aux', isNotRadio = true, keepShownOnClick = 1, checked = checked, func = set },
			{ text = L['RECrystallize: Market Value'], value = 'REC:Market',     arg1 = 'REC', isNotRadio = true, keepShownOnClick = 1, checked = checked, func = set },
			{ text = 'Horde AH (Prices.lua, after cut)', value = 'AH:Repo',     arg1 = 'Repo', isNotRadio = true, keepShownOnClick = 1, checked = checked, func = set },
			init = InitPriceSources,
		}
		-- submenu: individual items prices
		menuPriceItems = { init = function(menu)
			if not menu[1] then
				for itemLink,sources in pairs(config.priceByItem) do
					local name = strmatch(itemLink, '%|h%[(.+)%]%|h')
					tinsert( menu, { text = itemLink, value = itemLink, arg1 = name, notCheckable = true, hasArrow = true, menuList = menuItemSources } )
				end
				splitMenu(menu, 'arg1')
			end
		end	}
	end

	-- submenu: looted items
	local menuLootedItems
	do
		local function getText(info)
			local data = stats.lootedItems and stats.lootedItems[info.value]
			return data and format("%sx%d %s", info.value, data[2], FmtMoneyShort(data[1])) or info.value
		end
		menuLootedItems = { init = function(menu, level)
			local value = getMenuValue(level)
			if timeLootedItems>(menu.time or -1) or value~=menu.value then
				defMenuStart(menu)
				if stats.lootedItems then
					for itemLink in pairs(stats.lootedItems) do
						if type(value)~='number' or value==select(3,GetItemInfo(itemLink)) then
							local name = strmatch(itemLink, '%|h%[(.+)%]%|h')
							local item = defMenuAdd(menu, getText, itemLink, menuItemSources)
							item.arg1, item.arg2 = name, getText
						end
					end
				end
				defMenuEnd(menu,'None')
				splitMenu(menu, 'arg1')
				menu.time  = timeLootedItems
				menu.value = value
			end
		end }
	end

	-- submenu: killed Mobs
	local menuKilledMobs
	do
		local function getText(info)
			local value = stats.killedMobs[info.value]
			return value and format("%s: %d", info.value, value ) or L['None']
		end
		menuKilledMobs = {
			init = function(menu)
				defMenuStart(menu)
				for name, count in pairs(stats.killedMobs) do
					defMenuAdd( menu, getText, name )
				end
				defMenuEnd(menu,L['None'])
				splitMenu(menu, 'value')
			end
		}
	end

	-- submenu: fonts
	local menuFonts
	do
		local function set(info)
			config.fontName = info.value
			LayoutFrame()
			refreshMenu()
		end
		local function checked(info)
			return info.value == (config.fontName or FONTS.Arial)
		end
		menuFonts  = { init = function(menu)
			local media = LibStub("LibSharedMedia-3.0", true)
			for name, key in pairs(media and media:HashTable('font') or FONTS) do
				tinsert( menu, { text = name, value = key, keepShownOnClick = 1, func = set, checked = checked } )
			end
			splitMenu(menu)
			menu.init = nil -- do not call this init function anymore
		end }
	end

	-- submenu: background textures
	local menuBorderTextures
	do
		local function set(info)
			config.borderTexture = info.value~='' and info.value or nil
			SetBackground()
			refreshMenu()
		end
		local function checked(info)
			return info.value == (config.borderTexture or '')
		end
		menuBorderTextures  = { init = function(menu)
			local media = LibStub("LibSharedMedia-3.0", true)
			for name, key in pairs(media and media:HashTable('border') or BORDERS) do
				tinsert( menu, { text = name, value = key, keepShownOnClick = 1, func = set, checked = checked } )
			end
			splitMenu(menu)
			menu.init = nil -- do not call this init function anymore
		end }
	end

	-- submenu: sounds
	local menuSounds
	do
		-- groupKey = qualityID | 'price'
		local function set(info)
			local sound, groupKey = info.value, getMenuValue(info)
			notify.sound[groupKey] = sound
			PlaySoundFile(sound,"master")
			refreshMenu()
		end
		local function checked(info)
			local sound, groupKey = info.value, getMenuValue(info)
			return notify.sound[groupKey] == sound
		end
		menuSounds = { init = function(menu)
			local blacklist = { ['None']=true, ['BugSack: Fatality']=true }
			local media = LibStub("LibSharedMedia-3.0", true)
			if media then
				for name,fileID in pairs(SOUNDS) do
					media:Register("sound", name, fileID)
				end
			end
			for name, key in pairs(media and media:HashTable('sound') or SOUNDS) do
				if not blacklist[name] then
					tinsert( menu, { text = name, value = key, arg1=strlower(name), func = set, checked = checked, keepShownOnClick = 1 } )
				end
			end
			splitMenu(menu, 'arg1', 'text')
			menu.init = nil -- do not call this init function anymore
		end }
	end

	-- submenu: notify
	local menuNotify
	do
		-- info.value = qualityID | 'price' ; info.arg1 = 'chat'|'combat'|'crit'|'sound'
		local notifyAddons =  { msbt = L['MSBT: '], parrot = L['Parrot2: '] }
		local function notifyText(info)
			local msg = notifyAddons[info.arg1]
			return msg and msg..(config.notifyArea or 'Notification') or info.arg2
		end
		local function initText(info, level)
			local groupKey = info.value
			if type(groupKey) ~= 'number' then -- special cases ('price' and 'money' groups notifications require a minimum price/gold amount)
				local price = notify[groupKey] and notify[groupKey][info.arg1]
				return price and format("%s (+%s)", notifyText(info), FmtMoneyShort(price)) or format(L["%s (click to set price)"], notifyText(info))
			end
			return notifyText(info)
		end
		local function checked(info)
			local groupKey, channelKey = info.value, info.arg1
			return notify[groupKey] and notify[groupKey][channelKey]~=nil
		end
		local function set(info,value)
			local groupKey, channelKey = info.value, info.arg1
			notify[groupKey] = notify[groupKey] or {}
			notify[groupKey][channelKey] = value or nil
			if not next(notify[groupKey]) then notify[groupKey] = nil end
			if channelKey=='sound' then -- special case for sounds
				notify.sound[groupKey] = nil
				refreshMenu(getMenuLevel(info), true)
			end
		end
		local function setNotify(info)
			if type(info.value) ~= 'number' then -- 'price' & 'money' groups
				local price = notify[info.value] and notify[info.value][info.arg1]
				addon:EditDialog(L['|cFF7FFF72KiwiFarm|r\nSet the minimum gold amount to display a notification. You can leave the field blank to remove the minimum gold.'], FmtMoneyPlain(price), function(v)
					set(info, String2Copper(v) )
					refreshMenu(info)
				end)
			else -- quality groups (0-5)
				set(info, not checked(info) and 0)
			end
		end
		menuNotify = {
			{ text = initText, useParentValue = true, arg1 = 'chat',   arg2 = L['Chat Text'],   		    isNotRadio = true, keepShownOnClick = 1, checked = checked, func = setNotify },
			{ text = initText, useParentValue = true, arg1 = 'combat', arg2 = L['CombatText: Scroll'],   	isNotRadio = true, keepShownOnClick = 1, checked = checked, func = setNotify },
			{ text = initText, useParentValue = true, arg1 = 'crit',   arg2 = L['CombatText: Crit'],    	isNotRadio = true, keepShownOnClick = 1, checked = checked, func = setNotify },
			{ text = initText, useParentValue = true, arg1 = 'msbt',   arg2 = 'MSBT', 	    				isNotRadio = true, keepShownOnClick = 1, checked = checked, func = setNotify },
			{ text = initText, useParentValue = true, arg1 = 'parrot', arg2 = 'Parrot2', 					isNotRadio = true, keepShownOnClick = 1, checked = checked, func = setNotify },
			{ text = initText, useParentValue = true, arg1 = 'sound',  arg2 = L['Sound'],       		    isNotRadio = true, keepShownOnClick = 1, checked = checked, func = setNotify },
			init = function(menu, level)
				local groupKey = getMenuValue(level)
				local value = notify[groupKey] and notify[groupKey].sound
				menu[#menu].hasArrow = value and true or nil
				menu[#menu].menuList = value and menuSounds or nil
			end,
		}
	end

	-- submenu: gold earned by item quality
	local menuGoldQuality
	do
		local function getText(info)
			local quality = info.value
			return format( "%s: %s (%d)", FmtQuality(quality), FmtMoney(stats.moneyByQuality[quality] or 0), stats.countByQuality[quality] or 0)
		end
		menuGoldQuality = {
			{ text = getText, arg2 = getText, notCheckable = true, hasArrow = true, value = 0, menuList = menuLootedItems },
			{ text = getText, arg2 = getText, notCheckable = true, hasArrow = true, value = 1, menuList = menuLootedItems },
			{ text = getText, arg2 = getText, notCheckable = true, hasArrow = true, value = 2, menuList = menuLootedItems },
			{ text = getText, arg2 = getText, notCheckable = true, hasArrow = true, value = 3, menuList = menuLootedItems },
			{ text = getText, arg2 = getText, notCheckable = true, hasArrow = true, value = 4, menuList = menuLootedItems },
		}
	end

	-- submenu: stats maintenance
	local menuStatsMisc = {
		{ text = L['Clear looted items'],  disabled = function() return not next(stats.lootedItems) end, notCheckable = true, func = function()
			addon:ConfirmDialog( L["Are you sure you want to delete all looted items stored in this section ?"], function()
				wipe(stats.lootedItems)
				timeLootedItems = time()
			end)
		end	},
		{ text = L['Clear killed mobs'],  disabled = function() return not next(stats.killedMobs) end, notCheckable = true, func = function()
			addon:ConfirmDialog( L["Are you sure you want to delete all killed mobs stored in this section ?"], function()
				wipe(stats.killedMobs)
			end)
		end	},
		{ text = L['Clear all data'], notCheckable = true, func = function()
			local stats = stats
			addon:ConfirmDialog( L["Are you sure you want to delete all data in this section ?"], function()
				if stats._type then
					config[stats._type][stats._key] = nil  -- zone & daily
				else
					InitDB(stats, DEFDATA, true) -- session & total
				end
				CloseDropDownMenus()
			end)
		end },
	}

	-- submenu: report to
	local menuReportTo
	do
		local titles = {
			daily   = L["Farm Date: %s"],
			zone    = L["Farm Zone: %s"],
		}
		local function channelHidden(info)
			if info.value=='PARTY' then
				return not IsInGroup(LE_PARTY_CATEGORY_HOME)
			elseif info.value=='RAID' then
				return not IsInRaid(LE_PARTY_CATEGORY_HOME)
			elseif info.value=='GUILD' then
				return not GetGuildInfo("player")
			end
		end
		local function reportStats(channel, player)
			SendChatMessage( ':::::::::KiwiFarm Report:::::::::', channel, nil, player )
			if stats._key then
				SendChatMessage( format(titles[stats._type],stats._key), channel, nil, player)
			end
			SendChatMessage( format(L["Farm Time: %s"], FmtDuration(stats_duration)), channel, nil, player )
			SendChatMessage( format(L["Mobs killed: %d"], stats.countMobs), channel, nil, player )
			SendChatMessage( format(L["Items looted: %d"], stats.countItems), channel, nil, player )
			SendChatMessage( format(L["Gold quests: %s"], FmtMoneyPlain(stats.moneyQuests)),  channel, nil, player )
			SendChatMessage( format(L["Gold cash: %s"], FmtMoneyPlain(stats.moneyCash)),  channel, nil, player )
			SendChatMessage( format(L["Gold items: %s"], FmtMoneyPlain(stats.moneyItems)), channel, nil, player )
			SendChatMessage( format(L["Gold/hour: %s"], FmtMoneyPlain(stats_goldhour)),  channel, nil, player )
			SendChatMessage( format(L["Gold total: %s"], FmtMoneyPlain(stats.moneyCash+stats.moneyItems+stats.moneyQuests)), channel, nil, player )
		end
		local function reportChannel(info)
			reportStats(info.value)
		end
		local function reportWhisper(info)
			addon:EditDialog( L["Type Player Name:"], '', function(player)
				player = strtrim(player)
				if player~='' then
					reportStats('WHISPER', player)
				end
			end )
		end
		menuReportTo = {
			{ text = L['Guild'],   notCheckable = true, value = 'GUILD',   hidden = channelHidden, func = reportChannel },
			{ text = L['Party'],   notCheckable = true, value = 'PARTY',   hidden = channelHidden, func = reportChannel },
			{ text = L['Raid'],    notCheckable = true, value = 'RAID',    hidden = channelHidden, func = reportChannel },
			{ text = L['Whisper'], notCheckable = true, value = 'WHISPER', hidden = channelHidden, func = reportWhisper },
		}
	end

	-- submenu: stats
	local menuStats = {
		{ notCheckable = true },
		{ notCheckable = true },
		{ notCheckable = true },
		{ notCheckable = true },
		{ notCheckable = true },
		{ notCheckable = true },
		{ text = L['Looted Items'], notCheckable = true, hasArrow = true, menuList = menuGoldQuality },
		{ text = L['Killed Mobs'],  notCheckable = true, hasArrow = true, menuList = menuKilledMobs  },
		{ text = L['Maintenance'],  notCheckable = true, hasArrow = true, menuList = menuStatsMisc   },
		{ text = L['Report To'],    notCheckable = true, hasArrow = true, menuList = menuReportTo    },
		init = function(menu,level)
			local curTime = time()
			local field = getMenuValue(level)
			stats = config[field] or field
			local money = stats.moneyCash+stats.moneyItems+stats.moneyQuests
			local duration = curTime - (stats.startTime or curTime) + (stats.duration or 0)
			local mhour = duration>0 and floor(money*3600/duration) or 0
			local ftime = (stats.duration or 0) + curTime - (stats.startTime or curTime)
			menu[1].text = format(L["Farm Time: %s"], FmtDuration(ftime))
			menu[2].text = format(L["Gold quests: %s"], FmtMoney(stats.moneyQuests))
			menu[3].text = format(L["Gold cash: %s"], FmtMoney(stats.moneyCash))
			menu[4].text = format(L["Gold items: %s"], FmtMoney(stats.moneyItems))
			menu[5].text = format(L["Gold/hour: %s"], FmtMoney(mhour))
			menu[6].text = format(L["Gold total: %s"], FmtMoney(money))
			menu[7].text = format(L["Items looted (%d)"], stats.countItems)
			menu[8].text = format(L["Mobs killed (%d)"], stats.countMobs)
			stats_duration, stats_goldhour = ftime, mhour
			timeLootedItems = curTime
		end,
	}

	-- submenu: daily stats
	local menuDaily = {	init = function(menu)
		defMenuStart(menu)
		local tim, pre, key = time()
		for i=1,7 do
			key, pre = date("%Y/%m/%d", tim), pre and date("%m/%d", tim) or L['Today']
			local data = config.daily[key]
			if data then
				local money = data and data.moneyCash+data.moneyItems+data.moneyQuests or 0
				defMenuAdd(menu, format('%s: %s', pre, FmtMoney(money)), data, menuStats)
			else
				defMenuAdd(menu, format('%s: -', pre))
			end
			tim = tim - 86400
		end
		defMenuEnd(menu, L['None'])
		while #menu>1 and menu[#menu].value==nil do
			tremove(menu)
		end
	end	}

	-- submenu: zone stats
	local menuZone = {
		init = function(menu)
			defMenuStart(menu)
			for zoneName, data in pairs(config.zone) do
				defMenuAdd(menu, zoneName, data, menuStats)
			end
			defMenuEnd(menu, L['None'])
		end
	}

	-- submenu: data collect
	local menuCollect
	do
		local function checked(info)
			return not collect[info.value][info.arg1]
		end
		local function set(info)
			collect[info.value][info.arg1] = not collect[info.value][info.arg1] or nil
		end
		menuCollect = {
			{ text = L['Total Stats'], notCheckable = true, isTitle = true},
			{ text = L['Detailed mobs info'],  value = 'total', arg1 = 'killedMobs',  keepShownOnClick = 1, isNotRadio = true, checked = checked, func = set },
			{ text = L['Detailed items info'], value = 'total', arg1 = 'lootedItems', keepShownOnClick = 1, isNotRadio = true, checked = checked, func = set },
			{ text = L['Daily Stats'],  notCheckable = true, isTitle = true},
			{ text = L['Detailed mobs info'],  value = 'daily', arg1 = 'killedMobs',  keepShownOnClick = 1, isNotRadio = true, checked = checked, func = set },
			{ text = L['Detailed items info'], value = 'daily', arg1 = 'lootedItems', keepShownOnClick = 1, isNotRadio = true, checked = checked, func = set },
			{ text = L['Zone Stats'],   notCheckable = true, isTitle = true},
			{ text = L['Detailed mobs info'],  value = 'zone',  arg1 = 'killedMobs',  keepShownOnClick = 1, isNotRadio = true, checked = checked, func = set },
			{ text = L['Detailed items info'], value = 'zone',  arg1 = 'lootedItems', keepShownOnClick = 1, isNotRadio = true, checked = checked, func = set },
		}
	end

	-- submenu: reset notification
	local menuResetNotify
	do
		local function checked(info)
			return config.resetsNotify[info.value]
		end
		local function set(info)
			config.resetsNotify[info.value] = (not config.resetsNotify[info.value]) or nil
		end
		local function setMessage(info)
			addon:EditDialog(L['|cFF7FFF72KiwiFarm|r\nSet a message to send to your party or raid when instances are reset. You can leave the field blank to disable the notification.'],
				config.resetsNotify.message,
				function(v) config.resetsNotify.message = strtrim(v)~='' and v or nil; end
			)
		end
		menuResetNotify = {
			{ text = L['Reset Message'],  notCheckable = true, isTitle = true},
			{ text = '', notCheckable = true, func = setMessage },
			{ text = L['Notification Channels'], notCheckable = true, isTitle = true},
			{ text = L['Party'],        value = 'PARTY',        keepShownOnClick = 1, isNotRadio = true, checked = checked, func = set },
			{ text = L['Raid'],         value = 'RAID',         keepShownOnClick = 1, isNotRadio = true, checked = checked, func = set },
			{ text = L['Raid Warning'], value = 'RAID_WARNING', keepShownOnClick = 1, isNotRadio = true, checked = checked, func = set },
			init = function(menu)
				menu[2].text = config.resetsNotify.message or L['(click to set)']
			end,
		}
	end

	-- menu: main
	local menuMain = {
		{ text = L['Kiwi Farm [/kfarm]'], notCheckable = true, isTitle = true },
		{ text = getSessionText, notCheckable = true, func = SessionTogglePause },
		{ text = L['Session Finish'],     notCheckable = true, disabled = function() return not (session.startTime or session.duration) end, func = setSessionFinish },
		{ text = L['Reset Instances'],    notCheckable = true, func = ResetInstances },
		{ text = L['Reset XP Info'],      notCheckable = true, func = LevelingReset, hidden = function() return not isPlayerLeveling end },
		{ text = L['Statistics'],         notCheckable = true, isTitle = true },
		{ text = L['Session'],            notCheckable = true, hasArrow = true, value = 'session', menuList = menuStats },
		{ text = L['Daily'],              notCheckable = true, hasArrow = true, menuList = menuDaily },
		{ text = L['Zones'],              notCheckable = true, hasArrow = true, menuList = menuZone },
		{ text = L['Totals'],             notCheckable = true, hasArrow = true, value = 'total',   menuList = menuStats },
		{ text = L['Resets'],             notCheckable = true, hasArrow = true, menuList = menuResets },
		{ text = L['Settings'],           notCheckable = true, isTitle = true },
		{ text = L['Session Control'], notCheckable = true, hasArrow = true, menuList = {
			{ text = L['Start/Resume session on Login'],   isNotRadio = true, keepShownOnClick = 1, checked = function() return config.farmAutoStart; end, func = function() config.farmAutoStart = (not config.farmAutoStart) or nil; end },
			{ text = L['Finish session on Logout'], isNotRadio = true, keepShownOnClick = 1, checked = function() return config.farmAutoFinish; end, func = function() config.farmAutoFinish = (not config.farmAutoFinish) or nil; end },
			{ text = L['Start session on entering Zones'],  isNotRadio = true, keepShownOnClick = 1, checked = function() return not config.farmDisableZones; end, func = function() config.farmDisableZones = (not config.farmDisableZones) or nil; end, hasArrow = true, menuList = menuZones },
		} },
		{ text = L['Display Info'], notCheckable= true, hasArrow = true, menuList = {
			{ text = L['Lock&Resets'],      value = 'reset',      isNotRadio = true, keepShownOnClick = 1, checked = DisplayChecked, func = SetDisplay },
			{ text = L['Mobs&Items Count'], value = 'count',      isNotRadio = true, keepShownOnClick = 1, checked = DisplayChecked, func = SetDisplay },
			{ text = L['Gold Earned'],      value = 'gold',       isNotRadio = true, keepShownOnClick = 1, checked = DisplayChecked, func = SetDisplay },
			{ text = L['Gold by Quality'],  value = 'quality',    isNotRadio = true, keepShownOnClick = 1, checked = DisplayChecked, func = SetDisplay },
			{ text = L['Gold quests'],      value = 'quests',     isNotRadio = true, keepShownOnClick = 1, checked = DisplayChecked, func = SetDisplay },
			{ text = L['Leveling XP Info'], value = 'experience', isNotRadio = true, keepShownOnClick = 1, checked = DisplayChecked, func = SetDisplay },
		} },
		{ text = L['Prices of Items'], notCheckable = true, hasArrow = true, menuList = {
			{ text = FmtQuality(0), value = 0, notCheckable= true, hasArrow = true, menuList = menuQualitySources },
			{ text = FmtQuality(1), value = 1, notCheckable= true, hasArrow = true, menuList = menuQualitySources },
			{ text = FmtQuality(2), value = 2, notCheckable= true, hasArrow = true, menuList = menuQualitySources },
			{ text = FmtQuality(3), value = 3, notCheckable= true, hasArrow = true, menuList = menuQualitySources },
			{ text = FmtQuality(4), value = 4, notCheckable= true, hasArrow = true, menuList = menuQualitySources },
			{ text = FmtQuality(5), value = 5, notCheckable= true, hasArrow = true, menuList = menuQualitySources },
			{ text = L['Specific Items'], notCheckable= true, hasArrow = true, value = 'specific', menuList = menuPriceItems },
			{ text = L['Ignore enchanting mats'], isNotRadio = true, keepShownOnClick = 1,
				checked = function() return config.ignoreEnchantingMats; end,
				func = function() config.ignoreEnchantingMats = not config.ignoreEnchantingMats or nil; end
			},
		} },
		{ text = L['Notifications'], notCheckable = true, hasArrow = true, menuList = {
			{ text = FmtQuality(0),  value = 0, notCheckable = true, hasArrow = true, menuList = menuNotify },
			{ text = FmtQuality(1),  value = 1, notCheckable = true, hasArrow = true, menuList = menuNotify },
			{ text = FmtQuality(2),  value = 2, notCheckable = true, hasArrow = true, menuList = menuNotify },
			{ text = FmtQuality(3),  value = 3, notCheckable = true, hasArrow = true, menuList = menuNotify },
			{ text = FmtQuality(4),  value = 4, notCheckable = true, hasArrow = true, menuList = menuNotify },
			{ text = FmtQuality(5),  value = 5, notCheckable = true, hasArrow = true, menuList = menuNotify },
			{ text = L['All Items looted'], value = 'price', notCheckable = true, hasArrow = true, menuList = menuNotify },
			{ text = L['Money looted'], value = 'money', notCheckable = true, hasArrow = true, menuList = menuNotify },
		} },
		{ text = L['Appearance'], notCheckable= true, hasArrow = true, menuList = {
			{ text = L['Frame Strata'], hidden = isPlugin, notCheckable= true, hasArrow = true, menuList = {
				{ text = L['HIGH'],    value = 'HIGH',   checked = StrataChecked, func = SetStrata },
				{ text = L['MEDIUM'],  value = 'MEDIUM', checked = StrataChecked, func = SetStrata },
				{ text = L['LOW'],     value = 'LOW',  	 checked = StrataChecked, func = SetStrata },
			} },
			{ text = L['Frame Anchor'], hidden = isPlugin, notCheckable= true, hasArrow = true, menuList = {
				{ text = L['Top Left'],     value = 'TOPLEFT',     checked = AnchorChecked, func = SetAnchor },
				{ text = L['Top Right'],    value = 'TOPRIGHT',    checked = AnchorChecked, func = SetAnchor },
				{ text = L['Bottom Left'],  value = 'BOTTOMLEFT',  checked = AnchorChecked, func = SetAnchor },
				{ text = L['Bottom Right'], value = 'BOTTOMRIGHT', checked = AnchorChecked, func = SetAnchor },
				{ text = L['Left'],   		 value = 'LEFT',   		checked = AnchorChecked, func = SetAnchor },
				{ text = L['Right'],  		 value = 'RIGHT',  		checked = AnchorChecked, func = SetAnchor },
				{ text = L['Top'],    		 value = 'TOP',    		checked = AnchorChecked, func = SetAnchor },
				{ text = L['Bottom'], 		 value = 'BOTTOM', 		checked = AnchorChecked, func = SetAnchor },
				{ text = L['Center'], 		 value = 'CENTER', 		checked = AnchorChecked, func = SetAnchor },
			} },
			{ text = L['Frame Width'], hidden = isPlugin, notCheckable= true, hasArrow = true, menuList = {
				{ text = L['Increase(+)'],   value =  1,  notCheckable= true, keepShownOnClick=1, func = SetWidth },
				{ text = L['Decrease(-)'],   value = -1,  notCheckable= true, keepShownOnClick=1, func = SetWidth },
				{ text = L['Default'],       value =  0,  notCheckable= true, keepShownOnClick=1, func = SetWidth },
			} },
			{ text = L['Frame Margin'], notCheckable= true, hasArrow = true, menuList = {
				{ text = L['Increase(+)'],   value =  1,  notCheckable= true, keepShownOnClick=1, func = SetMargin },
				{ text = L['Decrease(-)'],   value = -1,  notCheckable= true, keepShownOnClick=1, func = SetMargin },
				{ text = L['Default'],       value =  0,  notCheckable= true, keepShownOnClick=1, func = SetMargin },
			} },
			{ text = L['Text Size'], notCheckable= true, hasArrow = true, menuList = {
				{ text = L['Increase(+)'],  value =  1,  notCheckable= true, keepShownOnClick=1, func = SetFontSize },
				{ text = L['Decrease(-)'],  value = -1,  notCheckable= true, keepShownOnClick=1, func = SetFontSize },
				{ text = L['Default (14)'], value =  0,  notCheckable= true, keepShownOnClick=1, func = SetFontSize },
			} },
			{ text = L['Text Font'], notCheckable= true, hasArrow = true, menuList = menuFonts },
			{ text = L['Border Texture'], hidden = isPlugin, notCheckable= true, hasArrow = true, menuList = menuBorderTextures },
			{ text =L['Border color '], hidden = isPlugin, notCheckable = true, hasColorSwatch = true, hasOpacity = true,
				get = function() return unpack(config.borderColor) end,
				set = function(info, ...) config.borderColor = {...}; SetBackground(); end,
			},
			{ text =L['Background color '], notCheckable = true, hasColorSwatch = true, hasOpacity = true,
				get = function() return unpack(config.backColor) end,
				set = function(info, ...) config.backColor = {...}; SetBackground(); end,
			},
		} },
		{ text = L['Miscellaneous'], notCheckable= true, hasArrow = true, menuList = {
			{ text = L['Chat Text Frame'], notCheckable = true, hasArrow = true, menuList = {
				{ text = L['Default'],         value =  0, checked = ChatFrameChecked, func = SetChatFrame },
				{ text = L['Chat Frame'] .. ' 1',  value =  1, checked = ChatFrameChecked, func = SetChatFrame },
				{ text = L['Chat Frame'] .. ' 2',  value =  2, checked = ChatFrameChecked, func = SetChatFrame },
				{ text = L['Chat Frame'] .. ' 3',  value =  3, checked = ChatFrameChecked, func = SetChatFrame },
				{ text = L['Chat Frame'] .. ' 4',  value =  4, checked = ChatFrameChecked, func = SetChatFrame },
				{ text = L['Chat Frame'] .. ' 5',  value =  5, checked = ChatFrameChecked, func = SetChatFrame },
				{ text = L['Chat Frame'] .. ' 6',  value =  6, checked = ChatFrameChecked, func = SetChatFrame },
				{ text = L['Chat Frame'] .. ' 7',  value =  7, checked = ChatFrameChecked, func = SetChatFrame },
				{ text = L['Chat Frame'] .. ' 8',  value =  8, checked = ChatFrameChecked, func = SetChatFrame },
				{ text = L['Chat Frame'] .. ' 9',  value =  9, checked = ChatFrameChecked, func = SetChatFrame },
				{ text = L['Chat Frame'] .. ' 10', value = 10, checked = ChatFrameChecked, func = SetChatFrame },
				{ text = L['Identify Chat Frames'], notCheckable = true, func = ChatFrameIdentify },
			} },
			{ text = L['Money Format'], notCheckable = true, hasArrow = true, menuList = {
				{ text = '999|cffffd70ag|r 99|cffc7c7cfs|r 99|cffeda55fc|r', value = '', 							    checked = MoneyFmtChecked, func = SetMoneyFmt },
				{ text = '999|cffffd70ag|r 99|cffc7c7cfs|r', 				 value = '%d|cffffd70ag|r %d|cffc7c7cfs|r', checked = MoneyFmtChecked, func = SetMoneyFmt },
				{ text = '999|cffffd70ag|r', 								 value = '%d|cffffd70ag|r', 				checked = MoneyFmtChecked, func = SetMoneyFmt },
			} },
			{ text = L['Data Collection'], notCheckable= true, hasArrow = true, menuList = menuCollect },
			{ text = L['Data Maintenance'], notCheckable = true, hasArrow = true, menuList = {
				{ text = L['Wipe All Data!!!'], notCheckable = true, func = function() StatsWipeAll(true) end },
			} },
			{ text = L['Reset Notification'],   notCheckable = true, hasArrow = true, menuList = menuResetNotify },
			{ text = GetNotifyAreaTitle, notCheckable = true, hasArrow = true, menuList = {
				{ text = 'Notification', value = 'Notification', checked = NotifyAreaChecked, func = SetNotifyArea },
				{ text = 'Incoming',     value = 'Incoming',     checked = NotifyAreaChecked, func = SetNotifyArea },
				{ text = 'Outgoing',     value = 'Outgoing',     checked = NotifyAreaChecked, func = SetNotifyArea },
				{ text = GetNotifyArea,  value = '',             checked = NotifyAreaChecked, func = SetNotifyArea },
			} },
		} },
		{ text = L['System'], notCheckable = true, hasArrow = true, menuList = {
			{ text = L['Details Plugin'], isNotRadio = true, keepShownOnClick = 1, checked = function() return config.details end,
					func = function()
						local msg = config.details and
									L["KiwiFarm stats will be displayed in a standalone window. Are you sure you want to disable KiwiFarm Details Plugin?"] or
						            L["KiwiFarm stats will be displayed in a Details window. Are you sure you want to enable KiwiFarm Details Plugin?"]
						addon:ConfirmDialog( msg, function() config.details = not config.details or nil; ReloadUI(); end)
					end,
			},
			{ text = L['Profile per Character'], isNotRadio = true, keepShownOnClick = 1, checked = function() return root.profilePerChar[charKey] end,
					func = function() addon:ConfirmDialog( L["UI must be reloaded. Are you Sure?"], function()
							root.profilePerChar[charKey] = not root.profilePerChar[charKey] or nil; ReloadUI();
					end) end,
			},
		} },
		{ text = L['Hide Window'], notCheckable = true, hidden = function() return not openedFromMain or addon.plugin~=nil end, func = function() UpdateFrameVisibility(false); end },
	}
	function addon:ShowMenu(fromMain)
		openedFromMain = fromMain
		showMenu(menuMain, menuFrame, "cursor", 0 , 0)
	end
end
