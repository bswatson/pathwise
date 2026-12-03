-- Quest Log Router: its own errors are caught and logged instead of popping up mid-fight.
-- Every entry point (events, timers, slash commands, clicks, background jobs) runs through ns.Safe, which
-- catches an error, keeps it (message, stack, time, how often) in QuestLogRouterDB.errors, and says so once in
-- chat. /qlr errors opens a window with the log, selected and ready to copy (Ctrl+C).
local _, ns = ...

local MAX_ERRORS = 30
local CHAT_EVERY = 60 -- seconds between chat notices

local lastNotice = -CHAT_EVERY
local box

local function log()
    if type(QuestLogRouterDB) ~= "table" then return nil end
    QuestLogRouterDB.errors = QuestLogRouterDB.errors or {}
    return QuestLogRouterDB.errors
end

---Records an error. Repeats of the same message are counted, not stored again.
function ns.LogError(where, message, stack)
    message = tostring(message)
    local list = log()
    if list then
        local found
        for _, e in ipairs(list) do
            if e.message == message then found = e break end
        end
        if found then
            found.count = found.count + 1
            found.last = date and date("%Y-%m-%d %H:%M:%S") or ""
        else
            table.insert(list, 1, {where = where, message = message, stack = stack or "", count = 1, version = ns.VERSION,
                first = date and date("%Y-%m-%d %H:%M:%S") or "", last = date and date("%Y-%m-%d %H:%M:%S") or ""})
            while #list > MAX_ERRORS do table.remove(list) end
        end
    end
    local now = GetTime and GetTime() or 0
    if now - lastNotice >= CHAT_EVERY and DEFAULT_CHAT_FRAME then
        lastNotice = now
        DEFAULT_CHAT_FRAME:AddMessage("|cff66ccffQuest Log Router|r: hit an error (logged, the game is unaffected). Type /qlr errors to see it, or /qlr bug to report it.")
    end
end

local function handler(err)
    return {err = err, stack = debugstack and debugstack(2) or ""}
end

---Wraps a function so an error inside it is logged instead of raised.
function ns.Safe(where, fn)
    return function(...)
        local args, n = {...}, select("#", ...)
        local ok, res = xpcall(function() return fn(unpack(args, 1, n)) end, handler)
        if not ok then
            ns.LogError(where, res.err, res.stack)
        end
    end
end

---The log as plain text, newest first.
function ns.ErrorText()
    local list = log() or {}
    if #list == 0 then return "No Quest Log Router errors logged." end
    local lines = {}
    for _, e in ipairs(list) do
        lines[#lines + 1] = string.format("[%s] x%d in %s (first %s, version %s)", e.last, e.count, e.where, e.first,
            tostring(e.version or "before versions were logged"))
        lines[#lines + 1] = e.message
        lines[#lines + 1] = e.stack
        lines[#lines + 1] = ""
    end
    return table.concat(lines, "\n")
end

function ns.ClearErrors()
    if type(QuestLogRouterDB) == "table" then QuestLogRouterDB.errors = {} end
end

---Opens a window holding `text`, all of it selected, ready for Ctrl+C.
function ns.ShowCopyWindow(titleText, text)
    if not box then
        local f = CreateFrame("Frame", "QuestLogRouterErrorLog", UIParent, "BackdropTemplate")
        f:SetSize(640, 420)
        f:SetPoint("CENTER")
        f:SetFrameStrata("DIALOG")
        f:SetMovable(true)
        f:EnableMouse(true)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", f.StartMoving)
        f:SetScript("OnDragStop", f.StopMovingOrSizing)
        f:SetBackdrop({
            bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 14,
            insets = {left = 3, right = 3, top = 3, bottom = 3},
        })
        f:SetBackdropColor(0.05, 0.05, 0.08, 0.95)
        local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        title:SetPoint("TOPLEFT", 10, -9)
        f.title = title
        local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", 2, 2)
        local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT", 10, -30)
        scroll:SetPoint("BOTTOMRIGHT", -30, 10)
        local edit = CreateFrame("EditBox", nil, scroll)
        edit:SetMultiLine(true)
        edit:SetFontObject("ChatFontNormal")
        edit:SetWidth(590)
        edit:SetAutoFocus(true)
        edit:SetScript("OnEscapePressed", function() f:Hide() end)
        scroll:SetScrollChild(edit)
        f.edit = edit
        box = f
    end
    box.title:SetText(titleText .. " - press Ctrl+C to copy")
    box.edit:SetText(text)
    box:Show()
    box.edit:SetFocus()
    box.edit:HighlightText()
end

---Opens a window with the error log, ready to copy.
function ns.ShowErrors()
    ns.ShowCopyWindow("Quest Log Router errors", ns.ErrorText())
end
