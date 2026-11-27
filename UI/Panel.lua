-- Pathwise: the planner window. Plain Blizzard frames, no libraries.
local _, ns = ...

local UI = {}
ns.UI = UI

local WIDTH, MAX_HEIGHT, ROW_HEIGHT = 360, 460, 15
local frame, scroll, content
local rows, used = {}, 0

local COLOR = {
    header = "ffd100", stop = "ffffff", turnin = "33ff99", objective = "ffd100", pickup = "88bbff",
    projected = "8c8c8c", note = "a0a0a0", warn = "ff8040", zone = "66ccff",
}
local function c(key, text) return "|cff" .. COLOR[key] .. text .. "|r" end

local function yards(d)
    if d >= ns.Geo.CROSS_CONTINENT_COST then return "another continent" end
    if d < 40 then return "here" end
    return string.format("%d yd", math.floor(d / 10 + 0.5) * 10)
end

---------------------------------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------------------------------

local function getRow()
    used = used + 1
    local row = rows[used]
    if not row then
        row = CreateFrame("Button", nil, content)
        row:SetHeight(ROW_HEIGHT)
        row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.text:SetPoint("LEFT")
        row.text:SetPoint("RIGHT")
        row.text:SetJustifyH("LEFT")
        row.text:SetWordWrap(false)
        row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        row:SetScript("OnEnter", function(self)
            if not self.tooltip then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            for i, line in ipairs(self.tooltip) do
                if i == 1 then GameTooltip:SetText(line) else GameTooltip:AddLine(line, 1, 1, 1, true) end
            end
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        row:SetScript("OnClick", function(self) if self.onClick then self.onClick() end end)
        rows[used] = row
    end
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -(used - 1) * ROW_HEIGHT)
    row:SetPoint("RIGHT", content, "RIGHT")
    row.tooltip, row.onClick = nil, nil
    row:Show()
    return row
end

local function addLine(text, indent, tooltip, onClick)
    local row = getRow()
    row.text:SetPoint("LEFT", (indent or 0) * 12, 0)
    row.text:SetText(text)
    row.tooltip = tooltip
    row.onClick = onClick
    row:EnableMouse(tooltip ~= nil or onClick ~= nil)
    return row
end

local function gap() addLine("") end

---------------------------------------------------------------------------------------------------
-- Rendering
---------------------------------------------------------------------------------------------------

local function placeText(loc)
    local zone = ns.Source.ZoneName(loc.areaId)
    local x, y = ns.Source.ToZone(loc)
    if x then return string.format("%s (%.0f, %.0f)", zone, x, y), zone, x, y end
    return zone, zone
end

local function setWaypoint(loc, title)
    -- Only on request (a click). Pathwise itself never draws arrows.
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

local function stepText(step)
    local t = step.task
    local quest = t.name
    if t.kind == "turnin" then
        local verb = t.ready and c("turnin", "Hand in") or c("turnin", "Then hand in")
        local line = verb .. " " .. quest
        if t.projected then line = c("projected", "next: ") .. line end
        return line
    elseif t.kind == "pickup" then
        local line = c("pickup", "Pick up") .. " " .. quest
        if t.leadsAway then line = line .. c("note", " - continues in " .. ns.Source.ZoneName(t.leadsTo)) end
        return c("projected", "next: ") .. line
    else
        local line = c("objective", t.text or "Objective") .. (t.progress and (" " .. t.progress) or "")
        if t.projected then line = c("projected", "next: ") .. line end
        return line
    end
end

local function stepTooltip(step)
    local t = step.task
    local tip = {t.name}
    if t.kind == "turnin" then
        tip[#tip + 1] = (t.ready and "Ready to hand in" or "Hand in after the objectives") .. (t.who and (" to " .. t.who) or "")
    elseif t.kind == "pickup" then
        tip[#tip + 1] = "Follow-up of " .. (t.from or "a quest in your log") .. (t.who and (", from " .. t.who) or "")
        tip[#tip + 1] = "Not in your log yet: planned so you don't have to come back later."
    else
        tip[#tip + 1] = (t.text or "Objective") .. (t.progress and (" (" .. t.progress .. ")") or "")
        if t.projected then tip[#tip + 1] = "Part of a follow-up quest you will be offered." end
    end
    return tip
end

function UI.Render(plan)
    if not frame then return end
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
            addLine(c("header", "Your plan") .. c("note", string.format("  (%d stops, about %s)", #stops, yards(plan.travel))))
        end
        for i = 1, math.min(#stops, ns.settings.maxStops) do
            local stop = stops[i]
            local place = placeText(stop.loc)
            local tip = {place, "Travel from the previous stop: " .. yards(stop.travel)}
            if TomTom then tip[#tip + 1] = "Click to set a TomTom waypoint." else tip[#tip + 1] = "Click to print the coordinates." end
            addLine(c("stop", i .. ". " .. place) .. c("note", "  " .. yards(stop.travel)), 0, tip, function()
                setWaypoint(stop.loc, "Pathwise stop " .. i)
            end)
            for _, step in ipairs(stop.steps) do
                addLine(stepText(step), 1, stepTooltip(step))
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

        -- Suggestions
        gap()
        addLine(c("header", "Worth picking up on the way"))
        local sugg = plan.suggestions or {}
        if not ns.Recommender.zoneIndex then
            addLine(c("note", "Reading the quest database..."), 1)
        elseif #sugg == 0 then
            addLine(c("note", "Nothing that fits your route."), 1)
        end
        for _, s in ipairs(sugg) do
            local where
            if s.startAnchor and s.startAnchor.stop then
                where = "giver at stop " .. s.startAnchor.stop
            else
                where = "giver " .. yards(s.startDistance) .. " away"
            end
            local tip = {
                string.format("[%d] %s", s.level, s.name),
                "Given by " .. (s.giver or "?") .. " in " .. ns.Source.ZoneName(s.areaId),
                "Extra travel if you add it: about " .. yards(s.detour),
            }
            if s.objAnchor and s.objAnchor.stop then tip[#tip + 1] = "Its objectives are near stop " .. s.objAnchor.stop .. "." end
            addLine(string.format("[%d] %s", s.level, s.name) .. c("note", "  " .. where .. ", +" .. yards(s.detour)), 1, tip)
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
                if best.otherContinent then line = line .. c("note", ", other continent") end
                addLine(line, 1, {best.name, best.count .. " quests you can pick up", "Quest levels " .. range})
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
    if show == nil then show = not frame:IsShown() end
    ns.settings.shown = show
    frame:SetShown(show)
    if show then ns.Refresh() end
end
