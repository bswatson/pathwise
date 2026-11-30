-- Pathwise: the window. One frame built on Blizzard's own templates (the quest log and Dungeon Journal
-- style: stone border, portrait, title, inset), with three tabs: Plan, Dungeons and Attunements.
-- Rows use the game's fonts, the ! and ? quest icons, quest difficulty colours and status bars.
--
-- The rows are secure buttons so a right-click can /target a quest giver, which means the window can't
-- be redrawn, opened or closed during combat; it catches up as soon as the fight ends.
local _, ns = ...

local UI = {}
ns.UI = UI

local WIDTH, HEIGHT = 400, 560
local ROW = 16
local frame, scroll, content
local rows, used, y = {}, 0, 0
local currentTab = "plan"
local lastPlan, pendingPlan

local ICON = {
    pickup = "Interface\\GossipFrame\\AvailableQuestIcon",
    turnin = "Interface\\GossipFrame\\ActiveQuestIcon",
    objective = "Interface\\QuestFrame\\UI-Quest-BulletPoint",
    flight = "Interface\\TaxiFrame\\UI-Taxi-Icon-Green",
    dungeon = "Interface\\Icons\\Ability_Warrior_DefensiveStance",
    raid = "Interface\\Icons\\INV_Misc_Head_Dragon_01",
    zone = "Interface\\Icons\\INV_Misc_Map_01",
    plus = "Interface\\Buttons\\UI-PlusButton-Up",
    minus = "Interface\\Buttons\\UI-MinusButton-Up",
}

-- Yellow, orange and red mean a quest's difficulty in WoW (the quest log's colours, see questColor),
-- so they're kept for that: headings and places are neutral, labels blue, dungeon and attunement tags
-- purple, problems red, good things green.
local COLOR = {
    head = "ffffff", place = "e6dcc8", white = "ffffff", grey = "9d9d9d", dim = "808080", green = "40c040",
    blue = "69ccf0", label = "69ccf0", tag = "c69bff", warn = "ff5a5a", new = "7fff7f", gear = "a8d8ff",
}
local function c(key, text) return "|cff" .. (COLOR[key] or key) .. text .. "|r" end

---------------------------------------------------------------------------------------------------
-- Formatting
---------------------------------------------------------------------------------------------------

local function duration(seconds)
    if not seconds then return "?" end
    if seconds < 60 then return "<1 min" end
    local minutes = math.floor(seconds / 60 + 0.5)
    if minutes < 60 then return minutes .. " min" end
    return string.format("%d h %d min", math.floor(minutes / 60), minutes % 60)
end

local function thousands(n)
    local s = tostring(math.floor((n or 0) + 0.5))
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (out:gsub("^,", ""))
end

-- Costs are in ground yards (see Core/Geo.lua); show them as travel time at your ground speed.
local function travelTime(d)
    if d >= ns.Geo.CROSS_CONTINENT_COST then return "another continent" end
    if d < 40 then return "here" end
    return duration(d / ns.Geo.groundSpeed)
end

---The quest log's difficulty colour for a quest of this level (grey, green, yellow, orange, red).
local function questColor(level)
    if level and level > 0 and GetQuestDifficultyColor then
        local ok, col = pcall(GetQuestDifficultyColor, level)
        if ok and type(col) == "table" and col.r then
            return string.format("%02x%02x%02x", col.r * 255, col.g * 255, col.b * 255)
        end
    end
    return COLOR.white -- level unknown: no difficulty colour to show
end

local function questName(name, level) return c(questColor(level), name) end

---------------------------------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------------------------------

local function showTooltip(self)
    if not self.tooltip then return end
    -- Open on whichever side of the window has room, so it never goes off screen.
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
end

local function actionButton(row, i)
    if type(row.actions) ~= "table" then row.actions = {} end
    local b = row.actions[i]
    if not b then
        b = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
        b:SetSize(74, 18)
        if b.GetFontString and b:GetFontString() then b:GetFontString():SetFontObject("GameFontNormalSmall") end
        b:SetScript("OnClick", ns.Safe("button", function(self) if self.fn then self.fn() end end))
        row.actions[i] = b
    end
    return b
end

local function getRow()
    used = used + 1
    local row = rows[used]
    if not row then
        -- Secure buttons, so a right-click can /target a quest giver (addons may only target through a
        -- secure button the player clicks).
        row = CreateFrame("Button", nil, content, "SecureActionButtonTemplate")
        -- Both presses: the game runs a secure action on the press its "cast on key down" setting
        -- picks (down, by default), and a button registered for the release alone never fires it.
        row:RegisterForClicks("AnyUp", "AnyDown")
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.text:SetJustifyH("LEFT")
        row.right = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.right:SetJustifyH("RIGHT")
        row.bar = CreateFrame("StatusBar", nil, row)
        row.bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
        row.bar.bg = row.bar:CreateTexture(nil, "BACKGROUND")
        row.bar.bg:SetAllPoints()
        row.bar.bg:SetColorTexture(0, 0, 0, 0.6)
        row.bar.extra = row.bar:CreateTexture(nil, "ARTWORK")
        row.bar.extra:SetTexture("Interface\\TargetingFrame\\UI-StatusBar")
        row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        row:SetScript("OnEnter", showTooltip)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        -- HookScript, not SetScript: the secure click handler (the right-click target) must stay.
        row:HookScript("OnClick", ns.Safe("click", function(self, button, down)
            if not down and button ~= "RightButton" and self.onClick then self.onClick() end
        end))
        rows[used] = row
    end
    return row
end

---Adds a row. spec: {text, right?, icon?, iconSize?, indent?, height?, font?, tooltip?, onClick?,
---target? (NPC to /target on right-click), bar? {value, max, extra?, r, g, b}, actions? {{label, fn}...}}
local function addRow(spec)
    local row = getRow()
    local height = spec.height or ROW
    local indent = (spec.indent or 0) * 14
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
    row:SetPoint("RIGHT", content, "RIGHT")
    row:SetHeight(height)
    y = y + height

    local x = indent
    if spec.icon then
        local size = spec.iconSize or 12
        row.icon:SetTexture(spec.icon)
        row.icon:SetSize(size, size)
        row.icon:ClearAllPoints()
        row.icon:SetPoint("LEFT", x, 0)
        row.icon:Show()
        x = x + size + 4
    else
        row.icon:Hide()
    end

    row.text:SetFontObject(spec.font or "GameFontHighlightSmall")
    row.text:ClearAllPoints()
    row.text:SetPoint("LEFT", x, 0)
    row.text:SetPoint("RIGHT", row, "RIGHT", spec.right and -70 or -4, 0)
    row.text:SetWordWrap(height > ROW)
    row.text:SetText(spec.text or "")
    row.right:ClearAllPoints()
    row.right:SetPoint("RIGHT", -4, 0)
    row.right:SetText(spec.right or "")

    if spec.bar then
        local b = spec.bar
        row.bar:ClearAllPoints()
        row.bar:SetPoint("LEFT", x, 0)
        row.bar:SetPoint("RIGHT", -4, 0)
        row.bar:SetHeight(height - 6)
        row.bar:SetMinMaxValues(0, math.max(1, b.max or 1))
        row.bar:SetValue(math.min(b.value or 0, b.max or 1))
        row.bar:SetStatusBarColor(b.r or 0.58, b.g or 0, b.b or 0.55)
        if b.extra and b.extra > 0 and b.max and b.max > 0 then
            -- Rested XP, shown beyond the XP like the game's own bar.
            local width = (row.bar:GetWidth() or 0)
            local from = width * math.min(1, (b.value or 0) / b.max)
            local len = width * math.min(1 - math.min(1, (b.value or 0) / b.max), b.extra / b.max)
            row.bar.extra:ClearAllPoints()
            row.bar.extra:SetPoint("TOPLEFT", from, 0)
            row.bar.extra:SetPoint("BOTTOMLEFT", from, 0)
            row.bar.extra:SetWidth(math.max(1, len))
            row.bar.extra:SetVertexColor(0.0, 0.39, 0.88, 0.6)
            row.bar.extra:Show()
        else
            row.bar.extra:Hide()
        end
        row.bar:Show()
    else
        row.bar:Hide()
    end

    for _, b in ipairs(type(row.actions) == "table" and row.actions or {}) do b:Hide() end
    -- Buttons sized to their labels, right to left.
    local ax = -4
    for i, a in ipairs(spec.actions or {}) do
        local b = actionButton(row, i)
        b:SetText(a[1])
        local tw = b.GetTextWidth and b:GetTextWidth()
        local w = type(tw) == "number" and tw > 0 and math.max(44, math.floor(tw + 18)) or 74
        b:SetWidth(w)
        b.fn = a[2]
        b:ClearAllPoints()
        b:SetPoint("RIGHT", ax, 0)
        b:Show()
        ax = ax - w - 4
    end

    row.tooltip, row.onClick = spec.tooltip, spec.onClick
    row:SetAttribute("type2", spec.target and "macro" or nil)
    row:SetAttribute("macrotext2", spec.target and ("/target " .. spec.target) or nil)
    row:EnableMouse(spec.tooltip ~= nil or spec.onClick ~= nil or spec.target ~= nil)
    row:Show()
    return row
