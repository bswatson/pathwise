-- Quest Log Router: local place names ("Mirage Raceway") for points on the map.
-- The game only tells you the name of the place you are standing in (GetSubZoneText); there is no way
-- to ask it for the name at another point, and no data addon ships one. So Quest Log Router learns them as you
-- travel: every few seconds it notes the local name at your position, on a grid, and names a stop
-- after the closest place you have been. Saved for all your characters (QuestLogRouterPlaces).
local _, ns = ...

local Places = {}
ns.Places = Places

local CELL = 40         -- yards per grid square
local REACH = 2         -- look this many squares around a stop for a name (about 100 yards)

local function store()
    QuestLogRouterPlaces = QuestLogRouterPlaces or {}
    return QuestLogRouterPlaces
end

local function key(inst, i, j) return inst .. ":" .. i .. ":" .. j end

---Notes the local name at the player's position. Call every few seconds.
---@param point table {x, y, inst} world position
function Places.Record(point)
    if not point or not GetSubZoneText then return end
    local name = GetSubZoneText()
    if not name or name == "" then return end
    local i, j = math.floor(point.x / CELL), math.floor(point.y / CELL)
    store()[key(point.inst, i, j)] = name
end

---The local name nearest to a point, from places you have been, or nil.
function Places.NameAt(point)
    if not point or not point.x then return nil end
    local db = store()
    local ci, cj = math.floor(point.x / CELL), math.floor(point.y / CELL)
    local best, bestD
    for di = -REACH, REACH do
        for dj = -REACH, REACH do
            local name = db[key(point.inst, ci + di, cj + dj)]
            if name then
                local d = di * di + dj * dj
                if not bestD or d < bestD then best, bestD = name, d end
            end
        end
    end
    return best
end

function Places.Count()
    local n = 0
    for _ in pairs(store()) do n = n + 1 end
    return n
end
