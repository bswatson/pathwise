-- Quest Log Router: where you'll be when the ride you're on ends.
-- On a flight, a zeppelin or a boat, where you are right now says nothing about what to do next: the
-- plan should start from where you'll get off. Flights say so when you take them (TakeTaxiNode).
-- Zeppelins and boats don't, so Quest Log Router watches for you moving faster than you can on the ground,
-- right after standing at a dock, and the dock's route says where it lands.
local _, ns = ...

local Transit = {}
ns.Transit = Transit

-- Zeppelin and boat docks, in world yards (from Shortest Path Forever's transport data; the game's
-- own coordinates, with x and y swapped the way HereBeDragons gives them). Each route lists its docks
-- in sailing order.
local ROUTES = {
    {kind = "zeppelin", name = "Grom'gol - Orgrimmar", docks = {{inst = 0, x = 231.6, y = -12464.0}, {inst = 1, x = -4631.3, y = 1360.9}}},
    {kind = "zeppelin", name = "Orgrimmar - Undercity", docks = {{inst = 1, x = -4658.0, y = 1318.1}, {inst = 0, x = 293.0, y = 2062.4}}},
    {kind = "zeppelin", name = "Grom'gol - Undercity", docks = {{inst = 0, x = 211.8, y = -12406.9}, {inst = 0, x = 235.3, y = 2062.6}}},
    {kind = "zeppelin", name = "Thunder Bluff", docks = {{inst = 1, x = 366.5, y = -802.0}, {inst = 2991, x = 1017.1, y = 1952.1}}},
    {kind = "zeppelin", name = "Alliance zeppelin", docks = {{inst = 0, x = 424.2, y = 544.8}, {inst = 2991, x = 569.1, y = 1848.3}}},
    {kind = "boat", name = "Ratchet - Booty Bay", docks = {{inst = 1, x = -3841.6, y = -1005.6}, {inst = 0, x = 582.9, y = -14277.7}}},
    {kind = "boat", name = "Tanaris boat", docks = {{inst = 1, x = -4950.8, y = -6932.6}, {inst = 0, x = -5800.8, y = -8232.3}}},
    {kind = "boat", name = "Menethil - Theramore", docks = {{inst = 0, x = -585.8, y = -3905.2}, {inst = 1, x = -4740.6, y = -4016.4}}},
    {kind = "boat", name = "Menethil - Auberdine", docks = {{inst = 0, x = -575.1, y = -3709.5}, {inst = 1, x = 823.1, y = 6406.2}}},
    {kind = "boat", name = "Rut'theran - Auberdine", docks = {{inst = 1, x = 1023.7, y = 8532.0}, {inst = 1, x = 759.8, y = 6594.4}}},
    {kind = "boat", name = "Auberdine - Stormwind", docks = {{inst = 1, x = 942.2, y = 6548.3}, {inst = 0, x = 1344.4, y = -8654.5}}},
    {kind = "boat", name = "Feathermoon", docks = {{inst = 1, x = 3286.6, y = -4197.3}, {inst = 1, x = 2444.4, y = -4347.8}}},
}
Transit.ROUTES = ROUTES

local AT_DOCK = 150     -- yards: standing this close to a dock before the ride counts as boarding it
local RIDE_SPEED = 20   -- yards/second: faster than any mount; only a boat, zeppelin or flight goes this fast
local MAX_RIDE_SPEED = 60 -- yards/second: faster than this was a teleport (a hearthstone), not a ride
local LANDED = 200      -- yards from the far dock, and slow again: you've arrived
local GIVE_UP = 600     -- seconds: no ride takes this long, so forget it

local trip      -- {to = world point, name = text, kind = "flight"|"zeppelin"|"boat", since = time, map?, x?, y?}
local last      -- the previous position sample {pos, at}

local function now() return GetTime and GetTime() or os.time() end

local function distance(a, b)
    if not a or not b or a.inst ~= b.inst then return math.huge end
    local dx, dy = a.x - b.x, a.y - b.y
    return math.sqrt(dx * dx + dy * dy)
end

local function onTaxi() return UnitOnTaxi and UnitOnTaxi("player") end

---Where your ride lands, while you're on one: a world point, or nil when you're on your own feet.
function Transit.Destination()
    if not trip then return nil end
    if now() - trip.since > GIVE_UP then trip = nil; return nil end
    return trip.to
end

---The trip under way: {to, name, kind, map?, x?, y?}, or nil.
function Transit.Trip() return Transit.Destination() and trip or nil end

---The route and dock you boarded, if `pos` is at a dock: the dock you'll get off at.
function Transit.LandingFrom(pos)
    local best, bestD
    for _, r in ipairs(ROUTES) do
        for i, d in ipairs(r.docks) do
            local dist = distance(pos, d)
            if dist <= AT_DOCK and (not bestD or dist < bestD) then
                best, bestD = {route = r, to = r.docks[i % #r.docks + 1]}, dist
            end
        end
    end
    return best
end

---You took a flight (hooked onto TakeTaxiNode): it lands at that flight master.
function Transit.TookFlight(slot)
    local mapId = GetTaxiMapID and GetTaxiMapID()
    if not TaxiNodePosition then return end
    local x, y = TaxiNodePosition(slot)
    local name = TaxiNodeName and TaxiNodeName(slot)
    if not mapId or not x then return end
    local to = ns.Source.MapToWorld(mapId, x, y)
    if not to then return end
    trip = {to = to, name = name or "your flight's end", kind = "flight", since = now(), map = mapId, x = x, y = y}
    ns.ScheduleRefresh(0)
end

---Every few seconds: notices boarding a zeppelin or boat, and getting off anything.
---@return boolean changed true when a ride started or ended (re-plan)
function Transit.Sample(pos)
    local t = now()
    local prev = last
    last = pos and {pos = pos, at = t} or nil
    if trip then
        if trip.kind == "flight" then
            if not onTaxi() and t - trip.since > 5 then trip = nil; return true end
            return false
        end
        local landed = pos and distance(pos, trip.to) <= LANDED
        -- Stopped means two samples in a row on the same continent, close together (a loading
        -- screen between them says nothing).
        local stopped = prev and pos and prev.pos.inst == pos.inst
            and distance(prev.pos, pos) / math.max(0.5, t - prev.at) < RIDE_SPEED
        if (landed and stopped) or t - trip.since > GIVE_UP then trip = nil; return true end
        return false
    end
    if not pos or not prev or onTaxi() or prev.pos.inst ~= pos.inst then return false end
    local speed = distance(prev.pos, pos) / math.max(0.5, t - prev.at)
    if speed < RIDE_SPEED or speed > MAX_RIDE_SPEED then return false end
    local boarded = Transit.LandingFrom(prev.pos)
    if not boarded then return false end
    trip = {to = {x = boarded.to.x, y = boarded.to.y, inst = boarded.to.inst}, name = boarded.route.name,
            kind = boarded.route.kind, since = t}
    return true
end

function Transit.Clear() trip, last = nil, nil end

if hooksecurefunc and TakeTaxiNode then
    hooksecurefunc("TakeTaxiNode", function(slot) ns.Safe("transit", Transit.TookFlight)(slot) end)
end
