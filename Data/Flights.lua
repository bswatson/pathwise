-- Quest Log Router: the flight masters you know.
-- The game only says which flight paths you have while the flight map is open, so every time you
-- talk to a flight master the whole map is saved (per character) and reused from then on.
local _, ns = ...

local Flights = {}
ns.Flights = Flights

local function store()
    QuestLogRouterDB.taxi = QuestLogRouterDB.taxi or {}
    return QuestLogRouterDB.taxi
end

---Reads the open flight map. Call on TAXIMAP_OPENED.
---@return integer known number of flight masters you know on this map
function Flights.RecordOpenMap()
    local mapId = GetTaxiMapID and GetTaxiMapID()
    if not mapId or not NumTaxiNodes then return 0 end
    local nodes = store()
    local known = 0
    for slot = 1, NumTaxiNodes() do
        local name = TaxiNodeName(slot)
        local x, y = TaxiNodePosition(slot)
        local kind = TaxiNodeGetType(slot) -- "CURRENT", "REACHABLE" or "NONE" (not learned)
        if name and x and y and (x > 0 or y > 0) then
            local isKnown = kind == "CURRENT" or kind == "REACHABLE"
            nodes[mapId .. ":" .. name] = {name = name, map = mapId, x = x, y = y, known = isKnown}
            if isKnown then known = known + 1 end
        end
    end
    return known
end

---The flight masters you know, as world points for Geo.SetFlightNetwork.
function Flights.KnownNodes()
    local out = {}
    for _, n in pairs(store()) do
        if n.known then
            local p = ns.Source.MapToWorld(n.map, n.x, n.y)
            if p then
                p.name = n.name
                p.map, p.mapX, p.mapY = n.map, n.x, n.y -- for a waypoint on it
                out[#out + 1] = p
            end
        end
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

function Flights.Count()
    local known, maps = 0, {}
    for _, n in pairs(store()) do
        if n.known then known = known + 1; maps[n.map] = true end
    end
    local m = 0
    for _ in pairs(maps) do m = m + 1 end
    return known, m
end

local KNOWN_NEAR = 150 -- yards between a flight master and the flight path node it serves
local KNOWN_FAR = 600  -- ... at most, when that node is clearly the nearest

-- The flight map node a flight master serves: the nearest node named for the flight master's own zone
-- ("Ratchet, The Barrens" for one in The Barrens); otherwise the nearest node of all, when it's close
-- or clearly the nearest.
---@return table? node, number? yards, string? how ("zone" or "near")
function Flights.NodeFor(point)
    local zone = point.areaId and ns.Source.ZoneName and ns.Source.ZoneName(point.areaId)
    local best, bestD, secondD, zoneBest, zoneD
    for _, n in pairs(store()) do
        -- Forever keeps retired flight points on the map, named "zzOLD...": Powderfuse Port sits exactly
        -- on Ratchet and is never known. They serve no flight master.
        local p = not (n.name or ""):find("^zzOLD") and ns.Source.MapToWorld(n.map, n.x, n.y)
        if p and p.inst == point.inst then
            local d = ns.Geo.Straight(p, point)
            if not bestD or d < bestD then
                best, bestD, secondD = n, d, bestD
            elseif not secondD or d < secondD then
                secondD = d
            end
            local name = n.name or ""
            if zone and (name == zone or name:sub(-(#zone + 2)) == ", " .. zone) and (not zoneD or d < zoneD) then
                zoneBest, zoneD = n, d
            end
        end
    end
    if zoneBest then return zoneBest, zoneD, "zone" end
    if best and (bestD <= KNOWN_NEAR or (bestD <= KNOWN_FAR and (not secondD or secondD >= 2 * bestD))) then
        return best, bestD, "near"
    end
    return nil, bestD
end

---Do you know the flight path a flight master at `point` serves? true or false when Quest Log Router can
---tell (from the flight map you opened, or the game's map of flight points), nil when it can't.
function Flights.Knows(point)
    local seenHere = false
    for _, n in pairs(store()) do
        local p = ns.Source.MapToWorld(n.map, n.x, n.y)
        if p and p.inst == point.inst then seenHere = true break end
    end
    local node = Flights.NodeFor(point)
    if node then return node.known and true or false end
    -- The game's own list of flight points on the continent map: it can say you don't know one.
    if C_TaxiMap and C_TaxiMap.GetTaxiNodesForMap then
        for _, mapId in ipairs({1414, 1415}) do
            local ok, nodes = pcall(C_TaxiMap.GetTaxiNodesForMap, mapId)
            for _, node in ipairs(ok and type(nodes) == "table" and nodes or {}) do
                local pos = node.position
                local x, y = pos and pos.x, pos and pos.y
                if x and y then
                    local p = ns.Source.MapToWorld(mapId, x, y)
                    if p and p.inst == point.inst and ns.Geo.Straight(p, point) <= KNOWN_NEAR
                        and node.state == 2 then
                        -- Only "unreachable" is trusted: on Forever the map lists every flight point of
                        -- your side as current or reachable whether you know it or not.
                        return false
                    end
                end
            end
        end
    end
    -- You've opened the flight map on this continent and this one wasn't on it: you don't know it
    -- (the map lists only paths you know, plus the ones you could fly to). Otherwise: can't tell.
    if seenHere then return false end
    return nil
end

function Flights.Forget()
    QuestLogRouterDB.taxi = {}
end
