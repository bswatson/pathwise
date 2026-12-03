-- Quest Log Router: learns how fast you actually kill and how much XP your kills really give, so the plan's time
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
    QuestLogRouterDB.pace = QuestLogRouterDB.pace or {}
    return QuestLogRouterDB.pace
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
    QuestLogRouterDB.pace = {}
end

---------------------------------------------------------------------------------------------------
-- Your actual XP rate: everything you earned (quests, kills, exploring) over the last hour of play,
-- not counting time you were away. This is the honest number for "time to level": the plan's own
-- estimate only knows the XP written in its quests and objectives.
---------------------------------------------------------------------------------------------------

local WINDOW = 3600      -- seconds of play to average over
local MIN_PLAYED = 900   -- need this much play before trusting the rate
local TICK_MAX = 120     -- a gap longer than this between ticks (a long break in updates) counts as not playing

local ticks = {}         -- {t, xp, active seconds}
local last

---Call every few seconds out of combat. Records XP earned and time played since the last call.
function Pace.Tick()
    local t = now()
    local xp, xpMax, level = UnitXP("player"), UnitXPMax("player"), UnitLevel("player")
    if last then
        local gained = (level > last.level) and (last.xpMax - last.xp + xp) or (xp - last.xp)
        local dt = t - last.t
        local away = UnitIsAFK and UnitIsAFK("player")
        local active = (dt > 0 and dt <= TICK_MAX and not away) and dt or 0
        if gained > 0 or active > 0 then ticks[#ticks + 1] = {t = t, xp = math.max(0, gained), active = active} end
    end
    last = {t = t, xp = xp, xpMax = xpMax, level = level}
    while ticks[1] and ticks[1].t < t - WINDOW do table.remove(ticks, 1) end
end

---XP per hour over your recent play, or nil until there's enough of it. Second value: minutes played.
function Pace.RecentRate()
    local xp, active = 0, 0
    for _, k in ipairs(ticks) do
        xp = xp + k.xp
        active = active + k.active
    end
    if active < MIN_PLAYED then return nil, active / 60 end
    return xp / active * 3600, active / 60
end
