local _, ns = ...

-- The overview beside the game's Edit Mode: a small window that lists everything of ours that has a place on the screen
-- and says whether it can be moved there right now, and if not, why (switched off, a fixed place chosen, nothing to show).
-- A click on a movable one picks its box; a click on any other, or on the right end of a row, opens a menu that changes
-- it right here: on / off, its place, locked. It follows changes while it is open:
-- something set free in the settings meanwhile gets its box and its tick at once.
local M = ns.Mover
local ML = {}
ns.MoverList = ML

local WIDTH, ROW, HEAD = 410, 20, 40

local function L() return ns.L end

-- where a setting lives: the table and its key
local function panel() return ns.db.panel end
local function castbar() return ns.db.castbar end
local function radar() return ns.db.radar end
local function together() return ns.db.together end
local CAST = { { "default", "CB_DEFAULT" }, { "hide", "CB_HIDE" }, { "free", "PLACE_FREE" } }

local XP_PLACE = { panel = "PLACE_PANEL", minimap = "PLACE_MINIMAP" }
local REP_PLACE = { attach = "REP_ATTACH", below = "REP_BELOW", minimap = "PLACE_MINIMAP" }
local PET_PLACE = { side = "PET_SIDE", attach = "PET_ATTACH", minimap = "PLACE_MINIMAP", portrait = "PET_PORTRAIT" }

local function castState(key)
    return function()
        local m = ns.db.castbar[key] or "default"
        if m == "hide" then return "fixed", "CB_HIDE" end
        if m ~= "free" then return "fixed", "CB_DEFAULT" end
    end
end
local function warnState()
    if not ns.db.warnings.enabled then return "off" end
end
local function radarState()
    if not ns.db.radar.enabled then return "off" end
end
local function isHunter() return select(2, UnitClass("player")) == "HUNTER" end

