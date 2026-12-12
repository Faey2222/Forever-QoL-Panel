local _, ns = ...

-- Quest comparison: one window for the whole group (the members using this addon). A row per quest anyone holds,
-- a column per member: who has it (with progress), who is done, who turned it in, who lacks it, who cannot take it.
-- The quests someone lacks come first, so one look says "who has it, who is missing it". The ready check's own
-- icons: green tick (has it), red cross (lacks it), question mark (no answer). Grouped by zone (yours first); the
-- quests the group works on (its window) carry a golden mark. A click on a row shares your quest with those who
-- lack it (if the game lets you share it). Opened from the group window's title bar, the panel element's menu and
-- with /fqp compare.
local CMP = {}
ns.Compare = CMP

local L = ns.L
local T
local function db() return ns.db.together end
local function me() return (UnitName("player")) end

local TITLE_W, COL_W, ROW_H, HEAD_H, ZONE_H, PAD = 300, 96, 24, 118, 22, 16
local MAX_ROWS_H = 480
local GOLD = { 1, 0.82, 0.25 }

local ICONS = {
    has = "Interface\\RaidFrame\\ReadyCheck-Ready",
    done = "Interface\\RaidFrame\\ReadyCheck-Ready",
    missing = "Interface\\RaidFrame\\ReadyCheck-NotReady",
    unable = "Interface\\RaidFrame\\ReadyCheck-NotReady",
    turned = "Interface\\RaidFrame\\ReadyCheck-Ready",
    unknown = "Interface\\RaidFrame\\ReadyCheck-Waiting",
}

