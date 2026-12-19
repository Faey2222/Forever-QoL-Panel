local _, ns = ...
local L = ns.L

-- Lua errors: every error the game reports (from this addon or any other) and every action the game blocked is
-- caught and kept (across logins), a sound plays and a red mark shows at the panel for a few seconds. The options
-- page lists them: when, how often, which addon, the full text to copy and share. The game's own handling runs on
-- as before.
local E = {}
ns.Errors = E

E.MAX = 40          -- errors kept
E.MARK_SECS = 10    -- how long the mark stays
E.pending = {}      -- caught before the saved settings are there

local function db() return ns.db and ns.db.errors end
function E.Version()
    local get = C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata
    local ok, v = pcall(get, ns.name, "Version")
    return ok and v or "?"
end

-- the addon an error comes from: the first addon folder in its text, else in the call stack
local OURS = { ForeverQoLPanel = true, ForeverQoLPanel_Dev = true }
function E.SourceOf(msg, stack)
    for _, text in ipairs({ msg or "", stack or "" }) do
        for name in text:gmatch("[Aa]dd[Oo]ns[/\\]([^/\\]+)[/\\]") do
            return name
        end
    end
end
function E.IsOurs(name) return name ~= nil and OURS[name] == true end
function E.SourceLabel(name)
    if not name then return L.ERR_SRC_UNKNOWN end
    if E.IsOurs(name) then return ns.title or "Readycheck" end
    local title = C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(name, "Title")
        or (GetAddOnMetadata and GetAddOnMetadata(name, "Title"))
    title = type(title) == "string" and title:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") or nil
    return (title and title ~= "") and title or name
end

-- the same error again only counts up
local function store(entry)
    local d = db()
    if not d then E.pending[#E.pending + 1] = entry return end
    d.list = d.list or {}
    for _, e in ipairs(d.list) do
        if e.msg == entry.msg then
            e.count = (e.count or 1) + 1
            e.last = entry.first
            e.stack = entry.stack or e.stack
            return e, false
        end
    end
    table.insert(d.list, 1, entry)
    while #d.list > E.MAX do table.remove(d.list) end
    return entry, true
end

local busy
function E.Catch(msg, stack, kind)
    if busy then return end
    -- switched off: nothing is caught (before the saved settings are there everything is, and sorted out at login)
    if db() and not db().enabled then return end
    busy = true
    pcall(function()
        msg = tostring(msg or "?")
        local version, build = GetBuildInfo()
        local entry = { msg = msg:sub(1, 2000), stack = stack and stack:sub(1, 4000) or nil, count = 1,
            first = time(), last = time(), kind = kind, addon = E.SourceOf(msg, stack),
            version = E.Version(), client = (version or "?") .. "/" .. (build or "?") }
        local e, new = store(entry)
        if e then E.Notify(e, new) end
    end)
    busy = false
end

-- the game's error handler: ours first, then the one that was there (the game's own display)
local before = geterrorhandler and geterrorhandler()
local function handler(msg, ...)
    local stack = debugstack and debugstack(3) or nil
    E.Catch(msg, stack)
    if before then return before(msg, ...) end
end
if seterrorhandler then seterrorhandler(handler) end
E.handler = handler

-- sound (at most every few seconds) and the mark; a page in the options showing the list is drawn anew
function E.Notify(e, new)
    local d = db()
    if not d or not d.enabled then return end
    local now = GetTime()
    if d.sound and now - (E.soundAt or 0) > 5 then
        E.soundAt = now
        if ns.Warnings and ns.Warnings.PlaySound then ns.Warnings.PlaySound(d.soundChoice or "questFail") end
    end
    if d.mark then E:ShowMark() end
    local O = ns.Options
    if O and O.frame and O.frame:IsShown() and O.PAGES and O.PAGES[O.index] and O.PAGES[O.index].title == "SEC_ERRORS" then
        C_Timer.After(0, function() O:Render(true) end)
    end
end

