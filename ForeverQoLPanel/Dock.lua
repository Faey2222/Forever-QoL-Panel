local _, ns = ...

-- The panel: hangs from the top of the screen (or stands mirrored on the bottom), its border leaves the screen in an S-curve on each side and runs
-- into a straight line that is also the top border of the XP bar. Folded, only the XP bar stays visible.
local Dock = CreateFrame("Frame", "ForeverQoLPanelDock", UIParent)
ns.Dock = Dock
Dock:Hide()
Dock:SetFrameStrata("MEDIUM")
Dock:SetFrameLevel(20)
Dock:SetClampedToScreen(false)

-- Geometry in UI units; the textures are 2x (tools/gen_caps.py writes them with the same numbers).
local F, BH, BAR = 76, 26, 15            -- curve width, content height, XP bar height
local YP = BH + 5                         -- the straight line (panel bottom = XP bar top in "edge" style)
local CAP_X, CAP_Y, CAP_W, CAP_H = -16, -14, 112, 60   -- panel caps, reaching above the screen edge
local CAP_U, CAP_V = 224 / 256, 120 / 128
local BCAP_W, BCAP_H, BCAP_U, BCAP_V = 33, 32, 66 / 128, 1
-- border widths (setting "border" 1-3): texture suffix, straight edge: line offset, height, texture rows used
local WIDTH = {
    { suffix = "-thin", c = 4, h = 10.5, v = 21 / 32 },
    { suffix = "", c = 6, h = 16, v = 1 },
    { suffix = "-thick", c = 8, h = 21.5, v = 43 / 64 },
}
local SLIDE = 0.38

-- the fill and frame colours come from the theme (Theme.lua); these tables are refilled on every refresh
local FILL = { 0.03, 0.025, 0.02, 0.9 }
-- a bar border set: the head bar's pieces and the reputation bar's (prefix r)
local PIECES = { "capL", "capR", "thinB", "thinT", "rcapL", "rcapR", "rthinB", "rthinT", "pcapL", "pcapR", "pthinB", "pthinT" }
local function plainNum(v) return type(v) == "number" and not ns.Secret(v) and v or nil end

-- modern skin: flat, a thin border, square or round corners
local MPH, MBAR, MSIDE = BH + 2, 10, 12        -- panel height, bar height, side room
-- the panel's height (setting height, 20-40): content, line and modern panel follow it
local function syncHeight()
    BH = math.max(20, math.min(40, ns.db.panel.height or 26))
    YP, MPH = BH + 5, BH + 2
    if Dock.band then Dock.band:SetHeight(BH) end
end
-- the classic caps are drawn for the default height: stretched so their line meets the panel's line
local function capScale() return (YP - CAP_Y) / (31 - CAP_Y) end
local MFILL = { 0.05, 0.05, 0.06, 0.88 }
-- the theme's colours into FILL / MFILL (the panel slightly more see-through than the windows)
local function themeFill()
    local t = ns.Theme.Get()
    FILL[1], FILL[2], FILL[3], FILL[4] = t.fill[1], t.fill[2], t.fill[3], 0.9
    MFILL[1], MFILL[2], MFILL[3], MFILL[4] = t.mfill[1], t.mfill[2], t.mfill[3], 0.88
end
local function rimSuffix() return (select(1, ns.Theme.Rim())) end
local function rimTint() return (select(2, ns.Theme.Rim())) end
local function rimLine() return (select(3, ns.Theme.Rim())) end

-- At the bottom of the screen the whole panel is mirrored: y counts from the screen edge either way.
local function bottom() return ns.db.panel.position == "bottom" end

function Dock:Anchor(f, x, y)
    if bottom() then f:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", x, y)
    else f:SetPoint("TOPLEFT", self, "TOPLEFT", x, -y) end
end

