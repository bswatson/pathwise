-- Pathwise: data from other well-maintained addons, so Pathwise does not keep its own copies.
--   Attune (Attune_Data)              dungeon quest lists and level ranges, keys and raid attunement chains,
--                                     including the dungeons new in WoW Forever
--   Shortest Path Forever (its API)   real travel times (paths, flight paths, boats, zeppelins, portals)
--                                     and turn-by-turn guidance when you click a stop
--   Syndicator (its API)              quest items already sitting in your bank or mailbox
--   Pawn (its public functions)       whether a quest reward is an upgrade for the build you chose in Pawn
--   GearQuest Forever (its data)      whether a quest reward is one of its leveling gear picks for your spec
--   Auctionator                       Auction House prices (read in Data/Market.lua)
-- Each one is read only here, and only through its public data or API, so a change in one of them
-- means fixing this file. Each degrades gracefully: when an addon is missing or has changed, Pathwise
-- falls back to its own data (Data/Attunements.lua, its own travel model) instead of breaking.
local _, ns = ...

local Providers = {}
ns.Providers = Providers

---------------------------------------------------------------------------------------------------
-- Attune
---------------------------------------------------------------------------------------------------

local QUEST_STEPS = {["Pick Up"] = true, ["Turn In"] = true, ["Quest"] = true}

local function attuneGroups()
    local L = AttuneLang
    if type(L) ~= "table" then return nil end
    local ok, raids, keys, dungeons = pcall(function() return L["RAIDS"], L["KEYS"], L["DUNGEONS"] end)
    if not ok then return nil end
    return {[raids] = "raid", [keys] = "key", [dungeons] = "dungeon"}
end

local attuneCache