end

local function gap(h) y = y + (h or 6) end

---A quest-log style header that folds open and closed (remembered between sessions).
local function section(key, label, count, note, defaultOpen)
    ns.settings.folded = ns.settings.folded or {}
    local folded = ns.settings.folded[key]
    if folded == nil then folded = not defaultOpen end
    addRow({
        text = c("head", label) .. (count and c("grey", " (" .. count .. ")") or ""), right = note and c("grey", note),
        icon = folded and ICON.plus or ICON.minus, iconSize = 12, font = "GameFontNormalSmall",
        tooltip = {label, folded and "Click to show." or "Click to hide."},
        onClick = function()
            ns.settings.folded[key] = not folded
            UI.Render(lastPlan)
        end,
    })
    return not folded
end

---------------------------------------------------------------------------------------------------
-- Actions
---------------------------------------------------------------------------------------------------

---"Mirage Raceway, Thousand Needles (78, 77)": the local place name when Pathwise has learned it
---(see Data/Places.lua), the zone, and the coordinates.
local function placeText(loc)
    local zone = ns.Source.ZoneName(loc.areaId)
    local local_ = ns.Places and ns.Places.NameAt(loc)
    local name = (local_ and local_ ~= zone) and (local_ .. ", " .. zone) or zone
    local x, y_ = ns.Source.ToZone(loc)
    if x then return string.format("%s (%.0f, %.0f)", name, x, y_), name end
    return name, name
end

---Guides you from stop `first` onward, on request (a click). Pathwise itself never draws arrows:
---Shortest Path Forever does the guiding when it is loaded (and keeps getting the route as the plan
---changes, see UI/Waypoint.lua), else TomTom gets a waypoint.
local function guideFrom(stops, first)
    return ns.Waypoint.Guide(stops, first)
end

local function setWaypoint(loc, title)
    if TomTom and TomTom.AddWaypoint then
        local uiMapId = ns.Source.UiMapFor and ns.Source.UiMapFor(loc.areaId)
        local x, y_ = ns.Source.ToZone(loc)
        if uiMapId and x then
            TomTom:AddWaypoint(uiMapId, x / 100, y_ / 100, {title = title})
            return
        end
    end
    ns.Print(title .. " - " .. placeText(loc))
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

---Forever's Looking for Group window.
local function openGroupFinder()
    if LFGVanilla_ToggleFrame then LFGVanilla_ToggleFrame()
    elseif ToggleGroupFinderFrame then ToggleGroupFinderFrame()
    elseif LFGParentFrame then ShowUIPanel(LFGParentFrame)
    else ns.Print("the Looking for Group window isn't available here.") end
end

---------------------------------------------------------------------------------------------------
-- Plan tab
---------------------------------------------------------------------------------------------------

