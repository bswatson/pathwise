-- Run from the addon folder:  luajit tests/recommender_test.lua
-- Exercises Core/Recommender.lua against a fake ns.Source, so no game or Questie is needed.
local ns = {}
assert(loadfile("Core/Geo.lua"))("Pathwise", ns)
assert(loadfile("Core/Planner.lua"))("Pathwise", ns)
assert(loadfile("Core/Recommender.lua"))("Pathwise", ns)
local Rec, Geo = ns.Recommender, ns.Geo

local failures = 0
local function check(cond, msg)
    if cond then print("  ok   " .. msg) else failures = failures + 1; print("  FAIL " .. msg) end
end

---------------------------------------------------------------------------------------------------
-- Fake world
---------------------------------------------------------------------------------------------------

local ZONE_A, ZONE_B, ZONE_C, ZONE_FAR = 12, 40, 44, 1519   -- three zones on continent 0, one on continent 1

local function P(x, y, areaId, inst)
    return {x = x, y = y, areaId = areaId or ZONE_A, inst = inst or 0}
end

-- Builds a fake Source from a table of quests. Each quest:
-- {name, level, req, area, starter = {points}, finisher = {points}, objectives = {{text, points}},
--  followUps = {ids}, inLog, completed, trivial, repeatable, dungeon, noWorldStarter, unfriendly, notDoable}
local function fakeSource(world)
    local q = world.quests
    local S = {}
    S.PlayerPosition = function() return world.player end
    S.CurrentAreaId = function() return world.currentArea end
    S.QuestLog = function() return world.log or {} end
    S.QuestName = function(id) return q[id] and q[id].name or ("Quest " .. id) end
    S.QuestLevels = function(id) return q[id].level or 0, q[id].req or 0 end
    S.StarterPoints = function(id) return q[id].starter or {} end
    S.FinisherPoints = function(id) return q[id] and q[id].finisher or {} end
    S.StarterName = function(id) return "giver of " .. id end
    S.FinisherName = function(id) return "ender of " .. id end
    S.ObjectivesFromDB = function(id) return q[id].objectives or {} end
    S.FollowUps = function(id) return q[id] and q[id].followUps or {} end
    S.AllQuestIds = function()
        local ids = {}
        for id in pairs(q) do ids[#ids + 1] = id end
        table.sort(ids)
        return ids
    end
    S.StarterArea = function(id) return q[id].area end
    S.InLog = function(id) return q[id].inLog or false end
    S.IsCompleted = function(id) return q[id].completed or false end
    S.IsTrivial = function(level) return level < (world.trivialBelow or 0) end
    S.IsRepeatable = function(id) return q[id].repeatable or false end
    S.IsDungeonOrRaid = function(id) return q[id].dungeon or false end
    S.HasWorldStarter = function(id) return not q[id].noWorldStarter end
    S.IsStarterFriendly = function(id) return not q[id].unfriendly end
    S.IsDoable = function(id) return not q[id].notDoable end
    S.ZoneName = function(areaId) return "Zone " .. tostring(areaId) end
    S.Dungeons = function() return world.dungeons or {} end
    S.QuestSortArea = function(id) return q[id].sort or q[id].area end
    S.IsRaidOrPvP = function(id) return q[id].raid or false end
    S.IsDungeonQuest = function(id) return q[id].dungeon or false end
    S.ToWorld = function(areaId)
        if areaId == ZONE_FAR then return {x = 0, y = 0, inst = 1, areaId = areaId} end
        return {x = 0, y = 0, inst = 0, areaId = areaId}
    end
    return S
end

local function settings(over)
    local s = {
        followUpDepth = 1, followUpRange = 1500, stopRadius = 90, maxStops = 10, maxSuggestions = 6,
        maxDetour = 900, maxLevelAbove = 3, includeDungeons = false, maxZones = 3, moveOnBelow = 3,
    }
    for k, v in pairs(over or {}) do s[k] = v end
    return s
end

local function byId(tasks)
    local m = {}
    for _, t in ipairs(tasks) do m[t.id] = t end
    return m
end

local function logEntry(questId, name, complete, objectives)
    return {questId = questId, name = name, level = 10, complete = complete, objectives = objectives or {}}
end

local function runCoroutine(fn, ...)
    local args = {...}
    local co = coroutine.create(function() fn(unpack(args)) end)
    local yields = 0
    while true do
        local ok, err = coroutine.resume(co)
        assert(ok, err)
        if coroutine.status(co) == "dead" then return yields end
        yields = yields + 1
    end
end

UnitLevel = function() return 10 end

---------------------------------------------------------------------------------------------------
print("BuildTasks: quests in the log")
---------------------------------------------------------------------------------------------------
do
    local world = {
        player = P(0, 0),
        quests = {
            [1] = {name = "Wolves", finisher = {P(0, 10)}},
            [2] = {name = "Letter", finisher = {P(500, 0)}},
            [3] = {name = "Failed escort", finisher = {P(0, 0)}},
            [4] = {name = "Lost", finisher = {P(0, 0)}},
            [5] = {name = "No ender"},
        },
    }
    world.log = {
        logEntry(1, "Wolves", 0, {
            {index = 1, text = "Wolf pelt", done = false, progress = "2/8", points = {P(300, 300), P(310, 300), P(305, 310)}},
            {index = 2, text = "Wolf fang", done = true, points = {P(300, 300)}},
        }),
        logEntry(2, "Letter", 1, {}),
        logEntry(3, "Failed escort", -1, {}),
        logEntry(4, "Lost", 0, {{index = 1, text = "Find the thing", done = false, points = {}}}),
        logEntry(5, "No ender", 1, {}),
    }
    ns.Source = fakeSource(world)
    local tasks, info = Rec.BuildTasks(world.log, world.player, 10, settings({followUpDepth = 0}))
    local t = byId(tasks)
    check(t["1:obj1"] ~= nil and t["1:obj1"].progress == "2/8", "open objective becomes a task with its progress")
    check(t["1:obj2"] == nil, "finished objective is left out")
    check(t["1:turnin"] and t["1:turnin"].after[1] == "1:obj1" and not t["1:turnin"].ready, "turn-in waits for the open objective")
    check(t["2:turnin"] and t["2:turnin"].ready and #t["2:turnin"].after == 0, "complete quest is a ready turn-in")
    check(#info.failed == 1 and info.failed[1].questId == 3 and t["3:turnin"] == nil, "failed quest is reported, not planned")
    check(#info.unlocated == 1 and info.unlocated[1].quest.questId == 4, "objective without spawns is reported as unlocated")
    check(t["4:turnin"] ~= nil, "quest with an unlocated objective can still be handed in")
    check(#info.noFinisher == 1 and info.noFinisher[1].questId == 5, "quest without a finisher location is reported")
end

---------------------------------------------------------------------------------------------------
print("BuildTasks: follow-up quests")
---------------------------------------------------------------------------------------------------
do
    local world = {
        player = P(0, 0),
        quests = {
            [10] = {name = "Part 1", finisher = {P(100, 0)}, followUps = {11, 20}},
            [11] = {name = "Part 2", starter = {P(100, 0)}, finisher = {P(100, 0)},
                    objectives = {{text = "Kill boars", points = {P(400, 0), P(410, 0), P(405, 5)}}}, followUps = {12}},
            [12] = {name = "Part 3", starter = {P(100, 0)}, finisher = {P(120, 0)}, objectives = {}},
            [20] = {name = "Far away", starter = {P(100, 0)}, finisher = {P(100, 0)},
                    objectives = {{text = "Go far", points = {P(4000, 0), P(4005, 0), P(4010, 0)}}}},
            [30] = {name = "Already have it", starter = {P(100, 0)}, finisher = {P(100, 0)}},
        },
    }
    world.quests[10].followUps[#world.quests[10].followUps + 1] = 30
    world.log = {logEntry(10, "Part 1", 1), logEntry(30, "Already have it", 1)}
    ns.Source = fakeSource(world)

    local t = byId((Rec.BuildTasks(world.log, world.player, 10, settings({followUpDepth = 0}))))
    check(t["11:pickup"] == nil, "depth 0 plans no follow-ups")

    t = byId((Rec.BuildTasks(world.log, world.player, 10, settings({followUpDepth = 1}))))
    check(t["11:pickup"] and t["11:pickup"].after[1] == "10:turnin", "follow-up pickup comes after the turn-in")
    check(t["11:pickup"].projected and t["11:pickup"].from == "Part 1", "follow-up is marked as projected, from its parent")
    check(t["11:obj1"] and t["11:obj1"].after[1] == "11:pickup", "follow-up objective comes after its pickup")
    check(t["11:turnin"] and t["11:turnin"].after[1] == "11:obj1", "follow-up turn-in comes after its objective")
    check(t["12:pickup"] == nil, "depth 1 stops after one follow-up")
    check(t["20:pickup"] and t["20:pickup"].leadsAway and t["20:pickup"].leadsTo == ZONE_A, "far follow-up is only noted")
    check(t["20:obj1"] == nil and t["20:turnin"] == nil, "far follow-up's work is not planned")
    check(t["30:pickup"] == nil, "a follow-up already in the log is not projected again")

    t = byId((Rec.BuildTasks(world.log, world.player, 10, settings({followUpDepth = 2}))))
    check(t["12:pickup"] and t["12:pickup"].after[1] == "11:turnin", "depth 2 chains the second follow-up")
    check(t["12:turnin"] and t["12:turnin"].after[1] == "12:pickup", "follow-up without objectives turns in after pickup")

    local route = ns.Planner.Plan(world.player, (Rec.BuildTasks(world.log, world.player, 10, settings({followUpDepth = 2}))))
    local pos = {}
    for i, step in ipairs(route) do pos[step.task.id] = i end
    check(pos["10:turnin"] < pos["11:pickup"] and pos["11:obj1"] < pos["11:turnin"]
        and pos["11:turnin"] < pos["12:pickup"], "planned route keeps the chain in order")
end

---------------------------------------------------------------------------------------------------
print("Plan")
---------------------------------------------------------------------------------------------------
do
    local world = {
        player = P(0, 0),
        quests = {
            [1] = {name = "Here", finisher = {P(200, 0)}},
            [2] = {name = "Overseas", finisher = {P(0, 0, ZONE_FAR, 1)}},
        },
    }
    world.log = {logEntry(1, "Here", 1), logEntry(2, "Overseas", 1)}
    ns.Source = fakeSource(world)
    local plan = Rec.Plan(settings())
    check(plan.error == nil and plan.level == 10, "plan is built for the player's level")
    check(#plan.stops == 1 and plan.stops[1].steps[1].task.questId == 1, "stop on this continent is in the plan")
    check(#plan.elsewhere == 1 and plan.elsewhere[1].loc.areaId == ZONE_FAR, "stop on another continent is listed apart")
    check(plan.taskCount == 2, "both turn-ins counted")

    world.player = nil
    plan = Rec.Plan(settings())
    check(plan.error ~= nil, "unknown position gives an error instead of a plan")
end

---------------------------------------------------------------------------------------------------
print("IsCandidate")
---------------------------------------------------------------------------------------------------
do
    local world = {
        trivialBelow = 6,
        quests = {
            ok = {level = 10, req = 8},
            inLog = {level = 10, req = 8, inLog = true},
            done = {level = 10, req = 8, completed = true},
            tooLowPlayer = {level = 14, req = 11},
            tooHard = {level = 14, req = 10},
            justRight = {level = 13, req = 10},
            grey = {level = 5, req = 1},
            repeatable = {level = 10, req = 8, repeatable = true},
            dungeon = {level = 10, req = 8, dungeon = true},
            itemStarted = {level = 10, req = 8, noWorldStarter = true},
            enemyGiver = {level = 10, req = 8, unfriendly = true},
            notDoable = {level = 10, req = 8, notDoable = true},
        },
    }
    ns.Source = fakeSource(world)
    local s = settings()
    local expect = {
        ok = true, inLog = false, done = false, tooLowPlayer = false, tooHard = false, justRight = true,
        grey = false, repeatable = false, dungeon = false, itemStarted = false, enemyGiver = false, notDoable = false,
    }
    for _, id in ipairs({"ok", "inLog", "done", "tooLowPlayer", "tooHard", "justRight", "grey", "repeatable",
        "dungeon", "itemStarted", "enemyGiver", "notDoable"}) do
        check(Rec.IsCandidate(id, 10, s) == expect[id], string.format("%s -> %s", id, tostring(expect[id])))
    end
    check(Rec.IsCandidate("dungeon", 10, settings({includeDungeons = true})), "dungeon quest allowed when dungeons are on")
end

---------------------------------------------------------------------------------------------------
print("Zone index")
---------------------------------------------------------------------------------------------------
do
    local quests = {}
    for i = 1, 600 do quests[i] = {area = (i % 3 == 0) and ZONE_B or ZONE_A} end
    quests[601] = {area = nil}
    ns.Source = fakeSource({quests = quests})
    Rec.zoneIndex = nil
    local yields = runCoroutine(Rec.BuildZoneIndexAsync)
    check(yields == 2, "yields every 250 quests (" .. yields .. " yields for 601)")
    check(#Rec.zoneIndex[ZONE_A] == 400 and #Rec.zoneIndex[ZONE_B] == 200, "quests bucketed by starting zone")
    local total = 0
    for _, ids in pairs(Rec.zoneIndex) do total = total + #ids end
    check(total == 600, "quest without a starting zone is left out")
end

---------------------------------------------------------------------------------------------------
print("Suggest")
---------------------------------------------------------------------------------------------------
do
    local function camp(x, y, area) return {P(x, y, area), P(x + 5, y, area), P(x, y + 5, area)} end
    local world = {
        player = P(0, 0),
        currentArea = ZONE_A,
        quests = {
            -- The giver stands at the plan's stop and the work is right next to it.
            [101] = {name = "On the way", level = 10, req = 8, area = ZONE_A, starter = {P(500, 0)},
                     objectives = {{text = "x", points = camp(520, 20)}}, finisher = {P(500, 0)}},
            -- Giver next to you, work 300 yards out.
            [102] = {name = "Short walk", level = 10, req = 8, area = ZONE_A, starter = {P(10, 0)},
                     objectives = {{text = "x", points = camp(0, 300)}}, finisher = {P(10, 0)}},
            -- Far outside the route.
            [103] = {name = "Too far", level = 10, req = 8, area = ZONE_A, starter = {P(3000, 3000)},
                     objectives = {{text = "x", points = camp(3200, 3000)}}, finisher = {P(3000, 3000)}},
            -- Would fit, but cannot be taken.
            [104] = {name = "Already done", level = 10, req = 8, area = ZONE_A, completed = true,
                     starter = {P(500, 0)}, finisher = {P(500, 0)}},
            -- In a zone neither you nor the plan visits.
            [105] = {name = "Other zone", level = 10, req = 8, area = ZONE_C, starter = {P(20, 0, ZONE_C)},
                     finisher = {P(20, 0, ZONE_C)}},
            -- In a zone the plan visits (stop 1 is in ZONE_A, so put a stop in ZONE_B too).
            [106] = {name = "Visited zone", level = 10, req = 8, area = ZONE_B, starter = {P(900, 0, ZONE_B)},
                     finisher = {P(900, 0, ZONE_B)}},
        },
    }
    ns.Source = fakeSource(world)
    local plan = {
        player = world.player, level = 10,
        stops = {{loc = P(500, 0)}, {loc = P(900, 10, ZONE_B)}},
    }
    Rec.zoneIndex = nil
    check(#Rec.Suggest(plan, settings()) == 0, "no suggestions before the zone index exists")
    runCoroutine(Rec.BuildZoneIndexAsync)

    local out = Rec.Suggest(plan, settings())
    local got = {}
    for i, s in ipairs(out) do got[s.questId] = s; got[s.questId].rank = i end
    check(got[101] and got[101].detour < 100, "quest whose giver is at a stop costs almost nothing")
    check(got[101] and got[101].startAnchor.stop == 1, "its giver is reported at stop 1")
    -- The estimate counts the walk out to an objective but not the walk back, so an out-and-back quest
    -- reads as roughly half its real cost. This pins the current behaviour; see the note in Rec.Suggest.
    check(got[102] and got[102].detour > 280 and got[102].detour < 330, "quest with work 300 yd out costs about 300 yd (one way)")
    check(got[101] and got[102] and got[101].rank < got[102].rank, "cheaper detour is listed first")
    check(got[103] == nil, "quest beyond the detour limit is left out")
    check(got[104] == nil, "completed quest is not suggested")
    check(got[105] == nil, "quest in an unvisited zone is not considered")
    check(got[106] and got[106].areaId == ZONE_B, "quest in a zone the plan visits is considered")

    out = Rec.Suggest(plan, settings({maxSuggestions = 1}))
    check(#out == 1 and out[1].questId == 106, "list is cut to maxSuggestions, cheapest kept")
    out = Rec.Suggest(plan, settings({maxDetour = 50}))
    for _, s in ipairs(out) do check(s.detour < 50, "tight detour limit respected for " .. s.questId) end
end

---------------------------------------------------------------------------------------------------
print("Zone summary and advice")
---------------------------------------------------------------------------------------------------
do
    local quests = {
        [1] = {level = 9, req = 5, area = ZONE_A},
        [2] = {level = 12, req = 8, area = ZONE_B},
        [3] = {level = 11, req = 8, area = ZONE_B},
        [4] = {level = 10, req = 8, area = ZONE_B},
        [5] = {level = 10, req = 8, area = ZONE_FAR},
        [6] = {level = 10, req = 8, area = ZONE_FAR, completed = true},
        [7] = {level = 30, req = 25, area = ZONE_FAR},
    }
    local world = {player = P(0, 0), currentArea = ZONE_A, quests = quests}
    ns.Source = fakeSource(world)
    runCoroutine(Rec.BuildZoneIndexAsync)
    Rec.zoneSummary = nil
    check(Rec.ZoneAdvice({player = world.player, stops = {}}, settings()) == nil, "no advice before the summary exists")
    runCoroutine(Rec.BuildZoneSummaryAsync, 10, settings())
    local zones = {}
    for _, z in ipairs(Rec.zoneSummary.zones) do zones[z.areaId] = z end
    check(Rec.zoneSummary.zones[1].areaId == ZONE_B, "zone with the most quests is first")
    check(zones[ZONE_B].count == 3 and zones[ZONE_B].minLevel == 10 and zones[ZONE_B].maxLevel == 12, "count and level range per zone")
    check(zones[ZONE_FAR].count == 1, "completed and too-high quests are not counted")

    local advice = Rec.ZoneAdvice({player = world.player, stops = {}}, settings())
    check(advice.current.areaId == ZONE_A and advice.current.count == 1, "current zone reports what is left in it")
    check(#advice.best == 2 and advice.best[1].areaId == ZONE_B, "best zones exclude the current one")
    check(advice.best[2].otherContinent == true and advice.best[1].otherContinent == false, "other continent is flagged")
    check(advice.moveOn == true, "few quests left and no work here: time to move on")

    advice = Rec.ZoneAdvice({player = world.player, stops = {{loc = P(0, 0)}, {loc = P(50, 0)}}}, settings())
    check(advice.moveOn == false, "still work planned in this zone: stay")
    advice = Rec.ZoneAdvice({player = world.player, stops = {{loc = P(900, 0, ZONE_B)}}}, settings())
    check(advice.best[1].onRoute == true and advice.best[2].onRoute == false, "zones your plan already visits are marked")
    advice = Rec.ZoneAdvice({player = world.player, stops = {}}, settings({maxZones = 1}))
    check(#advice.best == 1, "best zones capped at maxZones")
end

---------------------------------------------------------------------------------------------------
print("Dungeons for your level")
---------------------------------------------------------------------------------------------------
do
    local RFK, RFD, SM, TRAM, MC = 491, 722, 796, 2257, 2717
    local world = {
        dungeons = {
            [RFK] = {name = "Razorfen Kraul", alternatives = {1717}, entranceAreaId = 17},
            [RFD] = {name = "Razorfen Downs", alternatives = {}, entranceAreaId = 17},
            [SM] = {name = "Scarlet Monastery", alternatives = {}, entranceAreaId = 85},
            [TRAM] = {name = "Deeprun Tram", alternatives = {}, entranceAreaId = 1519},
            [MC] = {name = "Molten Core", alternatives = {}, entranceAreaId = 46},
        },
        quests = {
            -- Razorfen Kraul, filed under its alternative area id: levels 25-30
            [1] = {name = "Blueleaf Tubers", level = 26, req = 20, sort = 1717, dungeon = true, completed = true},
            [2] = {name = "Willix the Importer", level = 30, req = 23, sort = 1717, dungeon = true, inLog = true},
            [3] = {name = "Going, Going, Guano!", level = 33, req = 25, sort = RFK, dungeon = true},
            -- Razorfen Downs: 35-40, two you can pick up (one a bit above you), one for the other faction
            [4] = {name = "Bring the End", level = 37, req = 32, sort = RFD, dungeon = true},
            [5] = {name = "Extinguishing the Idol", level = 37, req = 32, sort = RFD, dungeon = true},
            [6] = {name = "A Host of Evil", level = 35, req = 28, sort = RFD, dungeon = true, unfriendly = true},
            [7] = {name = "Bring the Light", level = 39, req = 30, sort = RFD, dungeon = true},
            -- Scarlet Monastery: 40-45, too high for now
            [8] = {name = "In the Name of the Light", level = 45, req = 40, sort = SM, dungeon = true},
            -- Deeprun Tram: in Questie's list but no dungeon quests
            [9] = {name = "Deeprun Rat Roundup", level = 12, req = 10, sort = TRAM},
            -- Molten Core: raid quests are left out
            [10] = {name = "Attunement to the Core", level = 32, req = 30, sort = MC, dungeon = true, raid = true},
            -- An ordinary quest
            [11] = {name = "Field work", level = 32, req = 30, area = 17},
        },
    }
    for _, quest in pairs(world.quests) do quest.area = quest.area or 17; quest.starter = {P(0, 0, 17)} end
    ns.Source = fakeSource(world)
    Rec.dungeonIndex = nil
    check(Rec.DungeonAdvice(32, settings()) == nil, "no dungeon list before the index exists")
    runCoroutine(Rec.BuildZoneIndexAsync)
    check(Rec.dungeonIndex[RFK] and #Rec.dungeonIndex[RFK] == 3, "quests under a dungeon's alternative id count for the dungeon")
    check(Rec.dungeonIndex[TRAM] == nil, "a place with no dungeon quests is not a dungeon")
    check(Rec.dungeonIndex[MC] == nil, "raid quests are left out")

    local list = Rec.DungeonAdvice(32, settings())
    local byId = {}
    for _, d in ipairs(list) do byId[d.areaId] = d end
    check(#list == 2 and list[1].areaId == RFK and list[2].areaId == RFD, "dungeons in your range, lowest first")
    check(byId[SM] == nil, "a dungeon still too high is not listed")
    local rfk = byId[RFK]
    check(rfk.minLevel == 26 and rfk.maxLevel == 33, "level range comes from the dungeon's quests")
    check(rfk.done == 1 and #rfk.inLog == 1 and rfk.inLog[1].questId == 2, "done and in-log quests counted")
    check(#rfk.available == 1 and rfk.available[1].questId == 3 and rfk.available[1].giverArea == 17,
        "a quest you can pick up is listed with where to get it")
    local rfd = byId[RFD]
    check(#rfd.available == 2, "dungeon quests up to 5 levels above you can be picked up, not 7")
    check(rfd.minLevel == 35 and rfd.maxLevel == 39, "the range still counts quests you cannot take yet")
    local hostile = false
    for _, q in ipairs(rfd.available) do if q.questId == 6 then hostile = true end end
    check(not hostile, "the other faction's quest is not offered")
    check(not rfk.lastChance, "not last chance while below the top of the range")
    list = Rec.DungeonAdvice(34, settings())
    for _, d in ipairs(list) do if d.areaId == RFK then rfk = d end end
    check(rfk.lastChance, "last chance once you reach its highest quest level")
    list = Rec.DungeonAdvice(36, settings())
    local stillRfk = false
    for _, d in ipairs(list) do if d.areaId == RFK then stillRfk = true end end
    check(not stillRfk, "a dungeon you have outlevelled drops off")
end

print(failures == 0 and "ALL PASSED" or (failures .. " FAILED"))
os.exit(failures == 0 and 0 or 1)
