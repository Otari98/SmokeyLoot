SmokeyLoot = SmokeyLoot or {}
local L = SmokeyLoot.L
local Sauce = PizzaSauce

local SmokeyItem = {}
SmokeyLoot.Item = SmokeyItem

SmokeyLoot.Sounds = {
	dropped = { "choir", "alert", "rizz", "drumroll", "zelda-item", "soad-wake-up" },
	won = { "jackpot", "mission-complete", "confetti", "duck", "congrats", "epicsaxguy", "gigachad-phonk", "money", "livesey" },
	lost = { "sad", "wasted", "not-fine", "spongebob", "pacman", "loser-tune", "loser-horn", "mario", "bo-womp", "titanic", "meow", "guts", "sad-trumpet" },
	outrolled = { "faaah", "fart", "bruh", "shocked", "hell-nah", "oof", "bo-womp", "wth", "oh-no", "oh-nou", "nope" },
	rolled69 = { "noice", "nice" },
	rolled1 = { "faaah", "bruh", "shocked", "hell-nah", "oof", "haha", "wasted", "omg", "sad-trumpet", "bo-womp", "wth" },
	rolled100 = { "drop", "mlg-ohhh", "mlg-legolas", "headshot", "mlg", "turn-down-for-what", "damn-son", "gigachad" },
	unwinnable = { "stupid-boy", "are-you-stupid", "freeman-you-fool", "bruh", "bo-womp", "huh", "confused-song", "nope", "crazy" },
}

SmokeyLoot.fmt = {
	trade = "|cffffffff|Hplayer:%s|h[%s]|h|r (%d %s) trade %s to |cffffffff|Hplayer:%s|h[%s]|h|r (%d %s)",
	tradeWhisper = "Please, trade %s to |cffffffff|Hplayer:%s|h[%s]|h|r after collecting transmog appearance. <3",
	win = "|cffffffff|Hplayer:%s|h[%s]|h|r wins %s (%d %s)",
}

SmokeyLoot.Patterns = {
	newMaster = string.gsub(ERR_NEW_LOOT_MASTER_S, "%%s", "(.+)"), -- "(.+) is now the loot master."
	rollResult = string.gsub(string.gsub(RANDOM_ROLL_RESULT, "%%s", "(.+)"), "%%d %(%%d%-%%d%)", "(%%d+) %%((%%d+)%%-(%%d+)%%)"), -- "(.+) rolls (%d+) %((%d+)%-(%d+)%)"
	memberJoined = string.gsub(ERR_RAID_MEMBER_ADDED_S, "%%s", "(.+)"), -- "(.+) has joined the raid group"
	memberLeft = string.gsub(ERR_RAID_MEMBER_REMOVED_S, "%%s", "(.+)"), -- "(.+) has left the raid group"
	resist = string.gsub(string.gsub(ITEM_RESIST_SINGLE, "%%c%%d", "+(%%d+)"), "%%s", ".+"), -- "+(%d+) .+ Resistance"
	classes = string.gsub(ITEM_CLASSES_ALLOWED, "%%s", "(.*)"), -- "Classes: (.*)"
	minLevel = string.gsub(ITEM_MIN_LEVEL, "%%d", "(.*)"), -- "Requires Level (.*)"
}

SmokeyLoot.CurrentTab = "DATABASE"

SmokeyLoot.AddonName = "SmokeyLoot"
SmokeyLoot.AddonMessageMaxLength = 255 - string.len(SmokeyLoot.AddonName.."\t")

SmokeyLoot.CurrentLootSource = nil
SmokeyLoot.Master = nil
SmokeyLoot.PullingFrom = nil
SmokeyLoot.DBSyncInProgress = false
SmokeyLoot.InitiatedDBSync = false
SmokeyLoot.DBSyncInitiator = nil
SmokeyLoot.Pushing = false
SmokeyLoot.GotResponse = false

local LootButtonsMax = 6
local MaxEntries = 32

SmokeyLoot.SearchResult = {}
SmokeyLoot.AlreadyRolled = {}
SmokeyLoot.MyHRItemIDs = {}

SmokeyLoot.OfficerRanks = {
	["Dank Sparrow"] = 0,
	["Lieutenant Kush"] = 1,
	["Hemp Corsair"] = 2,
}

SmokeyLoot.BongRank = 3

SmokeyLoot.AltRanks = {
	["Swab Toker"] = 7,
	["Hemp Corsair"] = SmokeyLoot.OfficerRanks["Hemp Corsair"],
}

SmokeyLoot.ClassColors = {}
for class, color in pairs(RAID_CLASS_COLORS) do
	SmokeyLoot.ClassColors[class] = string.format("|cff%02x%02x%02x", color.r * 255, color.g * 255, color.b * 255)
end

SmokeyLoot.BlacklistItems = {
	[20739] = true, -- Mechanical Horse
	[36550] = true, -- Spotted Qiraji Battle Tank
	[36551] = true, -- Black Drake
	[92080] = true, -- Molten Corehound
	[36666] = true, -- Plagued Riding Spider
	[19902] = true, -- Swift Zulian Tiger
	[19872] = true, -- Armored Razzashi Raptor
	[92082] = true, -- Felforged Dreadhound
	[30018] = true, -- Emerald Drake
	[30017] = true, -- Onyxian Drake
	[17966] = true, -- Onyxia Hide Backpack
}

SmokeyLoot.RankPrioItems = {
	[61184] = true, -- The Scythe of Elune
}

local Rolls = { HR = {}, SR = {}, MS = {}, OS = {}, TMOG = {}, }
local RollWeights = { HR = 4, SR = 3, MS = 2, OS = 1, TMOG = 1 }

local SmokeyAddonVersions = {}

local function printf(f, ...)
	DEFAULT_CHAT_FRAME:AddMessage("|cffabd473[SmokeyLoot]|r "..string.format(tostring(f), unpack(arg)))
end

local function debugprint(...)
	if not SmokeyLootConfig.debugMessages then return end
	for i = 1, table.getn(arg) do arg[i] = tostring(arg[i]) end
	DEFAULT_CHAT_FRAME:AddMessage("["..string.format("%.3f", GetTime()).."] "..table.concat(arg, " "))
end

local function debugprintf(fmt, ...)
	if not SmokeyLootConfig.debugMessages then return end
	DEFAULT_CHAT_FRAME:AddMessage("["..string.format("%.3f", GetTime()).."] "..string.format(tostring(fmt), unpack(arg)))
end

local function strsplit(str, delimiter)
	if not str then return {} end
	local splitresult = {}
	local from = 1
	local delim_from, delim_to = string.find(str, delimiter, from, true)
	while delim_from do
		table.insert(splitresult, string.sub(str, from, delim_from - 1))
		from = delim_to + 1
		delim_from, delim_to = string.find(str, delimiter, from, true)
	end
	table.insert(splitresult, string.sub(str, from))
	return splitresult
end

local function strtrim(s)
	return (string.gsub(s or "", "^%s*(.-)%s*$", "%1"))
end

local function arraywipe(arr)
	if type(arr) ~= "table" then return end
	for i = table.getn(arr), 1, -1 do table.remove(arr, i) end
end

local function listwipe(list)
	for k in pairs(list) do
		if type(list[k]) == "table" then
			for k2 in pairs(list[k]) do list[k][k2] = nil end
		else
			list[k] = nil
		end
	end
end

local function tsize(t)
	if type(t) ~= "table" then return 0 end
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n
end

local function copytable(orig)
    if type(orig) ~= "table" then return orig end
    local copy = {}
    for k, v in pairs(orig) do copy[k] = copytable(v) end
    return copy
end

function SmokeyItem:Reset()
	self.id = nil
	self.link = nil
	self.slot = nil
	self.winner = nil
	self.winType = nil
	self.winRoll = 0
	self.tmogWinner = nil
	self.tmogWinRoll = 0
	self.tmogIgnored = false
	self.lowestPlus = 420
	self.lowestHR = 420
	self.lootSource = nil
	self.givenTo = nil
	self.candidates = ""
	self.choise = nil
	listwipe(Rolls)
end

SmokeyItem:Reset()

local function compare(a, b)
    if a.enabled == true and b.enabled == false then return true end
    if a.enabled == false and b.enabled == true then return false end
    if a.itemID == 0 and b.itemID ~= 0 then return true end
    if a.itemID == b.itemID then
        if a.bonus == b.bonus then
            return a.char < b.char
        end
        return a.bonus > b.bonus
    end
    local itemNameA = (GetItemInfo(a.itemID)) or ""
    local itemNameB = (GetItemInfo(b.itemID)) or ""
    return itemNameA < itemNameB
end

local function find(array, value)
	if type(array) ~= "table" then return end
	for i = 1, table.getn(array) do
		if type(array[i]) == "table" then
			for k in pairs(array[i]) do
				if array[i][k] == value then return i end
			end
		elseif array[i] == value then
			return i
		end
	end
	return nil
end

local ScanTooltip = CreateFrame("GameTooltip", "SmokeyLootScanTooltip", nil, "GameTooltipTemplate")
ScanTooltip:SetOwner(WorldFrame, "ANCHOR_NONE")

local function CacheItem(id)
	if not tonumber(id) or tonumber(id) == 0 then return nil end
	if not GetItemInfo(id) then
		ScanTooltip:SetOwner(WorldFrame, "ANCHOR_NONE")
		ScanTooltip:SetHyperlink("item:"..id)
		return false
	end
	return true
end

local function IsRed(r, g, b)
	if not (r and g and b) then return false end
	return r > 0.9 and g < 0.2 and b < 0.2
end

function SmokeyLoot.CanRollTransmog(itemID, unit)
	itemID = tonumber(itemID)
	if not itemID then return false end

	if not unit then unit = "player" end

	local itemName, itemLink, itemQuality, itemLevel, itemType, itemSubType, itemCount, itemEquipLoc, itemTexture = GetItemInfo(itemID)

	-- not equippable
	if not itemEquipLoc or not SmokeyLoot.TransmogInvTypes[itemEquipLoc] then return false end

	-- check collection status if Tmog installed
	if TMOG_CACHE and unit == "player" then
		for slot, collected in pairs(TMOG_CACHE) do
			if collected[itemID] then return false end
		end
	end

	-- every class can equip off hand frills
	if itemEquipLoc == "INVTYPE_HOLDABLE" then return true end

	local class, enClass = UnitClass(unit)
	local _, race = UnitRace(unit)

	-- check itemSubTypes for our class
	if not SmokeyLoot.SubTypesForClass[enClass][itemSubType] and not (enClass == "PRIEST" and race == "NightElf" and itemSubType == L["Bows"]) then return false end

	-- some bullshit combination
	if itemType == L["Weapon"] and itemSubType == L["Miscellaneous"] then return false end

	-- check if it is off-hand weapon
	local canDualWeild = enClass == "WARRIOR" or enClass == "ROGUE" or enClass == "HUNTER"
	if not canDualWeild and itemEquipLoc == "INVTYPE_WEAPONOFFHAND" then return false end

	-- check if its class restricted
	ScanTooltip:SetOwner(WorldFrame, "ANCHOR_NONE")
	ScanTooltip:ClearLines()
	ScanTooltip:SetHyperlink("item:"..itemID)
	local numLines = ScanTooltip:NumLines()
	numLines = (numLines < 15) and numLines or 15

	for i = 1, numLines do
		local textLeft = _G[ScanTooltip:GetName().."TextLeft"..i]
		if textLeft then
			local text = textLeft:GetText()
			local _, _, classesAllowed = string.find(text or "", SmokeyLoot.Patterns.classes)
			if classesAllowed and not string.find(classesAllowed, class, 1, true) then return false end
		end
	end

	-- all checks passed
	return true
end

function SmokeyLoot.CanRollMS(itemID, unit)
	itemID = tonumber(itemID)
	if not itemID then return nil end
	
	-- Fashion Coin
	if itemID == 51217 then return false end

	if not unit then unit = "player" end

	local itemName, itemLink, itemQuality, itemLevel, itemType, itemSubType, itemCount, itemEquipLoc, itemTexture = GetItemInfo(itemID)
	
	if itemType == L["Recipe"] or itemType == L["Container"] or itemType == L["Trade Goods"] then
		return false
	end

	local class, enClass = UnitClass(unit)
	
	if (itemType == L["Armor"] or itemType == L["Weapon"]) and itemEquipLoc ~= "" then
		if not SmokeyLoot.SubTypesForClass[enClass][itemSubType] then return false end
	end

	local tooltipName = ScanTooltip:GetName()
	
	for i = 2, 15 do
		_G[tooltipName.."TextLeft"..i]:SetTextColor(0, 0, 0)
		_G[tooltipName.."TextRight"..i]:SetTextColor(0, 0, 0)
	end
	
	ScanTooltip:SetOwner(WorldFrame, "ANCHOR_NONE")
	ScanTooltip:ClearLines()
	ScanTooltip:SetHyperlink("item:"..itemID)
	local numLines = ScanTooltip:NumLines()
	numLines = (numLines < 15) and numLines or 15
	for i = 2, numLines do
		local textLeft = _G[tooltipName.."TextLeft"..i]
		local textRight = _G[tooltipName.."TextRight"..i]
		local rL, gL, bL = textLeft:GetTextColor()
		local rR, gR, bR = textRight:GetTextColor()
		local text = textLeft:GetText() or ""
		local _, _, classesAllowed = string.find(text, SmokeyLoot.Patterns.classes)
		local minLevel = string.find(text, SmokeyLoot.Patterns.minLevel)
		if classesAllowed then
			if not string.find(classesAllowed, class, 1, true) then return false end
		end
		if string.find(text, L.mount, 1, true) or string.find(text, L.companion, 1, true) or string.find(text, L.toy, 1, true) then
            return false
        end
		if unit == "player" and (IsRed(rL, gL, bL) or IsRed(rR, gR, bR)) and not minLevel then return false end
	end

	return true
end

function SmokeyLoot.IsBongoAlt(name)
	-- if not SMOKEYLOOT.GUILD[name] then return false end
	-- if not SMOKEYLOOT.GUILD[name].main then return false end
	-- if not SMOKEYLOOT.GUILD[name].rankName then return false end
	-- if not AltRanks[SMOKEYLOOT.GUILD[name].rankName] then return false end

	-- local mainInfo = SMOKEYLOOT.GUILD[SMOKEYLOOT.GUILD[name].main]
	-- if not mainInfo then return false end

	-- if tonumber(mainInfo.rankIndex) then
	-- 	return tonumber(mainInfo.rankIndex) <= BongRank
	-- end

	-- return false
end

function SmokeyLoot.IsOfficer(name)
	if not name or name == UnitName("player") then
		local _, myRank = GetGuildInfo("player")
		return IsInGuild() and SmokeyLoot.OfficerRanks[myRank] ~= nil
	else
		local member = SMOKEYLOOT.GUILD[name]
		if member and member.rankName then
			return SmokeyLoot.OfficerRanks[member.rankName] ~= nil
		end
	end
end

local function IsMasterLooter()
	local method, partyIndex = GetLootMethod()
	return method == "master" and partyIndex == 0
end

local DelayFrame = CreateFrame("Frame")
local FuncQueue = {}
DelayFrame.dbElapsed = nil
DelayFrame.dbTimeout = 5

local function QueueFunction(delay, func)
	table.insert(FuncQueue, { executeTime = GetTime() + delay, func = func })
end

