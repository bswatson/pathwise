-- Quest Log Router: the look shared by the planner, the guide and the target button. Flat dark panels with a
-- thin border, gold for headings, blue for actions, purple for a dungeon run you chose. Yellow, orange
-- and red stay the quest log's difficulty colours (Panel.lua's questColor), and are used for nothing else.
local _, ns = ...

local Theme = {}
ns.Theme = Theme

-- r, g, b, a (0-1)
Theme.C = {
    bg = {0.047, 0.051, 0.063, 0.96},      -- window
    panel = {0.082, 0.090, 0.110, 1},      -- cards
    panelAlt = {0.067, 0.075, 0.090, 1},   -- side columns
    hover = {0.122, 0.133, 0.161, 1},
    selected = {0.110, 0.137, 0.188, 1},
    border = {0.165, 0.176, 0.208, 1},
    line = {0.137, 0.149, 0.176, 1},
    text = {0.91, 0.90, 0.88, 1},
    textDim = {0.66, 0.65, 0.62, 1},
    textMute = {0.56, 0.55, 0.52, 1},
    gold = {0.90, 0.76, 0.42, 1},
    blue = {0.49, 0.75, 1.00, 1},
    blueBg = {0.122, 0.208, 0.314, 1},
    blueEdge = {0.184, 0.353, 0.525, 1},
    run = {0.73, 0.64, 1.00, 1},
    runBg = {0.102, 0.086, 0.188, 1},
    runEdge = {0.290, 0.239, 0.478, 1},
    green = {0.55, 0.82, 0.49, 1},
    warn = {0.94, 0.48, 0.42, 1},
    xp = {0.61, 0.42, 0.88, 1},
    track = {0.137, 0.145, 0.169, 1},
}

-- Hex versions for inline colour codes in text.
Theme.HEX = {
    head = "e6c26b", text = "e8e6e1", dim = "a9a69e", mute = "8f8c85", blue = "7cc0ff", run = "b9a2ff",
    green = "8bd17c", warn = "f07a6a", gold = "e5c26b",
}

