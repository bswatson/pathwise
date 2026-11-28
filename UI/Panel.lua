-- Pathwise: the planner window. Plain Blizzard frames, no libraries.
local _, ns = ...

local UI = {}
ns.UI = UI

local WIDTH, MAX_HEIGHT, ROW_HEIGHT = 420, 460, 15
local frame, scroll, content
local rows, used = {}, 0

local COLOR = {
    header = "ffd100", stop = "ffffff", turnin = "33ff99", objective = "ffd100", pickup = "88bbff",
    projected = "8c8c8c", note = "a0a0a0", warn = "ff8040", zone = "66ccff", flight = "e0c060", dungeon = "ff9966",
}
local function c(key, text) return "|cff" .. COLOR[key] .. text .. "|r" end

-- Costs are in ground yards (see Core/Geo.lua); show them as travel time at your ground speed.
local function duration(seconds)
    if seconds < 60 then return "<1 min" end
    local minutes = math.floor(seconds / 60 + 0.5)
    if minutes < 60 then return minutes .. " min" end
    return string.format("%d h %d min", math.floor(minutes / 60), minutes % 60)
end

local function thousands(n)
    local s = tostring(math.floor(n + 0.5))
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (out:gsub("^,", ""))
end

local function travelTime(d)
    if d >= ns.Geo.CROSS_CONTINENT_COST then return "another continent" end
    if d < 40 then return "here" end
    local seconds = d / ns.Geo.groundSpeed
    if seconds < 60 then return "<1 min" end
    return string.format("%d min", math.floor(seconds / 60 + 0.5))
end

---------------------------------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------------------------------

local function getRow()
    used = used + 1
    local row = rows[used]
    if not row then
        -- Secure buttons, so a right-click can /target a quest giver (addons may only target through
        -- a secure button the player clicks). Their attributes can't change in combat, which is why
        -- the window waits for combat to end before it redraws (see UI.Render).
        row = CreateFrame("Button", nil, content, "SecureActionButtonTemplate")
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row:SetHeight(ROW_HEIGHT)
        row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.text:SetPoint("LEFT")
        row.text:SetPoint("RIGHT")
        row.text:SetJustifyH("LEFT")
        row.text:SetWordWrap(false)
        row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        row:SetScript("OnEnter", function(self)
            if not self.tooltip then return end
            -- Open the tooltip on whichever side of the window has room, so it never goes off screen.
            local onRight = frame:GetCenter() > UIParent:GetWidth() / 2
            GameTooltip:SetOwner(frame, "ANCHOR_NONE")
            GameTooltip:ClearAllPoints()
            if onRight then
                GameTooltip:SetPoint("TOPRIGHT", self, "TOPLEFT", -16, 0)
            else
                GameTooltip:SetPoint("TOPLEFT", self, "TOPRIGHT", 34, 0)
            end
            for i, line in ipairs(self.tooltip) do
                if i == 1 then GameTooltip:SetText(line) else GameTooltip:AddLine(line, 1, 1, 1, true) end
            end
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        -- HookScript, not SetScript: the secure click handler (the right-click target) must stay.
        row:HookScript("OnClick", ns.Safe("click", function(self, button)
            if button ~= "RightButton" and self.onClick then self.onClick() end
        end))
        rows[used] = row
    end
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -(used - 1) * ROW_HEIGHT)
    row:SetPoint("RIGHT", content, "RIGHT")
    row.tooltip, row.onClick = nil, nil
    row:Show()
    return row
end

---@param target string? an NPC name: right-clicking the line targets them (when they are in range)
local function addLine(text, indent, tooltip, onClick, target)
    local row = getRow()
    row.text:SetPoint("LEFT", (indent or 0) * 12, 0)
    row.text:SetText(text)
    row.tooltip = tooltip
    row.onClick = onClick
    row:SetAttribute("type2", target and "macro" or nil)
    row:SetAttribute("macrotext2", target and ("/target " .. target) or nil)
    row:EnableMouse(tooltip ~= nil or onClick ~= nil or target ~= nil)
    return row
end

local function gap() addLine("") end

---------------------------------------------------------------------------------------------------
-- Rendering
---------------------------------------------------------------------------------------------------

