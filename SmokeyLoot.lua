local GetItemInfo = function(item)
    local itemName, itemLink, itemQuality, itemLevel, itemMinLevel, itemType, itemSubType, itemStackCount, itemEquipLoc, itemTexture = C_Item.GetItemInfo(item)
    return itemName, itemLink, itemQuality, itemMinLevel, itemType, itemSubType, itemStackCount, itemEquipLoc, itemTexture
end
local GetLootMethod = function()
    local method, partyID, raidID = C_PartyInfo.GetLootMethod()
    method = method == 1 and "roundrobin" or method == 2 and "master" or method == 3 and "group" or method == 4 and "needbeforegreed" or "freeforall"
    return method, partyID, raidID
end
local SetLootMethod = function(method, lootMaster)
    method = method == "roundrobin" and 1 or method == "master" and 2 or method == "group" and 3 or method == "needbeforegreed" and 4 or 0
    return C_PartyInfo.SetLootMethod(method, lootMaster)
end
local SendAddonMessage = C_ChatInfo.SendAddonMessage
local SendChatMessage = C_ChatInfo.SendChatMessage
local GetNumRaidMembers = GetNumGroupMembers
local GuildRoster = C_GuildInfo.GuildRoster
local GetGuildInfoText = C_GuildInfo.GetInfoText
local GetAddOnMetadata = C_AddOns.GetAddOnMetadata
local IsRaidLeader = function() return UnitIsGroupLeader("player") end
local IsRaidOfficer = function() return UnitIsGroupLeader("player") or UnitIsGroupAssistant("player") end
local GetItemQualityColor = function(q) local r,g,b,c = C_Item.GetItemQualityColor(q) return r,g,b,"|c"..c end
local LootSlotIsCoin = function(slot) return GetLootSlotType(slot) == Enum.LootSlotType.Money end
local LootSlotIsItem = function(slot) return GetLootSlotType(slot) == Enum.LootSlotType.Item end
local GetLootSlotInfo = function(slot)
    local lootIcon, lootName, lootQuantity, currencyID, lootQuality, locked, isQuestItem, questID, isActive, isCoin = GetLootSlotInfo(slot)
    return lootIcon, lootName, lootQuantity, lootQuality
end

local L = SmokeyLoot.L
local Sauce = PizzaSauce

local printf = SmokeyLoot.printf
local debugprint = SmokeyLoot.debugprint
local debugprintf = SmokeyLoot.debugprintf
local strsplit = SmokeyLoot.strsplit
local strtrim = SmokeyLoot.strtrim
local arraywipe = SmokeyLoot.arraywipe
local listwipe = SmokeyLoot.listwipe
local tsize = SmokeyLoot.tsize
local copytable = SmokeyLoot.copytable
local find = SmokeyLoot.find
local CacheItem = SmokeyLoot.CacheItem
local IsMasterLooter = SmokeyLoot.IsMasterLooter
local IsOfficer = SmokeyLoot.IsOfficer

SLASH_SMOKEYLOOT1 = "/smokeyloot"
SLASH_SMOKEYLOOT2 = "/sloot"

SmokeyLoot.CurrentTab = "DATABASE"
SmokeyLoot.CurrentLootSource = nil
SmokeyLoot.Master = nil
SmokeyLoot.PullingFrom = nil
SmokeyLoot.DBSyncInProgress = false
SmokeyLoot.InitiatedDBSync = false
SmokeyLoot.DBSyncInitiator = nil
SmokeyLoot.Pushing = false
SmokeyLoot.GotResponse = false

local MaxLootButtons = 6
local MaxEntries = 32

local LootLinks = {}
local Lookup = {}
local Candidates = {}
local SRCandidates = {}
local Ranks = {}
local Roster = {}
local Messages = {}
local Rolls = { HR = {}, SR = {}, MS = {}, OS = {}, TMOG = {}, }

SmokeyLoot.SearchResult = {}
SmokeyLoot.AlreadyRolled = {}
SmokeyLoot.MyHRItemIDs = {}
SmokeyLoot.AddonVersions = {}
SmokeyLoot.IncomingDB = {}
SmokeyLoot.BackupRAID = {}
SmokeyLoot.Item = {}

function SmokeyLoot.Item:Reset()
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
    listwipe(SmokeyLoot.AlreadyRolled)
end

SmokeyLoot.Item:Reset()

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


CreateFrame("GameTooltip", "SmokeyLootScanTooltip", nil, "GameTooltipTemplate")
SmokeyLootScanTooltip:SetOwner(WorldFrame, "ANCHOR_NONE")
CreateFrame("GameTooltip", "SmokeyLootEntryTooltip", UIParent, "GameTooltipTemplate")

CreateFrame("Frame", "SmokeyLootDelayFrame")
SmokeyLootDelayFrame.Queue = {}
SmokeyLootDelayFrame.dbElapsed = nil
SmokeyLootDelayFrame.dbTimeout = 5
SmokeyLootDelayFrame.QueueFunction = function(delay, func)
	table.insert(SmokeyLootDelayFrame.Queue, { executeTime = GetTime() + delay, func = func })
end

