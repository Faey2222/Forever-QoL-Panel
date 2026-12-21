local _, ns = ...

-- Moving our frames in the game's own Edit Mode. When it opens (Esc → Edit Mode), everything of ours that can be
-- placed gets a box in Edit Mode's look: blue, yellow when picked, the name when picked or pointed at. Dragging moves
-- it, onto the game's grid when that is shown and snapping is on. A picked box opens a small window of ours in the look
-- of the game's settings window: reset the position, open our settings.
-- Nothing of the game's Edit Mode is changed: our boxes only follow its opening and closing (script hooks, which run
-- after the game's code), so its own frames stay untouched. Our buttons open Edit Mode through a secure button laid over
-- them (M:Cover): the game's code then shows it, untainted. Opened by our code it would be tainted.
local M = {}
ns.Mover = M
M.items = {}

local function L() return ns.L end
local function editMode() return rawget(_G, "EditModeManagerFrame") end

-- Snapping ---------------------------------------------------------------------------------------------------------

-- the game's grid spacing while its grid is shown and snapping is on (UIParent units), else nil
function M.GridSize()
    local em = editMode()
    if not (M.active and em) then return end
    local ok, snap = pcall(function() return em:IsSnapEnabled() end)
    local g = rawget(em, "Grid")
    if not (ok and snap and type(g) == "table" and g.IsShown and g:IsShown()) then return end
    local size = rawget(g, "gridSpacing")
    if type(size) == "number" and size > 0 then return size end
end

-- A centre offset (UIParent units, from the screen centre) moved so that the frame's nearest edge or its centre lies on
-- a grid line (the game's grid runs out from the screen centre). Without snapping just the offset.
local function snapOffsets(cx, cy, w, h)
    local size = M.GridSize()
    if size then
        local function snap(c, half)
            local bestD
            for _, edge in ipairs({ -half, 0, half }) do
                local v = c + edge
                local d = math.floor(v / size + 0.5) * size - v
                if not bestD or math.abs(d) < math.abs(bestD) then bestD = d end
            end
            return c + bestD
        end
        cx, cy = snap(cx, w / 2), snap(cy, h / 2)
    end
    return math.floor(cx + 0.5), math.floor(cy + 0.5)
end

-- size and scale ratio of a frame in UIParent units
local function measure(f)
    local s = f:GetEffectiveScale() / UIParent:GetEffectiveScale()
    return (f:GetWidth() or 0) * s, (f:GetHeight() or 0) * s, s
end

function M.SnapCenter(f)
    local x, y = f:GetCenter()
    local ux, uy = UIParent:GetCenter()
    if not (x and ux) then return 0, 0 end
    local w, h, s = measure(f)
    return snapOffsets(x * s - ux, y * s - uy, w, h)
end

-- Dragging: the frame follows the cursor and jumps from line to line while it is dragged, so you see where it lands
local driver = CreateFrame("Frame")
local function cursor()
    local x, y = GetCursorPosition()
    local s = UIParent:GetEffectiveScale()
    local ux, uy = UIParent:GetCenter()
    return x / s - ux, y / s - uy
end

function M:StartDrag(f)
    local x, y = f:GetCenter()
    local ux, uy = UIParent:GetCenter()
    if not (x and ux) then return end
    local w, h, s = measure(f)
    local mx, my = cursor()
    local dx, dy = x * s - ux - mx, y * s - uy - my
    self.dragged = f
    driver:SetScript("OnUpdate", function()
        local cx, cy = cursor()
        cx, cy = snapOffsets(cx + dx, cy + dy, w, h)
        f:ClearAllPoints()
        f:SetPoint("CENTER", UIParent, "CENTER", cx / s, cy / s)
    end)
end

function M:StopDrag()
    driver:SetScript("OnUpdate", nil)
    self.dragged = nil
end

-- The boxes ----------------------------------------------------------------------------------------------------------

-- Edit Mode's art on a box of ours: the frame of its boxes (a nine-slice of the game's atlases, laid out as the game
-- lays out its own; the game keeps that layout to itself), in orange so ours stand apart from the game's blue ones;
-- picked, in the game's gold. Without the atlases a flat box in those colours.
local LAYOUT = {
    TopRightCorner = { atlas = "%s-NineSlice-Corner", mirrorLayout = true, x = 8, y = 8 },
    TopLeftCorner = { atlas = "%s-NineSlice-Corner", mirrorLayout = true, x = -8, y = 8 },
    BottomLeftCorner = { atlas = "%s-NineSlice-Corner", mirrorLayout = true, x = -8, y = -8 },
    BottomRightCorner = { atlas = "%s-NineSlice-Corner", mirrorLayout = true, x = 8, y = -8 },
    TopEdge = { atlas = "_%s-NineSlice-EdgeTop" },
    BottomEdge = { atlas = "_%s-NineSlice-EdgeBottom" },
    LeftEdge = { atlas = "!%s-NineSlice-EdgeLeft" },
    RightEdge = { atlas = "!%s-NineSlice-EdgeRight" },
    Center = { atlas = "%s-NineSlice-Center", x = -8, y = 8, x1 = 8, y1 = -8 },
}
M.LAYOUT = LAYOUT
local ORANGE = { 1, 0.55, 0.1 }
local HIGHLIGHT, SELECTED = "editmode-actionbar-highlight", "editmode-actionbar-selected"

