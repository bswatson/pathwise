-- Pathwise: the flight masters you know.
-- The game only says which flight paths you have while the flight map is open, so every time you
-- talk to a flight master the whole map is saved (per character) and reused from then on.
local _, ns = ...

local Flights = {}
ns.Flights = Flights

local function store()
    PathwiseDB.taxi = PathwiseDB.taxi or {}
    return PathwiseDB.taxi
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

function Flights.Forget()
    PathwiseDB.taxi = {}
end