SmokeyLootDelayFrame:SetScript("OnUpdate", function(self, elapsed)
	if SmokeyLootDelayFrame.dbElapsed and SmokeyLoot.PullingFrom then
		SmokeyLootDelayFrame.dbElapsed = SmokeyLootDelayFrame.dbElapsed + elapsed
		if SmokeyLootDelayFrame.dbElapsed >= SmokeyLootDelayFrame.dbTimeout then
			SmokeyLootDelayFrame.dbElapsed = nil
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
	if not SmokeyLootDelayFrame.Queue[1] then return end
	if GetTime() >= SmokeyLootDelayFrame.Queue[1].executeTime then
		SmokeyLootDelayFrame.Queue[1].func()
		table.remove(SmokeyLootDelayFrame.Queue, 1)
	end
end)

local function LootPopupOnUpdate()
    local id = SmokeyLoot.Item.id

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
        SmokeyLoot.Item.link = link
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

CreateFrame("Frame", "SmokeyLootLootSourceFrame", WorldFrame)
SmokeyLootLootSourceFrame:Hide()
SmokeyLootLootSourceFrame.elapsed = 0
SmokeyLootLootSourceFrame:SetScript("OnUpdate", function(self, elapsed)
	-- self.elapsed = self.elapsed + elapsed
	-- if self.elapsed < 0.2 then return end
	-- self.elapsed = 0
	-- local guid = SmokeyLoot.Item.lootSource
	-- if guid and guid ~= "chest" then
	-- 	if not UnitExists(guid) or not UnitIsDead(guid) then
	-- 		SmokeyLoot.CancelRoll()
	-- 	end
	-- end
end)

function SmokeyLoot.OnLoad()
	table.insert(UISpecialFrames, "SmokeyLootFrame")
	table.insert(UISpecialFrames, "SmokeyLootDialogFrame")
	SmokeyLootFrame:RegisterForDrag("LeftButton")
	SmokeyLootFrame:RegisterEvent("ADDON_LOADED")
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

