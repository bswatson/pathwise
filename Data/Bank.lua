-- Quest Log Router: what's in your bank, so a quest item you already have there counts.
-- Items in your bags already count toward a quest (the quest log's own progress); items in the bank
-- don't, and the game only shows the bank while it is open. So Quest Log Router saves its contents (per
-- character) every time you open the bank, and keeps them up to date while it's open.
local _, ns = ...

local Bank = {}
ns.Bank = Bank

local BANK_CONTAINER = -1

local function store()
    QuestLogRouterDB.bank = QuestLogRouterDB.bank or {}
    return QuestLogRouterDB.bank
end

local function slotCount(bag)
    if C_Container and C_Container.GetContainerNumSlots then return C_Container.GetContainerNumSlots(bag) or 0 end
    return GetContainerNumSlots and GetContainerNumSlots(bag) or 0
end

local function itemAt(bag, slot)
    if C_Container and C_Container.GetContainerItemInfo then
        local info = C_Container.GetContainerItemInfo(bag, slot)
        if type(info) == "table" then return info.itemID, info.stackCount end
        return nil
    end
    if GetContainerItemInfo then
        local _, count, _, _, _, _, link = GetContainerItemInfo(bag, slot)
        return link and tonumber(link:match("item:(%d+)")), count
    end
end

---Reads the open bank: the main slots and every bank bag. Call on BANKFRAME_OPENED and
---PLAYERBANKSLOTS_CHANGED / BAG_UPDATE while it's open.
---@return integer kinds how many different items were recorded
function Bank.Record()
    -- The main bank slots read as empty until the bank has really opened: then there's nothing to save.
    if slotCount(BANK_CONTAINER) == 0 then return 0 end
    local counts = {}
    local bags = {BANK_CONTAINER}
    local first = (NUM_BAG_SLOTS or 4) + 1
    for bag = first, first + (NUM_BANKBAGSLOTS or 7) - 1 do bags[#bags + 1] = bag end
    for _, bag in ipairs(bags) do
        for slot = 1, slotCount(bag) do
            local itemId, count = itemAt(bag, slot)
            if itemId then counts[itemId] = (counts[itemId] or 0) + (count or 1) end
        end
    end
    local kinds = 0
    for _ in pairs(counts) do kinds = kinds + 1 end
    QuestLogRouterDB.bank = counts
    return kinds
end

---How many of an item were in your bank when you last saw it.
function Bank.Count(itemId)
    return store()[itemId] or 0
end