-- While Dock.ctx is set (a free bar's holder), positions are in that frame's own space, never mirrored.
local function put(t, x, y, w, h)
    t:ClearAllPoints()
    if w <= 0 or h <= 0 then t:Hide() return end
    if Dock.ctx then t:SetPoint("TOPLEFT", Dock.ctx, "TOPLEFT", x, -y) else Dock:Anchor(t, x, y) end
    t:SetSize(w, h)
    t:Show()
end

local function tc(t, l, r, top, btm)
    if bottom() and not Dock.ctx then t:SetTexCoord(l, r, btm, top) else t:SetTexCoord(l, r, top, btm) end
end

function Dock:Modern() return ns.db.panel.skin == "modern" end

-- room left and right of the elements: the classic curves need more
function Dock:Side() return self:Modern() and MSIDE or 46 end

-- A rectangle with an optional radius: fill (centre bands + quarter discs) and a 1-unit border (lines + arcs).
local CORNERS = { { 0, 1, 0, 1 }, { 1, 0, 0, 1 }, { 0, 1, 1, 0 }, { 1, 0, 1, 0 } }   -- TL, TR, BL, BR
local function newBox(fillParent, borderParent)
    local b = { fill = {}, border = {} }
    for i = 1, 7 do
        b.fill[i] = fillParent:CreateTexture(nil, "BACKGROUND", nil, 1)
        b.border[i] = borderParent:CreateTexture(nil, "OVERLAY", nil, 6)
    end
    b.border[8] = borderParent:CreateTexture(nil, "OVERLAY", nil, 6)
    return b
end

local function boxHide(b)
    for _, t in ipairs(b.fill) do t:Hide() end
    for _, t in ipairs(b.border) do t:Hide() end
end

-- radii: one radius for all corners, or { TL, TR, BL, BR }; t: border thickness
local function boxSet(b, x, y, w, h, radii, fill, border, t)
    local f, e = b.fill, b.border
    t = t or 1
    local rr = type(radii) == "table" and radii or { radii, radii, radii, radii }
    local rTop, rBot = math.max(rr[1], rr[2]), math.max(rr[3], rr[4])
    -- fill: top band, middle, bottom band, round corners
    if fill then
        for i = 1, 3 do f[i]:SetColorTexture(fill[1], fill[2], fill[3], fill[4]) end
        put(f[1], x + rr[1], y, w - rr[1] - rr[2], rTop)
        put(f[2], x, y + rTop, w, h - rTop - rBot)
        put(f[3], x + rr[3], y + h - rBot, w - rr[3] - rr[4], rBot)
    else
        for i = 1, 3 do f[i]:Hide() end
    end
    -- border: top, bottom, left, right, then the arcs
    for i = 1, 4 do e[i]:SetColorTexture(border[1], border[2], border[3], border[4]) end
    put(e[1], x + rr[1], y, w - rr[1] - rr[2], t)
    put(e[2], x + rr[3], y + h - t, w - rr[3] - rr[4], t)
    put(e[3], x, y + rr[1], t, h - rr[1] - rr[3])
    put(e[4], x + w - t, y + rr[2], t, h - rr[2] - rr[4])
    for i = 1, 4 do
        local r = rr[i]
        local pos = ({ { x, y }, { x + w - r, y }, { x, y + h - r }, { x + w - r, y + h - r } })[i]
        local cf, ce = f[3 + i], e[4 + i]
        if r > 0 then
            local c = CORNERS[i]
            if fill then
                cf:SetTexture(ns.Tex("corner"))
                cf:SetVertexColor(fill[1], fill[2], fill[3], fill[4])
                put(cf, pos[1], pos[2], r, r)
                tc(cf, c[1], c[2], c[3], c[4])
            else
                cf:Hide()
            end
            ce:SetTexture(ns.Tex((r >= 5 and "corner-ring-6-" or "corner-ring-3-") .. math.min(3, t)))
            ce:SetVertexColor(border[1], border[2], border[3], border[4])
            put(ce, pos[1], pos[2], r, r)
            tc(ce, c[1], c[2], c[3], c[4])
        else
            cf:Hide()
            ce:Hide()
        end
    end
end

function Dock:Init()
    local p = ns.db.panel
    if not p.enabled then return end

    -- background (white textures tinted with FILL, so the caps and the colour texture in between match)
    self.fillL = self:CreateTexture(nil, "BACKGROUND")
    self.fillR = self:CreateTexture(nil, "BACKGROUND")
    for _, t in ipairs({ self.fillL, self.fillR }) do
        t:SetTexture(ns.Tex("cap-panel-fill"))
        t:SetVertexColor(unpack(FILL))
    end
    self.fillM = self:CreateTexture(nil, "BACKGROUND")
    self.fillM:SetColorTexture(unpack(FILL))

    self.band = CreateFrame("Frame", nil, self)
    self.band:SetFrameLevel(self:GetFrameLevel() + 2)
    self.band:SetHeight(BH)

    self.bar = ns.XP:Create(self)

    -- border on top of everything
    self.rim = CreateFrame("Frame", nil, self)
    self.rim:SetFrameLevel(self:GetFrameLevel() + 6)
    self.rim:SetAllPoints()
    -- the panel's line lies above the bar's own border: the bar's round ends start under it and disappear there
    local function rimTex(sub) return self.rim:CreateTexture(nil, "OVERLAY", nil, sub) end
    self.capL, self.capR, self.edge = rimTex(4), rimTex(4), rimTex(4)

    -- modern skin: the panel's box (fill below everything, border on the rim frame)
    self.mPanel = newBox(self, self.rim)
    -- the bars' borders in the panel, and the holders of bars set free
    self.rep = ns.Rep:Create(self)
    self.pet = ns.PetXP:Create(self)
    self.S = self:NewSet(self.rim, self)
    self.xpHolder = self:NewHolder("ForeverQoLPanelXPHolder", "xpPos", "MOVE_XPBAR")
    self.repHolder = self:NewHolder("ForeverQoLPanelRepHolder", "repPos", "MOVE_REPBAR")
    self.petHolder = self:NewHolder("ForeverQoLPanelPetHolder", "petPos", "MOVE_PETBAR")

    ns.Elements:Build(self.band)

    self.open, self.offset = true, 0
    self:Show()
    self:Refresh()

    C_Timer.After(5, function()
        ns.Debug.Call("XP:Describe", ns.XP.Describe, ns.XP)
        ns.Debug.Call("Hearth", ns.Elements.DescribeHearth, ns.Elements)
    end)
    self.lastHover = GetTime()
    C_Timer.NewTicker(0.1, function() ns.Debug.Call("Dock:Hover", self.CheckHover, self) end)
    C_Timer.NewTicker(1, function()
        ns.Debug.Call("Elements:UpdateTexts", ns.Elements.UpdateTexts, ns.Elements)
        ns.Debug.Call("Dock:Relayout", self.Relayout, self)
    end)
end

-- Rebuilds everything that depends on settings.
function Dock:Refresh()
    if not self.band then return end
    local p = ns.db.panel
    themeFill()
    for _, t in ipairs({ self.fillL, self.fillR }) do t:SetVertexColor(unpack(FILL)) end
    self.fillM:SetColorTexture(unpack(FILL))
    local width = WIDTH[p.border or 2] or WIDTH[2]
    local suffix = width.suffix .. rimSuffix()
    local tint = rimTint()
    self.capL:SetTexture(ns.Tex("cap-panel" .. suffix))
    self.capR:SetTexture(ns.Tex("cap-panel" .. suffix))
    self.edge:SetTexture(ns.Tex("edge" .. suffix), "REPEAT", "CLAMP")
    for _, t in ipairs({ self.capL, self.capR, self.edge }) do t:SetVertexColor(unpack(tint)) end
    -- the bars' pieces: caps are picked per layout (open or closed), the straight edges are always the same
    for _, S in ipairs({ self.S, self.xpHolder.S, self.repHolder.S, self.petHolder.S }) do
        S.suffix = suffix
        for _, key in ipairs({ "thinB", "rthinB", "pthinB" }) do S[key]:SetTexture(ns.Tex("edge-bar" .. suffix), "REPEAT", "CLAMP") end
        for _, key in ipairs({ "thinT", "rthinT", "pthinT" }) do S[key]:SetTexture(ns.Tex("edge-bar-top" .. suffix), "REPEAT", "CLAMP") end
        for _, key in ipairs(PIECES) do S[key]:SetVertexColor(unpack(tint)) end
    end
    ns.XP:ApplySkin(self:Modern())
    ns.Rep:ApplySkin(self:Modern())
    ns.PetXP:ApplySkin(self:Modern())
    ns.Elements.ApplyFont()
    ns.Elements:ApplyIcons()
    ns.Elements:ResetWidths()
    ns.Elements:UpdateTexts()
    self.width = nil
    self:Relayout()
    ns.XP:Update()
    self:HideBlizzardXP()
    if p.pinned then self:SetOpen(true) end
end

-- Lays the panel out again when the content width changed (texts change every second).
function Dock:Relayout()
    local W = ns.Elements:Layout()
    ns.Elements:PlaceHearthButton()
    -- the radar list stands on the screen at the element's spot (not anchored to it): it follows here
    if ns.Radar and ns.Radar.frame and ns.Radar.frame:IsShown() then ns.Debug.Call("Radar", ns.Radar.PlaceList, ns.Radar) end
    if W == self.width then return end
    self.width = W
    self:Layout(W)
end

function Dock:Layout(W)
    syncHeight()
    if self:Modern() then return self:LayoutModern(W) end
    boxHide(self.mPanel)
    local p = ns.db.panel
    local rail = p.style == "rail"
    local r = BAR / 2
    W = math.max(W, 2 * 96 + 40)
    if not ns.Rep:Active() or self:RepMode() == "minimap" then ns.Rep:SetGeometry() end
    local inPanel = self:XPPlace() ~= "free" and self:StackMain() ~= nil

    -- the XP bar has its own width; it never gets wider than the panel's straight line allows
    local minCx = rail and F + 12 or F
    local bw = math.min(p.barWidth, W - 2 * minCx + BAR)
    local cx = math.floor((W - bw) / 2 + r + 0.5)          -- centre of the bar's round ends
    local top = rail and YP + p.gap or YP                   -- bar top
    local H = inPanel and top + BAR + 8 or YP + 12
    self:SetSize(W, H)
    self.band:SetWidth(W)
    self.band:ClearAllPoints()
    self.band:SetPoint(bottom() and "BOTTOMLEFT" or "TOPLEFT")

    local capH = CAP_H * capScale()
    put(self.fillL, CAP_X, CAP_Y, CAP_W, capH); tc(self.fillL, 0, CAP_U, 0, CAP_V)
    put(self.fillR, W - 96, CAP_Y, CAP_W, capH); tc(self.fillR, CAP_U, 0, 0, CAP_V)
    put(self.fillM, 96, CAP_Y, W - 192, YP - CAP_Y)

    put(self.capL, CAP_X, CAP_Y, CAP_W, capH); tc(self.capL, 0, CAP_U, 0, CAP_V)
    put(self.capR, W - 96, CAP_Y, CAP_W, capH); tc(self.capR, CAP_U, 0, 0, CAP_V)
    local width = WIDTH[p.border or 2] or WIDTH[2]
    put(self.edge, 96, YP - width.c, W - 192, width.h); tc(self.edge, 0, (W - 192) * 2 / 256, 0, width.v)

    if inPanel then
        -- "edge": the bar hangs open from the panel's line; "rail": its own closed border
        local b = self:DrawStack(self.S, W, cx - r, top, not rail)
        self:SetSize(W, math.max(H, b))
    else
        self:HideSet(self.S)
    end
    self:LayoutHolders()
    -- folded: in "edge" style the line (the bar's top border) stays at the screen edge; "rail" keeps the bar's border
    -- (without a bar in the panel its line stays at the screen edge too: the mouse needs something to come back to)
    self.folded = rail and inPanel and top - 4 or YP + 5
    self:SetOffset(self.open and (self.offset or 0) or self.folded)
end

-- Modern skin: a flat rectangle hanging from the screen edge (its far corners off screen), the XP bar sharing its
-- bottom border ("edge") or with its own border below ("rail").
function Dock:LayoutModern(W)
    local p = ns.db.panel
    local rail = p.style == "rail"
    W = math.max(W, 200)
    local r = p.corners == "round" and 6 or 0
    local tint = rimLine()
    local th = p.border or 2                                -- border thickness: 1, 2 or 3 units
    for _, t in ipairs({ self.fillL, self.fillR, self.fillM, self.capL, self.capR, self.edge }) do t:Hide() end
    if not ns.Rep:Active() or self:RepMode() == "minimap" then ns.Rep:SetGeometry() end
    local inPanel = self:XPPlace() ~= "free" and self:StackMain() ~= nil

    local bw = math.min(p.barWidth, W - 2 * MSIDE)
    local x0 = math.floor((W - bw) / 2 + 0.5)
    local top = rail and MPH + p.gap or MPH
    local H = inPanel and top + MBAR + th or MPH + th
    self:SetSize(W, H)
    self.band:SetWidth(W)
    self.band:ClearAllPoints()
    self.band:SetPoint(bottom() and "BOTTOMLEFT" or "TOPLEFT")

    boxSet(self.mPanel, 0, -8, W, MPH + 8, r, MFILL, tint, th)
    if inPanel then
        local b = self:DrawStack(self.S, W, x0, top, not rail)
        self:SetSize(W, math.max(H, b + 2))
    else
        self:HideSet(self.S)
    end
    self:LayoutHolders()
    self.folded = rail and inPanel and top - th or MPH
    self:SetOffset(self.open and (self.offset or 0) or self.folded)
end

-- Bars --------------------------------------------------------------------------------
-- The bar stack: the XP bar and the reputation bar with it, "attach" (hanging from the XP bar's lower border the way
-- the XP bar hangs from the panel), "below" (an own bar below it) or "free" (on its own). At the highest level, and
-- without the XP bar, the reputation bar takes the XP bar's place, size and border. The stack is drawn in the panel
-- or, set free, in an own holder that the move mode places (Mover.lua). The reputation bar is the XP bar's art
-- smaller (RBAR instead of BAR high): in the classic skin the border pieces are scaled by the same factor, so it
-- looks the same, only finer.
local RBAR, MRBAR = 10, 7
local ATTACH = 1          -- classic "attach": how far below the XP bar's bottom the reputation bar starts

function Dock:NewSet(rim, fillParent)
    local S = {}
    -- the reputation bar's classic border lies below the XP bar (level +5): attached, its caps start behind the XP
    -- bar and disappear there, the way the XP bar's caps disappear under the panel's line
    S.rrim = CreateFrame("Frame", nil, fillParent)
    S.rrim:SetAllPoints()
    S.rrim:SetFrameLevel(fillParent:GetFrameLevel() + 4)
    for _, key in ipairs(PIECES) do
        S[key] = ((key:sub(1, 1) == "r" or key:sub(1, 1) == "p") and S.rrim or rim):CreateTexture(nil, "OVERLAY", nil, 0)
    end
    S.mBar, S.mRep, S.mPet = newBox(fillParent, rim), newBox(fillParent, rim), newBox(fillParent, rim)
    return S
end

function Dock:HideSet(S)
    for _, key in ipairs(PIECES) do S[key]:Hide() end
    boxHide(S.mBar)
    boxHide(S.mRep)
    boxHide(S.mPet)
end

-- "attach", "below", "free" or "minimap" (the ring, XPRing.lua); a ring it cannot have means "attach"
function Dock:RepMode()
    local m = ns.db.panel.repPlace or "attach"
    if m == "minimap" and not (ns.Ring and ns.Ring.RepWanted()) then m = "attach" end
    -- the pet's bar beside or hanging from the XP bar: the reputation bar cannot hang there too
    if m == "attach" then
        local pm = self:PetMode()
        if pm == "side" or pm == "attach" then return "below" end
    end
    return m
end

-- The hunter pet's XP bar (PetXP.lua): "side" (beside the XP bar, sharing its width), "attach" (hanging from it),
-- "minimap" (the ring), "free" (move mode, own size), "portrait" (below the pet's frame); nil without a pet bar.
-- What cannot be had falls back: beside / hanging without the XP bar in the panel, and the ring with the XP ring
-- there, go free / hang; under the portrait without the pet's frame goes free.
function Dock:PetMode()
    local p = ns.db.panel
    if not (ns.PetXP and ns.PetXP:Active()) then return nil end
    local m = p.petPlace or "attach"
    if m == "minimap" then
        if ns.Ring and ns.Ring.PetWanted() then return "minimap" end
        m = "attach"
    end
    local xpInStack = p.xpbar and not ns.XP.AtMaxLevel() and self:XPPlace() ~= "minimap"
    if (m == "side" or m == "attach") and not xpInStack then return "free" end
    if m == "portrait" and not _G.PetFrame then return "free" end
    return m
end

-- where the XP bar is: "panel", "free" or "minimap" (the ring, XPRing.lua); a ring it cannot have (square minimap,
-- highest level) means the panel
function Dock:XPPlace()
    if ns.Ring and ns.Ring.Wanted() then return "minimap" end
    return ns.db.panel.xpPlace == "free" and "free" or "panel"
end

-- the reputation bar in the XP bar's place
function Dock:RepInSlot()
    local p = ns.db.panel
    if not ns.Rep:Active() or self:RepMode() == "free" or self:RepMode() == "minimap" then return false end
    -- with the XP bar on the minimap the reputation bar takes its place on the panel
    return not p.xpbar or ns.XP.AtMaxLevel() or self:XPPlace() == "minimap"
end

-- what heads the stack: "xp", "rep" (in the XP bar's place) or nil
function Dock:StackMain()
    if self:RepInSlot() then return "rep" end
    if ns.db.panel.xpbar and self:XPPlace() ~= "minimap" then return "xp" end
    return nil
end

-- the classic bar border: caps and straight pieces on the caps' canvas, scaled by k; open = no top edge
local function classicBorder(S, pre, W, cx, y, k, open)
    local capL, capR, thinB, thinT = S[pre .. "capL"], S[pre .. "capR"], S[pre .. "thinB"], S[pre .. "thinT"]
    local cap = ns.Tex((open and "cap-bar-open" or "cap-bar") .. (S.suffix or ""))
    capL:SetTexture(cap); capR:SetTexture(cap)
    put(capL, cx - 13 * k, y - 8 * k, BCAP_W * k, BCAP_H * k); tc(capL, 0, BCAP_U, 0, BCAP_V)
    put(capR, W - cx - 20 * k, y - 8 * k, BCAP_W * k, BCAP_H * k); tc(capR, BCAP_U, 0, 0, BCAP_V)
    local e0, e1 = cx + 20 * k, W - cx - 20 * k
    local u = (e1 - e0) * 2 / (256 * k)
    put(thinB, e0, y - 8 * k, e1 - e0, BCAP_H * k); tc(thinB, 0, u, 0, BCAP_V)
    if open then thinT:Hide() else put(thinT, e0, y - 8 * k, e1 - e0, BCAP_H * k); tc(thinT, 0, u, 0, BCAP_V) end
end

local function hidePieces(S, pre)
    for _, key in ipairs({ "capL", "capR", "thinB", "thinT" }) do S[pre .. key]:Hide() end
end

-- Draws the stack into set S: the head bar from x0 to W - x0 with its top at `top`; open: the head bar hangs open
-- from the panel's line. Returns where the stack ends.
function Dock:DrawStack(S, W, x0, top, open)
    local p = ns.db.panel
    local main = self:StackMain()
    local ctx = Dock.ctx
    local bw = W - 2 * x0
    local repMode = self:RepMode()
    local withRep = main == "xp" and ns.Rep:Active() and repMode ~= "free" and repMode ~= "minimap"
    local petMode = main == "xp" and self:PetMode() or nil
    local petSide, petAttach = petMode == "side", petMode == "attach"
    local head = main == "xp" and ns.XP or ns.Rep
    self.bar:SetShown(main == "xp")
    -- beside: the XP bar and the pet's bar share the width, so both together are never wider than the XP bar alone
    local hx, hw, px, pw = x0, bw, nil, nil
    if petSide then
        local gap = 8
        pw = math.floor(bw * (p.petSideWidth or 25) / 100 + 0.5)
        hw = bw - pw - gap
        if (p.petSide or "right") == "left" then px, hx = x0, x0 + pw + gap else px = x0 + hw + gap end
        -- the round box with the pet's level takes its room from the pet's bar
        local _, ext = ns.PetXP.Badge(self:Modern() and MBAR or BAR, true)
        if ext then px, pw = px + ext, pw - ext end
    end
    local modern = self:Modern()
    local tint = rimLine()
    local th = p.border or 2
    local br = p.corners == "round" and 6 or 0
    local rr = p.corners == "round" and 3 or 0
    hidePieces(S, ""); hidePieces(S, "r"); hidePieces(S, "p")
    boxHide(S.mBar); boxHide(S.mRep); boxHide(S.mPet)
    local barBottom, bottomY
    if modern then
        -- hanging from the panel, the bar's upper corners stay square (they meet the panel's line)
        boxSet(S.mBar, hx - th, top - th, hw + 2 * th, MBAR + 2 * th, open and { 0, 0, br, br } or br, nil, tint, th)
        head:SetGeometry(hx, top, hw, MBAR, ctx)
        if petSide then
            boxSet(S.mPet, px - th, top - th, pw + 2 * th, MBAR + 2 * th, open and { 0, 0, br, br } or br, nil, tint, th)
            ns.PetXP:SetGeometry(px, top, pw, MBAR, ctx, true)
        end
        barBottom, bottomY = top + MBAR, top + MBAR + th
    else
        -- a bar from a to b: its border is drawn as if centred in a width of a + b
        classicBorder(S, "", 2 * hx + hw, hx + BAR / 2, top, 1, open)
        head:SetGeometry(hx, top, hw, BAR, ctx)
        if petSide then
            classicBorder(S, "p", 2 * px + pw, px + BAR / 2, top, 1, open)
            ns.PetXP:SetGeometry(px, top, pw, BAR, ctx, true)
        end
        barBottom, bottomY = top + BAR, top + BAR + 8
    end
    -- the round box reaches further down than its bar: what comes below keeps clear of it (gap: what it leaves anyway)
    local function clearBadge(y, h, gap)
        local d = ns.PetXP.Badge(h, true)
        if not d then return end
        barBottom, bottomY = math.max(barBottom, y + d + 2 - gap), math.max(bottomY, y + d + 3)
    end
    if petSide then clearBadge(top, modern and MBAR or BAR, modern and th + 3 or 8) end
    -- the smaller bars below: hanging from the bar above ("attach") or with their own border below it
    local function below(bar, pre, box, attach, pct)
        local rw = math.floor(bw * pct / 100 + 0.5)
        local rx0 = math.floor((W - rw) / 2 + 0.5)
        local ry
        -- the pet's round box and its bar together are as wide as the bar alone
        local _, ext = nil, nil
        if bar == ns.PetXP then _, ext = ns.PetXP.Badge(modern and MRBAR or RBAR, true) end
        if not modern then rw = W - 2 * rx0 end
        if ext then rx0, rw = rx0 + ext, rw - ext end
        if modern then
            if attach then
                -- its top border is the bar above's bottom border
                ry = barBottom + th
                boxSet(box, rx0 - th, barBottom, rw + 2 * th, MRBAR + 2 * th, { 0, 0, rr, rr }, nil, tint, th)
            else
                ry = barBottom + 2 * th + 3
                boxSet(box, rx0 - th, ry - th, rw + 2 * th, MRBAR + 2 * th, rr, nil, tint, th)
            end
            bar:SetGeometry(rx0, ry, rw, MRBAR, ctx, attach)
            barBottom, bottomY = ry + MRBAR, ry + MRBAR + th
        else
            ry = attach and barBottom + ATTACH or barBottom + 11
            classicBorder(S, pre, 2 * rx0 + rw, rx0 + RBAR / 2, ry, RBAR / BAR, attach)
            bar:SetGeometry(rx0, ry, rw, RBAR, ctx, attach)
            barBottom, bottomY = ry + RBAR, ry + RBAR + 6
        end
        bar:SetShadow(attach, bottom() and not ctx)
        if ext then clearBadge(ry, modern and MRBAR or RBAR, modern and th + 3 or 8) end
    end
    if petAttach then below(ns.PetXP, "p", S.mPet, true, p.petWidth or 85) end
    if withRep then below(ns.Rep, "r", S.mRep, repMode == "attach", p.repWidth or 85) end
    return bottomY
end

-- Bars set free: the XP bar's stack and/or the reputation bar alone, each in its holder.
local PAD = 10
function Dock:LayoutHolders()
    local p = ns.db.panel
    local h = self.xpHolder
    local place = self:XPPlace()
    if place == "free" and self:StackMain() then
        local W = p.barWidth + 2 * PAD
        Dock.ctx = h
        local b = self:DrawStack(h.S, W, PAD, PAD, false)
        Dock.ctx = nil
        h:SetSize(W, b + PAD)
        self:PlaceHolder(h)
        h:Show()
    else
        self:HideSet(h.S)
        h:Hide()
        if place ~= "panel" then self.bar:Hide() end
    end
    self:LayoutPetHolder()
    local r = self.repHolder
    if ns.Rep:Active() and self:RepMode() == "free" then
        -- placed first: the first time free it starts where the bar is now, before it moves into the holder
        self:PlaceHolder(r)
        local S = r.S
        local rw = math.floor(p.barWidth * (p.repWidth or 85) / 100 + 0.5)
        local W = rw + 2 * PAD
        hidePieces(S, ""); boxHide(S.mBar)
        Dock.ctx = r
        local hgt
        if self:Modern() then
            hidePieces(S, "r")
            local th = p.border or 2
            boxSet(S.mRep, PAD - th, PAD - th, rw + 2 * th, MRBAR + 2 * th, p.corners == "round" and 3 or 0, nil,
                rimLine(), th)
            hgt = MRBAR
        else
            boxHide(S.mRep)
            classicBorder(S, "r", W, PAD + RBAR / 2, PAD, RBAR / BAR, false)
            hgt = RBAR
        end
        ns.Rep:SetGeometry(PAD, PAD, rw, hgt, r)
        Dock.ctx = nil
        r:SetSize(W, hgt + 2 * PAD)
        self:PlaceHolder(r)
        r:Show()
    else
        self:HideSet(r.S)
        r:Hide()
    end
end

-- the pet's bar on its own: free (placed in the move mode, width and height from the settings) or below the pet's
-- frame (as wide as most of it)
function Dock:LayoutPetHolder()
    local p = ns.db.panel
    local ph = self.petHolder
    local pm = self:PetMode()
    if pm ~= "free" and pm ~= "portrait" then
        self:HideSet(ph.S)
        ph:Hide()
        if pm ~= "side" and pm ~= "attach" then ns.PetXP:SetGeometry() end
        return
    end
    local S = ph.S
    hidePieces(S, ""); hidePieces(S, "r"); boxHide(S.mBar); boxHide(S.mRep)
    local modern = self:Modern()
    local w, hgt
    if pm == "portrait" then
        -- as wide as the pet's frame unless set (petPortraitWidth 0 = automatic), its height and offsets from the settings
        local auto = math.floor((plainNum(PetFrame:GetWidth()) or 128) + 0.5)
        w = (p.petPortraitWidth or 0) > 0 and p.petPortraitWidth or auto
        hgt = p.petPortraitHeight or (modern and MRBAR or RBAR)
    else
        w = p.petFreeWidth or 160
        hgt = p.petFreeHeight or (modern and MRBAR or RBAR)
    end
    local Wt = w + 2 * PAD
    Dock.ctx = ph
    if modern then
        hidePieces(S, "p")
        local th = p.border or 2
        boxSet(S.mPet, PAD - th, PAD - th, w + 2 * th, hgt + 2 * th, p.corners == "round" and 3 or 0, nil,
            rimLine(), th)
    else
        boxHide(S.mPet)
        classicBorder(S, "p", Wt, PAD + hgt / 2, PAD, hgt / BAR, false)
    end
    ns.PetXP:SetGeometry(PAD, PAD, w, hgt, ph)
    Dock.ctx = nil
    ph:SetSize(Wt, hgt + 2 * PAD)
    if pm == "portrait" then
        -- below the frame, starting at its left edge (the portrait's side), moved by the offsets
        ph:ClearAllPoints()
        ph:SetPoint("TOPLEFT", PetFrame, "BOTTOMLEFT", -PAD + (p.petPortraitX or 0), PAD - 2 + (p.petPortraitY or 0))
    else
        self:PlaceHolder(ph)
    end
    ph:Show()
end

-- A bar border like the panel's XP bar for other frames (the group's XP): a set of pieces (NewSet) prepared with
-- the panel's border width and rim, drawn around a bar from x to x + w at y (top), h high, in frame ctx.
function Dock:PrepareSet(S)
    local p = ns.db.panel
    local width = WIDTH[p.border or 2] or WIDTH[2]
    local suffix = width.suffix .. rimSuffix()
    local tint = rimTint()
    S.suffix = suffix
    for _, key in ipairs({ "thinB", "rthinB", "pthinB" }) do S[key]:SetTexture(ns.Tex("edge-bar" .. suffix), "REPEAT", "CLAMP") end
    for _, key in ipairs({ "thinT", "rthinT", "pthinT" }) do S[key]:SetTexture(ns.Tex("edge-bar-top" .. suffix), "REPEAT", "CLAMP") end
    for _, key in ipairs(PIECES) do S[key]:SetVertexColor(unpack(tint)) end
end

-- the round box beside the pet's bar (PetXP.lua): its ring's texture and colour, like the bars' borders
function Dock:BadgeArt()
    local border = ns.db.panel.border or 2
    if self:Modern() then return "badge-line-" .. math.max(1, math.min(3, border)), rimLine() end
    return "badge" .. (WIDTH[border] or WIDTH[2]).suffix .. rimSuffix(), rimTint()
end

function Dock:DrawBarBorder(S, ctx, x, y, w, h)
    local p = ns.db.panel
    self:PrepareSet(S)
    Dock.ctx = ctx
    hidePieces(S, "r"); hidePieces(S, "p"); boxHide(S.mRep); boxHide(S.mPet)
    if self:Modern() then
        hidePieces(S, "")
        local th = p.border or 2
        boxSet(S.mBar, x - th, y - th, w + 2 * th, h + 2 * th, p.corners == "round" and 3 or 0, nil,
            rimLine(), th)
    else
        boxHide(S.mBar)
        classicBorder(S, "", 2 * x + w, x + h / 2, y, h / BAR, false)
    end
    Dock.ctx = nil
end

function Dock:PlaceHolder(h)
    local pos = ns.db.panel[h.key]
    if not pos then
        -- first time free: where the bar is now
        local f = h.key == "xpPos" and ns.XP.frame or h.key == "petPos" and ns.PetXP.frame or ns.Rep.frame
        local x, y
        if f and f:IsShown() and f:GetParent() ~= h then x, y = f:GetCenter() end
        local ux, uy = UIParent:GetCenter()
        if x and ux then
            pos = { math.floor(x - ux + 0.5), math.floor(y - uy + 0.5) }
        else
            -- below the free XP bar, or below the screen's top
            local xp = ns.db.panel.xpPos
            pos = xp and h.key == "repPos" and { xp[1], xp[2] - 40 } or { 0, math.floor((uy or 400) - 120) }
        end
        ns.db.panel[h.key] = pos
    end
    h:ClearAllPoints()
    h:SetPoint("CENTER", UIParent, "CENTER", pos[1], pos[2])
end

function Dock:NewHolder(name, key, label)
    local h = CreateFrame("Frame", name, UIParent)
    h.key = key
    h:SetFrameStrata("MEDIUM")
    -- the reputation bar's holder above the XP bar's: where they overlap, its box is the one you grab
    h:SetFrameLevel(key == "xpPos" and 20 or 40)
    h:SetMovable(true)
    h:SetClampedToScreen(true)
    h.rim = CreateFrame("Frame", nil, h)
    h.rim:SetAllPoints()
    h.rim:SetFrameLevel(h:GetFrameLevel() + 6)
    h.S = self:NewSet(h.rim, h)
    h:Hide()
    ns.Mover:Register(h, {
        id = key,
        label = function() return ns.L[label] end,
        save = function(x, y) ns.db.panel[key] = { x, y }; self:PlaceHolder(h) end,
        reset = function() ns.db.panel[key] = nil; self:PlaceHolder(h) end,
        page = "SEC_BARS",
        -- the pet's bar under its portrait follows the pet's frame: nothing to move
        movable = function() return key ~= "petPos" or self:PetMode() == "free" end,
    })
    return h
end

-- Slide in and out --------------------------------------------------------------

function Dock:SetOffset(y)
    self.offset = y
    self:ClearAllPoints()
    if bottom() then self:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, -math.floor(y + 0.5))
    else self:SetPoint("TOP", UIParent, "TOP", 0, math.floor(y + 0.5)) end
    -- the elements fade while the panel slides
    local k = self.folded and self.folded > 0 and math.min(1, math.max(0, y / self.folded)) or 0
    self.band:SetAlpha(ns.db.panel.animations and 1 - k * k or (k < 1 and 1 or 0))
    ns.Elements:PlaceHearthButton()
end

function Dock:SetOpen(open)
    if self.open == open then return end
    self.open = open
    local from, to = self.offset, open and 0 or self.folded
    local t = 0
    self:SetScript("OnUpdate", function(_, elapsed)
        t = math.min(1, t + elapsed / SLIDE)
        local e = t * t * (3 - 2 * t)
        self:SetOffset(from + (to - from) * e)
        if t >= 1 then self:SetScript("OnUpdate", nil) end
    end)
end

function Dock:CheckHover()
    local p = ns.db.panel
    local now = GetTime()
    -- a fresh Lua error's mark is in the panel: open while it shows
    if p.pinned or ns.Elements.errOn or (bottom() and self:IsMouseOver(2, 0, 0, 0) or not bottom() and self:IsMouseOver(0, -2, 0, 0)) or ns.Elements.dragging then
        self.lastHover = now
        self:SetOpen(true)
    elseif self.open and now - self.lastHover > p.delay then
        self:SetOpen(false)
    end
end

-- Blizzard's own XP bar is replaced by ours (only faded out, the Edit Mode keeps its place). Turning the option
-- off brings it back with its mouse handling as it was.
local mouseState = {}
function Dock:HideBlizzardXP()
    local p = ns.db.panel
    local hide = p.enabled and p.xpbar and p.hideBlizzardXP
    for _, name in ipairs({ "MainStatusTrackingBarContainer", "StatusTrackingBarManager" }) do
        local f = _G[name]
        if f then
            local frames = { f, f:GetChildren() }
            if hide then
                f:SetAlpha(0)
                for _, fr in ipairs(frames) do
                    if mouseState[fr] == nil and fr.IsMouseEnabled then mouseState[fr] = fr:IsMouseEnabled() end
                    pcall(fr.EnableMouse, fr, false)
                end
            elseif self.blizzardHidden then
                f:SetAlpha(1)
                for _, fr in ipairs(frames) do
                    if mouseState[fr] ~= nil then pcall(fr.EnableMouse, fr, mouseState[fr]) end
                end
            end
        end
    end
    self.blizzardHidden = hide
end

ns.OnLogin(function() Dock:Init() end)