function SmokeyLoot.OnEvent(event, ...)
    local arg1, arg2, arg3, arg4 = ...

	if event == "ADDON_LOADED" then
		if arg1 ~= SmokeyLoot.AddonName then return end
		SmokeyLootFrame:UnregisterEvent(event)

        SmokeyLootFrame:RegisterEvent("GUILD_ROSTER_UPDATE")
        SmokeyLootFrame:RegisterEvent("CHAT_MSG_ADDON")
        SmokeyLootFrame:RegisterEvent("CHAT_MSG_SYSTEM")
        SmokeyLootFrame:RegisterEvent("PARTY_LEADER_CHANGED")
        SmokeyLootFrame:RegisterEvent("PARTY_LOOT_METHOD_CHANGED")
        SmokeyLootFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
        SmokeyLootFrame:RegisterEvent("GROUP_ROSTER_UPDATE")
        SmokeyLootFrame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
        C_ChatInfo.RegisterAddonMessagePrefix(SmokeyLoot.AddonName)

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

		listwipe(Lookup)
		for i = 1, GetNumGuildMembers(true) do
			local name, rank, rankIndex, level, class, zone, note, officerNote, online, status = GetGuildRosterInfo(i)
			if name then
				Lookup[name] = true
				if not SMOKEYLOOT.GUILD[name] then SMOKEYLOOT.GUILD[name] = {} end
				SMOKEYLOOT.GUILD[name].rankName = rank
				SMOKEYLOOT.GUILD[name].rankIndex = rankIndex
				SMOKEYLOOT.GUILD[name].class = strupper(class)
				SMOKEYLOOT.GUILD[name].main = SmokeyLoot.AltRanks[rank] and strtrim(string.lower(officerNote)) ~= "guild bank" and strtrim(string.gsub(officerNote, "%..*", "")) or nil
			end
		end

		for name in pairs(SMOKEYLOOT.GUILD) do
			if not Lookup[name] then SMOKEYLOOT.GUILD[name] = nil end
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
        SmokeyLoot.RegisterBossEvents()

	elseif event == "GROUP_ROSTER_UPDATE" then
		-- debugprint(event)
		SmokeyLoot.ResetRollers()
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

		if not SmokeyLoot.Item.id then return end
        
		-- Reading rolls from chat
		local _, _, player, roll, min, max = string.find(arg1, SmokeyLoot.Patterns.rollResult)
		roll, min, max = tonumber(roll), tonumber(min), tonumber(max)
		debugprint(event, "player:", player, "roll:", roll, "max:", max, "AlreadyRolled:", SmokeyLoot.AlreadyRolled[player])

		if isMaster and SmokeyLoot.AlreadyRolled[player] then
			printf("%s already rolled on %s.", player, SmokeyLoot.Item.link)
		end

		if player and roll and max and not SmokeyLoot.AlreadyRolled[player] then
			if isMaster and not string.find(SmokeyLoot.Item.candidates, player, 1, true) then
                printf("%s is not a candidate for %s.", player, SmokeyLoot.Item.link)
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
					if v.itemID == SmokeyLoot.Item.id and v.char == player and v.bonus == max then
						isAllowed = true
						break
					end
				end

				if isAllowed then
					if max < SmokeyLoot.Item.lowestHR then
						SmokeyLoot.Item.lowestHR = max
						listwipe(Rolls.HR)
					end
					if max == SmokeyLoot.Item.lowestHR then
						Rolls.HR[player] = roll
					end
				elseif isMaster then
					printf("%s is not allowed to roll HR on %s.", player, SmokeyLoot.Item.link)
				end

			elseif rollType == "SR" then
				local isAllowed = false
				for k, v in ipairs(SMOKEYLOOT.RAID) do
					if v.itemID == SmokeyLoot.Item.id and v.char == player then
						Rolls.SR[player] = roll + (v.bonus ~= -1 and v.bonus or 0)
						isAllowed = true
						break
					end
				end

				if not isAllowed and isMaster then
					printf("%s is not allowed to roll SR on %s.", player, SmokeyLoot.Item.link)
				end

			elseif rollType == "MS" then
				local isAllowed = false
				for i = 1, 40 do
					if UnitName("raid"..i) == player then
						isAllowed = SmokeyLoot.CanRollMS(SmokeyLoot.Item.id, "raid"..i)
						break
					end
				end

				if isAllowed then
                    if bit.band(SMOKEYLOOT.RAID.flags, SmokeyLoot.RAID_FLAG_PLUS_ONE) == 0 or SMOKEYLOOT.RAID[index].pluses == SmokeyLoot.Item.lowestPlus then
						Rolls.MS[player] = roll
					elseif SMOKEYLOOT.RAID[index].pluses < SmokeyLoot.Item.lowestPlus then
						SmokeyLoot.Item.lowestPlus = SMOKEYLOOT.RAID[index].pluses
						Rolls.MS[player] = roll
						-- discard rolls with higher pluses than new lowest plus
						for k, v in pairs(Rolls.MS) do
							for k2, v2 in ipairs(SMOKEYLOOT.RAID) do
								if v2.char == k and v2.pluses > SmokeyLoot.Item.lowestPlus then
									Rolls.MS[k] = nil
								end
							end
						end
					end
				elseif isMaster then
					printf("%s is not allowed to roll MS on %s.", player, SmokeyLoot.Item.link)
				end

			elseif rollType == "OS" then
				Rolls.OS[player] = roll

			elseif rollType == "TMOG" then
				local isAllowed
				for i = 1, 40 do
					if UnitName("raid"..i) == player then
						isAllowed = SmokeyLoot.CanRollTransmog(SmokeyLoot.Item.id, "raid"..i)
						break
					end
				end

				if isAllowed then
					Rolls.TMOG[player] = roll
				elseif isMaster then
					printf("%s is not allowed to roll Transmog on %s.", player, SmokeyLoot.Item.link)
				end
			end

			SmokeyLoot.AlreadyRolled[player] = true

			local name = UnitName("player")
			local wasWinner = SmokeyLoot.Item.winner == name
			local wasTmogWinner = SmokeyLoot.Item.tmogWinner == name

			SmokeyLoot.GetWinner()

			if SmokeyLootConfig.sounds and SmokeyLoot.Item.winner ~= name and SmokeyLoot.Item.tmogWinner ~= name and (wasWinner or wasTmogWinner or (player == name)) then
				local soundFile
				if SmokeyLoot.RollWeights[SmokeyLoot.Item.winType] and SmokeyLoot.RollWeights[rollType] and SmokeyLoot.RollWeights[rollType] < SmokeyLoot.RollWeights[SmokeyLoot.Item.winType] then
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

		if arg1 == SmokeyLoot.Item.slot and SmokeyLoot.Item.lootSource == SmokeyLoot.CurrentLootSource and isMaster then
			for i = 1, table.getn(SMOKEYLOOT.RAID) do
				if SMOKEYLOOT.RAID[i].char == SmokeyLoot.Item.winner then
					if SmokeyLoot.Item.winType == "MS" then
                        if bit.band(SMOKEYLOOT.RAID.flags, SmokeyLoot.RAID_FLAG_PLUS_ONE) ~= 0 then
							SMOKEYLOOT.RAID[i].pluses = SMOKEYLOOT.RAID[i].pluses + 1
						end
					elseif SmokeyLoot.Item.winType == "SR" then
						SMOKEYLOOT.RAID[i].bonus = -1
					elseif SmokeyLoot.Item.winType == "HR" then
						if not SMOKEYLOOT.RAID[i].gotHR then
							SMOKEYLOOT.RAID[i].gotHR = {}
						end
						table.insert(SMOKEYLOOT.RAID[i].gotHR, SmokeyLoot.Item.id)
					end
					break
				end
			end

			local channel = IsRaidOfficer() and "RAID_WARNING" or "RAID"
			if SmokeyLoot.Item.givenTo then
				if SmokeyLoot.Item.givenTo == SmokeyLoot.Item.tmogWinner then
					SendChatMessage(string.format(SmokeyLoot.fmt.trade, SmokeyLoot.Item.tmogWinner, SmokeyLoot.Item.tmogWinner, SmokeyLoot.Item.tmogWinRoll, "TMOG", SmokeyLoot.Item.link, SmokeyLoot.Item.winner, SmokeyLoot.Item.winner, SmokeyLoot.Item.winRoll, SmokeyLoot.Item.winType), channel)
					if SmokeyLoot.Item.tmogWinner ~= UnitName("player") then
						SendChatMessage(string.format(SmokeyLoot.fmt.tradeWhisper, SmokeyLoot.Item.link, SmokeyLoot.Item.winner, SmokeyLoot.Item.winner), "WHISPER", nil, SmokeyLoot.Item.tmogWinner)
					end
				elseif SmokeyLoot.Item.givenTo == SmokeyLoot.Item.winner then
					SendChatMessage(string.format(SmokeyLoot.fmt.win, SmokeyLoot.Item.winner, SmokeyLoot.Item.winner, SmokeyLoot.Item.link, SmokeyLoot.Item.winRoll, SmokeyLoot.Item.winType), channel)
				end
				SmokeyLoot.PlayRollResultSound()
				SmokeyLoot.CancelRoll(true)
			else
				SmokeyLoot.CancelRoll()
			end

			SmokeyLoot.PushRaid()
		end

		SmokeyLoot.ResetRollers()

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
				local _, _, itemString, count = string.find(message, "StartRoll:(item:%d+:%d+:%d+:%d+);(%d+);")
                if not itemString then return end

                local _, _, id = string.find(itemString, "item:(%d+)")
                id = tonumber(id)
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
                    SmokeyLoot.Item.id = id
                    SmokeyLoot.Item.link = link
                    -- SmokeyItem.candidates = candidates
                end

				if SmokeyLoot.CanRollHR(SmokeyLoot.Item.id) then
					SmokeyLootPopupFrameHR:EnableMouse(true)
					SmokeyLootPopupFrameHR:SetAlpha(1)
				else
					SmokeyLootPopupFrameHR:EnableMouse(false)
					SmokeyLootPopupFrameHR:SetAlpha(0.5)
				end

				if SmokeyLoot.CanRollSR(SmokeyLoot.Item.id) then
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
                    message = string.sub(message, 3)
                    local version = 0
                    local _, _, major, patch = string.find(message, "^(%d+)%.(%d+)$")
                    if not major then major = tonumber(message) end
                    if major then version = major * 100 + (patch or 0) end
					SmokeyLoot.AddonVersions[sender] = version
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
						SmokeyLoot.Item.tmogIgnored = string.sub(message, -1, -1) == "1" and true or false
						SmokeyLoot.GetWinner()
				
					elseif string.find(message, "^EndRoll") then
						-- ending roll, hide popup
						debugprintf("[%s] %s", sender, message)
						if string.sub(message, -1, -1) == "0" then -- success
							SmokeyLoot.PlayRollResultSound()
						end
						SmokeyLootPopupFrame:Hide()
						SmokeyLoot.Item:Reset()
						SmokeyLoot.ResetRollers()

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
			if message == "GET_DB_LATEST" and IsOfficer() then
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
			if string.find(message, "^VDB_%d+") and IsOfficer(sender) then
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
			if string.find(message, "^start;%d+;%d+") and IsOfficer(sender) then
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
					SmokeyLootDelayFrame.dbElapsed = 0

					SmokeyLootFinishRaidButton:Disable()
					SmokeyLootFrameProgressBar:Show()
					SmokeyLootFrameProgressBar:SetMinMaxValues(0, tonumber(max))
					SmokeyLootFrameProgressBar:SetValue(0)
					SmokeyLootFrameProgressBarText:SetText("0%")
					SmokeyLootFrameDBDate:SetText("Database version: updating...")
					SmokeyLootPullButton:Hide()
					printf("Updating database, provided by "..SmokeyLoot.PullingFrom..", please, stay online until it's done.")
				end

			elseif string.find(message, "^end;%d+") and IsOfficer(sender) then
				debugprintf("[%s] %s", sender, message)
				SmokeyLoot.DBSyncInProgress = false

				if SmokeyLoot.PullingFrom and SmokeyLoot.PullingFrom == sender then
					SmokeyLoot.PullingFrom = nil
					SmokeyLoot.InitiatedDBSync = false
					SmokeyLootDelayFrame.dbElapsed = nil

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

			elseif string.find(message, "(%d+)=(%d+)=") and IsOfficer(sender) then
				SmokeyLoot.DBSyncInProgress = true

				if SmokeyLoot.PullingFrom and SmokeyLoot.PullingFrom == sender then
                    local _, _, index, itemID = string.find(message, "(%d+)=(%d+)=")
					itemID = tonumber(itemID)

					if itemID then
						SmokeyLootDelayFrame.dbElapsed = 0
						message = string.gsub(message, "%d+=%d+=", "")

						for char, bonus in string.gmatch(message, "(%a+);(%d+);") do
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