---Attune's dungeons, keys and raids for your faction, each with its quests in order.
---@return table[]? {name, kind = "raid"|"key"|"dungeon", minLevel?, maxLevel?, requiredLevel?, quests = {questId...}}
function Providers.Attunes()
    if attuneCache then return attuneCache end
    local data = Attune_Data
    local groups = attuneGroups()
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    -- Not ready yet (Attune still loading, or your faction not known so early): try again next time
    -- rather than settling on Pathwise's own, rougher dungeon list for the whole session.
    if type(data) ~= "table" or type(data.attunes) ~= "table" or type(data.steps) ~= "table" or not groups
        or not faction then
        return nil
    end
    local byId = {}
    local out = {}
    for _, a in ipairs(data.attunes) do
        local kind = groups[a.GROUP]
        if kind and (a.FACTION == "Both" or a.FACTION == faction) then
            local entry = {name = a.NAME, kind = kind, icon = a.ICON, quests = {}, steps = {}}
            local lo, hi = tostring(a.LEVELS or ""):match("(%d+)%s*%-%s*(%d+)")
            entry.minLevel, entry.maxLevel = tonumber(lo), tonumber(hi)
            byId[a.ID] = entry
            out[#out + 1] = entry
        end
    end
    for _, s in ipairs(data.steps) do
        local entry = byId[s.ID_ATTUNE]
        if entry then entry.steps[#entry.steps + 1] = s end
    end
    for _, entry in ipairs(out) do
        table.sort(entry.steps, function(a, b)
            local sa, sb = tonumber(a.STAGE) or 0, tonumber(b.STAGE) or 0
            if sa ~= sb then return sa < sb end
            return (tonumber(a.ID) or 0) < (tonumber(b.ID) or 0)
        end)
        local seen = {}
        for _, s in ipairs(entry.steps) do
            local id = tonumber(s.ID_WOWHEAD)
            if QUEST_STEPS[s.TYPE] and id and id > 0 and not seen[id] then
                seen[id] = true
                entry.quests[#entry.quests + 1] = id
            elseif s.TYPE == "Level" and id then
                entry.requiredLevel = math.max(entry.requiredLevel or 0, id)
            end
        end
        entry.steps = nil
    end
    attuneCache = out
    return out
end

---------------------------------------------------------------------------------------------------
-- Shortest Path Forever
---------------------------------------------------------------------------------------------------

local OWNER = "Pathwise"

local function spf()
    local api = ShortestPathForever and ShortestPathForever.API
    if type(api) ~= "table" then return nil end
    -- Version 1 and 2 are the ones this file was written against; refuse later ones (the API asks this).
    if api.version and api.version ~= 1 and api.version ~= 2 then return nil end
    return api
end

function Providers.HasTravel()
    local api = spf()
    return api ~= nil and type(api.Estimate) == "function"
end

---Travel time in seconds from where you stand to a map point (fractions 0-1), using every way of
---travelling you know. nil when Shortest Path Forever is missing or has no answer yet.
function Providers.TravelSeconds(toMap, toX, toY, fromMap, fromX, fromY)
    local api = spf()
    if not api or type(api.Estimate) ~= "function" then return nil end
    local ok, seconds
    if fromMap then
        ok, seconds = pcall(api.Estimate, fromMap, fromX, fromY, toMap, toX, toY)
    else
        ok, seconds = pcall(api.Estimate, "player", nil, nil, toMap, toX, toY)
    end
    if ok and type(seconds) == "number" then return seconds end
    return nil
end

---Hands the plan's stops to Shortest Path Forever, which guides you through them in order.
---@param stops table[] {map, x, y, title, questIDs?}
---@return boolean started
function Providers.Guide(stops)
    local api = spf()
    if not api or type(api.NavigateRoute) ~= "function" or #stops == 0 then return false end
    local ok, started = pcall(api.NavigateRoute, OWNER, stops)
    return ok and started == true
end

---------------------------------------------------------------------------------------------------
-- Syndicator
---------------------------------------------------------------------------------------------------

---How many of an item you (this character) have in the bank and the mailbox, per Syndicator.
function Providers.StoredCount(itemId)
    local api = Syndicator and Syndicator.API
    if not api or type(api.GetInventoryInfoByItemID) ~= "function" then return 0 end
    local ok, info = pcall(api.GetInventoryInfoByItemID, itemId, true, true)
    if not ok or type(info) ~= "table" or type(info.characters) ~= "table" then return 0 end
    local me = UnitName and UnitName("player")
    for _, c in ipairs(info.characters) do
        if c.character == me then return (c.bank or 0) + (c.mail or 0) end
    end
    return 0
end

---------------------------------------------------------------------------------------------------
-- Gear: Pawn and GearQuest Forever
---------------------------------------------------------------------------------------------------

local upgradeCache = {}
local loading = {}   -- items asked of the game, not answered yet

---Forget gear answers (your equipped gear or Pawn build changed).
function Providers.ClearGear()
    upgradeCache = {}
end

function Providers.IsLoading(itemId)
    return loading[itemId] == true
end

---Call on GET_ITEM_INFO_RECEIVED. True when it was an item Pawn was waiting for.
function Providers.ItemLoaded(itemId)
    if loading[itemId] then
        loading[itemId] = nil
        return true
    end
    return false
end

---How much better the item is than what you wear, for your Pawn build: {percent, scale} or nil.
---nil also while the game is still loading the item; it is asked for, so a later re-plan has it.
function Providers.Upgrade(itemId)
    local cached = upgradeCache[itemId]
    if cached ~= nil then return cached or nil end
    if not PawnGetItemData or not PawnIsItemAnUpgrade or not PawnIsInitialized then return nil end
    local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local _, link = getInfo(itemId)
    if not link then
        loading[itemId] = true
        if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(itemId) end
        return nil
    end
    local result = false
    local ok, item = pcall(PawnGetItemData, link)
    if ok and item then
        local okU, upgrades = pcall(PawnIsItemAnUpgrade, item, true)
        if okU and type(upgrades) == "table" and upgrades[1] and upgrades[1].PercentUpgrade then
            result = {percent = upgrades[1].PercentUpgrade, scale = upgrades[1].LocalizedScaleName or upgrades[1].ScaleName}
        end
    end
    upgradeCache[itemId] = result
    return result or nil
end

---Is the item one of GearQuest Forever's leveling picks for your class and spec around your level?
---@return table? {slot, rank}
function Providers.GearPick(itemId, level)
    local GQ = GearQuest
    if type(GQ) ~= "table" or type(GQ.Data) ~= "table" or type(GQ.Data.GetEntriesByItemId) ~= "function" then return nil end
    local ok, pick = pcall(function()
        local _, classFile = UnitClass("player")
        local spec = GQ.Spec and GQ.Spec.GetDisplaySpec and GQ.Spec:GetDisplaySpec(classFile)
        local faction = UnitFactionGroup("player")
        for _, e in ipairs(GQ.Data:GetEntriesByItemId(itemId)) do
            if (not e.classes or e.classes[classFile]) and (not e.specs or not spec or e.specs[spec])
                and (not e.factions or e.factions[faction])
                and (e.minLevel or 0) <= level + 3 and (e.maxLevel or 60) >= level then
                return {slot = e.slot, rank = e.curatedRank}
            end
        end
    end)
    return ok and pick or nil
end

---Which of the providers are loaded, for /pw sources.
function Providers.Status()
    return {
        {"Attune", Providers.Attunes() ~= nil, "dungeon quests, keys and raid attunements"},
        {"Shortest Path Forever", Providers.HasTravel(), "travel times and guidance"},
        {"Syndicator", (Syndicator and Syndicator.API) ~= nil, "quest items in your bank and mailbox"},
        {"Auctionator", (Auctionator and Auctionator.API) ~= nil, "Auction House prices"},
        {"Pawn", PawnIsItemAnUpgrade ~= nil, "quest rewards that upgrade your build"},
        {"GearQuest Forever", type(GearQuest) == "table", "quest rewards that are leveling gear picks"},
    }
end