local WHITE = "Interface\\Buttons\\WHITE8x8"
Theme.WHITE = WHITE
Theme.FONT = (STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF")
Theme.FONT_NUMBER = "Fonts\\ARIALN.TTF"

-- Font objects, made once: title, heading, body, small, label (small capitals feel).
local fonts = {}
local function font(name, path, size, flags, color)
    if fonts[name] then return fonts[name] end
    local f = CreateFont and CreateFont("QuestLogRouter" .. name)
    if f and f.SetFont then
        f:SetFont(path, size, flags or "")
        if f.SetTextColor and color then f:SetTextColor(color[1], color[2], color[3], color[4] or 1) end
        if f.SetShadowOffset then f:SetShadowOffset(1, -1) end
        if f.SetShadowColor then f:SetShadowColor(0, 0, 0, 0.8) end
    end
    fonts[name] = f or "GameFontHighlightSmall"
    return fonts[name]
end

function Theme.Font(kind)
    local C = Theme.C
    if kind == "title" then return font("Title", Theme.FONT, 16, nil, C.gold)
    elseif kind == "heading" then return font("Heading", Theme.FONT, 14, nil, C.text)
    elseif kind == "small" then return font("Small", Theme.FONT, 11, nil, C.textDim)
    elseif kind == "label" then return font("Label", Theme.FONT, 10, nil, C.textMute)
    elseif kind == "big" then return font("Big", Theme.FONT, 18, nil, C.text)
    end
    return font("Body", Theme.FONT, 12, nil, C.text)
end

---Gives a frame a flat fill and a 1px border (BackdropTemplate where the frame has it).
function Theme.Panel(f, fill, edge)
    fill, edge = fill or Theme.C.panel, edge or Theme.C.border
    if f.SetBackdrop then
        f:SetBackdrop({bgFile = WHITE, edgeFile = WHITE, edgeSize = 1})
        f:SetBackdropColor(fill[1], fill[2], fill[3], fill[4] or 1)
        f:SetBackdropBorderColor(edge[1], edge[2], edge[3], edge[4] or 1)
    else
        local t = f:CreateTexture(nil, "BACKGROUND")
        t:SetAllPoints()
        t:SetColorTexture(fill[1], fill[2], fill[3], fill[4] or 1)
    end
    return f
end

---A solid texture (a bar, a line, a highlight).
function Theme.Fill(parent, color, layer)
    local t = parent:CreateTexture(nil, layer or "BACKGROUND")
    t:SetColorTexture(color[1], color[2], color[3], color[4] or 1)
    return t
end

local KINDS = {
    primary = {fill = "blueBg", edge = "blueEdge", text = {0.91, 0.95, 1, 1}},
    run = {fill = "runBg", edge = "runEdge", text = {0.94, 0.91, 1, 1}},
    plain = {fill = nil, edge = "border", text = {0.79, 0.78, 0.75, 1}},
}

---A flat button: `kind` "primary" (blue), "run" (purple) or "plain" (outline).
function Theme.Button(parent, label, kind, onClick, template)
    local b = CreateFrame("Button", nil, parent, template or "BackdropTemplate")
    b:SetHeight(22)
    b.text = b:CreateFontString(nil, "OVERLAY")
    b.text:SetFontObject(Theme.Font("small"))
    b.text:SetPoint("CENTER")
    Theme.StyleButton(b, kind)
    b.hover = Theme.Fill(b, {1, 1, 1, 0.06}, "HIGHLIGHT") -- shown by the game while the mouse is over it
    b.hover:SetAllPoints()
    Theme.SetButton(b, label, onClick)
    return b
end

function Theme.StyleButton(b, kind)
    local k = KINDS[kind or "plain"] or KINDS.plain
    local C = Theme.C
    Theme.Panel(b, k.fill and C[k.fill] or {0, 0, 0, 0}, C[k.edge])
    if b.text and b.text.SetTextColor then b.text:SetTextColor(k.text[1], k.text[2], k.text[3], 1) end
    b.kind = kind
end

---Sets a button's label and click, and sizes it to the label.
function Theme.SetButton(b, label, onClick)
    b.text:SetText(label or "")
    local w = b.text.GetStringWidth and b.text:GetStringWidth()
    b:SetWidth(type(w) == "number" and w > 0 and math.max(48, math.floor(w + 22)) or 80)
    b.fn = onClick
    b:SetScript("OnClick", ns.Safe("button", function(self) if self.fn then self.fn() end end))
end

---A thin progress bar: returns the frame; set it with Theme.SetBar(bar, value, max, color).
function Theme.Bar(parent, height)
    local bar = CreateFrame("Frame", nil, parent)
    bar:SetHeight(height or 3)
    bar.track = Theme.Fill(bar, Theme.C.track)
    bar.track:SetAllPoints()
    bar.fill = Theme.Fill(bar, Theme.C.green, "ARTWORK")
    bar.fill:SetPoint("TOPLEFT")
    bar.fill:SetPoint("BOTTOMLEFT")
    bar.fill:SetWidth(1)
    return bar
end

function Theme.SetBar(bar, value, max, color)
    local w = bar.GetWidth and bar:GetWidth()
    if type(w) ~= "number" then w = 0 end
    local frac = (max and max > 0) and math.max(0, math.min(1, (value or 0) / max)) or 0
    color = color or Theme.C.green
    bar.fill:SetColorTexture(color[1], color[2], color[3], color[4] or 1)
    bar.fill:SetWidth(math.max(0.001, w * frac))
    bar.fill:SetShown(frac > 0)
    bar.frac = frac
end

---"|cff...text|r" in one of Theme.HEX's colours (or a hex).
function Theme.T(key, text)
    return "|cff" .. (Theme.HEX[key] or key) .. tostring(text) .. "|r"
end
