local _, ns = ...

-- Questing together on the game's own quest windows:
--  1. The map: the quests the group works on (the window's quests you hold) get a golden marker on their spot, so
--     the map shows what the group is after (setting mapGlow; its look: mapStyle, see QM.STYLES).
--  2. The quest log's details (the map's quest details, the details window, the classic quest log): a button "Track
--     for the group" - the leader puts the quest into the group's window for everyone (and takes it out again), the
--     others suggest it to the leader (setting logButton).
--  3. Sharing with the game's own "Share" button: the others' addon is told as well (U|id|title), so it accepts the
--     quest for them, as when it is shared from the panel (option autoAccept on their side).
-- Nothing here touches the game's own code or frames: the rings are frames of ours on the map's canvas (no mouse),
-- the button is ours, placed beside the game's buttons; their state is only read. A timer looks every half second
-- while the map or a quest window is open.
local QM = {}
ns.QuestMap = QM

local function db() return ns.db.together end
local function readable(v) if v == nil or ns.Secret(v) then return nil end return v end
local T

-- The map --------------------------------------------------------------------------------------------------------

local function mapParts()
    local w = rawget(_G, "WorldMapFrame")
    local sc = w and rawget(w, "ScrollContainer")
    local child = sc and rawget(sc, "Child")
    return w, child
end

-- where your quests stand on a map: [id] = { x, y } (0..1)
function QM.QuestSpots(mapID, ids)
    local out = {}
    local QL = C_QuestLog
    if QL and QL.GetQuestsOnMap then
        local ok, list = pcall(QL.GetQuestsOnMap, mapID)
        for _, q in ipairs(ok and type(list) == "table" and list or {}) do
            local id, x, y = readable(q.questID), readable(q.x), readable(q.y)
            if id and type(x) == "number" and type(y) == "number" then out[id] = { x, y } end
        end
    end
    -- the rest: where the quest leads next, if that is this map
    for id in pairs(ids) do
        if not out[id] and QL and QL.GetNextWaypoint then
            local ok, m, x, y = pcall(QL.GetNextWaypoint, id)
            if ok and readable(m) == mapID and type(readable(x)) == "number" and type(readable(y)) == "number" then out[id] = { x, y } end
        end
        if not out[id] and QuestPOIGetIconInfo then
            local ok, _, x, y = pcall(QuestPOIGetIconInfo, id)
            -- (the classic function answers for the map shown)
            if ok and type(readable(x)) == "number" and type(readable(y)) == "number" and x > 0 and y > 0 then out[id] = { x, y } end
        end
    end
    return out
end

-- the group's quests to mark: the window's quests you hold
function QM.GroupQuests()
    local ids = {}
    if not (T and db().enabled and T.InGroup()) then return ids end
    for id in pairs((db().state or {}).active or {}) do
        if T.mine[id] and T:Shown(id) then ids[id] = true end
    end
    return ids
end

local GOLD = { 1, 0.78, 0.25 }

-- How a quest of the group looks on the map (setting mapStyle):
--   ring   - a golden ring with a slowly pulsing glow and the group icon above (the first look)
--   waves  - rings that keep spreading out from the spot, like a sonar
--   arrow  - a golden arrow bobbing above the spot, with a small ring
--   subtle - only the group icon on a soft, still glow
QM.STYLES = { "ring", "waves", "arrow", "subtle" }

local function groupIcon(t)
    if not ns.SetAtlas(t, "qmGroup", { "socialqueuing-icon-group", "groupfinder-icon-friend" }) then
        t:SetTexture("Interface\\FriendsFrame\\UI-Toast-ChatInviteIcon")
    end
end
local function goldTex(r, layer, file, size, alpha)
    local t = r:CreateTexture(nil, layer)
    t:SetPoint("CENTER")
    t:SetSize(size, size)
    t:SetTexture(file)
    t:SetBlendMode("ADD")
    t:SetVertexColor(GOLD[1], GOLD[2], GOLD[3], alpha)
    return t
end
local function grow(t, from, to, a1, a2, dur, delay)
    local ag = t:CreateAnimationGroup()
    ag:SetLooping("REPEAT")
    local sc = ag:CreateAnimation("Scale")
    sc:SetScaleFrom(from, from)
    sc:SetScaleTo(to, to)
    sc:SetDuration(dur)
    local al = ag:CreateAnimation("Alpha")
    al:SetFromAlpha(a1)
    al:SetToAlpha(a2)
    al:SetDuration(dur)
    if delay then sc:SetStartDelay(delay); al:SetStartDelay(delay) end
    return ag