DelayFrame:SetScript("OnUpdate", function()
	if DelayFrame.dbElapsed and SmokeyLoot.PullingFrom then
		DelayFrame.dbElapsed = DelayFrame.dbElapsed + arg1
		if DelayFrame.dbElapsed >= DelayFrame.dbTimeout then
			DelayFrame.dbElapsed = nil
			SmokeyLoot.PullingFrom = nil
			SmokeyLoot.InitiatedDBSync = false
			SmokeyLoot.DBSyncInProgress = false
            SmokeyLoot.GotResponse = false
			SmokeyLootFrameProgressBar:Hide()
			SmokeyLootPullButton:Show()
			SmokeyLootPullButton:Enable()
			SmokeyLoot.UpdateFrame()
			printf("Database transfer aborted - timed out.")
		end
	end
	if not FuncQueue[1] then return end
	if GetTime() >= FuncQueue[1].executeTime then
		FuncQueue[1].func()
		table.remove(FuncQueue, 1)
	end
end)

local function LootPopupOnUpdate()
    local id = SmokeyItem.id

	if not GetItemInfo(id) then
		SmokeyLootPopupFrameMS:EnableMouse(false)
		SmokeyLootPopupFrameMS:SetAlpha(0.5)
		SmokeyLootPopupFrameTmog:EnableMouse(false)
		SmokeyLootPopupFrameTmog:SetAlpha(0.5)
		return
	end

    local itemString = SmokeyLootPopupFrameIconFrame.itemString
    local link = SmokeyLootPopupFrameIconFrame.link
    if not link and itemString then
        local name, itemLink, quality, itemLevel, itemType, itemSubType, itemCount, itemEquipLoc, texture = GetItemInfo(itemString)
        local r, g, b, color = GetItemQualityColor(quality)
        link = string.format("%s|H%s|h[%s]|h|r", color, itemString, name)
        SmokeyItem.link = link
        SmokeyLootPopupFrameIconFrame.link = link
        SmokeyLootPopupFrameIconFrameIcon:SetTexture(texture)
        SmokeyLootPopupFrameName:SetText(name)
        SmokeyLootPopupFrameName:SetTextColor(r, g, b)
    end

	if SmokeyLoot.CanRollTransmog(id) then
		SmokeyLootPopupFrameTmog:EnableMouse(true)
		SmokeyLootPopupFrameTmog:SetAlpha(1)
	else
		SmokeyLootPopupFrameTmog:EnableMouse(false)
		SmokeyLootPopupFrameTmog:SetAlpha(0.5)
	end

	if SmokeyLoot.CanRollMS(id) then
		SmokeyLootPopupFrameMS:EnableMouse(true)
		SmokeyLootPopupFrameMS:SetAlpha(1)
	else
		SmokeyLootPopupFrameMS:EnableMouse(false)
		SmokeyLootPopupFrameMS:SetAlpha(0.5)
	end

	SmokeyLootPopupFrame:SetScript("OnUpdate", nil)
end

local LootSourceFrame = CreateFrame("Frame", "SmokeyLootLootSourceFrame", WorldFrame)
LootSourceFrame:Hide()
LootSourceFrame.elapsed = 0
LootSourceFrame:SetScript("OnUpdate", function(self, elapsed)
	if not self then self = this end
	if not elapsed then elapsed = arg1 end
	self.elapsed = self.elapsed + elapsed
	if self.elapsed < 0.2 then return end
	self.elapsed = 0
	local guid = SmokeyItem.lootSource
	if guid and guid ~= "chest" then
		if not UnitExists(guid) or not UnitIsDead(guid) then
			SmokeyLoot.CancelRoll()
		end
	end
end)

function SmokeyLoot.OnLoad()
	table.insert(UISpecialFrames, "SmokeyLootFrame")
	table.insert(UISpecialFrames, "SmokeyLootDialogFrame")
	SmokeyLootFrame:RegisterForDrag("LeftButton")
	SmokeyLootFrame:RegisterEvent("ADDON_LOADED")
	SmokeyLootFrame:RegisterEvent("GUILD_ROSTER_UPDATE")
	SmokeyLootFrame:RegisterEvent("CHAT_MSG_ADDON")
	SmokeyLootFrame:RegisterEvent("CHAT_MSG_SYSTEM")
	SmokeyLootFrame:RegisterEvent("PARTY_MEMBERS_CHANGED")
	SmokeyLootFrame:RegisterEvent("PARTY_LEADER_CHANGED")
	SmokeyLootFrame:RegisterEvent("PARTY_LOOT_METHOD_CHANGED")
	SmokeyLootFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
	SmokeyLootFrame:RegisterEvent("RAID_ROSTER_UPDATE")
    SmokeyLootFrame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
	PanelTemplates_SetNumTabs(SmokeyLootFrame, 3)
	PanelTemplates_SetTab(SmokeyLootFrame, 1)
end

function SmokeyLoot.RegisterTargetEvents()
	local method, partyIndex, raidIndex = GetLootMethod()
	local inInstance, instanceType = IsInInstance()
	if method ~= "master" and GetNumRaidMembers() > 0 and inInstance and instanceType == "raid" and table.getn(SMOKEYLOOT.RAID) > 0 and IsRaidLeader() then
		if not SmokeyLootFrame.targetEvents then
			SmokeyLootFrame:RegisterEvent("PLAYER_TARGET_CHANGED")
			debugprint("registered PLAYER_TARGET_CHANGED")
			SmokeyLootFrame.targetEvents = true
		end
	else
		if SmokeyLootFrame.targetEvents then
			SmokeyLootFrame:UnregisterEvent("PLAYER_TARGET_CHANGED")
			debugprint("unregistered PLAYER_TARGET_CHANGED")
			SmokeyLootFrame.targetEvents = false
		end
	end
end

function SmokeyLoot.RegisterLootEvents()
    if IsMasterLooter() then
        if not SmokeyLootFrame.lootEvents then
            SmokeyLootFrame.lootEvents = true
            SmokeyLootFrame:RegisterEvent("OPEN_MASTER_LOOT_LIST")
            SmokeyLootFrame:RegisterEvent("LOOT_SLOT_CLEARED")
            SmokeyLootFrame:RegisterEvent("LOOT_OPENED")
            SmokeyLootFrame:RegisterEvent("LOOT_CLOSED")
            if LootFrame:IsShown() then
                SmokeyLoot.OnEvent("LOOT_OPENED")
            end
            debugprint("Loot events registered")
        end
    else
        if SmokeyLootFrame.lootEvents then
            SmokeyLootFrame.lootEvents = false
            SmokeyLootFrame:UnregisterEvent("OPEN_MASTER_LOOT_LIST")
            SmokeyLootFrame:UnregisterEvent("LOOT_SLOT_CLEARED")
            SmokeyLootFrame:UnregisterEvent("LOOT_OPENED")
            SmokeyLootFrame:UnregisterEvent("LOOT_CLOSED")
            if SmokeyLootMLFrame:IsShown() then
                SmokeyLoot.OnEvent("LOOT_CLOSED")
            end
            debugprint("Loot events unregistered")
        end
    end
end

function SmokeyLoot.RegisterBossEvents()
    local inInstance, instanceType = IsInInstance()
    local zone = GetRealZoneText()
    if inInstance and instanceType == "raid" and SmokeyLoot.Raids[zone] then
        if table.getn(SMOKEYLOOT.RAID) > 0 and not SmokeyLootFrame.bossEvents and SMOKEYLOOT.RAID.instance then
            SmokeyLootFrame:RegisterEvent("CHAT_MSG_COMBAT_HOSTILE_DEATH")
            SmokeyLootFrame:RegisterEvent("CHAT_MSG_MONSTER_YELL")
            debugprint("Registered boss death events")
        end
    else
        if SmokeyLootFrame.bossEvents then
            SmokeyLootFrame:UnregisterEvent("CHAT_MSG_COMBAT_HOSTILE_DEATH")
            SmokeyLootFrame:UnregisterEvent("CHAT_MSG_MONSTER_YELL")
            debugprint("Unregistered boss death events")
        end
    end
end

