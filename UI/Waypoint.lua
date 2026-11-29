-- Pathwise: keeps a TomTom waypoint on your next stop, when TomTom is installed.
-- Pathwise still plans the route; TomTom only draws the arrow. The waypoint moves on as stops are
-- done. Only Pathwise's own waypoint is ever removed: ones you set yourself are left alone.
local _, ns = ...

local Waypoint = {}
ns.Waypoint = Waypoint

local current -- {uid = TomTom's handle, key = what it points at}

local function available()
    return type(TomTom) == "table" and type(TomTom.AddWaypoint) == "function"
end

function Waypoint.Clear()
    if current and available() and type(TomTom.RemoveWaypoint) == "function" then
        pcall(TomTom.RemoveWaypoint, TomTom, current.uid)
    end
    current = nil
end

---"Pick up: Wanted: Gnoll Leaders (+1 more)".
local function titleFor(stop)
    local first = stop.steps and stop.steps[1]
    if not first then return "Pathwise: next stop" end
    local t = first.task
    local verb = ({pickup = "Pick up", turnin = "Hand in", objective = "Do", dungeon = "Dungeon"})[t.kind] or "Go"
    local title = "Pathwise - " .. verb .. ": " .. tostring(t.name or "?")
    if #stop.steps > 1 then title = title .. " (+" .. (#stop.steps - 1) .. " more)" end
    return title
end

---Points TomTom at the plan's first stop. Does nothing when the stop hasn't changed.
function Waypoint.Update(plan)
    if not available() then return end
    if not ns.settings.tomtom or not plan or plan.error then return Waypoint.Clear() end
    local stop = plan.stops and plan.stops[1]
    if not stop or not stop.loc then return Waypoint.Clear() end
    local map = stop.map or ns.Source.UiMapFor(stop.loc.areaId)
    local x, y = stop.x, stop.y
    if not x then
        local zx, zy = ns.Source.ToZone(stop.loc)
        if zx then x, y = zx / 100, zy / 100 end
    end
    if not map or not x then return Waypoint.Clear() end
    local title = titleFor(stop)
    local key = string.format("%d:%.3f:%.3f:%s", map, x, y, title)
    if current and current.key == key then return end
    Waypoint.Clear()
    local ok, uid = pcall(TomTom.AddWaypoint, TomTom, map, x, y,
        {title = title, from = "Pathwise", persistent = false, minimap = true, world = true, crazy = true})
    if ok and uid then current = {uid = uid, key = key} end
end
