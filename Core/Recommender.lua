-- Pathwise: turns the quest log into a plan, and finds quests and zones worth adding.
-- Reads data only through ns.Source, so it can be tested with a fake source.
local _, ns = ...

local Geo, Planner = ns.Geo, ns.Planner
local Rec = {}
ns.Recommender = Rec

local CAMP_RADIUS = 120         -- yards: spawns this close together count as one camp
local MAX_CANDIDATES = 3        -- camps considered per objective

local function S() return ns.Source end

local function candidatesFor(points, near)
    return Geo.CandidateLocations(points, near, CAMP_RADIUS, MAX_CANDIDATES)
end

---------------------------------------------------------------------------------------------------
-- Building tasks
---------------------------------------------------------------------------------------------------

-- Adds the tasks for a quest you do not have yet (a follow-up), chained after `afterId`.
local function addProjected(tasks, ctx, questId, afterId, fromQuestName, depth)
    if ctx.projected[questId] then return end
    ctx.projected[questId] = true
    local src = S()
    local name = src.QuestName(questId)
    local starters = src.StarterPoints(questId)
    local pickupId = questId .. ":pickup"
    local pickup = {
        id = pickupId, kind = "pickup", questId = questId, name = name, projected = true,
        candidates = candidatesFor(starters, ctx.player),
        after = afterId and {afterId} or nil,
        who = src.StarterName(questId), from = fromQuestName,
    }
    tasks[#tasks + 1] = pickup
    if #pickup.candidates == 0 then return end

    -- Only plan the follow-up's work if it happens roughly in the same area; otherwise just note it.
    local anchor = pickup.candidates[1]
    local objectives = src.ObjectivesFromDB(questId)
    local finishers = candidatesFor(src.FinisherPoints(questId), anchor)
    local objTasks, far = {}, false
    for i, o in ipairs(objectives) do
        local c = candidatesFor(o.points, anchor)
        if #c > 0 then
            local _, d = Geo.Nearest(anchor, c)
            if d > ctx.settings.followUpRange then far = true end
            objTasks[#objTasks + 1] = {
                id = questId .. ":obj" .. i, kind = "objective", questId = questId, name = name,
                text = o.text, projected = true, candidates = c, after = {pickupId},
            }
        end
    end
    if #finishers > 0 then
        local _, d = Geo.Nearest(anchor, finishers)
        if d > ctx.settings.followUpRange then far = true end
    end
    if far then
        pickup.leadsAway = true
        local dest = (objTasks[1] and objTasks[1].candidates[1]) or finishers[1]
        pickup.leadsTo = dest and dest.areaId
        return
    end
    local deps = {}
    for _, t in ipairs(objTasks) do tasks[#tasks + 1] = t; deps[#deps + 1] = t.id end
    if #deps == 0 then deps[1] = pickupId end
    local turninId = questId .. ":turnin"
    if #finishers > 0 then
        tasks[#tasks + 1] = {
            id = turninId, kind = "turnin", questId = questId, name = name, projected = true,
            candidates = finishers, after = deps, who = src.FinisherName(questId),
        }
    end
    if depth > 1 and #finishers > 0 then
        for _, nextId in ipairs(src.FollowUps(questId, ctx.level)) do
            addProjected(tasks, ctx, nextId, turninId, name, depth - 1)
        end
    end
end

---@return table[] tasks, table info
function Rec.BuildTasks(log, player, level, settings)
    local src = S()
    local tasks = {}
    local ctx = {player = player, level = level, settings = settings, projected = {}}
    local info = {failed = {}, unlocated = {}, noFinisher = {}}
    for _, q in ipairs(log) do ctx.projected[q.questId] = true end

    for _, q in ipairs(log) do
        local id = q.questId
        if q.complete == -1 then
            info.failed[#info.failed + 1] = q
        else
            local deps = {}
            if q.complete ~= 1 then
                for _, o in ipairs(q.objectives) do
                    if not o.done then
                        local c = candidatesFor(o.points, player)
                        if #c > 0 then
                            local tid = id .. ":obj" .. o.index
                            tasks[#tasks + 1] = {
                                id = tid, kind = "objective", questId = id, name = q.name,
                                text = o.text, progress = o.progress, candidates = c,
                            }
                            deps[#deps + 1] = tid
                        else
                            info.unlocated[#info.unlocated + 1] = {quest = q, objective = o}
                        end
                    end
                end
            end
            local finishers = candidatesFor(src.FinisherPoints(id), player)
            local turninId = id .. ":turnin"
            if #finishers > 0 then
                tasks[#tasks + 1] = {
                    id = turninId, kind = "turnin", questId = id, name = q.name, ready = q.complete == 1,
                    candidates = finishers, after = deps, who = src.FinisherName(id),
                }
                if settings.followUpDepth > 0 then
                    for _, nextId in ipairs(src.FollowUps(id, level)) do
                        addProjected(tasks, ctx, nextId, turninId, q.name, settings.followUpDepth)
                    end
                end
            else
                info.noFinisher[#info.noFinisher + 1] = q
            end
        end
    end
    return tasks, info
end

---------------------------------------------------------------------------------------------------
-- Plan
---------------------------------------------------------------------------------------------------

function Rec.Plan(settings)
    local src = S()
    local player = src.PlayerPosition()
    if not player then return {error = "Your position is unknown here (instance or unmapped area)."} end
    local level = UnitLevel and UnitLevel("player") or 1
    local log = src.QuestLog()
    local tasks, info = Rec.BuildTasks(log, player, level, settings)
    local route = Planner.Plan(player, tasks)
    local stops = Planner.GroupIntoStops(route, settings.stopRadius)

    -- Stops on another continent always come last (see Geo.CROSS_CONTINENT_COST); list them apart and
    -- leave them out of the travel total, which would otherwise read "another continent".
    local here, elsewhere = {}, {}
    for _, stop in ipairs(stops) do
        if stop.loc.inst == player.inst then here[#here + 1] = stop else elsewhere[#elsewhere + 1] = stop end
    end
    return {
        player = player, level = level, log = log, info = info,
        stops = here, elsewhere = elsewhere, taskCount = #route,
        travel = Planner.RouteCost(player, here),
    }
end

---------------------------------------------------------------------------------------------------
-- Zone index (built once, in the background)
---------------------------------------------------------------------------------------------------

Rec.zoneIndex = nil   -- [areaId] = {questId, ...}

---Coroutine body: indexes every quest by the zone it is picked up in.
Rec.dungeonIndex = nil  -- [dungeon areaId] = {questId, ...}: quests filed under that dungeon

local function push(index, key, value)
    local bucket = index[key]
    if not bucket then bucket = {}; index[key] = bucket end
    bucket[#bucket + 1] = value
end

---Coroutine body: indexes every quest by the zone it is picked up in, and dungeon quests by dungeon.
function Rec.BuildZoneIndexAsync()
    local src = S()
    local index, dungeonIndex, dungeonTagged = {}, {}, {}
    Rec.dungeons = src.Dungeons()
    local dungeonOf = {}
    for areaId, d in pairs(Rec.dungeons) do
        dungeonOf[areaId] = areaId
        for _, alt in ipairs(d.alternatives) do dungeonOf[alt] = areaId end
    end
    local ids = src.AllQuestIds()
    for i, questId in ipairs(ids) do
        local area = src.StarterArea(questId)
        if area then push(index, area, questId) end
        local dungeon = dungeonOf[src.QuestSortArea(questId) or 0]
        if dungeon and not src.IsRaidOrPvP(questId) then
            push(dungeonIndex, dungeon, questId)
            if src.IsDungeonQuest(questId) then dungeonTagged[dungeon] = true end
        end
        if i % 250 == 0 then coroutine.yield() end
    end
    -- Places like the Deeprun Tram are in Questie's dungeon list but hold no dungeon-tagged quests.
    for areaId in pairs(dungeonIndex) do
        if not dungeonTagged[areaId] then dungeonIndex[areaId] = nil end
    end
    Rec.zoneIndex = index
    Rec.dungeonIndex = dungeonIndex
end

---Is this a quest the player could and would sensibly pick up now?
function Rec.IsCandidate(questId, level, settings)
    local src = S()
    if src.InLog(questId) or src.IsCompleted(questId) then return false end
    local qLevel, req = src.QuestLevels(questId)
    if req > level then return false end
    if qLevel > level + settings.maxLevelAbove then return false end
    if src.IsTrivial(qLevel) then return false end
    if src.IsRepeatable(questId) then return false end
    if not settings.includeDungeons and src.IsDungeonOrRaid(questId) then return false end
    if not src.HasWorldStarter(questId) or not src.IsStarterFriendly(questId) then return false end
    return src.IsDoable(questId)
end

---------------------------------------------------------------------------------------------------
-- Quests worth picking up because they fit the route
---------------------------------------------------------------------------------------------------

local function nearestStop(p, anchors)
    local best, bestD
    for _, a in ipairs(anchors) do
        local d = Geo.Distance(p, a.loc)
        if not bestD or d < bestD then best, bestD = a, d end
    end
    return best, bestD
end

---@return table[] suggestions sorted best first
function Rec.Suggest(plan, settings)
    if not Rec.zoneIndex or not plan.player then return {} end
    local src = S()
    local anchors = {{loc = plan.player, label = "you"}}
    local zones = {}
    local current = src.CurrentAreaId()
    if current then zones[current] = true end
    for i, stop in ipairs(plan.stops) do
        anchors[#anchors + 1] = {loc = stop.loc, label = "stop " .. i, stop = i}
        if stop.loc.areaId then zones[stop.loc.areaId] = true end
    end

    local out = {}
    for area in pairs(zones) do
        for _, questId in ipairs(Rec.zoneIndex[area] or {}) do
            if Rec.IsCandidate(questId, plan.level, settings) then
                local starters = src.StarterPoints(questId)
                local startC = candidatesFor(starters, plan.player)
                if #startC > 0 then
                    -- Detour estimate: reach the giver, the worst objective, and the hand-in from the plan.
                    -- Each leg is one way (the walk back to the route is not counted), so a quest whose
                    -- work is off the route reads as roughly half its real cost. It ranks quests fairly
                    -- against each other, but maxDetour is effectively a one-way distance.
                    local bestStart, startAnchor, dStart
                    for _, c in ipairs(startC) do
                        local a, d = nearestStop(c, anchors)
                        if not dStart or d < dStart then bestStart, startAnchor, dStart = c, a, d end
                    end
                    local dObj, objAnchor = 0, nil
                    for _, o in ipairs(src.ObjectivesFromDB(questId)) do
                        local c = candidatesFor(o.points, bestStart)
                        local bestD, bestA
                        for _, loc in ipairs(c) do
                            local a, d = nearestStop(loc, anchors)
                            local viaStart = Geo.Distance(loc, bestStart)
                            if viaStart < d then a, d = nil, viaStart end
                            if not bestD or d < bestD then bestD, bestA = d, a end
                        end
                        if bestD and bestD > dObj then dObj, objAnchor = bestD, bestA end
                    end
                    local fin = candidatesFor(src.FinisherPoints(questId), bestStart)
                    local dFin = 0
                    if #fin > 0 then
                        local _, d = nearestStop(fin[1], anchors)
                        dFin = math.min(d, Geo.Distance(fin[1], bestStart))
                    end
                    local detour = dStart + dObj + dFin
                    if detour < settings.maxDetour then
                        local level = src.QuestLevels(questId)
                        out[#out + 1] = {
                            questId = questId, name = src.QuestName(questId), level = level,
                            detour = detour, giver = src.StarterName(questId),
                            startAnchor = startAnchor, startDistance = dStart, objAnchor = objAnchor,
                            areaId = bestStart.areaId,
                        }
                    end
                end
            end
        end
    end
    table.sort(out, function(a, b)
        if math.abs(a.detour - b.detour) > 1 then return a.detour < b.detour end
        return a.questId < b.questId
    end)
    for i = #out, settings.maxSuggestions + 1, -1 do out[i] = nil end
    return out
end

---------------------------------------------------------------------------------------------------
-- Zones worth moving to
---------------------------------------------------------------------------------------------------

Rec.zoneSummary = nil

---Coroutine body: counts the quests the player could pick up in every zone.
function Rec.BuildZoneSummaryAsync(level, settings)
    local src = S()
    local summary, n = {}, 0
    for area, ids in pairs(Rec.zoneIndex or {}) do
        local count, minL, maxL = 0, nil, nil
        for _, questId in ipairs(ids) do
            n = n + 1
            if n % 150 == 0 then coroutine.yield() end
            if Rec.IsCandidate(questId, level, settings) then
                local qLevel = src.QuestLevels(questId)
                count = count + 1
                minL = math.min(minL or qLevel, qLevel)
                maxL = math.max(maxL or qLevel, qLevel)
            end
        end
        if count > 0 then
            summary[#summary + 1] = {areaId = area, count = count, minLevel = minL, maxLevel = maxL}
        end
    end
    table.sort(summary, function(a, b) return a.count > b.count end)
    Rec.zoneSummary = {level = level, zones = summary}
end

---@return table {current = entry?, best = {entries}, moveOn = boolean}
function Rec.ZoneAdvice(plan, settings)
    local sum = Rec.zoneSummary
    if not sum or not plan.player then return nil end
    local src = S()
    local current = src.CurrentAreaId()
    local currentEntry
    local best = {}
    for _, z in ipairs(sum.zones) do
        if z.areaId == current then currentEntry = z end
    end
    local onRoute = {}
    for _, stop in ipairs(plan.stops) do
        if stop.loc.areaId then onRoute[stop.loc.areaId] = true end
    end
    for _, z in ipairs(sum.zones) do
        if #best >= settings.maxZones then break end
        if z.areaId ~= current then
            local centre = src.ToWorld(z.areaId, 50, 50)
            best[#best + 1] = {
                areaId = z.areaId, name = src.ZoneName(z.areaId), count = z.count,
                minLevel = z.minLevel, maxLevel = z.maxLevel,
                otherContinent = centre and centre.inst ~= plan.player.inst or false,
                onRoute = onRoute[z.areaId] or false,
            }
        end
    end
    local localWork = 0
    for _, stop in ipairs(plan.stops) do
        if stop.loc.areaId == current then localWork = localWork + 1 end
    end
    local available = currentEntry and currentEntry.count or 0
    return {
        current = {areaId = current, name = src.ZoneName(current), count = available},
        best = best,
        moveOn = available < settings.moveOnBelow and localWork <= 1,
    }
end

---------------------------------------------------------------------------------------------------
-- Dungeons at your level
---------------------------------------------------------------------------------------------------

Rec.DUNGEON_LEVELS_BELOW = 3   -- list a dungeon from this many levels below its lowest quest
Rec.DUNGEON_LEVELS_ABOVE = 2   -- ... until this many levels above its highest quest

---Dungeons whose quests fit your level, with what you have, can pick up, and have done there.
---A dungeon's level range is the range of its quests' levels.
---@return table[] {areaId, name, entranceAreaId, minLevel, maxLevel, inLog, available, done, total, lastChance}
function Rec.DungeonAdvice(level, settings)
    if not Rec.dungeonIndex then return nil end
    local src = S()
    -- Dungeon quests are often a few levels above you when you pick them up.
    local pickSettings = setmetatable({includeDungeons = true, maxLevelAbove = math.max(settings.maxLevelAbove, 5)},
        {__index = settings})
    local out = {}
    for areaId, ids in pairs(Rec.dungeonIndex) do
        local minL, maxL
        for _, questId in ipairs(ids) do
            local qLevel = src.QuestLevels(questId)
            if qLevel > 0 then
                minL = math.min(minL or qLevel, qLevel)
                maxL = math.max(maxL or qLevel, qLevel)
            end
        end
        if minL and level >= minL - Rec.DUNGEON_LEVELS_BELOW and level <= maxL + Rec.DUNGEON_LEVELS_ABOVE then
            local d = Rec.dungeons and Rec.dungeons[areaId] or {}
            local entry = {
                areaId = areaId, name = d.name or src.ZoneName(areaId), entranceAreaId = d.entranceAreaId,
                minLevel = minL, maxLevel = maxL, inLog = {}, available = {}, done = 0, total = 0,
                lastChance = level >= maxL,
            }
            for _, questId in ipairs(ids) do
                local quest = {questId = questId, name = src.QuestName(questId), level = (src.QuestLevels(questId))}
                if src.IsCompleted(questId) then
                    entry.done = entry.done + 1
                    entry.total = entry.total + 1
                elseif src.InLog(questId) then
                    entry.inLog[#entry.inLog + 1] = quest
                    entry.total = entry.total + 1
                elseif Rec.IsCandidate(questId, level, pickSettings) then
                    quest.giver = src.StarterName(questId)
                    quest.giverArea = src.StarterArea(questId)
                    entry.available[#entry.available + 1] = quest
                    entry.total = entry.total + 1
                end
            end
            -- Listed even when you have no quests for it: it is still worth a run for tanking practice.
            local byLevel = function(a, b) return a.level < b.level end
            table.sort(entry.inLog, byLevel)
            table.sort(entry.available, byLevel)
            out[#out + 1] = entry
        end
    end
    table.sort(out, function(a, b)
        if a.minLevel ~= b.minLevel then return a.minLevel < b.minLevel end
        return a.areaId < b.areaId
    end)
    return out
end
