-- Pathwise: the Dungeons window. Every dungeon you can run now or soon (Rec.DungeonOverview), with how
-- long until you're in it or past it, and each of its quests: in your log, where to pick it up, what it
-- is waiting on, or done. Plain frames (no secure buttons), so it can update in combat too.
local _, ns = ...

local DungeonsUI = {}
ns.DungeonsUI = DungeonsUI

local WIDTH, MAX_HEIGHT, ROW_HEIGHT = 440, 520, 15
local frame, content
local rows, used = {}, 0
local lastPlan

local COLOR = {
    header = "ffd100", dungeon = "ff9966", now = "33ff99", soon = "88bbff", warn = "ff8040", note = "a0a0a0",
    log = "33ff99", available = "88bbff", locked = "8c8c8c", done = "666666", text = "ffffff",
}
local function c(key, text) return "|cff" .. COLOR[key] .. text .. "|r" end

local function duration(seconds)
    if not seconds then return nil end
    if seconds < 60 then return "<1 min" end
    local minutes = math.floor(seconds / 60 + 0.5)
    if minutes < 60 then return minutes .. " min" end
    return string.format("%d h %d min", math.floor(minutes / 60), minutes % 60)
end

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
        row:SetScript("OnClick", ns.Safe("dungeon click", function(self) if self.onClick then self.onClick() end end))
        rows[used] = row
    end
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -(used - 1) * ROW_HEIGHT)
    row:SetPoint("RIGHT", content, "RIGHT")
    row:Show()
    return row
end

local function addLine(text, indent, tooltip, onClick)
    local row = getRow()
    row.text:SetPoint("LEFT", (indent or 0) * 12, 0)
    row.text:SetText(text)
    row.tooltip, row.onClick = tooltip, onClick
    row:EnableMouse(tooltip ~= nil or onClick ~= nil)
end

local STATE_TEXT = {log = "in your log", available = "pick up", locked = "later", done = "done"}

local function questLine(q, d)
    local label = string.format("[%d] %s", q.level or 0, q.name)
    local tip = {label}
    local line
    if q.state == "log" then
        line = c("log", "In log  ") .. label
        tip[#tip + 1] = "In your quest log: do it during the " .. d.name .. " run."
    elseif q.state == "available" then
        local where = q.giverArea and ns.Source.ZoneName(q.giverArea) or "?"
        line = c("available", "Pick up  ") .. label .. c("note", "  " .. (q.giver or "?") .. ", " .. where)
        tip[#tip + 1] = "Pick it up before you go: " .. (q.giver or "?") .. " in " .. where .. "."
        if d.target then tip[#tip + 1] = c("now", "It's in your plan, on the way to the entrance.") end
    elseif q.state == "locked" then
        line = c("locked", "Later  " .. label .. "  (" .. (q.why or "?") .. ")")
        tip[#tip + 1] = "Not offered to you yet: " .. (q.why or "?") .. "."
        if q.giver then
            tip[#tip + 1] = "From " .. q.giver .. (q.giverArea and (" in " .. ns.Source.ZoneName(q.giverArea)) or "")
        end
    else
        line = c("done", "Done  " .. label)
    end
    tip[#tip + 1] = "Click to show it" .. (q.state == "log" and " in your quest log and" or "") .. " on the map."
    return line, tip
end

function DungeonsUI.Render(plan)
    lastPlan = plan or lastPlan
    if not frame or not frame:IsShown() or not lastPlan then return end
    for i = 1, used do rows[i]:Hide() end
    used = 0
    local list = lastPlan.dungeonOverview
    if not list then
        addLine(c("note", "Reading the quest database..."))
    elseif #list == 0 then
        addLine(c("note", "No dungeons at or near your level."))
    end
    local target = lastPlan.dungeonTarget
    local shownSoon = false
    for i, d in ipairs(list or {}) do
        if d.status == "soon" and not shownSoon then
            shownSoon = true
            if i > 1 then addLine("") end
            addLine(c("header", "Coming up"))
        elseif i == 1 then
            addLine(c("header", "At your level now"))
        end
        d.target = target and target.name == d.name
        local counts = {log = 0, available = 0, locked = 0, done = 0}
        for _, q in ipairs(d.quests) do counts[q.state] = counts[q.state] + 1 end
        local status
        if d.status == "soon" then
            status = c("soon", string.format("opens at %d", d.minLevel)) .. (d.opensIn and c("note", ", in about " .. duration(d.opensIn)) or "")
        elseif d.lastChance then
            status = c("warn", "last chance")
        else
            status = c("now", "now") .. (d.outlevelIn and c("note", ", outlevel in about " .. duration(d.outlevelIn)) or "")
        end
        local line = c("dungeon", d.name) .. c("note", string.format("  %d-%d  ", d.minLevel, d.maxLevel)) .. status
        if d.target then line = line .. c("now", "  (in your plan)") end
        local tip = {d.name .. string.format(" (%d-%d)", d.minLevel, d.maxLevel)}
        if d.entranceAreaId then tip[#tip + 1] = "Entrance in " .. ns.Source.ZoneName(d.entranceAreaId) end
        tip[#tip + 1] = string.format("Quests: %d in your log, %d to pick up, %d later, %d done",
            counts.log, counts.available, counts.locked, counts.done)
        if d.target then tip[#tip + 1] = c("now", "Your plan picks up its quests and takes you to the entrance.") end
        tip[#tip + 1] = "Click to open the map at its entrance."
        local entrance = d.entranceAreaId
        addLine(line, 0, tip, function() if ns.UI and ns.UI.OpenMap then ns.UI.OpenMap(entrance) end end)
        if #d.quests == 0 then
            addLine(c("note", "No quests for you here: worth a run for the practice and the gear."), 1)
        end
        for _, q in ipairs(d.quests) do
            local qline, qtip = questLine(q, d)
            local questId, area = q.questId, q.giverArea
            addLine(qline, 1, qtip, function() if ns.UI and ns.UI.ShowQuest then ns.UI.ShowQuest(questId, area) end end)
        end
    end
    content:SetHeight(math.max(used * ROW_HEIGHT, 1))
    frame:SetHeight(math.min(MAX_HEIGHT, used * ROW_HEIGHT + 44))
end

local function create()
    frame = CreateFrame("Frame", "PathwiseDungeonsFrame", UIParent, "BackdropTemplate")
    frame:SetSize(WIDTH, 200)
    frame:SetFrameStrata("MEDIUM")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 14,
        insets = {left = 3, right = 3, top = 3, bottom = 3},
    })
    frame:SetBackdropColor(0.05, 0.05, 0.08, 0.9)
    frame:SetBackdropBorderColor(0.4, 0.4, 0.45, 1)
    frame:SetPoint("CENTER", UIParent, "CENTER", -200, 40)
    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", 10, -9)
    title:SetText("Pathwise: Dungeons")
    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", 2, 2)
    local scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 10, -30)
    scroll:SetPoint("BOTTOMRIGHT", -28, 10)
    content = CreateFrame("Frame", nil, scroll)
    content:SetSize(WIDTH - 40, 1)
    scroll:SetScrollChild(content)
    frame:Hide()
end

function DungeonsUI.Toggle()
    if not frame then create() end
    frame:SetShown(not frame:IsShown())
    if frame:IsShown() then DungeonsUI.Render() end
end
