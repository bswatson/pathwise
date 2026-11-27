-- Pathwise: startup, events, background work and slash commands.
local addonName, ns = ...

local Source, Rec = ns.Source, ns.Recommender

local DEFAULTS = {
    shown = true,
    followUpDepth = 1,      -- how many follow-up quests ahead to plan (0 = only what is in the log)
    followUpRange = 1500,   -- yards: follow-ups whose work is further than this are only noted, not planned
    stopRadius = 90,        -- yards: steps this close together are one stop
    maxStops = 10,
    maxSuggestions = 6,
    maxDetour = 900,        -- yards: suggestions costing more extra travel than this are not shown
    maxLevelAbove = 3,      -- suggest quests up to this many levels above you
    lowLevelMaxDetour = 150, -- yards: reduced-XP quests only when pickup and hand-in are this close to your route
    lowLevelMaxSeconds = 120, -- seconds: ... and their objectives take no longer than this
    includeDungeons = false,
    maxZones = 3,
    moveOnBelow = 3,        -- suggest a new zone when fewer quests than this are left to pick up here
    replanDistance = 200,   -- yards moved before the plan is redone
}

ns.settings = {}
ns.state = {ready = false}

local function print(...)
    DEFAULT_CHAT_FRAME:AddMessage("|cff66ccffPathwise|r: " .. table.concat({...}, " "))
end
ns.Print = print

---------------------------------------------------------------------------------------------------
-- Background jobs: long scans run a slice per frame so the game never stutters.
---------------------------------------------------------------------------------------------------

local jobs = {}
local jobFrame = CreateFrame("Frame")
local FRAME_BUDGET = 0.004 -- seconds of work per frame

local function runJobs()
    local deadline = debugprofilestop() + FRAME_BUDGET * 1000
    while #jobs > 0 and debugprofilestop() < deadline do
        local job = jobs[1]
        local ok, err = coroutine.resume(job.co)
        if not ok then
            table.remove(jobs, 1)
            print("background job '" .. job.name .. "' failed: " .. tostring(err))
        elseif coroutine.status(job.co) == "dead" then
            table.remove(jobs, 1)
            if job.done then job.done() end
        end
    end
    if #jobs == 0 then jobFrame:SetScript("OnUpdate", nil) end
end

function ns.RunJob(name, fn, done)
    for _, j in ipairs(jobs) do if j.name == name then return end end
    jobs[#jobs + 1] = {name = name, co = coroutine.create(fn), done = done}
    jobFrame:SetScript("OnUpdate", runJobs)
end

---------------------------------------------------------------------------------------------------
-- Planning
---------------------------------------------------------------------------------------------------

local pendingRefresh
local lastPlanPos

function ns.Refresh()
    pendingRefresh = nil
    if not ns.state.ready or not ns.settings.shown then return end
    local ok, plan = pcall(Rec.Plan, ns.settings)
    if not ok then
        print("planning failed: " .. tostring(plan))
        return
    end
    if not plan.error then
        local okS, suggestions = pcall(Rec.Suggest, plan, ns.settings)
        plan.suggestions = okS and suggestions or {}
        local okZ, zones = pcall(Rec.ZoneAdvice, plan, ns.settings)
        plan.zones = okZ and zones or nil
        local okD, dungeons = pcall(Rec.DungeonAdvice, plan.level, ns.settings)
        plan.dungeons = okD and dungeons or nil
        if not okD then print("dungeon list failed: " .. tostring(dungeons)) end
        lastPlanPos = plan.player
    end
    ns.state.plan = plan
    if ns.UI then ns.UI.Render(plan) end
end

function ns.ScheduleRefresh(delay)
    if pendingRefresh then return end
    pendingRefresh = true
    C_Timer.After(delay or 1, ns.Refresh)
end

local function rebuildZoneSummary()
    if not Rec.zoneIndex then return end
    local level = UnitLevel("player")
    ns.RunJob("zone-summary", function() Rec.BuildZoneSummaryAsync(level, ns.settings) end, function()
        ns.ScheduleRefresh(0.1)
    end)
end
ns.RebuildZoneSummary = rebuildZoneSummary

-- Flights are weighed against how fast you move on the ground, so learn that as you play: the
-- fastest speed seen this session, outside flights and water (7 running, more once mounted).
local function sampleGroundSpeed()
    if not GetUnitSpeed or (UnitOnTaxi and UnitOnTaxi("player")) or (IsSwimming and IsSwimming()) then return end
    local speed = GetUnitSpeed("player")
    if speed and speed > ns.Geo.groundSpeed + 0.5 and speed < 20 then
        ns.Geo.SetGroundSpeed(speed)
        ns.ScheduleRefresh(0.5)
    end
end

local function loadFlightNetwork()
    ns.Geo.SetFlightNetwork(ns.Flights.KnownNodes())
end

-- Re-plan once you have walked a fair distance, since the plan starts from where you stand.
C_Timer.NewTicker(4, function()
    if not ns.state.ready then return end
    sampleGroundSpeed()
    if not ns.settings.shown or not lastPlanPos or (UnitOnTaxi and UnitOnTaxi("player")) then return end
    local pos = Source.PlayerPosition()
    if pos and (pos.inst ~= lastPlanPos.inst or ns.Geo.Straight(pos, lastPlanPos) > ns.settings.replanDistance) then
        ns.ScheduleRefresh(0.1)
    end
end)

---------------------------------------------------------------------------------------------------
-- Startup
---------------------------------------------------------------------------------------------------

local function start()
    local ok, problem = Source.Init()
    if not ok then
        print("cannot start: " .. tostring(problem))
        return
    end
    ns.state.ready = true
    loadFlightNetwork()
    if ns.UI then ns.UI.Create() end
    ns.Refresh()
    ns.RunJob("zone-index", Rec.BuildZoneIndexAsync, rebuildZoneSummary)
end

local function waitForQuestie(attempt)
    attempt = attempt or 1
    if Source.IsReady() then
        start()
    elseif attempt > 120 then
        print("Questie did not finish loading, so there is nothing to plan with. Is Questie (and QuestieDB) enabled?")
    else
        C_Timer.After(1, function() waitForQuestie(attempt + 1) end)
    end
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" and arg1 == addonName then
        PathwiseDB = PathwiseDB or {}
        for k, v in pairs(DEFAULTS) do
            if PathwiseDB[k] == nil then PathwiseDB[k] = v end
        end
        ns.settings = PathwiseDB
    elseif event == "PLAYER_LOGIN" then
        waitForQuestie()
        for _, e in ipairs({"QUEST_LOG_UPDATE", "QUEST_ACCEPTED", "QUEST_REMOVED", "QUEST_TURNED_IN",
            "ZONE_CHANGED_NEW_AREA", "PLAYER_LEVEL_UP", "PLAYER_ENTERING_WORLD", "TAXIMAP_OPENED"}) do
            events:RegisterEvent(e)
        end
    elseif event == "TAXIMAP_OPENED" then
        -- The only moment the game tells us which flight paths you know.
        if ns.state.ready then
            ns.Flights.RecordOpenMap()
            loadFlightNetwork()
            ns.ScheduleRefresh(0.5)
        end
    elseif ns.state.ready then
        if event == "PLAYER_LEVEL_UP" or event == "QUEST_TURNED_IN" then
            -- What you can pick up has changed. Give Questie a moment to record it first.
            C_Timer.After(2, rebuildZoneSummary)
        end
        -- Questie updates its own quest data a moment after the game's events.
        ns.ScheduleRefresh(1.5)
    end
end)

