-- Pathwise: learns how fast you actually kill and how much XP your kills really give, so the plan's time
-- and XP estimates match how you play (see Rec.EstimateXP).
--
-- Each fight is one sample: how many kills gave XP (one XP message per kill), how much XP the fight gave
-- (your XP bar before and after, less rested bonus), and how long it took: the fight itself plus the
-- walk to it from the last one (capped, so a break or a trip across the zone doesn't count). Nothing is
-- read during the fight itself, because WoW Forever hides values from addons in combat; the XP bar is
-- read just before and just after.
local _, ns = ...

local Pace = {}
ns.Pace = Pace

local MAX_SAMPLES = 40
local MIN_SAMPLES = 5       -- fights needed before the estimates switch to your numbers
local MAX_LEAD_IN = 45      -- seconds of walking to a fight that count toward it

local fight            -- the fight under way: {start, xp, xpMax, level, rested, kills}
local lastFightEnd

local function samples()
    PathwiseDB.pace = PathwiseDB.pace or {}
    return PathwiseDB.pace
end

local function now() return GetTime and GetTime() or 0 end

local function snapshot()
    return UnitXP("player"), UnitXPMax("player"), UnitLevel("player"), (GetXPExhaustion and GetXPExhaustion()) or 0
end

function Pace.OnFightStart()
    local xp, xpMax, level, rested = snapshot()
    fight = {start = now(), xp = xp, xpMax = xpMax, level = level, rested = rested, kills = 0}
end

function Pace.OnXPGain()
    if fight then fight.kills = fight.kills + 1 end
end

---Called a moment after combat ends, once the last kill's XP has landed.
function Pace.OnFightEnd()
    local f = fight
    fight = nil
    if not f then return end
    local t = now()
    local xp, _, level, rested = snapshot()
    local gained = (level > f.level) and (f.xpMax - f.xp + xp) or (xp - f.xp)
    local restedUsed = math.max(0, (f.rested or 0) - rested)
    local base = gained - math.min(restedUsed, gained / 2) -- rested at most doubles kill XP
    local leadIn = lastFightEnd and math.min(MAX_LEAD_IN, math.max(0, f.start - lastFightEnd)) or MAX_LEAD_IN / 2
    lastFightEnd = t
    if f.kills == 0 or gained <= 0 then return end -- a fight with no kill (fled, or a grey mob)
    local list = samples()
    list[#list + 1] = {kills = f.kills, base = base, level = f.level, seconds = (t - f.start) + leadIn}
    while #list > MAX_SAMPLES do table.remove(list, 1) end
end

---Your numbers, once there are enough fights: {secondsPerKill, xpPerKill, mobXPPerHour, fights}.
function Pace.Calibration()
    local list = samples()
    if #list < MIN_SAMPLES then return nil, #list end
    local kills, seconds, base = 0, 0, 0
    for _, s in ipairs(list) do
        kills = kills + s.kills
        seconds = seconds + s.seconds
        base = base + s.base
    end
    return {secondsPerKill = seconds / kills, xpPerKill = base / kills, mobXPPerHour = base / seconds * 3600,
        fights = #list}, #list
end

function Pace.Reset()
    PathwiseDB.pace = {}
end