-- id: the box (opts.id of M:Register), page (and tab): its settings, state(): why it has no box - "off", "fixed" with the
-- chosen place, "drag" (moved with the mouse, not in Edit Mode), "locked"; nil: it could be moved, but is not shown now
-- for the menu: on = { table, key, parent key } its switch (none while the parent is off), place = { table, key, values },
-- lock = { table, key, label }
ML.LIST = {
    { label = "SEC_PANEL", page = "SEC_PANEL", tip = "MOVE_TIP_PANEL",
        place = { panel, "position", { { "top", "POS_TOP" }, { "bottom", "POS_BOTTOM" } } }, state = function()
        if not ns.db.panel.enabled then return "off" end
        return "fixed", ns.db.panel.position == "bottom" and "POS_BOTTOM" or "POS_TOP"
    end },
    { id = "xpPos", label = "MOVE_XPBAR", page = "SEC_BARS", tab = 1, on = { panel, "xpbar", "enabled" },
        place = { panel, "xpPlace", { { "panel", "PLACE_PANEL" }, { "free", "PLACE_FREE" }, { "minimap", "PLACE_MINIMAP" } } }, state = function()
        local p = ns.db.panel
        if not (p.enabled and p.xpbar) then return "off" end
        if ns.XP.AtMaxLevel() then return nil end
        local m = ns.Dock:XPPlace()
        if m ~= "free" then return "fixed", XP_PLACE[m] end
    end },
    { id = "repPos", label = "MOVE_REPBAR", page = "SEC_BARS", tab = 2, on = { panel, "repBar", "enabled" },
        place = { panel, "repPlace", { { "attach", "REP_ATTACH" }, { "below", "REP_BELOW" }, { "free", "PLACE_FREE" },
            { "minimap", "PLACE_MINIMAP" } } }, state = function()
        local p = ns.db.panel
        if not (p.enabled and p.repBar) then return "off" end
        local m = ns.Dock:RepMode()
        if m ~= "free" then return "fixed", REP_PLACE[m] end
    end },
    { id = "petPos", label = "MOVE_PETBAR", page = "SEC_BARS", tab = 3, has = isHunter, on = { panel, "petBar", "enabled" },
        place = { panel, "petPlace", { { "side", "PET_SIDE" }, { "attach", "PET_ATTACH" }, { "minimap", "PLACE_MINIMAP" },
            { "free", "PLACE_FREE" }, { "portrait", "PET_PORTRAIT" } } }, state = function()
        local p = ns.db.panel
        if not (p.enabled and p.petBar) then return "off" end
        local m = ns.Dock:PetMode()
        if m and m ~= "free" then return "fixed", PET_PLACE[m] end
    end },
    { id = "warnbuffs", label = "SEC_WARNINGS", sub = "WARN_GROUP_BUFFS", page = "SEC_WARNINGS",
        on = { function() return ns.db.warnings end, "enabled" }, state = warnState },
    { id = "warncons", label = "SEC_WARNINGS", sub = "WARN_GROUP_CONS", page = "SEC_WARNINGS",
        on = { function() return ns.db.warnings end, "enabled" }, state = warnState },
    { id = "loottext", label = "SEC_LOOTTEXT", page = "SEC_LOOTTEXT",
        on = { function() return ns.db.gameplay end, "lootText", "enabled" }, state = function()
        local g = ns.db.gameplay
        if not (g.enabled and g.lootText) then return "off" end
    end },
    { id = "rolls", label = "SEC_ROLLS", page = "SEC_ROLLS", on = { function() return ns.db.rolls end, "enabled" },
        place = { function() return ns.db.rolls end, "spot", { { "loot", "ROLLS_SPOT_LOOT" }, { "free", "ROLLS_SPOT_FREE" } } }, state = function()
        if not ns.db.rolls.enabled then return "off" end
    end },
    { id = "casttarget", label = "CB_TARGET", page = "SEC_CASTBAR", place = { castbar, "target", CAST }, state = castState("target") },
    { id = "castfocus", label = "CB_FOCUS", page = "SEC_CASTBAR", place = { castbar, "focus", CAST }, has = function() return ns.CastBar.Has("focus") end,
        state = castState("focus") },
    { id = "radarstealth", label = "RADAR_STEALTH_TITLE", page = "SEC_RADAR", on = { radar, "enabled" }, state = radarState },
    { id = "radartarget", label = "RADAR_TARGET_TITLE", page = "SEC_RADAR", on = { radar, "enabled" }, state = radarState },
    { label = "SEC_RADAR", sub = "SEC_RADAR_LIST", page = "SEC_RADAR", on = { radar, "enabled" },
        place = { radar, "listFree", { { false, "PLACE_PANEL" }, { true, "PLACE_FREE_SHORT" } } }, state = function()
        local d = ns.db.radar
        if not d.enabled then return "off" end
        if d.listFree then return "drag" end
        return "fixed", "PLACE_PANEL"
    end },
    { label = "SEC_TOGETHER", page = "SEC_TOGETHER", on = { together, "window", "enabled" },
        place = { together, "place", { { "window", "TOG_PLACE_WINDOW" }, { "tracker", "TOG_PLACE_TRACKER" } } },
        lock = { together, "locked", "OPT_TOG_LOCKED" }, state = function()
        local d = ns.db.together
        if not (d.enabled and d.window) then return "off" end
        if ns.Together.AsTracker() then return "fixed", "TOG_PLACE_TRACKER" end
        return d.locked and "locked" or "drag"
    end },
    { label = "SEC_GROUPXP", page = "SEC_TOGETHER", has = function() return ns.db.together.xpSeparate end,
        on = { together, "xpWindow", "enabled" }, lock = { together, "xpLocked", "OPT_TOG_XPLOCKED" }, state = function()
        local d = ns.db.together
        if not (d.enabled and d.xpWindow) then return "off" end
        return d.xpLocked and "locked" or "drag"
    end },
}

local TIPS = { ok = "MOVE_TIP_OK", off = "MOVE_TIP_OFF", fixed = "MOVE_TIP_FIXED", drag = "MOVE_TIP_DRAG",
    locked = "MOVE_TIP_LOCKED", now = "MOVE_TIP_NOW" }

local function itemOf(id)
    for _, it in ipairs(id and M.items or {}) do if it.opts.id == id then return it end end
end

-- a row's state: whether it can be moved now, the short text, the tooltip and its box. The box itself decides: only
-- what really has one counts as movable.
function ML.State(def)
    local l = L()
    local it = itemOf(def.id)
    if it and it.ov:IsShown() then return true, l.MOVE_ST_OK, l[TIPS.ok], it end
    local why, place = def.state()
    why = why or "now"
    if why == "fixed" then
        local name = l[place or "PLACE_PANEL"]
        return false, l.MOVE_ST_FIXED:format(name), l[def.tip or TIPS.fixed]:format(name)
    end
    return false, l["MOVE_ST_" .. why:upper()], l[TIPS[why]]
