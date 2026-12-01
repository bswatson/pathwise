-- Pathwise: orders a set of quest tasks so that total travel is short, while respecting the order the
-- game forces on you (objectives before turn-in, turn-in before picking up the follow-up, ...).
-- Pure Lua, no WoW API calls.
--
-- A task: {
--   id         = unique string,
--   candidates = { point, ... }   -- places where the task can be done (point = {x, y, inst})
--   after      = { taskId, ... }  -- tasks that must come first (ids missing from the set are ignored)
--   follows    = taskId           -- must come straight after this one, nothing between (an escort
--                                    starts the moment you take the quest)
--   ...any other fields are carried through untouched
-- }
-- The result is an ordered array of steps:
--   { task = task, loc = chosenPoint, travel = groundYardsFromPrevious, flight = {from, to}? }.
local _, ns = ...

local Geo = ns.Geo
local Planner = {}
ns.Planner = Planner

-- Travel cost between two points. While a plan is being built this is a memoised version of
-- Geo.Distance: the optimiser asks for the same pairs thousands of times, and with flight paths each
-- answer is costly.
local dist = Geo.Distance

-- Going into a camp of mobs (a place marked `camp`, where an objective has you fighting) costs more
-- than the walk: you fight your way in each time. So a route that goes in once and does everything
-- there beats one that leaves and comes back, even when the yards are about the same. Moving between
-- places in the same camp, or starting in one, costs nothing extra.
Planner.CAMP_ENTRY = 250 -- yards' worth
local SAME_CAMP = 150

local function memoDistance()
    local rows = {}
    local geoDistance = Geo.Distance
    return function(a, b)
        local row = rows[a]
        if not row then row = {}; rows[a] = row end
        local d = row[b]
        if not d then
            d = geoDistance(a, b)
            if b.camp and not (a.inst == b.inst and Geo.Straight(a, b) <= SAME_CAMP) then
                d = d + Planner.CAMP_ENTRY
            end
            row[b] = d
        end
        return d
    end
end

local function routeCost(start, route)
    local total, prev = 0, start
    for i = 1, #route do
        total = total + dist(prev, route[i].loc)
        prev = route[i].loc
    end
    return total
end
Planner.RouteCost = routeCost

local function isValid(route, present)
    local pos = {}
    for i = 1, #route do pos[route[i].task.id] = i end
    for i = 1, #route do
        local t = route[i].task
        local after = t.after
        if after then
            for _, dep in ipairs(after) do
                if present[dep] and pos[dep] > i then return false end
            end
        end
        if t.follows and present[t.follows] and pos[t.follows] ~= i - 1 then return false end
    end
    return true
end
Planner.IsValid = isValid

---True when nothing may go between steps i-1 and i of `route` (step i must follow step i-1 straight away).
function Planner.Joined(route, i)
    local s, prev = route[i], route[i - 1]
    return s ~= nil and prev ~= nil and s.task.follows ~= nil and s.task.follows == prev.task.id
end

