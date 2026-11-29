-- Pathwise: /pw debug. Everything behind the current plan, as plain text to copy and paste: where you
-- are, the settings, every stop in order with why each step is there, every quest that was weighed as
-- a suggestion (kept or cut, with its numbers), and every other quest nearby with the reason it wasn't
-- weighed at all.
local _, ns = ...

local Debug = {}
ns.Debug = Debug

local MAX_NEARBY = 80 -- quests listed in "not considered"

local function yd(v) return v and string.format("%.0f", v) or "-" end

local function place(loc)
    if not loc then return "?" end
    local Source = ns.Source
    local x, y = Source.ToZone(loc)
    local zone = loc.areaId and Source.ZoneName(loc.areaId) or ("inst " .. tostring(loc.inst))
    if x then return string.format("%s (%.1f, %.1f)", tostring(zone), x, y) end
    return string.format("%s [world %.0f, %.0f, %s]", tostring(zone), loc.x or 0, loc.y or 0, tostring(loc.inst))
end

local SETTINGS = {"maxStops", "maxSuggestions", "maxDetour", "maxLevelAbove", "followUpDepth", "followUpRange",
    "stopRadius", "onTheWay", "lowLevelMaxDetour", "lowLevelMaxSeconds", "questLogSize", "questLogSpare", "maxLater",
    "laterPickupRange", "includeDungeons", "includePvP", "allowGroup", "replanDistance", "xpTravelSlack",
    "learnFlightPaths", "flightPathDetour", "tomtom", "preferNewContent", "preferGear"}

