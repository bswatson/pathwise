-- Quest Log Router: items you can get without a quest location: bought at the Auction House, or crafted.
--   * Auction House: Auctionator's price database, when Auctionator is installed. An item it has seen
--     listed in the last couple of weeks counts as buyable.
--   * Crafting: like flight paths, the game only lists your recipes while a profession window is
--     open, so every time you open one the recipes you know (and your skill) are saved per character.
local _, ns = ...

local Market = {}
ns.Market = Market

local CALLER = "QuestLogRouter"
local MAX_AGE_DAYS = 14

---Last Auction House price (copper) Auctionator saw for the item, or nil if it has not seen it lately.
function Market.AuctionPrice(itemId)
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    if not api or not api.GetAuctionPriceByItemID then return nil end
    local ok, price = pcall(api.GetAuctionPriceByItemID, CALLER, itemId)
    if not ok or not price then return nil end
    if api.GetAuctionAgeByItemID then
        local okAge, age = pcall(api.GetAuctionAgeByItemID, CALLER, itemId)
        if okAge and age and age > MAX_AGE_DAYS then return nil end
    end
    return price
end

local function recipes()
    QuestLogRouterDB.recipes = QuestLogRouterDB.recipes or {}
    return QuestLogRouterDB.recipes
end

---The item a modern-UI recipe makes, or nil.
local function recipeOutput(recipeId)
    local api = C_TradeSkillUI
    if api.GetRecipeSchematic then
        local ok, schematic = pcall(api.GetRecipeSchematic, recipeId, false)
        if ok and type(schematic) == "table" and schematic.outputItemID then return schematic.outputItemID end
    end
    if api.GetRecipeItemLink then
        local ok, link = pcall(api.GetRecipeItemLink, recipeId)
        if ok and type(link) == "string" then return tonumber(link:match("item:(%d+)")) end
    end
end

---WoW Forever's profession window is the modern one (C_TradeSkillUI): every recipe id it lists, and
---whether you have learned it.
local function recordModern()
    local api = C_TradeSkillUI
    if not api or not api.GetAllRecipeIDs or not api.GetRecipeInfo then return nil end
    local okInfo, info = pcall(api.GetBaseProfessionInfo or function() end)
    local profession = okInfo and type(info) == "table" and (info.professionName or info.parentProfessionName) or nil
    local ok, ids = pcall(api.GetAllRecipeIDs)
    if not ok or type(ids) ~= "table" or #ids == 0 then return nil end
    profession = profession or "a profession"
    local book = recipes()
    local before = {}
    for itemId, p in pairs(book) do
        if p == profession then book[itemId] = nil; before[itemId] = true end
    end
    local count, fresh = 0, 0
    for _, id in ipairs(ids) do
        local got, r = pcall(api.GetRecipeInfo, id)
        if got and type(r) == "table" and r.learned then
            local itemId = recipeOutput(id)
            if itemId then
                book[itemId] = profession
                count = count + 1
                if not before[itemId] then fresh = fresh + 1 end
            end
        end
    end
    return count, profession, fresh
end

---Reads the open profession window. Call on TRADE_SKILL_SHOW / TRADE_SKILL_LIST_UPDATE.
---@return integer count recipes recorded for this profession, string? profession, integer? new ones
function Market.RecordOpenProfession()
    local modern, mp, mfresh = recordModern()
    if modern then return modern, mp, mfresh end
    if not GetNumTradeSkills or not GetTradeSkillLine then return 0 end
    local profession = GetTradeSkillLine()
    if not profession or profession == "UNKNOWN" then return 0 end
    local book = recipes()
    -- Forget this profession's old list first, so unlearned recipes do not linger.
    local before = {}
    for itemId, p in pairs(book) do
        if p == profession then book[itemId] = nil; before[itemId] = true end
    end
    local count, fresh = 0, 0
    for i = 1, GetNumTradeSkills() do
        local _, kind = GetTradeSkillInfo(i)
        if kind and kind ~= "header" then
            local link = GetTradeSkillItemLink and GetTradeSkillItemLink(i)
            local itemId = link and tonumber(link:match("item:(%d+)"))
            if itemId then
                book[itemId] = profession
                count = count + 1
                if not before[itemId] then fresh = fresh + 1 end
            end
        end
    end
    return count, profession, fresh
end

---The profession you can craft the item with, or nil.
function Market.CraftedBy(itemId)
    return recipes()[itemId]
end

function Market.RecipeCount()
    local n, professions = 0, {}
    for _, p in pairs(recipes()) do
        n = n + 1
        professions[p] = true
    end
    local names = {}
    for p in pairs(professions) do names[#names + 1] = p end
    table.sort(names)
    return n, names
end