---"Mirage Raceway, Thousand Needles (78, 77)": the local place name when Pathwise has learned it
---(see Data/Places.lua), the zone, and the coordinates.
local function placeText(loc)
    local zone = ns.Source.ZoneName(loc.areaId)
    local local_ = ns.Places and ns.Places.NameAt(loc)
    local name = (local_ and local_ ~= zone) and (local_ .. ", " .. zone) or zone
    local x, y = ns.Source.ToZone(loc)
    if x then return string.format("%s (%.0f, %.0f)", name, x, y), zone, x, y end
    return name, zone
end

---Guides you from stop `first` onward, on request (a click). Pathwise itself never draws arrows:
---Shortest Path Forever does the guiding when it is loaded, else TomTom gets a waypoint.
local function guideFrom(stops, first)
    local route = {}
    for i = first, math.min(#stops, ns.settings.maxStops) do
        local s = stops[i]
        if not s.map then break end
        local questIDs = {}
        for _, step in ipairs(s.steps) do questIDs[#questIDs + 1] = step.task.questId end
        route[#route + 1] = {map = s.map, x = s.x, y = s.y, title = "Pathwise stop " .. i, questIDs = questIDs}
    end
    return ns.Providers.Guide(route)
end

local function setWaypoint(loc, title)
    if TomTom and TomTom.AddWaypoint then
        local uiMapId = ns.Source.UiMapFor and ns.Source.UiMapFor(loc.areaId)
        local x, y = ns.Source.ToZone(loc)
        if uiMapId and x then
            TomTom:AddWaypoint(uiMapId, x / 100, y / 100, {title = title})
            return
        end
    end
    local text = placeText(loc)
    ns.Print(title .. " - " .. text)
end

---Opens the world map on a zone. Questie's own icons show where the quest's people and objectives are.
local function openMap(areaId)
    local uiMapId = areaId and ns.Source.UiMapFor(areaId)
    if not uiMapId or not WorldMapFrame then return end
    if not WorldMapFrame:IsShown() then
        if OpenWorldMap then OpenWorldMap(uiMapId) else ToggleWorldMap() end
    end
    WorldMapFrame:SetMapID(uiMapId)
end

---Selects a quest in the quest log, if it is in your log. Returns true when it was.
local function openQuestLog(questId)
    if not questId then return false end
    local index = GetQuestLogIndexByID and GetQuestLogIndexByID(questId)
    if not index or index == 0 or not QuestLogFrame then return false end
    if not QuestLogFrame:IsShown() then ShowUIPanel(QuestLogFrame) end
    if QuestLog_SetSelection then QuestLog_SetSelection(index) end
    if QuestLog_Update then QuestLog_Update() end
    return true
end

---Click on a quest: its quest log entry (when you have it), then the map where it happens.
local function showQuest(questId, areaId)
    openQuestLog(questId)
    openMap(areaId)
end
UI.ShowQuest = showQuest
UI.OpenMap = openMap

-- Marks for quests that get priority: attunement steps, new (Forever) content, gear upgrades.
local function marks(attunement, isNew, gear)
    return (attunement and c("dungeon", "* ") or "") .. (isNew and c("flight", "new ") or "")
        .. (gear and c("turnin", "+gear ") or "")
end

---Tooltip lines for a gear reward (see Rec.RewardValue).
local function gearLines(tip, gear)
    if not gear then return end
    if gear.percent then
        tip[#tip + 1] = c("turnin", string.format("Reward %s: %.0f%% upgrade for %s (Pawn)", gear.name, gear.percent * 100,
            gear.scale or "your build"))
    end
    if gear.pick then
        tip[#tip + 1] = c("turnin", string.format("Reward %s: a GearQuest pick for your %s", gear.name,
            tostring(gear.pick.slot or "gear"):lower()))
    end
end

---The headline: "Level 37 in about 1 h 10 min" and "Razorfen Downs (level 37) in about 1 h 10 min", at the
---XP rate of the current plan. The breakdown is in the tooltip.
local function xpLine(plan)
    local xp = plan.xp
    if not xp or xp.totalXP <= 0 then return end
    local nextLevel = (plan.level or 0) + 1
    local line = plan.nextLevelIn and string.format("Level %d in about %s", nextLevel, duration(plan.nextLevelIn))
        or string.format("Level %d: no XP rate yet", nextLevel)
    local d = plan.nextDungeon
    local dungeonText
    if d and d.inSeconds then
        dungeonText = string.format("%s (level %d) in about %s", d.name, d.minLevel, duration(d.inSeconds))
    end
    local target = plan.dungeonTarget
    local rate = plan.rate or {xpPerHour = xp.xpPerHour, source = "plan"}
    local tip = {
        rate.source == "recent"
            and string.format("At your pace: %s XP an hour over your last %d minutes of play", thousands(rate.xpPerHour), rate.minutes)
            or string.format("At this plan's pace: %s XP an hour (your own pace is used after 15 minutes of play; %d so far)",
                thousands(rate.xpPerHour), rate.minutes or 0),
        string.format("This plan: about %s XP in about %s", thousands(xp.totalXP), duration(xp.seconds)),
        string.format("Quest hand-ins: %s XP", thousands(xp.questXP)),
        string.format("Mobs for objectives: %s XP (about %d kills)", thousands(xp.mobXP), xp.kills),
    }
    if xp.restedBonus > 0 then tip[#tip + 1] = string.format("Rested bonus: %s XP", thousands(xp.restedBonus)) end
    local pace = xp.pace
    local perKill = pace and pace.secondsPerKill or ns.Recommender.SECONDS_PER_KILL
    tip[#tip + 1] = string.format("Time: about %s, travel plus %.0fs a kill and %ds a pickup or hand-in",
        duration(xp.seconds), perKill, ns.Recommender.SECONDS_PER_TALK)
    if pace then
        tip[#tip + 1] = c("note", string.format("Kill time from your last %d fights: %.0fs a kill (walking to the mob included), "
            .. "%s XP a kill, %s mob XP an hour.", pace.fights, pace.secondsPerKill, thousands(pace.xpPerKill),
            thousands(pace.mobXPPerHour)))
    else
        local _, seen = ns.Pace.Calibration()
        tip[#tip + 1] = c("note", string.format("Using %ds a kill until Pathwise has timed 5 of your fights (%d so far).",
            ns.Recommender.SECONDS_PER_KILL, seen or 0))
    end
    tip[#tip + 1] = string.format("%s XP to level %d", thousands(xp.toLevel), nextLevel)
    tip[#tip + 1] = c("note", "An estimate: drop rates and pull times vary, and extra mobs on the way add more.")
    tip[#tip + 1] = c("note", "Later levels use the original game's XP per level, scaled to yours.")
    addLine(c("turnin", line), 1, tip)
    if target then
        addLine(c("dungeon", "Run now: ") .. c("turnin", target.name) .. c("note", "  (in your plan)"), 1,
            {target.name, "A dungeon at your level: the plan picks up its quests and takes you to the entrance."})
    end
    if dungeonText then addLine(c("dungeon", "Next new dungeon: ") .. c("turnin", dungeonText), 1, tip) end
end

local function stepText(step)
    local t = step.task
    if t.kind == "dungeon" then
        local d = t.dungeon
        local n = #d.inLog + #d.available
        return c("dungeon", "Run " .. t.name) .. c("note", string.format(" (%d-%d)", d.minLevel or 0, d.maxLevel or 0))
            .. (n > 0 and c("turnin", string.format(" with %d quest%s", n, n == 1 and "" or "s")) or "")
    end
    local s = t.suggested
    local quest = marks(t.attunement, t.isNew, t.gear or (s and s.gear)) .. t.name
    -- Follow-ups of your quests read "next:", quests Pathwise adds for you read "new quest:".
    local prefix = s and c("pickup", "new quest: ") or (t.projected and c("projected", "next: ") or "")
    if t.kind == "turnin" then
        local verb = t.ready and c("turnin", "Hand in") or c("turnin", "Then hand in")
        local line = verb .. " " .. quest .. (t.who and c("note", " to ") .. c("stop", t.who) or "")
        if t.offRoute then line = line .. c("warn", " (" .. t.offRoute[1] .. " first)") end
        return prefix .. line
    elseif t.kind == "pickup" then
        local line = c("pickup", "Pick up") .. " " .. (s and string.format("[%d] ", s.level or 0) or "") .. quest
            .. (t.who and c("note", " from ") .. c("stop", t.who) or "")
        if s and s.dungeon then line = line .. c("dungeon", "  for " .. s.dungeon) end
        if t.leadsAway then line = line .. c("note", " - continues in " .. ns.Source.ZoneName(t.leadsTo)) end
        return prefix .. line
    else
        local line = c("objective", t.text or "Objective") .. (t.progress and (" " .. t.progress) or "")
        return prefix .. line
    end
end

---Why Pathwise added a quest to your plan (see Rec.Suggest).
local function suggestionLines(tip, s)
    tip[#tip + 1] = c("pickup", "Added to your plan: worth picking up on the way.")
    if s.giver then tip[#tip + 1] = "Given by " .. s.giver .. (s.areaId and (" in " .. ns.Source.ZoneName(s.areaId)) or "") end
    if s.attunement then tip[#tip + 1] = c("dungeon", "Next step toward " .. s.attunement .. ".") end
    if s.dungeon then tip[#tip + 1] = c("dungeon", "A " .. s.dungeon .. " quest: pick it up now, do it in the run.") end
    if s.isNew then tip[#tip + 1] = c("flight", "New in WoW Forever: ranked higher.") end
    if s.xp and s.xp > 0 then tip[#tip + 1] = string.format("About %d XP", s.xp) end
    if s.gear then tip[#tip + 1] = c("turnin", "Ranked higher for its gear reward.") end
    if s.startDistance then tip[#tip + 1] = "Extra travel it adds: about " .. travelTime(s.detour) end
end

local function stepTooltip(step)
    local t = step.task
    local tip = {t.name}
    if t.kind == "dungeon" then
        tip[#tip + 1] = "The dungeon at your level to run next: its quests are picked up on the way here."
        for _, q in ipairs(t.dungeon.inLog) do tip[#tip + 1] = c("turnin", "In your log: ") .. string.format("[%d] %s", q.level, q.name) end
        for _, q in ipairs(t.dungeon.available) do tip[#tip + 1] = c("pickup", "Picked up on the way: ") .. string.format("[%d] %s", q.level, q.name) end
        if t.dungeon.lastChance then tip[#tip + 1] = c("warn", "You're at the top of its level range: run it soon.") end
        tip[#tip + 1] = "Find a group when you're close. Click to open the map at the entrance."
        return tip
    end
    if t.kind == "turnin" then
        tip[#tip + 1] = (t.ready and "Ready to hand in" or "Hand in after the objectives") .. (t.who and (" to " .. t.who) or "")
        for _, need in ipairs(t.offRoute or {}) do tip[#tip + 1] = c("warn", "Before that: " .. need) end
    elseif t.kind == "pickup" and not t.suggested then
        tip[#tip + 1] = "Follow-up of " .. (t.from or "a quest in your log") .. (t.who and (", from " .. t.who) or "")
        tip[#tip + 1] = "Not in your log yet: planned so you don't have to come back later."
    elseif t.kind == "pickup" then
        tip[#tip + 1] = "Pick it up" .. (t.who and (" from " .. t.who) or "")
    else
        tip[#tip + 1] = (t.text or "Objective") .. (t.progress and (" (" .. t.progress .. ")") or "")
        if t.projected and not t.suggested then tip[#tip + 1] = "Part of a follow-up quest you will be offered." end
    end
    if t.attunement then tip[#tip + 1] = c("dungeon", "Step toward " .. t.attunement .. ".") end
    if t.isNew then tip[#tip + 1] = c("flight", "New in WoW Forever.") end
    if (t.kind == "pickup" or t.kind == "turnin") and t.who then
        tip[#tip + 1] = c("note", "Right-click to target " .. t.who .. " when they're nearby.")
    end
    gearLines(tip, t.gear or (t.suggested and t.suggested.gear))
    if t.suggested then suggestionLines(tip, t.suggested) end
    tip[#tip + 1] = t.projected and "Click to show it on the map." or "Click to open it in your quest log and on the map."
    return tip
end

local pendingPlan

function UI.Render(plan)
    if not frame then return end
    if InCombatLockdown and InCombatLockdown() then
        -- Secure rows can't be changed in combat: show this plan once the fight is over.
        pendingPlan = plan
        return
    end
    pendingPlan = nil
    for i = 1, used do rows[i]:Hide() end
    used = 0

    if plan.error then
        addLine(c("warn", plan.error))
    else
        -- Plan
        local stops = plan.stops
        if #stops == 0 then
            addLine(c("header", "Your plan"))
            addLine(c("note", "Nothing left to do nearby in your quest log."), 1)
        else
            addLine(c("header", "Your plan") .. c("note", string.format("  (%d stops)", #stops)))
            xpLine(plan)
        end
        for i = 1, math.min(#stops, ns.settings.maxStops) do
            local stop = stops[i]
            local place = placeText(stop.loc)
            -- Shortest Path Forever's time (every way of travelling) when there is one, else Pathwise's own.
            local legTime = stop.eta and (stop.eta < 60 and "<1 min" or string.format("%d min", math.floor(stop.eta / 60 + 0.5)))
                or travelTime(stop.travel)
            local tip = {place, "Travel from the previous stop: " .. legTime}
            if ns.Providers.HasTravel() then
                tip[#tip + 1] = "Click to be guided from here through the rest of the plan (Shortest Path Forever)."
            elseif TomTom then
                tip[#tip + 1] = "Click to set a TomTom waypoint."
            else
                tip[#tip + 1] = "Click to print the coordinates."
            end
            if stop.flight and not stop.eta then
                tip[#tip + 1] = "Quickest by flight path: " .. stop.flight.from.name .. " to " .. stop.flight.to.name .. "."
            end
            addLine(c("stop", i .. ". " .. place) .. c("note", "  " .. legTime), 0, tip, function()
                if guideFrom(stops, i) then return end
                setWaypoint(stop.loc, "Pathwise stop " .. i)
            end)
            if stop.flight and not stop.eta then
                addLine(c("flight", "Fly " .. stop.flight.from.name .. " to " .. stop.flight.to.name), 1, tip)
            end
            for _, step in ipairs(stop.steps) do
                local questId, areaId = step.task.questId, stop.loc.areaId
                local t = step.task
                local npc = (t.kind == "pickup" or t.kind == "turnin") and t.who or nil
                addLine(stepText(step), 1, stepTooltip(step), function() showQuest(questId, areaId) end, npc)
            end
        end
        if #stops > ns.settings.maxStops then
            addLine(c("note", string.format("... and %d more stops", #stops - ns.settings.maxStops)), 1)
        end
        if #plan.elsewhere > 0 then
            local zones, seen = {}, {}
            for _, stop in ipairs(plan.elsewhere) do
                local z = ns.Source.ZoneName(stop.loc.areaId)
                if not seen[z] then seen[z] = true; zones[#zones + 1] = z end
            end
            addLine(c("note", "On another continent: " .. table.concat(zones, ", ")), 1)
        end
        local info = plan.info
        if #info.unlocated > 0 then
            local tip = {"No location data"}
            for _, u in ipairs(info.unlocated) do tip[#tip + 1] = u.quest.name .. ": " .. (u.objective.text or "?") end
            addLine(c("note", #info.unlocated .. " objective(s) with no known location"), 1, tip)
        end
        if #info.failed > 0 then
            local tip = {"Failed quests"}
            for _, q in ipairs(info.failed) do tip[#tip + 1] = q.name end
            addLine(c("warn", #info.failed .. " failed quest(s) - abandon and pick up again"), 1, tip)
        end

        -- Quests in your log you can't finish yet: kept off the route, with the reason.
        if info.notNow and #info.notNow > 0 then
            gap()
            addLine(c("header", "Not now") .. c("note", "  (in your log, not planned)"))
            local label = {hard = "too hard", skill = "needs a gathering skill", group = "needs a group",
                unknown = "can't get what it needs"}
            for _, n in ipairs(info.notNow) do
                local q = n.quest
                local tip = {string.format("[%d] %s", q.level or 0, q.name), "Left out of the plan: " .. label[n.status] .. "."}
                for _, r in ipairs(n.reasons) do tip[#tip + 1] = c("warn", r) end
                tip[#tip + 1] = "It comes back once you can do it. Click to open it in your quest log."
                local questId = q.questId
                addLine(string.format("[%d] %s", q.level or 0, q.name) .. c("warn", "  " .. (n.reasons[1] or label[n.status])), 1, tip,
                    function() showQuest(questId) end)
            end
        end

        -- Quests worth picking up are woven into the stops above (marked "new quest").
        if not ns.Recommender.zoneIndex then
            addLine(c("note", "Reading the quest database: quests worth picking up will join the plan shortly."), 1)
        end

        -- Attunements and dungeon keys
        local att = plan.attunements
        if att and #att > 0 then
            gap()
            addLine(c("header", "Attunements and keys"))
            for _, a in ipairs(att) do
                local tip = {a.name .. (a.unlocks ~= "attunement" and (" (" .. a.unlocks .. ")") or " attunement")}
                if a.complete then
                    addLine(c("dungeon", a.name) .. c("note", "  done"), 1, tip)
                else
                    tip[#tip + 1] = string.format("%d of %d quests in the chain done", a.done, a.total)
                    addLine(c("dungeon", a.name) .. c("note", string.format("  %d/%d", a.done, a.total)), 1, tip)
                    for i, step in ipairs(a.next) do
                        if i > 2 then
                            addLine(c("note", string.format("... and %d more you can do now", #a.next - 2)), 2)
                            break
                        end
                        local what
                        if step.state == "log" then
                            what = c("turnin", "in your log")
                        elseif step.state == "available" then
                            what = c("pickup", "pick up") .. c("note", step.giverArea and (" in " .. ns.Source.ZoneName(step.giverArea)) or "")
                        elseif step.req and plan.level and step.req > plan.level then
                            what = c("warn", "needs level " .. step.req)
                        else
                            what = c("warn", "locked")
                        end
                        local stepTip = {string.format("[%d] %s", step.level, step.name), "Part of the " .. a.name .. " chain."}
                        if step.giver then stepTip[#stepTip + 1] = "From " .. step.giver .. (step.giverArea and (" in " .. ns.Source.ZoneName(step.giverArea)) or "") end
                        stepTip[#stepTip + 1] = "Click to show it on the map."
                        local questId, areaId = step.questId, step.giverArea
                        addLine(string.format("[%d] %s", step.level, step.name) .. "  " .. what, 2, stepTip,
                            function() showQuest(questId, areaId) end)
                    end
                end
            end
        end

        -- Dungeons
        local dungeons = plan.dungeons
        if dungeons then
            gap()
            addLine(c("header", "Dungeons for your level"))
            if #dungeons == 0 then addLine(c("note", "None right now."), 1) end
            for _, d in ipairs(dungeons) do
                local range = d.minLevel == d.maxLevel and tostring(d.minLevel) or (d.minLevel .. "-" .. d.maxLevel)
                local parts = {}
                if #d.inLog > 0 then parts[#parts + 1] = #d.inLog .. " in log" end
                if #d.available > 0 then parts[#parts + 1] = #d.available .. " to pick up" end
                if #parts == 0 then parts[1] = d.done > 0 and "quests done" or "no quests for you" end
                local line = c("dungeon", d.name) .. c("note", "  " .. range .. ", " .. table.concat(parts, ", "))
                if d.lastChance then line = line .. c("warn", "  last chance") end
                local tip = {d.name .. " (quests level " .. range .. ")"}
                if d.entranceAreaId then tip[#tip + 1] = "Entrance in " .. ns.Source.ZoneName(d.entranceAreaId) end
                if d.lastChance then tip[#tip + 1] = "You are at the top of its level range: run it soon." end
                for _, q in ipairs(d.inLog) do
                    tip[#tip + 1] = c("turnin", "In your log: ") .. string.format("[%d] %s", q.level, q.name)
                end
                for _, q in ipairs(d.available) do
                    tip[#tip + 1] = c("pickup", "Pick up: ") .. string.format("[%d] %s", q.level, q.name)
                        .. c("note", " from " .. (q.giver or "?") .. (q.giverArea and (" in " .. ns.Source.ZoneName(q.giverArea)) or ""))
                end
                if d.done > 0 then tip[#tip + 1] = c("note", d.done .. " of its quests done already") end
                tip[#tip + 1] = "Click to open the map at its entrance."
                local entrance = d.entranceAreaId
                addLine(line, 1, tip, function() openMap(entrance) end)
            end
        end

        -- Zones
        local z = plan.zones
        if z then
            gap()
            if z.moveOn then
                addLine(c("header", "Time to move on"))
                addLine(c("note", string.format("%s has %d quest(s) left for you to pick up.", z.current.name, z.current.count)), 1)
            else
                addLine(c("header", "Where next") .. c("note", string.format("  (%s: %d left to pick up)", z.current.name, z.current.count)))
            end
            for _, best in ipairs(z.best) do
                local range = best.minLevel == best.maxLevel and tostring(best.minLevel) or (best.minLevel .. "-" .. best.maxLevel)
                local line = c("zone", best.name) .. c("note", string.format("  %d quests, level %s", best.count, range))
                if best.newCount and best.newCount > 0 then line = line .. c("flight", string.format(", %d new", best.newCount)) end
                if best.onRoute then line = line .. c("note", ", on your route") end
                if best.otherContinent then line = line .. c("note", ", other continent") end
                local areaId = best.areaId
                addLine(line, 1, {best.name, best.count .. " quests you can pick up", "Quest levels " .. range,
                    "Click to open its map."}, function() openMap(areaId) end)
            end
        elseif ns.Recommender.zoneIndex then
            gap()
            addLine(c("note", "Counting quests per zone..."))
        end
    end

    local height = used * ROW_HEIGHT
    content:SetHeight(math.max(height, 1))
    frame:SetHeight(math.min(MAX_HEIGHT, height + 44))
end

---------------------------------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------------------------------

function UI.ResetPosition()
    if not frame then return end
    frame:ClearAllPoints()
    frame:SetPoint("RIGHT", UIParent, "RIGHT", -60, 60)
end

function UI.Create()
    if frame then return end
    frame = CreateFrame("Frame", "PathwiseFrame", UIParent, "BackdropTemplate")
    frame:RegisterEvent("PLAYER_REGEN_ENABLED")
    frame:SetScript("OnEvent", function()
        if pendingPlan then UI.Render(pendingPlan) end
    end)
    frame:SetSize(WIDTH, 200)
    frame:SetFrameStrata("MEDIUM")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint()
        ns.settings.point = {point, relPoint, x, y}
    end)
    frame:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 14,
        insets = {left = 3, right = 3, top = 3, bottom = 3},
    })
    frame:SetBackdropColor(0.05, 0.05, 0.08, 0.85)
    frame:SetBackdropBorderColor(0.4, 0.4, 0.45, 1)

    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", 10, -9)
    title:SetText("Pathwise")

    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", 2, 2)
    close:SetScript("OnClick", function() UI.Toggle(false) end)

    local refresh = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    refresh:SetSize(64, 18)
    refresh:SetPoint("RIGHT", close, "LEFT", -2, 0)
    refresh:SetText("Refresh")
    refresh:SetScript("OnClick", function() ns.Refresh() end)

    local dungeons = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    dungeons:SetSize(74, 18)
    dungeons:SetPoint("RIGHT", refresh, "LEFT", -2, 0)
    dungeons:SetText("Dungeons")
    dungeons:SetScript("OnClick", function() if ns.DungeonsUI then ns.DungeonsUI.Toggle() end end)

    scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 10, -30)
    scroll:SetPoint("BOTTOMRIGHT", -28, 10)
    content = CreateFrame("Frame", nil, scroll)
    content:SetSize(WIDTH - 40, 1)
    scroll:SetScrollChild(content)

    local p = ns.settings.point
    if p then
        frame:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    else
        UI.ResetPosition()
    end
    frame:SetShown(ns.settings.shown)
end

function UI.Toggle(show)
    if not frame then
        ns.Print("still waiting for Questie to load.")
        return
    end
    if InCombatLockdown and InCombatLockdown() then
        ns.Print("the window can't open or close during combat (it holds target buttons). Try again after the fight.")
        return
    end
    if show == nil then show = not frame:IsShown() end
    ns.settings.shown = show
    frame:SetShown(show)
    if show then ns.Refresh() end
end