function SmokeyLoot.UpdateFrame(scrolling)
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

			if entry:IsMouseOver() then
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
	if not scrolling then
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

function SmokeyLoot.Entry_OnLoad(self)
	local name = self:GetName()
	self.Icon = _G[name.."Icon"]
	self.Text = _G[name.."Text"]
	self.Column1 = _G[name.."Column1"]
	self.Column2 = _G[name.."Column2"]
	self.Column3 = _G[name.."Column3"]
    self.Background:SetVertexColor(1, 1, 1, 0.2)
    self.UpdateTooltip = SmokeyLoot.Entry_OnEnter
end

function SmokeyLoot.Entry_OnEnter(self)
	self.Background:SetVertexColor(1, 1, 1, 0.5)

	local data = self.data
	if not data then return end

	local itemID = data.itemID

	GameTooltip:SetOwner(self, "ANCHOR_NONE")
	SmokeyLootEntryTooltip:SetOwner(self, "ANCHOR_NONE")

	if SmokeyLoot.CurrentTab == "HR" then
		if itemID > 0 then
			GameTooltip:SetHyperlink("item:"..itemID)
		end

		SmokeyLootEntryTooltip:SetText("Hard reserve queue:")
		for i, players in ipairs(data) do
			local names = ""
			for j, member in ipairs(players) do
				names = names..SmokeyLoot.GetColoredGuildMemberName(member)
				if players[j + 1] then names = names..", " end
			end
			SmokeyLootEntryTooltip:AddLine(i..". "..names)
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

		SmokeyLootEntryTooltip:AddLine(char)
		SmokeyLootEntryTooltip:AddLine("ItemID: "..itemID)
        if bit.band(SMOKEYLOOT.RAID.flags, SmokeyLoot.RAID_FLAG_PLUS_ONE) ~= 0 then
            SmokeyLootEntryTooltip:AddLine("Pluses: "..data.pluses)
        else
            SmokeyLootEntryTooltip:AddLine("Pluses: "..NOT_APPLICABLE)
        end
		if data.gotHR then
			SmokeyLootEntryTooltip:AddLine("Got HR: "..table.concat(data.gotHR, ", "))
		end
	
	elseif SmokeyLoot.CurrentTab == "DATABASE" then
		if itemID > 0 then
			GameTooltip:SetHyperlink("item:"..itemID)
			SmokeyLootEntryTooltip:AddLine("ItemID: "..itemID)
			local itemName, itemLink, itemQuality, itemLevel, itemType, itemSubType, itemCount, itemEquipLoc, itemTexture = GetItemInfo(itemID)
			self.Text:SetText(itemName or "???")
			self.Icon:SetTexture(itemTexture or "Interface\\Icons\\INV_Misc_QuestionMark")
			local r, g, b = 1, 0.2, 0.2
			if itemQuality then r, g, b = GetItemQualityColor(itemQuality) end
			self.Text:SetTextColor(r, g, b)
		end
	end

	SmokeyLootEntryTooltip:SetPoint("BOTTOMRIGHT", self, "TOPLEFT", -14, 0)
	GameTooltip:SetPoint("TOPRIGHT", SmokeyLootEntryTooltip, "BOTTOMRIGHT", 0, 0)
	GameTooltip:Show()
	SmokeyLootEntryTooltip:Show()

	local top = GameTooltip:GetTop()
	local bottom = SmokeyLootEntryTooltip:GetBottom()

	if (top and bottom) and (top > bottom) then
		SmokeyLootEntryTooltip:ClearAllPoints()
		GameTooltip:ClearAllPoints()
		GameTooltip:SetPoint("TOPRIGHT", self, "BOTTOMLEFT", -14, 0)
		SmokeyLootEntryTooltip:SetPoint("BOTTOMRIGHT", GameTooltip, "TOPRIGHT", 0, 0)
	end