local function look(f, kit)
    if f.kit == kit then return end
    f.kit = kit
    local ok = false
    if NineSliceUtil and NineSliceUtil.ApplyLayout then
        ok = pcall(NineSliceUtil.ApplyLayout, f, LAYOUT, kit)
    end
    if ok then
        -- the blue art tinted orange; the gold of a picked box stays as it is
        local tint = kit == HIGHLIGHT
        for name in pairs(LAYOUT) do
            local piece = rawget(f, name)
            if piece and piece.SetDesaturated then
                piece:SetDesaturated(tint)
                if tint then piece:SetVertexColor(ORANGE[1], ORANGE[2], ORANGE[3]) else piece:SetVertexColor(1, 1, 1) end
            end
        end
    end
    f.flat:SetShown(not ok)
    if not ok then
        if kit == SELECTED then f.flat:SetColorTexture(1, 0.82, 0, 0.3) else f.flat:SetColorTexture(ORANGE[1], ORANGE[2], ORANGE[3], 0.3) end
    end
end

local function newFrame(parent)
    local ok, f = pcall(CreateFrame, "Frame", nil, parent, "NineSliceCodeTemplate")
    if not ok or not f then f = CreateFrame("Frame", nil, parent) end
    f.flat = f:CreateTexture(nil, "BACKGROUND")
    f.flat:SetAllPoints()
    return f
end

function M:UpdateLook(it)
    local ov = it.ov
    look(ov, self.selected == it and SELECTED or HIGHLIGHT)
    ov.hover:SetShown(ov.over and true or false)
    ov.label:SetShown(self.selected == it or ov.over)
end