end

-- a marker in a style: a frame (no mouse) with r.anims (played while animations are on)
function QM.NewMarker(parent, style)
    local r = CreateFrame("Frame", nil, parent)
    r:SetSize(64, 64)
    r:EnableMouse(false)
    r.style, r.anims = style, {}
    local icon = r:CreateTexture(nil, "OVERLAY")
    icon:SetSize(18, 18)
    groupIcon(icon)
    if style == "waves" then
        local dot = goldTex(r, "ARTWORK", "Interface\\Cooldown\\ping4", 22, 1)
        for i = 1, 3 do
            local w = goldTex(r, "BACKGROUND", "Interface\\Cooldown\\ping4", 64, 0.9)
            r.anims[#r.anims + 1] = grow(w, 0.25, 1.6, 0.95, 0, 2.1, (i - 1) * 0.7)
        end
        icon:SetPoint("BOTTOM", dot, "TOP", 0, 2)
    elseif style == "arrow" then
        local ring = goldTex(r, "ARTWORK", "Interface\\Cooldown\\ping4", 30, 0.8)
        local arrow = r:CreateTexture(nil, "OVERLAY")
        arrow:SetSize(26, 26)
        arrow:SetPoint("BOTTOM", ring, "TOP", 0, 2)
        arrow:SetTexture("Interface\\Buttons\\UI-MicroStream-Yellow")
        local ag = arrow:CreateAnimationGroup()
        ag:SetLooping("BOUNCE")
        local tr = ag:CreateAnimation("Translation")
        tr:SetOffset(0, 9)
        tr:SetDuration(0.55)
        if tr.SetSmoothing then tr:SetSmoothing("IN_OUT") end
        r.anims[1] = ag
        icon:SetPoint("BOTTOM", arrow, "TOP", 0, 0)
    elseif style == "subtle" then
        goldTex(r, "BACKGROUND", "Interface\\Cooldown\\ping4", 34, 0.55)
        icon:SetSize(16, 16)
        icon:SetPoint("CENTER")
    else
        local glow = goldTex(r, "BACKGROUND", "Interface\\Cooldown\\ping4", 64, 0.9)
        local ring = r:CreateTexture(nil, "ARTWORK")
        ring:SetPoint("CENTER")
        ring:SetSize(44, 44)
        if not ns.SetAtlas(ring, "qmRing", { "UI-QuestPoiCampaign-OuterGlow", "UI-QuestPoi-OuterGlow", "QuestPOI-OuterGlow" }) then
            ring:SetTexture("Interface\\Minimap\\Ping\\ping5")
        end
        ring:SetBlendMode("ADD")
        ring:SetVertexColor(GOLD[1], GOLD[2], GOLD[3], 0.8)
        icon:SetPoint("BOTTOM", r, "CENTER", 0, 14)
        r.anims[1] = grow(glow, 0.7, 1.25, 0.95, 0.15, 1.6)
    end
    return r
end

-- plays or stops a marker's animations
function QM.Animate(r, on)
    for _, ag in ipairs(r.anims) do
        if on then if not ag:IsPlaying() then ag:Play() end else ag:Stop() end
    end
end

function QM.Style()
    local st = db().mapStyle
    for _, k in ipairs(QM.STYLES) do if k == st then return st end end
    return "ring"
end

function QM:Overlay(child)
    if self.overlay and self.overlay:GetParent() == child then return self.overlay end
    local o = CreateFrame("Frame", "ForeverQoLPanelQuestMapGlow", child)
    o:SetAllPoints(child)
    o:EnableMouse(false)
    o.rings = {}
    self.overlay = o
    return o
end

function QM:UpdateMap()
    local w, child = mapParts()
    if not (w and child and w:IsShown()) then return end
    local ids = (db().mapGlow ~= false) and QM.GroupQuests() or {}
    -- a quest's details open: the map shows only that quest, so only its ring stays
    local shown = QM.DetailQuest()
    if shown then ids = ids[shown] and { [shown] = true } or {} end
    local o = self.overlay
    if not next(ids) then
        if o then o:Hide() end
        self.mapSig = nil
        return
    end
    local mapID = w.GetMapID and readable(w:GetMapID())
    if not mapID then return end
    o = self:Overlay(child)
    -- above the map's own layers (its tiles and pins are frames on the canvas with their own levels): the rings are
    -- see-through and take no mouse, so the pins below stay usable
    local top = child:GetFrameLevel() or 1
    for _, c in ipairs({ child:GetChildren() }) do
        if c ~= o and c.GetFrameLevel then top = math.max(top, c:GetFrameLevel() or 0) end
    end
    o:SetFrameStrata(child:GetFrameStrata() or "HIGH")
    o:SetFrameLevel(math.min(9000, top + 5))
    local s = child.GetScale and readable(child:GetScale()) or 1
    local cw, ch = readable(child:GetWidth()), readable(child:GetHeight())
    if not (cw and ch and s and s > 0) then return end
    local spots = QM.QuestSpots(mapID, ids)
    local n = 0
    local anim = ns.db.panel.animations ~= false
    local style = QM.Style()
    -- another style chosen: the markers are made anew
    if o.style ~= style then
        for _, r in ipairs(o.rings) do QM.Animate(r, false); r:Hide() end
        o.rings, o.style = {}, style
    end
    for id in pairs(ids) do
        local p = spots[id]
        if p then
            n = n + 1
            local r = o.rings[n] or QM.NewMarker(o, style)
            o.rings[n] = r
            -- the same size at every zoom: the canvas scales, the ring the other way
            local k = 1 / s
            r:SetScale(k)
            r:ClearAllPoints()
            r:SetPoint("CENTER", o, "TOPLEFT", p[1] * cw * s, -p[2] * ch * s)
            r.id = id
            r:Show()
            QM.Animate(r, anim)
        end
    end
    for i = n + 1, #o.rings do QM.Animate(o.rings[i], false); o.rings[i]:Hide() end
    o:Show()
    local r1 = o.rings[1]
    ns.Debug.Set("questMapGlow", { map = mapID, level = o:GetFrameLevel(), strata = o:GetFrameStrata(), scale = s, w = cw, h = ch,
        ring = r1 and r1:IsVisible() and table.concat({ r1:GetCenter() }, ", ") or "none", wanted = (function() local c = 0 for _ in pairs(ids) do c = c + 1 end return c end)(), shown = n })
end

-- the quest whose details the map shows (nil: the list or the map alone)
function QM.DetailQuest()
    local f = QM.found.map
    if not (f and f.share and f.share:IsVisible()) then return nil end
    local qmf = rawget(_G, "QuestMapFrame")
    local details = qmf and rawget(qmf, "DetailsFrame")
    local id = details and readable(rawget(details, "questID"))
    if not id and C_QuestLog and C_QuestLog.GetSelectedQuest then id = readable(C_QuestLog.GetSelectedQuest()) end
    return id and id > 0 and id or nil
end

-- The quest log's button --------------------------------------------------------------------------------------------

-- The game's own buttons of a quest window, found by what they say ("Share", "Back"): Forever's quest details do not
-- carry the names of other clients. Looked for below root (a few levels deep), remembered while they are shown.
local function texts(...)
    local out = {}
    for i = 1, select("#", ...) do
        local v = select(i, ...)
        if type(v) == "string" and v ~= "" then out[v] = true end
    end
    return out
end
local SHARE_TEXTS, BACK_TEXTS
local function findButtons(root)
    SHARE_TEXTS = SHARE_TEXTS or texts(rawget(_G, "SHARE_QUEST_ABBREV"), rawget(_G, "SHARE_QUEST"), "Share", "Teilen")
    BACK_TEXTS = BACK_TEXTS or texts(rawget(_G, "BACK"), "Back", "Zurück")
    local found = {}
    local function walk(f, depth)
        if depth > 6 or (found.share and found.back) then return end
        for _, c in ipairs({ f:GetChildren() }) do
            if c.GetObjectType and c:GetObjectType() == "Button" and c.GetText and c:IsShown() then
                local t = readable(c:GetText())
                if t and SHARE_TEXTS[t] and not found.share then found.share = c end
                if t and BACK_TEXTS[t] and not found.back then found.back = c end
            end
            walk(c, depth + 1)
        end
    end
    pcall(walk, root, 0)
    return found
end

-- the quest windows of this client: the frame, the quest it shows, the game's buttons ours goes beside
QM.found = {}
local function questWindows()
    local out = {}
    local function add(key, root, id)
        if not (root and root.IsShown) then return end
        local f = QM.found[key]
        if root:IsShown() and not (f and f.share and f.share:IsVisible()) then
            f = findButtons(root)
            QM.found[key] = f
        end
        f = f or {}
        out[#out + 1] = { key = key, frame = root, id = id, share = f.share, back = f.back }
    end
    local qmf = rawget(_G, "QuestMapFrame")
    local details = qmf and rawget(qmf, "DetailsFrame")
    add("map", qmf, function()
        local id = details and readable(rawget(details, "questID"))
        if not id and C_QuestLog and C_QuestLog.GetSelectedQuest then id = readable(C_QuestLog.GetSelectedQuest()) end
        return id and id > 0 and id or nil
    end)
    local popup = rawget(_G, "QuestLogPopupDetailFrame")
    add("popup", popup, function() return popup and readable(rawget(popup, "questID")) end)
    local ql = rawget(_G, "QuestLogFrame")
    add("classic", ql, function()
        local i = GetQuestLogSelection and readable(GetQuestLogSelection())
        if not (i and i > 0 and GetQuestLogTitle) then return nil end
        return readable(select(8, GetQuestLogTitle(i)))
    end)
    return out
end

-- what the button says for a quest: "track" (leader), "untrack" (leader, in the window), "suggest", "suggested",
-- "tracked" (in the window, not the leader) - or nil (no button)
function QM.ButtonState(id)
    if not (T and id and db().enabled and db().logButton ~= false and T.InGroup() and T.mine[id]) then return nil end
    local shown = (db().state or {}).active and db().state.active[id] and T:Shown(id)
    if T.Leader() then return shown and "untrack" or "track" end
    if shown then return "tracked" end
    return T.suggested[id] and "suggested" or "suggest"
end

local LABEL = { track = "QL_TRACK", untrack = "QL_UNTRACK", suggest = "QL_SUGGEST", suggested = "QL_SUGGESTED", tracked = "QL_TRACKED" }

function QM:Button(w)
    self.buttons = self.buttons or {}
    local b = self.buttons[w.key]
    if b then return b end
    b = CreateFrame("Button", "ForeverQoLPanelTrackButton_" .. w.key, w.share and w.share:GetParent() or w.frame, "UIPanelButtonTemplate")
    b:SetHeight(22)
    b.icon = b:CreateTexture(nil, "OVERLAY")
    b.icon:SetSize(14, 14)
    b.icon:SetPoint("LEFT", 8, 0)
    if not ns.SetAtlas(b.icon, "qmGroup", { "socialqueuing-icon-group", "groupfinder-icon-friend" }) then
        b.icon:SetTexture("Interface\\FriendsFrame\\UI-Toast-ChatInviteIcon")
    end
    b:SetScript("OnClick", function(s)
        local id, st = s.questID, s.state
        if not id then return end
        if st == "track" then T:Pick(id)
        elseif st == "untrack" then T:Hide(id)
        elseif st == "suggest" then T:Suggest(id) end
        QM:UpdateButtons()
    end)
    b:SetScript("OnEnter", function(s)
        GameTooltip:SetOwner(s, "ANCHOR_TOP")
        GameTooltip:SetText(ns.L[LABEL[s.state] or "QL_TRACK"], 1, 1, 1)
        GameTooltip:AddLine(ns.L["QL_" .. (s.state or "track"):upper() .. "_TIP"] or "", 1, 0.82, 0, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    self.buttons[w.key] = b
    return b
end

-- "Share for the group": shares the quest like the panel does - group members with the addon accept it at once
-- (their option) and the group's window learns of it. Only where the game lets the quest be shared.
function QM.CanShare(id)
    if not (T and id and db().enabled and db().logButton ~= false and db().shareButton ~= false and T.InGroup() and T.mine[id]) then return false end
    return T.Pushable(id) and true or false
end

function QM:ShareButton(w)
    self.shareButtons = self.shareButtons or {}
    local b = self.shareButtons[w.key]
    if b then return b end
    b = CreateFrame("Button", "ForeverQoLPanelShareButton_" .. w.key, w.share and w.share:GetParent() or w.frame, "UIPanelButtonTemplate")
    b:SetHeight(22)
    b.icon = b:CreateTexture(nil, "OVERLAY")
    b.icon:SetSize(14, 14)
    b.icon:SetPoint("LEFT", 8, 0)
    if not ns.SetAtlas(b.icon, "qmGroup", { "socialqueuing-icon-group", "groupfinder-icon-friend" }) then
        b.icon:SetTexture("Interface\\FriendsFrame\\UI-Toast-ChatInviteIcon")
    end
    b:SetScript("OnClick", function(s)
        if s.questID then T.Share(s.questID) end
    end)
    b:SetScript("OnEnter", function(s)
        GameTooltip:SetOwner(s, "ANCHOR_TOP")
        GameTooltip:SetText(ns.L.QL_SHARE, 1, 1, 1)
        GameTooltip:AddLine(ns.L.QL_SHARE_TIP, 1, 0.82, 0, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    self.shareButtons[w.key] = b
    return b
end

-- the share button right of `after` (the track button or "Back"), in the room up to the details' right edge
local function placeShare(sb, w, after, room)
    sb:SetText(ns.L.QL_SHARE)
    local fs = sb:GetFontString()
    local want = (fs and fs:GetStringWidth() or 100) + 40
    if room and want > room then
        sb:SetText(ns.L.QL_SHARE_SHORT)
        want = (fs and fs:GetStringWidth() or 60) + 40
    end
    if fs then fs:SetWidth(0) end
    sb:SetWidth(math.max(80, want))
    sb:ClearAllPoints()
    if after then
        sb:SetHeight(after:GetHeight() or 22)
        sb:SetPoint("LEFT", after, "RIGHT", 8, 0)
    else
        sb:SetPoint("BOTTOM", w.share, "TOP", 0, 4)
    end
    sb:SetFrameLevel((w.share:GetFrameLevel() or 1) + 2)
    sb:Show()
    return sb:GetWidth()
end

function QM:UpdateButtons()
    local seen = {}
    for _, w in ipairs(questWindows()) do
        local b = self.buttons and self.buttons[w.key]
        -- only while the quest's details are shown (their "Share" button is there)
        local open = w.frame:IsShown() and w.share and w.share:IsVisible()
        local id = open and w.id() or nil
        local st = id and QM.ButtonState(id)
        if st then
            b = self:Button(w)
            b.questID, b.state = id, st
            b:SetText(ns.L[LABEL[st]])
            local fs = b:GetFontString()
            -- as wide as its text, but never past the details' right edge (the game's buttons at the bottom stand
            -- centred under it: their right end mirrors "Back"'s left one around "Share")
            local want = math.max(120, (fs and fs:GetStringWidth() or 100) + 40)
            local room
            local bl, br, sc = w.back and w.back:GetLeft(), w.back and w.back:GetRight(), w.share:GetCenter()
            if bl and br and sc then room = (2 * sc - bl) - br - 8 end
            local sharing = QM.CanShare(id)
            local sb = sharing and self:ShareButton(w)
            if sb then
                -- both buttons side by side: the long labels if both fit, else both short ("Track" / "Share"),
                -- at last both cut to half the room each - never one long and one cut
                local function width(btn, text)
                    btn:SetText(text)
                    local f2 = btn:GetFontString()
                    if f2 then f2:SetWidth(0); f2:SetWordWrap(false) end
                    return (f2 and f2:GetStringWidth() or 80) + 40
                end
                local w1, w2 = width(b, ns.L[LABEL[st]]), width(sb, ns.L.QL_SHARE)
                if room and w1 + w2 + 8 > room then
                    w1, w2 = width(b, ns.L[LABEL[st] .. "_SHORT"]), width(sb, ns.L.QL_SHARE_SHORT)
                    if w1 + w2 + 8 > room then
                        w1 = math.floor((room - 8) / 2); w2 = w1
                        for _, x in ipairs({ b, sb }) do
                            local f2 = x:GetFontString()
                            if f2 then f2:SetWidth(w1 - 24) end
                        end
                    end
                end
                want = w1
                sb:SetWidth(w2)
            elseif room and room > 60 and want > room then
                want = room
                if fs then fs:SetWidth(room - 24); fs:SetWordWrap(false) end
            elseif fs then
                fs:SetWidth(0)
            end
            if sb then want = math.max(want, 60) end
            b:SetWidth(want)
            b:SetEnabled(st == "track" or st == "untrack" or st == "suggest")
            b:ClearAllPoints()
            -- in the details' header, right of the game's "Back"; else above the game's "Share"
            if w.back and w.back:IsVisible() then
                b:SetHeight(w.back:GetHeight() or 22)
                b:SetPoint("LEFT", w.back, "RIGHT", 8, 0)
            else
                b:SetPoint("BOTTOM", w.share, "TOP", 0, 4)
            end
            b:SetFrameLevel((w.share:GetFrameLevel() or 1) + 2)
            b:Show()
            if sb then
                sb.questID = id
                sb:ClearAllPoints()
                if w.back and w.back:IsVisible() then
                    sb:SetHeight(b:GetHeight() or 22)
                    sb:SetPoint("LEFT", b, "RIGHT", 8, 0)
                else
                    sb:SetPoint("LEFT", b, "RIGHT", 4, 0)
                end
                sb:SetFrameLevel((w.share:GetFrameLevel() or 1) + 2)
                sb:Show()
            elseif self.shareButtons and self.shareButtons[w.key] then
                self.shareButtons[w.key]:Hide()
            end
        else
            if b then b:Hide() end
            -- no track button (the quest is not for the window): sharing still offered, right of "Back"
            local sb = self.shareButtons and self.shareButtons[w.key]
            if id and QM.CanShare(id) then
                sb = self:ShareButton(w)
                sb.questID = id
                local bl, br, sc = w.back and w.back:GetLeft(), w.back and w.back:GetRight(), w.share:GetCenter()
                local room = (bl and br and sc) and ((2 * sc - bl) - br - 8) or nil
                placeShare(sb, w, w.back and w.back:IsVisible() and w.back or nil, room)
            elseif sb then
                sb:Hide()
            end
        end
        seen[#seen + 1] = ("%s shown=%s share=%s back=%s id=%s state=%s"):format(w.key, tostring(w.frame:IsShown()),
            tostring(w.share and (w.share:GetName() or w.share.GetParentKey and w.share:GetParentKey() or "?")),
            tostring(w.back and (w.back:GetName() or w.back.GetParentKey and w.back:GetParentKey() or "?")), tostring(id), tostring(st))
    end
    -- the last look with a quest window open is kept (closing the map must not wipe it)
    if self.anyOpen then ns.Debug.Set("questLogButton", seen) end
end

-- Sharing with the game's own button -------------------------------------------------------------------------------

-- the quest the quest log has selected
local function selectedQuest()
    local QL = C_QuestLog
    local id = QL and QL.GetSelectedQuest and readable(QL.GetSelectedQuest())
    if id and id > 0 then return id end
    local i = GetQuestLogSelection and readable(GetQuestLogSelection())
    if i and i > 0 and GetQuestLogTitle then return readable(select(8, GetQuestLogTitle(i))) end
end

-- the game's "Share" was used (not ours: T.Share tells the group itself)
function QM:Pushed()
    if not (T and db().enabled and T.InGroup()) or T.sharing then return end
    local id = selectedQuest()
    if not id or not T.mine[id] then return end
    self.told = self.told or {}
    if GetTime() - (self.told[id] or -10) < 3 then return end
    self.told[id] = GetTime()
    T.lastShare = { id = id, at = GetTime() }
    ns.Comm:SendGroup("U", id, T.mine[id].title or "")
    ns.Debug.Set("questLogShare", id)
end

-- The timer ------------------------------------------------------------------------------------------------------

function QM:Tick()
    local w = mapParts()
    local mapOpen = w and w:IsShown()
    local any = mapOpen
    for _, q in ipairs(questWindows()) do if q.frame:IsShown() then any = true end end
    self.anyOpen = any
    if mapOpen then self:UpdateMap() elseif self.overlay then self.overlay:Hide() end
    if any or self.buttons then self:UpdateButtons() end
end

ns.OnLogin(function()
    T = ns.Together
    local driver = CreateFrame("Frame")
    local acc = 0
    driver:SetScript("OnUpdate", function(_, e)
        acc = acc + e
        if acc < 0.5 then return end
        acc = 0
        ns.Debug.Call("QuestMap", QM.Tick, QM)
    end)
    QM.driver = driver
    -- a hook runs after the game's function, in our own code: the game's sharing itself stays untouched
    if QuestLogPushQuest then hooksecurefunc("QuestLogPushQuest", function() ns.Debug.Call("QuestMap", QM.Pushed, QM) end) end
end)