local lookup = {}
SmokeyLoot.IncomingDB = {}
function SmokeyLoot.OnEvent(event, arg1, arg2, arg3, arg4)
	if event == "ADDON_LOADED" then
		if arg1 ~= SmokeyLoot.AddonName then return end
		this:UnregisterEvent(event)

		if not SMOKEYLOOT then SMOKEYLOOT = {} end
		if not SMOKEYLOOT.DATABASE then SMOKEYLOOT.DATABASE = { date = 0 } end
		if not SMOKEYLOOT.HR then SMOKEYLOOT.HR = {} end
		if not SMOKEYLOOT.GUILD then SMOKEYLOOT.GUILD = {} end
		if not SMOKEYLOOT.RAID then SMOKEYLOOT.RAID = {} end
		if not SmokeyLootConfig then SmokeyLootConfig = {} end
		SmokeyLootConfig.sounds = SmokeyLootConfig.sounds == nil and true or SmokeyLootConfig.sounds
		SmokeyLootConfig.debugMessages = SmokeyLootConfig.debugMessages == nil and false or SmokeyLootConfig.debugMessages
		SmokeyLootConfig.alerts = SmokeyLootConfig.alerts == nil and true or SmokeyLootConfig.alerts

		SmokeyLootMinimapButton:ClearAllPoints()
		SmokeyLootMinimapButton:SetPoint("CENTER", UIParent, "BOTTOMLEFT", unpack(SMOKEYLOOT.POSITION or {SmokeyLootMinimapButton:GetCenter()}))

		SmokeyLoot.EnableRaidControls()
		SmokeyLoot.UpdateHR()

		for _, data in ipairs(SMOKEYLOOT.DATABASE) do
			CacheItem(data.itemID)
		end
		GuildRoster()

	elseif event == "GUILD_ROSTER_UPDATE" then
		-- debugprint(event, arg1)
		if arg1 then return end

		if not SMOKEYLOOT then SMOKEYLOOT = {} end
		if not SMOKEYLOOT.GUILD then SMOKEYLOOT.GUILD = {} end

		listwipe(lookup)
		for i = 1, GetNumGuildMembers(true) do
			local name, rank, rankIndex, level, class, zone, note, officerNote, online, status = GetGuildRosterInfo(i)
			if name then
				lookup[name] = true
				if not SMOKEYLOOT.GUILD[name] then SMOKEYLOOT.GUILD[name] = {} end
				SMOKEYLOOT.GUILD[name].rankName = rank
				SMOKEYLOOT.GUILD[name].rankIndex = rankIndex
				SMOKEYLOOT.GUILD[name].class = strupper(class)
				SMOKEYLOOT.GUILD[name].main = SmokeyLoot.AltRanks[rank] and strtrim(string.lower(officerNote)) ~= "guild bank" and strtrim(string.gsub(officerNote, "%..*", "")) or nil
			end
		end

		for name in pairs(SMOKEYLOOT.GUILD) do
			if not lookup[name] then SMOKEYLOOT.GUILD[name] = nil end
		end

		if SmokeyLootFrame:IsShown() then
			SmokeyLoot.UpdateFrame()
		end

	elseif event == "PARTY_LOOT_METHOD_CHANGED" then
		SmokeyLoot.Master = SmokeyLoot.GetLootMasterName()
		-- debugprint(event, "master:", Master)
		SmokeyLoot.EnableRaidControls()
		SmokeyLoot.RegisterTargetEvents()
        SmokeyLoot.RegisterLootEvents()

	elseif event == "RAID_ROSTER_UPDATE" then
		-- debugprint(event)
		SmokeyLoot.UpdateRollers()
		SmokeyLoot.EnableRaidControls()
		SmokeyLoot.RegisterTargetEvents()
		
	elseif event == "PLAYER_ENTERING_WORLD" then
		local isMLmethod
		SmokeyLoot.Master, isMLmethod = SmokeyLoot.GetLootMasterName()
		if isMLmethod and (not SmokeyLoot.Master or SmokeyLoot.Master == UNKNOWN) then
			SendAddonMessage(SmokeyLoot.AddonName, "GET_ML", "RAID")
		end
		SmokeyLoot.RegisterTargetEvents()
        SmokeyLoot.RegisterLootEvents()
        SmokeyLoot.RegisterBossEvents()
        debugprint(event, "master:", SmokeyLoot.Master, "isMLmethod:", isMLmethod)
    
    elseif event == "ZONE_CHANGED_NEW_AREA" then
        SmokeyLoot.RegisterBossEvents()

    elseif event == "CHAT_MSG_COMBAT_HOSTILE_DEATH" or event == "CHAT_MSG_MONSTER_YELL" then
        -- check if encounter ends
        local dead
        if event == "CHAT_MSG_MONSTER_YELL" and arg1 == SmokeyLoot.EncounterEndBossYell then
            dead = "Majordomo Executus"
        end
        if not dead then
            for name in pairs(SmokeyLoot.RaidFromBossName) do
                if arg1 == string.format(UNITDIESOTHER, name) then
                    dead = name; break
                end
            end
        end
        if dead then
            SMOKEYLOOT.RAID.bossesLeft = math.max(0, SMOKEYLOOT.RAID.bossesLeft - 1)
            debugprintf("%s [%s] bossesLeft %d", event, dead, SMOKEYLOOT.RAID.bossesLeft)
        end

	elseif event == "CHAT_MSG_SYSTEM" then
		local _, _, newMaster = string.find(arg1, SmokeyLoot.Patterns.newMaster)

		if newMaster then
			SmokeyLoot.Master = newMaster
			debugprint(event, arg1, "master:", SmokeyLoot.Master)
			SmokeyLoot.EnableRaidControls()
			return
		end

		local isMaster = IsMasterLooter()
		local _, _, joined = string.find(arg1, SmokeyLoot.Patterns.memberJoined)
		-- local _, _, left = strfind(arg1, Patterns.memberLeft)
		if joined then
			if not isMaster then return end

			for k, v in ipairs(SMOKEYLOOT.RAID) do
				if v.char == joined then
					v.enabled = true
					table.sort(SMOKEYLOOT.RAID, compare)
					SmokeyLoot.PushRaid()
					if SmokeyLootFrame:IsShown() then
						SmokeyLoot.UpdateFrame()
					end
					return
				end
			end

			table.insert(SMOKEYLOOT.RAID, {
				bonus = 0,
				itemID = 0,
				char = joined,
				pluses = 0,
				enabled = true,
			})
			table.sort(SMOKEYLOOT.RAID, compare)
			SmokeyLoot.PushRaid()

			printf("%s was not in the raid list, fill their SR info ASAP!", joined)

			if SmokeyLootFrame:IsShown() then
				SmokeyLoot.UpdateFrame()
			end

			return
		end

		if not SmokeyItem.id then return end
        
		-- Reading rolls from chat
		local _, _, player, roll, min, max = string.find(arg1, SmokeyLoot.Patterns.rollResult)
		roll, min, max = tonumber(roll), tonumber(min), tonumber(max)
		debugprint(event, "player:", player, "roll:", roll, "max:", max, "AlreadyRolled:", SmokeyLoot.AlreadyRolled[player])

		if isMaster and SmokeyLoot.AlreadyRolled[player] then
			printf("%s already rolled on %s.", player, SmokeyItem.link)
		end

		if player and roll and max and not SmokeyLoot.AlreadyRolled[player] then
			if not string.find(SmokeyItem.candidates, player, 1, true) then
				if isMaster then
					printf("%s is not a candidate for %s.", player, SmokeyItem.link)
				end
				return
			end
			local index
			for k, v in ipairs(SMOKEYLOOT.RAID) do
				if v.char == player then
					index = k
				end
			end
			-- try to find player in raid roster in case we cant find in RAID table and add them
			if not index then
				local found = false
				for i = 1, 40 do
					if UnitName("raid"..i) == player then
						found = true
						break
					end
				end

				if not found then
					return
				end

				table.insert(SMOKEYLOOT.RAID, {
					bonus = 0,
					itemID = 0,
					char = player,
					pluses = 0,
					enabled = true,
				})
				table.sort(SMOKEYLOOT.RAID, compare)

				SmokeyLoot.PushRaid()

				for k, v in ipairs(SMOKEYLOOT.RAID) do
					if v.char == player then
						index = k
					end
				end
				if isMaster then
					printf("%s was not in the raid list, fill their SR info ASAP!", player)
				end
				if SmokeyLootFrame:IsShown() then
					SmokeyLoot.UpdateFrame()
				end
			end

			if not index then
				return
			end

			local rollType
			if max > 100 then rollType = "HR"
			elseif max == 100 then rollType = "SR"
			elseif max == 99 then rollType = "MS"
			elseif max == 98 then rollType = "OS"
			elseif max == 97 then rollType = "TMOG"
			else return end

			if rollType == "HR" then
				local isAllowed = false
				for k, v in ipairs(SMOKEYLOOT.DATABASE) do
					if v.itemID == SmokeyItem.id and v.char == player and v.bonus == max then
						isAllowed = true
						break
					end
				end

				if isAllowed then
					if max < SmokeyItem.lowestHR then
						SmokeyItem.lowestHR = max
						listwipe(Rolls.HR)
					end
					if max == SmokeyItem.lowestHR then
						Rolls.HR[player] = roll
					end
				elseif isMaster then
					printf("%s is not allowed to roll HR on %s.", player, SmokeyItem.link)
				end

			elseif rollType == "SR" then
				local isAllowed = false
				for k, v in ipairs(SMOKEYLOOT.RAID) do
					if v.itemID == SmokeyItem.id and v.char == player then
						Rolls.SR[player] = roll + (v.bonus ~= -1 and v.bonus or 0)
						isAllowed = true
						break
					end
				end

				if not isAllowed and isMaster then
					printf("%s is not allowed to roll SR on %s.", player, SmokeyItem.link)
				end

			elseif rollType == "MS" then
				local isAllowed = false
				for i = 1, 40 do
					if UnitName("raid"..i) == player then
						isAllowed = SmokeyLoot.CanRollMS(SmokeyItem.id, "raid"..i)
						break
					end
				end

				if isAllowed then
                    if bit.band(SMOKEYLOOT.RAID.flags, SmokeyLoot.RAID_FLAG_PLUS_ONE) == 0 or SMOKEYLOOT.RAID[index].pluses == SmokeyItem.lowestPlus then
						Rolls.MS[player] = roll
					elseif SMOKEYLOOT.RAID[index].pluses < SmokeyItem.lowestPlus then
						SmokeyItem.lowestPlus = SMOKEYLOOT.RAID[index].pluses
						Rolls.MS[player] = roll
						-- discard rolls with higher pluses than new lowest plus
						for k, v in pairs(Rolls.MS) do
							for k2, v2 in ipairs(SMOKEYLOOT.RAID) do
								if v2.char == k and v2.pluses > SmokeyItem.lowestPlus then
									Rolls.MS[k] = nil
								end
							end
						end
					end
				elseif isMaster then
					printf("%s is not allowed to roll MS on %s.", player, SmokeyItem.link)
				end

			elseif rollType == "OS" then
				Rolls.OS[player] = roll

			elseif rollType == "TMOG" then
				local isAllowed
				for i = 1, 40 do
					if UnitName("raid"..i) == player then
						isAllowed = SmokeyLoot.CanRollTransmog(SmokeyItem.id, "raid"..i)
						break
					end
				end

				if isAllowed then
					Rolls.TMOG[player] = roll
				elseif isMaster then
					printf("%s is not allowed to roll Transmog on %s.", player, SmokeyItem.link)
				end
			end

			SmokeyLoot.AlreadyRolled[player] = true

			local name = UnitName("player")
			local wasWinner = SmokeyItem.winner == name
			local wasTmogWinner = SmokeyItem.tmogWinner == name

			SmokeyLoot.GetWinner()

			if SmokeyLootConfig.sounds and SmokeyItem.winner ~= name and SmokeyItem.tmogWinner ~= name and (wasWinner or wasTmogWinner or (player == name)) then
				local soundFile
				if RollWeights[SmokeyItem.winType] and RollWeights[rollType] and RollWeights[rollType] < RollWeights[SmokeyItem.winType] then
					soundFile = SmokeyLoot.Sounds.unwinnable[math.random(table.getn(SmokeyLoot.Sounds.unwinnable))]
					debugprint("playing unwinnable sound ["..soundFile.."] for ["..name.."]")
				else
					soundFile = SmokeyLoot.Sounds.outrolled[math.random(table.getn(SmokeyLoot.Sounds.outrolled))]
					debugprint("playing outrolled sound ["..soundFile.."] for ["..name.."]")
				end
				if soundFile then
					PlaySoundFile("Interface\\AddOns\\SmokeyLoot\\Sounds\\"..soundFile..".mp3")
				end
			end
			if roll == 1 or roll == 69 or roll == max and min == 1 then
				if player == name then
					local key = "rolled"..(roll ~= max and roll or "100")
					local soundFile = SmokeyLoot.Sounds[key][math.random(table.getn(SmokeyLoot.Sounds[key]))]
					if soundFile then
						SendAddonMessage(SmokeyLoot.AddonName, "playsound;"..soundFile..";", "RAID")
					end
				end
				SmokeyLoot.AlertAnimation(player, roll)
			end
		end

		if SmokeyLootMLFrame:IsShown() then
			SmokeyLoot.UpdateMLFrame()
		end

	elseif event == "OPEN_MASTER_LOOT_LIST" or event == "LOOT_OPENED" then
		if event == "LOOT_OPENED" then
			if UnitExists("target") and UnitIsDead("target") and not UnitIsPlayer("target") then
				_, SmokeyLoot.CurrentLootSource = UnitExists("target")
			end
			if not SmokeyLoot.CurrentLootSource then
				SmokeyLoot.CurrentLootSource = "chest"
			end
		end

		local isMLmethod
		SmokeyLoot.Master, isMLmethod = SmokeyLoot.GetLootMasterName()

		if isMLmethod and (not SmokeyLoot.Master or SmokeyLoot.Master == UNKNOWN) then
			SendAddonMessage(SmokeyLoot.AddonName, "GET_ML", "RAID")
		end

		debugprint(event, "master:", SmokeyLoot.Master, "isMLmethod:", isMLmethod, "CurrentLootSource:", SmokeyLoot.CurrentLootSource)

		if IsMasterLooter() and table.getn(SMOKEYLOOT.RAID) > 0 then
			if not (GetNumLootItems() == 1 and LootSlotIsCoin(1)) then
				SmokeyLootMLFrame:Show()
			end
			SmokeyLoot.UpdateMLFrame()
		end

	elseif event == "LOOT_CLOSED" then
		SmokeyLoot.CurrentLootSource = nil
		SmokeyLootMLFrame:Hide()

	elseif event == "LOOT_SLOT_CLEARED" then
        local isMaster = IsMasterLooter()

        if isMaster and GetNumLootItems() == 0 and SmokeyLoot.RaidFromBossName[UnitName("target")] and SMOKEYLOOT.RAID.bossesLeft == 0 then
            if bit.band(SMOKEYLOOT.RAID.flags, SmokeyLoot.RAID_FLAG_BONUS) ~= 0 then
                local newDatabase, changes = SmokeyLoot.GetNewDatabase()
                if newDatabase then
                    SmokeyLootDialogFrame.newDatabase = newDatabase
                    SmokeyLootDialogFrame:Show()
                    SmokeyLootDialogFrameText:SetText("All bosses are dead. Do you want to apply bonuses?\nFollowing changes will occur:")
                    SmokeyLootDialogFrameScrollFrame.data = changes
                    SmokeyLoot.DialogScrollFrame_Update()
                    SmokeyLootDialogFrameScrollFrame:SetVerticalScroll(1)
                end
            end
        end

		if arg1 == SmokeyItem.slot and SmokeyItem.lootSource == SmokeyLoot.CurrentLootSource and isMaster then
			for i = 1, table.getn(SMOKEYLOOT.RAID) do
				if SMOKEYLOOT.RAID[i].char == SmokeyItem.winner then
					if SmokeyItem.winType == "MS" then
                        if bit.band(SMOKEYLOOT.RAID.flags, SmokeyLoot.RAID_FLAG_PLUS_ONE) ~= 0 then
							SMOKEYLOOT.RAID[i].pluses = SMOKEYLOOT.RAID[i].pluses + 1
						end
					elseif SmokeyItem.winType == "SR" then
						SMOKEYLOOT.RAID[i].bonus = -1
					elseif SmokeyItem.winType == "HR" then
						if not SMOKEYLOOT.RAID[i].gotHR then
							SMOKEYLOOT.RAID[i].gotHR = {}
						end
						table.insert(SMOKEYLOOT.RAID[i].gotHR, SmokeyItem.id)
					end
					break
				end
			end

			local channel = IsRaidOfficer() and "RAID_WARNING" or "RAID"
			if SmokeyItem.givenTo then
				if SmokeyItem.givenTo == SmokeyItem.tmogWinner then
					SendChatMessage(string.format(SmokeyLoot.fmt.trade, SmokeyItem.tmogWinner, SmokeyItem.tmogWinner, SmokeyItem.tmogWinRoll, "TMOG", SmokeyItem.link, SmokeyItem.winner, SmokeyItem.winner, SmokeyItem.winRoll, SmokeyItem.winType), channel)
					if SmokeyItem.tmogWinner ~= UnitName("player") then
						SendChatMessage(string.format(SmokeyLoot.fmt.tradeWhisper, SmokeyItem.link, SmokeyItem.winner, SmokeyItem.winner), "WHISPER", nil, SmokeyItem.tmogWinner)
					end
				elseif SmokeyItem.givenTo == SmokeyItem.winner then
					SendChatMessage(string.format(SmokeyLoot.fmt.win, SmokeyItem.winner, SmokeyItem.winner, SmokeyItem.link, SmokeyItem.winRoll, SmokeyItem.winType), channel)
				end
				SmokeyLoot.PlayRollResultSound()
				SmokeyLoot.CancelRoll(true)
			else
				SmokeyLoot.CancelRoll()
			end

			SmokeyLoot.PushRaid()
		end

		SmokeyLoot.UpdateRollers()

		if SmokeyLootMLFrame:IsShown() then
			SmokeyLoot.UpdateMLFrame()
		end

		SmokeyLoot.UpdateFrame()

	elseif event == "CHAT_MSG_ADDON" then
		if arg1 ~= SmokeyLoot.AddonName then return end

		local message = arg2
		local channel = arg3
		local sender = arg4

		if channel == "RAID" then
			if string.find(message, "^StartRoll") and sender == SmokeyLoot.GetLootMasterName() then
				-- starting roll, show popup
				local _, _, itemString, count, candidates = string.find(message, "StartRoll:(item:%d+:%d+:%d+:%d+);(%d+);(.*)")
                if not candidates then return end

                local s, e = string.find(candidates, UnitName("player"), 1, true)
				if not s then return end

                local _, _, id = string.find(itemString, "item:(%d+)")
			    local name, itemLink, quality, itemLevel, itemType, itemSubType, itemCount, itemEquipLoc, texture = GetItemInfo(itemString)
				local r, g, b, color = GetItemQualityColor(quality or 1)
                local link
				if not name then
                    CacheItem(id)
                    name = ""
                    quality = 1
                    texture = "Interface\\Icons\\INV_Misc_QuestionMark"
                else
                    link = string.format("%s|H%s|h[%s]|h|r", color, itemString, name)
                end
				debugprintf("[%s] %s", sender, message)
				SmokeyLootPopupFrameIconFrameIcon:SetTexture(texture)
				SmokeyLootPopupFrameIconFrameCount:SetText(tonumber(count) > 1 and count or "")
				SmokeyLootPopupFrameIconFrame.itemString = itemString
				SmokeyLootPopupFrameIconFrame.link = link
				SmokeyLootPopupFrameName:SetText(name)
				SmokeyLootPopupFrameName:SetTextColor(r, g, b)
                if sender ~= UnitName("player") then
                    SmokeyItem.id = tonumber(id)
                    SmokeyItem.link = link
                    SmokeyItem.candidates = candidates
                end

				if SmokeyLoot.MyHRItemIDs[SmokeyItem.id] then
					SmokeyLootPopupFrameHR:EnableMouse(true)
					SmokeyLootPopupFrameHR:SetAlpha(1)
				else
					SmokeyLootPopupFrameHR:EnableMouse(false)
					SmokeyLootPopupFrameHR:SetAlpha(0.5)
				end

				if string.sub(candidates, e+1, e+1) == "@" then
					SmokeyLootPopupFrameSR:EnableMouse(true)
					SmokeyLootPopupFrameSR:SetAlpha(1)
				else
					SmokeyLootPopupFrameSR:EnableMouse(false)
					SmokeyLootPopupFrameSR:SetAlpha(0.5)
				end

				SmokeyLootPopupFrame:Show()
				SmokeyLootPopupFrame:SetScript("OnUpdate", LootPopupOnUpdate)

			elseif string.find(message, "playsound;") then
				debugprintf("[%s] %s", sender, message)
				if SmokeyLootConfig.sounds then
					local soundFile = string.gsub(message, "playsound;(.*);", "%1", 1)
					PlaySoundFile("Interface\\AddOns\\SmokeyLoot\\Sounds\\"..soundFile..".mp3")
				end

			elseif sender ~= UnitName("player") then
				if message == "REPORT_ADDON_VERSION" then
					debugprintf("[%s] %s", sender, message)
					SendAddonMessage(SmokeyLoot.AddonName, "V_"..GetAddOnMetadata(SmokeyLoot.AddonName, "Version"), "RAID")

				elseif string.find(message, "^V_") then
					local v = tonumber(string.sub(message, 3))
					SmokeyAddonVersions[sender] = v or 0
					debugprintf("[%s] %s", sender, message)

				elseif message == "GET_ML" then
					-- share loot master name
					local name = SmokeyLoot.GetLootMasterName()
					if name then
						SendAddonMessage(SmokeyLoot.AddonName, "ML_"..name, "RAID")
					end
					debugprintf("[%s] %s", sender, message)

				elseif string.find(message, "ML_", 1, true) then
					local m = string.sub(message, 4)
					for i = 1, GetNumRaidMembers() do
						if m == GetRaidRosterInfo(i) then SmokeyLoot.Master = m; break end
					end
					debugprintf("[%s] %s master: %s", sender, message, tostring(SmokeyLoot.Master))
					SmokeyLoot.EnableRaidControls()
				end

				if sender == SmokeyLoot.GetLootMasterName() then
					if string.find(message, "tmogIgnored", 1, true) then
						debugprintf("[%s] %s", sender, message)
						SmokeyItem.tmogIgnored = string.sub(message, -1, -1) == "1" and true or false
						SmokeyLoot.GetWinner()
				
					elseif string.find(message, "^EndRoll") then
						-- ending roll, hide popup
						debugprintf("[%s] %s", sender, message)
						if string.sub(message, -1, -1) == "0" then -- success
							SmokeyLoot.PlayRollResultSound()
						end
						SmokeyLootPopupFrame:Hide()
						SmokeyItem:Reset()
						SmokeyLoot.UpdateRollers()

					-- raid update
					elseif string.find(message, "R_start", 1, true) then
                        debugprintf("[%s] %s", sender, message)
                        SmokeyLootDialogFrame:Hide()
                        if SmokeyLootEditEntryFrame.tab == "RAID" then
                            SmokeyLootEditEntryFrame:Hide()
                        end
                        local _, _, flags, instance, bossesLeft = string.find(message, "R_start;(%d*);(.*);(%d*)")
                        SMOKEYLOOT.RAID = {}
                        SMOKEYLOOT.RAID.flags = tonumber(flags) or 0
						SMOKEYLOOT.RAID.instance = instance ~= "" and instance or nil
                        SMOKEYLOOT.RAID.bossesLeft = tonumber(bossesLeft) or 0

					elseif message == "R_end" then
						debugprintf("[%s] %s", sender, message)
						SmokeyLoot.UpdateFrame()

					else
						local _, _, key, itemID, char, bonus, pluses, enabled, gotHR = string.find(message, "^(%d+);(%d+);(.*);(%-?%d+);(%d+);(%d);(.*)")
						if key then
							table.insert(SMOKEYLOOT.RAID, tonumber(key), {
								itemID = tonumber(itemID),
								char = char,
								bonus = tonumber(bonus),
								pluses = tonumber(pluses),
								enabled = enabled == "1",
								gotHR = (gotHR ~= "" and strsplit(gotHR, ",")) or nil
							})
						end
					end
				end
			end

		elseif channel == "GUILD" and sender ~= UnitName("player") then
			-- DB sync stuff here
			if message == "GET_DB_LATEST" and SmokeyLoot.IsOfficer() then
				debugprintf("[%s] %s DBSyncInProgress: %s", sender, message, tostring(SmokeyLoot.DBSyncInProgress))
                if not SmokeyLoot.DBSyncInProgress then
                    local date = SMOKEYLOOT.DATABASE.date
                    if date == SmokeyLoot.GetRemoteVersion() then
                        SmokeyLoot.DBSyncInitiator = sender
                        SendAddonMessage(SmokeyLoot.AddonName, "VDB_"..date, "GUILD")
                    end
                end
				return
			end
			if string.find(message, "^VDB_%d+") and SmokeyLoot.IsOfficer(sender) then
				debugprintf("[%s] %s", sender, message)
				local _, _, date = string.find(message, "^VDB_(%d+)")
				local remote = SmokeyLoot.GetRemoteVersion()
				if tonumber(date) == remote and SMOKEYLOOT.DATABASE.date < remote and not SmokeyLoot.DBSyncInProgress and SmokeyLoot.InitiatedDBSync and not SmokeyLoot.PullingFrom and not SmokeyLoot.Pushing and not SmokeyLoot.GotResponse then
					SendAddonMessage(SmokeyLoot.AddonName, "PULL_FROM_"..sender, "GUILD")
                    SmokeyLoot.GotResponse = true
				end
				return
			end
            if string.find(message, "PULL_FROM", 1, true) then
                debugprintf("[%s] %s", sender, message)
                if message == "PULL_FROM_"..UnitName("player") and sender == SmokeyLoot.DBSyncInitiator and not SmokeyLoot.DBSyncInProgress and not SmokeyLoot.PullingFrom and not SmokeyLoot.Pushing then
                    SmokeyLoot.PushDB()
                end
                return
            end
			if string.find(message, "^start;%d+;%d+") and SmokeyLoot.IsOfficer(sender) then
                SmokeyLootDialogFrame:Hide()
                if SmokeyLootEditEntryFrame.tab == "DATABASE" then
                    SmokeyLootEditEntryFrame:Hide()
                end
				debugprintf("[%s] %s", sender, message)
				SmokeyLoot.DBSyncInProgress = true

				local _, _, date, max = string.find(message, "start;(%d+);(%d+)")
				-- local remote = SmokeyLoot.GetRemoteVersion()

				if tonumber(max) > 0 and SMOKEYLOOT.DATABASE.date < tonumber(date) and not SmokeyLoot.PullingFrom then
					arraywipe(SmokeyLoot.IncomingDB)
					SmokeyLoot.IncomingDB.expected = tonumber(max)
					SmokeyLoot.IncomingDB.date = tonumber(date)

					SmokeyLoot.PullingFrom = sender
					DelayFrame.dbElapsed = 0

					SmokeyLootFinishRaidButton:Disable()
					SmokeyLootFrameProgressBar:Show()
					SmokeyLootFrameProgressBar:SetMinMaxValues(0, tonumber(max))
					SmokeyLootFrameProgressBar:SetValue(0)
					SmokeyLootFrameProgressBarText:SetText("0%")
					SmokeyLootFrameDBDate:SetText("Database version: updating...")
					SmokeyLootPullButton:Hide()
					printf("Updating database, provided by "..SmokeyLoot.PullingFrom..", please, stay online until it's done.")
				end

			elseif string.find(message, "^end;%d+") and SmokeyLoot.IsOfficer(sender) then
				debugprintf("[%s] %s", sender, message)
				SmokeyLoot.DBSyncInProgress = false

				if SmokeyLoot.PullingFrom and SmokeyLoot.PullingFrom == sender then
					SmokeyLoot.PullingFrom = nil
					SmokeyLoot.InitiatedDBSync = false
					DelayFrame.dbElapsed = nil

					SmokeyLootFrameProgressBar:Hide()
					SmokeyLootPullButton:Show()
					SmokeyLootPullButton:Enable()

					local newSize = table.getn(SmokeyLoot.IncomingDB)
					local expected = SmokeyLoot.IncomingDB.expected
					if newSize ~= expected then
						printf("Database transfer aborted - recieved %d entries but expected %d.", newSize, expected)
					else
						arraywipe(SMOKEYLOOT.DATABASE)
						for i = 1, newSize do
							local value = SmokeyLoot.IncomingDB[i]
							table.insert(SMOKEYLOOT.DATABASE, i, {
								itemID = value.itemID,
								char = value.char,
								bonus = value.bonus,
							})
						end
						SMOKEYLOOT.DATABASE.date = SmokeyLoot.IncomingDB.date
						SmokeyLoot.UpdateHR()
						printf("Database is updated.")
					end
					SmokeyLoot.UpdateFrame()
				end

			elseif string.find(message, "(%d+)=(%d+)=") and SmokeyLoot.IsOfficer(sender) then
				SmokeyLoot.DBSyncInProgress = true

				if SmokeyLoot.PullingFrom and SmokeyLoot.PullingFrom == sender then
                    local _, _, index, itemID = string.find(message, "(%d+)=(%d+)=")
					itemID = tonumber(itemID)

					if itemID then
						DelayFrame.dbElapsed = 0
						message = string.gsub(message, "%d+=%d+=", "")

						for char, bonus in string.gfind(message, "(%a+);(%d+);") do
							if char and tonumber(bonus) then
								table.insert(SmokeyLoot.IncomingDB, {
									itemID = itemID,
									char = char,
									bonus = tonumber(bonus),
								})
								local n = table.getn(SmokeyLoot.IncomingDB)
								local min, max = SmokeyLootFrameProgressBar:GetMinMaxValues()
								SmokeyLootFrameProgressBar:SetValue(n)
								SmokeyLootFrameProgressBarText:SetText(string.format("%.0f%%", n / max * 100))
							end
						end
					end
				end
			end
		end

	elseif event == "PLAYER_TARGET_CHANGED" then
		local targetName = UnitName("target")
		if not targetName then return end
		debugprint(event, targetName)
		if SmokeyLoot.RaidFromBossName[targetName] then
			SetLootMethod("master", (UnitName("player")))
		end
	end