end

function SmokeyLoot.Entry_OnLeave(self)
    self.Background:SetVertexColor(1, 1, 1, 0.2)
	GameTooltip:Hide()
	SmokeyLootEntryTooltip:Hide()
end

function SmokeyLoot.Entry_OnClick(self)
    local dialog = StaticPopup_FindVisible("SMOKEYLOOT_IMPORT_CONFIRM") or SmokeyLootDialogFrame:IsVisible()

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
	elseif ChatFrame1EditBox:IsVisible() then
		editBox = ChatFrame1EditBox
	end
	local itemName, itemString, quality = GetItemInfo(itemID or 0)
	if itemName and editBox then
		local r, g, b, color = GetItemQualityColor(quality)
		editBox:Insert(string.format("%s|H%s|h[%s]|h|r", color, itemString, itemName))
	end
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
	if not SmokeyLoot.Item.id then
		SmokeyLootPopupFrame:Hide()
		return
	end

	SmokeyLoot.Item.choise = choise

	local max
	if choise == "HR" then
		for k, v in ipairs(SMOKEYLOOT.DATABASE) do
			if v.itemID == SmokeyLoot.Item.id and v.char == UnitName("player") and v.bonus > 100 then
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


local function ApplyRankPrioRule(rollType)
	if not tonumber(SmokeyLoot.Item.id) then
		return
	end

	local itemName, itemLink, itemQuality, itemLevel, itemType, itemSubType, itemCount, itemEquipLoc, itemTexture = GetItemInfo(SmokeyLoot.Item.id)

	if itemType ~= L["Recipe"] and not SmokeyLoot.RankPrioItems[SmokeyLoot.Item.id] then
		return
	end

	if itemSubType == L["Book"] then
		return
	end

	-- ranks go in reverse, lower number - higher rank
	arraywipe(Ranks)

	for name in pairs(Rolls[rollType]) do
		local rank = tonumber(SMOKEYLOOT.GUILD[name].rankIndex)
		if SMOKEYLOOT.GUILD[name] and rank then
			if rank == SmokeyLoot.AltRanks["Hemp Corsair"] then
				rank = SmokeyLoot.AltRanks["Swab Toker"]
			elseif rank == SmokeyLoot.OfficerRanks["Dank Sparrow"] or rank == SmokeyLoot.OfficerRanks["Lieutenant Kush"] then
				rank = SmokeyLoot.BongRank
			end
			table.insert(Ranks, rank)
		end
	end

	local highestRank = min(unpack(Ranks))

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
	SmokeyLoot.Item.winner = nil
	SmokeyLoot.Item.winRoll = 0
	SmokeyLoot.Item.winType = nil
	SmokeyLoot.Item.tmogWinner = nil
	SmokeyLoot.Item.tmogWinRoll = 0

	if next(Rolls.HR) then
		for k, v in pairs(Rolls.HR) do
			if v > SmokeyLoot.Item.winRoll then
				SmokeyLoot.Item.winRoll = v
				SmokeyLoot.Item.winner = k
				SmokeyLoot.Item.winType = "HR"
			end
		end
	elseif next(Rolls.SR) then
		for k, v in pairs(Rolls.SR) do
			if v > SmokeyLoot.Item.winRoll then
				SmokeyLoot.Item.winRoll = v
				SmokeyLoot.Item.winner = k
				SmokeyLoot.Item.winType = "SR"
			end
		end
	elseif next(Rolls.MS) then
		ApplyBongoAltRule("MS")
		ApplyRankPrioRule("MS")
		for k, v in pairs(Rolls.MS) do
			if v > SmokeyLoot.Item.winRoll then
				SmokeyLoot.Item.winRoll = v
				SmokeyLoot.Item.winner = k
				SmokeyLoot.Item.winType = "MS"
			end
		end
	elseif next(Rolls.OS) then
		ApplyBongoAltRule("OS")
		ApplyRankPrioRule("OS")
		for k, v in pairs(Rolls.OS) do
			if v > SmokeyLoot.Item.winRoll then
				SmokeyLoot.Item.winRoll = v
				SmokeyLoot.Item.winner = k
				SmokeyLoot.Item.winType = "OS"
			end
		end
	elseif next(Rolls.TMOG) then
		ApplyBongoAltRule("TMOG")
		for k, v in pairs(Rolls.TMOG) do
			if v > SmokeyLoot.Item.winRoll then
				SmokeyLoot.Item.winRoll = v
				SmokeyLoot.Item.winner = k
				SmokeyLoot.Item.winType = "TMOG"
			end
		end
	end

	if SmokeyLoot.Item.winner and next(Rolls.TMOG) and not SmokeyLoot.Item.tmogIgnored then
		for k, v in pairs(Rolls.TMOG) do
			if v > SmokeyLoot.Item.tmogWinRoll and k ~= SmokeyLoot.Item.winner then
				SmokeyLoot.Item.tmogWinRoll = v
				SmokeyLoot.Item.tmogWinner = k
			end
		end
	end
	debugprint("winner:", SmokeyLoot.Item.winner, "tmogWinner:", SmokeyLoot.Item.tmogWinner)
