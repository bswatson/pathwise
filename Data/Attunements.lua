-- Quest Log Router: dungeon keys and raid attunements, by the quest that finally grants access.
-- Quest Log Router walks each goal's prerequisites in the quest database, so the whole chain, however early
-- it starts, is found from this one id. List alternatives (one per faction, or one per reputation
-- level) in `goals`; the first one meant for your character is used, and finishing any of them counts.
--
-- Every id below was checked to exist in QuestieDB's Forever data (QuestieDB 1.1.6). To add a raid
-- when it opens, add its final attunement quest here.
local _, ns = ...

ns.Attunements = {
    -- Dungeons
    {name = "Blackrock Depths", kind = "dungeon", unlocks = "Shadowforge Key", goals = {3802}},      -- Dark Iron Legacy
    {name = "Upper Blackrock Spire", kind = "dungeon", unlocks = "Seal of Ascension", goals = {4743}},
    {name = "Scholomance", kind = "dungeon", unlocks = "Skeleton Key", goals = {5505, 5511}},       -- The Key to Scholomance (A, H)
    -- Raids
    {name = "Molten Core", kind = "raid", unlocks = "attunement", goals = {7848}},                 -- Attunement to the Core
    {name = "Onyxia's Lair", kind = "raid", unlocks = "Drakefire Amulet", goals = {6602, 6502}},  -- Blood of the Black Dragon Champion (H), Drakefire Amulet (A)
    {name = "Blackwing Lair", kind = "raid", unlocks = "attunement", goals = {7761}},              -- Blackhand's Command
    {name = "Naxxramas", kind = "raid", unlocks = "attunement", goals = {9121, 9122, 9123}},       -- The Dread Citadel (by Argent Dawn reputation)
}