end

function SmokeyLoot.Toggle()
	if SmokeyLootFrame:IsShown() then
		HideUIPanel(SmokeyLootFrame)
	else
		ShowUIPanel(SmokeyLootFrame)
	end
end

function SmokeyLoot.Autocomplete()
	-- local text = SmokeyLootFrameSearchBox:GetText()
	-- local name
	-- for i = 1, GetNumGuildMembers(true) do
	-- 	name = GetGuildRosterInfo(i)
	-- 	if strfind(strlower(name), strlower(text), 1, true) == 1 then
	-- 		SmokeyLootFrameSearchBox:SetText(name)
	-- 		SmokeyLootFrameSearchBox:HighlightText(strlen(text), -1)
	-- 		return
	-- 	end
	-- end
	-- for i = 1, getn(SMOKEYLOOT.DATABASE) do
	-- 	name = SMOKEYLOOT.DATABASE[i].item
	-- 	if strfind(strupper(name), strupper(text), 1, true) == 1 then
	-- 		SmokeyLootFrameSearchBox:SetText(name)
	-- 		SmokeyLootFrameSearchBox:HighlightText(strlen(text), -1)
	-- 		return
	-- 	end
	-- end
end

function SmokeyLoot.UpdateFrame()
	SmokeyLoot.EnableRaidControls()
	arraywipe(SmokeyLoot.SearchResult)

	local tableToUpdate = SMOKEYLOOT[SmokeyLoot.CurrentTab]
	local query = strtrim(SmokeyLootFrameSearchBox:GetText())

	if query ~= "" then
		if SmokeyLootFrameSearchBoxExact:GetChecked() then
			for i = 1, table.getn(tableToUpdate) do
				local itemName = GetItemInfo(tableToUpdate[i].itemID or 0) or ""
				local char = tableToUpdate[i].char or ""
				if char == query or itemName == query then table.insert(SmokeyLoot.SearchResult, i) end
			end
		else
			query = string.lower(query)
			for i = 1, table.getn(tableToUpdate) do
				local itemName = GetItemInfo(tableToUpdate[i].itemID or 0) or ""
				local char = tableToUpdate[i].char or ""
				if string.find(string.lower(itemName), query, 1, true) or string.find(string.lower(char), query, 1, true) then table.insert(SmokeyLoot.SearchResult, i) end
			end
		end
	end

	local offset = FauxScrollFrame_GetOffset(SmokeyLootScrollFrame) or 0
	local results = table.getn(SmokeyLoot.SearchResult)
	local numEntries = table.getn(tableToUpdate)
	local entriesToUpdate = results == 0 and numEntries or results

	FauxScrollFrame_Update(SmokeyLootScrollFrame, entriesToUpdate, MaxEntries, 16)

	for i = 1, MaxEntries do
		local entry = _G["SmokeyLootEntry"..i]

		if not entry then
			entry = CreateFrame("Button", "SmokeyLootEntry"..i, SmokeyLootFrame, "SmokeyLootEntryTemplate")
			entry:SetPoint("TOPLEFT", SmokeyLootScrollFrame, 0 , 0 - ((i - 1) * 16))
		end

		local entryIndex = 0

		if SmokeyLootFrameSearchBox:GetText() ~= "" then
			if results > 0 then
				if SmokeyLoot.SearchResult[i + offset] then
					entryIndex = SmokeyLoot.SearchResult[i + offset]
				end
			else
				entryIndex = -1
			end
		else
			entryIndex = i + offset
		end

		local data = tableToUpdate[entryIndex]
		if data and entryIndex > 0 and entryIndex <= numEntries then
			local icon = entry.Icon
			local itemColumn = entry.Text
			local charColumn = entry.Column1
			local rankColumn = entry.Column2
			local bonusColumn = entry.Column3
			local itemID = data.itemID
			local char = data.char
			local bonus = data.bonus
			local member = SMOKEYLOOT.GUILD[char]
			local class = member and member.class
			local rankName = member and member.rankName

			CacheItem(itemID)

			local itemName, itemLink, itemQuality, itemLevel, itemType, itemSubType, itemCount, itemEquipLoc, itemTexture = GetItemInfo(itemID)
			local r, g, b = RED_FONT_COLOR.r, RED_FONT_COLOR.g, RED_FONT_COLOR.b

			if itemQuality then
				r, g, b = GetItemQualityColor(itemQuality)
			end

			itemColumn:SetText(itemID == 0 and "" or itemName or "???")
			itemColumn:SetTextColor(r, g, b)
			itemColumn:SetWidth(char and 200 or 0)
			charColumn:SetText(char)
			icon:SetTexture(itemID == 0 and "" or itemTexture or "Interface\\Icons\\INV_Misc_QuestionMark")
			icon:Show()

			if class and rankName then
				local color = RAID_CLASS_COLORS[class]
				if color then
					charColumn:SetTextColor(color.r, color.g, color.b)
				end
				if SmokeyLoot.IsBongoAlt(char) then
					rankColumn:SetText(rankName.."*")
				else
					rankColumn:SetText(rankName)
				end
			else
				charColumn:SetTextColor(RED_FONT_COLOR.r, RED_FONT_COLOR.g, RED_FONT_COLOR.b)
				rankColumn:SetText()
			end

			bonusColumn:SetText(bonus)

			if bonus and bonus <= 0 then
				bonusColumn:SetText()
				if bonus == -1 then
					icon:SetTexture("Interface\\AddOns\\SmokeyLoot\\Textures\\Check")
					icon:Show()
				end
			end

			entry.data = data
			entry.data.class = class
			entry:SetID(entryIndex)
			entry:Show()

			if GetMouseFocus() == entry then
				entry:Hide()
				entry:Show()
			end

			if tableToUpdate == SMOKEYLOOT.RAID then
				entry:SetAlpha(data.enabled and 1 or 0.5)
			else
				entry:SetAlpha(1)
			end
		else
			entry:Hide()
		end
	end

	SmokeyLootFrameDBDate:SetText(date("Database version: %d/%m/%y %H:%M:%S", SMOKEYLOOT.DATABASE.date))

	-- check version only when we are not scrolling
	if type(arg1) ~= "number" then
		if SMOKEYLOOT.DATABASE.date >= SmokeyLoot.GetRemoteVersion() then
			SmokeyLootFrameStatus:SetText("Latest")
			SmokeyLootFrameStatus:SetTextColor(GREEN_FONT_COLOR.r, GREEN_FONT_COLOR.g, GREEN_FONT_COLOR.b)
			SmokeyLootPullButton:Disable()
		else
			SmokeyLootFrameStatus:SetText("Outdated")
			SmokeyLootFrameStatus:SetTextColor(RED_FONT_COLOR.r, RED_FONT_COLOR.g, RED_FONT_COLOR.b)
			SmokeyLootPullButton:Enable()
		end
	end
end

function SmokeyLoot.GetColoredGuildMemberName(member)
	if not member then return "" end
	local gInfo = SMOKEYLOOT.GUILD[member]
	if gInfo and gInfo.class then
		return SmokeyLoot.ClassColors[gInfo.class]..member.."|r"
	end
	return RED_FONT_COLOR_CODE..member.."|r"
end

function SmokeyLoot.GetColoredItemName(itemID)
    if not tonumber(itemID) then return "" end
    local result = ""
    local itemName, itemLink, itemQuality, itemLevel, itemType, itemSubType, itemCount, itemEquipLoc, itemTexture = GetItemInfo(itemID)
    if itemName then
        local r, g, b, color = GetItemQualityColor(itemQuality)
        result = color..itemName.."|r"
    end
    return result
end

function SmokeyLoot.Entry_OnLoad(self)
	local name = self:GetName()
	self.Icon = _G[name.."Icon"]
	self.Text = _G[name.."Text"]
	self.Column1 = _G[name.."Column1"]
	self.Column2 = _G[name.."Column2"]
	self.Column3 = _G[name.."Column3"]
end

local EntryTooltip = CreateFrame("GameTooltip", "SmokeyLootEntryTooltip", UIParent, "GameTooltipTemplate")