end


function SmokeyLoot.StartOrEndRoll(slot)
	if not slot then return end

	local link = GetLootSlotLink(slot)
	local _, _, itemID = string.find(link or "", "item:(%d+)")
	itemID = tonumber(itemID)
	if not itemID then return end

	local itemTexture, itemName, itemCount, itemQuality = GetLootSlotInfo(slot)

	if not SmokeyLoot.Item.id and SmokeyLoot.CurrentLootSource then
		-- Start Roll
		SmokeyLoot.Item.id = itemID
		SmokeyLoot.Item.slot = slot
		SmokeyLoot.Item.link = link
		SmokeyLoot.Item.lowestPlus = 420
		SmokeyLoot.Item.lowestHR = 420
		SmokeyLoot.Item.lootSource = SmokeyLoot.CurrentLootSource
		
		listwipe(Rolls)
		arraywipe(SRCandidates)
		arraywipe(Candidates)

		local numRaidMembers = GetNumRaidMembers()
		local _, _, _, _, _, _, myZone = GetRaidRosterInfo(numRaidMembers)
		for i = 1, 40 do
			local candidate = GetMasterLootCandidate(SmokeyLoot.Item.slot, i)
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

		SmokeyLoot.Item.candidates = table.concat(Candidates, ",")
		if table.getn(SRCandidates) > 0 then
			SendChatMessage("Starting roll on "..link.." (SR by "..table.concat(SRCandidates, ", ")..")", IsRaidOfficer() and "RAID_WARNING" or "RAID")
		else
			SendChatMessage("Starting roll on "..link, IsRaidOfficer() and "RAID_WARNING" or "RAID")
		end
        local _, _, itemString, id, enchant, suffix, unique = string.find(link, "(item:(%d+):(%d*):%d*:%d*:%d*:%d*:(%d*):(%d*))")
        id = tonumber(id)
        if enchant == "" then enchant = 0 end
        if suffix == "" then suffix = 0 end
        if unique == "" then unique = 0 end
        itemString = string.format("item:%d:%d:%d:%d", id, enchant, suffix, unique)
		local msg = string.format("StartRoll:%s;%d;", itemString, itemCount)
        SendAddonMessage(SmokeyLoot.AddonName, msg, "RAID")
		SmokeyLootLootSourceFrame:Show()

	else
		-- End Roll
		if not SmokeyLoot.Item.winner and not SmokeyLoot.Item.tmogWinner then
			SmokeyLoot.CancelRoll()
			return
		end

		if itemID == SmokeyLoot.Item.id then
			if GetNumRaidMembers() > 0 then
				local name
				SmokeyLoot.Item.tmogIgnored = SmokeyLootMLFrameIgnoreTmog:GetChecked() and true or false
				if SmokeyLoot.Item.tmogWinner and not SmokeyLoot.Item.tmogIgnored then
					name = SmokeyLoot.Item.tmogWinner
				else
					name = SmokeyLoot.Item.winner
				end
				for i = 1, 40 do
					if name == GetMasterLootCandidate(SmokeyLoot.Item.slot, i) then
						-- if SmokeyItem.lootSource ~= "chest" then
							SmokeyLoot.Item.givenTo = name
							-- SmokeyItem.recieved = nil
							GiveMasterLoot(SmokeyLoot.Item.slot, i)
						-- else
						-- 	SmokeyLoot.OnEvent("LOOT_SLOT_CLEARED", SmokeyItem.slot)
						-- end
						break
					end
				end
			end
			if not SmokeyLoot.Item.givenTo then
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
	SmokeyLoot.Item:Reset()
	SmokeyLoot.UpdateMLFrame()
	SmokeyLoot.ResetRollers()
	SmokeyLootLootSourceFrame:Hide()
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

	for i = 1, MaxLootButtons do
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
					MaxLootButtons = buttonIndex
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
				
				if SmokeyLoot.Item.id then
					if SmokeyLoot.Item.id == id and SmokeyLoot.Item.lootSource == SmokeyLoot.CurrentLootSource then
						SmokeyLoot.Item.slot = i
						if SmokeyLoot.Item.winner then
							local text = SmokeyLoot.Item.winner.." ("..SmokeyLoot.Item.winType..")"
							if SmokeyLoot.Item.tmogWinner and not SmokeyLootMLFrameIgnoreTmog:GetChecked() then
								text = SmokeyLoot.Item.tmogWinner.." (TMOG)->"..text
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

