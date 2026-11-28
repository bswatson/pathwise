-- Pathwise: items you can get without a quest location: bought at the Auction House, or crafted.
--   * Auction House: Auctionator's price database, when Auctionator is installed. An item it has seen
--     listed in the last couple of weeks counts as buyable.
--   * Crafting: like flight paths, the game only lists your recipes while a profession window is
--     open, so every time you open one the recipes you know (and your skill) are saved per character.
local _, ns = ...

local Market = {}
ns.Market = Market

local CALLER = "Pathwise"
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
    PathwiseDB.recipes = PathwiseDB.recipes or {}
    return PathwiseDB.recipes
end

---Reads the open profession window. Call on TRADE_SKILL_SHOW / TRADE_SKILL_UPDATE.
---@return integer count recipes recorded for this profession
function Market.RecordOpenProfession()
    if not GetNumTradeSkills or not GetTradeSkillLine then return 0 end
    local profession = GetTradeSkillLine()
    if not profession or profession == "UNKNOWN" then return 0 end
    local book = recipes()
    -- Forget this profession's old list first, so unlearned recipes do not linger.
    for itemId, p in pairs(book) do
        if p == profession then book[itemId] = nil end
    end
    local count = 0
    for i = 1, GetNumTradeSkills() do
        local _, kind = GetTradeSkillInfo(i)
        if kind and kind ~= "header" then
            local link = GetTradeSkillItemLink and GetTradeSkillItemLink(i)
            local itemId = link and tonumber(link:match("item:(%d+)"))
            if itemId then
                book[itemId] = profession
                count = count + 1
            end
        end
    end
    return count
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