function SmokeyLoot.Entry_OnEnter(self)
	self:SetBackdropColor(1, 1, 1, 0.5)

	local data = self.data
	if not data then return end

	local itemID = data.itemID

	GameTooltip:SetOwner(self, "ANCHOR_NONE")
	EntryTooltip:SetOwner(self, "ANCHOR_NONE")

	if SmokeyLoot.CurrentTab == "HR" then
		if itemID > 0 then
			GameTooltip:SetHyperlink("item:"..itemID)
		end

		EntryTooltip:SetText("Hard reserve queue:")
		for i, players in ipairs(data) do
			local names = ""
			for j, member in ipairs(players) do
				names = names..SmokeyLoot.GetColoredGuildMemberName(member)
				if players[j + 1] then names = names..", " end
			end
			EntryTooltip:AddLine(i..". "..names)
		end

	elseif SmokeyLoot.CurrentTab == "RAID" then
		if itemID > 0 and data.bonus > -1 then
			GameTooltip:SetHyperlink("item:"..itemID)
			local itemName, itemLink, itemQuality, itemLevel, itemType, itemSubType, itemCount, itemEquipLoc, itemTexture = GetItemInfo(itemID)
			self.Text:SetText(itemName or "???")
			self.Icon:SetTexture(itemTexture or "Interface\\Icons\\INV_Misc_QuestionMark")
			local r, g, b = 1, 0.2, 0.2
			if itemQuality then r, g, b = GetItemQualityColor(itemQuality) end
			self.Text:SetTextColor(r, g, b)
		end

		local color = data.class and SmokeyLoot.ClassColors[data.class] or RED_FONT_COLOR_CODE
		local char = color..data.char.." |r"..GRAY_FONT_COLOR_CODE.."(Not in the raid)|r"

		for i = 1, 40 do
			local name, rank, subgroup, level, class, fileName, zone, online, isDead = GetRaidRosterInfo(i)
			if name and name == data.char then
				color = SmokeyLoot.ClassColors[fileName]
				if not online then
					char = color..data.char.." |r"..GRAY_FONT_COLOR_CODE.."("..zone..")|r"
				else
					char = color..data.char.."|r"
				end
				break
			end
		end

		EntryTooltip:AddLine(char)
		EntryTooltip:AddLine("ItemID: "..itemID)
        if bit.band(SMOKEYLOOT.RAID.flags, SmokeyLoot.RAID_FLAG_PLUS_ONE) ~= 0 then
            EntryTooltip:AddLine("Pluses: "..data.pluses)
        else
            EntryTooltip:AddLine("Pluses: "..NOT_APPLICABLE)
        end
		if data.gotHR then
			EntryTooltip:AddLine("Got HR: "..table.concat(data.gotHR, ", "))
		end
	
	elseif SmokeyLoot.CurrentTab == "DATABASE" then
		if itemID > 0 then
			GameTooltip:SetHyperlink("item:"..itemID)
			EntryTooltip:AddLine("ItemID: "..itemID)
			local itemName, itemLink, itemQuality, itemLevel, itemType, itemSubType, itemCount, itemEquipLoc, itemTexture = GetItemInfo(itemID)
			self.Text:SetText(itemName or "???")
			self.Icon:SetTexture(itemTexture or "Interface\\Icons\\INV_Misc_QuestionMark")
			local r, g, b = 1, 0.2, 0.2
			if itemQuality then r, g, b = GetItemQualityColor(itemQuality) end
			self.Text:SetTextColor(r, g, b)
		end
	end

	EntryTooltip:SetPoint("BOTTOMRIGHT", self, "TOPLEFT", -14, 0)
	GameTooltip:SetPoint("TOPRIGHT", EntryTooltip, "BOTTOMRIGHT", 0, 0)
	GameTooltip:Show()
	EntryTooltip:Show()

	local top = GameTooltip:GetTop()
	local bottom = EntryTooltip:GetBottom()

	if (top and bottom) and (top > bottom) then
		EntryTooltip:ClearAllPoints()
		GameTooltip:ClearAllPoints()
		GameTooltip:SetPoint("TOPRIGHT", self, "BOTTOMLEFT", -14, 0)
		EntryTooltip:SetPoint("BOTTOMRIGHT", GameTooltip, "TOPRIGHT", 0, 0)
	end
end

function SmokeyLoot.Entry_OnLeave(self)
	self:SetBackdropColor(1, 1, 1, 0.2)
	GameTooltip:Hide()
	EntryTooltip:Hide()
end

function SmokeyLoot.Entry_OnClick(self)
    local dialog = StaticPopup_FindVisible("SMOKEYLOOT_IMPORT_CANCEL") or SmokeyLootDialogFrame:IsVisible()

	if IsShiftKeyDown() then
		local data = self.data
		if not data then return end
		local itemID = data.itemID
		-- copy paste values
		if SmokeyLootEditEntryFrame:IsShown() then
			if itemID then
				SmokeyLootEditEntryFrameEditBox2:SetNumber(itemID)
				SmokeyLootEditEntryFrameItemName:SetText(GetItemInfo(itemID) or "")
			end
			SmokeyLootEditEntryFrameEditBox3:SetText(data.char)
			SmokeyLootEditEntryFrameEditBox4:SetText(data.bonus)
		else
			SmokeyLoot.ChatInsertItemLink(itemID)
		end
	elseif SmokeyLoot.CurrentTab == "DATABASE" or SmokeyLoot.CurrentTab == "RAID" then
        if not dialog then
            SmokeyLoot.ToggleEditEntryFrame(self:GetID())
        end
	end
end

function SmokeyLoot.ChatInsertItemLink(itemID)
	local editBox
	if WIM_EditBoxInFocus then
		editBox = WIM_EditBoxInFocus
	elseif MessageBox and MessageBox.whisperInput and MessageBox.whisperInput:IsVisible() then
		editBox = MessageBox.whisperInput
	elseif ChatFrameEditBox:IsVisible() then
		editBox = ChatFrameEditBox
	end
	local itemName, itemString, quality = GetItemInfo(itemID or 0)
	if itemName and editBox then
		local r, g, b, color = GetItemQualityColor(quality)
		editBox:Insert(string.format("%s|H%s|h[%s]|h|r", color, itemString, itemName))
	end
end

function SmokeyLoot.GetBonus(itemID, char)
	for k, v in ipairs(SMOKEYLOOT.DATABASE) do
		if v.itemID == tonumber(itemID) and v.char == char then return v.bonus or 0 end
	end
	return nil
end

local __ChatFrame_OnHyperlinkShow = ChatFrame_OnHyperlinkShow
ChatFrame_OnHyperlinkShow = function(link, text, button)
	if not (IsShiftKeyDown() and SmokeyLootEditEntryFrame:IsShown()) then
		return __ChatFrame_OnHyperlinkShow(link, text, button)
	end
	local name = string.sub(link, 8)
	if name and string.len(name) > 0 then
		name = string.gsub(name, "([^%s]*)%s+([^%s]*)%s+([^%s]*)", "%3")
		name = string.gsub(name, "([^%s]*)%s+([^%s]*)", "%2")
	end
	local _, _, itemID = string.find(link or "", "item:(%d+)")
	itemID = tonumber(itemID) or 0
	local itemName = GetItemInfo(itemID)
	if not itemName and text then
		text = string.gsub(text, "|cff%x%x%x%x%x%x", "")
		text = string.gsub(text, "|r", "")
		_, _, itemName = string.find(text, "%[(.-)%]")
	end
	if itemName and itemID then
		SmokeyLootEditEntryFrameItemName:SetText(strtrim(itemName))
		SmokeyLootEditEntryFrameEditBox2:SetNumber(itemID)
	elseif name and string.len(name) > 0 then
		SmokeyLootEditEntryFrameEditBox3:SetText(name)
		local id = SmokeyLootEditEntryFrameEditBox2:GetNumber()
		if id then
			local bonus = SmokeyLoot.GetBonus(id, name) or 0
			SmokeyLootEditEntryFrameEditBox4:SetText(bonus)
		end
	else
		__ChatFrame_OnHyperlinkShow(link, text, button)
	end
end

function SmokeyLoot.Roll(choise)
	if not SmokeyItem.id then
		SmokeyLootPopupFrame:Hide()
		return
	end

	SmokeyItem.choise = choise

	local max
	if choise == "HR" then
		for k, v in ipairs(SMOKEYLOOT.DATABASE) do
			if v.itemID == SmokeyItem.id and v.char == UnitName("player") and v.bonus > 100 then
				max = v.bonus
				break
			end
		end
	elseif choise == "SR" then
		max = 100
	elseif choise == "MS" then
		max = 99
	elseif choise == "OS" then
		max = 98
	elseif choise == "TMOG" then
		max = 97
	end

	if max then RandomRoll(1, max) end

	SmokeyLootPopupFrame:Hide()
end

local function ApplyBongoAltRule(rollType)
	-- if not tonumber(SmokeyItem.id) then
	-- 	return
	-- end

    -- if bit.band(SMOKEYLOOT.RAID.flags, SmokeyLoot.RAID_FLAG_PRIO_ALTS) == 0 then
	-- 	return
	-- end

	-- -- check if any "main" rolled
	-- for k, v in pairs(Rolls[rollType]) do
	-- 	if SMOKEYLOOT.GUILD[k].rankIndex ~= AltRanks["Swab Toker"] then
	-- 		-- found some non Swab Toker
	-- 		for k2, v2 in pairs(Rolls[rollType]) do
	-- 			-- discard Swab Toker roll if not a bongo alt
	-- 			if not IsBongoAlt(k2) and SMOKEYLOOT.GUILD[k2].rankIndex == AltRanks["Swab Toker"] then
	-- 				if IsMasterLooter() then
	-- 					slmsg(format("Non-bongo alt roll discarded: %s %d", k2, v2))
	-- 				end
	-- 				Rolls[rollType][k2] = nil
	-- 			end
	-- 		end
	-- 		break
	-- 	end
	-- end
end

local ranks = {}

local function ApplyRankPrioRule(rollType)
	if not tonumber(SmokeyItem.id) then
		return
	end

	local itemName, itemLink, itemQuality, itemLevel, itemType, itemSubType, itemCount, itemEquipLoc, itemTexture = GetItemInfo(SmokeyItem.id)

	if itemType ~= L["Recipe"] and not SmokeyLoot.RankPrioItems[SmokeyItem.id] then
		return
	end

	if itemSubType == L["Book"] then
		return
	end

	-- ranks go in reverse, lower number - higher rank
	arraywipe(ranks)

	for name in pairs(Rolls[rollType]) do
		local rank = tonumber(SMOKEYLOOT.GUILD[name].rankIndex)
		if SMOKEYLOOT.GUILD[name] and rank then
			if rank == SmokeyLoot.AltRanks["Hemp Corsair"] then
				rank = SmokeyLoot.AltRanks["Swab Toker"]
			elseif rank == SmokeyLoot.OfficerRanks["Dank Sparrow"] or rank == SmokeyLoot.OfficerRanks["Lieutenant Kush"] then
				rank = SmokeyLoot.BongRank
			end
			table.insert(ranks, rank)
		end
	end

	local highestRank = min(unpack(ranks))

	for name, roll in pairs(Rolls[rollType]) do
		if SMOKEYLOOT.GUILD[name] and tonumber(SMOKEYLOOT.GUILD[name].rankIndex) > highestRank then
			if IsMasterLooter() then
				printf("Low rank roll discarded: %s %d (%s). Highest rank: %s", name, roll, SMOKEYLOOT.GUILD[name].rankName, GuildControlGetRankName(highestRank + 1))
			end
			Rolls[rollType][name] = nil
		end
	end
end

function SmokeyLoot.GetWinner()
	SmokeyItem.winner = nil
	SmokeyItem.winRoll = 0
	SmokeyItem.winType = nil
	SmokeyItem.tmogWinner = nil
	SmokeyItem.tmogWinRoll = 0

	if next(Rolls.HR) then
		for k, v in pairs(Rolls.HR) do
			if v > SmokeyItem.winRoll then
				SmokeyItem.winRoll = v
				SmokeyItem.winner = k
				SmokeyItem.winType = "HR"
			end
		end
	elseif next(Rolls.SR) then
		for k, v in pairs(Rolls.SR) do
			if v > SmokeyItem.winRoll then
				SmokeyItem.winRoll = v
				SmokeyItem.winner = k
				SmokeyItem.winType = "SR"
			end
		end
	elseif next(Rolls.MS) then
		ApplyBongoAltRule("MS")
		ApplyRankPrioRule("MS")
		for k, v in pairs(Rolls.MS) do
			if v > SmokeyItem.winRoll then
				SmokeyItem.winRoll = v
				SmokeyItem.winner = k
				SmokeyItem.winType = "MS"
			end
		end
	elseif next(Rolls.OS) then
		ApplyBongoAltRule("OS")
		ApplyRankPrioRule("OS")
		for k, v in pairs(Rolls.OS) do
			if v > SmokeyItem.winRoll then
				SmokeyItem.winRoll = v
				SmokeyItem.winner = k
				SmokeyItem.winType = "OS"
			end
		end
	elseif next(Rolls.TMOG) then
		ApplyBongoAltRule("TMOG")
		for k, v in pairs(Rolls.TMOG) do
			if v > SmokeyItem.winRoll then
				SmokeyItem.winRoll = v
				SmokeyItem.winner = k
				SmokeyItem.winType = "TMOG"
			end
		end
	end

	if SmokeyItem.winner and next(Rolls.TMOG) and not SmokeyItem.tmogIgnored then
		for k, v in pairs(Rolls.TMOG) do
			if v > SmokeyItem.tmogWinRoll and k ~= SmokeyItem.winner then
				SmokeyItem.tmogWinRoll = v
				SmokeyItem.tmogWinner = k
			end
		end
	end
	debugprint("winner:", SmokeyItem.winner, "tmogWinner:", SmokeyItem.tmogWinner)
end

local Candidates = {}
local SRCandidates = {}

function SmokeyLoot.StartOrEndRoll(slot)
	if not slot then return end

	local link = GetLootSlotLink(slot)
	local _, _, itemID = string.find(link or "", "item:(%d+)")
	itemID = tonumber(itemID)
	if not itemID then return end

	local itemTexture, itemName, itemCount, itemQuality = GetLootSlotInfo(slot)

	if not SmokeyItem.id and SmokeyLoot.CurrentLootSource then
		-- Start Roll
		SmokeyItem.id = itemID
		SmokeyItem.slot = slot
		SmokeyItem.link = link
		SmokeyItem.lowestPlus = 420
		SmokeyItem.lowestHR = 420
		SmokeyItem.lootSource = SmokeyLoot.CurrentLootSource
		
		listwipe(Rolls)
		arraywipe(SRCandidates)
		arraywipe(Candidates)

		local numRaidMembers = GetNumRaidMembers()
		local _, _, _, _, _, _, myZone = GetRaidRosterInfo(numRaidMembers)
		for i = 1, 40 do
			local candidate = GetMasterLootCandidate(i)
			for j = 1, numRaidMembers do
				local name, rank, subgroup, level, class, fileName, zone, online, isDead = GetRaidRosterInfo(j)
				if name == candidate and zone == myZone and online then
					local isSRCandidate = false
					for k, v in ipairs(SMOKEYLOOT.RAID) do
						if v.itemID == itemID and v.bonus ~= -1 and v.char == candidate then
							table.insert(SRCandidates, candidate)
							isSRCandidate = true
							break
						end
					end
					table.insert(Candidates, candidate..(isSRCandidate and "@" or ""))
					break
				end
			end
		end

		SmokeyItem.candidates = table.concat(Candidates, ",")
		if table.getn(SRCandidates) > 0 then
			SendChatMessage("Starting roll on "..link.." (SR by "..table.concat(SRCandidates, ", ")..")", IsRaidOfficer() and "RAID_WARNING" or "RAID")
		else
			SendChatMessage("Starting roll on "..link, IsRaidOfficer() and "RAID_WARNING" or "RAID")
		end
        local _, _, itemString = string.find(link, "(item:%d+:%d+:%d+:%d+)")
		local msg = string.format("StartRoll:%s;%d;%s", itemString, itemCount, SmokeyItem.candidates)
		if string.len(msg) > SmokeyLoot.AddonMessageMaxLength then
            printf("Too many SRs, message is %d characters long, are you dizzy?", string.len(msg))
		end
        SendAddonMessage(SmokeyLoot.AddonName, msg, "RAID")
		LootSourceFrame:Show()

	else
		-- End Roll
		if not SmokeyItem.winner and not SmokeyItem.tmogWinner then
			SmokeyLoot.CancelRoll()
			return
		end

		if itemID == SmokeyItem.id then
			if GetNumRaidMembers() > 0 then
				local name
				SmokeyItem.tmogIgnored = SmokeyLootMLFrameIgnoreTmog:GetChecked() and true or false
				if SmokeyItem.tmogWinner and not SmokeyItem.tmogIgnored then
					name = SmokeyItem.tmogWinner
				else
					name = SmokeyItem.winner
				end
				for i = 1, 40 do
					if name == GetMasterLootCandidate(i) then
						-- if SmokeyItem.lootSource ~= "chest" then
							SmokeyItem.givenTo = name
							-- SmokeyItem.recieved = nil
							GiveMasterLoot(SmokeyItem.slot, i)
						-- else
						-- 	SmokeyLoot.OnEvent("LOOT_SLOT_CLEARED", SmokeyItem.slot)
						-- end
						break
					end
				end
			end
			if not SmokeyItem.givenTo then
				printf("Roll cancelled - winner was not found in candidates list.")
				SmokeyLoot.CancelRoll()
			end
			SmokeyLootPopupFrame:Hide()
		end
	end

	SmokeyLoot.UpdateMLFrame()
