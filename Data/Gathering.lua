-- Quest Log Router: herb and ore nodes need Herbalism or Mining at a certain skill. Quest items gathered from
-- such nodes are only doable when you have that profession, high enough. The skill each node needs
-- is the game's own (it is fixed, and the same in Classic and Forever); your skills come from the
-- skill list the game keeps for you.
local _, ns = ...

local Gathering = {}
ns.Gathering = Gathering

local MINING, HERBALISM, SKINNING, FISHING = "Mining", "Herbalism", "Skinning", "Fishing"
Gathering.PROFESSIONS = {MINING, HERBALISM, SKINNING, FISHING}

-- Node name -> {profession, skill needed}
local NODES = {
    -- Mining
    ["Copper Vein"] = {MINING, 1}, ["Tin Vein"] = {MINING, 65}, ["Incendicite Mineral Vein"] = {MINING, 65},
    ["Silver Vein"] = {MINING, 75}, ["Lesser Bloodstone Deposit"] = {MINING, 75},
    ["Iron Deposit"] = {MINING, 125}, ["Indurium Mineral Vein"] = {MINING, 150}, ["Gold Vein"] = {MINING, 155},
    ["Mithril Deposit"] = {MINING, 175}, ["Truesilver Deposit"] = {MINING, 230}, ["Dark Iron Deposit"] = {MINING, 230},
    ["Small Thorium Vein"] = {MINING, 245}, ["Rich Thorium Vein"] = {MINING, 275},
    -- Herbalism
    ["Peacebloom"] = {HERBALISM, 1}, ["Silverleaf"] = {HERBALISM, 1}, ["Earthroot"] = {HERBALISM, 15},
    ["Mageroyal"] = {HERBALISM, 50}, ["Briarthorn"] = {HERBALISM, 70}, ["Stranglekelp"] = {HERBALISM, 85},
    ["Bruiseweed"] = {HERBALISM, 100}, ["Wild Steelbloom"] = {HERBALISM, 115}, ["Grave Moss"] = {HERBALISM, 120},
    ["Kingsblood"] = {HERBALISM, 125}, ["Liferoot"] = {HERBALISM, 150}, ["Fadeleaf"] = {HERBALISM, 160},
    ["Goldthorn"] = {HERBALISM, 170}, ["Khadgar's Whisker"] = {HERBALISM, 185}, ["Wintersbite"] = {HERBALISM, 195},
    ["Firebloom"] = {HERBALISM, 205}, ["Purple Lotus"] = {HERBALISM, 210}, ["Arthas' Tears"] = {HERBALISM, 220},
    ["Sungrass"] = {HERBALISM, 230}, ["Blindweed"] = {HERBALISM, 235}, ["Ghost Mushroom"] = {HERBALISM, 245},
    ["Gromsblood"] = {HERBALISM, 250}, ["Golden Sansam"] = {HERBALISM, 260}, ["Dreamfoil"] = {HERBALISM, 270},
    ["Mountain Silversage"] = {HERBALISM, 280}, ["Plaguebloom"] = {HERBALISM, 285}, ["Icecap"] = {HERBALISM, 290},
    ["Black Lotus"] = {HERBALISM, 300},
}

---What gathering skill an object needs, from its name: profession, skill. nil for anything else.
function Gathering.NodeNeed(objectName)
    if not objectName then return nil end
    local n = NODES[objectName] or NODES[(objectName:gsub("^Ooze Covered ", ""))]
    if n then return n[1], n[2] end
    -- Fishing pools and floating wreckage: you fish them, so you need Fishing (any skill gets a
    -- catch eventually; the zone decides how often).
    if objectName:find("School$") or objectName:find(" School of ") or objectName:find("^School of ")
        or objectName:find("Floating Wreckage") or objectName:find("Pool$") or objectName:find("Oily Blackmouth") then
        return FISHING, 1
    end
end

-- Skill line ids, so the check works in every language.
local SKILL_LINE = {[MINING] = 186, [HERBALISM] = 182, [SKINNING] = 393, [FISHING] = 356}

---"Mining not learned, Herbalism 8, Skinning not learned, Fishing 1".
function Gathering.Summary()
    local parts = {}
    for _, p in ipairs(Gathering.PROFESSIONS) do
        local skill = Gathering.PlayerSkill(p)
        parts[#parts + 1] = p .. " " .. (skill and tostring(skill) or "not learned")
    end
    return table.concat(parts, ", ")
end

---Your skill in a profession, or nil if you don't have it.
---WoW Forever keeps professions in the modern profession book (GetProfessions); the classic skill list
---is the fallback.
function Gathering.PlayerSkill(profession)
    if GetProfessions and GetProfessionInfo then
        local slots = {pcall(GetProfessions)}
        if slots[1] then
            -- Primary, primary, archaeology, fishing, cooking, first aid: any of them may be nil.
            for i = 2, 7 do
                local index = slots[i]
                if index then
                    local got, name, _, rank, _, _, _, skillLine = pcall(GetProfessionInfo, index)
                    if got and (skillLine == SKILL_LINE[profession] or name == profession) then return rank or 0 end
                end
            end
        end
    end
    if GetNumSkillLines and GetSkillLineInfo then
        for i = 1, GetNumSkillLines() do
            local name, isHeader, _, rank = GetSkillLineInfo(i)
            if not isHeader and name == profession then return rank or 0 end
        end
    end
    return nil
end