end

function ML.Label(def)
    return def.sub and (L()[def.label] .. ": " .. L()[def.sub]) or L()[def.label]
end

local function saved()
    ns.db.moveList = type(ns.db.moveList) == "table" and ns.db.moveList or {}
    return ns.db.moveList
end

-- a setting changed from the menu: everything follows at once; what just became movable is picked, ready to drag
function ML:Change(def, set, key, value)
    local before = ML.State(def)
    set()[key] = value
    ns.Refresh()
    if not M.active then return end
    M:Sync()
    M:ShowItems()
    self:Update()
    local now, _, _, it = ML.State(def)
    if now and not before then M:Select(it) end
end

local function openPage(def)
    if ns.Options then ns.Options:OpenPage(def.page, def.tab) end
end

function ML:Menu(owner, def)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then openPage(def) return end
    GameTooltip:Hide()
    local l = L()
    -- the menu closes after a choice: the row it hangs on may move to another place in the list
    local done = MenuResponse and MenuResponse.CloseAll
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle(ML.Label(def))
        local on, place, lock = def.on, def.place, def.lock
        if on and on[3] and not on[1]()[on[3]] then on, place, lock = nil, nil, nil end
        if on then
            root:CreateCheckbox(l.OPT_ENABLED, function() return on[1]()[on[2]] and true or false end, function()
                ML:Change(def, on[1], on[2], not on[1]()[on[2]])
                return done
            end)
        end
        -- a switched off one: first the switch, its place after that
        if place and (not on or on[1]()[on[2]]) then
            if on then root:CreateDivider() end
            for _, v in ipairs(place[3]) do
                root:CreateRadio(l[v[2]], function() return place[1]()[place[2]] == v[1] end, function()
                    ML:Change(def, place[1], place[2], v[1])
                    return done
                end)
            end
        end
        if lock and (not on or on[1]()[on[2]]) then
            root:CreateDivider()
            root:CreateCheckbox(l[lock[3]], function() return lock[1]()[lock[2]] and true or false end, function()
                ML:Change(def, lock[1], lock[2], not lock[1]()[lock[2]])
                return done
            end)
        end
        root:CreateDivider()
        root:CreateButton(l.MOVE_SETTINGS .. "...", function() openPage(def) end)
    end)
end

function ML:Frame()
    if self.frame then return self.frame end
    local f = CreateFrame("Frame", "ForeverQoLPanelMoveList", UIParent)
    f:SetSize(WIDTH, 100)
    f:SetFrameStrata("DIALOG")
    f:SetFrameLevel(150)
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(s)
        s:StopMovingOrSizing()
        local l, t = s:GetLeft(), s:GetTop()
        if l and t then saved().pos = { l, t - UIParent:GetHeight() }; ML:Place() end
    end)
    local ok, border = pcall(CreateFrame, "Frame", nil, f, "DialogBorderTranslucentTemplate")
    if not ok or not border then
        border = CreateFrame("Frame", nil, f, "BackdropTemplate")
        ns.UI.Skin(border)
    end
    border:SetAllPoints()
    f.title = f:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    f.title:SetPoint("TOPLEFT", 40, -16)
    -- folds to its title line (kept)
    f.fold = CreateFrame("Button", nil, f)
    f.fold:SetSize(16, 16)
    f.fold:SetPoint("TOPLEFT", 18, -14)
    f.fold:SetScript("OnClick", function() saved().folded = not saved().folded; ML:Update() end)
    local okC, close = pcall(CreateFrame, "Button", nil, f, "UIPanelCloseButton")
    if okC and close then
        close:SetPoint("TOPRIGHT", -4, -4)
        close:SetScript("OnClick", function() f:Hide() end)
    end
    f.rows = {}
    f.hint = f:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    f.hint:SetJustifyH("LEFT")
    f.hint:SetWidth(WIDTH - 40)
    f:Hide()
    self.frame = f
    return f
end

function ML:Place()
    local f = self.frame
    local p = saved().pos
    f:ClearAllPoints()
    -- from the top edge: folding keeps the title where it is
    if type(p) == "table" and p[1] and p[2] then f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", p[1], p[2])
    else f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 24, -160) end
end

