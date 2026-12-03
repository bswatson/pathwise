-- Quest Log Router: a small button that targets who or what your next stop is about: the quest giver to pick
-- it up from, the NPC to hand it in to, or the mobs its objective sends you after. Click it, or bind
-- a key to it (Key Bindings > AddOns > Quest Log Router). Addons can only target through a secure button you
-- press, and its target can't change during a fight: it catches up once the fight is over.
local _, ns = ...

local Target = {}
ns.Target = Target

local MAX_NAMES = 4
local frame, button
local pendingNames -- names to set once combat ends

BINDING_HEADER_QUESTLOGROUTER = "Quest Log Router"
_G["BINDING_NAME_CLICK QuestLogRouterTargetButton:LeftButton"] = "Target the next quest NPC or mob"

local function inCombat() return InCombatLockdown and InCombatLockdown() end

---Who or what to target for a stop: its NPCs (to pick up from or hand in to) and its objectives' mobs.
---NPCs come last, so when one is in range it wins (each /target line replaces the last that worked).
function Target.NamesFor(stop)
    local mobs, npcs, seen = {}, {}, {}
    local function add(list, name)
        if type(name) == "string" and name ~= "" and not seen[name] then
            seen[name] = true
            list[#list + 1] = name
        end
    end
    for _, step in ipairs(stop and stop.steps or {}) do
        local t = step.task
        if t.kind == "pickup" or t.kind == "turnin" or t.kind == "flightpath" or t.kind == "trainer" then
            add(npcs, t.who)
        elseif t.kind == "objective" and t.need and not t.bought then
            local list = (t.need.kind == "kill" or t.need.kind == "talk") and t.need.mobs
                or (t.need.kind == "item" and (t.mainDrops or t.need.drops)) or nil
            for _, m in ipairs(list or {}) do add(t.need.kind == "talk" and npcs or mobs, m.name) end
        end
    end
    local names = {}
    for _, n in ipairs(mobs) do names[#names + 1] = n end
    for _, n in ipairs(npcs) do names[#names + 1] = n end
    while #names > MAX_NAMES do table.remove(names, 1) end -- keep the NPCs
    return names
end

---The macro that targets them: the last one in range wins.
function Target.Macro(names)
    if #names == 0 then return nil end
    local lines = {"/cleartarget"}
    for _, n in ipairs(names) do lines[#lines + 1] = "/targetexact " .. n end
    return table.concat(lines, "\n")
end

local function apply(names)
    if not button then return end
    if inCombat() then pendingNames = names return end
    pendingNames = nil
    local macro = Target.Macro(names)
    button:SetAttribute("type", macro and "macro" or nil)
    button:SetAttribute("macrotext", macro)
    button.names = names
    local label = #names == 0 and "|cff808080Nothing to target|r"
        or ("Target: |cffffffff" .. names[#names] .. "|r" .. (#names > 1 and ("|cff808080 +" .. (#names - 1) .. "|r") or ""))
    if button.label then button.label:SetText(label) end
end

local function create()
    if frame then return end
    frame = CreateFrame("Frame", "QuestLogRouterTargetFrame", UIParent, "BackdropTemplate")
    frame:SetSize(220, 30)
    frame:SetFrameStrata("MEDIUM")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    -- It holds a secure button, so it can't be moved during a fight: a drag that runs into one ends
    -- when the fight does.
    frame:SetScript("OnDragStart", function(self)
        if inCombat() or self.docked then return end
        self.moving = true
        self:StartMoving()
    end)
    frame:SetScript("OnDragStop", function(self)
        if not self.moving then return end
        if inCombat() then self.stopPending = true return end
        self.moving, self.stopPending = nil, nil
        self:StopMovingOrSizing()
        local point, _, rel, x, y = self:GetPoint()
        ns.settings.targetPoint = {point, rel, x, y}
    end)
    if ns.Theme then ns.Theme.Panel(frame, {0.106, 0.118, 0.141, 0.92}, ns.Theme.C.border) end
    local p = ns.settings.targetPoint
    frame:ClearAllPoints()
    if type(p) == "table" and p[1] then
        frame:SetPoint(p[1], UIParent, p[2] or p[1], p[3] or 0, p[4] or 0)
    else
        frame:SetPoint("TOP", UIParent, "TOP", 0, -140)
    end

    button = CreateFrame("Button", "QuestLogRouterTargetButton", frame, "SecureActionButtonTemplate")
    button:SetPoint("TOPLEFT", 4, -4)
    button:SetPoint("BOTTOMRIGHT", -4, 4)
    button:RegisterForClicks("AnyUp", "AnyDown")
    local hl = button:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.06)
    button.label = button:CreateFontString(nil, "OVERLAY")
    button.label:SetFontObject(ns.Theme and ns.Theme.Font("body") or "GameFontNormalSmall")
    button.label:SetPoint("LEFT", 6, 0)
    button.label:SetPoint("RIGHT", -6, 0)
    button.label:SetJustifyH("LEFT")
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText("Quest Log Router: target", 1, 0.82, 0)
        local names = self.names or {}
        if #names == 0 then
            GameTooltip:AddLine("Nothing to target at your next stop.", 1, 1, 1, true)
        else
            GameTooltip:AddLine("Targets whichever of these is nearby (the last one first):", 1, 1, 1, true)
            for i = #names, 1, -1 do GameTooltip:AddLine("  " .. names[i], 1, 1, 1) end
        end
        GameTooltip:AddLine("Bind a key to it under Key Bindings > AddOns > Quest Log Router. It sits on the guide (drag the guide to move both); /qlr target hides it.",
            0.5, 0.5, 0.5, true)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    button:RegisterForDrag("LeftButton")
    button:SetScript("OnDragStart", function() frame:GetScript("OnDragStart")(frame) end)
    button:SetScript("OnDragStop", function() frame:GetScript("OnDragStop")(frame) end)

    frame:RegisterEvent("PLAYER_REGEN_ENABLED")
    frame:SetScript("OnEvent", ns.Safe("target", function()
        if pendingNames then apply(pendingNames) end
        if frame.wantShown ~= nil then Target.Show(frame.wantShown) end
        if frame.stopPending then frame:GetScript("OnDragStop")(frame) end
    end))
    apply({})
end

function Target.Button() return button end

---Sits on top of `guide` (the guide's frame), as wide as it; nil puts it back where you left it.
---Out of combat only (it's a secure frame). Placed by screen position, not anchored, so the guide
---itself stays free to change during a fight.
function Target.Dock(guide)
    if not frame or inCombat() then return end
    frame:ClearAllPoints()
    local left, top = guide and guide.GetLeft and guide:GetLeft(), guide and guide.GetTop and guide:GetTop()
    if guide and type(left) == "number" and type(top) == "number" then
        local scale = (guide.GetEffectiveScale and guide:GetEffectiveScale() or 1) / (frame.GetEffectiveScale and frame:GetEffectiveScale() or 1)
        frame:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", left * scale, top * scale + 4)
        local w = guide.GetWidth and guide:GetWidth()
        if type(w) == "number" then frame:SetWidth(w * scale) end
        frame.docked = true
    else
        frame.docked = nil
        frame:SetWidth(220)
        local p = ns.settings.targetPoint
        if type(p) == "table" and p[1] then
            frame:SetPoint(p[1], UIParent, p[2] or p[1], p[3] or 0, p[4] or 0)
        else
            frame:SetPoint("TOP", UIParent, "TOP", 0, -140)
        end
    end
end

---Shows or hides the button (the setting); deferred to after a fight.
function Target.Show(show)
    create()
    if inCombat() then frame.wantShown = show return end
    frame.wantShown = nil
    frame:SetShown(show and true or false)
end

---After each plan: target what the stop you're heading for is about (the one you're being guided to,
---else the first).
function Target.Update(plan)
    if not ns.settings.targetButton then
        if frame then Target.Show(false) end
        return
    end
    create()
    if not frame:IsShown() and frame.wantShown == nil then Target.Show(true) end
    if not plan or plan.error or not plan.stops then return apply({}) end
    local index = ns.Waypoint and ns.Waypoint.GuidedFrom and ns.Waypoint.GuidedFrom(plan.stops) or 1
    apply(Target.NamesFor(plan.stops[index] or plan.stops[1]))
end
