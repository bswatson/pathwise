-- Pathwise: geometry helpers. Pure Lua, no WoW API calls, so it can be tested outside the game.
-- A "point" is {x = yards, y = yards, inst = instance/continent id}.
local _, ns = ...

local Geo = {}
ns.Geo = Geo

-- Travelling between continents means boats, zeppelins or flights. We cannot measure that, so it
-- is given one large flat cost: always worse than anything on the current continent.
Geo.CROSS_CONTINENT_COST = 50000

local sqrt = math.sqrt

---@return number yards
function Geo.Distance(a, b)
    if a.inst ~= b.inst then
        return Geo.CROSS_CONTINENT_COST
    end
    local dx, dy = a.x - b.x, a.y - b.y
    return sqrt(dx * dx + dy * dy)
end

---Groups points that lie within `radius` yards of a cluster's centre.
---Returns clusters sorted by size (largest first): {x, y, inst, count}.
---Greedy single pass, which is plenty for a few hundred spawn points.
function Geo.Cluster(points, radius)
    local clusters = {}
    local r2 = radius * radius
    for i = 1, #points do
        local p = points[i]
        local home
        for c = 1, #clusters do
            local cl = clusters[c]
            if cl.inst == p.inst then
                local dx, dy = cl.x - p.x, cl.y - p.y
                if dx * dx + dy * dy <= r2 then
                    home = cl
                    break
                end
            end
        end
        if home then
            local n = home.count + 1
            home.x = home.x + (p.x - home.x) / n
            home.y = home.y + (p.y - home.y) / n
            home.count = n
        else
            clusters[#clusters + 1] = {x = p.x, y = p.y, inst = p.inst, count = 1, areaId = p.areaId, dungeon = p.dungeon}
        end
    end
    table.sort(clusters, function(a, b) return a.count > b.count end)
    return clusters
end

---Picks the places worth considering for one objective: the densest clusters, plus the single
---spawn closest to `near` (so a lone nearby spawn is never ignored in favour of a big camp far away).
function Geo.CandidateLocations(points, near, radius, maxCandidates)
    if #points == 0 then return {} end
    local clusters = Geo.Cluster(points, radius or 120)
    local out = {}
    -- A cluster of one spawn is only interesting if nothing bigger exists.
    local biggest = clusters[1].count
    for i = 1, #clusters do
        if #out >= (maxCandidates or 3) then break end
        local c = clusters[i]
        if c.count >= math.min(3, biggest) then
            out[#out + 1] = c
        end
    end
    if near then
        local best, bestD
        for i = 1, #clusters do
            local d = Geo.Distance(near, clusters[i])
            if not bestD or d < bestD then best, bestD = clusters[i], d end
        end
        local already = false
        for i = 1, #out do if out[i] == best then already = true end end
        if best and not already then out[#out + 1] = best end
    end
    return out
end

---Nearest of `candidates` to point p, and its distance.
function Geo.Nearest(p, candidates)
    local best, bestD
    for i = 1, #candidates do
        local d = Geo.Distance(p, candidates[i])
        if not bestD or d < bestD then best, bestD = candidates[i], d end
    end
    return best, bestD
end