end

function SmokeyLoot.CancelRoll(success)
	SmokeyLootPopupFrame:Hide()
	if IsMasterLooter() then
		SendAddonMessage(SmokeyLoot.AddonName, "EndRoll"..(not success and "1" or "0"), "RAID")
	end
	SmokeyItem:Reset()
	SmokeyLoot.UpdateMLFrame()
	SmokeyLoot.UpdateRollers()
	LootSourceFrame:Hide()
	debugprint("CancelRoll", success)
end

function SmokeyLoot.MLFrameOnShow()
    local name = UnitName("target")
	if name and SmokeyLoot.NonTradeableBosses[name] then
		SmokeyLootMLFrameIgnoreTmog:SetChecked(true)
		debugprint("Non-tradeable loot")
	end
end

function SmokeyLoot.UpdateMLFrame()
	local numItems = GetNumLootItems()
	
	if numItems == 1 and LootSlotIsCoin(1) or numItems < 1 then
		SmokeyLootMLFrame:Hide()
		return
	end

	for i = 1, LootButtonsMax do
		_G["SmokeyLootMLFrameLoot"..i]:Hide()
	end

	local buttonIndex = 1

	for i = 1, numItems do
		if LootSlotIsItem(i) then
			local _, _, id = string.find(GetLootSlotLink(i) or "", "item:(%d+)")
			id = tonumber(id)
			if id then
				local itemIcon, itemName, itemCount, quality = GetLootSlotInfo(i)
				local button = _G["SmokeyLootMLFrameLoot"..buttonIndex]
				if not button then
					button = CreateFrame("Button", "SmokeyLootMLFrameLoot"..buttonIndex, SmokeyLootMLFrame, "SmokeyLootButtonTemplate")
					button:SetPoint("TOPLEFT", "SmokeyLootMLFrameLoot"..(buttonIndex-1), "BOTTOMLEFT", 0, -5)
					button:SetID(buttonIndex)
					LootButtonsMax = buttonIndex
				end
				local icon = _G["SmokeyLootMLFrameLoot"..buttonIndex.."Icon"]
				local name = _G["SmokeyLootMLFrameLoot"..buttonIndex.."Text"]
				local count = _G["SmokeyLootMLFrameLoot"..buttonIndex.."Count"]
				local srText = _G["SmokeyLootMLFrameLoot"..buttonIndex.."SR"]
				local winnerText = _G["SmokeyLootMLFrameLoot"..buttonIndex.."Winner"]
				local toggleButton = _G["SmokeyLootMLFrameLoot"..buttonIndex.."StartOrEndRoll"]
				local cancelButton = _G["SmokeyLootMLFrameLoot"..buttonIndex.."CancelRoll"]
				icon:SetTexture(itemIcon)
				name:SetText(itemName)
				local r, g, b = GetItemQualityColor(quality)
				name:SetTextColor(r, g, b)
				count:SetText(itemCount > 1 and itemCount or "")
				button.lootSlot = i
				winnerText:SetText("...")

				local showSRText = false
				for k, v in ipairs(SMOKEYLOOT.RAID) do
					if v.itemID == id and v.enabled then showSRText = true break end
				end
				if showSRText then
					srText:Show()
				else
					srText:Hide()
				end
				
				if SmokeyItem.id then
					if SmokeyItem.id == id and SmokeyItem.lootSource == SmokeyLoot.CurrentLootSource then
						SmokeyItem.slot = i
						if SmokeyItem.winner then
							local text = SmokeyItem.winner.." ("..SmokeyItem.winType..")"
							if SmokeyItem.tmogWinner and not SmokeyLootMLFrameIgnoreTmog:GetChecked() then
								text = SmokeyItem.tmogWinner.." (TMOG)->"..text
							end
							winnerText:SetText(text)
						end
						toggleButton:SetText("End Roll")
						toggleButton:Enable()
						cancelButton:Enable()
					else
						toggleButton:SetText("Start Roll")
						toggleButton:Disable()
						cancelButton:Disable()
					end
				else
					toggleButton:SetText("Start Roll")
					toggleButton:Enable()
					cancelButton:Disable()
				end

				button:Show()
				buttonIndex = buttonIndex + 1
			end
		end
	end

	SmokeyLootMLFrame:SetHeight(floor(15 + (buttonIndex - 1) * (SmokeyLootMLFrameLoot1:GetHeight() + 5)))
end

function SmokeyLoot.UpdateRollers()
	if not SmokeyItem.id then
		listwipe(SmokeyLoot.AlreadyRolled)
		for i = 1, 40 do
			local name, rank, subgroup, level, class, fileName, zone, online, isDead = GetRaidRosterInfo(i)
			if name and online then
				SmokeyLoot.AlreadyRolled[name] = false
			end
		end
	end
end

StaticPopupDialogs["SMOKEYLOOT_IMPORT_CANCEL"] = {
	text = "Are you sure you want to import this SR data?\nCurrent: %s\nNew: %s",
	button1 = ACCEPT,
	button2 = CANCEL,
	OnAccept = function()
        SmokeyLoot.PushRaid()
        SmokeyLoot.RegisterTargetEvents()
        SmokeyLoot.RegisterBossEvents()
        debugprintf("Imported [%s] flags [%d] bossesLeft [%d]", SMOKEYLOOT.RAID.instance or UNKNOWN, SMOKEYLOOT.RAID.flags, SMOKEYLOOT.RAID.bossesLeft)
    end,
	OnCancel = function()
        if SmokeyLoot.BackupRAID then
            SMOKEYLOOT.RAID = SmokeyLoot.BackupRAID
            SmokeyLoot.PushRaid()
            SmokeyLoot.RegisterTargetEvents()
            SmokeyLoot.RegisterBossEvents()
        end
    end,
    OnShow = function()
        SmokeyLootEditEntryFrame:Hide()
        SmokeyLootDialogFrame:Hide()
        SmokeyLoot.UpdateFrame()
    end,
    OnHide = SmokeyLoot.UpdateFrame,
	timeout = 0,
	whileDead = 1,
}

local roster = {}
SmokeyLoot.BackupRAID = {}
function SmokeyLoot.Import()
    local text = strtrim(SmokeyImportText:GetText())

    SmokeyLoot.BackupRAID = copytable(SMOKEYLOOT.RAID)

    local prevInstance
    for k, v in ipairs(SmokeyLoot.BackupRAID) do
        local raid = SmokeyLoot.RaidFromItemID[v.itemID]
        if not prevInstance and raid then
            prevInstance = raid
        elseif prevInstance and raid and raid ~= prevInstance then
            prevInstance = nil
        end
    end

    local newInstance
    for itemID in string.gfind(text, "(%d+),%a+") do
		itemID = tonumber(itemID)
        local raid = SmokeyLoot.RaidFromItemID[itemID]
        if not newInstance and raid then
            newInstance = raid
        elseif newInstance and raid and raid ~= newInstance then
            newInstance = nil
        end
    end

    if not newInstance then newInstance = prevInstance end

    local bossesLeft = SMOKEYLOOT.RAID.bossesLeft or 0
    local flags = 0
    if newInstainstancence and SmokeyLoot.BonusRaids[newInstance] then
        flags = flags + SmokeyLoot.RAID_FLAG_BONUS
    end
    if SmokeyLootImportFrameEnablePlusOne:GetChecked() then
        flags = flags + SmokeyLoot.RAID_FLAG_PLUS_ONE
    end
    if SmokeyLootImportFrameEnableBongoAltRule:GetChecked() then
        flags = flags + SmokeyLoot.RAID_FLAG_PRIO_ALTS
    end
    if newInstance and newInstance ~= prevInstance then
        SMOKEYLOOT.RAID = {}
        SMOKEYLOOT.RAID.instance = newInstance
        bossesLeft = tsize(SmokeyLoot.Raids[newInstance]) or 0
    end

    listwipe(roster)
    for i = 1, GetNumRaidMembers() do roster[GetRaidRosterInfo(i)] = true end

	for itemID, char in string.gfind(text, "(%d+),(%a+)") do
		itemID = tonumber(itemID)
		-- get players bonus on this item
		local bonus = 0
		for _, data in ipairs(SMOKEYLOOT.DATABASE) do
			if data.itemID == itemID and data.char == char then bonus = data.bonus; break end
		end

		local index = find(SMOKEYLOOT.RAID, char)
		if index then
			-- if player found in the list, just refresh item
			SMOKEYLOOT.RAID[index].itemID = itemID
			SMOKEYLOOT.RAID[index].bonus = bonus
		else
            -- disable if player is not in the raid
			table.insert(SMOKEYLOOT.RAID, { char = char, itemID = itemID, bonus = bonus, pluses = 0, enabled = roster[char] ~= nil })
		end
	end

	-- add raid members without SR
	for name in pairs(roster) do
		if not find(SMOKEYLOOT.RAID, name) then
			table.insert(SMOKEYLOOT.RAID, { char = name, itemID = 0, bonus = 0, pluses = 0, enabled = true })
		end
	end

	table.sort(SMOKEYLOOT.RAID, compare)

    SMOKEYLOOT.RAID.flags = flags
    SMOKEYLOOT.RAID.bossesLeft = bossesLeft

    SmokeyLootImportFrame:Hide()
    SmokeyLoot.UpdateFrame()
    if prevInstance and prevInstance ~= newInstance --[[and SmokeyLoot.BonusRaids[prevInstance] ]] then
        StaticPopup_Show("SMOKEYLOOT_IMPORT_CANCEL", prevInstance or UNKNOWN, newInstance or UNKNOWN)
    else
        SmokeyLoot.PushRaid()
        SmokeyLoot.RegisterTargetEvents()
        SmokeyLoot.RegisterBossEvents()
        debugprintf("Imported [%s] flags [%d] bossesLeft [%d]", newInstance or UNKNOWN, flags, bossesLeft)
    end
end

function SmokeyLoot.SwitchTab(switchTo)
	arraywipe(SmokeyLoot.SearchResult)

	SmokeyLoot.CurrentTab = switchTo

	if switchTo == "RAID" then
		SmokeyLootImportButton:Show()
		SmokeyLootFinishRaidButton:Show()
		SmokeyLootClearButton:Show()
		SmokeyLootAddButton:Show()

	elseif switchTo == "DATABASE" then
		SmokeyLootImportButton:Hide()
		SmokeyLootFinishRaidButton:Hide()
		SmokeyLootClearButton:Hide()
		SmokeyLootAddButton:Show()

		if SmokeyLoot.IsOfficer() and table.getn(SMOKEYLOOT.RAID) == 0 then
			SmokeyLootAddButton:Enable()
		else
			SmokeyLootAddButton:Disable()
		end

		if not SmokeyLootFrameProgressBar:IsShown() then
			SmokeyLootPullButton:Show()
		end

	elseif switchTo == "HR" then
		SmokeyLootImportButton:Hide()
		SmokeyLootFinishRaidButton:Hide()
		SmokeyLootClearButton:Hide()
		SmokeyLootAddButton:Hide()

		if not SmokeyLootFrameProgressBar:IsShown() then
			SmokeyLootPullButton:Show()
		end
	end

    SmokeyLootScrollFrame:SetVerticalScroll(SmokeyLootScrollFrame.values[SmokeyLootFrame.selectedTab or 1] or 0)
	SmokeyLoot.UpdateFrame()
end

do
    local changes = {}
    function SmokeyLoot.GetNewDatabase()
        local database = copytable(SMOKEYLOOT.DATABASE)
        local raid = copytable(SMOKEYLOOT.RAID)
        local removed = {}
        table.setn(changes, 0)

        for i = table.getn(raid), 1, -1 do
            local raidEntry = raid[i]
            local id = raidEntry.itemID
            local bonus = raidEntry.bonus
            local char = raidEntry.char
            local gotHR = raidEntry.gotHR
            local enabled = raidEntry.enabled
            -- check if player got any of their HR items
            if gotHR then
                -- find that item and character in DATABASE and remove
                for _, itemID in ipairs(gotHR) do
                    local removedBonus
                    for k, v in ipairs(database) do
                        if v.itemID == itemID and v.char == char and v.bonus > 100 then
                            -- store removed "position"
                            removedBonus = v.bonus
                            table.insert(removed, table.remove(database, k))
                            break
                        end
                    end
                    if removedBonus then
                        -- decrement bonus of people that come after deleted position in HR list for that item
                        for k, v in ipairs(database) do
                            if v.itemID == itemID and v.bonus > removedBonus then
                                v.bonus = v.bonus - 1
                            end
                        end
                    end
                end
            end
            -- remove if had nothing reserved or reserved something from Blacklist or when already hr or disabled
            if enabled == false or id == 0 or SmokeyLoot.BlacklistItems[id] or bonus > 90 then
                table.remove(raid, i)
            elseif bonus == -1 then -- check if got their sr
                for k, v in ipairs(database) do
                    if v.itemID == id and v.char == char then
                        -- remove them from DATABASE
                        table.insert(removed, table.remove(database, k))
                        break
                    end
                end
                -- remove from RAID
                table.remove(raid, i)
            end
        end

        if table.getn(raid) == 0 and table.getn(removed) == 0 then
            -- no changes
            return nil, changes
        end

        for _, value in ipairs(removed) do
            local n = table.getn(changes) + 1
            if not changes[n] then changes[n] = {} end
            changes[n][1] = string.format(RED_FONT_COLOR_CODE.."-|r %s", SmokeyLoot.GetColoredItemName(value.itemID))
            changes[n][2] = SmokeyLoot.GetColoredGuildMemberName(value.char)
            changes[n][3] = string.format(RED_FONT_COLOR_CODE.."(%d)|r", value.bonus)
            table.setn(changes, n)
        end

        for _, raidEntry in ipairs(raid) do
            local newBonus = raidEntry.bonus + 10
            if newBonus == 100 then
                -- this is new hr
                local newHRPlayers = { raidEntry.char }
                -- check if someone else got hr in the same raid, we have to add them to DATABASE together
                for _, entry in ipairs(raid) do
                    if entry.itemID == raidEntry.itemID and entry.bonus + 10 == newBonus and entry.char ~= raidEntry.char then
                        table.insert(newHRPlayers, entry.char)
                        entry.bonus = -1
                    end
                end
                newBonus = 101
                local oldBonuses = nil
                for _, dbEntry in ipairs(database) do
                    if dbEntry.itemID == raidEntry.itemID and dbEntry.bonus > 100 then
                        oldBonuses = oldBonuses or {}
                        table.insert(oldBonuses, dbEntry.bonus)
                    end
                end
                if oldBonuses then
                    newBonus = max(unpack(oldBonuses)) + 1
                end
                for i = 1, table.getn(newHRPlayers) do
                    for _, dbEntry in ipairs(database) do
                        if dbEntry.char == newHRPlayers[i] and dbEntry.itemID == raidEntry.itemID then
                            dbEntry.bonus = newBonus
                            break
                        end
                    end
                end
            else
                local n = table.getn(changes) + 1
                if not changes[n] then changes[n] = {} end
                changes[n][1] = string.format(GREEN_FONT_COLOR_CODE.."+|r %s", SmokeyLoot.GetColoredItemName(raidEntry.itemID))
                changes[n][2] = SmokeyLoot.GetColoredGuildMemberName(raidEntry.char)
                table.setn(changes, n)
                if not SmokeyLoot.GetBonus(raidEntry.itemID, raidEntry.char) then
                    -- this is new regular entry
                    table.insert(database, { char = raidEntry.char, itemID = raidEntry.itemID, bonus = newBonus })
                    changes[n][3] = string.format(GREEN_FONT_COLOR_CODE.."(%d)|r", newBonus)
                else
                    -- this is old regular entry
                    for _, dbEntry in ipairs(database) do
                        if dbEntry.char == raidEntry.char and dbEntry.itemID == raidEntry.itemID then
                            dbEntry.bonus = newBonus
                            break
                        end
                    end
                    changes[n][3] = string.format("(%d->%d)", raidEntry.bonus, newBonus)
                end
            end
        end
        return database, changes
    end