-- opts: id (its entry in the overview, MoverList.lua), label() its name, save(x, y) after a drop, reset() back to its first place, movable() (default: always),
-- page: the options page of its settings, hint() text in its window, drag = { start(frame), stop(frame) } to drag it
-- in a way of its own (the warnings: two boxes that move as a group)
function M:Register(frame, opts)
    local ov = newFrame(frame)
    ov:SetAllPoints()
    ov:SetFrameLevel(frame:GetFrameLevel() + 20)
    if ov.SetIgnoreParentAlpha then ov:SetIgnoreParentAlpha(true) end
    ov.hover = newFrame(ov)
    ov.hover:SetAllPoints()
    ov.hover:SetAlpha(0.4)
    look(ov.hover, HIGHLIGHT)
    for _, r in ipairs({ ov.hover:GetRegions() }) do if r.SetBlendMode then r:SetBlendMode("ADD") end end
    ov.hover:Hide()
    ov.label = ov:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    ov.label:SetPoint("CENTER")
    local it = { frame = frame, ov = ov, opts = opts }
    ov:RegisterForDrag("LeftButton")
    ov:SetScript("OnMouseDown", function() M:Select(it) end)
    ov:SetScript("OnDragStart", function()
        if not M.active then return end
        if opts.drag then opts.drag.start(frame) else M:StartDrag(frame) end
    end)
    ov:SetScript("OnDragStop", function()
        if opts.drag then opts.drag.stop(frame)
        else
            M:StopDrag()
            opts.save(M.SnapCenter(frame))
        end
        M:PlaceDialog()
    end)
    ov:SetScript("OnEnter", function(self)
        self.over = true
        M:UpdateLook(it)
        if M.selected ~= it then
            GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
            GameTooltip:SetText(opts.label())
            GameTooltip:Show()
        end
    end)
    ov:SetScript("OnLeave", function(self)
        self.over = false
        M:UpdateLook(it)
        GameTooltip:Hide()
    end)
    ov:EnableMouse(false)
    ov:Hide()
    self.items[#self.items + 1] = it
    return it
end

function M:ShowItems()
    for _, it in ipairs(self.items) do
        -- below the game's Edit Mode window (DIALOG) meanwhile, on the level of the game's own boxes; back afterwards
        if self.active and not it.strata then
            it.strata = it.frame:GetFrameStrata()
            it.frame:SetFrameStrata("MEDIUM")
        elseif not self.active and it.strata then
            it.frame:SetFrameStrata(it.strata)
            it.strata = nil
        end
        local on = self.active and it.frame:IsShown() and (not it.opts.movable or it.opts.movable())
        it.ov:SetShown(on and true or false)
        it.ov:EnableMouse(on and true or false)
        if on then
            it.ov.label:SetText(it.opts.label())
            self:UpdateLook(it)
        elseif self.selected == it then
            self:Select(nil)
        end
    end
end

-- The window of a picked box -----------------------------------------------------------------------------------------

local dlg
local function dialog()
    if dlg then return dlg end
    dlg = CreateFrame("Frame", "ForeverQoLPanelEditDialog", UIParent)
    dlg:SetSize(300, 160)
    dlg:SetFrameStrata("DIALOG")
    dlg:SetFrameLevel(200)
    dlg:SetMovable(true)
    dlg:SetClampedToScreen(true)
    dlg:EnableMouse(true)
    dlg:RegisterForDrag("LeftButton")
    dlg:SetScript("OnDragStart", dlg.StartMoving)
    dlg:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); self.moved = true end)
    -- the game's settings window has this border
    local ok, border = pcall(CreateFrame, "Frame", nil, dlg, "DialogBorderTranslucentTemplate")
    if not ok or not border then
        border = CreateFrame("Frame", nil, dlg, "BackdropTemplate")
        ns.UI.Skin(border)
    end
    border:SetAllPoints()
    dlg.border = border
    dlg.title = dlg:CreateFontString(nil, "ARTWORK", "GameFontHighlightLarge")
    dlg.title:SetPoint("TOP", 0, -15)
    local okC, close = pcall(CreateFrame, "Button", nil, dlg, "UIPanelCloseButton")
    if okC and close then
        close:SetPoint("TOPRIGHT")
        close:SetScript("OnClick", function() M:Select(nil) end)
        dlg.close = close
    end
    dlg.text = dlg:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    dlg.text:SetPoint("TOP", dlg.title, "BOTTOM", 0, -12)
    dlg.text:SetWidth(250)
    dlg.text:SetJustifyH("CENTER")
    dlg.buttons = {}
    dlg:Hide()
    return dlg
end

local function button(d, i)
    local b = d.buttons[i]
    if not b then
        b = CreateFrame("Button", nil, d, "UIPanelButtonTemplate")
        b:SetSize(220, 24)
        d.buttons[i] = b
    end
    return b
end

-- beside the picked box, on the side with more room
function M:PlaceDialog()
    local it = self.selected
    if not (dlg and dlg:IsShown() and it) or dlg.moved then return end
    local x = it.frame:GetCenter()
    local ux = UIParent:GetCenter()
    dlg:ClearAllPoints()
    if x and ux and x * (it.frame:GetEffectiveScale() / UIParent:GetEffectiveScale()) > ux then
        dlg:SetPoint("RIGHT", it.ov, "LEFT", -20, 0)
    else
        dlg:SetPoint("LEFT", it.ov, "RIGHT", 20, 0)
    end
