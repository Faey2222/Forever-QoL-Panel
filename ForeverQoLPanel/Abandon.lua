local _, ns = ...

-- Abandoning quests for the group (part of questing together):
--  * The group leader abandons a quest in the game (the quest log's own "Abandon"): the members using this addon learn
--    of it (W|id|title; setting abandonSend).
--  * A member who holds that quest abandons it too (setting abandonFollow): "ask" (default) with a window that recommends it and a button that abandons it, "auto" at once (not in a fight: after it),
--    "off" not at all. Should the game not let the
--    addon abandon it by itself (still in the log a moment later, or blocked), the window offers it instead: a click on
--    its button is the player's own.
local A = {}
ns.Abandon = A

local L = setmetatable({}, { __index = function(_, k) return ns.L[k] end })
local function db() return ns.db.together end
local function readable(v) if v == nil or ns.Secret(v) then return nil end return v end
local function T() return ns.Together end

-- the quest's place in your quest log (nil: not in it)
function A.Index(id)
    if not id then return nil end
    local QL = C_QuestLog
    if QL and QL.GetLogIndexForQuestID then
        local i = readable(QL.GetLogIndexForQuestID(id))
        return i and i > 0 and i or nil
    end
    if GetQuestLogIndexByID then
        local i = readable(GetQuestLogIndexByID(id))
        return i and i > 0 and i or nil
    end
end

local function inCombat() return InCombatLockdown and InCombatLockdown() and true or false end

-- The leader's side ---------------------------------------------------------------------------------------------------

-- the quest the game is about to abandon (noted when the game asks "Abandon ...?")
function A.Noted()
    local QL = C_QuestLog
    if QL and QL.GetAbandonQuest then
        local id = readable(QL.GetAbandonQuest())
        if id and id > 0 then return id end
    end
    -- older quest logs: only its name
    local name = GetAbandonQuestName and readable(GetAbandonQuestName())
    if name and T() then
        for id, q in pairs(T().mine) do if q.title == name then return id end end
    end
end

A.sentAt = {}

-- the game abandoned a quest: the leader's own abandoning goes to the group (not what the addon abandons itself)
function A:Abandoned()
    local id = self.noted
    self.noted = nil
    if self.busy or not id then return end
    local t = T()
    if not (t and db().enabled and db().abandonSend ~= false and t.InGroup() and t.Leader()) then return end
    -- (the game's two ways of abandoning may both report it)
    if (self.sentAt[id] or 0) > GetTime() - 2 then return end
    self.sentAt[id] = GetTime()
    local title = (t.mine[id] and t.mine[id].title) or self.title or ""
    if not t.testing then ns.Comm:SendGroup("W", id, title) end
    print("|cffffd100" .. ns.title .. "|r: " .. L.QA_SENT:format(title ~= "" and title or ("#" .. id)))
    ns.Debug.Set("questAbandon", { at = date("%H:%M:%S"), sent = id })
end

-- The members' side ---------------------------------------------------------------------------------------------------

A.queue = {}         -- quests the window offers: { { id, title, from }, ... }
A.later = {}         -- quests to abandon after the fight: [id] = { title, from }

-- abandons a quest of your log; true when the game took it
function A.Do(id)
    local i = A.Index(id)
    if not i then return true end
    local QL = C_QuestLog
    A.busy = true
    local ok
    if QL and QL.SetSelectedQuest and QL.SetAbandonQuest and QL.AbandonQuest then
        local prev = QL.GetSelectedQuest and readable(QL.GetSelectedQuest())
        ok = pcall(function()
            QL.SetSelectedQuest(id)
            QL.SetAbandonQuest()
            QL.AbandonQuest()
        end)
        if prev and prev ~= id then pcall(QL.SetSelectedQuest, prev) end
    elseif SelectQuestLogEntry and SetAbandonQuest and AbandonQuest then
        local prev = GetQuestLogSelection and readable(GetQuestLogSelection())
        ok = pcall(function()
            SelectQuestLogEntry(i)
            SetAbandonQuest()
            AbandonQuest()
        end)
        if prev and prev > 0 and prev ~= i then pcall(SelectQuestLogEntry, prev) end
    end
    A.busy = false
    ns.Debug.Set("questAbandon", { at = date("%H:%M:%S"), did = id, ok = ok and true or false })
    return ok and true or false
end

-- the leader abandoned a quest (W|id|title)
function A:OnAbandon(sender, id, title)
    local t = T()
    if not (t and db().enabled and t.FromLeader(sender)) then return end
    local mode = db().abandonFollow or "ask"
    if mode == "off" or not A.Index(id) then return end
    title = (t.mine[id] and t.mine[id].title) or (title ~= "" and title) or ("#" .. id)
    if mode == "auto" and not self.blocked then
        if inCombat() then
            self.later[id] = { title = title, from = sender }
            return
        end
        self:Auto(id, title, sender)
    else
        self:Offer(id, title, sender)
    end
end

-- abandoned at once; still in the log a moment later (the game would not): the window offers it
function A:Auto(id, title, from)
    local ok = self.Do(id)
    local function check()
        if A.Index(id) then
            A:Offer(id, title, from)
        else
            print("|cffffd100" .. ns.title .. "|r: " .. L.QA_DONE:format(title, from or "?"))
        end
    end
    if not ok then return self:Offer(id, title, from) end
    if C_Timer and not T().testing then C_Timer.After(1, check) else check() end
end

-- after the fight: what the leader abandoned meanwhile
function A:AfterCombat()
    local list = self.later
    self.later = {}
    for id, e in pairs(list) do
        if A.Index(id) then
            if self.blocked or (db().abandonFollow or "ask") ~= "auto" then self:Offer(id, e.title, e.from)
            else self:Auto(id, e.title, e.from) end
        end
    end
end

-- the game would not let the addon abandon: from now on the window asks
function A:Blocked(addon, fn)
    if addon ~= ns.name or not self.busy and not tostring(fn or ""):find("AbandonQuest") then return end
    self.blocked = true
end

function A:Offer(id, title, from)
    for _, e in ipairs(self.queue) do if e.id == id then return self:Window() end end
    self.queue[#self.queue + 1] = { id = id, title = title, from = from }
    self:Window()
end

-- The window (the panel's look, like the one for ignored loot) -------------------------------------------------------

function A:Frame()
    if self.win then return self.win end
    local LO = ns.LootOpt
    local f = LO.Dialog("ForeverQoLPanelQuestAbandon", 380, 178)
    f.label = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.label:SetPoint("TOPLEFT", 22, -46)
    f.label:SetPoint("RIGHT", -22, 0)
    f.label:SetJustifyH("LEFT")
    f.count = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.count:SetPoint("TOPRIGHT", -24, -20)
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(28, 28)
    f.icon:SetPoint("TOPLEFT", f.label, "BOTTOMLEFT", 0, -10)
    f.icon:SetTexture("Interface\\GossipFrame\\AvailableQuestIcon")
    f.quest = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.quest:SetPoint("LEFT", f.icon, "RIGHT", 8, 0)
    f.quest:SetPoint("RIGHT", -22, 0)
    f.quest:SetJustifyH("LEFT")
    f.quest:SetWordWrap(false)
    f.abandon = LO.Button(f, 140, L.QA_DO, "primary")
    f.abandon:SetPoint("BOTTOMRIGHT", -20, 16)
    f.keep = LO.Button(f, 110, L.QA_KEEP)
    f.keep:SetPoint("RIGHT", f.abandon, "LEFT", -6, 0)
    f.abandon:SetScript("OnClick", function()
        local e = table.remove(A.queue, 1)
        if e then
            A.Do(e.id)
            print("|cffffd100" .. ns.title .. "|r: " .. L.QA_DONE:format(e.title, e.from or "?"))
        end
        A:Window()
    end)
    f.keep:SetScript("OnClick", function() table.remove(A.queue, 1); A:Window() end)
    -- closed: nothing abandoned, the offers are dropped
    f:HookScript("OnHide", function() if not A.redrawing then for i = #A.queue, 1, -1 do A.queue[i] = nil end end end)
    self.win = f
    return f
end

function A:Window()
    -- quests gone from the log meanwhile (abandoned or turned in by hand): no longer offered
    for i = #self.queue, 1, -1 do if not A.Index(self.queue[i].id) then table.remove(self.queue, i) end end
    local f = self.win
    if #self.queue == 0 then
        if f then self.redrawing = true; f:Hide(); self.redrawing = false end
        return
    end
    f = self:Frame()
    local e = self.queue[1]
    f:Skin()
    f.title:SetText(L.QA_TITLE)
    f.label:SetText(L.QA_LABEL:format(e.from or "?"))
    f.count:SetText(#self.queue > 1 and ("1 / " .. #self.queue) or "")
    local t = T()
    f.quest:SetText(t and t.ColoredTitle and t.ColoredTitle(e.id, e.title) or e.title)
    f:Show()
end

ns.OnLogin(function()
    -- the game's own abandoning: the quest noted when it asks, the group told when it is done
    local function note() A.noted = A.Noted() or A.noted; local t = T(); A.title = A.noted and t and t.mine[A.noted] and t.mine[A.noted].title end
    local function done() ns.Debug.Call("Abandon", A.Abandoned, A) end
    local QL = C_QuestLog
    if QL and QL.SetAbandonQuest then hooksecurefunc(QL, "SetAbandonQuest", note) end
    if QL and QL.AbandonQuest then hooksecurefunc(QL, "AbandonQuest", done) end
    if rawget(_G, "SetAbandonQuest") and rawget(_G, "SetAbandonQuest") ~= (QL and QL.SetAbandonQuest) then hooksecurefunc("SetAbandonQuest", note) end
    if rawget(_G, "AbandonQuest") and rawget(_G, "AbandonQuest") ~= (QL and QL.AbandonQuest) then hooksecurefunc("AbandonQuest", done) end
    ns.On("PLAYER_REGEN_ENABLED", function() if next(A.later) then ns.Debug.Call("Abandon", A.AfterCombat, A) end end)
    ns.On("ADDON_ACTION_BLOCKED", function(_, addon, fn) A:Blocked(addon, fn) end)
    if ns.Comm then
        ns.Comm:On("W", function(f, _, sender)
            local id = tonumber(f[1])
            if id then ns.Debug.Call("Abandon", A.OnAbandon, A, sender, id, f[2] or "") end
        end)
    end
end)
