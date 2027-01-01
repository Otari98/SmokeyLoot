local GetItemInfo = function(item)
    local itemName, itemLink, itemQuality, itemLevel, itemMinLevel, itemType, itemSubType, itemStackCount, itemEquipLoc, itemTexture = C_Item.GetItemInfo(item)
    return itemName, itemLink, itemQuality, itemMinLevel, itemType, itemSubType, itemStackCount, itemEquipLoc, itemTexture
end
local GetLootMethod = function()
    local method, partyID, raidID = C_PartyInfo.GetLootMethod()
    method = method == 1 and "roundrobin" or method == 2 and "master" or method == 3 and "group" or method == 4 and "needbeforegreed" or "freeforall"
    return method, partyID, raidID
end
local GetItemQualityColor = function(q) local r,g,b,c = C_Item.GetItemQualityColor(q) return r,g,b,"|c"..c end

local L = SmokeyLoot.L

function SmokeyLoot.printf(f, ...)
    print("|cffabd473[SmokeyLoot]|r "..string.format(tostring(f), ...))
end

function SmokeyLoot.debugprint(...)
    if not SmokeyLootConfig.debugMessages then return end
    print("["..string.format("%.3f", GetTime()).."] ", ...)
end

function SmokeyLoot.debugprintf(fmt, ...)
    if not SmokeyLootConfig.debugMessages then return end
    print("["..string.format("%.3f", GetTime()).."] "..string.format(tostring(fmt), ...))
end

function SmokeyLoot.strsplit(str, delimiter)
    if not str then return {} end
    local result = {}
    local from = 1
    local delim_from, delim_to = string.find(str, delimiter, from, true)
    while delim_from do
        table.insert(result, string.sub(str, from, delim_from - 1))
        from = delim_to + 1
        delim_from, delim_to = string.find(str, delimiter, from, true)
    end
    table.insert(result, string.sub(str, from))
    return result
end

function SmokeyLoot.strtrim(s)
    return (string.gsub(s or "", "^%s*(.-)%s*$", "%1"))
end

function SmokeyLoot.arraywipe(arr)
    if type(arr) ~= "table" then return end
    for i = table.getn(arr), 1, -1 do table.remove(arr, i) end
end

function SmokeyLoot.listwipe(list)
    for k in pairs(list) do
        if type(list[k]) == "table" then
            for k2 in pairs(list[k]) do list[k][k2] = nil end
        else
            list[k] = nil
        end
    end
end

function SmokeyLoot.tsize(t)
    if type(t) ~= "table" then return 0 end
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n
end

function SmokeyLoot.copytable(orig)
    if type(orig) ~= "table" then return orig end
    local copy = {}
    for k, v in pairs(orig) do copy[k] = SmokeyLoot.copytable(v) end
    return copy
end

function SmokeyLoot.find(array, value)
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

function SmokeyLoot.CacheItem(id)
    if not tonumber(id) or tonumber(id) == 0 then return nil end
    if not GetItemInfo(id) then
        SmokeyLootScanTooltip:SetOwner(WorldFrame, "ANCHOR_NONE")
        SmokeyLootScanTooltip:SetHyperlink("item:"..id)
        return false
    end
    return true
end

function SmokeyLoot.IsRed(r, g, b)
    if not (r and g and b) then return false end
    return r > 0.9 and g < 0.2 and b < 0.2
end

function SmokeyLoot.IsMasterLooter()
    local method, partyIndex = GetLootMethod()
    return method == "master" and partyIndex == 0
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

    return false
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

function SmokeyLoot.GetBonus(itemID, char)
    for k, v in ipairs(SMOKEYLOOT.DATABASE) do
        if v.itemID == tonumber(itemID) and v.char == char then return v.bonus or 0 end
    end
    return nil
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

function SmokeyLoot.CanRollHR(itemID, unit)
    itemID = tonumber(itemID or nil)
    if not itemID then return false end
    if not unit then unit = "player" end
    local playerName = UnitName(unit)
    local bonus = SmokeyLoot.GetBonus(itemID, playerName)
    if bonus and bonus > 100 then
        for k, v in ipairs(SMOKEYLOOT.RAID) do
            if v.char == playerName then
                return not v.gotHR or SmokeyLoot.find(v.gotHR, itemID) == nil
            end
        end
    end
    return false
end

function SmokeyLoot.CanRollSR(itemID, unit)
    itemID = tonumber(itemID or nil)
    if not itemID then return false end
    if not unit then unit = "player" end
    local playerName = UnitName(unit)
    for k, v in ipairs(SMOKEYLOOT.RAID) do
        if v.char == playerName and v.itemID == itemID and v.bonus > -1 then
            return true
        end
    end
    return false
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
    SmokeyLootScanTooltip:SetOwner(WorldFrame, "ANCHOR_NONE")
    SmokeyLootScanTooltip:ClearLines()
    SmokeyLootScanTooltip:SetHyperlink("item:"..itemID)
    local numLines = SmokeyLootScanTooltip:NumLines()
    numLines = (numLines < 15) and numLines or 15

    for i = 1, numLines do
        local textLeft = _G["SmokeyLootScanTooltipTextLeft"..i]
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

    for i = 2, 15 do
        local left = _G["SmokeyLootScanTooltipTextLeft"..i]
        local right = _G["SmokeyLootScanTooltipTextRight"..i]
        if left and right then
            left:SetTextColor(0, 0, 0)
            right:SetTextColor(0, 0, 0)
        end
    end

    SmokeyLootScanTooltip:SetOwner(WorldFrame, "ANCHOR_NONE")
    SmokeyLootScanTooltip:ClearLines()
    SmokeyLootScanTooltip:SetHyperlink("item:"..itemID)
    local numLines = SmokeyLootScanTooltip:NumLines()
    numLines = (numLines < 15) and numLines or 15
    for i = 2, numLines do
        local textLeft = _G["SmokeyLootScanTooltipTextLeft"..i]
        local textRight = _G["SmokeyLootScanTooltipTextRight"..i]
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
        if unit == "player" and (SmokeyLoot.IsRed(rL, gL, bL) or SmokeyLoot.IsRed(rR, gR, bR)) and not minLevel then return false end
    end

    return true
end