-- the members compared: you first, then the group's members using the addon (by name)
function CMP.Columns()
    local cols = { me() }
    local roster = T.Roster()
    local others = {}
    for name in pairs(roster) do
        if T.members[name] or (ns.Comm.seen and ns.Comm.seen[name]) then others[#others + 1] = name end
    end
    table.sort(others)
    for _, n in ipairs(others) do cols[#cols + 1] = n end
    return cols
end

-- one member's state for a quest: kind, progress text (for the tooltip)
function CMP.Cell(name, id)
    if name == me() then
        local q = T.mine[id]
        if q then return q.done and "done" or "has", q.prog end
        -- not in your log: turned in already (the game remembers it), else missing
        local f = (C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted) or IsQuestFlaggedCompleted
        if f then
            local ok, yes = pcall(f, id)
            if ok and yes and not ns.Secret(yes) then return "turned" end
        end
        return "missing"
    end
    local stale = T:StaleReason(name)
    local m = T.members[name]
    local q = m and m.quests[id]
    if q then return q.done and "done" or "has", q.prog, stale end
    if T.turnedIn[name] and T.turnedIn[name][id] then return "turned" end
    local b = T.blocked[name] and T.blocked[name][id]
    if b == "has" then return "turned" end
    if b == "no" then return "unable" end
    if stale or not m then return "unknown", nil, stale end
    return "missing"
end

-- the rows: { id, title, zone, missing = n, shown = bool, cells = { [name] = { kind, prog } } }
function CMP.Rows(cols, onlyDiff)
    local ids = {}
    for id in pairs(T.mine) do ids[id] = true end
    for _, c in ipairs(cols) do
        local m = T.members[c]
        for id in pairs(m and m.quests or {}) do ids[id] = true end
    end
    local st = db().state or {}
    local rows = {}
    for id in pairs(ids) do
        if id < ns.Comm.TEST_IDS or T.testing then
            local r = { id = id, title = T.TitleOf(id), zone = (T.mine[id] and T.mine[id].zone) or L.TOG_OTHER_ZONE, cells = {}, missing = 0,
                shown = st.active and st.active[id] and T:Shown(id) and true or false }
            for _, c in ipairs(cols) do
                local kind, prog, stale = CMP.Cell(c, id)
                r.cells[c] = { kind = kind, prog = prog, stale = stale }
                if kind == "missing" then r.missing = r.missing + 1 end
            end
            if not onlyDiff or r.missing > 0 then rows[#rows + 1] = r end
        end
    end
    -- by zone (yours first, "Other" last); in a zone: someone lacks it first, then by title
    local here = GetRealZoneText and GetRealZoneText() or ""
    table.sort(rows, function(a, b)
        if a.zone ~= b.zone then
            if a.zone == here then return true elseif b.zone == here then return false end
            if a.zone == L.TOG_OTHER_ZONE then return false elseif b.zone == L.TOG_OTHER_ZONE then return true end
            return a.zone < b.zone
        end
        if (a.missing > 0) ~= (b.missing > 0) then return a.missing > 0 end
        return a.title < b.title
    end)
    return rows
end

-- The window -------------------------------------------------------------------------------------------------------

local function chip(parent, key, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(20)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    b.bg:SetColorTexture(1, 1, 1, 1)
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.text:SetPoint("CENTER")
    b.text:SetText(L[key])
    b:SetWidth(b.text:GetStringWidth() + 22)
    b.hl = b:CreateTexture(nil, "HIGHLIGHT")
    b.hl:SetAllPoints()
    b.hl:SetColorTexture(1, 0.82, 0.25, 0.15)
    b.SetOn = function(s, on)
        s.on = on
        s.bg:SetColorTexture(on and 0.55 or 0.12, on and 0.42 or 0.12, on and 0.18 or 0.12, on and 0.55 or 0.6)
        s.text:SetTextColor(on and 1 or 0.75, on and 0.9 or 0.75, on and 0.6 or 0.75)
    end
    b:SetScript("OnClick", onClick)
    return b
end

function CMP:Frame()
    if self.frame then return self.frame end
    local f = CreateFrame("Frame", "ForeverQoLPanelCompare", UIParent, "BackdropTemplate")
    f:SetSize(TITLE_W + 3 * COL_W + 2 * PAD, 300)
    f:SetPoint("CENTER", 0, 40)
    f:SetFrameStrata("DIALOG")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(s)
        s:StopMovingOrSizing()
        local l, t = s:GetLeft(), s:GetTop()
        if l and t then db().comparePos = { l, t - UIParent:GetHeight() } end
    end)
    f:SetScript("OnSizeChanged", function(s) ns.UI.Skin(s) end)
    f:Hide()
    tinsert(UISpecialFrames, "ForeverQoLPanelCompare")
    -- title band (as the group window's), title, counts, close
    f.band = f:CreateTexture(nil, "ARTWORK")
    f.band:SetPoint("TOPLEFT", 8, -8)
    f.band:SetPoint("TOPRIGHT", -8, -8)
    f.band:SetHeight(30)
    f.band:SetColorTexture(1, 1, 1, 1)
    if f.band.SetGradient and CreateColor then
        f.band:SetGradient("VERTICAL", CreateColor(0.55, 0.42, 0.18, 0.05), CreateColor(0.55, 0.42, 0.18, 0.45))
    else
        f.band:SetVertexColor(0.55, 0.42, 0.18, 0.25)
    end
    f.logo = f:CreateTexture(nil, "OVERLAY")
    f.logo:SetSize(18, 18)
    f.logo:SetPoint("LEFT", f.band, "LEFT", 8, 0)
    f.logo:SetTexture(ICONS.has)
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    f.title:SetPoint("LEFT", f.logo, "RIGHT", 6, 0)
    f.title:SetText(L.CMP_TITLE)
    f.close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    f.close:SetPoint("TOPRIGHT", -2, -2)
    f.sub = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.sub:SetPoint("TOPLEFT", f.band, "BOTTOMLEFT", 8, -10)
    f.sub:SetTextColor(0.8, 0.8, 0.8)
    -- the filter: only the quests someone lacks / all
    f.diff = chip(f, "CMP_DIFF", function() db().compareAll = false; CMP:Update() end)
    f.all = chip(f, "CMP_ALL", function() db().compareAll = true; CMP:Update() end)
    f.all:SetPoint("RIGHT", f.band, "RIGHT", -34, 0)
    f.diff:SetPoint("RIGHT", f.all, "LEFT", -6, 0)
    -- the column heads
    f.heads = {}
    f.headLine = ns.Together.FadeLine(CreateFrame("Frame", nil, f))
    f.headLine[1]:GetParent():SetPoint("TOPLEFT", PAD, -HEAD_H + 2)
    f.headLine[1]:GetParent():SetPoint("TOPRIGHT", -PAD, -HEAD_H + 2)
    f.headLine[1]:GetParent():SetHeight(1)
    -- the rows scroll
    f.scroll = CreateFrame("ScrollFrame", nil, f)
    f.scroll:SetPoint("TOPLEFT", PAD, -HEAD_H)
    f.scroll:SetPoint("BOTTOMRIGHT", -PAD, 40)
    f.content = CreateFrame("Frame", nil, f.scroll)
    f.content:SetSize(10, 10)
    f.scroll:SetScrollChild(f.content)
    f.scroll:EnableMouseWheel(true)
    f.scroll:SetScript("OnMouseWheel", function(s, delta)
        local max = math.max(0, f.content:GetHeight() - s:GetHeight())
        s:SetVerticalScroll(math.max(0, math.min(max, s:GetVerticalScroll() - delta * ROW_H * 3)))
    end)
    f.rows, f.zones = {}, {}
    -- what is empty
    f.empty = f:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    f.empty:SetPoint("TOP", f.scroll, "TOP", 0, -24)
    -- the legend at the bottom
    f.legend = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.legend:SetPoint("BOTTOMLEFT", PAD + 2, 14)
    f.legend:SetPoint("BOTTOMRIGHT", -PAD, 14)
    f.legend:SetJustifyH("LEFT")
    local function ic(tex) return "|T" .. tex .. ":12:12|t " end
    f.legend:SetText(ic(ICONS.has) .. L.CMP_HAS .. "    |cff60ff60" .. L.CMP_DONE_SHORT .. "|r " .. L.CMP_DONE .. "    "
        .. "|TInterface\\RaidFrame\\ReadyCheck-Ready:12:12:0:0:64:64:0:64:0:64:140:140:140|t " .. L.CMP_TURNED .. "    "
        .. ic(ICONS.missing) .. L.CMP_MISSING .. "    " .. ic(ICONS.unknown) .. L.CMP_UNKNOWN)
    -- open: fades and slides in a little
    f.intro = f:CreateAnimationGroup()
    local a = f.intro:CreateAnimation("Alpha")
    a:SetFromAlpha(0); a:SetToAlpha(1); a:SetDuration(0.18)
    local tr = f.intro:CreateAnimation("Translation")
    tr:SetOffset(0, -10); tr:SetDuration(0.18); tr:SetSmoothing("OUT")
    f:SetScript("OnShow", function() if ns.db.panel.animations ~= false then f.intro:Play() end end)
    self.frame = f
    return f
end

local function head(f, i)
    local h = f.heads[i]
    if h then return h end
    h = CreateFrame("Frame", nil, f)
    h:SetSize(COL_W, 40)
    h.icon = h:CreateTexture(nil, "ARTWORK")
    h.icon:SetSize(20, 20)
    h.icon:SetPoint("TOP", 0, 0)
    h.name = h:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    h.name:SetPoint("TOP", h.icon, "BOTTOM", 0, -3)
    h.name:SetWidth(COL_W - 4)
    h.name:SetWordWrap(false)
    h.count = h:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    h.count:SetPoint("TOP", h.name, "BOTTOM", 0, -1)
    h:EnableMouse(true)
    h:SetScript("OnEnter", function(s)
        if not s.note then return end
        GameTooltip:SetOwner(s, "ANCHOR_TOP")
        GameTooltip:SetText(s.full or "", 1, 1, 1)
        GameTooltip:AddLine(s.note, 1, 0.5, 0.5, true)
        GameTooltip:Show()
    end)
    h:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f.heads[i] = h
    return h
end

local function zoneRow(f, i)
    local z = f.zones[i]
    if z then return z end
    z = CreateFrame("Frame", nil, f.content)
    z:SetHeight(ZONE_H)
    z.text = z:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    z.text:SetPoint("BOTTOMLEFT", 2, 3)
    z.text:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
    z.line = z:CreateTexture(nil, "ARTWORK")
    z.line:SetHeight(1)
    z.line:SetPoint("BOTTOMLEFT", 0, 1)
    z.line:SetPoint("BOTTOMRIGHT", 0, 1)
    z.line:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.25)
    f.zones[i] = z
    return z
end

local function cellTip(owner, row, name, c)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(row.title, 1, 0.82, 0)
    local label = ({ has = L.CMP_HAS, done = L.CMP_DONE, missing = L.CMP_MISSING, turned = L.CMP_TURNED,
        unable = L.CMP_UNABLE, unknown = L.CMP_UNKNOWN })[c.kind] or ""
    local r, g, b = 1, 1, 1
    if T.ClassColor then r, g, b = T.ClassColor(name) end
    GameTooltip:AddDoubleLine(name, label, r, g, b, 1, 1, 1)
    if c.prog and c.prog ~= "" then GameTooltip:AddLine(tostring(c.prog):gsub(",", "  "), 0.8, 0.8, 0.8) end
    if c.stale then GameTooltip:AddLine(T:RowNote(name) or "", 1, 0.5, 0.5, true) end
end

local function questRow(f, i)
    local r = f.rows[i]
    if r then return r end
    r = CreateFrame("Button", nil, f.content)
    r:SetHeight(ROW_H)
    r.stripe = r:CreateTexture(nil, "BACKGROUND")
    r.stripe:SetAllPoints()
    r.stripe:SetColorTexture(1, 1, 1, 0.03)
    r.hl = r:CreateTexture(nil, "HIGHLIGHT")
    r.hl:SetAllPoints()
    r.hl:SetColorTexture(1, 0.82, 0.25, 0.08)
    r.mark = r:CreateTexture(nil, "ARTWORK")
    r.mark:SetSize(12, 12)
    r.mark:SetPoint("LEFT", 2, 0)
    if not ns.SetAtlas(r.mark, "qmGroup", { "socialqueuing-icon-group", "groupfinder-icon-friend" }) then
        r.mark:SetTexture("Interface\\FriendsFrame\\UI-Toast-ChatInviteIcon")
    end
    r.title = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    r.title:SetPoint("LEFT", 18, 0)
    r.title:SetWidth(TITLE_W - 24)
    r.title:SetJustifyH("LEFT")
    r.title:SetWordWrap(false)
    r.cells = {}
    r:SetScript("OnClick", function(s)
        local row = s.row
        if row and s.canShare then T.Share(row.id); CMP:Update() end
    end)
    r:SetScript("OnEnter", function(s)
        local row = s.row
        if not row then return end
        GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
        GameTooltip:SetText(row.title, 1, 0.82, 0)
        if row.shown then GameTooltip:AddLine(L.CMP_GROUP_QUEST, GOLD[1], GOLD[2], GOLD[3]) end
        local miss = {}
        for name, c in pairs(row.cells) do if c.kind == "missing" then miss[#miss + 1] = name end end
        table.sort(miss)
        if #miss > 0 then GameTooltip:AddLine(L.CMP_LACK:format(table.concat(miss, ", ")), 1, 0.45, 0.45, true) end
        if s.canShare then GameTooltip:AddLine(L.CMP_CLICK_SHARE, 0, 1, 0)
        elseif #miss > 0 and T.mine[row.id] then GameTooltip:AddLine(L.CMP_NO_SHARE, 0.6, 0.6, 0.6) end
        GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f.rows[i] = r
    return r
end

local function cell(r, j)
    local c = r.cells[j]
    if c then return c end
    c = CreateFrame("Frame", nil, r)
    c:SetSize(COL_W, ROW_H)
    c.icon = c:CreateTexture(nil, "ARTWORK")
    c.icon:SetSize(14, 14)
    c.icon:SetPoint("CENTER", 0, 0)
    c.text = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    c.text:SetPoint("CENTER", 0, 0)
    c:EnableMouse(true)
    c:SetScript("OnEnter", function(s) if s.row and s.name then cellTip(s, s.row, s.name, s.data); GameTooltip:Show() end; r.hl:Show() end)
    c:SetScript("OnLeave", function() GameTooltip:Hide(); r.hl:Hide() end)
    c:SetScript("OnMouseUp", function() local fn = r:GetScript("OnClick"); if fn then fn(r) end end)
    r.cells[j] = c
    return c
end

-- the short progress for a cell: "3/8" of the first goal not done yet (several goals: "+")
local function shortProg(prog)
    local parts = {}
    for have, need in tostring(prog or ""):gmatch("(%d+)/(%d+)") do parts[#parts + 1] = { tonumber(have), tonumber(need) } end
    if #parts == 0 then return nil end
    for _, p in ipairs(parts) do
        if p[1] < p[2] then return p[1] .. "/" .. p[2] .. (#parts > 1 and "+" or "") end
    end
    return parts[1][1] .. "/" .. parts[1][2]
end

function CMP:Update()
    local f = self.frame
    if not (f and f:IsShown()) then return end
    T = ns.Together
    local inGroup = T.InGroup()
    local cols = CMP.Columns()
    local onlyDiff = not db().compareAll
    f.diff:SetOn(onlyDiff); f.all:SetOn(not onlyDiff)
    local width = TITLE_W + #cols * COL_W + 2 * PAD
    f:SetWidth(math.max(width, 620))
    -- heads
    for i, name in ipairs(cols) do
        local h = head(f, i)
        h:ClearAllPoints()
        h:SetPoint("TOPLEFT", f, "TOPLEFT", PAD + TITLE_W + (i - 1) * COL_W, -66)
        T.ClassIcon(h.icon, name)
        if not h.icon:IsShown() then h.icon:SetTexture(ICONS.has); h.icon:SetTexCoord(0, 1, 0, 1); h.icon:Show() end
        h.full = name
        h.name:SetText(T.ShowName(name, COL_W - 4))
        local cr, cg, cb = 1, 0.82, 0
        if T.ClassColor then cr, cg, cb = T.ClassColor(name) end
        local stale = name ~= me() and T:StaleReason(name)
        h.note = stale and T:RowNote(name) or nil
        h.name:SetTextColor(cr, cg, cb)
        h:SetAlpha(stale and 0.45 or 1)
        h:Show()
    end
    for i = #cols + 1, #f.heads do f.heads[i]:Hide() end
    -- rows
    local rows = inGroup and CMP.Rows(cols, onlyDiff) or {}
    local total, missing = 0, 0
    if inGroup then
        for _, r in ipairs(CMP.Rows(cols, false)) do total = total + 1; if r.missing > 0 then missing = missing + 1 end end
    end
    f.sub:SetText(inGroup and L.CMP_SUB:format(total, missing) or "")
    local y, zi, zone = 0, 0, nil
    local cw = TITLE_W + #cols * COL_W
    for i, row in ipairs(rows) do
        if row.zone ~= zone then
            zone = row.zone
            zi = zi + 1
            local z = zoneRow(f, zi)
            z:ClearAllPoints()
            z:SetPoint("TOPLEFT", 0, -y)
            z:SetWidth(cw)
            z.text:SetText(zone)
            z:Show()
            y = y + ZONE_H
        end
        local r = questRow(f, i)
        r.row = row
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 0, -y)
        r:SetWidth(cw)
        r.stripe:SetShown(i % 2 == 0)
        r.mark:SetShown(row.shown)
        r.title:SetText(T.ColoredTitle(row.id, row.title))
        r.canShare = row.missing > 0 and T.mine[row.id] and T.Pushable(row.id) and true or false
        for j, name in ipairs(cols) do
            local c = cell(r, j)
            local d = row.cells[name]
            c.row, c.name, c.data = row, name, d
            c:ClearAllPoints()
            c:SetPoint("LEFT", r, "LEFT", TITLE_W + (j - 1) * COL_W, 0)
            c.icon:SetDesaturated(false)
            c.icon:SetVertexColor(1, 1, 1)
            c.text:SetText("")
            c.icon:Show()
            if d.kind == "has" then
                local p = shortProg(d.prog)
                if p then c.icon:Hide(); c.text:SetText(p); c.text:SetTextColor(0.9, 0.9, 0.9)
                else c.icon:SetTexture(ICONS.has) end
            elseif d.kind == "done" then
                c.icon:Hide(); c.text:SetText(L.CMP_DONE_SHORT); c.text:SetTextColor(0.38, 1, 0.38)
            elseif d.kind == "turned" then
                c.icon:SetTexture(ICONS.turned); c.icon:SetDesaturated(true); c.icon:SetVertexColor(0.6, 0.6, 0.6)
            elseif d.kind == "unable" then
                c.icon:SetTexture(ICONS.unable); c.icon:SetDesaturated(true); c.icon:SetVertexColor(0.6, 0.6, 0.6)
            elseif d.kind == "unknown" then
                c.icon:SetTexture(ICONS.unknown)
            else
                c.icon:SetTexture(ICONS.missing)
            end
            c:SetAlpha(d.stale and 0.5 or 1)
            c:Show()
        end
        for j = #cols + 1, #r.cells do r.cells[j]:Hide() end
        r:Show()
        y = y + ROW_H
    end
    for i = #rows + 1, #f.rows do f.rows[i]:Hide() end
    for i = zi + 1, #f.zones do f.zones[i]:Hide() end
    f.content:SetSize(cw, math.max(1, y))
    -- the window as tall as its rows (up to a limit; then they scroll)
    f:SetHeight(HEAD_H + math.min(MAX_ROWS_H, math.max(60, y)) + 46)
    f.empty:SetText(not inGroup and L.CMP_NOGROUP or (#rows == 0 and (onlyDiff and L.CMP_NONE or L.CMP_NOQUESTS)) or "")
    f.empty:SetShown(#rows == 0)
    ns.Debug.Set("compare", { cols = #cols, rows = #rows, total = total, missing = missing })
end

function CMP:Open()
    T = ns.Together
    local f = self:Frame()
    local pos = db().comparePos
    if pos then
        f:ClearAllPoints()
        f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", pos[1], pos[2] + UIParent:GetHeight())
    end
    f:Show()
    self:Update()
end

function CMP:Toggle()
    if self.frame and self.frame:IsShown() then self.frame:Hide() else self:Open() end
end

ns.OnLogin(function()
    T = ns.Together
    -- whatever changes the group's quests changes the window
    hooksecurefunc(T, "ChangedNow", function() if CMP.frame and CMP.frame:IsShown() then ns.Debug.Call("Compare", CMP.Update, CMP) end end)
end)