-- The mark: a red warning sign at the panel's top right (top of the screen without the panel); it pulses, a click
-- opens the list.
function E:Mark()
    if self.mark then return self.mark end
    local m = CreateFrame("Button", "ForeverQoLPanelErrorMark", UIParent)
    m:SetSize(30, 30)
    m:SetFrameStrata("HIGH")
    m.icon = m:CreateTexture(nil, "ARTWORK")
    m.icon:SetAllPoints()
    m.icon:SetTexture("Interface\\DialogFrame\\UI-Dialog-Icon-AlertNew")
    m.icon:SetVertexColor(1, 0.25, 0.2)
    m.glow = m:CreateTexture(nil, "BACKGROUND")
    m.glow:SetPoint("CENTER")
    m.glow:SetSize(54, 54)
    m.glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
    m.glow:SetBlendMode("ADD")
    m.glow:SetVertexColor(1, 0.2, 0.1)
    m:SetScript("OnClick", function()
        m:Hide()
        if ns.Options and ns.Options.OpenPage then ns.Options:OpenPage("SEC_ERRORS") end
    end)
    m:SetScript("OnEnter", function(b)
        GameTooltip:SetOwner(b, "ANCHOR_LEFT")
        GameTooltip:SetText(L.ERR_MARK, 1, 0.3, 0.25)
        local last = db() and db().list and db().list[1]
        if last then GameTooltip:AddLine(E.SourceLabel(last.addon), 1, 1, 1) end
        GameTooltip:AddLine(L.ERR_MARK_TIP, 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    m:SetScript("OnLeave", function() GameTooltip:Hide() end)
    m:SetScript("OnUpdate", function(b, elapsed)
        b.t = (b.t or 0) + elapsed
        local a = 0.55 + 0.45 * math.sin(b.t * 6)
        b.glow:SetAlpha(a)
        if GetTime() >= (b.untilT or 0) and not b:IsMouseOver() then b:Hide() end
    end)
    m:Hide()
    self.mark = m
    return m
end

function E:ShowMark()
    local m = self:Mark()
    m:ClearAllPoints()
    local dock = _G.ForeverQoLPanelDock
    if dock and dock:IsShown() then
        m:SetPoint("BOTTOMRIGHT", dock, "TOPRIGHT", -6, 4)
    else
        m:SetPoint("TOP", UIParent, "TOP", 0, -90)
    end
    m.untilT = GetTime() + E.MARK_SECS
    m:Show()
end

-- the text to share: what, where from, which versions, when, how often, the call stack
function E.Report(e)
    local lines = {
        string.format("%s %s · WoW %s", ns.title or "Readycheck", e.version or "?", e.client or "?"),
        string.format("%s: %s", L.ERR_SOURCE, E.SourceLabel(e.addon) .. (e.addon and (" (" .. e.addon .. ")") or "")),
        string.format("%s: %s · %dx", L.ERR_WHEN, date("%Y-%m-%d %H:%M:%S", e.last or e.first or 0), e.count or 1),
        "",
        e.msg or "",
    }
    if e.stack and e.stack ~= "" then lines[#lines + 1] = ""; lines[#lines + 1] = e.stack end
    return table.concat(lines, "\n")
end

-- the test (development copy): a real error, thrown where the game's handler catches it
function E.Test()
    C_Timer.After(0, function() error(L.ERR_TEST_MSG) end)
end

function E.Clear()
    if db() then db().list = {} end
    if E.mark then E.mark:Hide() end
end

function E.Counts()
    local all, ours = 0, 0
    for _, e in ipairs(db() and db().list or {}) do
        all = all + 1
        if E.IsOurs(e.addon) then ours = ours + 1 end
    end
    return all, ours
end

-- The list in the options: one row per error (when, how often, which addon, the first line), the chosen one's full
-- text below in a box to copy from.
local ROW_H, ROWS = 24, 8
function E.MakeView(parent)
    local v = CreateFrame("Frame", nil, parent)
    v.rows = {}
    for i = 1, ROWS do
        local r = CreateFrame("Button", nil, v)
        r:SetHeight(ROW_H)
        ns.UI.ListTextures(r)
        r.when = r:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        r.when:SetPoint("LEFT", 8, 0)
        r.when:SetWidth(92)
        r.when:SetJustifyH("LEFT")
        r.count = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        r.count:SetPoint("LEFT", 100, 0)
        r.count:SetWidth(34)
        r.count:SetJustifyH("RIGHT")
        r.src = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        r.src:SetPoint("LEFT", 142, 0)
        r.src:SetWidth(130)
        r.src:SetJustifyH("LEFT")
        r.src:SetWordWrap(false)
        r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        r.text:SetPoint("LEFT", 280, 0)
        r.text:SetPoint("RIGHT", -8, 0)
        r.text:SetJustifyH("LEFT")
        r.text:SetWordWrap(false)
        v.rows[i] = r
    end
    v.empty = v:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    v.empty:SetPoint("TOPLEFT", 8, -8)
    -- the full text: a read-only box, scrollable, all of it selected by the copy button
    local ok, box = pcall(CreateFrame, "Frame", nil, v, "BackdropTemplate")
    if not ok or not box then box = CreateFrame("Frame", nil, v) end
    if box.SetBackdrop then
        box:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
        box:SetBackdropColor(0, 0, 0, 0.55)
        box:SetBackdropBorderColor(0.4, 0.4, 0.4, 0.8)
    end
    v.box = box
    local sok, scroll = pcall(CreateFrame, "ScrollFrame", nil, box, "UIPanelScrollFrameTemplate")
    if not sok or not scroll then scroll = CreateFrame("ScrollFrame", nil, box) end
    scroll:SetPoint("TOPLEFT", 6, -6)
    scroll:SetPoint("BOTTOMRIGHT", -26, 6)
    local edit = CreateFrame("EditBox", nil, scroll)
    edit:SetMultiLine(true)
    edit:SetAutoFocus(false)
    edit:SetFontObject(GameFontHighlightSmall)
    edit:SetWidth(400)
    edit:SetScript("OnEscapePressed", function(b) b:ClearFocus() end)
    -- read-only: typing puts the text back
    edit:SetScript("OnTextChanged", function(b, user) if user and v.report then b:SetText(v.report); b:HighlightText() end end)
    scroll:SetScrollChild(edit)
    v.scroll, v.edit = scroll, edit
    v.copy = ns.UI.Button(v, 190, 24)
    v.copy:SetScript("OnClick", function()
        if not v.report then return end
        edit:SetFocus()
        edit:HighlightText()
        v.hint:SetText(L.ERR_COPY_HINT)
    end)
    v.hint = v:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    v.hint:SetPoint("LEFT", v.copy, "RIGHT", 12, 0)
    v.hint:SetTextColor(0.12, 1, 0)
    return v
end

function E.FillView(v, width)
    local list = db() and db().list or {}
    if v.sel and not list[v.sel] then v.sel = nil end
    v.sel = v.sel or (#list > 0 and 1 or nil)
    local y = 0
    v.empty:SetShown(#list == 0)
    v.empty:SetText(L.ERR_NONE)
    if #list == 0 then y = 30 end
    for i, r in ipairs(v.rows) do
        local e = list[i]
        r:SetShown(e ~= nil)
        if e then
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", 0, -y)
            r:SetWidth(width)
            r.when:SetText(date("%d.%m. %H:%M", e.last or e.first or 0))
            r.count:SetText((e.count or 1) > 1 and ((e.count) .. "x") or "")
            r.src:SetText(E.SourceLabel(e.addon))
            if E.IsOurs(e.addon) then r.src:SetTextColor(1, 0.82, 0) else r.src:SetTextColor(0.7, 0.85, 1) end
            r.text:SetText((e.msg or ""):gsub("^.-[/\\]([^/\\]+%.lua:%d+:)", "%1"):match("^[^\n]*"))
            r.sel:SetShown(i == v.sel)
            r:SetScript("OnClick", function()
                v.sel = i
                v.hint:SetText("")
                E.FillView(v, width)
            end)
            y = y + ROW_H + 1
        end
    end
    if #list > ROWS then y = y + 4 end
    local e = v.sel and list[v.sel]
    v.report = e and E.Report(e) or nil
    v.box:SetShown(e ~= nil)
    v.copy:SetShown(e ~= nil)
    v.hint:SetShown(e ~= nil)
    if e then
        y = y + 8
        v.box:ClearAllPoints()
        v.box:SetPoint("TOPLEFT", 0, -y)
        v.box:SetSize(width, 190)
        v.edit:SetWidth(width - 40)
        v.edit:SetText(v.report)
        v.edit:SetCursorPosition(0)
        y = y + 190 + 8
        v.copy:SetText(L.ERR_COPY)
        v.copy:ClearAllPoints()
        v.copy:SetPoint("TOPLEFT", 0, -y)
        y = y + 24
    end
    return y + 4
end

ns.OnLogin(function()
    local d = db()
    if not d then return end
    d.list = d.list or {}
    for _, entry in ipairs(d.enabled and E.pending or {}) do
        local e, new = store(entry)
        if e then E.Notify(e, new) end
    end
    E.pending = {}
    -- actions the game blocked for an addon (protected functions in combat and the like)
    for _, ev in ipairs({ "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN" }) do
        pcall(ns.On, ev, function(event, addon, fn)
            E.Catch(string.format("%s: %s (%s)", event == "ADDON_ACTION_FORBIDDEN" and L.ERR_FORBIDDEN or L.ERR_BLOCKED,
                tostring(fn or "?"), tostring(addon or "?")), "Interface/AddOns/" .. tostring(addon or "?") .. "/", "blocked")
        end)
    end
    -- another addon set its own handler after ours: ours goes in front of it once everything is loaded
    C_Timer.After(2, function()
        if geterrorhandler and seterrorhandler and geterrorhandler() ~= handler then
            local other = geterrorhandler()
            seterrorhandler(function(msg, ...)
                E.Catch(msg, debugstack and debugstack(3) or nil)
                return other(msg, ...)
            end)
        end
    end)
end)
