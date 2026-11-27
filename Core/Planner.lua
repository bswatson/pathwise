-- Pathwise: orders a set of quest tasks so that total travel is short, while respecting the order the
-- game forces on you (objectives before turn-in, turn-in before picking up the follow-up, ...).
-- Pure Lua, no WoW API calls.
--
-- A task: {
--   id         = unique string,
--   candidates = { point, ... }   -- places where the task can be done (point = {x, y, inst})
--   after      = { taskId, ... }  -- tasks that must come first (ids missing from the set are ignored)
--   ...any other fields are carried through untouched
-- }
-- The result is an ordered array of steps:
--   { task = task, loc = chosenPoint, travel = groundYardsFromPrevious, flight = {from, to}? }.
local _, ns = ...

local Geo = ns.Geo
local Planner = {}
ns.Planner = Planner

local dist = Geo.Distance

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
        local after = route[i].task.after
        if after then
            for _, dep in ipairs(after) do
                if present[dep] and pos[dep] > i then return false end
            end
        end
    end
    return true
end

local function greedy(start, tasks, present)
    local done, route = {}, {}
    local current = start
    local remaining = #tasks
    while remaining > 0 do
        local bestTask, bestLoc, bestD
        for _, task in ipairs(tasks) do
            if not done[task.id] then
                local ready = true
                for _, dep in ipairs(task.after or {}) do
                    if present[dep] and not done[dep] then ready = false break end
                end
                if ready then
                    local loc, d = Geo.Nearest(current, task.candidates)
                    if loc and (not bestD or d < bestD) then
                        bestTask, bestLoc, bestD = task, loc, d
                    end
                end
            end
        end
        if not bestTask then break end -- only possible with a dependency cycle; drop the rest
        route[#route + 1] = {task = bestTask, loc = bestLoc}
        done[bestTask.id] = true
        current = bestLoc
        remaining = remaining - 1
    end
    return route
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

-- Or-opt: lift out a run of 1-3 consecutive steps and put it back where it costs least.
-- Costs are computed as deltas, so a pass is O(n^2) instead of O(n^3).
local function relocate(start, route, present)
    local n = #route
    local function loc(k) if k == 0 then return start end return route[k] and route[k].loc end
    for len = 1, 3 do
        for i = 1, n - len + 1 do
            ns.Yield()
            local e = i + len - 1
            local before, first, last, after = loc(i - 1), loc(i), loc(e), loc(e + 1)
            local removeGain = dist(before, first) + (after and (dist(last, after) - dist(before, after)) or 0)
            -- Gap g sits between original positions g-1 and g (g = 0..n), skipping the segment itself.
            for g = 1, n + 1 do
                if g < i or g > e + 1 then
                    local a, b = loc(g - 1), loc(g)
                    local insertCost = dist(a, first) + (b and (dist(last, b) - dist(a, b)) or 0)
                    if insertCost - removeGain < -1 then
                        local candidate = {}
                        for k = 1, n do
                            if k == g then for s = i, e do candidate[#candidate + 1] = route[s] end end
                            if k < i or k > e then candidate[#candidate + 1] = route[k] end
                        end
                        if g == n + 1 then for s = i, e do candidate[#candidate + 1] = route[s] end end
                        if isValid(candidate, present) then
                            for k = 1, n do route[k] = candidate[k] end
                            return true
                        end
                    end
                end
            end
        end
    end
    return false
end

---@param start table point where the player is now
---@param tasks table[] tasks (see top of file); tasks without candidates are ignored
---@return table[] route
function Planner.Plan(start, tasks)
    local usable, present = {}, {}
    for _, t in ipairs(tasks) do
        if t.candidates and #t.candidates > 0 then
            usable[#usable + 1] = t
            present[t.id] = true
        end
    end
    -- Deterministic order so the same quest log always gives the same plan.
    table.sort(usable, function(a, b) return a.id < b.id end)

    local route = greedy(start, usable, present)
    for _ = 1, 60 do
        ns.Yield()
        local a = reselectCandidates(start, route)
        local b = relocate(start, route, present)
        if not a and not b then break end
    end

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