local function stepText(step)
    local t = step.task
    local bits = {t.kind, tostring(t.name), "[" .. tostring(t.questId) .. "]"}
    if t.text then bits[#bits + 1] = '"' .. t.text .. '"' end
    if t.projected then bits[#bits + 1] = "(not in log yet)" end
    if t.pickupOnly then bits[#bits + 1] = "(pickup only)" end
    if t.ready then bits[#bits + 1] = "(complete)" end
    if t.from then bits[#bits + 1] = "(follow-up of " .. tostring(t.from) .. ")" end
    if t.unlockedAt then bits[#bits + 1] = "(once you're level " .. t.unlockedAt .. ")" end
    if t.source then bits[#bits + 1] = "(" .. t.source .. (t.times and (", x" .. t.times) or "") .. ")" end
    if t.candidates then bits[#bits + 1] = "{" .. #t.candidates .. " places}" end
    if t.offRoute then bits[#bits + 1] = "{off route: " .. table.concat(t.offRoute, "; ") .. "}" end
    if t.leadsAway then bits[#bits + 1] = "{leads away}" end
    return table.concat(bits, " ")
end

---The whole picture, as text.
function Debug.Text(plan)
    local Rec, Source, s = ns.Recommender, ns.Source, ns.settings
    local out = {}
    local function add(line) out[#out + 1] = line end
    add("Pathwise debug " .. (date and date("%Y-%m-%d %H:%M:%S") or ""))
    if not plan then add("No plan yet."); return table.concat(out, "\n") end
    if plan.error then add("Plan error: " .. plan.error) end
    local here = Source.PlayerPosition()
    if here then here.areaId = Source.CurrentAreaId() end
    add(string.format("Level %s. You: %s. Planned from: %s.", tostring(plan.level), place(here), place(plan.player)))
    local trip = ns.Transit and ns.Transit.Trip()
    if trip then add("On a " .. trip.kind .. " to " .. tostring(trip.name)) end
    add(string.format("Ground speed %.1f yd/s. Flight paths known: %d.", ns.Geo.groundSpeed or 0,
        ns.Flights and ns.Flights.Count() or 0))
    local sets = {}
    for _, k in ipairs(SETTINGS) do sets[#sets + 1] = k .. "=" .. tostring(s[k]) end
    add("Settings: " .. table.concat(sets, ", "))
    if plan.dungeonTarget then add("Dungeon target: " .. tostring(plan.dungeonTarget.name)) end
    if plan.phases then
        local ph = {}
        for _, p in ipairs(plan.phases) do ph[#ph + 1] = string.format("%s %.0fms", p.name, p.ms or 0) end
        add("Timing: " .. table.concat(ph, ", "))
    end

    local x = plan.xp
    if x then
        add(string.format("XP: %d from hand-ins + %d from kills (+%d rested) = %d in about %s, %d an hour; ends at level %s.",
            x.questXP or 0, x.mobXP or 0, x.restedBonus or 0, x.totalXP or 0,
            string.format("%.0f min", (x.seconds or 0) / 60), x.xpPerHour or 0, tostring(x.endLevel)))
    end
    add("")
    add("== Route (" .. #(plan.stops or {}) .. " stops; Shortest Path Forever times the first " .. tostring(s.maxStops) .. ")")
    for i, stop in ipairs(plan.stops or {}) do
        local flight = stop.flight and string.format(" by flight %s -> %s", tostring(stop.flight.from.name),
            tostring(stop.flight.to.name)) or ""
        add(string.format("%d. %s, %s yd from the last stop%s%s", i, place(stop.loc), yd(stop.travel), flight,
            stop.eta and string.format(", %.0f s by Shortest Path Forever", stop.eta) or ""))
        for _, step in ipairs(stop.steps) do add("     " .. stepText(step)) end
        for _, u in ipairs(plan.xp and plan.xp.levelUps or {}) do
            if u.stop == i then add("     >> level " .. u.level .. " here") end
        end
    end

    local info = plan.info or {}
    local function list(title, items, fmt)
        if not items or #items == 0 then return end
        add("")
        add("== " .. title)
        for _, item in ipairs(items) do add("  " .. fmt(item)) end
    end
    list("Not now (in your log, not routed)", info.notNow, function(n)
        return string.format("%s [%s] %s: %s", tostring(n.quest.name), tostring(n.quest.questId), tostring(n.status),
            table.concat(n.reasons or {}, "; "))
    end)
    list("Abandon suggestions", info.abandon, function(q)
        return string.format("%s [%s] level %s", tostring(q.name), tostring(q.questId), tostring(q.level))
    end)
    list("No hand-in known", info.noFinisher, function(q)
        return string.format("%s [%s]", tostring(q.name), tostring(q.questId))
    end)

    -- Every quest weighed as a suggestion, kept or not, with the numbers it was ranked by.
    local weighed = Rec.lastSuggestions or {}
    local seen = {}
    add("")
    add(string.format("Quest log: %d of %s quests (room for %s more).", #(plan.log or {}), tostring(plan.questLogMax or "unknown"),
        plan.questLogMax and tostring(plan.questLogRoom) or "any number"))
    add(string.format("At its fullest along this route your log holds %d (the most Pathwise plans for is %s).",
        Rec.LogPeak(plan), plan.questLogMax and tostring(plan.questLogMax - (s.questLogSpare or 2)) or "unknown"))
    add("== Suggestions weighed (" .. #weighed .. "), best first. detour = extra yd: giver + objectives + hand-in")
    for _, x in ipairs(weighed) do
        seen[x.questId] = true
        local why = x.unknownGiver and "CUT (giver's place unknown)"
            or x.logFull and "CUT (log too full along the route)"
            or x.cut and ((plan.questLogRoom or 1) <= 0 and "CUT (log full)" or "CUT (slots)") or "KEPT"
        local tags = {}
        if x.onTheWay then tags[#tags + 1] = "on the way" end
        if x.secondRound then tags[#tags + 1] = "second pass" end
        if x.later then tags[#tags + 1] = "for later, at " .. tostring(x.readyAt) end
        if x.attunement then tags[#tags + 1] = "attunement: " .. tostring(x.attunement) end
        if x.dungeon then tags[#tags + 1] = "dungeon: " .. tostring(x.dungeon) end
        if x.isNew then tags[#tags + 1] = "new content" end
        if x.gear then tags[#tags + 1] = string.format("gear +%.0f%%", (x.gear.value or 0) * 100) end
        add(string.format("  %s %s [%d] lvl %s, %s XP, score %.0f, detour %s (giver %s from %s, objectives %s from %s, hand-in %s)%s",
            why, tostring(x.name), x.questId, tostring(x.level), tostring(x.xp), x.score or 0, yd(x.detour),
            yd(x.startDistance), x.startAnchor and x.startAnchor.label or "?", yd(x.objectiveDistance),
            x.objAnchor and x.objAnchor.label or "giver", yd(x.finishDistance),
            #tags > 0 and (" [" .. table.concat(tags, ", ") .. "]") or ""))
    end

    -- Every other quest given out in the zones the route visits, with why it wasn't weighed.
    local zones = {}
    local current = Source.CurrentAreaId()
    if current then zones[current] = true end
    for _, stop in ipairs(plan.stops or {}) do
        if stop.loc.areaId then zones[stop.loc.areaId] = true end
    end
    local inLog = {}
    for _, q in ipairs(plan.log or {}) do inLog[q.questId] = true end
    local level = plan.level or 1
    local rows = {}
    for area in pairs(zones) do
        for _, questId in ipairs(Rec.zoneIndex and Rec.zoneIndex[area] or {}) do
            if not seen[questId] and not inLog[questId] and not Source.IsCompleted(questId) then
                local qLevel, req = Source.QuestLevels(questId)
                -- Quests far outside your range aren't worth listing.
                if req <= level + 2 and qLevel >= level - 8 then
                    seen[questId] = true
                    local lines = Rec.Explain(questId, plan, s)
                    rows[#rows + 1] = {qLevel = qLevel, text = string.format("  %s [%d] lvl %d (from %d) in %s: %s",
                        tostring(Source.QuestName(questId)), questId, qLevel, req, tostring(Source.ZoneName(area)),
                        (lines[#lines] or ""):gsub("^Not suggested: ", ""))}
                end
            end
        end
    end
    table.sort(rows, function(a, b) return a.qLevel > b.qLevel end)
    add("")
    add(string.format("== Other quests near your route, not weighed (%d)", #rows))
    for i = 1, math.min(#rows, MAX_NEARBY) do add(rows[i].text) end
    if #rows > MAX_NEARBY then add(string.format("  ...and %d more", #rows - MAX_NEARBY)) end

    -- Flight masters on this continent: known or not, and what learning each would cost.
    if Source.FlightMasters and plan.route then
        add("")
        add(string.format("== Flight masters on this continent (learn on the way: %s, up to %s yd extra)",
            s.learnFlightPaths and "on" or "off", tostring(s.flightPathDetour)))
        for _, fm in ipairs(Source.FlightMasters()) do
            if plan.player and fm.loc.inst == plan.player.inst then
                local known = ns.Flights.Knows(fm.loc)
                local _, cost = Rec.InsertionCost(plan.player, plan.route, fm.loc)
                local loc = {x = fm.loc.x, y = fm.loc.y, inst = fm.loc.inst, areaId = fm.loc.areaId}
                add(string.format("  %s at %s: %s, %s yd extra", fm.name, place(loc),
                    known == true and "known" or known == false and "not known" or "can't tell",
                    yd(cost)))
            end
        end
    end

    add("")
    add("== Quest log (" .. #(plan.log or {}) .. ")")
    for _, q in ipairs(plan.log or {}) do
        add(string.format("  %s [%s] lvl %s%s", tostring(q.name), tostring(q.questId), tostring(q.level),
            q.complete == 1 and " (complete)" or (q.complete == -1 and " (failed)" or "")))
    end
    return table.concat(out, "\n")
end

function Debug.Show()
    ns.ShowCopyWindow("Pathwise debug", Debug.Text(ns.state.plan))
end