---------------------------------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------------------------------

local function onOff(value) return value and "on" or "off" end

SLASH_PATHWISE1 = "/pathwise"
SLASH_PATHWISE2 = "/pw"
SlashCmdList.PATHWISE = function(msg)
    local cmd, arg = (msg or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
    local s = ns.settings
    if cmd == "" or cmd == "toggle" then
        if ns.UI then ns.UI.Toggle() end
    elseif cmd == "refresh" then
        ns.Refresh()
    elseif cmd == "depth" and tonumber(arg) then
        s.followUpDepth = math.max(0, math.min(3, tonumber(arg)))
        print("planning " .. s.followUpDepth .. " follow-up quest(s) ahead.")
        ns.Refresh()
    elseif cmd == "detour" and tonumber(arg) then
        s.maxDetour = math.max(100, tonumber(arg))
        print("suggesting quests costing up to " .. s.maxDetour .. " yards of extra travel.")
        ns.Refresh()
    elseif cmd == "dungeons" then
        s.includeDungeons = not s.includeDungeons
        print("dungeon quests in suggestions: " .. onOff(s.includeDungeons))
        rebuildZoneSummary()
        ns.Refresh()
    elseif cmd == "check" then
        if not ns.state.ready then print("not started yet.") return end
        local c = Source.PositionCheck()
        if not c then print("your position is unknown here.") return end
        local function f(v) return v and string.format("%.2f", v) or "?" end
        print(string.format("%s: area %d, map %s (game uses map %s)", Source.ZoneName(c.areaId), c.areaId,
            tostring(c.uiMapId), tostring(c.gameMap)))
        print("  game:     " .. f(c.gameX) .. ", " .. f(c.gameY))
        print("  pathwise: " .. f(c.pathwiseX) .. ", " .. f(c.pathwiseY))
        local stop = ns.state.plan and ns.state.plan.stops and ns.state.plan.stops[1]
        if stop then
            local x, y = Source.ToZone(stop.loc)
            print("  stop 1:   " .. Source.ZoneName(stop.loc.areaId) .. " " .. f(x) .. ", " .. f(y)
                .. " (compare with Questie's map icon)")
        end
    elseif cmd == "flights" then
        if arg == "forget" then
            ns.Flights.Forget()
            loadFlightNetwork()
            print("forgot your flight paths. Talk to a flight master to record them again.")
            ns.Refresh()
        else
            local known, maps = ns.Flights.Count()
            print(string.format("planning with %d flight path(s) you know on %d continent(s); ground speed %.1f yd/s.",
                known, maps, ns.Geo.groundSpeed))
            if known == 0 then print("  talk to any flight master once to record the paths you know.") end
        end
    elseif cmd == "reset" then
        s.point = nil
        if ns.UI then ns.UI.ResetPosition() end
    else
        print("commands:")
        print("  /pw  - show or hide the planner")
        print("  /pw refresh  - plan again now")
        print("  /pw depth 0-3  - follow-up quests to plan ahead (now " .. s.followUpDepth .. ")")
        print("  /pw detour <yards>  - most extra travel for a suggestion (now " .. s.maxDetour .. ")")
        print("  /pw dungeons  - include dungeon quests in suggestions (now " .. onOff(s.includeDungeons) .. ")")
        print("  /pw reset  - move the window back to its default spot")
        print("  /pw check  - compare your map position with Pathwise's zone mapping")
        print("  /pw flights  - flight paths Pathwise plans with (/pw flights forget to clear them)")
    end
end
