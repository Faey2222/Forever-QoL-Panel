local _, ns = ...
local L = ns.L

-- Lua errors: every error the game reports (from this addon or any other) and every action the game blocked is
-- caught and kept (across logins), a sound plays and a red mark shows at the panel for a few seconds. The options
-- page lists them: when, how often, which addon, the full text to copy and share. The game's own handling runs on
-- as before.
local E = {}
ns.Errors = E

E.MAX = 40          -- errors kept
E.MARK_SECS = 4     -- how long the mark stays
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

-- What an action the game blocked leaves to go by: the event only names the addon and (not always: "UNKNOWN()") the
-- function. So the calls that led there (the event comes in the middle of them), and which of the game's own values
-- an addon has touched: the bags' buttons, the confirmation windows and what a click in the bags reads. Only looked at.
local TOUCHABLE = { "ToggleAllBags", "OpenAllBags", "ToggleBackpack", "ToggleBag", "ContainerFrameItemButton_OnClick",
    "UseContainerItem", "ItemLocation", "ItemButtonUtil", "MerchantFrame", "BankFrame", "StackSplitFrame",
    "StaticPopup_Show", "StaticPopupDialogs" }
function E.Touched()
    local out = {}
    local check = rawget(_G, "issecurevariable")
    if not check then return out end
    local function look(label, ...)
        local ok, secure, by = pcall(check, ...)
        if ok and not secure and #out < 12 then out[#out + 1] = label .. " < " .. tostring(by or "?") end
    end
    for _, name in ipairs(TOUCHABLE) do if rawget(_G, name) ~= nil then look(name, name) end end
    local bags = { "ContainerFrameCombinedBags" }
    for i = 1, 6 do bags[#bags + 1] = "ContainerFrame" .. i end
    for _, name in ipairs(bags) do
        local bag = rawget(_G, name)
        if type(bag) == "table" then
            look(name .. ".Items", bag, "Items")
            local items = rawget(bag, "Items")
            for i, b in ipairs(type(items) == "table" and items or {}) do
                if type(b) == "table" then look(name .. " " .. i .. ".bagID", b, "bagID") end
            end
        end
    end
    for i = 1, 4 do
        local d = rawget(_G, "StaticPopup" .. i)
        if type(d) == "table" then
            for _, key in ipairs({ "which", "data", "dialogInfo" }) do look("StaticPopup" .. i .. "." .. key, d, key) end
        end
    end
    return out
end
function E.BlockedDetails(addon)
    local lines = { "Interface/AddOns/" .. tostring(addon or "?") .. "/" }   -- first: the source is read from it
    local ok, touched = pcall(E.Touched)
    if ok and #touched > 0 then lines[#lines + 1] = "touched: " .. table.concat(touched, ", ") end
    lines[#lines + 1] = "in combat: " .. (InCombatLockdown and InCombatLockdown() and "yes" or "no")
    local stack = debugstack and debugstack(2) or nil
    if stack and stack ~= "" then lines[#lines + 1] = stack end
    return table.concat(lines, "\n")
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
-- our handler is the game's: false when another addon keeps the error handler to itself (then errors go only there)
function E.Active()
    if not geterrorhandler then return true end
    local h = geterrorhandler()
    return h == handler or (E.wrapper ~= nil and h == E.wrapper)
end

-- sound and the mark; a page in the options showing the list is drawn anew
-- The sound for every error, also the same one again (not over each other: at least E.SOUND_GAP apart). Only a
-- flood (the same error again within E.FLOOD_GAP seconds, e.g. one in an OnUpdate firing every frame) goes quiet
-- until it has paused E.FLOOD_SECS.
E.SOUND_GAP, E.FLOOD_GAP, E.FLOOD_SECS = 1, 0.25, 5
E.soundOf = {}
function E.Notify(e, new)
    local d = db()
    if not d or not d.enabled then return end
    local now = GetTime()
    local key = e and e.msg or ""
    local f = E.soundOf[key]
    if not f or now - f.last > E.FLOOD_SECS then f = {}; E.soundOf[key] = f
    elseif now - f.last < E.FLOOD_GAP then f.flood = true end
    f.last = now
    if d.sound and not f.flood and now - (E.soundAt or -99) >= E.SOUND_GAP then
        E.soundAt = now
        if ns.Warnings and ns.Warnings.PlaySound then ns.Warnings.PlaySound(d.soundChoice or "fsError") end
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
        if ns.Options and ns.Options.OpenPage then ns.Options:OpenPage("SEC_ERRORS", 2) end
    end)
    m:SetScript("OnEnter", function(b)
        GameTooltip:SetOwner(b, "ANCHOR_LEFT")
        GameTooltip:SetText(L.ERR_MARK_PANEL, 1, 0.3, 0.25)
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

function E.Last() local d = db(); return d and d.list and d.list[1] end

-- The box at the panel's mark: what happened, from which addon (its picture), the message's first line; a click
-- opens the recorded errors. Drops out of the panel like the radar's list (above it at the bottom, below at the top).
function E:Popup()
    if self.popup then return self.popup end
    local ok, f = pcall(CreateFrame, "Button", "ForeverQoLPanelErrorPopup", UIParent, "BackdropTemplate")
    if not ok or not f then f = CreateFrame("Button", "ForeverQoLPanelErrorPopup", UIParent) end
    f:SetFrameStrata("MEDIUM")
    f:SetFrameLevel(60)
    f:SetSize(320, 104)
    f:SetClampedToScreen(true)
    f:SetScript("OnSizeChanged", function(s) ns.UI.Skin(s) end)
    f.band = f:CreateTexture(nil, "ARTWORK")
    f.band:SetPoint("TOPLEFT", 6, -6)
    f.band:SetPoint("TOPRIGHT", -6, -6)
    f.band:SetHeight(24)
    f.band:SetColorTexture(1, 1, 1, 1)
    if f.band.SetGradient and CreateColor then
        f.band:SetGradient("VERTICAL", CreateColor(0.6, 0.12, 0.08, 0.05), CreateColor(0.6, 0.12, 0.08, 0.45))
    else
        f.band:SetVertexColor(0.6, 0.12, 0.08, 0.3)
    end
    f.line = f:CreateTexture(nil, "ARTWORK")
    f.line:SetPoint("TOPLEFT", f.band, "BOTTOMLEFT")
    f.line:SetPoint("TOPRIGHT", f.band, "BOTTOMRIGHT")
    f.line:SetHeight(1)
    f.line:SetColorTexture(1, 0.35, 0.25, 0.45)
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.title:SetPoint("LEFT", f.band, "LEFT", 8, 0)
    f.title:SetTextColor(1, 0.45, 0.35)
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(22, 22)
    f.icon:SetPoint("TOPLEFT", f.band, "BOTTOMLEFT", 8, -8)
    f.src = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.src:SetPoint("LEFT", f.icon, "RIGHT", 8, 0)
    f.src:SetPoint("RIGHT", f, "RIGHT", -12, 0)
    f.src:SetJustifyH("LEFT")
    f.src:SetWordWrap(false)
    f.msg = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.msg:SetPoint("TOPLEFT", f.icon, "BOTTOMLEFT", 0, -6)
    f.msg:SetPoint("RIGHT", f, "RIGHT", -12, 0)
    f.msg:SetJustifyH("LEFT")
    f.msg:SetWordWrap(false)
    f.msg:SetTextColor(1, 0.45, 0.4)
    -- the hint on a line of its own below the message
    f.hint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.hint:SetPoint("TOPRIGHT", f.msg, "BOTTOMRIGHT", 0, -6)
    f:SetScript("OnClick", function()
        if ns.Elements then ns.Elements:HideErrorMark() end
        E:HidePopup()
        if ns.Options and ns.Options.OpenPage then ns.Options:OpenPage("SEC_ERRORS", 2) end
    end)
    f:Hide()
    self.popup = f
    return f
end

function E:ShowPopup(mark)
    local e = E.Last()
    if not e then return end
    local f = self:Popup()
    f.title:SetText(L.ERR_MARK_PANEL)
    local tex, atlas = E.IconOf(e.addon)
    if atlas and f.icon.SetAtlas then f.icon:SetAtlas(atlas) else f.icon:SetTexture(tex) end
    f.src:SetText(E.SourceLabel(e.addon) .. ((e.count or 1) > 1 and ("  |cffa0a0a0" .. e.count .. "x|r") or ""))
    f.msg:SetText((e.msg or ""):gsub("^.-[/\\]([^/\\]+%.lua:%d+:)", "%1"):match("^[^\n]*"))
    f.hint:SetText(L.ERR_MARK_TIP)
    f:ClearAllPoints()
    if ns.db.panel.position == "bottom" then f:SetPoint("BOTTOM", mark, "TOP", 0, 6)
    else f:SetPoint("TOP", mark, "BOTTOM", 0, -6) end
    f:Show()
    ns.UI.Skin(f)
end

function E:HidePopup() if self.popup then self.popup:Hide() end end

function E:ShowMark()
    -- in the panel, left of its pin; a red sign at the top of the screen when the panel is off
    if ns.Elements and ns.Elements.ShowErrorMark and ns.Elements:ShowErrorMark(E.MARK_SECS) then return end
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
    if ns.Elements and ns.Elements.HideErrorMark then ns.Elements:HideErrorMark() end
end

function E.Counts()
    local all, ours = 0, 0
    for _, e in ipairs(db() and db().list or {}) do
        all = all + 1
        if E.IsOurs(e.addon) then ours = ours + 1 end
    end
    return all, ours
end

-- The addon an error came from as a picture: ours its logo, another its own icon (from its table of contents),
-- the game's own parts the game's icon, else a question mark.
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"
function E.IconOf(name)
    if not name then return QUESTION end
    if E.IsOurs(name) then return ns.Tex("logo") end
    if name:find("^Blizzard_") then return "Interface\\Icons\\WoW_Token01" end
    local get = C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata
    if get then
        local ok, t = pcall(get, name, "IconTexture")
        if ok and type(t) == "string" and t ~= "" then return t end
        local ok2, a = pcall(get, name, "IconAtlas")
        if ok2 and type(a) == "string" and a ~= "" then return nil, a end
    end
    return QUESTION
end

-- Syntax colours for the error text: file paths dim, the file white, the line number gold, the message red,
-- function names blue, the labels of the head gold. Only for showing; the text to copy stays plain.
local C = { path = "|cff7d8590", file = "|cffffffff", line = "|cffffd200", msg = "|cffff6f61", fn = "|cff8cc8ff",
    dim = "|cff8a8a8a", label = "|cffffd200", str = "|cffa6e07a" }
local function esc(s) return (s:gsub("|", "||")) end
local REF = '([%w_%-%./\\@!%s]*[/\\])([%w_%-%.]+%.lua)(["%]]*):(%d+):?'
local function colourRef(line, rest)
    local s, e, dir, file, extra, ln = line:find(REF)
    if not s then return nil end
    local before = line:sub(1, s - 1)
    return esc(before) .. C.path .. esc(dir) .. "|r" .. C.file .. esc(file) .. "|r" .. C.dim .. esc(extra) .. "|r"
        .. C.line .. ":" .. ln .. ":|r" .. rest(line:sub(e + 1))
end
local function msgRest(t)
    -- quoted names in the message green, the rest red
    local out, last = {}, 1
    for s, q, e in t:gmatch("()(['\"][^'\"]+['\"])()") do
        out[#out + 1] = C.msg .. esc(t:sub(last, s - 1)) .. "|r" .. C.str .. esc(q) .. "|r"
        last = e
    end
    out[#out + 1] = C.msg .. esc(t:sub(last)) .. "|r"
    return table.concat(out)
end
local function stackRest(t)
    t = esc(t)
    t = t:gsub("in function", C.dim .. "in function|r")
    t = t:gsub("([`'<])([^'>]+)(['>])", function(a, n, b) return C.fn .. a .. n .. b .. "|r" end)
    return t
end
function E.Pretty(e)
    local lines = {
        string.format("%s%s|r %s · WoW %s", C.label, ns.title or "Readycheck", esc(e.version or "?"), esc(e.client or "?")),
        string.format("%s%s:|r %s", C.label, L.ERR_SOURCE, esc(E.SourceLabel(e.addon) .. (e.addon and (" (" .. e.addon .. ")") or ""))),
        string.format("%s%s:|r %s · %dx", C.label, L.ERR_WHEN, date("%Y-%m-%d %H:%M:%S", e.last or e.first or 0), e.count or 1),
        "",
    }
    for line in ((e.msg or "") .. "\n"):gmatch("(.-)\n") do
        lines[#lines + 1] = colourRef(line, msgRest) or msgRest(line)
    end
    if e.stack and e.stack ~= "" then
        lines[#lines + 1] = ""
        for line in (e.stack .. "\n"):gmatch("(.-)\n") do
            lines[#lines + 1] = colourRef(line, stackRest) or (C.dim .. esc(line) .. "|r")
        end
    end
    return table.concat(lines, "\n")
end

-- The game keeps the clipboard to itself (an addon calling it gets the "blocked" dialog): the text is selected for
-- Ctrl+C instead.
-- The list in the options: one row per error (when, how often, the addon's picture and name, the first line), ten
-- to a page with arrows to turn; a click picks one, its full text shows in the window beside the options.
local ROW_H, PER_PAGE = 26, 10
E.sel, E.page = 1, 1
function E.MakeView(parent)
    local v = CreateFrame("Frame", nil, parent)
    v.rows = {}
    for i = 1, PER_PAGE do
        local r = CreateFrame("Button", nil, v)
        r:SetHeight(ROW_H)
        ns.UI.ListTextures(r)
        r.when = r:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        r.when:SetPoint("LEFT", 8, 0)
        r.when:SetWidth(78)
        r.when:SetJustifyH("LEFT")
        r.count = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        r.count:SetPoint("LEFT", 84, 0)
        r.count:SetWidth(30)
        r.count:SetJustifyH("RIGHT")
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(20, 20)
        r.icon:SetPoint("LEFT", 122, 0)
        r.src = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        r.src:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
        r.src:SetWidth(120)
        r.src:SetJustifyH("LEFT")
        r.src:SetWordWrap(false)
        r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        r.text:SetPoint("LEFT", 278, 0)
        r.text:SetPoint("RIGHT", -8, 0)
        r.text:SetJustifyH("LEFT")
        r.text:SetWordWrap(false)
        v.rows[i] = r
    end
    v.empty = v:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    v.empty:SetPoint("TOPLEFT", 8, -8)
    -- turning the pages: arrows left and right of "page 2 / 4"
    v.prev = ns.UI.Button(v, 28, 22)
    v.prev:SetText("<")
    v.next = ns.UI.Button(v, 28, 22)
    v.next:SetText(">")
    v.pageText = v:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    v.pageText:SetPoint("LEFT", v.prev, "RIGHT", 10, 0)
    v.next:SetPoint("LEFT", v.pageText, "RIGHT", 10, 0)
    local function turn(d)
        local list = db() and db().list or {}
        local pages = math.max(1, math.ceil(#list / PER_PAGE))
        E.page = math.max(1, math.min(pages, E.page + d))
        E.sel = (E.page - 1) * PER_PAGE + 1
        if ns.Options and ns.Options.Render then ns.Options:Render(true) end
    end
    v.prev:SetScript("OnClick", function() turn(-1) end)
    v.next:SetScript("OnClick", function() turn(1) end)
    return v
end

function E.FillView(v, width)
    local list = db() and db().list or {}
    local pages = math.max(1, math.ceil(#list / PER_PAGE))
    E.page = math.max(1, math.min(pages, E.page or 1))
    if not list[E.sel or 0] then E.sel = #list > 0 and 1 or nil end
    local y = 0
    v.empty:SetShown(#list == 0)
    v.empty:SetText(L.ERR_NONE)
    if #list == 0 then y = 30 end
    local first = (E.page - 1) * PER_PAGE
    for i, r in ipairs(v.rows) do
        local n = first + i
        local e = list[n]
        r:SetShown(e ~= nil)
        if e then
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", 0, -y)
            r:SetWidth(width)
            r.when:SetText(date("%d.%m. %H:%M", e.last or e.first or 0))
            r.count:SetText((e.count or 1) > 1 and ((e.count) .. "x") or "")
            local tex, atlas = E.IconOf(e.addon)
            if atlas and r.icon.SetAtlas then r.icon:SetAtlas(atlas) else r.icon:SetTexture(tex or QUESTION) end
            r.src:SetText(E.SourceLabel(e.addon))
            if E.IsOurs(e.addon) then r.src:SetTextColor(1, 0.82, 0) else r.src:SetTextColor(0.7, 0.85, 1) end
            r.text:SetText((e.msg or ""):gsub("^.-[/\\]([^/\\]+%.lua:%d+:)", "%1"):match("^[^\n]*"))
            r.sel:SetShown(n == E.sel)
            r:SetScript("OnClick", function()
                E.sel = n
                if ns.Options and ns.Options.Render then ns.Options:Render(true) end
            end)
            y = y + ROW_H + 1
        end
    end
    local paged = pages > 1
    v.prev:SetShown(paged); v.next:SetShown(paged); v.pageText:SetShown(paged)
    if paged then
        y = y + 8
        v.prev:ClearAllPoints()
        v.prev:SetPoint("TOPLEFT", 0, -y)
        v.pageText:SetText(L.ERR_PAGE:format(E.page, pages))
        v.prev:SetEnabled(E.page > 1)
        v.next:SetEnabled(E.page < pages)
        y = y + 22
    end
    return y + 4
end

-- The chosen error's full text in the window beside the options: coloured, scrollable, a button selects the plain
-- text to copy (the game keeps its clipboard to itself: Ctrl+C).
E.CODE_H = 420
function E.MakeCode(parent)
    local v = CreateFrame("Frame", nil, parent)
    local ok, box = pcall(CreateFrame, "Frame", nil, v, "BackdropTemplate")
    if not ok or not box then box = CreateFrame("Frame", nil, v) end
    if box.SetBackdrop then
        box:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
        box:SetBackdropColor(0.03, 0.03, 0.04, 0.85)
        box:SetBackdropBorderColor(0.4, 0.4, 0.4, 0.8)
    end
    box:SetPoint("TOPLEFT")
    box:SetPoint("BOTTOMRIGHT", 0, 34)
    v.box = box
    local sok, scroll = pcall(CreateFrame, "ScrollFrame", nil, box, "UIPanelScrollFrameTemplate")
    if not sok or not scroll then scroll = CreateFrame("ScrollFrame", nil, box) end
    scroll:SetPoint("TOPLEFT", 8, -8)
    scroll:SetPoint("BOTTOMRIGHT", -28, 8)
    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(400, 10)
    scroll:SetScrollChild(child)
    v.code = child:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    v.code:SetPoint("TOPLEFT")
    v.code:SetJustifyH("LEFT")
    v.code:SetJustifyV("TOP")
    v.code:SetSpacing(3)
    v.scroll, v.child = scroll, child
    local edit = CreateFrame("EditBox", nil, box)
    edit:SetMultiLine(true)
    edit:SetAutoFocus(false)
    edit:SetFontObject(GameFontHighlightSmall)
    edit:SetPoint("TOPLEFT", 8, -8)
    edit:SetPoint("BOTTOMRIGHT", -28, 8)
    edit:SetScript("OnEscapePressed", function(b) b:ClearFocus(); b:Hide(); scroll:Show() end)
    edit:SetScript("OnTextChanged", function(b, user) if user and v.report then b:SetText(v.report); b:HighlightText() end end)
    edit:Hide()
    v.edit = edit
    v.copy = ns.UI.Button(v, 220, 24)
    v.copy:SetPoint("BOTTOMLEFT", 0, 2)
    v.copy:SetScript("OnClick", function()
        if not v.report then return end
        scroll:Hide()
        edit:SetText(v.report)
        edit:Show()
        edit:SetFocus()
        edit:HighlightText()
        v.hint:SetText(L.ERR_COPY_HINT)
    end)
    v.hint = v:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    v.hint:SetPoint("LEFT", v.copy, "RIGHT", 12, 0)
    v.hint:SetTextColor(0.12, 1, 0)
    return v
end

function E.FillCode(v, width)
    local list = db() and db().list or {}
    local e = list[E.sel or 0]
    v.report = e and E.Report(e) or nil
    v.edit:Hide()
    v.scroll:Show()
    v.hint:SetText("")
    v.copy:SetText(L.ERR_COPY)
    v.copy:SetShown(e ~= nil)
    v.child:SetWidth(width - 44)
    v.code:SetWidth(width - 44)
    v.code:SetText(e and E.Pretty(e) or "")
    v.child:SetHeight((v.code:GetStringHeight() or 10) + 4)
    if v.scroll.SetVerticalScroll then v.scroll:SetVerticalScroll(0) end
end

ns.OnLogin(function()
    -- the own error sound became the default (the test builds had the game's quest-failed sound)
    local ed = ns.db.errors
    if ed and not ed.soundV then
        if ed.soundChoice == "questFail" then ed.soundChoice = "fsError" end
        ed.soundV = 1
    end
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
                tostring(fn or "?"), tostring(addon or "?")), E.BlockedDetails(addon), "blocked")
        end)
    end
    -- another addon set its own handler after ours: ours goes in front of it once everything is loaded
    C_Timer.After(2, function()
        if geterrorhandler and seterrorhandler and geterrorhandler() ~= handler then
            local other = geterrorhandler()
            E.wrapper = function(msg, ...)
                E.Catch(msg, debugstack and debugstack(3) or nil)
                return other(msg, ...)
            end
            seterrorhandler(E.wrapper)
        end
        ns.Debug.Set("errorHandler", E.Active() and "ours" or "taken by another addon")
    end)
end)
