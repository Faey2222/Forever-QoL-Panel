local _, ns = ...

-- Shared window look for the setup wizard and the options: Blizzard settings style with a step/category list on the
-- left and the page on the right (icon, title, divider, scrollable content). Controls are described by specs:
--   { type = "header", label }                  section title with a divider
--   { type = "text", label }                    paragraph
--   { type = "check", label, tip, get, set, needs, indent, reload }
--   { type = "note", label, indent }   (a visible hint inside the card)
--   { type = "choice", label, tip, get, set, values = { { value, label }, ... }, needs, indent }
--   { type = "slider", label, tip, get, set, min, max, step, suffix, needs }
--   { type = "button", label, text, tip, func, needs }
-- needs = keys of UI.NEED; while one of them is not met, the control is greyed out and says what it needs.
local UI = {}
ns.UI = UI

local L = setmetatable({}, { __index = function(_, k) return ns.L[k] end })

-- conditions controls depend on: { test, label of what is needed }
UI.NEED = {
    themeRim = { function() return ns.Theme.OwnRim() end, "THEME_FOREVER" },
    panel = { function() return ns.db.panel.enabled end, "OPT_PANEL" },
    xpbar = { function() return ns.db.panel.enabled and ns.db.panel.xpbar end, "OPT_XPBAR" },
    rail = { function() return ns.db.panel.style == "rail" end, "STYLE_RAIL" },
    modern = { function() return ns.db.panel.skin == "modern" end, "SKIN_MODERN" },
    preview = { function() return ns.db.panel.questPreview end, "OPT_DONE" },
    noCollect = { function() return not (ns.db.panel.enabled and ns.db.panel.collectButtons) end, "OPT_COLLECT_OFF" },
    noPanel = { function() return not ns.db.panel.enabled end, "OPT_PANEL_OFF" },
    actionbar = { function() return ns.db.actionbar.enabled end, "OPT_AB" },
    gameplay = { function() return ns.db.gameplay.enabled end, "OPT_GAMEPLAY" },
    nameplates = { function() return ns.db.nameplates.enabled end, "OPT_NP" },
    npcombo = { function() return ns.db.nameplates.combo end, "OPT_NP_COMBO" },
    npthreat = { function() return ns.db.nameplates.threat end, "OPT_NP_THREAT" },
    nptint = { function() return ns.db.nameplates.threatTint end, "OPT_NP_TINT" },
    nptanktint = { function() return ns.db.nameplates.threatTankTint end, "OPT_NP_TANKTINT" },
    npthreatwarn = { function() return ns.db.nameplates.threatWarn end, "OPT_NP_THREAT_WARN" },
    combo = { function() local c = select(2, UnitClass("player")); return c == "ROGUE" or c == "DRUID" end, "NEED_COMBO" },
    druid = { function() return select(2, UnitClass("player")) == "DRUID" end, "NEED_DRUID" },
    dmana = { function() return ns.db.druidmana.enabled end, "OPT_DM" },
    emotes = { function() return ns.db.emotes.enabled end, "SEC_EMOTES" },
    dmlow = { function() return ns.db.druidmana.low end, "OPT_DM_LOW" },
    warnings = { function() return ns.db.warnings.enabled end, "OPT_WARNINGS" },
    tooltip = { function() return ns.db.tooltip.enabled end, "OPT_TOOLTIP" },
    zone = { function() return ns.db.panel.items.zone end, "ITEM_zone" },
    xph = { function() return ns.db.panel.items.xph end, "ITEM_xph" },
    clock = { function() return ns.db.panel.items.clock end, "ITEM_clock" },
    addons = { function() return ns.db.panel.items.addons end, "ITEM_addons" },
    food = { function() return ns.db.warnings.food end, "OPT_WARN_FOOD" },
    xptext = { function() return ns.db.panel.xpText end, "OPT_XPTEXT" },
    lootopt = { function() return ns.db.lootopt.enabled end, "SEC_LOOTOPT" },
    btnrange = { function() return ns.db.buttons.range end, "OPT_BTN_RANGE" },
    cbtarget = { function() return ns.db.castbar.target == "free" end, "PLACE_FREE" },
    cbfocus = { function() return ns.db.castbar.focus == "free" end, "PLACE_FREE" },
    btncd = { function() return ns.db.buttons.cd end, "OPT_BTN_CD" },
    repbar = { function() return ns.db.panel.enabled and ns.db.panel.repBar end, "OPT_REPBAR" },
    repfree = { function() return ns.db.panel.repPlace == "free" end, "PLACE_FREE" },
    xpfree = { function() return ns.db.panel.xpPlace == "free" end, "PLACE_FREE" },
    xpring = { function() return ns.db.panel.xpPlace == "minimap" end, "PLACE_MINIMAP" },
    mmsquare = { function() return ns.db.minimap.shape == "square" end, "NEED_MM_SQUARE" },
    repring = { function() return ns.db.panel.repPlace == "minimap" end, "PLACE_MINIMAP" },
    petbar = { function() return ns.db.panel.petBar end, "SEC_PET" },
    petside = { function() return ns.db.panel.petPlace == "side" end, "PET_SIDE" },
    petattach = { function() return ns.db.panel.petPlace == "attach" end, "PET_ATTACH" },
    petfree = { function() return ns.db.panel.petPlace == "free" end, "PLACE_FREE" },
    petportrait = { function() return ns.db.panel.petPlace == "portrait" end, "PET_PORTRAIT" },
    disenchant = { function() return ns.db.tooltip.disenchant end, "OPT_TT_DE" },
    radar = { function() return ns.db.radar.enabled end, "SEC_RADAR" },
    together = { function() return ns.db.together.enabled end, "SEC_TOGETHER" },
    togturnin = { function() return ns.db.together.turnInWatch end, "OPT_TOG_TURNIN" },
    radartm = { function() return ns.db.radar.targetMe end, "OPT_RADAR_TARGETME" },
    xpnotring = { function() return ns.db.panel.xpPlace ~= "minimap" end, "NEED_XP_NOT_RING" },
    reptext = { function() return ns.db.panel.repText end, "OPT_XPTEXT" },
    procs = { function() return ns.db.procs.enabled end, "SEC_PROCS" },
    procsound = { function() return ns.db.procs.sound end, "OPT_PROC_SOUND" },
    hunter = { function() return select(2, UnitClass("player")) == "HUNTER" end, "NEED_HUNTER" },
    warlock = { function() return select(2, UnitClass("player")) == "WARLOCK" end, "NEED_WARLOCK" },
    flask = { function() return ns.db.warnings.flask end, "OPT_WARN_FLASK" },
    wclass = { function() return ns.db.warnings.classBuffs end, "OPT_WARN_CLASS" },
    errors = { function() return ns.db.errors.enabled end, "SEC_ERRORS" },
    errsound = { function() return ns.db.errors.sound end, "OPT_ERR_SOUND" },
    wexpiring = { function() return ns.db.warnings.expiring end, "OPT_WARN_EXPIRING" },
    wweapon = { function() return ns.db.warnings.weapon end, "OPT_WARN_WEAPON" },
    ammo = { function() return ns.db.warnings.ammo end, "OPT_WARN_AMMO" },
    togwin = { function() return ns.db.together.window end, "OPT_TOG_WINDOW" },
    loskip = { function() return ns.db.lootopt.skipOn ~= false end, "OPT_LI_ON" },
    toglog = { function() return ns.db.together.logButton ~= false end, "OPT_TOG_LOGBUTTON" },
    togmap = { function() return ns.db.together.mapGlow ~= false end, "OPT_TOG_MAPGLOW" },
    togown = { function() return ns.db.together.place ~= "tracker" end, "TOG_PLACE_WINDOW" },
    wbag = { function() return ns.db.warnings.bag end, "OPT_WARN_BAG" },
    wbgshadow = { function() return ns.db.warnings.background == "shadow" end, "OPT_WARN_BG" },
    wgammo = { function() return ns.db.warnings.groupAmmo end, "OPT_WARN_GAMMO" },
    wpanel = { function() return (ns.db.warnings.showAt or "screen") ~= "screen" end, "OPT_WARN_SHOWAT" },
    lootText = { function() return ns.db.gameplay.lootText end, "OPT_GP_LOOTTEXT" },
    fishing = { function() return ns.db.fishing.enabled end, "SEC_FISHING" },
    fishloud = { function() return ns.db.fishing.loud end, "OPT_FISH_LOUD" },
}

-- nil when everything needed is there, otherwise the "Requires: ..." text
function UI.Missing(needs)
    if not needs then return nil end
    local names = {}
    for _, n in ipairs(needs) do
        local need = UI.NEED[n]
        if need and not need[1]() then names[#names + 1] = L[need[2]] end
    end
    if #names == 0 then return nil end
    return L.REQUIRES:format(table.concat(names, ", "))
end

local function click()
    if PlaySound then PlaySound(SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or 856) end
end

-- Theme colours ---------------------------------------------------------------------------------------
-- Everything the windows draw themselves takes its colours from the theme (Theme.lua); painted again when it changes.
local function th(key) return ns.Theme.Get()[key] end
local painted = setmetatable({}, { __mode = "k" })   -- region -> function(region) that colours it
local function paint(r, fn) painted[r] = fn; fn(r) end
function UI.Repaint() for r, fn in pairs(painted) do fn(r) end end
local function gradient(t, dir, c1, a1, c2, a2)
    t:SetColorTexture(1, 1, 1, 1)
    if t.SetGradient and CreateColor then
        t:SetGradient(dir, CreateColor(c1[1], c1[2], c1[3], a1), CreateColor(c2[1], c2[2], c2[3], a2))
    else
        t:SetColorTexture(c2[1], c2[2], c2[3], (a1 + a2) / 2)
    end
end
UI.Gradient = gradient

-- a flat box: the theme's card colour with a hairline around it (the list and the page of a window)
local function box(parent, alpha)
    local f = CreateFrame("Frame", nil, parent)
    f.bg = f:CreateTexture(nil, "BACKGROUND")
    f.bg:SetAllPoints()
    f.edges = {}
    for i = 1, 4 do f.edges[i] = f:CreateTexture(nil, "BORDER") end
    f.edges[1]:SetPoint("TOPLEFT"); f.edges[1]:SetPoint("TOPRIGHT"); f.edges[1]:SetHeight(1)
    f.edges[2]:SetPoint("BOTTOMLEFT"); f.edges[2]:SetPoint("BOTTOMRIGHT"); f.edges[2]:SetHeight(1)
    f.edges[3]:SetPoint("TOPLEFT"); f.edges[3]:SetPoint("BOTTOMLEFT"); f.edges[3]:SetWidth(1)
    f.edges[4]:SetPoint("TOPRIGHT"); f.edges[4]:SetPoint("BOTTOMRIGHT"); f.edges[4]:SetWidth(1)
    paint(f, function(b)
        local c, l = th("card"), th("line")
        b.bg:SetColorTexture(c[1], c[2], c[3], alpha or c[4])
        for _, e in ipairs(b.edges) do e:SetColorTexture(l[1], l[2], l[3], l[4]) end
    end)
    return f
end
UI.Box = box
local function inset(parent) return box(parent) end

-- A button in the windows' look: dark, a hairline in the theme's colour, the label in its accent; lit on hover,
-- pressed a pixel lower. primary: filled with the highlight colour (the main action of a window).
function UI.Button(parent, w, h, text, primary)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(w or 120, h or 24)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    b.shine = b:CreateTexture(nil, "BACKGROUND", nil, 1)
    b.shine:SetPoint("TOPLEFT", 1, -1)
    b.shine:SetPoint("BOTTOMRIGHT", -1, 1)
    b.edges = {}
    for i = 1, 4 do b.edges[i] = b:CreateTexture(nil, "BORDER") end
    b.edges[1]:SetPoint("TOPLEFT"); b.edges[1]:SetPoint("TOPRIGHT"); b.edges[1]:SetHeight(1)
    b.edges[2]:SetPoint("BOTTOMLEFT"); b.edges[2]:SetPoint("BOTTOMRIGHT"); b.edges[2]:SetHeight(1)
    b.edges[3]:SetPoint("TOPLEFT"); b.edges[3]:SetPoint("BOTTOMLEFT"); b.edges[3]:SetWidth(1)
    b.edges[4]:SetPoint("TOPRIGHT"); b.edges[4]:SetPoint("BOTTOMRIGHT"); b.edges[4]:SetWidth(1)
    b.hl = b:CreateTexture(nil, "HIGHLIGHT")
    b.hl:SetPoint("TOPLEFT", 1, -1)
    b.hl:SetPoint("BOTTOMRIGHT", -1, 1)
    local fs = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    fs:SetPoint("CENTER", 0, 0)
    b:SetFontString(fs)
    b.primary = primary
    paint(b, function(x)
        local hi, acc, l = th("hi"), th("accent"), th("line")
        if x.primary then
            gradient(x.bg, "VERTICAL", { hi[1] * 0.45, hi[2] * 0.45, hi[3] * 0.45 }, 1, hi, 0.9)
        else
            local c = th("mfill")
            x.bg:SetColorTexture(c[1], c[2], c[3], 0.95)
        end
        gradient(x.shine, "VERTICAL", hi, 0, { 1, 1, 1 }, x.primary and 0.12 or 0.05)
        for _, e in ipairs(x.edges) do
            if x.primary then e:SetColorTexture(hi[1], hi[2], hi[3], 1) else e:SetColorTexture(l[1], l[2], l[3], math.min(1, l[4] * 2)) end
        end
        x.hl:SetColorTexture(hi[1], hi[2], hi[3], 0.22)
        local fs2 = x:GetFontString()
        if fs2 then
            if x.primary then fs2:SetTextColor(1, 1, 1) else fs2:SetTextColor(acc[1], acc[2], acc[3]) end
        end
    end)
    b:SetScript("OnMouseDown", function(x) if x:IsEnabled() then local f2 = x:GetFontString(); if f2 then f2:SetPoint("CENTER", 0, -1) end end end)
    b:SetScript("OnMouseUp", function(x) local f2 = x:GetFontString(); if f2 then f2:SetPoint("CENTER", 0, 0) end end)
    hooksecurefunc(b, "SetEnabled", function(x, on)
        local f2 = x:GetFontString()
        if not f2 then return end
        if on then painted[x](x) else f2:SetTextColor(0.5, 0.5, 0.5) end
    end)
    if text then b:SetText(text) end
    return b
end

-- An icon framed like the panel's icons (its setting iconBorder): round (a round cut with a thin ring), square (the
-- action button frame) or none. owner: the frame the mask belongs to; icon, ring: its textures; size: the icon's.
function UI.StyleIcon(owner, icon, ring, size)
    local style = ns.db.panel.iconBorder or "round"
    if icon.fqpMasked then icon:RemoveMaskTexture(icon.fqpMask); icon.fqpMasked = false end
    ring:Hide()
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local rs
    if style == "round" then
        if not icon.fqpMask then
            icon.fqpMask = owner:CreateMaskTexture()
            icon.fqpMask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
            icon.fqpMask:SetAllPoints(icon)
        end
        icon:AddMaskTexture(icon.fqpMask)
        icon.fqpMasked = true
        if ns.SetAtlas(ring, "ring", { "voicechat-portrait-ring", "worldquest-tracker-ring" }) then rs = size * 1.22 end
    elseif style == "square" then
        if ns.SetAtlas(ring, "frame", { "ui-hud-actionbar-iconframe", "ui-hud-actionbar-iconframe-c60" }) then rs = size * 1.16 end
    end
    if rs then
        ring:ClearAllPoints()
        ring:SetPoint("CENTER", icon, "CENTER")
        ring:SetSize(rs, rs)
        ring:Show()
    end