function SmokeyLoot.ResetRollers()
	if not SmokeyLoot.Item.id then
		listwipe(SmokeyLoot.AlreadyRolled)
	end
end

StaticPopupDialogs["SMOKEYLOOT_IMPORT_CONFIRM"] = {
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
    for itemID in string.gmatch(text, "(%d+),%a+") do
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

    listwipe(Roster)
    for i = 1, GetNumRaidMembers() do Roster[GetRaidRosterInfo(i)] = true end

	for itemID, char in string.gmatch(text, "(%d+),(%a+)") do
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
			table.insert(SMOKEYLOOT.RAID, { char = char, itemID = itemID, bonus = bonus, pluses = 0, enabled = Roster[char] ~= nil })
		end
	end

	-- add raid members without SR
	for name in pairs(Roster) do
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
        StaticPopup_Show("SMOKEYLOOT_IMPORT_CONFIRM", prevInstance or UNKNOWN, newInstance or UNKNOWN)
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

		if IsOfficer() and table.getn(SMOKEYLOOT.RAID) == 0 then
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
        table.wipe(changes)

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

	SmokeyLootDelayFrame.QueueFunction(3, function()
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
	if not IsOfficer() or SmokeyLoot.Pushing or SmokeyLoot.PullingFrom or SmokeyLoot.DBSyncInProgress or SMOKEYLOOT.DATABASE.date < SmokeyLoot.GetRemoteVersion() then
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

function SmokeyLoot.PushRaid()
	if not IsMasterLooter() then return end

    SmokeyLootDialogFrame:Hide()

	arraywipe(Messages)
	table.sort(SMOKEYLOOT.RAID, compare)
	for i, v in ipairs(SMOKEYLOOT.RAID) do
		if type(v) == "table" then
			table.insert(Messages, string.format("%d;%d;%s;%d;%d;%d;%s", i, v.itemID, v.char, v.bonus, v.pluses, v.enabled and "1" or "0", v.gotHR and table.concat(v.gotHR, ",") or ""))
		end
	end

    local msg = string.format("R_start;%d;%s;%d", SMOKEYLOOT.RAID.flags or 0, SMOKEYLOOT.RAID.instance or "", SMOKEYLOOT.RAID.bossesLeft or 0)
    SendAddonMessage(SmokeyLoot.AddonName, msg, "RAID")

	local i = 1
	local raidPushFrame = SmokeyLootRaidPushFrame or CreateFrame("Frame", "SmokeyLootRaidPushFrame")
	raidPushFrame:SetScript("OnUpdate", function()
		if Messages[i] then
			SendAddonMessage(SmokeyLoot.AddonName, Messages[i], "RAID")
		end
		i = i + 1
		if i > table.getn(Messages) then
			raidPushFrame:SetScript("OnUpdate", nil)
			SendAddonMessage(SmokeyLoot.AddonName, "R_end", "RAID")
		end
	end)
end

function SmokeyLoot.CheckDBSanity()
	if not IsOfficer() then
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

StaticPopupDialogs["SMOKEYLOOT_GUILD_INFO_TEXT"] = {
	text = "Set last line of guild info to this:",
    hasEditBox = true,
	button1 = OKAY,
    OnShow = function(dialog, data)
        local editBox = dialog:GetEditBox()
        editBox:SetText(data)
        editBox:SetFocus()
        editBox:HighlightText()
    end,
	timeout = 0,
	whileDead = 1,
}

function SmokeyLoot.SetRemoteVersion()
	if not IsOfficer() then return 	end

	GuildRoster()
    local number = time()
	SMOKEYLOOT.DATABASE.date = number
	local stamp = UnitName("player")..number
	-- local guildInfo = GetGuildInfoText()
	-- guildInfo = string.gsub(GetGuildInfoText(), "\n%a*%d+$", "")
	-- guildInfo = guildInfo.."\n"..stamp
	-- SetGuildInfoText(guildInfo)
    -- printf("New date has been set: %s", date("%d/%m/%y %H:%M:%S", number))
    StaticPopup_Show("SMOKEYLOOT_GUILD_INFO_TEXT", nil, nil, stamp)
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
    local isOfficer = IsOfficer()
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
	local isOfficer = IsOfficer()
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
	if SmokeyLoot.CurrentTab == "DATABASE" and IsOfficer() then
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
		if ChatFrame1EditBox:IsVisible() then
			ChatFrame1EditBox:Insert(GetLootSlotLink(self.lootSlot))
		end
	end
end

function SmokeyLoot.AddButton_OnClick()
	SmokeyLoot.ToggleEditEntryFrame(table.getn(SMOKEYLOOT[SmokeyLoot.CurrentTab]) + 1, true)
end

function SmokeyLoot.EnableRaidControls()
    local dialog = StaticPopup_FindVisible("SMOKEYLOOT_IMPORT_CONFIRM") or SmokeyLootDialogFrame:IsVisible() or SmokeyLootEditEntryFrame:IsVisible()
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
        if IsOfficer() then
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

		while LootLinks[i] and length + string.len(LootLinks[i]) <= ChatFrame1EditBox:GetMaxBytes() do
			msg = msg..LootLinks[i]
			length = string.len(msg)
			i = i + 1
		end

		i = i - 1
		SendChatMessage(msg, channel)
	end
end



SlashCmdList.SMOKEYLOOT = function(cmd)
	cmd = string.lower(cmd)
	if cmd == "versions" then
		if GetNumRaidMembers() == 0 then
			printf("You need to be in a raid group to query addon version.")
			return
		end

		listwipe(SmokeyLoot.AddonVersions)

		for i = 1, GetNumRaidMembers() do
			SmokeyLoot.AddonVersions[GetRaidRosterInfo(i)] = -1
		end

		printf("Starting addon version check.")

		SendAddonMessage(SmokeyLoot.AddonName, "REPORT_ADDON_VERSION", "RAID")

		SmokeyLootDelayFrame.QueueFunction(3, function()
			local outdated = ""
			local noAddon = ""
			local same = ""
			local higher = ""
			local myVersion = GetAddOnMetadata(SmokeyLoot.AddonName, "Version")
            local _, _, major, patch = string.find(myVersion, "(%d+)%.(%d+)")
            myVersion = major * 100 + patch

			for name, v in pairs(SmokeyLoot.AddonVersions) do
				if name ~= UnitName("player") then
					if v > myVersion then
						higher = higher..name.."("..v.."), "
					elseif v == myVersion then
						same = same..name..", "
					elseif v < myVersion and v ~= -1 then
						outdated = outdated..name.."("..v.."), "
					elseif v == -1 then
						noAddon = noAddon..name..", "
					end
				end
			end
			if noAddon ~= "" then printf("Did not report: %s", string.gsub(noAddon, ", $", "", 1)) end
			if outdated ~= "" then printf("Outdated: %s", string.gsub(outdated, ", $", "", 1)) end
			if same ~= "" then printf("Same version: %s", string.gsub(same, ", $", "", 1)) end
			if higher ~= "" then printf("Higher version: %s", string.gsub(higher, ", $", "", 1)) end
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
	if not (SmokeyLoot.Item.id and SmokeyLootConfig.sounds) then return end
	local soundFile
	if SmokeyLoot.MyHRItemIDs[SmokeyLoot.Item.id] or SmokeyLoot.CanRollSR(SmokeyLoot.Item.id) then
		soundFile = SmokeyLoot.Sounds.dropped[math.random(table.getn(SmokeyLoot.Sounds.dropped))]
	end
	if soundFile then
		debugprint("playing on show ["..soundFile.."] for ["..UnitName("player").."]")
		PlaySoundFile("Interface\\AddOns\\SmokeyLoot\\Sounds\\"..soundFile..".mp3")
	end
end

function SmokeyLoot.PlayRollResultSound()
	if not SmokeyLootConfig.sounds then return end
	local choise = SmokeyLoot.Item.choise
	local winner = SmokeyLoot.Item.winner
	local tmogWinner = SmokeyLoot.Item.tmogWinner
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
        SmokeyLoot.Item.tmogIgnored = checked
        SendAddonMessage("SmokeyLoot", "tmogIgnored"..(checked and "1" or "0"), "RAID")
    end
    SmokeyLoot.GetWinner()
    SmokeyLoot.UpdateMLFrame()
end