end

function M:ShowDialog(it)
    local d = dialog()
    local o = it.opts
    d.title:SetText(o.label())
    d.text:SetText(o.hint and o.hint() or L().MOVE_DRAG_HINT)
    local list = {}
    if o.reset then
        list[#list + 1] = { L().MOVE_RESET, function()
            o.reset()
            M:ShowItems()
            M:PlaceDialog()
        end }
    end
    if o.page and ns.Options then
        list[#list + 1] = { L().MOVE_SETTINGS, function() ns.Options:OpenPage(o.page) end }
    end
    local y = -15 - 22 - 12 - (d.text:GetStringHeight() or 14) - 16
    for i, e in ipairs(list) do
        local b = button(d, i)
        b:SetText(e[1])
        b:SetScript("OnClick", e[2])
        b:ClearAllPoints()
        b:SetPoint("TOP", d, "TOP", 0, y)
        b:Show()
        y = y - 28
    end
    for i = #list + 1, #d.buttons do d.buttons[i]:Hide() end
    d:SetHeight(-y + 14)
    d.moved = false
    d:Show()
    self:PlaceDialog()
end

-- pick one of our boxes (nil: none); the game's own pick is cleared then, so only one is picked at a time
function M:Select(it, fromGame)
    local before = self.selected
    self.selected = it
    if before then self:UpdateLook(before) end
    if it then
        self:UpdateLook(it)
        GameTooltip:Hide()
        if not fromGame then
            -- the game clears its pick in its own secure code (it is made for calls like this one)
            local em = editMode()
            if em and em.ClearSelectedSystem and not InCombatLockdown() then pcall(em.ClearSelectedSystem, em) end
        end
        self:ShowDialog(it)
    elseif dlg then
        dlg:Hide()
    end
end

-- Switching ----------------------------------------------------------------------------------------------------------

-- What only shows while something happens (warnings, loot text, enemy alerts, roll windows) shows samples while Edit Mode
-- is open and it is switched on
function M:Sync()
    local d = ns.db
    local function set(mod, method, want)
        want = self.active and want and true or false
        if mod and mod[method] and (mod.moving and true or false) ~= want then mod[method](mod, want) end
    end
    set(ns.Warnings, "SetMoving", d.warnings.enabled)
    set(ns.Gameplay, "SetLootMoving", d.gameplay.enabled and d.gameplay.lootText)
    set(ns.Radar, "SetMoving", d.radar.enabled)
    set(ns.RollFrames, "SetMoving", d.rolls.enabled)
end

-- while Edit Mode is open: settings changed meanwhile take effect on the boxes and in the overview
local watch = CreateFrame("Frame")
local waited = 0
local function watching(_, dt)
    waited = waited + dt
    if waited < 0.4 or M.dragged then return end
    waited = 0
    M:Sync()
    M:ShowItems()
    if ns.MoverList and ns.MoverList.frame and ns.MoverList.frame:IsShown() then ns.MoverList:Update() end
end

-- on with the game's Edit Mode, off with it
function M:Toggle(on)
    if on == nil then on = not self.active end
    if on and InCombatLockdown() then return end
    if on and self.active then return end
    self.active = on and true or false
    if self.active then
        -- our options step aside and come back afterwards
        if ns.Options and ns.Options.frame and ns.Options.frame:IsShown() then
            self.reopenOptions = true
            ns.Options.frame:Hide()
        end
    else
        self:Select(nil)
        self:StopDrag()
    end
    self:Sync()
    self:ShowItems()
    waited = 0
    watch:SetScript("OnUpdate", self.active and watching or nil)
    if ns.MoverList then ns.Debug.Call("MoverList", ns.MoverList.Toggle, ns.MoverList, self.active) end
    if not self.active and self.reopenOptions then
        self.reopenOptions = false
        if ns.Options and ns.Options.Open then ns.Options:Open() end
    end
end

-- Opening Edit Mode from our buttons. Shown by our code, Edit Mode would be tainted (and the game's code in it would
-- break on Forever's hidden values), so a secure button lies over each of our "Edit Mode" buttons while the mouse is on
-- it (out of combat): its click shows Edit Mode in the game's secure code. The button below is only reached in combat.
local opener, target
local function makeOpener()
    if opener then return opener end
    local em = editMode()
    if not em then return end
    local ok, b = pcall(CreateFrame, "Button", "ForeverQoLPanelEditModeOpener", UIParent, "SecureHandlerClickTemplate")
    if not ok or not b or not b.SetFrameRef then return end
    b:SetFrameStrata("FULLSCREEN_DIALOG")
    b:SetFrameLevel(100)
    b:RegisterForClicks("LeftButtonUp")
    b:SetFrameRef("em", em)
    b:SetAttribute("_onclick", [=[
        local em = self:GetFrameRef("em")
        if em and not em:IsShown() then em:Show() end
    ]=])
    -- after the secure part: the wizard steps aside (the options do so when Edit Mode opens, see Toggle)
    b:HookScript("OnClick", function()
        if target then target:UnlockHighlight() end
        if ns.Wizard and ns.Wizard.frame and ns.Wizard.frame:IsShown() and ns.Wizard.Finish then ns.Wizard:Finish() end
        if not InCombatLockdown() then b:Hide() end
    end)
    b:SetScript("OnEnter", function() if target then target:LockHighlight() end end)
    b:SetScript("OnLeave", function()
        if target then target:UnlockHighlight() end
        if not InCombatLockdown() then b:Hide() end
    end)
    b:Hide()
    opener = b
    return b
end

-- lay the secure button over one of ours (in UIParent's coordinates: it must not hang on a frame of ours)
function M:Cover(btn)
    if InCombatLockdown() or self.active or not btn:IsVisible() then return end
    local b = makeOpener()
    if not b then return end
    local l, t = btn:GetLeft(), btn:GetTop()
    if not (l and t) then return end
    local s = btn:GetEffectiveScale() / UIParent:GetEffectiveScale()
    target = btn
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", l * s, t * s)
    b:SetSize(btn:GetWidth() * s, btn:GetHeight() * s)
    b:Show()
end

-- a button of ours opens Edit Mode: it gets the secure button while pointed at (once per button)
function M:CoverButton(btn)
    if btn.editModeHooked then return end
    btn.editModeHooked = true
    btn:HookScript("OnEnter", function(self) if self.opensEditMode then M:Cover(self) end end)
end

-- what our "Edit Mode" buttons call: only reached without the secure button (in combat, or without Edit Mode)
function M.OpenEdit() M:Open() end

function M:Open()
    if self.active then return end
    if InCombatLockdown() then
        print("|cffffd100" .. ns.title .. "|r: " .. L().MOVE_COMBAT)
        return
    end
    if ns.Options and ns.Options.frame and ns.Options.frame:IsShown() then ns.Options.frame:Hide() end
    local text = L().MOVE_OPEN_HINT
    if UIErrorsFrame and UIErrorsFrame.AddMessage then UIErrorsFrame:AddMessage(text, 1, 0.82, 0) end
    print("|cffffd100" .. ns.title .. "|r: " .. text)
end

ns.OnLogin(function()
    local em = editMode()
    if em and em.HookScript then
        em:HookScript("OnShow", function() ns.Debug.Call("Mover", M.Toggle, M, true) end)
        em:HookScript("OnHide", function() ns.Debug.Call("Mover", M.Toggle, M, false) end)
        if em.IsShown and em:IsShown() then M:Toggle(true) end
    end
    -- the game picks one of its own: ours lets go
    if em and type(em.SelectSystem) == "function" then
        hooksecurefunc(em, "SelectSystem", function() if M.selected then M:Select(nil, true) end end)
    end
    ns.On("PLAYER_REGEN_DISABLED", function()
        if M.active then M:Toggle(false) end
        if opener then opener:Hide() end
    end)
end)