end

-- an icon in the panel's icon frame (page headers, wizard tiles)
function UI.Icon(parent, size)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(size, size)
    holder.icon = holder:CreateTexture(nil, "ARTWORK")
    holder.icon:SetPoint("CENTER")
    holder.icon:SetSize(size * 0.82, size * 0.82)
    holder.ring = holder:CreateTexture(nil, "OVERLAY")
    function holder:Restyle() UI.StyleIcon(self, self.icon, self.ring, size * 0.82) end
    holder:Restyle()
    return holder
end

-- The game's mark for something new since Forever (a glowing turquoise diamond), as text markup to stand behind a
-- name; without that art a green "New".
local NEW_ATLAS = { "plunderstorm-new-dot-lg", "plunderstorm-new-dot-sm" }
function UI.NewMark(size)
    local name = ns.ResolveAtlas("newMark", NEW_ATLAS)
    if name then return ("|A:%s:%d:%d|a"):format(name, size, size) end
    return "|cff20ff20" .. (L.WZ_NEW or "New") .. "|r"
end
-- the same as a texture (the navigation)
function UI.SetNewMark(tex)
    if ns.SetAtlas(tex, "newMark", NEW_ATLAS) then tex:Show() return true end
    tex:Hide()
end

-- a list entry: the chosen one lit from the left in the highlight colour with a bar of the accent at its edge
local function listTextures(b)
    b.sel = b:CreateTexture(nil, "BACKGROUND")
    b.sel:SetAllPoints()
    b.selBar = b:CreateTexture(nil, "BORDER")
    b.selBar:SetPoint("TOPLEFT"); b.selBar:SetPoint("BOTTOMLEFT"); b.selBar:SetWidth(3)
    b.hl = b:CreateTexture(nil, "HIGHLIGHT")
    b.hl:SetAllPoints()
    hooksecurefunc(b.sel, "SetShown", function(t, on) b.selBar:SetShown(on) end)
    hooksecurefunc(b.sel, "Hide", function() b.selBar:Hide() end)
    paint(b, function(x)
        local hi, acc = th("hi"), th("accent")
        gradient(x.sel, "HORIZONTAL", hi, 0.32, hi, 0.02)
        x.selBar:SetColorTexture(acc[1], acc[2], acc[3], 1)
        gradient(x.hl, "HORIZONTAL", { 1, 1, 1 }, 0.08, { 1, 1, 1 }, 0)
    end)
end
UI.ListTextures = listTextures

-- Window ---------------------------------------------------------------------------

local Window = {}

-- opts: width, height, navWidth
function UI.Window(name, opts)
    local W, H, NAV = opts.width or 780, opts.height or 540, opts.navWidth or 210
    -- the panel's frame (UI.Skin) with a header of its own: the emblem, the name, the close button
    local f = CreateFrame("Frame", name, UIParent)
    for k, v in pairs(Window) do f[k] = v end
    f:SetSize(W, H)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetToplevel(true)
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f.emblem = f:CreateTexture(nil, "ARTWORK")
    f.emblem:SetSize(42, 42)
    f.emblem:SetPoint("TOPLEFT", 14, -8)
    f.emblem:SetTexture(ns.Tex("logo"))
    f.titleText = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    f.titleText:SetPoint("LEFT", f.emblem, "RIGHT", 8, 5)
    f.titleText:SetText(ns.title)
    f.subText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.subText:SetPoint("TOPLEFT", f.titleText, "BOTTOMLEFT", 0, -2)
    f.subText:SetText(ns.subtitle)
    function f:SetTitle(t) self.titleText:SetText(t) end
    -- a line under the header, bright in the middle of the left, fading out to the right
    f.headLine = f:CreateTexture(nil, "ARTWORK")
    f.headLine:SetPoint("TOPLEFT", 12, -56)
    f.headLine:SetPoint("TOPRIGHT", -12, -56)
    f.headLine:SetHeight(1)
    local cok, close = pcall(CreateFrame, "Button", nil, f, "UIPanelCloseButtonNoScripts")
    if not cok or not close then cok, close = pcall(CreateFrame, "Button", nil, f, "UIPanelCloseButton") end
    if cok and close then
        close:SetPoint("TOPRIGHT", -8, -10)
        close:SetScript("OnClick", function() f:Hide() end)
        f.closeX = close
    end
    paint(f, function(w)
        local acc, sub, l = th("accent"), th("sub"), th("line")
        w.titleText:SetTextColor(acc[1], acc[2], acc[3])
        w.subText:SetTextColor(sub[1], sub[2], sub[3])
        gradient(w.headLine, "HORIZONTAL", acc, 0.55, l, 0)
    end)
    tinsert(UISpecialFrames, name)

    -- opts.rail: a narrow bar of icons left of the list (the main sections); the list shows one section's pages
    local RAIL = opts.rail or 0
    f.railWidth = RAIL > 0 and RAIL + 6 or 0
    if RAIL > 0 then
        f.rail = inset(f)
        f.rail:SetPoint("TOPLEFT", 14, -66)
        f.rail:SetPoint("BOTTOMLEFT", 14, 46)
        f.rail:SetWidth(RAIL)
        f.railRows = {}
    end
    f.nav = inset(f)
    f.nav:SetPoint("TOPLEFT", 14 + f.railWidth, -66)
    f.nav:SetPoint("BOTTOMLEFT", 14 + f.railWidth, 46)
    f.nav:SetWidth(NAV)
    f.navWidth = NAV
    f.navRows = {}
    -- the list scrolls when the window is lower than it: mouse wheel, a thin gold bar shows where you are
    f.navScroll = CreateFrame("ScrollFrame", nil, f.nav)
    f.navScroll:SetPoint("TOPLEFT", 0, -4)
    f.navScroll:SetPoint("BOTTOMRIGHT", 0, 4)
    f.navList = CreateFrame("Frame", nil, f.navScroll)
    f.navList:SetSize(NAV, 10)
    f.navScroll:SetScrollChild(f.navList)
    f.navScroll:EnableMouseWheel(true)
    f.navScroll:SetScript("OnMouseWheel", function(_, delta) f:ScrollNav(f.navScroll:GetVerticalScroll() - delta * 62) end)
    f.navScroll:SetScript("OnSizeChanged", function() f:ScrollNav(f.navScroll:GetVerticalScroll()) end)
    f.navThumb = f.nav:CreateTexture(nil, "OVERLAY")
    paint(f.navThumb, function(t) local a = th("accent"); t:SetColorTexture(a[1], a[2], a[3], 0.45) end)
    f.navThumb:SetWidth(3)
    f.navThumb:Hide()

    local b = inset(f)
    f.body = b
    b:SetPoint("TOPLEFT", f.nav, "TOPRIGHT", 8, 0)
    b:SetPoint("BOTTOMRIGHT", -14, 46)
    f.bodyWidth = W - NAV - 26 - f.railWidth

    -- warm light from the top behind the header
    b.glow = b:CreateTexture(nil, "BACKGROUND", nil, 2)
    b.glow:SetPoint("TOPLEFT", 3, -3)
    b.glow:SetPoint("TOPRIGHT", -3, -3)
    b.glow:SetHeight(110)
    paint(b.glow, function(t) local g = th("glow"); gradient(t, "VERTICAL", g, 0, g, 0.3) end)

    b.icon = UI.Icon(b, 58)
    b.icon:SetPoint("TOPLEFT", 22, -20)
    b.title = b:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    b.title:SetPoint("TOPLEFT", 96, -26)
    b.title:SetJustifyH("LEFT")
    b.title:SetWordWrap(false)
    b.badge = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    b.badge:SetPoint("LEFT", b.title, "RIGHT", 10, 0)
    b.badge:SetTextColor(0.12, 1, 0)
    b.sub = b:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    b.sub:SetPoint("TOPLEFT", b.title, "BOTTOMLEFT", 0, -6)
    b.divider = b:CreateTexture(nil, "ARTWORK")
    b.divider:SetPoint("TOPLEFT", 16, -96)
    b.divider:SetPoint("TOPRIGHT", -16, -96)
    b.divider:SetHeight(1)
    paint(b.divider, function(t) local a, l = th("accent"), th("line"); gradient(t, "HORIZONTAL", a, 0.45, l, 0.05) end)

    -- scrollable content below the header
    local sok, scroll = pcall(CreateFrame, "ScrollFrame", nil, b, "ScrollFrameTemplate")
    if not sok or not scroll then
        sok, scroll = pcall(CreateFrame, "ScrollFrame", nil, b, "UIPanelScrollFrameTemplate")
    end
    if not sok or not scroll then scroll = CreateFrame("ScrollFrame", nil, b) end
    scroll:SetPoint("TOPLEFT", 8, -104)
    scroll:SetPoint("BOTTOMRIGHT", -26, 6)
    f.scroll = scroll
    f.content = CreateFrame("Frame", nil, scroll)
    f.content:SetSize(f.bodyWidth - 34, 10)
    scroll:SetScrollChild(f.content)
    f.contentWidth = f.bodyWidth - 34 - 32
    f.pool = {}

    -- resizable: grip in the corner, size kept per window; the page is laid out again for the new width
    f.minW, f.minH = opts.minWidth or 640, opts.minHeight or 440
    f:SetResizable(true)
    if f.SetResizeBounds then
        f:SetResizeBounds(f.minW, f.minH, 1600, 1200)
    elseif f.SetMinResize then
        f:SetMinResize(f.minW, f.minH)
    end
    local grip = CreateFrame("Button", nil, f)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", -3, 3)
    grip:SetFrameLevel(f:GetFrameLevel() + 20)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", function() f:StartSizing("BOTTOMRIGHT") end)
    grip:SetScript("OnMouseUp", function()
        f:StopMovingOrSizing()
        f:SaveSize()
    end)
    f.grip = grip
    f:SetScript("OnSizeChanged", function() UI.Skin(f); f:Layout() end)
    local saved = ns.db.windows and ns.db.windows[name]
    if saved and saved.w and saved.h then
        -- a size kept from before the icon bar: as much wider as the bar takes
        local w = saved.w
        if f.railWidth > 0 and not saved.rail then w = w + f.railWidth; saved.w, saved.rail = w, true end
        f:SetSize(math.max(f.minW, w), math.max(f.minH, saved.h))
    end
    f.windowName = name
    UI.Skin(f)
    f:Layout()
    UI.windows = UI.windows or {}
    UI.windows[#UI.windows + 1] = f
    return f
end

-- search field on top of the list; onSearch(text) on every change
function Window:EnableSearch(onSearch)
    -- in the header, left of the close button
    local ok, box = pcall(CreateFrame, "EditBox", nil, self, "SearchBoxTemplate")
    if not ok or not box then box = CreateFrame("EditBox", nil, self, "InputBoxTemplate") end
    box:SetHeight(22)
    box:SetWidth(240)
    box:SetPoint("TOPRIGHT", -46, -18)
    box:SetAutoFocus(false)
    box:HookScript("OnTextChanged", function(b) onSearch(strtrim(b:GetText() or "")) end)
    box:SetScript("OnEscapePressed", function(b) b:SetText(""); b:ClearFocus() end)
    self.search = box
end

-- the page list shown or not (a main section with a single page has none): the body takes its place
function Window:ShowNav(on)
    on = on and true or false
    if self.navOn == on then return end
    self.navOn = on
    self.nav:SetShown(on)
    self.body:ClearAllPoints()
    if on then self.body:SetPoint("TOPLEFT", self.nav, "TOPRIGHT", 8, 0)
    else self.body:SetPoint("TOPLEFT", 14 + (self.railWidth or 0), -66) end
    self.body:SetPoint("BOTTOMRIGHT", -14, 46)
    self:Layout()
end

-- scrolls the list to y (clamped) and places the position bar
function Window:ScrollNav(y)
    local view, total = self.navScroll:GetHeight() or 0, self.navList:GetHeight() or 0
    local maxY = math.max(0, total - view)
    y = math.max(0, math.min(maxY, y or 0))
    self.navScroll:SetVerticalScroll(y)
    local t = self.navThumb
    if maxY <= 0 or view <= 0 then t:Hide() return end
    local h = math.max(24, view * view / total)
    t:ClearAllPoints()
    t:SetPoint("TOPRIGHT", self.navScroll, "TOPRIGHT", -3, -(y / maxY) * (view - h))
    t:SetHeight(h)
    t:Show()
end

function Window:SetSearchHint(text)
    local box = self.search
    local hint = box and (rawget(box, "Instructions") or rawget(box, "instructions"))
    if hint and hint.SetText then hint:SetText(text) end
end

function Window:SaveSize()
    ns.db.windows = ns.db.windows or {}
    ns.db.windows[self.windowName] = { w = math.floor(self:GetWidth() + 0.5), h = math.floor(self:GetHeight() + 0.5),
        rail = self.railWidth > 0 or nil }
end

-- widths follow the window; the owner re-renders its page (throttled to one layout per frame while dragging)
function Window:Layout()
    local w = self:GetWidth() or 0
    self.bodyWidth = w - (self.navOn == false and -8 or self.navWidth) - 26 - (self.railWidth or 0)
    self.contentWidth = self.bodyWidth - 34 - 32
    self.content:SetWidth(self.bodyWidth - 34)
    if not self.onLayout or self.layoutPending then return end
    self.layoutPending = true
    C_Timer.After(0, function()
        self.layoutPending = false
        if self:IsShown() then self.onLayout() end
    end)
end

-- The icon bar: the main sections, an icon with its name below; the chosen one lit. items: { { icon, title,
-- fresh = bool } }; onClick(index).
function Window:SetRail(items, active, onClick)
    if not self.rail then return end
    local RW = self.rail:GetWidth() or 76
    local y = 6
    for i, item in ipairs(items) do
        local r = self.railRows[i]
        if not r then
            r = CreateFrame("Button", nil, self.rail)
            listTextures(r)
            r.icon = r:CreateTexture(nil, "ARTWORK")
            r.icon:SetSize(28, 28)
            r.icon:SetPoint("TOP", 0, -7)
            r.ring = r:CreateTexture(nil, "OVERLAY")
            r.label = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            r.label:SetPoint("TOP", r.icon, "BOTTOM", 0, -4)
            r.label:SetWidth(RW - 8)
            r.label:SetWordWrap(false)
            r.dot = r:CreateTexture(nil, "OVERLAY", nil, 2)
            r.dot:SetSize(14, 14)
            r.dot:SetPoint("TOPRIGHT", -6, -4)
            r.dot:Hide()
            r:SetScript("OnEnter", function(b)
                GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
                GameTooltip:SetText(b.title or "", 1, 1, 1)
                GameTooltip:Show()
            end)
            r:SetScript("OnLeave", function() GameTooltip:Hide() end)
            self.railRows[i] = r
        end
        r:ClearAllPoints()
        -- a section marked bottom (the development tools) sits at the foot of the bar
        if item.bottom then r:SetPoint("BOTTOMLEFT", 4, 6) else r:SetPoint("TOPLEFT", 4, -y) end
        r:SetSize(RW - 8, 58)
        r.title = item.title
        r.icon:SetTexture(item.icon)
        local style = ns.db.panel.iconBorder
        if r.iconStyle ~= style then r.iconStyle = style; UI.StyleIcon(r, r.icon, r.ring, 28) end
        r.label:SetText(item.title)
        r.label:SetFontObject(i == active and GameFontNormalSmall or GameFontHighlightSmall)
        r.sel:SetShown(i == active)
        r.dot:SetShown(item.fresh and UI.SetNewMark(r.dot) and true or false)
        r:SetScript("OnClick", function() click(); onClick(i) end)
        r:Show()
        y = y + 62
    end
    for i = #items + 1, #self.railRows do self.railRows[i]:Hide() end
end

-- items: { { icon, title, mark = bool, new = text, off = bool } } or { header = text } for a group title;
-- onClick(index) gets the index into items
function Window:SetNav(items, active, onClick)
    local y = 2
    local activeTop, activeBottom
    for i, item in ipairs(items) do
        local r = self.navRows[i]
        if not r then
            r = CreateFrame("Button", nil, self.navList)
            listTextures(r)
            r.icon = r:CreateTexture(nil, "ARTWORK")
            r.icon:SetSize(22, 22)
            r.icon:SetPoint("LEFT", 10, 0)
            r.ring = r:CreateTexture(nil, "OVERLAY")
            r.label = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            r.label:SetJustifyH("LEFT")
            r.label:SetWordWrap(false)
            r.mark = r:CreateTexture(nil, "OVERLAY")
            r.mark:SetSize(14, 14)
            r.mark:SetPoint("RIGHT", -8, 0)
            r.mark:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
            r.new = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            r.new:SetPoint("RIGHT", -8, 0)
            -- something new on the page: the game's turquoise diamond
            r.dot = r:CreateTexture(nil, "OVERLAY")
            r.dot:SetSize(16, 16)
            r.dot:SetPoint("RIGHT", -9, 0)
            r.dot:Hide()
            self.navRows[i] = r
        end
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 6, -y)
        r.label:ClearAllPoints()
        if item.header then
            -- group title: small gold caps, not clickable
            r:SetSize(self.navWidth - 12, 24)
            r:EnableMouse(false)
            r.icon:Hide(); r.ring:Hide(); r.mark:Hide(); r.sel:Hide(); r.hl:Hide(); r.dot:Hide()
            r.label:SetPoint("BOTTOMLEFT", 8, 3)
            r.label:SetPoint("RIGHT", -8, 0)
            r.label:SetFontObject(GameFontNormalSmall)
            r.label:SetText(item.header)
            r.new:SetText("")
            y = y + (i > 1 and 28 or 24)
        else
            r:SetSize(self.navWidth - 12, 30)
            r:EnableMouse(true)
            r.hl:Show()
            r.icon:Show()
            r.iconStyle = nil
            r.label:SetPoint("LEFT", r.icon, "RIGHT", 8, 0)
            r.label:SetPoint("RIGHT", -34, 0)
            r:SetScript("OnClick", function() click(); onClick(i) end)
            r.icon:SetTexture(item.icon)
            -- framed like the panel's icons (its setting), checked again when that changes
            local style = ns.db.panel.iconBorder
            if r.iconStyle ~= style then r.iconStyle = style; UI.StyleIcon(r, r.icon, r.ring, 22) end
            r.icon:SetDesaturated(item.off and true or false)
            r.icon:SetAlpha(item.off and 0.6 or 1)
            r.label:SetText(item.title)
            r.label:SetFontObject(i == active and GameFontNormal or (item.off and GameFontDisable or GameFontHighlight))
            r.sel:SetShown(i == active)
            r.mark:SetShown(item.mark and true or false)
            -- "NEW" in green, a switched-off feature says "Off" in grey
            r.new:SetText(item.new or (item.off and L.NAV_OFF) or "")
            if item.new then r.new:SetTextColor(0.12, 1, 0) else r.new:SetTextColor(0.5, 0.5, 0.5) end
            -- the page has something new (the diamond; without the art the green "New" text)
            r.dot:Hide()
            if item.fresh and not item.new and not item.mark then
                if UI.SetNewMark(r.dot) then
                    -- a switched-off page keeps its "Off", the diamond stands before it
                    r.dot:ClearAllPoints()
                    if item.off then r.dot:SetPoint("RIGHT", r.new, "LEFT", -4, 0) else r.dot:SetPoint("RIGHT", -9, 0) end
                else
                    r.new:SetText(L.WZ_NEW or "New"); r.new:SetTextColor(0.12, 1, 0)
                end
            end
            if i == active then activeTop, activeBottom = y, y + 30 end
            y = y + 31
        end
        r:Show()
    end
    for i = #items + 1, #self.navRows do self.navRows[i]:Hide() end
    self.navList:SetSize(self.navWidth, y + 4)
    -- the chosen page stays in view
    local cur, view = self.navScroll:GetVerticalScroll() or 0, self.navScroll:GetHeight() or 0
    if activeTop and view > 0 then
        if activeTop < cur then cur = activeTop - 4
        elseif activeBottom > cur + view then cur = activeBottom - view + 4 end
    end
    self:ScrollNav(cur)