local function greedy(start, tasks, present, first)
    local done, route = {}, {}
    local current = start
    local remaining = #tasks
    local followers = {}
    for _, task in ipairs(tasks) do
        if task.follows and present[task.follows] then followers[task.follows] = task end
    end
    -- After a step something must follow straight away, that comes next.
    local function addFollower(id)
        local f = followers[id]
        while f and not done[f.id] do
            local loc = f.candidates[1]
            local bestD
            for _, c in ipairs(f.candidates) do
                local d = dist(current, c)
                if not bestD or d < bestD then loc, bestD = c, d end
            end
            route[#route + 1] = {task = f, loc = loc}
            done[f.id] = true
            current = loc
            remaining = remaining - 1
            f = followers[f.id]
        end
    end
    if first then
        route[1] = {task = first.task, loc = first.loc}
        done[first.task.id] = true
        current = first.loc
        remaining = remaining - 1
        addFollower(first.task.id)
    end
    while remaining > 0 do
        local bestTask, bestLoc, bestD
        for _, task in ipairs(tasks) do
            if not done[task.id] then
                local ready = true
                for _, dep in ipairs(task.after or {}) do
                    if present[dep] and not done[dep] then ready = false break end
                end
                -- A step that must follow another is placed with it, never on its own.
                if task.follows and present[task.follows] then ready = false end
                if ready then
                    for _, loc in ipairs(task.candidates) do
                        local d = dist(current, loc)
                        if not bestD or d < bestD then bestTask, bestLoc, bestD = task, loc, d end
                    end
                end
            end
        end
        if not bestTask then break end -- only possible with a dependency cycle; drop the rest
        route[#route + 1] = {task = bestTask, loc = bestLoc}
        done[bestTask.id] = true
        current = bestLoc
        remaining = remaining - 1
        addFollower(bestTask.id)
    end
    return route
end

-- Other places to begin the route: one task for each distinct place where something can be done
-- straight away (nothing it waits for), nearest first. Each costs a full improvement pass, so a
-- long route gets fewer.
local MAX_STARTS, MAX_STARTS_LONG, LONG_ROUTE = 3, 1, 60
local QUICK_PASSES = 3
local SAME_PLACE = 150
local function firstChoices(start, tasks, present)
    local limit = #tasks > LONG_ROUTE and MAX_STARTS_LONG or MAX_STARTS
    local options = {}
    for _, task in ipairs(tasks) do
        local ready = not (task.follows and present[task.follows])
        for _, dep in ipairs(task.after or {}) do
            if present[dep] then ready = false break end
        end
        if ready then
            for _, loc in ipairs(task.candidates) do
                options[#options + 1] = {task = task, loc = loc, d = dist(start, loc)}
            end
        end
    end
    table.sort(options, function(a, b)
        if a.d ~= b.d then return a.d < b.d end
        return a.task.id < b.task.id
    end)
    local chosen = {}
    for _, o in ipairs(options) do
        local fresh = true
        for _, c in ipairs(chosen) do
            if c.loc.inst == o.loc.inst and Geo.Straight(c.loc, o.loc) < SAME_PLACE then fresh = false break end
        end
        if fresh then chosen[#chosen + 1] = o end
        if #chosen >= limit + 1 then break end
    end
    table.remove(chosen, 1) -- the nearest is where nearest-first starts anyway
    return chosen
end

-- For each step, pick the candidate that best fits between its neighbours.
local function reselectCandidates(start, route)
    local improved = false
    for i = 1, #route do
        local prev = (i == 1) and start or route[i - 1].loc
        local nextLoc = route[i + 1] and route[i + 1].loc
        local step = route[i]
        local bestLoc, bestCost = step.loc, nil
        for _, c in ipairs(step.task.candidates) do
            local cost = dist(prev, c) + (nextLoc and dist(c, nextLoc) or 0)
            if not bestCost or cost < bestCost - 0.5 then bestLoc, bestCost = c, cost end
        end
        if bestLoc ~= step.loc then
            step.loc = bestLoc
            improved = true
        end
    end
    return improved
end

-- Or-opt: lift out a run of 1 to MAX_SEGMENT consecutive steps and put it back where it costs least.
-- (Whole areas left to the end of the route are fixed by trying other first stops, in Planner.Plan.)
-- Costs are computed as deltas, so a pass is O(n^2) instead of O(n^3). Every improving move found
-- in a pass is applied (not just the first), so few passes are needed.
local MAX_SEGMENT = 3
local function relocate(start, route, present)
    local n = #route
    local improved = false
    local function loc(k) if k == 0 then return start end return route[k] and route[k].loc end
    for len = 1, MAX_SEGMENT do
        for i = 1, n - len + 1 do
            ns.Yield()
            local e = i + len - 1
            local before, first, last, after = loc(i - 1), loc(i), loc(e), loc(e + 1)
            local removeGain = dist(before, first) + (after and (dist(last, after) - dist(before, after)) or 0)
            -- Gap g sits between original positions g-1 and g (g = 0..n), skipping the segment itself.
            local bestG, bestDelta
            for g = 1, n + 1 do
                if g < i or g > e + 1 then
                    local a, b = loc(g - 1), loc(g)
                    local delta = dist(a, first) + (b and (dist(last, b) - dist(a, b)) or 0) - removeGain
                    if delta < -1 and (not bestDelta or delta < bestDelta) then
                        local candidate = {}
                        for k = 1, n do
                            if k == g then for s = i, e do candidate[#candidate + 1] = route[s] end end
                            if k < i or k > e then candidate[#candidate + 1] = route[k] end
                        end
                        if g == n + 1 then for s = i, e do candidate[#candidate + 1] = route[s] end end
                        if isValid(candidate, present) then bestG, bestDelta = candidate, delta end
                    end
                end
            end
            if bestG then
                for k = 1, n do route[k] = bestG[k] end
                improved = true
            end
        end
    end
    return improved
end

-- 2-opt: reverse a stretch of the route when that uncrosses it. This is what fixes a route that
-- heads off one way first and has to come all the way back for something it passed at the start
-- (Or-opt alone can't, when the skipped work is more than a few steps long). A reversal that would
-- put a step before something it needs is skipped.
local function reverse(start, route, present)
    local n = #route
    local improved = false
    local function loc(k) if k == 0 then return start end return route[k] and route[k].loc end
    for i = 1, n - 1 do
        ns.Yield()
        for e = i + 1, n do
            local a, first, last, b = loc(i - 1), loc(i), loc(e), loc(e + 1)
            local delta = dist(a, last) - dist(a, first)
            if b then delta = delta + dist(first, b) - dist(last, b) end
            if delta < -1 then
                local candidate = {}
                for k = 1, n do
                    if k >= i and k <= e then candidate[k] = route[e - (k - i)] else candidate[k] = route[k] end
                end
                -- Costs can differ by direction (flight paths), so check the whole route really is shorter.
                if isValid(candidate, present) and routeCost(start, candidate) < routeCost(start, route) - 1 then
                    for k = 1, n do route[k] = candidate[k] end
                    improved = true
                end
            end
        end
    end
    return improved
end

-- A pickup or hand-in where you're standing is done first: it costs nothing now, and leaving it for
-- later means coming back (or, for a pickup, not having the quest while you're among its mobs).
local HERE = 100
local function hereFirst(start, route, present)
    local moved = 0
    local i = 1
    while i <= #route do
        local step = route[i]
        local k = step.task.kind
        -- Not a quest you can only take at a level you reach later on the route.
        if i > moved + 1 and (k == "pickup" or k == "turnin") and not step.task.follows and not step.task.unlockedAt
            and not Planner.Joined(route, i + 1) and step.loc.inst == start.inst
            and Geo.Straight(start, step.loc) <= HERE then
            local candidate = {}
            for j = 1, moved do candidate[#candidate + 1] = route[j] end
            candidate[#candidate + 1] = step
            for j = moved + 1, #route do if j ~= i then candidate[#candidate + 1] = route[j] end end
            if isValid(candidate, present) then
                route = candidate
                moved = moved + 1
            end
        elseif i == moved + 1 and (k == "pickup" or k == "turnin") and step.loc.inst == start.inst
            and Geo.Straight(start, step.loc) <= HERE then
            moved = moved + 1
        end
        i = i + 1
    end
    return route
end

---hereFirst on a finished route: the steps added or moved after planning (XP order, farming, quests
---you level into) can leave a pickup or hand-in where you stand further down. Returns the route and
---whether anything moved.
function Planner.HereFirst(start, route)
    local present = {}
    for _, step in ipairs(route) do present[step.task.id] = true end
    local before = {}
    for i, step in ipairs(route) do before[i] = step end
    local after = hereFirst(start, route, present)
    for i, step in ipairs(after) do if before[i] ~= step then return after, true end end
    return after, false
end

---@param start table point where the player is now
---@param tasks table[] tasks (see top of file); tasks without candidates are ignored
---@return table[] route
-- Where the last plan sent you first stays first unless the new plan is clearly better: as you move,
-- two nearly equal routes would otherwise swap places on every re-plan (Khan Dez'hepah, then Portals
-- of the Legion, then Khan Dez'hepah again).
Planner.KEEP_FIRST_SLACK = 0.03 -- of the route's cost ...
Planner.KEEP_FIRST_MIN = 150    -- ... or this many yards, whichever is more

local function keepFirst(start, route, present, id)
    if not id or not route[1] or route[1].task.id == id then return route end
    local at
    for i, step in ipairs(route) do if step.task.id == id then at = i break end end
    if not at then return route end
    -- It and anything that must follow it straight away move together.
    local last = at
    while Planner.Joined(route, last + 1) do last = last + 1 end
    local candidate = {}
    for i = at, last do candidate[#candidate + 1] = route[i] end
    for i = 1, #route do if i < at or i > last then candidate[#candidate + 1] = route[i] end end
    if not isValid(candidate, present) then return route end
    local cost, other = routeCost(start, route), routeCost(start, candidate)
    if other <= cost + math.max(Planner.KEEP_FIRST_MIN, cost * Planner.KEEP_FIRST_SLACK) then return candidate end
    return route
end

---@param keep string? the task id the last plan started with (kept first unless clearly worse)
function Planner.Plan(start, tasks, keep)
    local usable, present = {}, {}
    for _, t in ipairs(tasks) do
        if t.candidates and #t.candidates > 0 then
            usable[#usable + 1] = t
            present[t.id] = true
        end
    end
    -- Deterministic order so the same quest log always gives the same plan.
    table.sort(usable, function(a, b) return a.id < b.id end)

    dist = memoDistance()
    local function improve(route, passes)
        for _ = 1, passes or 25 do
            ns.Yield()
            local a = reselectCandidates(start, route)
            local b = relocate(start, route, present)
            local c = reverse(start, route, present)
            if not a and not b and not c then break end
        end
        return route
    end
    -- Nearest-first, then improved. That can settle on a route that starts in the wrong place (the
    -- nearest work first, leaving a far area to cross back to later), so also try starting with
    -- work in each of the other places you could go first, and keep the shortest.
    local route = improve(greedy(start, usable, present))
    local best = routeCost(start, route)
    -- The other starts get a quick improvement only; the winner gets the full one.
    local winner
    for _, first in ipairs(firstChoices(start, usable, present)) do
        local other = improve(greedy(start, usable, present, first), QUICK_PASSES)
        local c = routeCost(start, other)
        if c < best - 1 then route, best, winner = other, c, true end
    end
    if winner then route = improve(route) end
    route = keepFirst(start, route, present, keep)
    dist = Geo.Distance
    route = hereFirst(start, route, present)

    local prev = start
    for i = 1, #route do
        local cost, fromNode, toNode = Geo.Leg(prev, route[i].loc)
        route[i].travel = cost
        route[i].flight = fromNode and {from = fromNode, to = toNode} or nil
        prev = route[i].loc
    end
    return route
end

---Merges consecutive steps that happen in the same spot into "stops", which is what the player sees.
---@return table[] stops {loc, steps = {...}, travel}
function Planner.GroupIntoStops(route, radius)
    radius = radius or 90
    local stops = {}
    for _, step in ipairs(route) do
        local last = stops[#stops]
        if last and last.loc.inst == step.loc.inst and Geo.Straight(last.loc, step.loc) <= radius then
            last.steps[#last.steps + 1] = step
        else
            stops[#stops + 1] = {loc = step.loc, steps = {step}, travel = step.travel, flight = step.flight}
        end
    end
    return stops
end