end

function SmokeyLoot.FinishRaid(newDatabase)
    printf("Finishing raid.")
    if SMOKEYLOOT.DATABASE.date == SmokeyLoot.GetRemoteVersion() and not SmokeyLoot.DBSyncInProgress then
        SMOKEYLOOT.RAID = {}
        SmokeyLoot.PushRaid()
        newDatabase = newDatabase or SmokeyLoot.GetNewDatabase()
        if newDatabase then
            SMOKEYLOOT.DATABASE = newDatabase
            SmokeyLoot.SetRemoteVersion()
            SmokeyLoot.PushDB()
        end
        SmokeyLoot.UpdateHR()
        SmokeyLoot.UpdateFrame()
    end
end

function SmokeyLoot.DialogScrollFrame_Update()
    local frame = SmokeyLootDialogFrameScrollFrame
    local numItems = table.getn(frame.data)
    local offset = FauxScrollFrame_GetOffset(frame)
    FauxScrollFrame_Update(frame, numItems, 9, 16, "SmokeyLootDialogFrameScrollChildButton", 292, 310)
    for i = 1, 9 do
        local index = i + offset
        local button = frame.Buttons[i]
        local item = frame.data[index]
        if index <= numItems then
            button:SetText(item[1])
            button.Column2:SetText(item[2])
            button.Column3:SetText(item[3])
            button:Show()
        else
            button:Hide()
        end
    end
end

function SmokeyLoot.FinishRaidButton_OnClick()
	if not IsMasterLooter() or SmokeyLoot.DBSyncInProgress then return end
	SmokeyLoot.PullDB()
    SmokeyLoot.EnableRaidControls()
    local newDatabase, changes = SmokeyLoot.GetNewDatabase()
    if newDatabase then
        SmokeyLootDialogFrame.newDatabase = newDatabase
        SmokeyLootDialogFrame:Show()
        SmokeyLootDialogFrameText:SetText("Do you want to apply bonuses?\nFollowing changes will occur:")
        SmokeyLootDialogFrameScrollFrame.data = changes
        SmokeyLoot.DialogScrollFrame_Update()
        SmokeyLootDialogFrameScrollFrame:SetVerticalScroll(1)
    end
end

function SmokeyLoot.PullDB()
	GuildRoster()

	if SmokeyLoot.PullingFrom or SmokeyLoot.Pushing or SmokeyLoot.InitiatedDBSync or SmokeyLoot.DBSyncInProgress then return end

	if SMOKEYLOOT.DATABASE.date < SmokeyLoot.GetRemoteVersion() then
		SmokeyLoot.InitiatedDBSync = true
		SmokeyLoot.PullingFrom = nil
        SmokeyLoot.GotResponse = false
		SmokeyLootPullButton:Disable()
		printf("Requesting database...")
		SendAddonMessage(SmokeyLoot.AddonName, "GET_DB_LATEST", "GUILD")
	end

	QueueFunction(3, function()
		if SMOKEYLOOT.DATABASE.date < SmokeyLoot.GetRemoteVersion() and not SmokeyLoot.PullingFrom then
            if not SmokeyLoot.GotResponse then
                printf("Looks like there is no one online who can share the latest database. :(")
            end
            SmokeyLoot.InitiatedDBSync = false
            SmokeyLoot.GotResponse = false
            SmokeyLootPullButton:Enable()
		end
	end)
end

function SmokeyLoot.PushDB()
	if not SmokeyLoot.IsOfficer() or SmokeyLoot.Pushing or SmokeyLoot.PullingFrom or SmokeyLoot.DBSyncInProgress or SMOKEYLOOT.DATABASE.date < SmokeyLoot.GetRemoteVersion() then
		return
	end

	local items = {}
	local messages = {}

	table.sort(SMOKEYLOOT.DATABASE, compare)

	for k, v in ipairs(SMOKEYLOOT.DATABASE) do
		if type(v) == "table" then
			if not items[v.itemID] then
				items[v.itemID] = true
				table.insert(messages, "0="..v.itemID.."=")
            elseif string.len(messages[table.getn(messages)]..v.char..";"..v.bonus..";") >= SmokeyLoot.AddonMessageMaxLength then
				table.insert(messages, "0="..v.itemID.."=")
			end
            local n = table.getn(messages)
            messages[n] = messages[n]..v.char..";"..v.bonus..";"
		end
	end

	if table.getn(messages) == 0 then return end

	SendAddonMessage(SmokeyLoot.AddonName, "start;"..SMOKEYLOOT.DATABASE.date..";"..table.getn(SMOKEYLOOT.DATABASE), "GUILD")
	SmokeyLoot.Pushing = true

	if SmokeyLoot.DBSyncInitiator then
		printf("Sharing database, requested by "..SmokeyLoot.DBSyncInitiator..", please, stay online until it's done.")
	end

	local i = 1
	local dbPushFrame = SmokeyLootDBPushFrame or CreateFrame("Frame", "SmokeyLootDBPushFrame")
	dbPushFrame:SetScript("OnUpdate", function()
		if messages[i] then
			SendAddonMessage(SmokeyLoot.AddonName, messages[i], "GUILD")
		end
		i = i + 1

		if i > table.getn(messages) then
			dbPushFrame:SetScript("OnUpdate", nil)
			SendAddonMessage(SmokeyLoot.AddonName, "end;"..SMOKEYLOOT.DATABASE.date, "GUILD")
			SmokeyLoot.Pushing = false
			SmokeyLoot.DBSyncInitiator = nil
			printf("Database is shared.")
		end
	end)
end

local messages = {}
function SmokeyLoot.PushRaid()
	if not IsMasterLooter() then return end

    SmokeyLootDialogFrame:Hide()

	arraywipe(messages)
	table.sort(SMOKEYLOOT.RAID, compare)
	for i, v in ipairs(SMOKEYLOOT.RAID) do
		if type(v) == "table" then
			table.insert(messages, string.format("%d;%d;%s;%d;%d;%d;%s", i, v.itemID, v.char, v.bonus, v.pluses, v.enabled and "1" or "0", v.gotHR and table.concat(v.gotHR, ",") or ""))
		end
	end

    local msg = string.format("R_start;%d;%s;%d", SMOKEYLOOT.RAID.flags or 0, SMOKEYLOOT.RAID.instance or "", SMOKEYLOOT.RAID.bossesLeft or 0)
    SendAddonMessage(SmokeyLoot.AddonName, msg, "RAID")

	local i = 1
	local raidPushFrame = SmokeyLootRaidPushFrame or CreateFrame("Frame", "SmokeyLootRaidPushFrame")
	raidPushFrame:SetScript("OnUpdate", function()
		if messages[i] then
			SendAddonMessage(SmokeyLoot.AddonName, messages[i], "RAID")
		end
		i = i + 1
		if i > table.getn(messages) then
			raidPushFrame:SetScript("OnUpdate", nil)
			SendAddonMessage(SmokeyLoot.AddonName, "R_end", "RAID")
		end
	end)
end

function SmokeyLoot.CheckDBSanity()
	if not SmokeyLoot.IsOfficer() then
		return
	end

	if SMOKEYLOOT.DATABASE.date < SmokeyLoot.GetRemoteVersion() then
		printf("You need to get latest database first.")
		return
	end

	local nonmembers, duplicates = 0, 0

	for k, v in ipairs(SMOKEYLOOT.DATABASE) do
		if not SMOKEYLOOT.GUILD[v.char] then
			printf("Non guild member entry: %s itemID: %d bonus: %d", v.char, v.itemID, v.bonus)
			nonmembers = nonmembers + 1
		end
	end
	local seen = {}
	local dup = {}
	for k, v in ipairs(SMOKEYLOOT.DATABASE) do
		if not seen[v.itemID..v.char] then
			seen[v.itemID..v.char] = true
		else
			table.insert(dup, v)
		end
	end
	for k, v in ipairs(dup) do
		printf("duplicated entry %d %s",v.itemID, v.char)
	end
	duplicates = table.getn(dup)

	printf("Non guild member entries (potentially): %d, duplicated entries: %d", nonmembers, duplicates)
end

function SmokeyLoot.GetRemoteVersion()
	GuildRoster()
	local _, _, name, time = string.find(GetGuildInfoText(), "\n(%a*)(%d+)$")
	time = tonumber(time) or 0
	name = name or ""
	return time, date("%d/%m/%y %H:%M:%S", time), name
end

function SmokeyLoot.SetRemoteVersion()
	if not SmokeyLoot.IsOfficer() then return 	end

	GuildRoster()
	SMOKEYLOOT.DATABASE.date = time()
	local stamp = UnitName("player")..SMOKEYLOOT.DATABASE.date
	local guildInfo = GetGuildInfoText()
	guildInfo = string.gsub(GetGuildInfoText(), "\n%a*%d+$", "")
	guildInfo = guildInfo.."\n"..stamp
	SetGuildInfoText(guildInfo)

    printf("New date has been set: %s", date("%d/%m/%y %H:%M:%S", SMOKEYLOOT.DATABASE.date))
end

function SmokeyLoot.GetLootMasterName()
	local method, partyIndex, raidIndex = GetLootMethod()
	if method ~= "master" then return nil, false end
	if partyIndex == 0 then return UnitName("player"), true end
	if partyIndex then return UnitName("party"..partyIndex), true end
	if raidIndex then return UnitName("raid"..raidIndex), true end
	if SmokeyLoot.Master then return SmokeyLoot.Master, true end
	return nil, true
end

function SmokeyLoot.UpdateHR()
	arraywipe(SMOKEYLOOT.HR)
	listwipe(SmokeyLoot.MyHRItemIDs)

	for k, v in ipairs(SMOKEYLOOT.DATABASE) do
		if v.bonus > 100 then
			local pos = v.bonus - 100
			local hrIndex = find(SMOKEYLOOT.HR, v.itemID)

			if not hrIndex then
				table.insert(SMOKEYLOOT.HR, { itemID = v.itemID })
				hrIndex = table.getn(SMOKEYLOOT.HR)
			end

			if not SMOKEYLOOT.HR[hrIndex][pos] then
				SMOKEYLOOT.HR[hrIndex][pos] = {}
			end

			table.insert(SMOKEYLOOT.HR[hrIndex][pos], v.char)

			if v.char == UnitName("player") then
				SmokeyLoot.MyHRItemIDs[v.itemID] = true
			end
		end
	end

	debugprint("HR list updated")
end

function SmokeyLoot.ToggleEditEntryFrame(id, add)
    local isOfficer = SmokeyLoot.IsOfficer()
    local isMaster = IsMasterLooter()

	if SmokeyLootEditEntryFrame:IsShown() or not (isOfficer or isMaster) then
		SmokeyLootEditEntryFrame:Hide()
		return
	end

	if SMOKEYLOOT.DATABASE.date < SmokeyLoot.GetRemoteVersion() then
		if isOfficer or isMaster then printf("You need to get latest database first.") end
		return
	end

	if SmokeyLoot.CurrentTab == "DATABASE" and isOfficer then
		SmokeyLootEditEntryFrameEntryIndex:SetText("Database Entry " .. id)
		SmokeyLootEditEntryFrameItemName:SetText(add and "" or GetItemInfo(SMOKEYLOOT.DATABASE[id].itemID))
		SmokeyLootEditEntryFrameEditBox2:SetNumber(add and 0 or SMOKEYLOOT.DATABASE[id].itemID)
		SmokeyLootEditEntryFrameEditBox3:SetText(add and "" or SMOKEYLOOT.DATABASE[id].char)
		SmokeyLootEditEntryFrameEditBox4:SetText(add and 0 or SMOKEYLOOT.DATABASE[id].bonus)
		SmokeyLootEditEntryFrameEditBox5:Hide()
		SmokeyLootEditEntryFramePluses:Hide()
		SmokeyLootEditEntryFrameEnabled:Hide()
		SmokeyLootEditEntryFrameEnabledCheckBox:Hide()
		SmokeyLootEditEntryFrameHint:SetText("Shift-click entries or chat links to copy paste values")
        SmokeyLootEditEntryFrame:Show()

	elseif SmokeyLoot.CurrentTab == "RAID" and isMaster then
		SmokeyLootEditEntryFrameEntryIndex:SetText("Raid Entry # " .. id)
		SmokeyLootEditEntryFrameItemName:SetText(add and "" or GetItemInfo(SMOKEYLOOT.RAID[id].itemID))
		SmokeyLootEditEntryFrameEditBox2:SetNumber(add and 0 or SMOKEYLOOT.RAID[id].itemID)
		SmokeyLootEditEntryFrameEditBox3:SetText(add and "" or SMOKEYLOOT.RAID[id].char)
		SmokeyLootEditEntryFrameEditBox4:SetText(add and 0 or SMOKEYLOOT.RAID[id].bonus)
		SmokeyLootEditEntryFrameEnabled:Show()
		SmokeyLootEditEntryFrameEnabledCheckBox:Show()
		SmokeyLootEditEntryFrameEnabledCheckBox:SetChecked(add and true or SMOKEYLOOT.RAID[id].enabled)

		if bit.band(SMOKEYLOOT.RAID.flags, SmokeyLoot.RAID_FLAG_PLUS_ONE) ~= 0 then
			SmokeyLootEditEntryFrameEditBox5:SetNumber(add and 0 or SMOKEYLOOT.RAID[id].pluses)
			SmokeyLootEditEntryFrameEditBox5:Show()
			SmokeyLootEditEntryFramePluses:Show()
		else
			SmokeyLootEditEntryFrameEditBox5:SetNumber(0)
			SmokeyLootEditEntryFrameEditBox5:Hide()
			SmokeyLootEditEntryFramePluses:Hide()
		end

		SmokeyLootEditEntryFrameHint:SetText("Shift-click entries or chat links to copy paste values\nSet bonus to -1 for recieved SR")
        SmokeyLootEditEntryFrame:Show()
    end

	if add then
		SmokeyLootEditEntryFrameDeleteButton:Hide()
	else
		SmokeyLootEditEntryFrameDeleteButton:Show()
	end

    SmokeyLootEditEntryFrame.id = id
    SmokeyLootEditEntryFrame.add = add
    SmokeyLootEditEntryFrame.tab = SmokeyLoot.CurrentTab