end

-- toggle: nil, or { get, set, label, tip } = the page's master switch, top right in the header
-- tabs: nil, or { items = { { title, off } }, active, onClick(n) }: tabs below the title in place of the subtitle
-- action: nil or { label, fn, tip } = a button in the header, always in view (e.g. "Show" to try a feature out)
function Window:SetHead(icon, title, sub, badge, toggle, tabs, action)
    local b = self.body
    b.icon.icon:SetTexture(icon)
    b.icon:Restyle()
    b.title:SetText(title)
    b.sub:SetText(sub or "")
    b.badge:SetText(badge or "")
    self:SetTabs(tabs)
    if not b.master then
        local m = CreateFrame("CheckButton", nil, b, "UICheckButtonTemplate")
        m:SetSize(30, 30)
        m:SetPoint("TOPRIGHT", -20, -30)
        local own = rawget(m, "Text") or rawget(m, "text")
        if own then own:SetText("") end
        m.label = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        m.label:SetPoint("RIGHT", m, "LEFT", -4, 1)
        m:SetScript("OnEnter", function(self)
            if not self.tip then return end
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            GameTooltip:SetText(self.tip, 1, 1, 1, 1, true)
            GameTooltip:Show()
        end)
        m:SetScript("OnLeave", function() GameTooltip:Hide() end)
        b.master = m
    end
    local m = b.master
    if toggle then
        m.label:SetText(toggle.label or L.OPT_ENABLED)
        m.tip = toggle.tip
        local on = toggle.get() and true or false
        m:SetChecked(on)
        m.label:SetTextColor(on and 0.12 or 0.6, on and 1 or 0.6, on and 0 or 0.6)
        m:SetScript("OnClick", function(btn)
            click()
            toggle.set(btn:GetChecked() and true or false)
            ns.Refresh()
            if toggle.onChange then toggle.onChange() end
        end)
        m:Show(); m.label:Show()
    else
        m:Hide(); m.label:Hide()
    end
    if not b.action then
        b.action = UI.Button(b, 100, 24)
        b.action:SetScript("OnEnter", function(self)
            if not self.tip then return end
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            GameTooltip:SetText(self.tip, 1, 1, 1, 1, true)
            GameTooltip:Show()
        end)
        b.action:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    local a = b.action
    if action then
        a:SetText(action[1])
        a.tip = action[3]
        local fs = a:GetFontString()
        a:SetWidth(math.max(80, ((fs and fs:GetStringWidth()) or 60) + 28))
        a:ClearAllPoints()
        if toggle then a:SetPoint("RIGHT", m.label, "LEFT", -14, 0) else a:SetPoint("TOPRIGHT", -20, -33) end
        a:SetScript("OnClick", function() click(); action[2]() end)
        a:Show()
    else
        a:Hide()
    end
    -- the title fits between the icon and what stands right of it (the badge, the on/off switch): a long one in the
    -- smaller font, cut off only if even that is too wide
    local room = (b:GetWidth() or 600) - 96 - 24
    if badge and badge ~= "" then room = room - (b.badge:GetStringWidth() or 30) - 12 end
    if toggle then room = room - 30 - 20 - (m.label:GetStringWidth() or 60) - 16 end
    if action then room = room - (a:GetWidth() or 100) - 14 end
    b.title:SetWidth(0)
    b.title:SetFontObject(GameFontNormalHuge)
    if (b.title:GetStringWidth() or 0) > room then b.title:SetFontObject(GameFontNormalLarge) end
    b.title:SetWidth(math.max(80, math.min(b.title:GetStringWidth() or room, room)))
end