---Small coloured tags after a quest name: dungeon, attunement, new content, gear upgrade.
local function tags(t)
    local s = t.suggested
    local out = {}
    local dungeon = s and s.dungeon
    if dungeon then out[#out + 1] = c("tag", "[" .. dungeon .. "]") end
    if s and s.later then out[#out + 1] = c("blue", "for later" .. (s.readyAt and (", at " .. s.readyAt) or "")) end
    if t.attunement then out[#out + 1] = c("tag", "[" .. t.attunement .. "]") end
    if t.isNew then out[#out + 1] = c("new", "NEW") end
    if t.times then out[#out + 1] = c("white", "x" .. t.times) end
    if t.unlockedAt then out[#out + 1] = c("new", "at level " .. t.unlockedAt) end
    if t.source then out[#out + 1] = c("blue", t.source) end
    if t.shuttle then
        out[#out + 1] = c("blue", string.format("%s trip%s to %s and back", tostring(t.remaining or 1),
            (t.remaining or 1) == 1 and "" or "s", t.shuttle.to or "the quest giver"))
    end
    local f = t.farmPart
    if f then
        out[#out + 1] = c("blue", f.of == 1 and string.format("farm %d here", f.total)
            or f.finish and string.format("finish here (about %d)", t.remaining)
            or string.format("about %d here, while you're here", t.remaining))
    end
    local gear = t.gear or (s and s.gear)
    if gear then
        out[#out + 1] = c("gear", gear.percent and string.format("+%.0f%%", gear.percent * 100) or "+gear")
    end
    return #out > 0 and ("  " .. table.concat(out, " ")) or ""
end

---Tooltip lines for a gear reward (see Rec.RewardValue).
local function gearLines(tip, gear)
    if not gear then return end
    if gear.percent then
        tip[#tip + 1] = c("gear", string.format("Reward %s: %.0f%% upgrade for %s (Pawn)", gear.name, gear.percent * 100,
            gear.scale or "your build"))
    end
    if gear.pick then
        tip[#tip + 1] = c("gear", string.format("Reward %s: a GearQuest pick for your %s", gear.name,
            tostring(gear.pick.slot or "gear"):lower()))
    end
end

---Why Pathwise added a quest to your plan (see Rec.Suggest).
local function suggestionLines(tip, s)
    if s.later then
        tip[#tip + 1] = c("blue", "Pick it up now while you're here: you won't likely pass this way again.")
        tip[#tip + 1] = s.readyAt and string.format("You'll be able to do it from about level %d.", s.readyAt)
            or "You'll be able to do it in a few levels."
    else
        tip[#tip + 1] = c("blue", "Added to your plan: worth picking up on the way.")
    end
    if s.giver then tip[#tip + 1] = "Given by " .. s.giver .. (s.areaId and (" in " .. ns.Source.ZoneName(s.areaId)) or "") end
    if s.attunement then tip[#tip + 1] = c("tag", "Next step toward " .. s.attunement .. ".") end
    if s.dungeon then tip[#tip + 1] = c("tag", "A " .. s.dungeon .. " quest: pick it up now, do it in the run.") end
    if s.isNew then tip[#tip + 1] = c("new", "New in WoW Forever: ranked higher.") end
    if s.xp and s.xp > 0 then tip[#tip + 1] = string.format("About %s XP", thousands(s.xp)) end
    if s.gear then tip[#tip + 1] = c("gear", "Ranked higher for its gear reward.") end
    if s.startDistance then tip[#tip + 1] = "Extra travel it adds: about " .. travelTime(s.detour) end
end

local function stepTooltip(step)
    local t = step.task
    local tip = {t.name}
    if t.kind == "dungeon" then
        tip[#tip + 1] = "The dungeon at your level to run next: its quests are picked up on the way here."
        for _, q in ipairs(t.dungeon.inLog) do tip[#tip + 1] = c("green", "In your log: ") .. questName(q.name, q.level) end
        for _, q in ipairs(t.dungeon.available) do tip[#tip + 1] = c("blue", "Picked up on the way: ") .. questName(q.name, q.level) end
        for _, name in ipairs(t.inside or {}) do tip[#tip + 1] = c("blue", "Picked up inside: ") .. name end
        if t.dungeon.lastChance then tip[#tip + 1] = c("warn", "You're at the top of its level range: run it soon.") end
        tip[#tip + 1] = "Use Find group when you're close. "
            .. (ns.Providers.HasJournal and ns.Providers.HasJournal() and "Click for its page in the Dungeon Journal."
                or "Click to open the map at the entrance.")
        return tip
    end
    if t.kind == "trainer" then
        return {"Train new abilities", "You have new abilities to learn at your class trainer" .. (t.who and (", " .. t.who) or "") .. ".",
            c("grey", "Right-click to target " .. tostring(t.who) .. " when they're nearby.")}
    end
    if t.kind == "flightpath" then
        tip[#tip + 1] = "A flight path you don't have yet, close to your route. Talk to " .. tostring(t.who)
            .. " to learn it: later trips can fly from here."
        tip[#tip + 1] = "Right-click to target " .. tostring(t.who) .. "."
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
        if t.need and t.need.kind == "item" and t.need.drops and #t.need.drops > 0 and not t.bought then
            local names = {}
            for _, m in ipairs(t.need.drops) do names[#names + 1] = m.name end
            tip[#tip + 1] = "Drops from: " .. table.concat(names, ", ")
        end
        if t.projected and not t.suggested then tip[#tip + 1] = "Part of a follow-up quest you will be offered." end
    end
    if t.leadsAway then tip[#tip + 1] = "Its work continues in " .. ns.Source.ZoneName(t.leadsTo) .. "." end
    if t.attunement then tip[#tip + 1] = c("tag", "Step toward " .. t.attunement .. ".") end
    if t.isNew then tip[#tip + 1] = c("new", "New in WoW Forever.") end
    if (t.kind == "pickup" or t.kind == "turnin") and t.who then
        tip[#tip + 1] = c("grey", "Right-click to target " .. t.who .. " when they're nearby.")
    end
    gearLines(tip, t.gear or (t.suggested and t.suggested.gear))
    if t.suggested then suggestionLines(tip, t.suggested) end
    tip[#tip + 1] = t.projected and "Click to show it on the map." or "Click to open it in your quest log and on the map."
    return tip
end

-- Shift-click a quest to leave it out of the plan: for now, or for good.
-- Only a field of StaticPopupDialogs is set, never the global itself: writing the global (even to its
-- own value) taints it, and every popup and the Esc menu after that are blocked as if Pathwise ran them.
local skipDialog = {
    text = "Leave %s out of your plan?\n\nFor now: for " .. ns.Recommender.SKIP_MINUTES
        .. " minutes (say, an escort whose NPC isn't there yet).\nNever show: until you bring it back from the Plan tab or the settings.",
    button1 = "For now", button3 = "Never show", button2 = CANCEL or "Cancel",
    OnAccept = function(_, data) if data then ns.SkipQuest(data.questId, data.name, false) end end,
    OnAlt = function(_, data) if data then ns.SkipQuest(data.questId, data.name, true) end end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
}
if type(StaticPopupDialogs) == "table" then StaticPopupDialogs.PATHWISE_SKIP = skipDialog end

---Asks whether to skip a quest for now or for good.
function UI.AskSkip(questId, name)
    if not questId then return end
    name = name or ns.Source.QuestName(questId) or ("quest " .. questId)
    if StaticPopup_Show then
        StaticPopup_Show("PATHWISE_SKIP", name, nil, {questId = questId, name = name})
    else
        ns.SkipQuest(questId, name, false)
    end
end

-- A click that opens the quest, or with Shift held asks whether to skip it.
local function orSkip(questId, name, open)
    return function()
        if IsShiftKeyDown and IsShiftKeyDown() then UI.AskSkip(questId, name) else open() end
    end
end
UI.OrSkip = orSkip

-- "  from Drysnap Crawler, Drysnap Pincer": which mobs an item comes from, so the stop says what to kill.
local function dropsFrom(t)
    local need = t.need
    if t.bought or not need or need.kind ~= "item" or not need.drops or #need.drops == 0 then return "" end
    local names, seen = {}, {}
    for _, m in ipairs(need.drops) do
        if m.name and not seen[m.name] then
            seen[m.name] = true
            names[#names + 1] = m.name
        end
    end
    if #names == 0 then return "" end
    local more = #names > 2 and (" +" .. (#names - 2)) or ""
    return c("grey", "  from " .. names[1] .. (names[2] and (", " .. names[2]) or "") .. more)
end

local VERB_TEXT = {pickup = "pick up", turnin = "hand in", objective = "do", dungeon = "run", flightpath = "learn the flight path"}

local function addStep(step, stop)
    local t = step.task
    local questId, areaId = t.questId, stop.loc.areaId
    local spec = {indent = 1, tooltip = stepTooltip(step), onClick = function() showQuest(questId, areaId) end}
    if t.kind == "dungeon" then
        local d = t.dungeon
        local n = #d.inLog + #d.available
        spec.icon, spec.iconSize = d.icon or ICON.dungeon, 14
        spec.text = c("tag", "Run " .. t.name) .. c("grey", string.format("  %d quest%s", n, n == 1 and "" or "s"))
            .. (t.inside and c("blue", string.format("  +%d to pick up inside", #t.inside)) or "")
        spec.actions = {{"Find group", openGroupFinder}}
        -- Its page in the Dungeon Journal (its quests, bosses and loot); the map at its entrance without one.
        local name = t.name
        spec.onClick = function()
            if ns.Providers.OpenJournal(name) then return end
            openMap(areaId)
        end
    elseif t.kind == "trainer" then
        spec.icon = ICON.turnin
        spec.text = c("blue", "Train new abilities") .. (t.who and c("grey", "  " .. t.who) or "")
        spec.target = t.who
        spec.onClick = function() openMap(areaId) end
    elseif t.kind == "flightpath" then
        spec.icon = ICON.flight
        spec.text = c("blue", "Learn the flight path") .. (t.who and c("grey", "  " .. t.who) or "")
        spec.target = t.who
        spec.onClick = function() openMap(areaId) end
    elseif t.kind == "pickup" then
        spec.icon = ICON.pickup
        spec.text = questName(t.name, t.level) .. (t.who and c("grey", "  " .. t.who) or "") .. tags(t)
        spec.target = t.who
    elseif t.kind == "turnin" then
        spec.icon = ICON.turnin
        spec.text = questName(t.name, t.level) .. (t.who and c("grey", "  " .. t.who) or "") .. tags(t)
            .. (t.offRoute and c("warn", "  " .. t.offRoute[1] .. " first") or "")
        spec.target = t.who
        if not t.ready then spec.right = c("grey", "after") end
    else
        spec.icon = ICON.objective
        spec.text = questName(t.text or "Objective", t.level) .. dropsFrom(t) .. tags(t)
        spec.right = t.progress
    end
    if questId and t.kind ~= "dungeon" and t.kind ~= "flightpath" then
        spec.onClick = orSkip(questId, t.name, spec.onClick)
        spec.tooltip[#spec.tooltip + 1] = c("grey", "Shift-click to skip this quest, for now or for good.")
    end
    addRow(spec)
end

---The top of the Plan tab: your level and XP bar, time to the next level, the dungeon to run.
---Is the dungeon's entrance one of the route's stops?
function UI.RouteHasDungeon(plan)
    for _, stop in ipairs(plan.stops or {}) do
        for _, step in ipairs(stop.steps) do
            if step.task.kind == "dungeon" then return true end
        end
    end
    return false
end

local function summary(plan)
    local level = plan.level or 0
    local xp, xpMax = UnitXP and UnitXP("player") or 0, UnitXPMax and UnitXPMax("player") or 1
    local rested = GetXPExhaustion and GetXPExhaustion() or 0
    local rate = plan.rate
    local tip = {string.format("Level %d: %s / %s XP", level, thousands(xp), thousands(xpMax))}
    if rested > 0 then tip[#tip + 1] = c("blue", "Rested: " .. thousands(rested) .. " XP") end
    if rate then
        tip[#tip + 1] = rate.source == "recent"
            and string.format("Your pace: %s XP an hour over your last %d minutes of play", thousands(rate.xpPerHour), rate.minutes)
            or string.format("This plan's pace: %s XP an hour (your own pace is used after 15 minutes of play)", thousands(rate.xpPerHour))
    end
    local p = plan.xp
    if p then
        tip[#tip + 1] = string.format("This plan: about %s XP (%s from hand-ins, %s from about %d kills)",
            thousands(p.totalXP), thousands(p.questXP), thousands(p.mobXP + p.restedBonus), p.kills)
        local pace = p.pace
        tip[#tip + 1] = c("grey", pace and string.format("Kill time from your last %d fights: %.0f s a kill.", pace.fights, pace.secondsPerKill)
            or string.format("Using %d s a kill until Pathwise has timed 5 of your fights.", ns.Recommender.SECONDS_PER_KILL))
    end
    addRow({
        text = c("head", "Level " .. level), font = "GameFontNormal", height = 18,
        right = plan.nextLevelIn and c("white", duration(plan.nextLevelIn) .. " to level " .. (level + 1)) or nil,
        tooltip = tip,
    })
    addRow({bar = {value = xp, max = xpMax, extra = rested}, height = 12, tooltip = tip})
    if plan.questLogRoom and plan.questLogRoom <= 0 then
        addRow({text = c("warn", string.format("Quest log full (%d of %d): no new quests suggested. See Abandon and Not now.",
            #(plan.log or {}), plan.questLogMax or 0)), height = 16})
    end
    local trip = ns.Transit and ns.Transit.Trip()
    if trip then
        local what = trip.kind == "flight" and "flight" or trip.kind
        addRow({icon = ICON.flight, text = c("blue", "Planned from where your " .. what .. " lands: " .. tostring(trip.name)), height = 16})
    end
    local target = plan.dungeonTarget
    if target then
        local focused = ns.settings.dungeonFocus == target.areaId
        local n = #(target.available or {}) + #(target.inLog or {}) + #(target.chain or {})
        addRow({
            icon = target.icon or ICON.dungeon, iconSize = 14,
            text = c("label", focused and "Your run: " or "Run now: ") .. c("white", target.name)
                .. c("grey", UI.RouteHasDungeon(plan) and string.format("  %d quest%s, in your plan", n, n == 1 and "" or "s")
                    or "  (entrance not known: see Dungeons)"),
            tooltip = {target.name, focused and "You chose to run it: the plan picks up its quests (and the chains that open more of them) and takes you to the entrance."
                    or "A dungeon at your level: the plan picks up its quests and takes you to the entrance.",
                "Click for its page in the Dungeon Journal."},
            actions = focused and {{"Stop run", function() ns.SetDungeonFocus(nil) end}} or nil,
            onClick = function()
                if ns.Providers.OpenJournal(target.name) then return end
                UI.ShowTab("dungeons")
            end,
        })
    end
    -- The other dungeons to run at your level: the ones the Dungeon Journal hasn't seen you clear.
    local others, cleared = {}, 0
    for _, dg in ipairs(plan.dungeons or {}) do
        if not (target and dg.name == target.name) then
            if dg.cleared then cleared = cleared + 1 else others[#others + 1] = dg end
        end
    end
    if #others > 0 then
        local names, tip = {}, {"Dungeons at your level you haven't cleared"}
        for i, dg in ipairs(others) do
            local n = #dg.available + #dg.inLog + #(dg.chain or {})
            if i <= 3 then names[#names + 1] = dg.name .. (n > 0 and string.format(" (%d)", n) or "") end
            tip[#tip + 1] = string.format("%s: %d quest%s%s", dg.name, n, n == 1 and "" or "s", dg.lastChance and c("warn", ", last chance") or "")
        end
        if cleared > 0 then tip[#tip + 1] = c("grey", string.format("%d more you've cleared.", cleared)) end
        tip[#tip + 1] = "Click for the Dungeons tab, where you can choose one to plan a run for."
        addRow({
            icon = ICON.dungeon, iconSize = 14,
            text = c("label", "Also at your level: ") .. c("white", table.concat(names, ", "))
                .. (#others > 3 and c("grey", string.format(" +%d", #others - 3)) or ""),
            tooltip = tip, onClick = function() UI.ShowTab("dungeons") end,
        })
    end
    gap(6)
end

-- Areas of the route ("legs"), folded or not for this session. The key is where the leg starts, so
-- the choice survives re-plans that keep the same areas.
local legFolded = {}
local LEG_GAP = 400 -- yards between stops that start a new area

local function stopSeconds(stop)
    if stop.travelSeconds then return stop.travelSeconds end
    if stop.eta then return stop.eta end
    if (stop.travel or 0) >= ns.Geo.CROSS_CONTINENT_COST then return 0 end
    return (stop.travel or 0) / ns.Geo.groundSpeed
end

---The route cut into areas: consecutive stops less than LEG_GAP apart.
---@return table[] {first, last, name, key, seconds, quests = {names}}
function UI.Legs(stops)
    local legs = {}
    for i, stop in ipairs(stops) do
        local leg = legs[#legs]
        local prev = stops[i - 1]
        local near = prev and prev.loc.inst == stop.loc.inst and ns.Geo.Straight(prev.loc, stop.loc) < LEG_GAP
        if not leg or not near then
            local _, name = placeText(stop.loc)
            local x, y_ = ns.Source.ToZone(stop.loc)
            leg = {first = i, name = x and string.format("%s (%.0f, %.0f)", name, x, y_) or name, seconds = 0,
                travel = 0, work = 0, kills = 0, quests = {}, seen = {},
                key = string.format("%s:%d:%d", tostring(stop.loc.inst), math.floor(stop.loc.x / 200), math.floor(stop.loc.y / 200))}
            legs[#legs + 1] = leg
        end
        leg.last = i
        -- Getting there, plus the time there: talking, and killing or collecting what the quests ask
        -- (at your measured kill speed, see Rec.EstimateXP).
        leg.travel = leg.travel + stopSeconds(stop)
        leg.work = leg.work + (stop.workSeconds or 0)
        leg.kills = leg.kills + (stop.kills or 0)
        leg.seconds = leg.travel + leg.work
        for _, step in ipairs(stop.steps) do
            local t = step.task
            local key = t.questId or t.name
            if key and not leg.seen[key] then
                leg.seen[key] = true
                leg.quests[#leg.quests + 1] = tostring(t.name)
            end
        end
    end
    return legs
end

function UI.LegsSeconds(legs)
    local total = 0
    for _, leg in ipairs(legs) do total = total + leg.seconds end
    return total
end

local function legOpen(leg, index)
    local folded = legFolded[leg.key]
    if folded == nil then return index <= 2 end
    return not folded
end

local levelUpAt = {} -- stop index -> the level you reach there (from Rec.EstimateXP)

local function renderStop(stops, i)
    local stop = stops[i]
    local place = placeText(stop.loc)
    -- Shortest Path Forever's time (every way of travelling) when there is one, else Pathwise's own.
    local legTime = stop.eta and duration(stop.eta) or travelTime(stop.travel)
    local tip = {place, "Travel from the previous stop: " .. legTime}
    if (stop.workSeconds or 0) > 0 then
        tip[#tip + 1] = "Time here: about " .. duration(stop.workSeconds)
            .. ((stop.kills or 0) > 0 and string.format(" (about %d kills at your pace)", stop.kills) or "")
    end
    if ns.Providers.HasTravel() then
        tip[#tip + 1] = "Click to be guided from here through the rest of the plan (Shortest Path Forever)."
    elseif TomTom then
        tip[#tip + 1] = "Click to set a TomTom waypoint."
    end
    gap(3)
    addRow({
        text = c("place", i .. ".  " .. place), font = "GameFontNormalSmall",
        right = c("grey", legTime .. ((stop.workSeconds or 0) >= 60 and (" + " .. duration(stop.workSeconds) .. " there") or "")),
        tooltip = tip, height = 17,
        onClick = function()
            if guideFrom(stops, i) then return end
            setWaypoint(stop.loc, "Pathwise stop " .. i)
        end,
    })
    if stop.crossing then
        addRow({indent = 1, icon = ICON.flight, text = c("blue", "Cross the sea to " .. ns.Source.ZoneName(stop.loc.areaId)
            .. " (boat or zeppelin)"), tooltip = {"This stop is on another continent.",
            "Shortest Path Forever finds the boat or zeppelin when it guides you there."}})
    elseif stop.flight and not stop.eta then
        addRow({indent = 1, icon = ICON.flight, text = c("blue", "Fly " .. stop.flight.from.name .. " to " .. stop.flight.to.name)})
    end
    for _, step in ipairs(stop.steps) do addStep(step, stop) end
    if levelUpAt[i] then
        addRow({indent = 1, text = c("new", "Level " .. levelUpAt[i] .. " here"), height = 15,
            tooltip = {"You should reach level " .. levelUpAt[i] .. " at this stop.",
                "Hand-ins are ordered so quests that would pay less after it are done before, when that costs little extra travel."}})
    end
end

local function renderPlan(plan)
    summary(plan)
    local stops = plan.stops
    if #stops == 0 then
        addRow({text = c("grey", "Nothing left to do nearby in your quest log."), indent = 1})
    end
    -- Every stop of the route, in legs: stops close together are one area, under a header saying
    -- where it is, how many stops and quests, and how long. Fold an area to see the whole route at a
    -- glance; the first two are open.
    -- Guidance started past stop 1: say which stops it skips, and offer the whole route.
    local from = ns.Waypoint and ns.Waypoint.GuidedFrom(stops)
    if from and from > 1 then
        addRow({text = c("label", string.format("Guiding from stop %d: %s skipped.", from,
            from == 2 and "stop 1" or ("stops 1-" .. (from - 1)))),
            right = c("blue", "Guide all"), height = 16,
            tooltip = {"Shortest Path Forever is guiding you from the stop you clicked.", "Click to guide the whole route from stop 1."},
            onClick = function() guideFrom(stops, 1) end})
    end
    levelUpAt = {}
    for _, u in ipairs(plan.xp and plan.xp.levelUps or {}) do levelUpAt[u.stop] = u.level end
    local legs = UI.Legs(stops)
    if #legs > 2 then
        local allOpen = true
        for li = 1, #legs do if not legOpen(legs[li], li) then allOpen = false end end
        addRow({text = c("grey", string.format("Route: %d stops in %d areas, about %s.", #stops, #legs,
            duration(UI.LegsSeconds(legs)))), right = c("blue", allOpen and "Fold all" or "Show all"), height = 16,
            tooltip = {"The whole route", allOpen and "Click to fold every area." or "Click to open every area."},
            onClick = function()
                for li = 1, #legs do legFolded[legs[li].key] = allOpen end
                UI.Render(lastPlan)
            end})
    end
    for li, leg in ipairs(legs) do
        local open = legOpen(leg, li)
        local quests = {}
        for _, name in ipairs(leg.quests) do quests[#quests + 1] = name end
        gap(4)
        addRow({
            icon = open and ICON.minus or ICON.plus, iconSize = 12, font = "GameFontNormalSmall",
            text = c("head", leg.name) .. c("grey", leg.first == leg.last and string.format("  stop %d", leg.first)
                or string.format("  stops %d-%d", leg.first, leg.last)),
            right = c("grey", duration(leg.seconds)),
            tooltip = {leg.name, string.format("%d quest%s: %s", #quests, #quests == 1 and "" or "s", table.concat(quests, ", ")),
                string.format("About %s: %s getting there and between stops, %s there%s.", duration(leg.seconds),
                    duration(leg.travel), duration(leg.work), leg.kills > 0 and string.format(" (about %d kills)", leg.kills) or ""),
                open and "Click to fold." or "Click to show its stops."},
            onClick = function()
                legFolded[leg.key] = open
                UI.Render(lastPlan)
            end,
        })
        if open then
            for i = leg.first, leg.last do renderStop(stops, i) end
        else
            addRow({indent = 1, text = c("grey", table.concat(quests, ", ")), height = 15 * math.max(1, math.ceil(#table.concat(quests, ", ") / 60))})
        end
    end
    if #plan.elsewhere > 0 then
        local zones, seen = {}, {}
        for _, stop in ipairs(plan.elsewhere) do
            local z = ns.Source.ZoneName(stop.loc.areaId)
            if not seen[z] then seen[z] = true; zones[#zones + 1] = z end
        end
        local tip = {"After this route: a trip to another continent"}
        for _, stop in ipairs(plan.elsewhere) do
            for _, step in ipairs(stop.steps) do
                local t = step.task
                tip[#tip + 1] = string.format("%s: %s %s", ns.Source.ZoneName(stop.loc.areaId), VERB_TEXT[t.kind] or t.kind,
                    tostring(t.text or t.name))
            end
        end
        addRow({text = c("grey", "Then another continent: " .. table.concat(zones, ", ")), indent = 1, tooltip = tip})
    end
    if not ns.Recommender.zoneIndex then
        addRow({text = c("grey", "Reading the quest database: quests worth picking up will join the plan shortly."), indent = 1})
    end

    local info = plan.info
    local notNow = info.notNow or {}
    gap(8)
    if #notNow > 0 and section("notNow", "Not now", #notNow, "in your log, not planned", false) then
        local label = {hard = "too hard", skill = "needs a gathering skill", group = "needs a group",
            unknown = "can't get what it needs", dungeon = "needs the dungeon run"}
        for _, n in ipairs(notNow) do
            local q = n.quest
            local tip = {q.name, "Left out of the plan: " .. label[n.status] .. "."}
            for _, r in ipairs(n.reasons) do tip[#tip + 1] = c("warn", r) end
            tip[#tip + 1] = "It comes back once you can do it. Click to open it in your quest log."
            tip[#tip + 1] = c("grey", "Shift-click to skip it, for now or for good.")
            local questId = q.questId
            addRow({indent = 1, icon = ICON.objective, text = questName(q.name, q.level) .. c("grey", "  " .. (n.reasons[1] or label[n.status])),
                tooltip = tip, onClick = orSkip(questId, q.name, function() showQuest(questId) end)})
        end
    end
    local abandon = info.abandon or {}
    if #abandon > 0 and section("abandon", "Abandon", #abandon, "outlevelled, nothing needs them", true) then
        for _, q in ipairs(abandon) do
            local questId = q.questId
            addRow({indent = 1, icon = ICON.objective, text = questName(q.name, q.level) .. c("grey", "  grey to you now"),
                tooltip = {q.name, "You've outlevelled it: it gives next to no XP now.",
                    "No attunement, dungeon or key chain needs it, so it's only taking a quest log slot.",
                    "Click to open it in your quest log, where you can abandon it."},
                onClick = function() showQuest(questId) end})
        end
    end
    local skipped = ns.Recommender.SkippedList()
    if #skipped > 0 and section("skipped", "Skipped", #skipped, "left out by you", false) then
        local clockNow = time and time() or 0
        for _, sk in ipairs(skipped) do
            local questId = sk.questId
            local when = sk.state == "excluded" and "never shown"
                or string.format("back in %d min", math.max(1, math.ceil(((sk.untilTime or clockNow) - clockNow) / 60)))
            addRow({indent = 1, icon = ICON.objective, text = c("white", tostring(sk.name)) .. c("grey", "  " .. when),
                tooltip = {tostring(sk.name), sk.state == "excluded" and "You chose never to see this quest."
                    or "You skipped it for now.", "Bring it back to plan it again."},
                actions = {{"Bring back", function() ns.UnskipQuest(questId) end}}})
        end
    end
    if #info.unlocated > 0 then
        local tip = {"No location data"}
        for _, u in ipairs(info.unlocated) do tip[#tip + 1] = u.quest.name .. ": " .. (u.objective.text or "?") end
        addRow({text = c("grey", #info.unlocated .. " objective(s) with no known location"), indent = 1, tooltip = tip})
    end
    if #info.failed > 0 then
        local tip = {"Failed quests"}
        for _, q in ipairs(info.failed) do tip[#tip + 1] = q.name end
        addRow({text = c("warn", #info.failed .. " failed quest(s): abandon and pick up again"), indent = 1, tooltip = tip})
    end

    local z = plan.zones
    if z and #z.best > 0 then
        local note = z.moveOn and "time to move on" or string.format("%s: %d left", z.current.name, z.current.count)
        local title = (z.level and z.level > (plan.level or 0)) and ("Where next, at level " .. z.level) or "Where next"
        if section("zones", title, #z.best, note, z.moveOn) then
            for _, best in ipairs(z.best) do
                local range = best.minLevel == best.maxLevel and tostring(best.minLevel) or (best.minLevel .. "-" .. best.maxLevel)
                local extra = {}
                if best.newCount and best.newCount > 0 then extra[#extra + 1] = c("new", best.newCount .. " new") end
                if best.onRoute then extra[#extra + 1] = c("grey", "on your route") end
                if best.otherContinent then extra[#extra + 1] = c("grey", "other continent") end
                local areaId = best.areaId
                addRow({indent = 1, icon = ICON.zone, iconSize = 14,
                    text = c("white", best.name) .. c("grey", string.format("  %d quests, %s", best.count, range))
                        .. (best.xpPerHour and c("green", "  " .. thousands(best.xpPerHour) .. " XP/h") or "")
                        .. (best.levelIn and c("grey", ", a level in " .. duration(best.levelIn)) or "")
                        .. (#extra > 0 and ("  " .. table.concat(extra, ", ")) or ""),
                    tooltip = {best.name, best.count .. " quests you can pick up" .. (z.level and (" at level " .. z.level) or ""),
                        "Quest levels " .. range,
                        string.format("Doing them, lowest first: about %s XP (hand-ins and kills) in about %s%s",
                            thousands(best.xp or 0), duration(best.seconds), (best.endLevel and z.level and best.endLevel > z.level)
                            and (", reaching level " .. best.endLevel) or ""),
                        string.format("Getting there: about %s. Ranked by XP per hour, travel included.", duration(best.travel or 0)),
                        "Quests you've outlevelled by the time you get to them count for less.",
                        "Click to open its map."},
                    onClick = function() openMap(areaId) end})
            end
        end
    end
end

---------------------------------------------------------------------------------------------------
-- Dungeons tab
---------------------------------------------------------------------------------------------------

local function questRow(q, label, extra)
    local icon = (q.state == "log" and ICON.turnin) or (q.state == "available" and ICON.pickup) or ICON.objective
    local text
    if q.state == "locked" then
        text = c("dim", q.name .. "  (" .. (q.why or "later") .. ")")
    elseif q.state == "done" then
        text = c("dim", q.name .. "  done")
    else
        text = questName(q.name, q.level) .. (q.giver and q.state == "available" and c("grey", "  " .. q.giver
            .. (q.giverArea and (", " .. ns.Source.ZoneName(q.giverArea)) or "")) or "")
    end
    local tip = {q.name}
    if q.state == "log" then tip[#tip + 1] = "In your quest log: do it in the run."
    elseif q.state == "available" then
        tip[#tip + 1] = "Pick it up before you go: " .. (q.giver or "?") .. (q.giverArea and (" in " .. ns.Source.ZoneName(q.giverArea)) or "") .. "."
    elseif q.state == "locked" then tip[#tip + 1] = "Not offered to you yet: " .. (q.why or "?") .. "."
    end
    if extra then tip[#tip + 1] = extra end
    tip[#tip + 1] = "Click to show it on the map."
    local questId, area = q.questId, q.giverArea
    addRow({indent = 1, icon = icon, text = text, right = label, tooltip = tip,
        onClick = function() showQuest(questId, area) end, target = q.state == "available" and q.giver or nil})
end

---"~3 h 20 min" once Pathwise knows your real pace and it's less than half a day away; otherwise how
---many levels away, which is what you can actually plan with.
local function waitText(plan, seconds, levels)
    local rate = plan.rate
    if seconds and rate and rate.source == "recent" and seconds <= 12 * 3600 then return "~" .. duration(seconds) end
    if not levels or levels <= 0 then return nil end
    return levels == 1 and "1 level away" or (levels .. " levels away")
end
UI.WaitText = waitText

---One dungeon quest, as the thing to do about it now. A quest behind a chain shows the chain's next
---step instead, with the quest it unlocks. Clicking opens it in the Dungeon Journal when that's loaded.
local function dungeonQuestRow(d, q)
    local journal = d.journal and ns.Providers.OpenJournal
    local function open(questId, area)
        if journal and ns.Providers.OpenJournal(d.name, q.questId) then return end
        showQuest(questId, area)
    end
    local tip = {q.name}
    if q.pickup then tip[#tip + 1] = c("grey", "Picked up from: ") .. q.pickup end
    if q.turnin and q.turnin ~= q.pickup then tip[#tip + 1] = c("grey", "Handed in to: ") .. q.turnin end
    if q.note then tip[#tip + 1] = c("grey", q.note) end
    if q.state == "chain" then
        local s = q.nextStep
        tip[#tip + 1] = string.format("Unlocked by a chain: %d of %d steps done.", q.chainDone or 0, q.chainTotal or 0)
        tip[#tip + 1] = (s.state == "log" and "Next step, in your log: " or "Next step: pick up ") .. s.name
            .. (s.giver and (" from " .. s.giver .. (s.giverArea and (", " .. ns.Source.ZoneName(s.giverArea)) or "")) or "")
        tip[#tip + 1] = journal and "Click to see the whole chain in the Dungeon Journal." or "Click to show the next step on the map."
        local stepId, area = s.questId, s.giverArea
        addRow({indent = 1, icon = s.state == "log" and ICON.turnin or ICON.pickup,
            text = questName(s.name, s.level) .. c("grey", "  starts ") .. questName(q.name, q.level),
            right = c("grey", string.format("step %d/%d", (q.chainDone or 0) + 1, q.chainTotal or 1)), tooltip = tip,
            target = s.state == "available" and s.giver or nil,
            onClick = function() open(stepId, area) end})
        return
    end
    local giver = q.pickup or (q.giver and (q.giver .. (q.giverArea and (", " .. ns.Source.ZoneName(q.giverArea)) or "")))
    if q.state == "log" then
        tip[#tip + 1] = c("green", "In your quest log: do it in the run.")
    else
        tip[#tip + 1] = "Pick it up before you go."
    end
    tip[#tip + 1] = journal and "Click to open it in the Dungeon Journal." or "Click to show it on the map."
    local questId, area = q.questId, q.giverArea
    addRow({indent = 1, icon = q.state == "log" and ICON.turnin or ICON.pickup,
        text = questName(q.name, q.level) .. (q.state == "available" and giver and c("grey", "  " .. giver) or ""),
        right = q.state == "log" and c("green", "in log") or nil, tooltip = tip,
        target = q.state == "available" and q.giver or nil,
        onClick = function() open(questId, area) end})
end

local function renderDungeons(plan)
    local list = plan.dungeonOverview
    if not list then
        addRow({text = c("grey", "Reading the quest database...")})
        return
    end
    if #list == 0 then addRow({text = c("grey", "No dungeons at or near your level.")}) end
    local target = plan.dungeonTarget
    local level = plan.level or 0
    local headed = {}
    for _, d in ipairs(list) do
        local key = d.status == "now" and "now" or "soon"
        if not headed[key] then
            headed[key] = true
            gap(4)
            addRow({text = c("head", key == "now" and "At your level now" or "Coming up"), font = "GameFontNormal", height = 18})
        end
        local ready, later, doneCount = {}, {}, 0
        for _, q in ipairs(d.quests) do
            if q.state == "done" then doneCount = doneCount + 1
            elseif q.state == "locked" then later[#later + 1] = q
            else ready[#ready + 1] = q end
        end
        local status
        if d.status == "soon" then
            local wait = waitText(plan, d.opensIn, d.minLevel - level)
            status = c("blue", "at " .. d.minLevel) .. (wait and c("grey", ", " .. wait) or "")
        elseif d.lastChance then
            status = c("warn", "last chance")
        else
            local wait = waitText(plan, d.outlevelIn, d.maxLevel + 1 - level)
            status = c("green", "now") .. (wait and c("grey", ", " .. wait .. " left") or "")
        end
        local isTarget = target and target.name == d.name
        local where = d.location or (d.entranceAreaId and ns.Source.ZoneName(d.entranceAreaId))
        local tip = {d.name .. string.format(" (%d-%d)", d.minLevel, d.maxLevel)}
        if where then tip[#tip + 1] = where end
        tip[#tip + 1] = string.format("Quests: %d ready, %d later, %d done", #ready, #later, doneCount)
        if isTarget then tip[#tip + 1] = c("green", "In your plan: its quests are picked up on the way to the entrance.") end
        if d.cleared then tip[#tip + 1] = c("grey", "The Dungeon Journal has you down as having cleared it.") end
        if d.status == "now" then tip[#tip + 1] = c("grey", "Plan run: the route picks up its quests and the chains that open more, then takes you to the entrance.") end
        tip[#tip + 1] = d.journal and "Click for its page in the Dungeon Journal." or "Click to open the map at its entrance."
        local entrance, name = d.entranceAreaId, d.name
        local function openPage()
            if d.journal and ns.Providers.OpenJournal(name) then return end
            openMap(entrance)
        end
        gap(4)
        addRow({
            icon = d.icon or ICON.dungeon, iconSize = 28, height = 32, font = "GameFontNormal",
            text = c("head", d.name) .. (isTarget and c("green", ns.settings.dungeonFocus == d.areaId and "  your run" or "  in your plan") or "")
                .. (d.cleared and c("grey", "  cleared") or "") .. "\n"
                .. c("grey", string.format("Level %d-%d", d.minLevel, d.maxLevel) .. (where and (" · " .. where) or "")),
            right = status, tooltip = tip, onClick = openPage,
        })
        local total = #d.quests
        if total > 0 then
            addRow({indent = 1, bar = {value = doneCount, max = total, r = 0.9, g = 0.7, b = 0.1}, height = 10,
                tooltip = {string.format("%d of %d quests done", doneCount, total)}})
        end
        -- What to do about it now: quests in your log, ones to pick up, chains to start. The rest waits.
        if d.status == "now" or #ready > 0 then
            for _, q in ipairs(ready) do dungeonQuestRow(d, q) end
        end
        if #later > 0 then
            local ltip = {"Unlock later"}
            local soonest
            for _, q in ipairs(later) do
                ltip[#ltip + 1] = c("dim", q.name) .. c("grey", "  " .. (q.nextStep and q.nextStep.why and ("chain: " .. q.nextStep.why) or q.why or "later"))
                if q.needLevel and (not soonest or q.needLevel < soonest) then soonest = q.needLevel end
            end
            if d.journal then ltip[#ltip + 1] = "Click to see them all in the Dungeon Journal." end
            addRow({indent = 1, icon = ICON.objective,
                text = c("dim", string.format("%d more quest%s unlock later", #later, #later == 1 and "" or "s"))
                    .. (soonest and c("grey", string.format(", the first at level %d", soonest)) or ""),
                tooltip = ltip, onClick = openPage})
        end
        if total == 0 then
            addRow({indent = 1, text = c("grey", "No quests for you here: worth a run for the practice and the gear.")})
        end
        local actions = {}
        if d.status == "now" and d.areaId then
            local mine = ns.settings.dungeonFocus == d.areaId
            local areaId = d.areaId
            actions[#actions + 1] = {mine and "Stop run" or "Plan run", function() ns.SetDungeonFocus(not mine and areaId or nil) end}
        end
        -- The dungeon's name already opens its Journal page (or the map): no button for that.
        if d.status == "now" then actions[#actions + 1] = {"Find group", openGroupFinder} end
        if d.attuneId then actions[#actions + 1] = {"Attune", function() ns.Providers.OpenAttune(d.attuneId) end} end
        if d.journal and entrance then actions[#actions + 1] = {"Map", function() openMap(entrance) end} end
        if #actions > 0 then addRow({indent = 1, actions = actions, height = 22}) end
    end
end

---------------------------------------------------------------------------------------------------
-- Attunements tab
---------------------------------------------------------------------------------------------------

local STEP_ICON = {
    Kill = "Interface\\TargetingFrame\\UI-TargetingFrame-Skull",
    Item = "Interface\\Icons\\INV_Misc_Bag_10",
}

---One of Attune's chains as a card: progress, what to do next, and a button to open it in Attune.
local function attuneCard(plan, a)
    local level = plan.level or 0
    local status
    if a.status == "done" then
        status = c("green", "done")
    elseif a.status == "ready" then
        status = c("green", a.percent .. "%")
    else
        local wait = waitText(plan, a.opensIn, (a.opensAt or level) - level)
        status = c("blue", "at " .. (a.opensAt or "?")) .. (wait and c("grey", ", " .. wait) or "")
    end
    local openAttune = function() ns.Providers.OpenAttune(a.id) end
    local tip = {a.name, (a.group or "") .. string.format(": %d of %d steps done", a.done, a.total)}
    for _, w in ipairs(a.waiting) do tip[#tip + 1] = c("grey", "Waiting: " .. w.name .. " (level " .. (w.gate or "?") .. ")") end
    tip[#tip + 1] = "Click to open it in Attune."
    gap(4)
    addRow({
        icon = a.icon or ICON.raid, iconSize = 28, height = 32, font = "GameFontNormal",
        text = c(a.status == "ready" and "gold" or "dim", a.name) .. "\n"
            .. c("grey", (a.group and (a.group:sub(1, 1) .. a.group:sub(2):lower()) or "") .. string.format(" · %d of %d steps", a.done, a.total)),
        right = status, tooltip = tip, onClick = openAttune,
    })
    if a.status == "done" then return end
    if a.total > 0 then
        addRow({indent = 1, bar = {value = a.done, max = a.total, r = 0.9, g = 0.7, b = 0.1}, height = 10, tooltip = tip})
    end
    for _, s in ipairs(a.next) do
        local icon, text, right, target = STEP_ICON[s.type] or ICON.objective, nil, nil, nil
        local where = s.location and s.location ~= "" and c("grey", "  " .. s.location) or ""
        if s.state == "pickup" then
            icon = ICON.pickup
            text = questName(s.name, s.level) .. c("grey", "  " .. (s.giver or "") .. (s.giverArea and (", " .. ns.Source.ZoneName(s.giverArea)) or ""))
            target = s.giver
        elseif s.state == "handin" or s.state == "log" then
            icon = ICON.turnin
            text = questName(s.name, s.level) .. where
            right = c("green", "in log")
        else
            local verb = s.type == "Kill" and "Kill " or (s.type == "Item" and "Get " or "")
            text = c("white", verb .. s.name) .. where
        end
        local questId, area = s.questId, s.giverArea
        addRow({indent = 1, icon = icon, text = text, right = right, target = target,
            tooltip = {s.name, s.type .. (s.location and s.location ~= "" and (" · " .. s.location) or ""),
                questId and "Click to show it on the map." or "Click to open the chain in Attune."},
            onClick = function()
                if questId then showQuest(questId, area) else openAttune() end
            end})
    end
    if a.status == "later" and #a.waiting > 0 then
        local w = a.waiting[1]
        addRow({indent = 1, icon = ICON.objective, text = c("dim", "Next: " .. w.name) .. c("grey", "  (level " .. (w.gate or "?") .. ")"),
            tooltip = tip, onClick = openAttune})
    end
    addRow({indent = 1, actions = {{"Attune", openAttune}}, height = 22})
end

local function renderAttuneOverview(plan, list)
    local groups = {ready = {}, later = {}, done = {}}
    for _, a in ipairs(list) do table.insert(groups[a.status], a) end
    if #groups.ready > 0 then
        addRow({text = c("head", "Ready for you"), font = "GameFontNormal", height = 18})
        for _, a in ipairs(groups.ready) do attuneCard(plan, a) end
    end
    if #groups.later > 0 then
        gap(6)
        table.sort(groups.later, function(x, y) return (x.opensAt or 99) < (y.opensAt or 99) end)
        if section("attLater", "Later", #groups.later, "not yet at your level", false) then
            for _, a in ipairs(groups.later) do attuneCard(plan, a) end
        end
    end
    if #groups.done > 0 then
        gap(6)
        if section("attDone", "Done", #groups.done, nil, false) then
            for _, a in ipairs(groups.done) do attuneCard(plan, a) end
        end
    end
end

local function renderAttunements(plan)
    if plan.attuneOverview then return renderAttuneOverview(plan, plan.attuneOverview) end
    local list = plan.attunementsAll
    if not list or #list == 0 then
        addRow({text = c("grey", "No attunement chains found for your character.")})
        return
    end
    local active, later, done = {}, {}, {}
    for _, a in ipairs(list) do
        if a.complete then done[#done + 1] = a elseif #a.next > 0 then active[#active + 1] = a else later[#later + 1] = a end
    end
    local function card(a, dim)
        local kind = a.kind == "raid" and "Raid attunement" or "Dungeon key"
        local status
        if a.complete then status = c("green", "done")
        elseif #a.next > 0 then status = c("green", "in progress")
        else
            local wait = waitText(plan, a.opensIn, (a.opensAt or 0) - (plan.level or 0))
            status = c("blue", "at " .. (a.opensAt or "?")) .. (wait and c("grey", ", " .. wait) or "")
        end
        gap(4)
        addRow({
            icon = a.icon or (a.kind == "raid" and ICON.raid or ICON.dungeon), iconSize = 28, height = 32, font = "GameFontNormal",
            text = c(dim and "dim" or "gold", a.name) .. "\n" .. c("grey", kind .. (a.total > 0 and string.format(" · %d of %d steps", a.done, a.total) or "")),
            right = status,
            tooltip = {a.name, kind, a.waitingOn and ("Next: " .. a.waitingOn.name .. " (level " .. (a.waitingOn.req or "?") .. ")") or nil},
        })
        if a.total > 0 and not a.complete then
            addRow({indent = 1, bar = {value = a.done, max = a.total, r = 0.9, g = 0.7, b = 0.1}, height = 10,
                tooltip = {string.format("%d of %d steps done", a.done, a.total)}})
        end
        for _, step in ipairs(a.next) do
            questRow(step, step.state == "log" and c("green", "in log") or nil, "Part of the " .. a.name .. " chain.")
        end
    end
    if #active > 0 then
        addRow({text = c("head", "Ready for you"), font = "GameFontNormal", height = 18})
        for _, a in ipairs(active) do card(a) end
    end
    if #later > 0 then
        gap(6)
        if section("attLater", "Later", #later, "not yet at your level", false) then
            for _, a in ipairs(later) do card(a, true) end
        end
    end
    if #done > 0 then
        gap(6)
        if section("attDone", "Done", #done, nil, false) then
            for _, a in ipairs(done) do card(a, true) end
        end
    end
end

---------------------------------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------------------------------

local TABS = {{key = "plan", label = "Plan"}, {key = "dungeons", label = "Dungeons"}, {key = "attunements", label = "Attunements"}}

-- Before the first plan: say what's happening, so an empty window doesn't look stuck.
local loadingSince, loadingTicker
local function renderLoading()
    for i = 1, used do rows[i]:Hide() end
    used, y = 0, 0
    gap(10)
    local secs = loadingSince and math.floor((GetTime and GetTime() or 0) - loadingSince) or 0
    addRow({text = c("head", "Planning your route") .. c("grey", secs > 0 and string.format("  %d s", secs) or ""),
        font = "GameFontNormal", height = 22})
    addRow({text = c("grey", "The first plan after logging in takes a few seconds while Pathwise reads "
        .. "your quest log and Questie's database. Later updates are quicker."), height = 44})
    content:SetHeight(math.max(y, 1))
end

function UI.Render(plan)
    lastPlan = plan or lastPlan
    if frame and not lastPlan then
        if not (InCombatLockdown and InCombatLockdown()) then renderLoading() end
        return
    end
    if loadingTicker and loadingTicker.Cancel then loadingTicker:Cancel() end
    loadingTicker = nil
    if not frame or not lastPlan then return end
    if InCombatLockdown and InCombatLockdown() then
        -- Secure rows can't be changed in combat: show this plan once the fight is over.
        pendingPlan = lastPlan
        return
    end
    pendingPlan = nil
    for i = 1, used do rows[i]:Hide() end
    used, y = 0, 0
    if lastPlan.error then
        addRow({text = c("warn", lastPlan.error), height = 32})
    elseif currentTab == "dungeons" then
        renderDungeons(lastPlan)
    elseif currentTab == "attunements" then
        renderAttunements(lastPlan)
    else
        renderPlan(lastPlan)
    end
    content:SetHeight(math.max(y, 1))
end

local function selectTab(key)
    currentTab = key
    ns.settings.tab = key
    for i, t in ipairs(TABS) do
        local tab = frame.tabs[i]
        if PanelTemplates_SetTab and frame.numTabs then
            if t.key == key then PanelTemplates_SetTab(frame, i) end
        elseif tab.LockHighlight then
            if t.key == key then tab:LockHighlight() else tab:UnlockHighlight() end
        end
    end
    if scroll and scroll.SetVerticalScroll then scroll:SetVerticalScroll(0) end
    UI.Render(lastPlan)
end

function UI.ShowTab(key)
    if not frame then return end
    if not frame:IsShown() then UI.Toggle(true) end
    selectTab(key)
end

function UI.ResetPosition()
    if not frame then return end
    frame:ClearAllPoints()
    frame:SetPoint("RIGHT", UIParent, "RIGHT", -60, 60)
end

-- The game's own window: ButtonFrameTemplate on Forever, with fallbacks if a template is missing.
local function createWindow()
    local win
    for _, template in ipairs({"ButtonFrameTemplate", "PortraitFrameTemplate", "BasicFrameTemplateWithInset"}) do
        local ok, created = pcall(CreateFrame, "Frame", "PathwiseFrame", UIParent, template)
        if ok and created then win = created break end
    end
    if not win then
        win = CreateFrame("Frame", "PathwiseFrame", UIParent, "BackdropTemplate")
        win:SetBackdrop({
            bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
            edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
            tile = true, tileSize = 32, edgeSize = 24, insets = {left = 6, right = 6, top = 6, bottom = 6},
        })
    end
    return win
end

local function createTabs()
    frame.tabs = {}
    for i, t in ipairs(TABS) do
        local name = "PathwiseFrameTab" .. i
        local tab
        for _, template in ipairs({"PanelTabButtonTemplate", "CharacterFrameTabButtonTemplate", "UIPanelButtonTemplate"}) do
            local ok, created = pcall(CreateFrame, "Button", name, frame, template)
            if ok and created then tab = created break end
        end
        tab:SetID(i)
        tab:SetText(t.label)
        if PanelTemplates_TabResize then pcall(PanelTemplates_TabResize, tab, 0) end
        if (tab:GetWidth() or 0) < 40 then tab:SetSize(90, 24) end
        if i == 1 then
            tab:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 12, 2)
        else
            tab:SetPoint("LEFT", frame.tabs[i - 1], "RIGHT", -14, 0)
        end
        tab:SetScript("OnClick", ns.Safe("tab", function() selectTab(t.key) end))
        frame.tabs[i] = tab
    end
    if PanelTemplates_SetNumTabs then
        pcall(PanelTemplates_SetNumTabs, frame, #TABS)
    end
end

---A template's child region, if the template has it (a table); nil otherwise.
local function part(v) return type(v) == "table" and v or nil end

function UI.Create()
    if frame then return end
    frame = createWindow()
    frame:SetSize(WIDTH, ns.settings.height or HEIGHT)
    -- Taller or shorter by dragging the bottom-right corner, for long routes.
    if frame.SetResizable then
        frame:SetResizable(true)
        if frame.SetResizeBounds then frame:SetResizeBounds(WIDTH, 360, WIDTH, 1400)
        elseif frame.SetMinResize then frame:SetMinResize(WIDTH, 360); frame:SetMaxResize(WIDTH, 1400) end
        local grip = CreateFrame("Button", nil, frame)
        frame.grip = grip
        grip:SetSize(16, 16)
        grip:SetPoint("BOTTOMRIGHT", -4, 4)
        grip:SetFrameLevel((frame:GetFrameLevel() or 0) + 10)
        if grip.SetNormalTexture then
            grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
            grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
            grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
        end
        -- The window holds secure buttons, so it can't be moved or resized during a fight; a drag that runs
        -- into one ends when the fight does (PLAYER_REGEN_ENABLED below).
        grip:SetScript("OnMouseDown", function()
            if InCombatLockdown and InCombatLockdown() then return end
            frame.sizing = true
            frame:StartSizing("BOTTOMRIGHT")
        end)
        grip:SetScript("OnMouseUp", function()
            if not frame.sizing then return end
            if InCombatLockdown and InCombatLockdown() then frame.stopPending = true return end
            frame.sizing = nil
            frame:StopMovingOrSizing()
            ns.settings.height = math.floor(frame:GetHeight() + 0.5)
            local point, _, relPoint, x, y_ = frame:GetPoint()
            ns.settings.point = {point, relPoint, x, y_}
        end)
    end
    frame:SetFrameStrata("MEDIUM")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self)
        if InCombatLockdown and InCombatLockdown() then return end
        self.moving = true
        self:StartMoving()
    end)
    frame:SetScript("OnDragStop", function(self)
        if not self.moving then return end
        if InCombatLockdown and InCombatLockdown() then self.stopPending = true return end
        self.moving = nil
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y_ = self:GetPoint()
        ns.settings.point = {point, relPoint, x, y_}
    end)
    frame:RegisterEvent("PLAYER_REGEN_ENABLED")
    frame:SetScript("OnEvent", ns.Safe("window", function(self, event)
        if event == "UNIT_PORTRAIT_UPDATE" then
            local portrait = part(self.portrait) or (part(self.PortraitContainer) and part(self.PortraitContainer.portrait))
            if portrait and SetPortraitTexture then SetPortraitTexture(portrait, "player") end
            return
        end
        -- The fight is over: finish a move or resize it interrupted, and show the plan it held back.
        if self.stopPending then
            self.stopPending = nil
            if self.sizing and self.grip then self.grip:GetScript("OnMouseUp")(self.grip)
            elseif self.moving then self:GetScript("OnDragStop")(self) end
        end
        if pendingPlan then
            UI.Render(pendingPlan)
        end
    end))

    local title = part(frame.TitleText) or (part(frame.TitleContainer) and part(frame.TitleContainer.TitleText))
    if title then title:SetText("Pathwise") else
        title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        title:SetPoint("TOP", 0, -6)
        title:SetText("Pathwise")
    end
    local portrait = part(frame.portrait) or (part(frame.PortraitContainer) and part(frame.PortraitContainer.portrait))
    if portrait and SetPortraitTexture then
        SetPortraitTexture(portrait, "player")
        if frame.RegisterUnitEvent then frame:RegisterUnitEvent("UNIT_PORTRAIT_UPDATE", "player") end
    end

    -- A plain hide: the stock close button goes through HideUIPanel, which combat blocks.
    local close = part(frame.CloseButton) or part(frame.closeButton)
        or (part(frame.TitleContainer) and part(frame.TitleContainer.CloseButton))
    if not close then
        close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", 2, 2)
    end
    close:SetScript("OnClick", function() UI.Toggle(false) end)

    local refresh = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    refresh:SetSize(64, 20)
    refresh:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -8, -28)
    refresh:SetText("Refresh")
    refresh:SetScript("OnClick", function() ns.Refresh(true) end)
    frame.refreshButton = refresh

    local inset = part(frame.Inset) or frame
    scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", inset, "TOPLEFT", 8, part(frame.Inset) and -28 or -54)
    scroll:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -26, 6)
    content = CreateFrame("Frame", nil, scroll)
    content:SetSize(WIDTH - 50, 1)
    scroll:SetScrollChild(content)

    createTabs()

    local p = ns.settings.point
    if p then
        frame:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    else
        UI.ResetPosition()
    end
    frame:SetShown(ns.settings.shown)
    currentTab = ns.settings.tab or "plan"
    selectTab(currentTab)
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

-- The Dungeons window became the Dungeons tab; /pw dg and older calls land there.
ns.DungeonsUI = {
    Toggle = function() UI.ShowTab("dungeons") end,
    Render = function() end,
}

---While a re-plan runs, the Refresh button says so.
function UI.SetBusy(busy)
    local b = frame and frame.refreshButton
    if not b then return end
    b:SetText(busy and "Planning" or "Refresh")
    -- No plan yet: the loading message, with the seconds counting up.
    if busy and not lastPlan then
        loadingSince = loadingSince or (GetTime and GetTime() or 0)
        UI.Render()
        if not loadingTicker and C_Timer and C_Timer.NewTicker then
            loadingTicker = C_Timer.NewTicker(1, function()
                if lastPlan then
                    if loadingTicker and loadingTicker.Cancel then loadingTicker:Cancel() end
                    loadingTicker = nil
                elseif frame and frame:IsShown() then
                    UI.Render()
                end
            end)
        end
    end
end