local function row(f, i)
    local r = f.rows[i]
    if r then return r end
    r = CreateFrame("Button", nil, f)
    r:SetSize(WIDTH - 32, ROW)
    r:SetPoint("TOPLEFT", 16, -(HEAD + (i - 1) * ROW))
    r.light = r:CreateTexture(nil, "HIGHLIGHT")
    r.light:SetAllPoints()
    r.light:SetColorTexture(1, 0.82, 0, 0.12)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(14, 14)
    r.icon:SetPoint("LEFT", 4, 0)
    r.state = r:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    r.state:SetPoint("RIGHT", -20, 0)
    r.state:SetJustifyH("RIGHT")
    r.state:SetWordWrap(false)
    r.name = r:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    r.name:SetPoint("LEFT", 24, 0)
    r.name:SetPoint("RIGHT", r.state, "LEFT", -6, 0)
    r.name:SetJustifyH("LEFT")
    r.name:SetWordWrap(false)
    -- the right end (state and arrow) always opens the menu
    r.more = CreateFrame("Button", nil, r)
    r.more:SetPoint("TOPRIGHT")
    r.more:SetPoint("BOTTOMRIGHT")
    r.more:SetPoint("LEFT", r.state, "LEFT", -4, 0)
    r.more:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r.more.arrow = r.more:CreateTexture(nil, "ARTWORK")
    r.more.arrow:SetSize(14, 14)
    r.more.arrow:SetPoint("RIGHT", -2, 0)
    r.more.arrow:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
    r.more:SetScript("OnEnter", function() r:LockHighlight(); r:GetScript("OnEnter")(r) end)
    r.more:SetScript("OnLeave", function() r:UnlockHighlight(); GameTooltip:Hide() end)
    r.more:SetScript("OnClick", function() ML:Menu(r, r.def) end)
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r:SetScript("OnEnter", function(s)
        GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
        GameTooltip:SetText(s.name:GetText() or "")
        GameTooltip:AddLine(s.stateText, s.ok and 0.3 or 1, s.ok and 1 or 0.6, 0.3, true)
        GameTooltip:AddLine(s.tip, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    r:SetScript("OnClick", function(s, button)
        if s.item and button ~= "RightButton" then M:Select(s.item) else ML:Menu(s, s.def) end
    end)
    f.rows[i] = r
    return r
end

function ML:Update()
    local f = self.frame
    if not f then return end
    local l = L()
    local folded = saved().folded
    local shown, free = {}, 0
    -- the movable ones first
    for pass = 1, 2 do
        for _, def in ipairs(ML.LIST) do
            if not def.has or def.has() then
                local ok, text, tip, it = ML.State(def)
                if ok == (pass == 1) then
                    if ok then free = free + 1 end
                    shown[#shown + 1] = { def = def, ok = ok, text = text, tip = tip, item = it }
                end
            end
        end
    end
    f.title:SetText(l.MOVE_LIST_TITLE:format(free, #shown))
    f.fold:SetNormalTexture(folded and "Interface\\Buttons\\UI-PlusButton-Up" or "Interface\\Buttons\\UI-MinusButton-Up")
    for i, e in ipairs(folded and {} or shown) do
        local r = row(f, i)
        r.def, r.ok, r.item, r.tip, r.stateText = e.def, e.ok, e.item, e.tip, e.text
        r.icon:SetTexture(e.ok and "Interface\\RaidFrame\\ReadyCheck-Ready" or "Interface\\RaidFrame\\ReadyCheck-NotReady")
        r.name:SetText(ML.Label(e.def))
        r.state:SetText(e.text)
        if e.ok then r.state:SetTextColor(0.3, 1, 0.3) else r.state:SetTextColor(0.7, 0.7, 0.7) end
        r:Show()
    end
    for i = folded and 1 or #shown + 1, #f.rows do f.rows[i]:Hide() end
    f.hint:SetShown(not folded)
    if folded then f:SetHeight(HEAD + 6) return end
    local y = HEAD + #shown * ROW + 8
    f.hint:SetText(l.MOVE_LIST_HINT)
    f.hint:ClearAllPoints()
    f.hint:SetPoint("TOPLEFT", 20, -y)
    f:SetHeight(y + (f.hint:GetStringHeight() or 24) + 18)
end

-- with Edit Mode; closed by hand it stays away until Edit Mode opens again
function ML:Toggle(on)
    if not on then
        if self.frame then self.frame:Hide() end
        return
    end
    local f = self:Frame()
    self:Place()
    self:Update()
    f:Show()
end