-- Tabs: tab-shaped boxes standing on the header's divider, below the title. The chosen one is lit (gold glow, gold
-- text, open towards the page), the others dark with grey text; a switched-off part greyer still.
local TAB_H = 30
function Window:SetTabs(tabs)
    local b = self.body
    b.tabs = b.tabs or {}
    local items = tabs and tabs.items or {}
    b.sub:SetShown(#items == 0)
    local x = 96
    for n, item in ipairs(items) do
        local t = b.tabs[n]
        if not t then
            t = CreateFrame("Button", nil, b)
            t:SetHeight(TAB_H)
            t.bg = t:CreateTexture(nil, "BACKGROUND")
            t.bg:SetAllPoints()
            t.glow = t:CreateTexture(nil, "BACKGROUND", nil, 1)
            t.glow:SetAllPoints()

            -- border: top, left, right (open at the bottom, towards the page)
            t.edges = {}
            for i = 1, 3 do t.edges[i] = t:CreateTexture(nil, "BORDER") end
            t.edges[1]:SetPoint("TOPLEFT"); t.edges[1]:SetPoint("TOPRIGHT"); t.edges[1]:SetHeight(1)
            t.edges[2]:SetPoint("TOPLEFT"); t.edges[2]:SetPoint("BOTTOMLEFT"); t.edges[2]:SetWidth(1)
            t.edges[3]:SetPoint("TOPRIGHT"); t.edges[3]:SetPoint("BOTTOMRIGHT"); t.edges[3]:SetWidth(1)
            t.label = t:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            t.label:SetPoint("CENTER", 0, 0)
            t.hl = t:CreateTexture(nil, "HIGHLIGHT")
            t.hl:SetAllPoints()
            paint(t.hl, function(x) local h = th("hi"); x:SetColorTexture(h[1], h[2], h[3], 0.12) end)
            b.tabs[n] = t
        end
        local active = n == tabs.active
        -- a tab holding something new: the game's turquoise diamond behind its name
        t.label:SetText(item.title .. (item.fresh and ("  " .. UI.NewMark(14)) or ""))
        -- the same size whether chosen or not (gold when chosen): a tab never changes its width
        t.label:SetFontObject(active and GameFontNormal or (item.off and GameFontDisable or GameFontHighlight))
        local mf, hi, ln = th("mfill"), th("hi"), th("line")
        if active then t.bg:SetColorTexture(mf[1] * 1.6, mf[2] * 1.6, mf[3] * 1.6, 0.95) else t.bg:SetColorTexture(mf[1], mf[2], mf[3], 0.85) end
        gradient(t.glow, "VERTICAL", hi, 0.04, hi, 0.4)
        t.glow:SetShown(active)
        for _, e in ipairs(t.edges) do
            if active then e:SetColorTexture(hi[1], hi[2], hi[3], 0.95) else e:SetColorTexture(ln[1], ln[2], ln[3], math.min(1, ln[4] * 2)) end
        end
        t.active, t.off = active, item.off
        t:SetScript("OnClick", function() if not active then click(); tabs.onClick(n) end end)
        t:Show()
    end
    for n = #items + 1, #b.tabs do b.tabs[n]:Hide() end
    -- The tabs fit the window: roomy if there is space; else narrower margins, then a smaller font (many tabs, long
    -- names, the "new" mark behind them).
    local count = #items
    local avail = (b:GetWidth() or 0) - x - 12
    local function total(pad, least)
        local sum = 6 * math.max(0, count - 1)
        for n = 1, count do sum = sum + math.max(least, (b.tabs[n].label:GetStringWidth() or 60) + pad) end
        return sum
    end
    local pad, least = 36, 110
    if avail > 0 and total(pad, least) > avail then
        pad, least = 20, 0
        if total(pad, least) > avail then
            for n = 1, count do
                local t = b.tabs[n]
                t.label:SetFontObject(t.active and GameFontNormalSmall or (t.off and GameFontDisableSmall or GameFontHighlightSmall))
            end
            pad = 16
        end
    end
    for n = 1, count do
        local t = b.tabs[n]
        t:SetWidth(math.max(least, (t.label:GetStringWidth() or 60) + pad))
        t:ClearAllPoints()
        -- standing on the divider (at 96 from the top)
        t:SetPoint("BOTTOMLEFT", b, "TOPLEFT", x, -96)
        x = x + t:GetWidth() + 6
    end
    -- with tabs the title moves up a little to make room
    b.title:ClearAllPoints()
    b.title:SetPoint("TOPLEFT", 96, #items > 0 and -18 or -26)
end

-- Controls ---------------------------------------------------------------------------
-- Settings sit in cards (one per section, a dark rounded box), one row each: the name on the left, the control
-- right-aligned. Choices are dropdowns. Descriptions and "Requires: ..." go to the row's tooltip; a row that is not
-- available is greyed out. Sub-settings are indented in a smaller font.

local PAD, ROW_H, SUB_H, GAP = 16, 38, 32, 22

local function take(f, kind, make)
    local pool = f.pool[kind]
    if not pool then pool = { n = 0 }; f.pool[kind] = pool end
    pool.n = pool.n + 1
    local w = pool[pool.n]
    if not w then w = make(); pool[pool.n] = w end
    w:ClearAllPoints()
    w:Show()
    return w
end

local function textHeight(fs)
    local t = fs:GetText()
    if not t or t == "" then return 0 end
    return fs:GetStringHeight() or 12
end

-- tooltip of a row: name, description, what it needs
local function showTip(owner, row)
    local s = row.spec
    if not s or (not s.tip and not row.missing) then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(s.label, 1, 1, 1)
    if s.tip then GameTooltip:AddLine(s.tip, 1, 0.82, 0, true) end
    if s.reload then GameTooltip:AddLine(L.NEEDS_RELOAD, 0.82, 0.82, 0.82, true) end
    -- needs a game restart (not just a reload): its own line in orange
    if s.restart then GameTooltip:AddLine(L.NEEDS_RESTART, 1, 0.55, 0.2, true) end
    if row.missing then GameTooltip:AddLine(row.missing, 1, 0.54, 0.42, true) end
    GameTooltip:Show()
end

local function hookTip(region, row)
    if region.fqpTip then return end
    region.fqpTip = true
    region:HookScript("OnEnter", function(self) row.hover:Show(); showTip(self, row) end)
    region:HookScript("OnLeave", function() row.hover:Hide(); GameTooltip:Hide() end)
end

local function newCard(f)
    local ok, c = pcall(CreateFrame, "Frame", nil, f.content, "BackdropTemplate")
    if not ok or not c then c = CreateFrame("Frame", nil, f.content) end
    -- a card: a slightly lighter box with a hairline, in the theme's colours
    if c.SetBackdrop then
        c:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
        paint(c, function(x)
            local m, l = th("mfill"), th("line")
            x:SetBackdropColor(m[1] * 1.35, m[2] * 1.35, m[3] * 1.35, 0.8)
            x:SetBackdropBorderColor(l[1], l[2], l[3], math.min(1, l[4] * 1.6))
        end)
    end
    c:SetFrameLevel(f.content:GetFrameLevel() + 1)
    return c
end

local function newRow(f)
    local w = CreateFrame("Frame", nil, f.content)
    w:SetFrameLevel(f.content:GetFrameLevel() + 3)
    w.hover = w:CreateTexture(nil, "BACKGROUND")
    w.hover:SetPoint("TOPLEFT", -PAD + 4, 0)
    w.hover:SetPoint("BOTTOMRIGHT", PAD - 4, 0)
    w.hover:SetColorTexture(1, 1, 1, 0.04)
    w.hover:Hide()
    w.label = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    w.label:SetPoint("LEFT", 0, 0)
    w.label:SetJustifyH("LEFT")
    w.label:SetWordWrap(false)
    w:EnableMouse(true)
    hookTip(w, w)
    return w
end

local MAKE = {}

function MAKE.header(f)
    local w = CreateFrame("Frame", nil, f.content)
    w.label = w:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    w.label:SetPoint("BOTTOMLEFT", 4, 4)
    return w
end

function MAKE.text(f)
    local w = CreateFrame("Frame", nil, f.content)
    w.label = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    w.label:SetPoint("TOPLEFT", 4, 0)
    w.label:SetJustifyH("LEFT")
    w.label:SetSpacing(3)
    w.label:SetTextColor(0.78, 0.78, 0.78)
    return w
end

-- a paragraph of a page's text; a point of a list gets a small gold diamond before it
function MAKE.para(f)
    local w = CreateFrame("Frame", nil, f.content)
    w:SetFrameLevel(f.content:GetFrameLevel() + 3)
    w.label = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    w.label:SetPoint("TOPLEFT", 0, 0)
    w.label:SetJustifyH("LEFT")
    w.label:SetSpacing(3)
    w.dot = w:CreateTexture(nil, "OVERLAY")
    w.dot:SetSize(6, 6)
    w.dot:SetPoint("TOPLEFT", -14, -4)
    paint(w.dot, function(t) local a = th("accent"); t:SetColorTexture(a[1], a[2], a[3], 1) end)
    if w.dot.SetRotation then w.dot:SetRotation(math.pi / 4) end
    return w
end

-- the title line over a choice made by pictures
function MAKE.caption(f)
    local w = CreateFrame("Frame", nil, f.content)
    w:SetFrameLevel(f.content:GetFrameLevel() + 3)
    w.label = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    w.label:SetPoint("LEFT", 0, 0)
    w.label:SetJustifyH("LEFT")
    w:EnableMouse(true)
    w.hover = w:CreateTexture(nil, "BACKGROUND")
    w.hover:Hide()
    hookTip(w, w)
    return w
end

-- one choice shown as a picture (a screenshot of what it looks like): framed, its name below; the chosen one in gold
-- with a tick
function MAKE.picture(f)
    local ok, w = pcall(CreateFrame, "Button", nil, f.content, "BackdropTemplate")
    if not ok or not w then w = CreateFrame("Button", nil, f.content) end
    w:SetFrameLevel(f.content:GetFrameLevel() + 3)
    if w.SetBackdrop then
        w:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
        w:SetBackdropColor(0, 0, 0, 0.55)
    end
    w.img = w:CreateTexture(nil, "ARTWORK")
    w.lit = w:CreateTexture(nil, "BACKGROUND", nil, 1)
    w.lit:SetPoint("TOPLEFT", 4, -4)
    w.lit:SetPoint("BOTTOMRIGHT", -4, 4)
    paint(w.lit, function(t) local h = th("hi"); t:SetColorTexture(h[1], h[2], h[3], 0.12) end)
    w.hl = w:CreateTexture(nil, "HIGHLIGHT")
    w.hl:SetPoint("TOPLEFT", 4, -4)
    w.hl:SetPoint("BOTTOMRIGHT", -4, 4)
    w.hl:SetColorTexture(1, 1, 1, 0.06)
    w.name = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    w.name:SetPoint("BOTTOM", 0, 10)
    w.tick = w:CreateTexture(nil, "OVERLAY")
    w.tick:SetSize(18, 18)
    w.tick:SetPoint("RIGHT", w.name, "LEFT", -4, 0)
    w.tick:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
    return w
end

-- a screenshot that shows what a setting does: framed, a caption below (inside the section's card)
function MAKE.shot(f)
    local w = CreateFrame("Frame", nil, f.content)
    w:SetFrameLevel(f.content:GetFrameLevel() + 3)
    w.frame = box(w, 0.9)
    w.img = w.frame:CreateTexture(nil, "ARTWORK")
    w.caption = w:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    w.caption:SetJustifyH("CENTER")
    return w
end

function MAKE.note(f)
    local w = CreateFrame("Frame", nil, f.content)
    w.icon = w:CreateTexture(nil, "ARTWORK")
    w.icon:SetSize(14, 14)
    w.icon:SetPoint("TOPLEFT", 2, 0)
    w.icon:SetTexture("Interface\\FriendsFrame\\InformationIcon")
    w.label = w:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    w.label:SetPoint("TOPLEFT", 22, -1)
    w.label:SetJustifyH("LEFT")
    w.label:SetSpacing(2)
    w.label:SetTextColor(1, 0.82, 0.35)
    return w
end

-- a framed hint that must not be missed: an info mark (a warning sign when it warns), text, a coloured rim
function MAKE.callout(f)
    local ok, w = pcall(CreateFrame, "Frame", nil, f.content, "BackdropTemplate")
    if not ok or not w then w = CreateFrame("Frame", nil, f.content) end
    if w.SetBackdrop then
        w:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
    end
    w.icon = w:CreateTexture(nil, "ARTWORK")
    w.icon:SetSize(18, 18)
    w.icon:SetPoint("TOPLEFT", 10, -9)
    w.label = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    w.label:SetPoint("TOPLEFT", 36, -10)
    w.label:SetJustifyH("LEFT")
    w.label:SetSpacing(2)
    return w
end
function UI.PaintCallout(w, warn)
    if w.SetBackdrop then
        if warn then
            w:SetBackdropColor(0.35, 0.05, 0.03, 0.55); w:SetBackdropBorderColor(1, 0.3, 0.2, 0.95)
        else
            w:SetBackdropColor(0.3, 0.22, 0.02, 0.4); w:SetBackdropBorderColor(1, 0.78, 0.2, 0.9)
        end
    end
    w.icon:SetTexture(warn and "Interface\\DialogFrame\\UI-Dialog-Icon-AlertNew" or "Interface\\FriendsFrame\\InformationIcon")
    w.label:SetTextColor(warn and 1 or 1, warn and 0.75 or 0.92, warn and 0.7 or 0.7)
end

-- a tile (the "More addons" page), upright: the logo on top, name, a few lines about it, a status line at the bottom
local TILE_H, TILE_COLS = 236, 3
function MAKE.jump(f)
    local ok, w = pcall(CreateFrame, "Button", nil, f.content, "BackdropTemplate")
    if not ok or not w then w = CreateFrame("Button", nil, f.content) end
    if w.SetBackdrop then
        w:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
        paint(w, function(x)
            local m, l = th("mfill"), th("line")
            x:SetBackdropColor(m[1] * 1.35, m[2] * 1.35, m[3] * 1.35, 0.8)
            x:SetBackdropBorderColor(l[1], l[2], l[3], math.min(1, l[4] * 1.6))
        end)
    end
    w:SetFrameLevel(f.content:GetFrameLevel() + 1)
    listTextures(w)
    w.sel:Hide()
    w.icon = w:CreateTexture(nil, "ARTWORK")
    w.icon:SetSize(34, 34)
    w.icon:SetPoint("LEFT", 12, 0)
    w.ring = w:CreateTexture(nil, "OVERLAY")
    UI.StyleIcon(w, w.icon, w.ring, 34)
    w.title = w:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    w.title:SetPoint("TOPLEFT", w.icon, "TOPRIGHT", 12, -1)
    w.title:SetJustifyH("LEFT")
    w.title:SetWordWrap(false)
    w.sub = w:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    w.sub:SetPoint("TOPLEFT", w.title, "BOTTOMLEFT", 0, -4)
    w.sub:SetJustifyH("LEFT")
    w.sub:SetWordWrap(false)
    -- an arrow on the right: it leads somewhere
    w.arrow = w:CreateTexture(nil, "OVERLAY")
    w.arrow:SetSize(14, 14)
    w.arrow:SetPoint("RIGHT", -10, 0)
    w.arrow:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
    w.arrow:SetAlpha(0.7)
    return w
end

function MAKE.toggle(f)
    local w = MAKE.jump(f)
    w.arrow:SetSize(18, 18)
    w.arrow:SetAlpha(1)
    return w
end

function MAKE.tile(f)
    local w = newCard(f)
    w.glow = w:CreateTexture(nil, "BACKGROUND", nil, 2)
    w.glow:SetPoint("TOPLEFT", 4, -4)
    w.glow:SetPoint("TOPRIGHT", -4, -4)
    w.glow:SetHeight(110)
    w.glow:SetColorTexture(1, 1, 1, 1)
    if w.glow.SetGradient and CreateColor then
        paint(w.glow, function(t) local h = th("hi"); gradient(t, "VERTICAL", h, 0, h, 0.12) end)
    else
        w.glow:SetVertexColor(1, 0.82, 0.3, 0.05)
    end
    w.logo = w:CreateTexture(nil, "ARTWORK")
    w.logo:SetSize(88, 88)
    w.logo:SetPoint("TOP", 0, -18)
    w.name = w:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    w.name:SetPoint("TOP", w.logo, "BOTTOM", 0, -12)
    w.text = w:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    w.text:SetPoint("TOP", w.name, "BOTTOM", 0, -8)
    w.text:SetJustifyH("CENTER")
    w.text:SetJustifyV("TOP")
    w.text:SetSpacing(2)
    w.text:SetTextColor(0.82, 0.82, 0.82)
    w.status = w:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    w.status:SetPoint("BOTTOM", 0, 14)
    -- a button in place of the status line (e.g. the download link to copy)
    w.button = UI.Button(w, 160, 24)
    w.button:SetPoint("BOTTOM", 0, 12)
    w.button:Hide()
    return w
end

-- one proc as a tile: its picture, its name, on / off (a click on the tile) and where it shows (the button below,
-- a click moves on to the next place)
function MAKE.proctile(f)
    local ok, w = pcall(CreateFrame, "Button", nil, f.content, "BackdropTemplate")
    if not ok or not w then w = CreateFrame("Button", nil, f.content) end
    w:SetFrameLevel(f.content:GetFrameLevel() + 3)
    if w.SetBackdrop then
        w:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
    end
    w.art = w:CreateTexture(nil, "ARTWORK")
    w.art:SetBlendMode("ADD")
    w.name = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    w.name:SetPoint("BOTTOMLEFT", 10, 40)
    w.name:SetPoint("BOTTOMRIGHT", -34, 40)
    w.name:SetJustifyH("LEFT")
    w.name:SetWordWrap(false)
    w.tick = w:CreateTexture(nil, "OVERLAY")
    w.tick:SetSize(20, 20)
    w.tick:SetPoint("RIGHT", w, "BOTTOMRIGHT", -10, 47)
    w.hl = w:CreateTexture(nil, "HIGHLIGHT")
    w.hl:SetPoint("TOPLEFT", 1, -1)
    w.hl:SetPoint("BOTTOMRIGHT", -1, 1)
    w.hl:SetColorTexture(1, 1, 1, 0.05)
    w.place = UI.Button(w, 100, 22)
    w.place:SetPoint("BOTTOMLEFT", 8, 8)
    w.place:SetPoint("BOTTOMRIGHT", -8, 8)
    return w
end

-- Windows in the panel's look ---------------------------------------------------------------------------
-- Classic: the panel's bar border made into a frame: the corners are the quarters of the bar's rounded cap, the
-- sides a slice from the middle of the cap (where its arc runs straight down), top and bottom the bar's straight
-- edges; inside the panel's dark fill. Modern: the flat box with the rim colour, square or round corners. Both follow
-- the panel's rim (bronze / silver / dark) and border width.
-- the colours come from the theme (Theme.lua)
local SUFFIX = { "-thin", "", "-thick" }
local K = 1                                   -- the classic border as wide as the panel's bar border (its width setting picks the texture)
local CW, CH = 20 * K, 16 * K                 -- corner piece: 20 x 16 units of the cap's 33 x 32 canvas
local CAP_U = 20 / 33 * 66 / 128              -- its width in texture coordinates
local LINE = 6 * K                            -- where the line runs, from the outer edge
local QUARTERS = { { 0, 1, 0, 1 }, { 1, 0, 0, 1 }, { 0, 1, 1, 0 }, { 1, 0, 1, 0 } }   -- TL, TR, BL, BR

local function skinParts(f)
    if f.skin then return f.skin end
    local s = { c = {}, m = {} }
    local function tex(layer, sub) return f:CreateTexture(nil, layer, nil, sub or 0) end
    -- classic: fill (centre, top and bottom bands, round corners), border (corners, sides, top, bottom)
    s.c.fill = { tex("BACKGROUND"), tex("BACKGROUND"), tex("BACKGROUND") }
    s.c.fillCorner = { tex("BACKGROUND"), tex("BACKGROUND"), tex("BACKGROUND"), tex("BACKGROUND") }
    s.c.corner = { tex("BORDER", 2), tex("BORDER", 2), tex("BORDER", 2), tex("BORDER", 2) }
    s.c.left, s.c.right, s.c.top, s.c.bottom = tex("BORDER", 1), tex("BORDER", 1), tex("BORDER", 1), tex("BORDER", 1)
    -- modern: fill, four lines, corner arcs and corner fills
    s.m.fill = { tex("BACKGROUND"), tex("BACKGROUND"), tex("BACKGROUND") }
    s.m.fillCorner = { tex("BACKGROUND"), tex("BACKGROUND"), tex("BACKGROUND"), tex("BACKGROUND") }
    s.m.line = { tex("BORDER"), tex("BORDER"), tex("BORDER"), tex("BORDER") }
    s.m.ring = { tex("BORDER", 1), tex("BORDER", 1), tex("BORDER", 1), tex("BORDER", 1) }
    f.skin = s
    return s
end

local function put(t, f, x, y, w, h)
    t:ClearAllPoints()
    if w <= 0 or h <= 0 then t:Hide() return end
    t:SetPoint("TOPLEFT", f, "TOPLEFT", x, -y)
    t:SetSize(w, h)
    t:Show()
end

local function hideAll(list) for _, t in pairs(list) do if type(t) == "table" and t.Hide then t:Hide() elseif type(t) == "table" then hideAll(t) end end end

-- takes the panel's look off a frame again (a window that shows the game's look instead)
function UI.Unskin(f)
    f.themeOff = true
    if f.skin then hideAll(f.skin) end
end

-- lays the look out for the frame's current size; call again after resizing. skin: "classic" / "modern" in place of
-- the panel's own (the square minimap's border has its own choice)
function UI.Skin(f, skin)
    if f.SetBackdrop then f:SetBackdrop(nil) end
    local s = skinParts(f)
    local p = ns.db.panel
    local W, H = f:GetWidth() or 0, f:GetHeight() or 0
    -- remembered, so a new theme recolours it
    f.themeOff, f.themeSkin = nil, skin
    ns.Theme.Remember(f)
    local theme = ns.Theme.Get()
    local FILL_C, FILL_M = theme.fill, theme.mfill
    local rimSuffix, rimTint, rimLine = ns.Theme.Rim()
    if (skin or p.skin) == "modern" then
        hideAll(s.c)
        local th = p.border or 2
        local r = p.corners == "round" and 6 or 0
        local tint = rimLine
        for i = 1, 3 do s.m.fill[i]:SetColorTexture(unpack(FILL_M)) end
        put(s.m.fill[1], f, r, 0, W - 2 * r, r)
        put(s.m.fill[2], f, 0, r, W, H - 2 * r)
        put(s.m.fill[3], f, r, H - r, W - 2 * r, r)
        for i = 1, 4 do s.m.line[i]:SetColorTexture(unpack(tint)) end
        put(s.m.line[1], f, r, 0, W - 2 * r, th)
        put(s.m.line[2], f, r, H - th, W - 2 * r, th)
        put(s.m.line[3], f, 0, r, th, H - 2 * r)
        put(s.m.line[4], f, W - th, r, th, H - 2 * r)
        local pos = { { 0, 0 }, { W - r, 0 }, { 0, H - r }, { W - r, H - r } }
        for i = 1, 4 do
            local q = QUARTERS[i]
            if r > 0 then
                s.m.fillCorner[i]:SetTexture(ns.Tex("corner"))
                s.m.fillCorner[i]:SetVertexColor(unpack(FILL_M))
                s.m.fillCorner[i]:SetTexCoord(q[1], q[2], q[3], q[4])
                put(s.m.fillCorner[i], f, pos[i][1], pos[i][2], r, r)
                s.m.ring[i]:SetTexture(ns.Tex("corner-ring-6-" .. math.min(3, th)))
                s.m.ring[i]:SetVertexColor(unpack(tint))
                s.m.ring[i]:SetTexCoord(q[1], q[2], q[3], q[4])
                put(s.m.ring[i], f, pos[i][1], pos[i][2], r, r)
            else
                s.m.fillCorner[i]:Hide(); s.m.ring[i]:Hide()
            end
        end
        return
    end
    hideAll(s.m)
    local suffix = (SUFFIX[p.border or 2] or "") .. rimSuffix
    local tint = rimTint
    local cap = ns.Tex("cap-bar" .. suffix)
    -- fill inside the line, its corners round like the border's
    local rr = CW - LINE
    for i = 1, 3 do s.c.fill[i]:SetColorTexture(unpack(FILL_C)) end
    put(s.c.fill[1], f, CW, LINE, W - 2 * CW, rr)
    put(s.c.fill[2], f, LINE, LINE + rr, W - 2 * LINE, H - 2 * (LINE + rr))
    put(s.c.fill[3], f, CW, H - LINE - rr, W - 2 * CW, rr)
    local fpos = { { LINE, LINE }, { W - CW, LINE }, { LINE, H - CW }, { W - CW, H - CW } }
    for i = 1, 4 do
        local q, t = QUARTERS[i], s.c.fillCorner[i]
        t:SetTexture(ns.Tex("corner"))
        t:SetVertexColor(unpack(FILL_C))
        t:SetTexCoord(q[1], q[2], q[3], q[4])
        put(t, f, fpos[i][1], fpos[i][2], rr, rr)
    end
    -- corners: quarters of the cap (the right ones mirrored)
    local cpos = { { 0, 0, 0, CAP_U, 0, 0.5 }, { W - CW, 0, CAP_U, 0, 0, 0.5 }, { 0, H - CH, 0, CAP_U, 0.5, 1 },
        { W - CW, H - CH, CAP_U, 0, 0.5, 1 } }
    for i = 1, 4 do
        local c, t = cpos[i], s.c.corner[i]
        t:SetTexture(cap)
        t:SetVertexColor(unpack(tint))
        t:SetTexCoord(c[3], c[4], c[5], c[6])
        put(t, f, c[1], c[2], CW, CH)
    end
    -- sides: a thin slice from the middle of the cap, stretched
    for i, t in ipairs({ s.c.left, s.c.right }) do
        t:SetTexture(cap)
        t:SetVertexColor(unpack(tint))
        if i == 1 then t:SetTexCoord(0, CAP_U, 0.49, 0.51) else t:SetTexCoord(CAP_U, 0, 0.49, 0.51) end
        put(t, f, i == 1 and 0 or W - CW, CH, CW, H - 2 * CH)
    end
    -- top and bottom: the bar's straight edges (top line from the upper half, bottom line from the lower)
    local len = W - 2 * CW
    local u = len * 2 / (256 * K)
    s.c.top:SetTexture(ns.Tex("edge-bar-top" .. suffix), "REPEAT", "CLAMP")
    s.c.top:SetTexCoord(0, u, 0, 0.5)
    s.c.bottom:SetTexture(ns.Tex("edge-bar" .. suffix), "REPEAT", "CLAMP")
    s.c.bottom:SetTexCoord(0, u, 0.5, 1)
    for _, t in ipairs({ s.c.top, s.c.bottom }) do t:SetVertexColor(unpack(tint)) end
    put(s.c.top, f, CW, 0, len, CH)
    put(s.c.bottom, f, CW, H - CH, len, CH)
end

-- A small window with an empty text field; onAccept(text) when confirmed
function UI.AskText(title, onAccept)
    if not StaticPopupDialogs then return end
    StaticPopupDialogs.FQP_ASK_TEXT = {
        text = "%s", button1 = OKAY or "OK", button2 = CANCEL or "Cancel", hasEditBox = true, editBoxWidth = 360,
        timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
        OnShow = function(self)
            local box = (self.GetEditBox and self:GetEditBox()) or rawget(self, "editBox") or rawget(self, "EditBox")
            if box then box:SetText(""); box:SetFocus() end
        end,
        OnAccept = function(self)
            local box = (self.GetEditBox and self:GetEditBox()) or rawget(self, "editBox") or rawget(self, "EditBox")
            onAccept(box and box:GetText() or "")
        end,
        EditBoxOnEnterPressed = function(box)
            local parent = box:GetParent()
            onAccept(box:GetText() or "")
            parent:Hide()
        end,
        EditBoxOnEscapePressed = function(box) box:GetParent():Hide() end,
    }
    StaticPopup_Show("FQP_ASK_TEXT", title)
end

-- A small window with a link in a text field, selected, to copy with Ctrl+C (the game cannot open web pages).
function UI.CopyLink(title, url)
    if not StaticPopupDialogs then return end
    StaticPopupDialogs.FQP_COPY_LINK = StaticPopupDialogs.FQP_COPY_LINK or {
        text = "%s", button1 = CLOSE or OKAY, hasEditBox = true, editBoxWidth = 360, timeout = 0,
        whileDead = true, hideOnEscape = true, preferredIndex = 3,
        OnShow = function(self, data)
            local box = (self.GetEditBox and self:GetEditBox()) or rawget(self, "editBox") or rawget(self, "EditBox")
            if not box then return end
            box:SetText(data or "")
            box:HighlightText()
            box:SetFocus()
            -- the text stays the link, whatever is typed
            box:SetScript("OnTextChanged", function(b) if b:GetText() ~= data then b:SetText(data or ""); b:HighlightText() end end)
        end,
        OnHide = function(self)
            local box = (self.GetEditBox and self:GetEditBox()) or rawget(self, "editBox") or rawget(self, "EditBox")
            if box then box:SetScript("OnTextChanged", nil) end
        end,
        EditBoxOnEscapePressed = function(box) box:GetParent():Hide() end,
        EditBoxOnEnterPressed = function(box) box:GetParent():Hide() end,
    }
    StaticPopup_Show("FQP_COPY_LINK", title, nil, url)
end

function MAKE.check(f)
    local w = newRow(f)
    w.box = CreateFrame("CheckButton", nil, w, "UICheckButtonTemplate")
    w.box:SetSize(30, 30)
    w.box:SetPoint("RIGHT", 4, 0)
    local own = rawget(w.box, "Text") or rawget(w.box, "text")
    if own then own:SetText("") end
    hookTip(w.box, w)
    return w
end

function MAKE.choice(f)
    local w = newRow(f)
    local ok, d = pcall(CreateFrame, "DropdownButton", nil, w, "WowStyle1DropdownTemplate")
    if ok and d and d.SetupMenu then
        w.dropdown = d
        d:SetPoint("RIGHT", 0, 0)
        hookTip(d, w)
    else
        -- no dropdown template: a button that steps through the values
        w.stepper = CreateFrame("Button", nil, w, "UIPanelButtonTemplate")
        w.stepper:SetSize(200, 24)
        w.stepper:SetPoint("RIGHT", 0, 0)
        hookTip(w.stepper, w)
    end
    return w
end

function MAKE.slider(f)
    local w = newRow(f)
    local ok, s = pcall(CreateFrame, "Frame", nil, w, "MinimalSliderWithSteppersTemplate")
    if ok and s then
        w.slider = s
        s:SetSize(200, 20)
        s:SetPoint("RIGHT", -52, 0)
        hookTip(s, w)
        if s.RegisterCallback and MinimalSliderWithSteppersMixin and MinimalSliderWithSteppersMixin.Event then
            s:RegisterCallback(MinimalSliderWithSteppersMixin.Event.OnValueChanged, function(_, value)
                if w.busy or not w.spec then return end
                local st = w.spec.step or 1
                value = math.floor(value / st + 0.5) * st
                if value ~= w.spec.get() then w.spec.set(value); ns.Refresh() end
            end, w)
        end
    end
    return w
end

-- a preview of action buttons (the Action buttons page): example buttons drawn with the current settings
local PREVIEW = { { state = "normal", label = "BTN_PREV_NORMAL" }, { state = "range", label = "BTN_COL_RANGE" },
    { state = "mana", label = "BTN_PREV_MANA" }, { state = "unusable", label = "BTN_COL_UNUSABLE" },
    { cd = 95, label = "BTN_PREV_LONG" }, { cd = 14, label = "BTN_PREV_MID" }, { cd = 3.4, label = "BTN_PREV_SHORT" } }
UI.PREVIEW = PREVIEW
function MAKE.buttonpreview(f)
    local w = newCard(f)
    w.slots = {}
    for i, def in ipairs(PREVIEW) do
        local b = CreateFrame("Frame", nil, w)
        b:SetSize(40, 40)
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetAllPoints()
        b.icon:SetTexture("Interface\\Icons\\Spell_Nature_Lightning")
        b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        b.border = b:CreateTexture(nil, "OVERLAY")
        b.border:SetTexture("Interface\\Buttons\\UI-Quickslot2")
        b.border:SetPoint("CENTER")
        b.border:SetSize(66, 66)
        b.shade = b:CreateTexture(nil, "ARTWORK", nil, 2)
        b.shade:SetAllPoints()
        b.shade:SetColorTexture(0, 0, 0, 0.6)
        -- a font from the start: the slots without a cooldown only ever clear this text
        b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        b.text:SetPoint("CENTER")
        b.label = b:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        b.label:SetPoint("TOP", b, "BOTTOM", 0, -6)
        b.label:SetWidth(90)
        b.def = def
        w.slots[i] = b
    end
    return w
end

-- a preview of the nameplate extras (the Nameplates page): a sample enemy plate with the quest mark and the combo
-- points, drawn with the current settings
function MAKE.nppreview(f)
    -- a mock of Forever's own enemy plate, from the art the game draws it with: the health bar is the Cooldown
    -- Manager's bar (tinted red) in its frame, the level sits in the nameplate level box beside it. Name and
    -- percent inside the bar, as Forever shows them. The addon itself never changes the plates.
    local w = newCard(f)
    w.plate = CreateFrame("Frame", nil, w)
    w.plate:SetSize(190, 20)
    w.plate:SetFrameLevel(w:GetFrameLevel() + 1)
    w.bar = CreateFrame("Frame", nil, w.plate)
    w.bar:SetAllPoints()
    w.frameArt = w.bar:CreateTexture(nil, "BACKGROUND")
    if not ns.SetAtlas(w.frameArt, "npPreviewFrame", { "UI-HUD-CoolDownManager-Bar-BG" }) then
        w.frameArt:SetColorTexture(0, 0, 0, 0.9)
    end
    w.fill = w.bar:CreateTexture(nil, "ARTWORK")
    w.fill:SetAllPoints()
    if not ns.SetAtlas(w.fill, "npPreviewFill", { "UI-HUD-CoolDownManager-Bar" }) then
        w.fill:SetColorTexture(1, 1, 1, 1)
    end
    w.fill:SetVertexColor(1, 0, 0)
    local function font(fs, obj, size)
        if not (obj and rawget(_G, obj) and pcall(fs.SetFontObject, fs, obj)) then fs:SetFont(STANDARD_TEXT_FONT, size, "OUTLINE") end
    end
    w.name = w.bar:CreateFontString(nil, "OVERLAY")
    font(w.name, "SystemFont_NamePlate", 12)
    w.name:SetPoint("LEFT", w.bar, "LEFT", 6, 0)
    w.name:SetTextColor(1, 1, 1)
    w.pct = w.bar:CreateFontString(nil, "OVERLAY")
    font(w.pct, "SystemFont_NamePlate", 12)
    w.pct:SetPoint("RIGHT", w.bar, "RIGHT", -6, 0)
    w.pct:SetTextColor(1, 1, 1)
    w.pct:SetText("100%")
    -- the level box
    w.level = CreateFrame("Frame", nil, w.plate)
    w.level:SetSize(28, 25)
    w.level:SetPoint("LEFT", w.bar, "RIGHT", 6, 0)
    w.level.tex = w.level:CreateTexture(nil, "BACKGROUND")
    w.level.tex:SetAllPoints()
    if not ns.SetAtlas(w.level.tex, "npPreviewLevel", { "ui-hud-nameplates-levelindicator" }) then
        w.level.tex:SetColorTexture(0.05, 0.05, 0.05, 0.9)
    end
    w.level.text = w.level:CreateFontString(nil, "OVERLAY")
    font(w.level.text, "SystemFont_NamePlateLevel", 10)
    w.level.text:SetPoint("CENTER", 0, 0)
    w.level.text:SetTextColor(0.6, 0.6, 0.6)
    w.level.text:SetText("18")
    w.label = w:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    w.label:SetPoint("BOTTOMLEFT", 8, 6)
    return w
end

-- a preview of the druid mana bar (its page): the player frame's art with the third slot and a sample bar below
-- the shift cost
function MAKE.manapreview(f)
    local w = newCard(f)
    w.art = w:CreateTexture(nil, "ARTWORK")
    w.art:SetSize(198, 74)
    if not pcall(w.art.SetAtlas, w.art, "ui-hud-unitframe-player-portraiton-classresource", false) then w.art:Hide() end
    -- your portrait in the ring
    w.portrait = w:CreateTexture(nil, "BACKGROUND")
    w.portrait:SetSize(56, 56)
    w.portrait:SetPoint("TOPLEFT", w.art, "TOPLEFT", 9, -6)
    if SetPortraitTexture then pcall(SetPortraitTexture, w.portrait, "player") end
    if w.CreateMaskTexture then
        local m = w:CreateMaskTexture()
        m:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        m:SetAllPoints(w.portrait)
        w.portrait:AddMaskTexture(m)
    end
    w.bars = {}
    local fills = { { "UI-HUD-UnitFrame-Player-PortraitOn-Bar-Health", 124, 20, -26 },
        { "UI-HUD-UnitFrame-Player-PortraitOn-Bar-Energy", 124, 10, -47 } }
    for i, def in ipairs(fills) do
        local b = CreateFrame("StatusBar", nil, w)
        b:SetSize(def[2], def[3])
        b:SetPoint("TOPLEFT", w.art, "TOPLEFT", 69, def[4])
        if not pcall(b.SetStatusBarTexture, b, def[1]) then b:SetStatusBarTexture("Interface\\Buttons\\WHITE8x8") end
        b:SetMinMaxValues(0, 1)
        b:SetValue(i == 1 and 0.85 or 0.6)
        w.bars[i] = b
    end
    w.mana = ns.DruidMana.MakeBar(w)
    w.mana:SetPoint("TOPLEFT", w.art, "TOPLEFT", 69, -58)
    ns.DruidMana.Layout(w.mana, 124, 10)
    w.label = w:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    w.label:SetPoint("LEFT", w.art, "RIGHT", 18, 0)
    w.label:SetJustifyH("LEFT")
    return w
end

-- a colour: a swatch on the right, a click opens the game's colour picker
function MAKE.color(f)
    local w = newRow(f)
    w.swatch = CreateFrame("Button", nil, w, "BackdropTemplate")
    w.swatch:SetSize(34, 20)
    w.swatch:SetPoint("RIGHT", -6, 0)
    if w.swatch.SetBackdrop then
        w.swatch:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
        w.swatch:SetBackdropBorderColor(0.7, 0.6, 0.4, 1)
    end
    w.swatch.fill = w.swatch:CreateTexture(nil, "ARTWORK")
    w.swatch.fill:SetPoint("TOPLEFT", 2, -2)
    w.swatch.fill:SetPoint("BOTTOMRIGHT", -2, 2)
    hookTip(w.swatch, w)
    return w
end

-- the game's colour picker for a colour { r, g, b }; onChange(r, g, b) while picking and on cancel
function UI.PickColor(c, onChange)
    local CPF = ColorPickerFrame
    if not CPF then return end
    local r, g, b = c[1], c[2], c[3]
    if CPF.SetupColorPickerAndShow then
        CPF:SetupColorPickerAndShow({ r = r, g = g, b = b, hasOpacity = false,
            swatchFunc = function() onChange(CPF:GetColorRGB()) end,
            cancelFunc = function() onChange(r, g, b) end })
    else
        CPF.hasOpacity = false
        CPF.func = function() onChange(CPF:GetColorRGB()) end
        CPF.cancelFunc = function() onChange(r, g, b) end
        CPF:SetColorRGB(r, g, b)
        CPF.previousValues = { r, g, b }
        if ShowUIPanel then ShowUIPanel(CPF) else CPF:Show() end
    end
end

function MAKE.button(f)
    local w = newRow(f)
    w.buttons = {}
    return w
end

-- a text field with a button: s.submit(text) when Enter or the button is pressed (the field is emptied after)
function MAKE.input(f)
    local w = newRow(f)
    local ok, box = pcall(CreateFrame, "EditBox", nil, w, "InputBoxTemplate")
    if not ok or not box then box = CreateFrame("EditBox", nil, w) end
    box:SetSize(220, 22)
    box:SetAutoFocus(false)
    if box.SetFontObject then box:SetFontObject(ChatFontNormal) end
    box.hint = box:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    box.hint:SetPoint("LEFT", 6, 0)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    box:SetScript("OnTextChanged", function(self) self.hint:SetShown((self:GetText() or "") == "") end)
    w.box = box
    w.go = UI.Button(w, 110, 24)
    hookTip(w.go, w)
    return w
end

local function rowButton(w, j)
    local b = w.buttons[j]
    if b then return b end
    b = UI.Button(w, 120, 24)
    hookTip(b, w)
    w.buttons[j] = b
    return b
end

local function valueLabel(s)
    for _, v in ipairs(s.values) do if s.get() == v[1] then return v[2] end end
    return s.values[1] and s.values[1][2] or ""
end

-- The previews (nameplates, druid mana, action buttons, the emote wheel): made once, filled for a width. Shown in
-- the preview window beside the options (see UI.PreviewPanel), in a page only where there is none.
UI.PREVIEW_H = { nppreview = 160, manapreview = 96, buttonpreview = 96, emotepreview = 330, warnpreview = 130,
    shotpreview = 0, errorcode = 440, procpreview = 230, lootpreview = 130,
    radarpreview = 300, togpreview = 300, rollpreview = 230 }
-- a window wider than the previews' (the error text) and its own title
UI.PREVIEW_W = { errorcode = 560, rollpreview = function() return ns.RollFrames.PreviewWidth() + 28 end }
UI.PREVIEW_TITLE = { errorcode = "ERR_CODE_TITLE" }   -- a screenshot: as high as it comes out
local FILL = {}
function FILL.nppreview(w, width)
    -- the plate at the size the game draws it now (as last seen, else its layout numbers)
    local pw, ph, lw, lh, k = ns.Nameplates.PreviewSize(w:GetEffectiveScale())
    -- room above for the quest mark, below for the enemy's cast bar and the combo points
    local above, below = 34, ns.Nameplates.CastInfo().depth + 6 + (ns.db.nameplates.comboSize or 20)
    -- the whole sample plate at the real plates' scale, so its extras keep their real proportions
    k = math.max(0.5, math.min(k, (width - 140) / (pw + lw + 40), 140 / (above + ph + below)))
    w.plate:SetScale(k)
    w.plate:SetSize(pw, ph)
    w.level:SetSize(lw, lh)
    local fh = math.max(6, ph * 0.7)
    for _, fs in ipairs({ w.name, w.pct }) do if fs.SetTextHeight then fs:SetTextHeight(fh) end end
    if w.level.text.SetTextHeight then w.level.text:SetTextHeight(math.max(6, lh * 0.45)) end
    w.frameArt:ClearAllPoints()
    -- the game's frame art around its bar: 8 wider, 9 taller (166x20 in a 174x29 frame)
    w.frameArt:SetPoint("TOPLEFT", w.bar, "TOPLEFT", -2, 3)
    w.frameArt:SetPoint("BOTTOMRIGHT", w.bar, "BOTTOMRIGHT", 6, -6)
    w.plate:ClearAllPoints()
    w.plate:SetPoint("CENTER", w, "CENTER", -(lw + 6) / 2, (below - above) / 2 + 4 / k)
    w.name:SetText(L.NP_PREVIEW_NAME)
    w.label:SetText(L.NP_PREVIEW)
    local NP, CP = ns.Nameplates, ns.ComboPlates
    -- the enemy's cast bar, as set in the game's options
    w.cast = w.cast or NP.MakeCast(w.plate)
    NP.PlaceCast(w.cast, w.bar)
    w.mark = w.mark or NP.MakeMark(w.plate)
    NP.PlaceOn(w.mark, w.bar, w.level)
    NP.SetIcon(w.mark, "kill")
    w.mark.text:SetText(ns.db.nameplates.progress and "3/8" or "")
    w.mark:SetShown(ns.db.nameplates.enabled and true or false)
    w.combo = w.combo or CP.MakeRow(w.plate)
    CP.Preview(w.combo, w.bar)
    w.threat = w.threat or ns.ThreatPlates.MakeBox(w.plate)
    local tint = ns.ThreatPlates.Preview(w.threat, w.bar, w.level)
    if tint then w.fill:SetVertexColor(tint[1], tint[2], tint[3]) else w.fill:SetVertexColor(1, 0, 0) end
end
function FILL.manapreview(w, width)
    w.art:ClearAllPoints()
    w.art:SetPoint("LEFT", w, "LEFT", 24, 0)
    -- a sample: 900 of 3000 mana, a shift costs 1000
    ns.DruidMana.Fill(w.mana, 900, 3000, 1000)
    w.label:SetText(L.DM_PREVIEW)
end
function FILL.buttonpreview(w, width)
    local stepX = width / #w.slots
    for i, b in ipairs(w.slots) do
        b:ClearAllPoints()
        b:SetPoint("TOP", w, "TOPLEFT", stepX * (i - 0.5), -14)
    end
    if ns.ButtonState then ns.ButtonState:Preview(w) end
end
function MAKE.emotepreview(f) return ns.EmoteWheel.MakePreview(f.content) end
function MAKE.radarpreview(f) return ns.Radar.MakePreview(f.content) end
function FILL.radarpreview(w, width) ns.Radar.FillPreview(w, width) end
function MAKE.rollpreview(f) return ns.RollFrames.MakePreview(f.content) end
function FILL.rollpreview(w, width) return ns.RollFrames.FillPreview(w, width) end
function MAKE.togpreview(f) return ns.Together.MakePreview(f.content) end
function FILL.togpreview(w, width, s)
    return ns.Together.FillPreview(w, width, s)
end
function MAKE.procpreview(f) return ns.Procs.MakePreview(f.content) end
function FILL.procpreview(w, width) ns.Procs.FillPreview(w, width) end
function MAKE.lootpreview(f) return ns.Gameplay.MakePreview(f.content) end
function FILL.lootpreview(w, width) ns.Gameplay.FillPreview(w, width) end
function MAKE.errorcode(f) return ns.Errors.MakeCode(f.content) end
function FILL.errorcode(w, width) ns.Errors.FillCode(w, width) end
function MAKE.warnpreview(f) return ns.Warnings.MakePreview(f.content) end
function FILL.warnpreview(w, width) ns.Warnings.FillPreview(w, width) end
-- a screenshot of a window that only shows with a group (questing together, the radar): the picture as wide as the
-- preview window, its caption below; returns the height it took
function MAKE.shotpreview(f) return MAKE.shot(f) end
function FILL.shotpreview(w, width, s)
    local d = ns.SHOTS and ns.SHOTS[s.name]
    if not d then return 0 end
    local iw = width - 8
    local ih = math.floor(iw / d.aspect)
    local maxH = 300
    if ih > maxH then ih = maxH; iw = math.floor(ih * d.aspect) end
    w.img:SetTexture(ns.MEDIA .. "shots\\" .. s.name)
    w.img:SetTexCoord(0, d.u, 0, d.v)
    w.img:ClearAllPoints()
    w.img:SetPoint("TOP", w, "TOP", 0, -4)
    w.img:SetSize(iw, ih)
    w.frame:ClearAllPoints()
    w.frame:SetPoint("TOPLEFT", w.img, "TOPLEFT", -4, 4)
    w.frame:SetPoint("BOTTOMRIGHT", w.img, "BOTTOMRIGHT", 4, -4)
    w.caption:SetWidth(width - 8)
    w.caption:SetText(s.label or "")
    w.caption:ClearAllPoints()
    w.caption:SetPoint("TOP", w.img, "BOTTOM", 0, -6)
    local ch = (s.label and s.label ~= "") and ((w.caption:GetStringHeight() or 12) + 8) or 0
    return ih + 8 + ch
end
function FILL.emotepreview(w, width) ns.EmoteWheel.FillPreview(w, width, UI.PREVIEW_H.emotepreview) end
-- a setting changed: the shown previews are drawn anew in it (size, look, ...)
function UI.RefreshPreviews()
    for _, owner in ipairs(UI.previewOwners or {}) do
        local p = owner.previewPanel
        if p and p:IsShown() and p.specs then UI.ShowPreviews(p.owner, p.specs) end
    end
end
function UI.IsPreview(s) return type(s) == "table" and UI.PREVIEW_H[s.type] ~= nil end
function UI.FillPreview(w, kind, width) FILL[kind](w, width) end

-- The preview window: beside the options (right of them, left where the screen ends), as long as the page has a
-- preview. Its own frame in the panel's look, so the settings stay a plain list and the preview stays in sight
-- while scrolling; every change re-renders the page and with it the preview.
local PREVIEW_W = 420
function UI.PreviewPanel(owner)
    if owner.previewPanel then return owner.previewPanel end
    local p = CreateFrame("Frame", nil, owner)
    p:SetSize(PREVIEW_W, 200)
    p:EnableMouse(true)
    p.title = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    p.title:SetPoint("TOPLEFT", 16, -14)
    p.content = CreateFrame("Frame", nil, p)
    p.content:SetPoint("TOPLEFT", 14, -36)
    p.content:SetSize(PREVIEW_W - 28, 10)
    p.pool = {}
    p:SetScript("OnSizeChanged", function(s) UI.Skin(s) end)
    p:Hide()
    owner.previewPanel = p
    UI.previewOwners = UI.previewOwners or {}
    table.insert(UI.previewOwners, owner)
    return p
end

function UI.ShowPreviews(owner, specs)
    local p = UI.PreviewPanel(owner)
    p.owner, p.specs = owner, specs
    for _, pool in pairs(p.pool) do
        for i = 1, #pool do pool[i]:Hide() end
        pool.n = 0
    end
    if not specs or #specs == 0 then p:Hide() return end
    local pw, title = PREVIEW_W, "NP_PREVIEW"
    for _, s in ipairs(specs) do
        local want = UI.PREVIEW_W[s.type]
        if type(want) == "function" then want = want() end   -- as wide as its content (the roll window and its list)
        pw = math.max(pw, want or 0)
        title = UI.PREVIEW_TITLE[s.type] or title
    end
    p.title:SetText(L[title])
    p:SetWidth(pw)
    p.content:SetWidth(pw - 28)
    local width, y = pw - 28, 0
    for _, s in ipairs(specs) do
        local h = UI.PREVIEW_H[s.type]
        local w = take(p, s.type, function() return MAKE[s.type](p) end)
        w:SetSize(width, h)
        w:SetPoint("TOPLEFT", p.content, "TOPLEFT", 0, -y)
        local took = FILL[s.type](w, width, s)
        if type(took) == "number" then h = took; w:SetHeight(h) end
        y = y + h + 12
    end
    p.content:SetHeight(math.max(10, y))
    p:SetHeight(36 + y + 4)
    -- right of the options, else left of them
    p:ClearAllPoints()
    local sc, us = owner:GetEffectiveScale() or 1, UIParent:GetEffectiveScale() or 1
    local right, screen = (owner:GetRight() or 0) * sc, (UIParent:GetRight() or 0) * us
    if right + (pw + 8) * sc <= screen or screen == 0 then
        p:SetPoint("TOPLEFT", owner, "TOPRIGHT", 8, 0)
    else
        p:SetPoint("TOPRIGHT", owner, "TOPLEFT", -8, 0)
    end
    p:Show()
    UI.Skin(p)
end

-- lays out the specs in the content frame; onChange() runs after a value changed (re-render the page there)
function Window:Render(specs, onChange)
    local f, width = self, self.contentWidth
    for _, pool in pairs(f.pool) do
        for i = 1, #pool do pool[i]:Hide() end
        pool.n = 0
    end
    local function changed() ns.Refresh(); if onChange then onChange() end end
    local y = 2
    local cardTop      -- y where the open card started
    local function closeCard()
        if not cardTop then return end
        local c = take(f, "card", function() return newCard(f) end)
        c:SetPoint("TOPLEFT", 0, -cardTop)
        c:SetSize(width, y - cardTop + 6)
        y = y + 6 + GAP
        cardTop = nil
    end
    for idx, s in ipairs(specs) do
        if s.type == "header" then
            closeCard()
            local w = take(f, "header", function() return MAKE.header(f) end)
            w.label:SetText(s.label)
            w:SetSize(width, 26)
            w:SetPoint("TOPLEFT", 0, -y)
            y = y + 30
        elseif s.type == "tiles" then
            -- upright tiles, three per row
            closeCard()
            local n = #s.tiles
            local cols = TILE_COLS
            local tw = math.floor((width - 12 * (cols - 1)) / cols)
            for i, t in ipairs(s.tiles) do
                local w = take(f, "tile", function() return MAKE.tile(f) end)
                local col, row = (i - 1) % cols, math.floor((i - 1) / cols)
                w:SetSize(tw, TILE_H)
                w:SetPoint("TOPLEFT", col * (tw + 12), -(y + row * (TILE_H + 12)))
                w.logo:SetTexture(t.logo)
                w.name:SetText(t.name)
                w.text:SetWidth(tw - 28)
                w.text:SetText(t.text)
                w.status:SetWidth(tw - 28)
                w.status:SetText(t.button and "" or (t.status or ""))
                w.button:SetShown(t.button ~= nil)
                if t.button then
                    w.button:SetText(t.button[1])
                    w.button:SetWidth(math.min(tw - 28, (w.button:GetFontString() and w.button:GetFontString():GetStringWidth() or 120) + 32))
                    w.button:SetScript("OnClick", function() click(); t.button[2]() end)
                end
            end
            y = y + math.ceil(n / cols) * (TILE_H + 12) + 4
        elseif s.type == "proctiles" then
            -- procs as tiles, three per row: picture, name, on / off, where
            closeCard()
            local cols, gap, th_ = 3, 10, 150
            local tw = math.floor((width - gap * (cols - 1)) / cols)
            local missing = UI.Missing(s.needs)
            for i, t in ipairs(s.procs) do
                local w = take(f, "proctile", function() return MAKE.proctile(f) end)
                local col, row = (i - 1) % cols, math.floor((i - 1) / cols)
                w:SetSize(tw, th_)
                w:SetPoint("TOPLEFT", col * (tw + gap), -(y + row * (th_ + gap)))
                local on = t.get() and true or false
                local m, l, h = th("mfill"), th("line"), th("hi")
                if w.SetBackdropColor then
                    w:SetBackdropColor(m[1] * 1.35, m[2] * 1.35, m[3] * 1.35, 0.85)
                    if on and not missing then w:SetBackdropBorderColor(h[1], h[2], h[3], 0.9)
                    else w:SetBackdropBorderColor(l[1], l[2], l[3], math.min(1, l[4] * 1.6)) end
                end
                -- the picture: as large as fits above the name, its proportions kept
                local ah, aw = 82, 82 * (t.aspect or 0.5)
                if aw > tw - 20 then aw = tw - 20; ah = aw / (t.aspect or 0.5) end
                w.art:ClearAllPoints()
                w.art:SetPoint("TOP", 0, -8)
                w.art:SetSize(aw, ah)
                w.art:SetTexture(t.art)
                w.art:SetDesaturated(not on or missing and true or false)
                w.art:SetAlpha((on and not missing) and 1 or 0.35)
                w.name:SetText(t.name)
                w.name:SetTextColor((on and not missing) and 1 or 0.55, (on and not missing) and 0.82 or 0.55, (on and not missing) and 0 or 0.55)
                w.tick:SetTexture(on and "Interface\\RaidFrame\\ReadyCheck-Ready" or "Interface\\RaidFrame\\ReadyCheck-NotReady")
                w.tick:SetAlpha(missing and 0.4 or 1)
                w:SetEnabled(not missing)
                w:SetScript("OnClick", function() click(); t.set(not t.get()); if s.onChange then s.onChange() end; changed() end)
                w:SetScript("OnEnter", function(self)
                    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                    GameTooltip:SetText(t.name, 1, 0.82, 0)
                    if t.tip then GameTooltip:AddLine(t.tip, 1, 1, 1, true) end
                    if s.hint then GameTooltip:AddLine(s.hint, 0.6, 0.6, 0.6, true) end
                    GameTooltip:Show()
                end)
                w:SetScript("OnLeave", function() GameTooltip:Hide() end)
                -- where: the button names the place, a click takes the next one
                local pl = t.place
                w.place:SetShown(pl ~= nil)
                if pl then
                    local cur, idx = pl.get(), 1
                    for k, v in ipairs(pl.values) do if v[1] == cur then idx = k end end
                    w.place:SetText((s.placeLabel or "") .. pl.values[idx][2])
                    w.place:SetEnabled(on and not missing)
                    w.place:SetScript("OnClick", function()
                        click()
                        local nxt = pl.values[idx % #pl.values + 1]
                        pl.set(nxt[1])
                        if s.onChange then s.onChange() end
                        changed()
                    end)
                end
            end
            y = y + math.ceil(#s.procs / cols) * (th_ + gap) + 4
        elseif UI.IsPreview(s) then
            closeCard()
            local h = UI.PREVIEW_H[s.type]
            local w = take(f, s.type, function() return MAKE[s.type](f) end)
            w:SetSize(width, h)
            w:SetPoint("TOPLEFT", 0, -y)
            FILL[s.type](w, width, s)
            y = y + h + GAP
        elseif s.type == "note" then
            -- a visible hint inside the card, under the setting it belongs to: an info mark and grey text
            if not cardTop then cardTop = y; y = y + 6 end
            local x = PAD + (s.indent and 18 or 0)
            local w = take(f, "note", function() return MAKE.note(f) end)
            w.label:SetWidth(width - x - PAD - 22)
            w.label:SetText(s.label)
            local h = textHeight(w.label) + 8
            w:SetSize(width - x - PAD, h)
            w:SetPoint("TOPLEFT", x, -y)
            y = y + h
        elseif s.type == "prose" then
            -- a page's text in its own card: paragraphs, and list points with a diamond before them
            closeCard()
            cardTop = y
            y = y + 14
            for i, para in ipairs(s.paras) do
                local x = PAD + (para.bullet and 20 or 0)
                local w = take(f, "para", function() return MAKE.para(f) end)
                w.label:SetWidth(width - x - PAD)
                w.label:SetText(para.text)
                -- the opening words a little brighter than the points
                local c = para.bullet and 0.82 or 0.95
                w.label:SetTextColor(c, c, c)
                w.dot:SetShown(para.bullet and true or false)
                local h = textHeight(w.label)
                w:SetSize(width - x - PAD, h)
                w:SetPoint("TOPLEFT", x, -y)
                local nextBullet = s.paras[i + 1] and s.paras[i + 1].bullet
                y = y + h + ((para.bullet and nextBullet) and 7 or 12)
            end
            y = y + 2
            closeCard()
        elseif s.type == "pictures" then
            -- a choice made by pictures, inside the card: its name, then one framed picture per value
            if not cardTop then cardTop = y; y = y + 6 end
            local missing = UI.Missing(s.needs)
            local cap = take(f, "caption", function() return MAKE.caption(f) end)
            cap.spec, cap.missing = s, missing
            cap.label:SetText(s.label .. (s.isNew and ("  " .. UI.NewMark(15)) or ""))
            local tone = missing and 0.45 or 1
            cap.label:SetTextColor(tone, tone, tone)
            cap:SetSize(width - 2 * PAD, ROW_H - 8)
            cap:SetPoint("TOPLEFT", PAD, -y)
            y = y + ROW_H - 8
            local n, gap = #s.values, 16
            local cw = math.floor((width - 2 * PAD - gap * (n - 1)) / n)
            local imgH = s.height or 250
            for i, v in ipairs(s.values) do
                local w = take(f, "picture", function() return MAKE.picture(f) end)
                local chosen = s.get() == v[1]
                w:SetSize(cw, imgH + 50)
                w:SetPoint("TOPLEFT", PAD + (i - 1) * (cw + gap), -y)
                -- the picture fills the height, its own proportions kept (a texture's used part: v.u x v.v)
                local ih = imgH
                local iw = math.min(cw - 20, math.floor(ih * (v.aspect or 1)))
                if iw < ih * (v.aspect or 1) then ih = math.floor(iw / (v.aspect or 1)) end
                w.img:ClearAllPoints()
                w.img:SetPoint("TOP", 0, -10)
                w.img:SetSize(iw, ih)
                w.img:SetTexture(v.tex)
                w.img:SetTexCoord(0, v.u or 1, 0, v.v or 1)
                w.img:SetDesaturated(missing and true or false)
                w.img:SetAlpha(missing and 0.5 or (chosen and 1 or 0.8))
                -- a live picture over it (v.live(parent) makes a frame, v.liveKey names it; v.play(frame, on) runs it)
                w.lives = w.lives or {}
                for k, lf in pairs(w.lives) do if k ~= v.liveKey then lf:Hide(); if lf.stop then lf.stop() end end end
                if v.live then
                    local lf = w.lives[v.liveKey]
                    if not lf then lf = v.live(w); w.lives[v.liveKey] = lf end
                    lf:ClearAllPoints()
                    lf:SetPoint("CENTER", w.img, "CENTER", 0, 0)
                    lf:SetFrameLevel(w:GetFrameLevel() + 2)
                    lf:Show()
                    if v.play then v.play(lf, not missing) end
                end
                w.name:SetText(v[2])
                if chosen then w.name:SetTextColor(1, 0.82, 0) else w.name:SetTextColor(0.85, 0.85, 0.85) end
                w.tick:SetShown(chosen)
                w.lit:SetShown(chosen)
                if w.SetBackdropBorderColor then
                    if chosen then w:SetBackdropBorderColor(1, 0.82, 0, 1) else w:SetBackdropBorderColor(0.45, 0.45, 0.48, 0.9) end
                end
                w:SetEnabled(not missing)
                w:SetScript("OnClick", function()
                    if s.get() == v[1] then return end
                    click()
                    s.set(v[1])
                    changed()
                end)
            end
            y = y + imgH + 50 + 12
        elseif s.type == "shot" then
            -- a screenshot (ns.SHOTS) as wide as fits, its proportions kept, at most s.height high
            local d = s.tex and { u = 1, v = 1, aspect = s.aspect or 1 } or (ns.SHOTS and ns.SHOTS[s.name])
            if d then
                if not cardTop then cardTop = y; y = y + 6 end
                local w = take(f, "shot", function() return MAKE.shot(f) end)
                local maxW, maxH = width - 2 * PAD - 8, s.height or 220
                local iw = maxW
                local ih = math.floor(iw / d.aspect)
                if ih > maxH then ih = maxH; iw = math.floor(ih * d.aspect) end
                w.img:SetTexture(s.tex or (ns.MEDIA .. "shots\\" .. s.name))
                w.img:SetTexCoord(0, d.u, 0, d.v)
                w.img:ClearAllPoints()
                w.img:SetPoint("TOP", w, "TOP", 0, -4)
                w.img:SetSize(iw, ih)
                w.frame:ClearAllPoints()
                w.frame:SetPoint("TOPLEFT", w.img, "TOPLEFT", -4, 4)
                w.frame:SetPoint("BOTTOMRIGHT", w.img, "BOTTOMRIGHT", 4, -4)
                w.caption:SetWidth(maxW)
                w.caption:SetText(s.label or "")
                local ch = (s.label and s.label ~= "") and (textHeight(w.caption) + 6) or 0
                w.caption:ClearAllPoints()
                w.caption:SetPoint("TOP", w.img, "BOTTOM", 0, -6)
                w:SetSize(iw + 8, ih + 8 + ch)
                w:SetPoint("TOPLEFT", math.floor((width - iw - 8) / 2), -y)
                y = y + ih + 8 + ch + 10
            end
        elseif s.type == "custom" then
            -- a widget of its own (s.make(parent) once, s.fill(w, width) -> its height every time)
            closeCard()
            local w = take(f, "custom_" .. s.key, function() return s.make(f.content) end)
            w:SetWidth(width)
            w:SetPoint("TOPLEFT", 0, -y)
            local h = s.fill(w, width) or 40
            w:SetHeight(h)
            y = y + h + GAP
        elseif s.type == "toggles" then
            -- switches as tiles: icon, name, on / off below it; lit when on, a click switches
            closeCard()
            local cols = width >= 560 and 3 or 2
            local tw = (width - (cols - 1) * 10) / cols
            for i, t in ipairs(s.items) do
                local w = take(f, "toggle", function() return MAKE.toggle(f) end)
                local col, row = (i - 1) % cols, math.floor((i - 1) / cols)
                w:SetSize(tw, 54)
                w:SetPoint("TOPLEFT", col * (tw + 10), -(y + row * 64))
                local missing = UI.Missing(t.needs)
                local on = t.get() and true or false
                local lit = on and not missing
                w.icon:SetTexture(t.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
                w.icon:SetDesaturated(not lit)
                w.icon:SetAlpha(lit and 1 or 0.55)
                w.title:SetWidth(tw - 84)
                w.title:SetText(t.label)
                w.title:SetFontObject(lit and GameFontNormal or GameFontDisable)
                w.sub:SetWidth(tw - 84)
                w.sub:SetText(missing or (on and L.START_ON or L.NAV_OFF))
                if lit then w.sub:SetTextColor(0.12, 1, 0) else w.sub:SetTextColor(0.55, 0.55, 0.55) end
                w.arrow:SetTexture(on and "Interface\\RaidFrame\\ReadyCheck-Ready" or "Interface\\RaidFrame\\ReadyCheck-NotReady")
                w.arrow:SetAlpha(missing and 0.4 or 1)
                if w.SetBackdropBorderColor then
                    local h, l = th("hi"), th("line")
                    if lit then w:SetBackdropBorderColor(h[1], h[2], h[3], 0.9)
                    else w:SetBackdropBorderColor(l[1], l[2], l[3], math.min(1, l[4] * 1.6)) end
                end
                w:SetEnabled(not missing)
                w:SetScript("OnClick", function() click(); t.set(not t.get()); changed() end)
                w:SetScript("OnEnter", function(self)
                    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                    GameTooltip:SetText(t.label, 1, 0.82, 0)
                    if t.tip then GameTooltip:AddLine(t.tip, 1, 1, 1, true) end
                    GameTooltip:Show()
                end)
                w:SetScript("OnLeave", function() GameTooltip:Hide() end)
            end
            y = y + math.ceil(#s.items / cols) * 64 - 10 + GAP
        elseif s.type == "jumps" then
            -- tiles to other pages: icon, page, what there is for you; a click opens it
            closeCard()
            local cols = width >= 560 and 3 or 2
            local tw = (width - (cols - 1) * 10) / cols
            for i, j in ipairs(s.items) do
                local w = take(f, "jump", function() return MAKE.jump(f) end)
                local col, row = (i - 1) % cols, math.floor((i - 1) / cols)
                w:SetSize(tw, 54)
                w:SetPoint("TOPLEFT", col * (tw + 10), -(y + row * 64))
                w.icon:SetTexture(j.icon)
                w.title:SetWidth(tw - 64)
                w.title:SetText(j.title)
                w.sub:SetWidth(tw - 64)
                w.sub:SetText(j.sub or "")
                w:SetScript("OnClick", function() click(); j.onClick() end)
            end
            y = y + math.ceil(#s.items / cols) * 64 - 10 + GAP
        elseif s.type == "callout" then
            closeCard()
            local w = take(f, "callout", function() return MAKE.callout(f) end)
            w.label:SetWidth(width - 50)
            w.label:SetText(s.label)
            UI.PaintCallout(w, s.warn)
            local h = textHeight(w.label) + 20
            w:SetSize(width, h)
            w:SetPoint("TOPLEFT", 0, -y)
            y = y + h + 16
        elseif s.type == "text" then
            closeCard()
            local w = take(f, "text", function() return MAKE.text(f) end)
            w.label:SetWidth(width - 8)
            w.label:SetText(s.label)
            local h = textHeight(w.label)
            w:SetSize(width, h)
            w:SetPoint("TOPLEFT", 0, -y)
            y = y + h + 16
        else
            if not cardTop then cardTop = y; y = y + 6 end
            local sub = s.indent and true or false
            local x = PAD + (sub and 18 or 0)
            local h = sub and SUB_H or ROW_H
            local w = take(f, s.type, function() return MAKE[s.type](f) end)
            local missing = UI.Missing(s.needs)
            local on = not missing
            w.spec, w.missing = s, missing
            w.label:SetFontObject(sub and GameFontHighlightSmall or GameFontHighlight)
            w.label:SetText(s.label .. (s.reload and "  |cff808080*|r" or "") .. (s.isNew and ("  " .. UI.NewMark(15)) or ""))
            w.label:SetTextColor(on and (sub and 0.85 or 1) or 0.45, on and (sub and 0.85 or 1) or 0.45, on and (sub and 0.85 or 1) or 0.45)
            w:SetSize(width - x - PAD, h)
            w:SetPoint("TOPLEFT", x, -y)
            local controlW = 0
            if s.type == "check" then
                w.box:SetChecked(s.get() and true or false)
                w.box:SetEnabled(on)
                w.box:SetScript("OnClick", function(btn)
                    click()
                    s.set(btn:GetChecked() and true or false)
                    changed()
                end)
                controlW = 30
            elseif s.type == "choice" then
                if w.dropdown then
                    local d = w.dropdown
                    d:SetWidth(sub and 180 or 210)
                    d:SetupMenu(function(_, root)
                        for _, v in ipairs(s.values) do
                            root:CreateRadio(v[2], function() return s.get() == v[1] end, function() s.set(v[1]); changed() end)
                        end
                    end)
                    if d.GenerateMenu then d:GenerateMenu() end
                    d:SetEnabled(on)
                    controlW = sub and 180 or 210
                else
                    w.stepper:SetText(valueLabel(s))
                    w.stepper:SetEnabled(on)
                    w.stepper:SetScript("OnClick", function()
                        click()
                        local i = 1
                        for j, v in ipairs(s.values) do if s.get() == v[1] then i = j end end
                        s.set(s.values[i % #s.values + 1][1])
                        changed()
                    end)
                    controlW = 200
                end
            elseif s.type == "slider" then
                if w.slider then
                    local sl = w.slider
                    w.busy = true
                    local fmt = {}
                    if MinimalSliderWithSteppersMixin and MinimalSliderWithSteppersMixin.Label then
                        local st = s.step or 1
                        local decimals = st >= 1 and 0 or st >= 0.1 and 1 or 2
                        fmt[MinimalSliderWithSteppersMixin.Label.Right] = function(v)
                            return string.format("%." .. decimals .. "f", math.floor(v / st + 0.5) * st) .. (s.suffix or "")
                        end
                    end
                    if sl.Init then sl:Init(s.get(), s.min, s.max, (s.max - s.min) / (s.step or 1), fmt) end
                    if sl.SetEnabled then sl:SetEnabled(on) end
                    w.busy = false
                    controlW = 252
                end
            elseif s.type == "color" then
                local c = s.get() or { 1, 1, 1 }
                w.swatch.fill:SetColorTexture(c[1], c[2], c[3], 1)
                w.swatch:SetEnabled(on)
                w.swatch:SetAlpha(on and 1 or 0.4)
                w.swatch:SetScript("OnClick", function()
                    click()
                    UI.PickColor(s.get() or { 1, 1, 1 }, function(r, g, b)
                        s.set({ r, g, b })
                        w.swatch.fill:SetColorTexture(r, g, b, 1)
                        ns.Refresh()
                    end)
                end)
                controlW = 46
            elseif s.type == "input" then
                local box, go = w.box, w.go
                go:SetText(s.button or OKAY or "OK")
                local fs = go.GetFontString and go:GetFontString()
                local bw = math.max(100, (fs and fs:GetStringWidth() or 80) + 28)
                go:SetWidth(bw)
                go:ClearAllPoints()
                go:SetPoint("RIGHT", 0, 0)
                box:ClearAllPoints()
                box:SetPoint("RIGHT", go, "LEFT", -10, 0)
                box.hint:SetText(s.placeholder or "")
                box.hint:SetShown((box:GetText() or "") == "")
                box:SetEnabled(on)
                go:SetEnabled(on)
                local function submit()
                    local t = (box:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", "")
                    if t == "" then return end
                    click()
                    box:SetText("")
                    box:ClearFocus()
                    s.submit(t)
                    changed()
                end
                box:SetScript("OnEnterPressed", submit)
                go:SetScript("OnClick", submit)
                controlW = bw + 10 + 220
            elseif s.type == "button" then
                local list = s.buttons or { { s.text, s.func } }
                for _, b in ipairs(w.buttons) do b:Hide() end
                local bx = 0
                for j = #list, 1, -1 do
                    local def = list[j]
                    local b = rowButton(w, j)
                    b:SetText(def[1])
                    local fs = b.GetFontString and b:GetFontString()
                    local bw = math.max(100, (fs and fs:GetStringWidth() or 80) + 28)
                    b:SetWidth(bw)
                    b:ClearAllPoints()
                    b:SetPoint("RIGHT", -bx, 0)
                    b:SetEnabled(on)
                    b:SetScript("OnClick", function() click(); def[2](); if onChange then onChange() end end)
                    -- the buttons that open the game's Edit Mode get its secure button laid over them (Mover.lua)
                    b.opensEditMode = def[2] == ns.Mover.OpenEdit
                    if b.opensEditMode then ns.Mover:CoverButton(b) end
                    b:Show()
                    bx = bx + bw + 6
                end
                controlW = bx
            end
            w.label:SetWidth(math.max(60, width - x - PAD - controlW - 16))
            y = y + h
        end
    end
    closeCard()
    f.content:SetHeight(y + 8)
    return y
end

function Window:FadeContent()
    if ns.db.panel.animations and UIFrameFadeIn then
        self.content:SetAlpha(0)
        UIFrameFadeIn(self.content, 0.2, 0, 1)
    end
end

ns.Theme.OnChange(function()
    UI.Repaint()
    for _, w in ipairs(UI.windows or {}) do
        if w:IsShown() and w.onLayout then w.onLayout() end
    end
end)