end

function SmokeyLoot.EditEntryFrame_OnHide()
	SmokeyLootEditEntryFrame.id = nil
	SmokeyLootEditEntryFrame.add = nil
	SmokeyLootEditEntryFrame.tab = nil
	SmokeyLoot.UpdateFrame()
end

function SmokeyLoot.EditEntryFrameAcceptButton_OnClick()
	local isOfficer = SmokeyLoot.IsOfficer()
	local isMaster = IsMasterLooter()
	if SMOKEYLOOT.DATABASE.date < SmokeyLoot.GetRemoteVersion() then
		if isOfficer or isMaster then printf("You need to get latest database first.") end
		return
	end
	local tab = SmokeyLootEditEntryFrame.tab
	local id = SmokeyLootEditEntryFrame.id
	local newItemID = SmokeyLootEditEntryFrameEditBox2:GetNumber()
	local newChar = strtrim(SmokeyLootEditEntryFrameEditBox3:GetText())
	local newBonus = tonumber(strtrim(SmokeyLootEditEntryFrameEditBox4:GetText()))
	local newEnabled = SmokeyLootEditEntryFrameEnabledCheckBox:GetChecked() and true or false
	
	if tab == "DATABASE" then
		if SmokeyLoot.DBSyncInProgress then return end
		if not isOfficer then
			SmokeyLootEditEntryFrame:Hide()
			return
		end
		if SmokeyLootEditEntryFrame.add then
			for k, v in ipairs(SMOKEYLOOT.DATABASE) do
				if v.char == newChar and v.itemID == newItemID then
					printf("Such entry already exists.")
					return
				end
			end
			table.insert(SMOKEYLOOT.DATABASE, id, {})
		end

		SMOKEYLOOT.DATABASE[id].itemID = newItemID
		SMOKEYLOOT.DATABASE[id].char = newChar
		SMOKEYLOOT.DATABASE[id].bonus = newBonus

		table.sort(SMOKEYLOOT.DATABASE, compare)

		SmokeyLoot.SetRemoteVersion()
		SmokeyLoot.UpdateHR()

	elseif tab == "RAID" then
		if not isMaster then
			SmokeyLootEditEntryFrame:Hide()
			return
		end
		local newPluses = SmokeyLootEditEntryFrameEditBox5:GetNumber()

		if SmokeyLootEditEntryFrame.add then
			for k, v in ipairs(SMOKEYLOOT.RAID) do
				if v.char == newChar and v.itemID == newItemID then
					printf("Such entry already exists.")
					return
				end
			end

			table.insert(SMOKEYLOOT.RAID, id, {})

			-- check if this item char combo exists in database, add pluses if it does
			for k, v in ipairs(SMOKEYLOOT.DATABASE) do
				if v.itemID == newItemID and v.char == newChar then
					SMOKEYLOOT.RAID[id].bonus = v.bonus
					break
				end
			end

			SMOKEYLOOT.RAID[id].bonus = SMOKEYLOOT.RAID[id].bonus or newBonus
		else
			for k, v in ipairs(SMOKEYLOOT.RAID) do
				if v.char == newChar and k ~= id then
					printf("%s entry already exists.", newChar)
					return
				end
			end
			SMOKEYLOOT.RAID[id].bonus = newBonus
		end

		SMOKEYLOOT.RAID[id].itemID = newItemID
		SMOKEYLOOT.RAID[id].char = newChar
		SMOKEYLOOT.RAID[id].pluses = newPluses
		SMOKEYLOOT.RAID[id].enabled = newEnabled

		SmokeyLoot.PushRaid()
	end

	SmokeyLootEditEntryFrame:Hide()
end

function SmokeyLoot.EditEntryFrameDeleteButton_OnClick()
	if SmokeyLoot.CurrentTab == "DATABASE" and SmokeyLoot.IsOfficer() then
		if SmokeyLoot.DBSyncInProgress then return end
		if SMOKEYLOOT.DATABASE.date < SmokeyLoot.GetRemoteVersion() then
			printf("You need to get latest database first.")
			return
		end
		table.remove(SMOKEYLOOT.DATABASE, SmokeyLootEditEntryFrame.id)
		SmokeyLoot.UpdateHR()
		SmokeyLoot.SetRemoteVersion()

	elseif SmokeyLoot.CurrentTab == "RAID" and IsMasterLooter() then
		table.remove(SMOKEYLOOT.RAID, SmokeyLootEditEntryFrame.id)
		SmokeyLoot.PushRaid()
	end

	SmokeyLootEditEntryFrame:Hide()
end

function SmokeyLoot.Button_OnEnter(self)
	if not self.lootSlot then return end

	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:SetLootItem(self.lootSlot)
	GameTooltip:Show()
end

function SmokeyLoot.Button_OnClick(self)
	if not self.lootSlot then return end

	if IsControlKeyDown() then
		DressUpItemLink(GetLootSlotLink(self.lootSlot))

	elseif IsShiftKeyDown() then
		if ChatFrameEditBox:IsVisible() then
			ChatFrameEditBox:Insert(GetLootSlotLink(self.lootSlot))
		end
	end
end

function SmokeyLoot.AddButton_OnClick()
	SmokeyLoot.ToggleEditEntryFrame(table.getn(SMOKEYLOOT[SmokeyLoot.CurrentTab]) + 1, true)
end

function SmokeyLoot.EnableRaidControls()
    local dialog = StaticPopup_FindVisible("SMOKEYLOOT_IMPORT_CANCEL") or SmokeyLootDialogFrame:IsVisible() or SmokeyLootEditEntryFrame:IsVisible()
    SmokeyLootAddButton:Disable()
    SmokeyLootClearButton:Disable()
    SmokeyLootFinishRaidButton:Disable()

    if dialog then return end

	if SmokeyLoot.CurrentTab == "RAID" then
        if table.getn(SMOKEYLOOT.RAID) > 0 then
            SmokeyLootClearButton:Enable()
            if IsMasterLooter() then
                if not SmokeyLoot.DBSyncInProgress then
                    SmokeyLootFinishRaidButton:Enable()
                end
                SmokeyLootAddButton:Enable()
                SmokeyLootClearButton:Enable()
            end
        end
	elseif SmokeyLoot.CurrentTab == "DATABASE" then
        if SmokeyLoot.IsOfficer() then
            SmokeyLootAddButton:Enable()
        end
	end
end

function SmokeyLoot.ClearButton_OnClick()
    SmokeyLootEditEntryFrame:Hide()
	SMOKEYLOOT.RAID = {}
	SmokeyLoot.PushRaid()
	SmokeyLoot.UpdateFrame()
end

local LootLinks = {}

function SmokeyLoot.AnnounceLoot()
	arraywipe(LootLinks)

	for index = 1, GetNumLootItems() do
		local link = GetLootSlotLink(index)
		local _, _, count = GetLootSlotInfo(index)

		if link then
			if count > 1 then
				table.insert(LootLinks, link.."x"..count)
			else
				table.insert(LootLinks, link)
			end
		end
	end

	local channel = IsRaidOfficer() and "RAID_WARNING" or "RAID"
	local firstSent = false

	for i = 1, table.getn(LootLinks) do
		local msg = ""

		if not firstSent then
			msg = "Loot: "
			firstSent = true
		end

		local length = string.len(msg)

		while LootLinks[i] and length + string.len(LootLinks[i]) <= ChatFrameEditBox:GetMaxBytes() do
			msg = msg..LootLinks[i]
			length = string.len(msg)
			i = i + 1
		end

		i = i - 1
		SendChatMessage(msg, channel)
	end
end

SLASH_SMOKEYLOOT1 = "/smokeyloot"
SLASH_SMOKEYLOOT2 = "/sloot"

SlashCmdList.SMOKEYLOOT = function(cmd)
	cmd = string.lower(cmd)
	if cmd == "versions" then
		if GetNumRaidMembers() == 0 then
			printf("You need to be in a raid group to query addon version.")
			return
		end

		listwipe(SmokeyAddonVersions)

		for i = 1, GetNumRaidMembers() do
			SmokeyAddonVersions[GetRaidRosterInfo(i)] = -1
		end

		printf("Starting addon version check.")

		SendAddonMessage(SmokeyLoot.AddonName, "REPORT_ADDON_VERSION", "RAID")

		QueueFunction(3, function()
			local outdated = ""
			local noAddon = ""
			local same = ""
			local higher = ""
			local myVersion = tonumber(GetAddOnMetadata(SmokeyLoot.AddonName, "Version"))

			for k, v in pairs(SmokeyAddonVersions) do
				if k ~= UnitName("player") then
					if v > myVersion then
						higher = higher..k.."("..v.."), "
					elseif v == myVersion then
						same = same..k..", "
					elseif v < myVersion and v ~= -1 then
						outdated = outdated..k.."("..v.."), "
					elseif v == -1 then
						noAddon = noAddon..k..", "
					end
				end
			end
			if noAddon ~= "" then printf("Did not report: %s", noAddon) end
			if outdated ~= "" then printf("Outdated: %s", outdated) end
			if same ~= "" then printf("Same version: %s", same) end
			if higher ~= "" then printf("Higher version: %s", higher) end
		end)

	elseif cmd == "debug" then
		SmokeyLootConfig.debugMessages = not SmokeyLootConfig.debugMessages
		printf("debug messages %s", SmokeyLootConfig.debugMessages and "on" or "off")

	elseif cmd == "sounds" then
		SmokeyLootConfig.sounds = not SmokeyLootConfig.sounds
		printf("sounds %s", SmokeyLootConfig.sounds and "on" or "off")

	elseif cmd == "alerts" then
		SmokeyLootConfig.alerts = not SmokeyLootConfig.alerts
		printf("alerts %s", SmokeyLootConfig.alerts and "on" or "off")

	else
		printf("/sloot versions - query raid members addon version")
		printf("/sloot sounds - toggle sounds")
		printf("/sloot alerts - toggle roll alerts")
		printf("/sloot debug - toggle debug messages")
	end
end

function SmokeyLoot.PopupFrame_OnShow()
	if not (SmokeyItem.id and SmokeyLootConfig.sounds) then return end
	local soundFile
	if SmokeyLoot.MyHRItemIDs[SmokeyItem.id] or string.find(SmokeyItem.candidates, UnitName("player").."@", 1, true) then
		soundFile = SmokeyLoot.Sounds.dropped[math.random(table.getn(SmokeyLoot.Sounds.dropped))]
	end
	if soundFile then
		debugprint("playing on show ["..soundFile.."] for ["..UnitName("player").."]")
		PlaySoundFile("Interface\\AddOns\\SmokeyLoot\\Sounds\\"..soundFile..".mp3")
	end
end

function SmokeyLoot.PlayRollResultSound()
	if not SmokeyLootConfig.sounds then return end
	local choise = SmokeyItem.choise
	local winner = SmokeyItem.winner
	local tmogWinner = SmokeyItem.tmogWinner
	if choise and choise ~= "PASS" and (winner or tmogWinner) then
		local name = UnitName("player")
		local sounds = (winner == name or tmogWinner == name) and SmokeyLoot.Sounds.won or SmokeyLoot.Sounds.lost
		local soundFile = sounds[math.random(table.getn(sounds))]
		if soundFile then
			debugprint("playing ["..soundFile.."] for ["..name.."]")
			PlaySoundFile("Interface\\AddOns\\SmokeyLoot\\Sounds\\"..soundFile..".mp3")
		end
	end
end

Sauce:RegisterType("customScale", {
	init = function(target, from)
		return from or target:GetScale()
	end,
	apply = function(target, from, to, t)
		local size = from + (to - from) * t
		target:SetScale(math.max(1, size))
	end,
})

local opts = {
    scaleUp = { type = "customScale", from = 1, to = 1.1, duration = 0.2 },
    scaleDown = { type = "customScale", from = 1.1, to = 1, duration = 0.2 },
    delay = { delay = 5 },
}

function SmokeyLoot.AlertAnimation(name, roll)
	if not SmokeyLootConfig.alerts then return end
	Sauce:Stop(SmokeyLootAlert)
	SmokeyLootAlert:Show()
	if roll > 69 then
		SmokeyLootAlertText:SetText(name.." rolls "..roll.."!")
		Sauce:Sequence({
			Sauce:Group({
				Sauce:SlideIn(SmokeyLootAlert, "DOWN", 40, 4),
				Sauce:FadeIn(SmokeyLootAlert, 4),
			}),
			Sauce:Tween(SmokeyLootAlert, opts.scaleUp),
			Sauce:Tween(SmokeyLootAlert, opts.scaleDown),
			Sauce:Tween(SmokeyLootAlert, opts.scaleUp),
			Sauce:Tween(SmokeyLootAlert, opts.scaleDown),
			Sauce:Tween(SmokeyLootAlert, opts.scaleUp),
			Sauce:Tween(SmokeyLootAlert, opts.scaleDown),
			Sauce:Shake(SmokeyLootAlert, 5, 1),
			Sauce:Tween(SmokeyLootAlert, opts.scaleUp),
			Sauce:Tween(SmokeyLootAlert, opts.scaleDown),
			Sauce:Tween(SmokeyLootAlert, opts.scaleUp),
			Sauce:Tween(SmokeyLootAlert, opts.scaleDown),
			Sauce:Tween(SmokeyLootAlert, opts.scaleUp),
			Sauce:Tween(SmokeyLootAlert, opts.scaleDown),
			Sauce:Shake(SmokeyLootAlert, 5, 1),
			Sauce:Tween(SmokeyLootAlert, opts.scaleUp),
			Sauce:Tween(SmokeyLootAlert, opts.scaleDown),
			Sauce:Tween(SmokeyLootAlert, opts.scaleUp),
			Sauce:Tween(SmokeyLootAlert, opts.scaleDown),
			Sauce:Tween(SmokeyLootAlert, opts.scaleUp),
			Sauce:Tween(SmokeyLootAlert, opts.scaleDown),
			Sauce:Shake(SmokeyLootAlert, 5, 1),
			Sauce:FadeOut(SmokeyLootAlert, 0.4),
		})
	elseif roll == 69 then
		SmokeyLootAlertText:SetText(name.." rolls 69! Nice!")
		SmokeyLootAlert:Show()
		Sauce:Sequence({
			Sauce:SlideIn(SmokeyLootAlert, "DOWN", 40, 0.3),
			Sauce:FadeOut(SmokeyLootAlert, 0.4, nil, opts.delay),
		})
	elseif roll == 1 then
		SmokeyLootAlertText:SetText(name.." rolls 1! ROFL")
		SmokeyLootAlert:Show()
		Sauce:Sequence({
			Sauce:SlideIn(SmokeyLootAlert, "DOWN", 40, 0.3),
			Sauce:Group({
				Sauce:Shake(SmokeyLootAlert, 5, 0.2),
				Sauce:Tween(SmokeyLootAlert, opts.scaleUp),
			}),
			Sauce:Tween(SmokeyLootAlert, opts.scaleDown),
			Sauce:FadeOut(SmokeyLootAlert, 0.4, nil, opts.delay),
		})
	end
end

function SmokeyLoot.IgnoreTmog_OnClick(self)
    if IsMasterLooter() then
        local checked = self:GetChecked() and true or false
        SmokeyItem.tmogIgnored = checked
        SendAddonMessage("SmokeyLoot", "tmogIgnored"..(checked and "1" or "0"), "RAID")
    end
    SmokeyLoot.GetWinner()
    SmokeyLoot.UpdateMLFrame()
end
