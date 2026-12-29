local _, ns = ...

-- Questing together: in a group, the members using this addon tell each other their quests and progress over our
-- channel (Comm.lua, group only). From that:
--  1. quests you have and another member lacks: the panel element shows them, its menu shares them (the ones the
--     game lets you share; the others are listed greyed);
--  2. the quests the group is working on: a quest becomes active when, while grouped, someone holding it makes
--     progress on it and at least two members hold it. It stays until everyone holding it has finished it (so half
--     done quests are not forgotten), then folds away. Quests nobody moved on never show. The group leader can hide
--     a quest for everyone. A movable window (lock to fix it) lists them with every member's progress.
-- Messages: Q|id|done|progress (progress "3/8,0/1"), R|id (gone from the log), Y (send me your quests), H|id (hidden
-- by the leader), P|id (picked by the leader: shown for everyone), A|ids (the leader's active quests, to new members),
-- U|id|title (I am sharing this quest with you: accept it), N|id (the game refused me the quest you shared),
-- D|id (I turned in this quest you reported already), T|id (I just turned this quest in), K|id (the leader confirmed
-- that not all turned it in), B|id:done:progress;... (several quests at once), O|ids (the leader's order of the
-- active quests: the first is the one the group plays now).
local T = {}
ns.Together = T

local function db() return ns.db.together end
local function readable(v) if v == nil or ns.Secret(v) then return nil end return v end
-- your first name only (on Forever UnitName also gives the last name, as a second value)
local function me() return (UnitName("player")) end

T.members = {}   -- name -> { quests = { [id] = { done, prog } }, at }
T.mine = {}      -- [id] = { done, prog, title }

local function state()
    local d = db()
    d.state = d.state or { active = {}, hidden = {}, finished = {} }
    return d.state
end

-- The order of the active quests, set by the leader (arrow in the window): the first is the quest the group plays
-- now. Quests not in the order (yet) come after the ordered ones, by id.
function T.Order()
    local st = state()
    st.order = st.order or {}
    return st.order
end

-- the shown active quests, in the leader's order
function T:Ordered(ids)
    local rank = {}
    for i, id in ipairs(T.Order()) do rank[id] = i end
    table.sort(ids, function(a, b)
        local ra, rb = rank[a] or (100000 + a), rank[b] or (100000 + b)
        return ra < rb
    end)
    return ids
end

function T.InGroup() return T.testing or (IsInGroup and IsInGroup()) or (IsInRaid and IsInRaid()) or false end

-- you lead the group (in the test you do)
function T.Leader() return T.testing or (UnitIsGroupLeader and readable(UnitIsGroupLeader("player"))) and true or false end

-- the members of the group by name: { name = unit }
function T.Roster()
    local out = {}
    if T.testing then out[T.TEST_NAME] = "test" end
    if IsInRaid and IsInRaid() then
        for i = 1, (GetNumGroupMembers and GetNumGroupMembers() or 0) do
            local u = "raid" .. i
            local n = readable(UnitName(u))
            if n and n ~= me() and not (UnitIsUnit and readable(UnitIsUnit(u, "player"))) then out[n] = u end
        end
    elseif IsInGroup and IsInGroup() then
        for i = 1, 4 do
            local u = "party" .. i
            local n = readable(UnitName(u))
            -- never yourself (Forever may answer for a token with your own first or last name)
            local self = UnitIsUnit and readable(UnitIsUnit(u, "player"))
            if n and n ~= me() and not self then out[n] = u end
        end
    end
    return out
end

-- a message from the group leader (only the leader may hide or pick quests for everyone)
local function fromLeader(sender)
    local unit = T.Roster()[sender]
    return unit and UnitIsGroupLeader and readable(UnitIsGroupLeader(unit)) and true or false
end
T.FromLeader = fromLeader

-- the quests shown in the window, in the leader's order
function T:ActiveOrdered()
    local ids = {}
    for id in pairs(state().active) do if self:Shown(id) then ids[#ids + 1] = id end end
    return self:Ordered(ids)
end

-- the leader moves a quest one place up; the order goes to the group
function T:MoveUp(id)
    if not self.Leader() then return end
    local ids = self:ActiveOrdered()
    for i, q in ipairs(ids) do
        if q == id and i > 1 then ids[i], ids[i - 1] = ids[i - 1], ids[i] break end
    end
    state().order = ids
    if not self.testing then ns.Comm:SendGroup("O", table.concat(ids, ",")) end
    self:Changed()
end

function T:OnOrder(sender, list)
    if not fromLeader(sender) then return end
    local ids = {}
    for v in tostring(list or ""):gmatch("%d+") do ids[#ids + 1] = tonumber(v) end
    state().order = ids
    self:Changed()
end


-- your quest log: [id] = { done, prog, title }
local function progressOf(id)
    local parts = {}
    local objs = C_QuestLog and C_QuestLog.GetQuestObjectives and C_QuestLog.GetQuestObjectives(id)
    for _, o in ipairs(type(objs) == "table" and objs or {}) do
        local have, need = readable(o.numFulfilled), readable(o.numRequired)
        if type(have) ~= "number" or type(need) ~= "number" or need <= 0 then
            have, need = o.finished and 1 or 0, 1
        end
        parts[#parts + 1] = have .. "/" .. need
    end
    return table.concat(parts, ",")
end

function T.Scan()
    local out = {}
    local QL = C_QuestLog
    if not (QL and QL.GetNumQuestLogEntries and QL.GetInfo) then return out end
    local zone   -- the header above a quest: its zone (or kind, e.g. "Class")
    local folded = 0
    for i = 1, (QL.GetNumQuestLogEntries() or 0) do
        local info = QL.GetInfo(i)
        local id = info and readable(info.questID)
        if info and info.isHeader then
            zone = readable(info.title)
            if readable(info.isCollapsed) then folded = folded + 1 end
        elseif id and id > 0 then
            local done = QL.IsComplete and readable(QL.IsComplete(id)) and true or false
            local group = readable(info.suggestedGroup)
            out[id] = { done = done, prog = progressOf(id), title = readable(info.title), zone = zone,
                level = readable(info.level), elite = (type(group) == "number" and group > 1) or readable(info.isElite) and true or nil }
        end
    end
    -- Quests under a folded zone header are missing from that list (the others then see them as missing, with old
    -- progress). Asked for directly: the quests the others report, the group's picked ones and the ones we had. A
    -- quest we had stays while a header is folded and the game has not said it left the log (when it cannot be asked).
    local cand = {}
    for _, m in pairs(T.members) do for id in pairs(m.quests) do cand[id] = true end end
    for id in pairs(state().active or {}) do cand[id] = true end
    for id in pairs(T.mine or {}) do cand[id] = true end
    local viaApi, kept = 0, 0
    for id in pairs(cand) do
        if type(id) == "number" and not out[id] and id < 900000 then
            local on = T.InLog(id)
            local old = T.mine and T.mine[id]
            if on == nil and folded > 0 and old and not T.gone[id] then on, kept = "kept", kept + 1 end
            if on then
                if on ~= "kept" then viaApi = viaApi + 1 end
                local done = QL.IsComplete and readable(QL.IsComplete(id))
                if done == nil and old then done = old.done end
                local title = QL.GetTitleForQuestID and readable(QL.GetTitleForQuestID(id)) or (old and old.title)
                local prog = progressOf(id)
                if prog == "" and old then prog = old.prog end
                out[id] = { done = done and true or false, prog = prog, title = title, zone = old and old.zone }
            end
        end
    end
    ns.Debug.Set("togScan", { folded = folded, viaApi = viaApi, kept = kept, api = T.InLogApi(),
        quests = (function() local n = 0 for _ in pairs(out) do n = n + 1 end return n end)() })
    return out
end

-- quests that left the log (turned in, abandoned): never kept for a folded header
T.gone = {}

-- which of the game's ways to ask "is this quest in my log" this client has
function T.InLogApi()
    local QL = C_QuestLog
    if QL and QL.IsOnQuest then return "IsOnQuest" end
    if QL and QL.GetLogIndexForQuestID then return "GetLogIndexForQuestID" end
    if rawget(_G, "GetQuestLogIndexByID") then return "GetQuestLogIndexByID" end
    return "none"
end

-- is the quest in the log (also under a folded header)? true / false / nil (the client cannot tell)
function T.InLog(id)
    local QL = C_QuestLog
    if QL and QL.IsOnQuest then
        local ok, on = pcall(QL.IsOnQuest, id)
        if ok and readable(on) ~= nil then return readable(on) and true or false end
    end
    if QL and QL.GetLogIndexForQuestID then
        local ok, i = pcall(QL.GetLogIndexForQuestID, id)
        if ok and type(readable(i)) == "number" and i > 0 then return true end
    end
    local byId = rawget(_G, "GetQuestLogIndexByID")
    if byId then
        local ok, i = pcall(byId, id)
        if ok and type(readable(i)) == "number" and i > 0 then return true end
    end
    return nil
end

-- What a quest asks for, for its tooltip: the quest log's short task ("Kill 10 Kobold Vermin ...") and its goals
-- without anyone's count ("Kobold Vermin slain", 10) - the rows only show counts like "0/5 0/10", which alone say
-- nothing. Remembered per quest, so it stays known after turning it in. Returns summary (or nil), goals.
T.todo = {}
function T.WhatToDo(id)
    local QL = C_QuestLog
    local goals = {}
    local objs = QL and QL.GetQuestObjectives and select(2, pcall(QL.GetQuestObjectives, id))
    for _, o in ipairs(type(objs) == "table" and objs or {}) do
        local text = readable(o.text)
        if type(text) == "string" and text ~= "" then
            local need = readable(o.numRequired)
            -- the count at the end ("slain: 3/10") or in front ("3/10 Linen Cloth") is everyone's own: dropped
            text = text:gsub("%s*:?%s*%d+%s*/%s*%d+%s*$", ""):gsub("^%s*%d+%s*/%s*%d+%s*", "")
            goals[#goals + 1] = { text = text, need = type(need) == "number" and need > 1 and need or nil }
        end
    end
    local summary
    local index = QL and QL.GetLogIndexForQuestID and readable(QL.GetLogIndexForQuestID(id))
    if not index and GetQuestLogIndexByID then index = readable(GetQuestLogIndexByID(id)) end
    if index and index > 0 and GetQuestLogQuestText then
        -- by its index first; older clients read the selected quest: selected for a moment, then the old one back
        local ok, _, obj = pcall(GetQuestLogQuestText, index)
        obj = ok and readable(obj)
        if not (type(obj) == "string" and obj:find("%S")) and SelectQuestLogEntry then
            local sel = GetQuestLogSelection and GetQuestLogSelection()
            pcall(SelectQuestLogEntry, index)
            ok, _, obj = pcall(GetQuestLogQuestText, index)
            if sel then pcall(SelectQuestLogEntry, sel) end
            obj = ok and readable(obj)
        end
        if type(obj) == "string" and obj:find("%S") then summary = obj end
    end
    if summary or #goals > 0 then
        T.todo[id] = { summary = summary, goals = goals }
    elseif T.todo[id] then
        return T.todo[id].summary, T.todo[id].goals
    end
    return summary, goals
end

-- A quest's colour by how hard it is for you, as the game's quest log shows it (grey: no XP any more, green, yellow,
-- orange, red: too hard). Only for quests in your log (their level is known); else the usual gold.
function T.TitleColor(id)
    local q = T.mine[id]
    local level = q and tonumber(q.level)
    if not level or level <= 0 then return 1, 0.82, 0 end
    if GetQuestDifficultyColor then
        local ok, c = pcall(GetQuestDifficultyColor, level)
        if ok and type(c) == "table" and c.r then return c.r, c.g, c.b end
    end
    local diff = level - (UnitLevel("player") or level)
    if diff >= 5 then return 1, 0.1, 0.1
    elseif diff >= 3 then return 1, 0.5, 0.25
    elseif diff >= -2 then return 1, 1, 0
    elseif -diff <= (GetQuestGreenRange and GetQuestGreenRange() or 8) then return 0.25, 0.75, 0.25 end
    return 0.5, 0.5, 0.5
end

-- A quest's title: from your log, else remembered from when it was in it (after turning it in), else from the game.
T.titles = {}
function T.TitleOf(id)
    local q = T.mine[id]
    if q and q.title then return q.title end
    if T.titles[id] then return T.titles[id] end
    for _, m in pairs(T.members) do if m.quests[id] and m.quests[id].title then return m.quests[id].title end end
    local t = C_QuestLog and C_QuestLog.GetTitleForQuestID and readable(C_QuestLog.GetTitleForQuestID(id))
    return t or ("#" .. id)
end

-- the title with its colour, for menus
function T.ColoredTitle(id, title)
    local r, g, b = T.TitleColor(id)
    return ("|cff%02x%02x%02x%s|r"):format(r * 255, g * 255, b * 255, title or ("#" .. id))
end

-- the sum of what is done, to tell progress
local function amount(prog, done)
    local n = done and 1000 or 0
    for have in tostring(prog or ""):gmatch("(%d+)/%d+") do n = n + tonumber(have) end
    return n
end

-- everyone holding a quest: you and the members who reported it
function T:Holders(id)
    local out = {}
    if self.mine[id] then out[#out + 1] = { name = me(), q = self.mine[id], self = true } end
    for name, m in pairs(self.members) do
        if m.quests[id] then out[#out + 1] = { name = name, q = m.quests[id] } end
    end
    return out
end

-- the holders who still answer (see StaleReason): only they tell whether a quest is done or turned in by all
function T:LiveHolders(id)
    local out = {}
    for _, h in ipairs(self:Holders(id)) do
        if h.self or not self:StaleReason(h.name) then out[#out + 1] = h end
    end
    return out
end

-- progress on a quest while grouped: active, if at least two hold it. Only the leader decides it (and tells the group),
-- so nobody has quests of their own in the group's list (two members who were in another group together).
function T:Progressed(id)
    if not (self.InGroup() and self.Leader()) then return end
    local st = state()
    if st.finished[id] or st.hidden[id] then return end
    if #self:Holders(id) >= 2 and not st.active[id] then
        st.active[id] = true
        if not self.testing then ns.Comm:SendGroup("P", id) end
    end
end

-- A shown quest done by everyone holding it: a sound (option soundAllDone) and a golden glow, "turn it in!"; it
-- stays until it is gone from every log (turned in or given up), then folds away and does not come back.
function T:CheckDone(id)
    local st = state()
    if not st.active[id] then return end
    -- members without an answer (offline, silent) count no more: a quest folds when everyone else has turned it in
    local holders = self:LiveHolders(id)
    if #holders == 0 then
        st.active[id] = nil
        st.finished[id] = true
        if st.allDone then st.allDone[id] = nil end
        if st.tucked then st.tucked[id] = nil end
        self:StopAlarm(id, true)
        self:Fold(id, true)
        return
    end
    local all = true
    for _, h in ipairs(holders) do if not h.q.done then all = false end end
    st.allDone = st.allDone or {}
    if all and not st.allDone[id] then
        st.allDone[id] = true
        self:AllDone(id)
    elseif not all then
        st.allDone[id] = nil
        if st.tucked and st.tucked[id] then st.tucked[id] = nil; self:Changed() end
    elseif not (st.tucked and st.tucked[id]) and not self.tuckPending[id] then
        -- done by all already (before a /reload, or before this version): folds away as well
        self.tuckPending[id] = true
        C_Timer.After(self.testing and 2 or T.TUCK_SECS, function()
            T.tuckPending[id] = nil
            ns.Debug.Call("Together", T.Tuck, T, id)
        end)
    end
end

local function play(file)
    if PlaySoundFile then pcall(PlaySoundFile, ns.MEDIA .. "sounds\\" .. file .. ".ogg", "Master") end
end

-- Done by all: it glows, then folds out of the window (the turn-in watch goes on: if only some turn it in, it comes
-- back with the red reminder). T.TUCK_SECS after the glow; kept in st.tucked over a /reload.
T.TUCK_SECS = 4
T.GOAL_FADE = 1.5   -- a goal everyone has in full: seconds it stays (glowing) before it leaves the list
T.GOAL_FOLD = 0.45  -- and seconds it takes to fold up

-- While a goal of the block glows and folds up, the window is redrawn every frame (the lines shrink, the block and
-- the quests below it follow); it stops by itself when no goal of the block is folding any more.
function T.GoalTicker(b)
    if b.goalTick and b.goalTick:GetScript("OnUpdate") then return end
    b.goalTick = b.goalTick or CreateFrame("Frame", nil, b)
    b.goalTick:SetScript("OnUpdate", function(s)
        local now, busy, folding = GetTime(), false, false
        for _, at in pairs(b.goalDone or {}) do
            local t = now - at - T.GOAL_FADE
            if t < T.GOAL_FOLD + 0.05 then busy = true end
            if t >= 0 and t < T.GOAL_FOLD + 0.05 then folding = true end
        end
        if folding and T.frame and T.frame:IsShown() then ns.Debug.Call("Together", T.UpdateWindow, T) end
        if not busy then s:SetScript("OnUpdate", nil) end
    end)
end
T.tuckPending = {}
function T:AllDone(id)
    if db().soundAllDone then play("questdone") end
    local b = self.frame and self.frame.blocks[id]
    if b and self.Glow then self.Glow(b, 0.5, 2) end
    self:AnnounceGroup(id)
    C_Timer.After(self.testing and 2 or T.TUCK_SECS, function() ns.Debug.Call("Together", T.Tuck, T, id) end)
end

function T:Tuck(id)
    local st = state()
    if not (st.active[id] and st.allDone and st.allDone[id]) then return end
    st.tucked = st.tucked or {}
    st.tucked[id] = true
    self:Fold(id, true)
end

-- a quest shown in the window: active, not hidden, not folded away as done by all (unless the reminder is up)
function T:Shown(id)
    local st = state()
    if not st.active[id] or st.hidden[id] then return false end
    local w = self.watch[id]
    if st.tucked and st.tucked[id] and not (w and w.alarm) then return false end
    return true
end

-- Said in the group chat (options announceMine, announceGroup), in the addon's language, with a link to the quest:
--  1. a quest of yours is done: "[Readycheck]: I have completed the quest [link]!"
--  2. the group leader, when everyone using the addon who holds a quest is done (at least one besides the leader):
--     "We as a group (names) have completed the quest [link]! Good work!" - the wording changes now and then.
-- Once per quest. In the test nothing goes to the chat; you alone see it.
T.announced = { mine = {}, group = {} }

function T.QuestLink(id)
    local title = T.TitleOf(id)
    local q = T.mine[id]
    local level = q and tonumber(q.level) or 0
    -- The game's own link (the chat passes only links in the exact form the client makes; a hand-made one arrives as
    -- plain text). GetQuestLink takes a quest id in some clients and a log index in others: whatever it gives must
    -- point to this very quest.
    local function valid(link)
        return type(link) == "string" and not ns.Secret(link) and link:find("|Hquest:" .. id .. ":", 1, true) and link or nil
    end
    local QL = C_QuestLog
    local tries = {}
    if QL and QL.GetQuestLink then tries[#tries + 1] = { "C_QuestLog", QL.GetQuestLink, id } end
    if GetQuestLink then
        tries[#tries + 1] = { "id", GetQuestLink, id }
        local index = QL and QL.GetLogIndexForQuestID and readable(QL.GetLogIndexForQuestID(id))
        if not index and GetQuestLogIndexByID then index = readable(GetQuestLogIndexByID(id)) end
        if index then tries[#tries + 1] = { "index", GetQuestLink, index } end
    end
    for _, t in ipairs(tries) do
        local ok, link = pcall(t[2], t[3])
        link = ok and valid(link)
        if link then
            ns.Debug.Set("questLink", { way = t[1], link = (link:gsub("|", "||")) })
            return link
        end
    end
    ns.Debug.Set("questLink", { way = "built", id = id })
    return ("|cffffff00|Hquest:%d:%d|h[%s]|h|r"):format(id, level, title)
end

local function chatChannel()
    if IsInRaid and IsInRaid() then return "RAID" end
    local home = LE_PARTY_CATEGORY_HOME and IsInGroup(LE_PARTY_CATEGORY_HOME)
    local inst = LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE)
    if inst and not home then return "INSTANCE_CHAT" end
    return "PARTY"
end

-- one of the wordings, at random
local function pick(keys)
    local L = ns.L
    return L[keys[math.random(#keys)]]
end

function T:Say(text)
    local msg = "[" .. ns.title .. "]: " .. text
    if self.testing then
        print("|cffffd100" .. ns.title .. "|r |cff9d9d9d(" .. ns.L.TOG_ANN_PREVIEW .. ")|r " .. msg)
        return
    end
    if not (IsInGroup and IsInGroup()) or not SendChatMessage then return end
    pcall(SendChatMessage, msg, chatChannel())
end

function T:AnnounceMine(id)
    if not db().announceMine or self.announced.mine[id] or id >= ns.Comm.TEST_IDS and not self.testing then return end
    self.announced.mine[id] = true
    -- a moment later: if this made the whole group done, the leader's group message says it instead
    C_Timer.After(1.5, function()
        if self.announced.group[id] == "said" then return end
        self:Say(pick({ "TOG_ANN_MINE_A", "TOG_ANN_MINE_B", "TOG_ANN_MINE_C" }):format(T.QuestLink(id)))
    end)
end

function T:AnnounceGroup(id)
    if not db().announceGroup or self.announced.group[id] or not self.Leader() then return end
    -- everyone holding it who uses the addon: you and at least one more
    local names = {}
    for _, h in ipairs(self:Holders(id)) do names[#names + 1] = h.name end
    if #names < 2 then return end
    table.sort(names, function(a, b) if a == me() then return true elseif b == me() then return false end return a < b end)
    self.announced.group[id] = "said"
    self:Say(pick({ "TOG_ANN_GROUP_A", "TOG_ANN_GROUP_B", "TOG_ANN_GROUP_C", "TOG_ANN_GROUP_D" })
        :format(table.concat(names, ", "), T.QuestLink(id)))
end

-- Turned in by some, not by all --------------------------------------------------------------------------------
-- Someone turns in a shown quest that others still hold: a timer starts (not everyone turns in at the very same
-- moment). Still held after it: a sound, the quest pulses red and a note next to the window says who turned it in
-- and who did not. It goes on until the group leader confirms it ("Got it", for everyone) or nobody holds the quest
-- any more. Option turnInWatch. Messages: T|id (I turned it in), K|id (the leader confirmed).

T.watch = {}   -- [id] = { alarm, acked }
T.TURNIN_SECS = 60

function T:StartWatch(id)
    if not db().turnInWatch or not state().active[id] then return end
    local w = self.watch[id]
    if w then return end
    w = {}
    self.watch[id] = w
    C_Timer.After(self.testing and 5 or T.TURNIN_SECS, function()
        if self.watch[id] ~= w or w.acked then return end
        if #self:LiveHolders(id) > 0 then ns.Debug.Call("Together", self.Alarm, self, id) else self.watch[id] = nil end
    end)
end

-- who turned the quest in and who still holds it
function T:TurnInState(id)
    local gave, holding = {}, {}
    local mineDone = self.turnedIn[me()] and self.turnedIn[me()][id]
    if mineDone then gave[#gave + 1] = me() end
    for name, ids in pairs(self.turnedIn) do if name ~= me() and ids[id] then gave[#gave + 1] = name end end
    for _, h in ipairs(self:Holders(id)) do holding[#holding + 1] = h.name end
    table.sort(gave); table.sort(holding)
    return gave, holding
end

function T:Alarm(id)
    local w = self.watch[id]
    if not w or w.acked then return end
    w.alarm = true
    if db().soundTurnIn ~= false then play("turnin") end
    self:UpdateWindow()
    self:ShowTurnInNote(id)
end

-- the leader confirmed (or nobody holds it any more): the pulse and the note end
function T:StopAlarm(id, gone)
    local w = self.watch[id]
    if not w then return end
    if gone then self.watch[id] = nil else w.alarm, w.acked = false, true end
    if self.notes and self.notes[id] then self.notes[id]:Hide(); self:LayoutNotes() end
    self:UpdateWindow()
end

function T:Acknowledge(id)
    if not self.Leader() then return end
    if not self.testing then ns.Comm:SendGroup("K", id) end
    self:StopAlarm(id)
end

-- I turned a quest in (the game says so): the others are told
function T:MyTurnIn(id)
    if not id or not state().active[id] then return end
    self.turnedIn[me()] = self.turnedIn[me()] or {}
    self.turnedIn[me()][id] = true
    if not self.testing then ns.Comm:SendGroup("T", id) end
    self:StartWatch(id)
end

function T:OthersTurnIn(sender, id)
    self:OnTurnedIn(sender, id)
    self:StartWatch(id)
end

-- your log changed: what changed goes to the group; your own progress makes a quest active
function T:ApplyMine(snap)
    local old = self.mine
    self.mine = snap
    local grouped = self.InGroup()
    -- titles kept for when the quest has left the log (turned in, the others still on it)
    for id, q in pairs(snap) do if q.title then self.titles[id] = q.title end end
    for id, q in pairs(snap) do
        local o = old[id]
        local changed = not o or o.done ~= q.done or o.prog ~= q.prog
        if changed and grouped then ns.Comm:SendGroup("Q", id, q.done and 1 or 0, q.prog) end
        if o and amount(q.prog, q.done) > amount(o.prog, o.done) then self:Progressed(id) end
        -- just done (not a quest that was done already when the log was first read): said in the group chat
        if o and q.done and not o.done and grouped then self:AnnounceMine(id) end
        if changed then self:CheckDone(id) end
    end
    for id in pairs(old) do
        if not snap[id] then
            if grouped then ns.Comm:SendGroup("R", id) end
            self:CheckDone(id)
        end
    end
    self:Changed()
end

-- everything of yours to the group (joining, asked for it); not more than every ten seconds
function T:SendAll(force)
    if not self.InGroup() then return end
    local now = GetTime()
    if not force and now - (self.lastAll or 0) < 10 then return end
    self.lastAll = now
    -- bundled: several quests per message (B|id:done:progress;id:done:progress...), so a full log arrives in a
    -- few messages instead of one per quest
    -- framed by Z (a full list follows) and E (that was all): quests missing from it are gone from the log
    ns.Comm:SendGroup("Z")
    local chunk = {}
    local size = 0
    for id, q in pairs(self.mine) do
        local part = id .. ":" .. (q.done and 1 or 0) .. ":" .. tostring(q.prog or ""):gsub("[|:;]", "")
        if size + #part + 1 > 230 and #chunk > 0 then
            ns.Comm:SendGroup("B", table.concat(chunk, ";"))
            chunk, size = {}, 0
        end
        chunk[#chunk + 1] = part
        size = size + #part + 1
    end
    if #chunk > 0 then ns.Comm:SendGroup("B", table.concat(chunk, ";")) end
    -- the end carries the list's fingerprint: the others tell whether all of it arrived
    ns.Comm:SendGroup("E", T.Digest(self.mine))
end

-- a full list begins (Z) and ends (E): what was not in it is gone (a lost "R" no longer leaves a quest behind)
function T:OnFullStart(sender)
    local m = self.members[sender] or { quests = {} }
    self.members[sender] = m
    m.sync = {}
end

-- digest (newer versions): the fingerprint of the whole list. If what arrived does not match it, a piece got lost on
-- the way: nothing is taken away (their quests would show as missing) and the list is asked for again at once.
function T:OnFullEnd(sender, digest)
    local m = self.members[sender]
    if not (m and m.sync) then return end
    local kept, gone = {}, {}
    for id, q in pairs(m.quests) do
        if m.sync[id] then kept[id] = q else gone[#gone + 1] = id end
    end
    m.sync = nil
    if digest and digest ~= "" and T.Digest(kept) ~= digest then
        m.incomplete = (m.incomplete or 0) + 1
        ns.Debug.Set("togIncomplete", { from = sender, times = m.incomplete, got = T.Digest(kept), want = digest })
        self.askedOne = self.askedOne or {}
        if GetTime() - (self.askedOne[sender] or -60) >= 5 then
            self.askedOne[sender] = GetTime()
            ns.Comm:SendGroup("Y", sender)
        end
        return
    end
    for _, id in ipairs(gone) do m.quests[id] = nil; self:CheckDone(id) end
    if #gone > 0 then self:Changed() end
end

-- a bundle of quests (see SendAll)
function T:OnBundle(sender, text)
    for part in tostring(text or ""):gmatch("[^;]+") do
        local id, done, prog = part:match("^(%d+):(%d):(.*)$")
        id = tonumber(id)
        if id and id < ns.Comm.TEST_IDS then
            self:OnQuest(sender, id, done == "1", prog)
            self:CheckHeld(id)
        end
    end
end

-- Messages from the others --------------------------------------------------------------------------------

function T:OnQuest(sender, id, done, prog)
    local m = self.members[sender] or { quests = {} }
    self.members[sender] = m
    m.at = GetTime()
    local o = m.quests[id]
    local q = { done = done, prog = prog }
    m.quests[id] = q
    if m.sync then m.sync[id] = true end
    if o and amount(prog, done) > amount(o.prog, o.done) then self:Progressed(id) end
    self:CheckDone(id)
    self:Changed()
end

function T:OnRemoved(sender, id)
    local m = self.members[sender]
    if m then m.quests[id] = nil end
    self:CheckDone(id)
    self:Changed()
end

function T:OnHidden(sender, id)
    -- only the group leader may hide a quest for everyone
    if not fromLeader(sender) then return end
    local st = state()
    st.hidden[id], st.active[id] = true, nil
    self:Fold(id)
end

-- the leader picks a quest: shown for everyone, even without progress yet
-- quiet: picked by the test itself (no message in the chat)
function T:Pick(id, quiet)
    if not self.Leader() then return end
    local st = state()
    st.active[id], st.hidden[id], st.finished[id] = true, nil, nil
    if st.tucked then st.tucked[id] = nil end
    self.suggestions[id] = nil
    ns.Comm:SendGroup("P", id)
    if not quiet and db().announcePick then
        self:Say(pick({ "TOG_ANN_PICK_A", "TOG_ANN_PICK_B" }):format(self:AddonNames(), T.QuestLink(id)))
    end
    self:Changed()
end

-- the group's members using the addon (you first), for the chat messages
function T:AddonNames()
    local names = { me() }
    local others = {}
    for name in pairs(self.Roster()) do
        if self.members[name] or ns.Comm.seen[name] or (ns.GroupXP and ns.GroupXP.members[name]) then others[#others + 1] = name end
    end
    table.sort(others)
    for _, n in ipairs(others) do names[#names + 1] = n end
    return table.concat(names, ", ")
end

function T:OnPicked(sender, id)
    if not fromLeader(sender) then return end
    local st = state()
    st.active[id], st.hidden[id], st.finished[id] = true, nil, nil
    if st.tucked then st.tucked[id] = nil end
    self.suggested[id] = nil
    self:Changed()
end

-- the leader tells new members which quests the group works on (and which are hidden)
function T:SendActive()
    if not self.Leader() or self.testing then return end
    local st, ids = state(), {}
    for id in pairs(st.active) do ids[#ids + 1] = id end
    self:Ordered(ids)
    for id in pairs(st.hidden) do ids[#ids + 1] = -id end
    -- also an empty list ("0"): the members' lists are replaced by it
    ns.Comm:SendGroup("A", #ids > 0 and table.concat(ids, ",") or "0")
end

function T:OnActive(sender, list)
    if not fromLeader(sender) then return end
    local st = state()
    local order = {}
    -- the leader's list is the group's list: it replaces ours (nothing left over from another group)
    local active = {}
    for v in tostring(list or ""):gmatch("%-?%d+") do
        local id = tonumber(v)
        if id > 0 and id < ns.Comm.TEST_IDS then order[#order + 1] = id end
        if id == 0 or math.abs(id) >= ns.Comm.TEST_IDS then
            -- nothing / a test quest of a development copy: left out
        elseif id > 0 then if not st.finished[id] then active[id] = true end
        else st.hidden[-id] = true end
    end
    local dropped = {}
    for id in pairs(st.active) do if not active[id] then dropped[#dropped + 1] = id end end
    st.active = active
    for _, id in ipairs(dropped) do self:Fold(id) end
    ns.Debug.Set("togActive", { from = sender, list = list, dropped = #dropped, at = date("%H:%M:%S") })
    st.order = order
    self:Changed()
end

-- A list of quests ({ id, title, zone }) by zone: { { zone, items }, ... }; the zone you are in first, the others by
-- name, quests without one ("Other") last.
function T.ByZone(list)
    local here = readable(GetRealZoneText and GetRealZoneText()) or ""
    local other = ns.L.TOG_OTHER_ZONE
    local groups, byName = {}, {}
    for _, q in ipairs(list) do
        local z = q.zone or other
        local g = byName[z]
        if not g then
            g = { zone = z, items = {} }
            byName[z] = g
            groups[#groups + 1] = g
        end
        g.items[#g.items + 1] = q
    end
    local function rank(g) if g.zone == here then return 0 elseif g.zone == other then return 2 end return 1 end
    table.sort(groups, function(a, b)
        local ra, rb = rank(a), rank(b)
        if ra ~= rb then return ra < rb end
        return a.zone < b.zone
    end)
    return groups
end

-- Quests you may pick (leader) or suggest (others): everything you hold that is not shown yet - also quests done
-- already (marked "done"): a hidden one can be shown again, and quests without a clear goal ("talk to ...") count
-- as done from the start.
function T:Pickable()
    local st, out = state(), {}
    for id, q in pairs(self.mine) do
        if not st.active[id] then
            out[#out + 1] = { id = id, title = q.title or ("#" .. id), zone = q.zone, done = q.done }
        end
    end
    table.sort(out, function(a, b) return a.title < b.title end)
    return out
end

function T:Hide(id)
    if not self.Leader() then return end
    local st = state()
    st.hidden[id], st.active[id] = true, nil
    ns.Comm:SendGroup("H", id)
    if db().announceHide then
        self:Say(pick({ "TOG_ANN_HIDE_A", "TOG_ANN_HIDE_B" }):format(T.QuestLink(id), self:AddonNames()))
    end
    self:Fold(id)
end

-- Suggestions: members who do not lead pick a quest with the "+" as well; it goes to the leader as a suggestion
-- (G|id). The leader sees a note in the chat, the "+" lights up and lists the suggestions on top, with who made them.
T.suggestions = {}   -- leader: [id] = { names }
T.suggested = {}     -- others: [id] = true (suggested by you, not picked yet)

function T:Suggest(id)
    if self.Leader() then return self:Pick(id) end
    self.suggested[id] = true
    ns.Comm:SendGroup("G", id)
    self:Changed()
end

function T:OnSuggest(sender, id)
    if not self.Leader() or not self.Roster()[sender] then return end
    local st = state()
    if st.active[id] and self:Shown(id) then return end
    local s = self.suggestions[id] or {}
    for _, n in ipairs(s) do if n == sender then return end end
    s[#s + 1] = sender
    self.suggestions[id] = s
    self:Changed()
end

-- the leader turns a suggestion down: gone from the list; the ones who made it learn it (J|id)
function T:Decline(id)
    if not self.Leader() then return end
    self.suggestions[id] = nil
    ns.Comm:SendGroup("J", id)
    self:Changed()
end

function T:OnDeclined(sender, id)
    if not fromLeader(sender) then return end
    self.suggested[id] = nil
    self:Changed()
end

-- the suggestions still open (not shown yet): { { id, title, names } }
function T:Suggestions()
    local out = {}
    for id, names in pairs(self.suggestions) do
        if not self:Shown(id) then
            out[#out + 1] = { id = id, title = T.TitleOf(id), names = names }
        end
    end
    table.sort(out, function(a, b) return a.title < b.title end)
    return out
end

-- Sharing (the panel element's menu) ---------------------------------------------------------------------

-- your quests that a member using the addon lacks: { { id, title, missing = { names }, pushable } }
-- What the game said when sharing went wrong: name -> { [id] = "has" (already holds or did it) or "no" (cannot take
-- it, e.g. a quest before it is missing) }. A quest someone already has is not offered again; one they cannot take is
-- listed greyed as not shareable.
T.blocked = {}

function T:Missing()
    local out = {}
    local roster = self.Roster()
    for id, q in pairs(self.mine) do
        local missing, unable = {}, {}
        for name, m in pairs(self.members) do
            -- also quests done already: quests without a clear goal ("talk to ...") are done from the start
            if roster[name] and not m.quests[id] then
                local b = self.blocked[name] and self.blocked[name][id]
                if self.turnedIn[name] and self.turnedIn[name][id] then b = "has" end
                if b == "no" then unable[#unable + 1] = name
                elseif b ~= "has" then missing[#missing + 1] = name end
            end
        end
        if #missing > 0 then
            table.sort(missing)
            out[#out + 1] = { id = id, title = q.title or ("#" .. id), missing = missing, pushable = self.Pushable(id), zone = q.zone }
        elseif #unable > 0 then
            table.sort(unable)
            out[#out + 1] = { id = id, title = q.title or ("#" .. id), missing = unable, pushable = false, zone = q.zone }
        end
    end
    table.sort(out, function(a, b) if a.pushable ~= b.pushable then return a.pushable end return a.title < b.title end)
    return out
end

-- Whether the game lets you share a quest. IsPushableQuest says no to some quests the quest window's "Share"
-- button shares fine (Forever's "Wanted" quests): that button asks GetQuestLogPushable for the selected quest, so a
-- "no" is asked again that way (the quest selected for a moment, the old selection back). Remembered per quest for
-- a minute (menus ask often).
T.pushCache = {}
function T.Pushable(id)
    if T.testing then return true end
    local c = T.pushCache[id]
    if c and GetTime() - c.at < 60 then return c.yes end
    local QL = C_QuestLog
    local yes
    if QL and QL.IsPushableQuest then
        local ok, v = pcall(QL.IsPushableQuest, id)
        if ok and readable(v) then yes = true end
    end
    if not yes and QL and QL.SetSelectedQuest and GetQuestLogPushable then
        local sel = QL.GetSelectedQuest and readable(select(2, pcall(QL.GetSelectedQuest)))
        pcall(QL.SetSelectedQuest, id)
        local ok, v = pcall(GetQuestLogPushable)
        if ok and readable(v) then yes = true end
        if sel and sel ~= id then pcall(QL.SetSelectedQuest, sel) end
    end
    yes = yes and true or false
    T.pushCache[id] = { yes = yes, at = GetTime() }
    ns.Debug.Set("pushable", { id = id, yes = yes })
    return yes
end

-- why a quest needs no sharing right now (nil: it does)
function T.NoShare(id)
    if not T.InGroup() then return "alone" end
    if not T.Pushable(id) then return "not shareable" end
    -- everyone known has it already: nothing to share
    local lacks, known = false, 0
    for _, m in pairs(T.members) do
        if type(m.quests) == "table" then
            known = known + 1
            if not m.quests[id] then lacks = true end
        end
    end
    if known > 0 and not lacks and known >= (GetNumGroupMembers and (GetNumGroupMembers() - 1) or 1) then return "all have it" end
end

-- In a fight the game blocks an addon's sharing ("Action blocked: UNKNOWN()", up to 2.5.0): kept until the fight is
-- over, then shared one after another (the others' addon waits for one quest at a time).
T.shareLater = {}
T.SHARE_GAP = 2
function T:ShareWaiting()
    if self.sharingLater or InCombatLockdown() then return end
    local id = table.remove(self.shareLater, 1)
    if not id then return end
    if db().enabled and ns.Abandon.Index(id) and not T.NoShare(id) then T.Share(id) end
    if #self.shareLater == 0 then return end
    self.sharingLater = true
    C_Timer.After(T.SHARE_GAP, function()
        T.sharingLater = nil
        ns.Debug.Call("Together:Share", T.ShareWaiting, T)
    end)
end

-- auto: not by a click (no note in the chat when it has to wait)
function T.Share(id, auto)
    if not T.testing and InCombatLockdown() then
        local waiting
        for _, w in ipairs(T.shareLater) do if w == id then waiting = true end end
        if not waiting then T.shareLater[#T.shareLater + 1] = id end
        if not auto then
            local q = T.mine[id]
            print("|cffffd100" .. ns.title .. "|r: " .. ns.L.TOG_SHARE_LATER:format(q and q.title or ("#" .. id)))
        end
        return
    end
    if T.testing then
        -- in the test (also with your real quests: nothing is shared) every second shared quest is refused by the partner, as the game does when a quest before it
        -- is missing
        T.testShares = (T.testShares or 0) + 1
        if T.testShares % 2 == 0 then T:Refused(T.TEST_NAME, id, "no") else T:OnQuest(T.TEST_NAME, id, false, "0/10") end
        return
    end
    -- the others' addon accepts it for them (U|id|title) and tells us if the game refused it (N|id)
    local q = T.mine[id]
    T.lastShare = { id = id, at = GetTime() }
    ns.Comm:SendGroup("U", id, q and q.title or "")
    ns.Comm:Flush()
    local QL = C_QuestLog
    if QL and QL.SetSelectedQuest then pcall(QL.SetSelectedQuest, id) end
    -- (the group was told above: the hook on the game's sharing - QuestMap.lua - stays out of it)
    T.sharing = true
    if QuestLogPushQuest then pcall(QuestLogPushQuest) end
    T.sharing = false
end

-- sharing went wrong for someone: noted until the group changes
function T:Refused(name, id, why)
    if not (name and id) then return end
    if why == "done" then return self:OnTurnedIn(name, id) end
    self.blocked[name] = self.blocked[name] or {}
    self.blocked[name][id] = why
    self:Changed()
end

-- a member turned the quest in already: "turned in" instead of "lacks it", never offered to share
T.turnedIn = {}   -- name -> { [id] = true }
function T:OnTurnedIn(name, id)
    self.turnedIn[name] = self.turnedIn[name] or {}
    self.turnedIn[name][id] = true
    -- turned in: no longer in their log, even if the message saying so ("R") gets lost
    local m = self.members[name]
    if m and m.quests[id] then m.quests[id] = nil end
    self:CheckDone(id)
    self:Changed()
end

-- The game's answers to the one sharing ("%s is already on that quest" and so on), as patterns; the name is the
-- first word of what the game puts in (Forever gives first and last name).
local PUSH = {
    ERR_QUEST_PUSH_ONQUEST_S = "has", ERR_QUEST_PUSH_ALREADY_DONE_S = "done",
    ERR_QUEST_PUSH_INVALID_S = "no", ERR_QUEST_PUSH_INVALID2_S = "no", ERR_QUEST_PUSH_NOT_ALLOWED_S = "no",
    ERR_QUEST_PUSH_LOW_LEVEL_S = "no", ERR_QUEST_PUSH_HIGH_LEVEL_S = "no", ERR_QUEST_PUSH_CLASS_S = "no",
    ERR_QUEST_PUSH_RACE_S = "no", ERR_QUEST_PUSH_WRONG_FACTION_S = "no", ERR_QUEST_PUSH_EXPANSION_S = "no",
    ERR_QUEST_PUSH_NOT_DAILY_S = "no", ERR_QUEST_PUSH_DIFFERENT_SERVER_DAILY_S = "no",
}
local pushPatterns
local function patterns()
    if pushPatterns then return pushPatterns end
    pushPatterns = {}
    for key, why in pairs(PUSH) do
        local s = _G[key]
        if type(s) == "string" and s:find("%s", 1, true) then
            local p = "^" .. s:gsub("([%%%(%)%.%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%%%s", "(.+)") .. "$"
            pushPatterns[#pushPatterns + 1] = { p, why }
        end
    end
    return pushPatterns
end

-- A system message. For the one sharing: the game's answer about a member. For the one receiving: the game refused
-- the shared quest (the message names its title, e.g. "... you must first complete the quests before it") -> the
-- sharer is told (N|id), as the game tells only us.
function T:SystemMessage(msg)
    msg = readable(msg)
    if type(msg) ~= "string" then return end
    local ls = self.lastShare
    if ls and GetTime() - ls.at < 15 then
        for _, p in ipairs(patterns()) do
            local who = msg:match(p[1])
            if who then
                self:Refused(who:match("^([^%s%-]+)") or who, ls.id, p[2])
                return
            end
        end
    end
    local ex = self.expect
    if ex and GetTime() - ex.at < 20 and ex.title ~= "" and msg:find(ex.title, 1, true) then
        self.expect = nil
        ns.Comm:SendGroup("N", ex.id)
    end
end

-- someone shares a quest with us through the addon: when its window comes, it is accepted (option autoAccept)
function T:OnShare(sender, id, title)
    if not db().enabled then return end
    self.expect = { id = id, title = title or "", from = sender, at = GetTime() }
    self:CheckHeld(id)   -- already ours after all: the sharer learns it from our list
end

local function expected(id, title)
    local ex = T.expect
    if not ex or GetTime() - ex.at > 20 then return nil end
    if (id and id == ex.id) or (title and title ~= "" and title == ex.title) then return ex end
end

function T:QuestDetail()
    local id = GetQuestID and readable(GetQuestID())
    local title = GetTitleText and readable(GetTitleText())
    if not expected(id, title) then return end
    -- shared to us: not shared on again when we accept it
    self.fromShare = { id = self.expect.id, title = self.expect.title, at = GetTime() }
    self.expect = nil
    if db().autoAccept and AcceptQuest then AcceptQuest() end
end

-- quests some must confirm (escorts started by someone): the same
function T:AcceptConfirm(_, title)
    if not expected(nil, readable(title)) then return end
    self.fromShare = { id = self.expect.id, title = self.expect.title, at = GetTime() }
    self.expect = nil
    if db().autoAccept and ConfirmAcceptQuest then
        ConfirmAcceptQuest()
        if StaticPopup_Hide then StaticPopup_Hide("QUEST_ACCEPT") end
    end
end

-- A quest you accept goes to the group at once (if the game lets it be shared): members with the addon accept it
-- (their option). Not one that was shared to you, nor one everyone known to the addon has already. Debug: "autoShare".
function T:Accepted(a, b)
    local id = readable(b) or readable(a)
    if type(b) == "number" then id = b end
    if not (id and db().enabled and db().autoShare ~= false and T.InGroup() and not T.testing) then return end
    local fs = self.fromShare
    if fs and GetTime() - fs.at < 30 and fs.id == id then return end
    if self.expect and self.expect.id == id then return end    -- shared to us (the window's "Accept" by hand)
    C_Timer.After(1, function()
        local why = T.NoShare(id)
        ns.Debug.Set("autoShare", { id = id, shared = why == nil, why = why, at = date("%H:%M:%S") })
        if not why then T.Share(id, true) end
    end)
end

-- When messages go missing ----------------------------------------------------------------------------------
-- Every half minute each member sends a short check of its quest list (C|digest). If it no longer matches what we have of
-- them (a message got lost), their full list is asked for again (Y|name), which replaces the old one (Z ... E). A
-- member who is offline, gave no answer when the group was asked, or whose check stopped coming has "no answer": the
-- row is greyed with a note, and they are left out when telling whether a quest is done or turned in by everyone.
T.HEARTBEAT = 30
T.SILENT = 150

-- a short fingerprint of a quest list (the same on both sides: id, done, progress)
function T.Digest(quests)
    local ids = {}
    for id in pairs(quests or {}) do
        if type(id) == "number" and id < ns.Comm.TEST_IDS then ids[#ids + 1] = id end
    end
    table.sort(ids)
    local h = 0
    for _, id in ipairs(ids) do
        local q = quests[id]
        local s = id .. ":" .. (q.done and 1 or 0) .. ":" .. (tostring(q.prog or ""):gsub("[|:;/]", ""))
        for i = 1, #s do h = (h * 31 + s:byte(i)) % 2147483629 end
    end
    return #ids .. "-" .. h
end

-- why a member's data may be out of date: "offline", "silent" (no answer), or nil
function T:StaleReason(name)
    if name == me() then return nil end
    if self.testing and name == T.TEST_NAME then return T.testStale end
    local unit = self.Roster()[name]
    if unit and unit ~= "test" and UnitIsConnected and readable(UnitIsConnected(unit)) == false then return "offline" end
    local m = self.members[name]
    if not m then return nil end
    local now, seen = GetTime(), ns.Comm.seen[name] or 0
    if self.askedAt and now - self.askedAt > 10 and seen < self.askedAt then return "silent" end
    if m.beat and now - seen > T.SILENT then return "silent" end
    return nil
end

function T:SendBeat()
    if self.InGroup() then ns.Comm:SendGroup("C", T.Digest(self.mine)) end
end

-- the group is asked for everything (the first ask of a burst counts: who has not answered 10 s later is silent)
function T:AskAll()
    local now = GetTime()
    if not self.askedAt or now - self.askedAt > 8 then self.askedAt = now end
    ns.Comm:SendGroup("Y")
end

function T:OnBeat(sender, digest)
    local m = self.members[sender]
    if m then m.beat = GetTime() end
    if digest == T.Digest(m and m.quests) then return end
    self.askedOne = self.askedOne or {}
    if GetTime() - (self.askedOne[sender] or -60) < 15 then return end
    self.askedOne[sender] = GetTime()
    ns.Comm:SendGroup("Y", sender)
end

-- who has no answer changed: the window and what is done looked at again
function T:Recheck()
    local sig = {}
    for name in pairs(self.Roster()) do
        local r = self:StaleReason(name)
        if r then sig[#sig + 1] = name .. "=" .. r end
    end
    table.sort(sig)
    sig = table.concat(sig, ",")
    if sig == (self.staleSig or "") then return end
    self.staleSig = sig
    for id in pairs(state().active) do self:CheckDone(id) end
    self:Changed()
end

-- a message came from them: if they had no answer, they have now
function T:Heard(name)
    if self.staleSig and self.staleSig ~= "" and self.staleSig:find(name, 1, true) then self:Recheck() end
end

-- every ten seconds while grouped: who has no answer; every minute our check, and the silent ones asked again
function T:Health()
    if self.testing or not (db().enabled and self.InGroup()) then return end
    local now = GetTime()
    if now - (self.lastBeat or 0) >= T.HEARTBEAT then
        self.lastBeat = now
        self:SendBeat()
        for name in pairs(self.members) do
            if self:StaleReason(name) == "silent" then ns.Comm:SendGroup("Y", name) end
        end
    end
    self:Recheck()
end

-- the note behind a member's name: no answer, else too far away (nil: none)
function T:RowNote(name)
    if name == me() then return nil end
    local stale = self:StaleReason(name)
    if stale == "offline" then return ns.L.TOG_OFFLINE, true end
    if stale then return ns.L.TOG_SILENT, true end
    if T.FarAway(name) then return ns.L.TOG_TOO_FAR, false end
    return nil
end

-- members without the addon: nothing known about their quests
function T:WithoutAddon()
    local out = {}
    for name in pairs(self.Roster()) do
        if not (self.members[name] or ns.Comm.seen[name] or (ns.GroupXP and ns.GroupXP.members[name])) then
            out[#out + 1] = name
        end
    end
    table.sort(out)
    return out
end

-- The window ---------------------------------------------------------------------------------------------
-- A title bar (a soft golden band), the active quests one below the other with a fading line between them (like
-- the panel's), each with every member's progress; below them the quests a member lacks, with a button to share.
-- The leader picks more quests with the "+" in the title bar and hides one with its cross. Everything moves: a new
-- quest unfolds and glows, a member's progress flashes, a finished or hidden quest folds away.

local ROW, HEAD, PAD, W, TOP = 16, 22, 14, 300, 34
-- in place of Blizzard's objectives (option place = "tracker"): the game's tracker look, no frame, a header bar
local TRACK_HEAD, TRACK_INDENT, TRACK_SEC, TRACK_POI = 34, 15, 30, 31
local TRACK_TITLE, TRACK_GAP = 17, 2   -- tracker look: where a quest's lines start under its title; space to the next quest
function T.AsTracker() return db().place == "tracker" end

-- the two places to choose from, each with a screenshot of how it looks (options and the "What's new" page)
function T.PlacePictures()
    local L = ns.L
    return {
        { "window", L.TOG_PLACE_WINDOW, tex = ns.Tex("preview-together-window"), u = 1, v = 366 / 512, aspect = 256 / 366 },
        { "tracker", L.TOG_PLACE_TRACKER, tex = ns.Tex("preview-together-tracker"), u = 1, v = 378 / 512, aspect = 256 / 378 },
    }
end
local function padX() return T.AsTracker() and 0 or PAD end
-- tracker look: how far the game's art reaches left of its own frame (measured; ours starts there, so everything
-- inside is placed this much further right than in the game's frame)
local function tx() return T.trackExtra or db().trackExtra or 16 end
local GOLD = { 0.77, 0.63, 0.43 }

-- a member's class: yours, from the group's unit, the test partner's made up
function T.ClassOf(name)
    if T.testing and name == T.TEST_NAME then return "HUNTER" end
    -- the made-up partner of the options' preview
    if T.PreviewClass and T.PreviewClass(name) then return T.PreviewClass(name) end
    local unit = name == me() and "player" or T.Roster()[name]
    if not unit or unit == "test" then return nil end
    local _, class = UnitClass(unit)
    class = readable(class)
    -- the client may keep it from the unit: the character behind its GUID tells it as well
    if not class and UnitGUID and GetPlayerInfoByGUID then
        local guid = readable(UnitGUID(unit))
        if guid then
            local ok, _, cls = pcall(GetPlayerInfoByGUID, guid)
            class = ok and readable(cls) or nil
        end
    end
    return class
end

-- a member's name as shown: "First Last" when the window is wide enough, else "First L." (Forever names have a
-- last name in the realm's place; a name without one stays as it is)
local function firstChar(s) return s:match("^[%z\1-\127\194-\244][\128-\191]*") or s:sub(1, 1) end
function T.ShowName(name, width)
    local last
    if name == me() then
        local _, l = UnitName("player")
        last = readable(l)
    else
        local unit = T.Roster()[name]
        if unit and unit ~= "test" then
            local _, l = UnitName(unit)
            last = readable(l)
        end
    end
    if type(last) ~= "string" or last == "" then return name end
    if (width or 0) >= 340 then return name .. " " .. last end
    return name .. " " .. firstChar(last) .. "."
end

local function classColor(name)
    local class = T.ClassOf(name)
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if c then return c.r, c.g, c.b end
    return 1, 1, 1
end

local function classIcon(tex, name)
    local class = T.ClassOf(name)
    local c = class and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[class]
    if c then
        tex:SetTexture("Interface\\Glues\\CharacterCreate\\UI-CharacterCreate-Classes")
        tex:SetTexCoord(c[1], c[2], c[3], c[4])
        tex:Show()
    else
        tex:Hide()
    end
end
T.ClassIcon = classIcon
T.ClassColor = function(name) return classColor(name) end

-- a line fading out to both sides
local function fadeLine(parent)
    local l, r = parent:CreateTexture(nil, "ARTWORK"), parent:CreateTexture(nil, "ARTWORK")
    for _, t in ipairs({ l, r }) do t:SetColorTexture(1, 1, 1, 1); t:SetHeight(1) end
    l:SetPoint("TOPLEFT"); l:SetPoint("TOPRIGHT", parent, "TOP")
    r:SetPoint("TOPLEFT", parent, "TOP"); r:SetPoint("TOPRIGHT")
    if l.SetGradient and CreateColor then
        l:SetGradient("HORIZONTAL", CreateColor(GOLD[1], GOLD[2], GOLD[3], 0), CreateColor(GOLD[1], GOLD[2], GOLD[3], 0.6))
        r:SetGradient("HORIZONTAL", CreateColor(GOLD[1], GOLD[2], GOLD[3], 0.6), CreateColor(GOLD[1], GOLD[2], GOLD[3], 0))
    else
        l:SetVertexColor(GOLD[1], GOLD[2], GOLD[3], 0.35); r:SetVertexColor(GOLD[1], GOLD[2], GOLD[3], 0.35)
    end
    return { l, r }
end

T.FadeLine = function(parent) return fadeLine(parent) end

-- A button drawn with the client's own icon art (like the panel's pin), without a square frame; it lights up on
-- hover. atlases: tried in turn, else the plain texture fallback. b:SetOn(false) shows it greyed (e.g. unlocked).
local PIN_ATLAS = "friendslist-recentallies-pin-yellow"
local PIN_ORANGE = { 1, 0.68, 0.12 }
local GAP = 14   -- between the title bar's icons
local function iconButton(parent, key, atlases, fallback, tip, onClick, size)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(size or 16, size or 16)
    b.tex = b:CreateTexture(nil, "ARTWORK")
    b.tex:SetAllPoints()
    b.hl = b:CreateTexture(nil, "HIGHLIGHT")
    b.hl:SetAllPoints()
    local atlas = ns.SetAtlas(b.tex, key, atlases)
    if atlas then
        b.hl:SetAtlas(atlas)
    else
        b.tex:SetTexture(fallback)
        b.hl:SetTexture(fallback)
    end
    -- every icon in the pin's orange: the art made grey, then coloured (the pin itself is orange already)
    b.tint = atlas ~= PIN_ATLAS
    if b.tint then
        b.tex:SetDesaturated(true)
        b.tex:SetVertexColor(PIN_ORANGE[1], PIN_ORANGE[2], PIN_ORANGE[3])
        b.hl:SetDesaturated(true)
        b.hl:SetVertexColor(PIN_ORANGE[1], PIN_ORANGE[2], PIN_ORANGE[3])
    end
    b.hl:SetBlendMode("ADD")
    b.hl:SetAlpha(0.45)
    b:SetScript("OnClick", onClick)
    b:SetScript("OnEnter", function(s)
        GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
        GameTooltip:SetText(type(tip) == "function" and tip() or tip, 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    function b:SetOn(on)
        if self.tint then
            if on then self.tex:SetVertexColor(PIN_ORANGE[1], PIN_ORANGE[2], PIN_ORANGE[3]) else self.tex:SetVertexColor(0.6, 0.6, 0.6) end
        else
            self.tex:SetDesaturated(not on)
        end
        self.tex:SetAlpha(on and 1 or 0.55)
    end
    return b
end
T.IconButton = function(...) return iconButton(...) end

-- the window's icons
T.ICON_LOCK = { "lock", { "friendslist-recentallies-pin-yellow" }, "Interface\\Buttons\\LockButton-Locked-Up" }
local ICON_ADD = { "pickAdd", { "communities-icon-addchannelplus", "Garr_Building-AddFollowerPlus" }, "Interface\\Buttons\\UI-PlusButton-Up" }
local ICON_MISS = { "missing", { "socialqueuing-icon-group", "groupfinder-icon-friend" }, "Interface\\GossipFrame\\AvailableQuestIcon" }
local ICON_CMP = { "compare", { "Crosshair_Quest_48", "QuestLog-icon-shareable", "groupfinder-eye-frame" }, "Interface\\RaidFrame\\ReadyCheck-Ready" }
local ICON_HIDE = { "hideQuest", { "common-icon-redx", "communities-icon-redx" }, "Interface\\Buttons\\UI-StopButton" }

-- a small round number on a button (the quests missing in the group)
local function badge(b)
    local g = CreateFrame("Frame", nil, b)
    g:SetSize(14, 14)
    g:SetPoint("CENTER", b, "BOTTOMRIGHT", -1, 2)
    g:SetFrameLevel(b:GetFrameLevel() + 2)
    g.bg = g:CreateTexture(nil, "ARTWORK")
    g.bg:SetAllPoints()
    g.bg:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
    g.text = g:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    g.text:SetPoint("CENTER", 0, 0)
    local font, _, flags = g.text:GetFont()
    if font then g.text:SetFont(font, 9, flags) end
    g:EnableMouse(false)
    return g
end

function T:Frame()
    if self.frame then return self.frame end
    local f = CreateFrame("Frame", "ForeverQoLPanelTogether", UIParent, "BackdropTemplate")
    f:SetSize(W, 60)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(s) if not db().locked and not T.AsTracker() then s:StartMoving() end end)
    f:SetScript("OnDragStop", function(s)
        if T.AsTracker() then return end
        s:StopMovingOrSizing()
        local l, t = s:GetLeft(), s:GetTop()
        if l and t then db().pos = { l, t - UIParent:GetHeight() } end
        T:SyncItemButtons()
    end)
    -- hidden: its quest items' clicks go too
    f:HookScript("OnHide", function() ns.Debug.Call("Together", T.SyncItemButtons, T) end)
    f:SetScript("OnSizeChanged", function(s)
        if T.AsTracker() then ns.UI.Unskin(s) else ns.UI.Skin(s) end
        if s.content then s.content:SetWidth(math.max(10, s:GetWidth() - 2 * padX())) end
    end)
    -- the title bar: a golden band fading downwards, the title in it, the buttons on the right
    f.band = f:CreateTexture(nil, "ARTWORK")
    f.band:SetPoint("TOPLEFT", 8, -8)
    f.band:SetPoint("TOPRIGHT", -8, -8)
    f.band:SetHeight(24)
    f.band:SetColorTexture(1, 1, 1, 1)
    if f.band.SetGradient and CreateColor then
        f.band:SetGradient("VERTICAL", CreateColor(0.55, 0.42, 0.18, 0.05), CreateColor(0.55, 0.42, 0.18, 0.4))
    else
        f.band:SetVertexColor(0.55, 0.42, 0.18, 0.25)
    end
    f.bandLine = fadeLine(CreateFrame("Frame", nil, f))
    f.bandLine[1]:GetParent():SetPoint("TOPLEFT", f.band, "BOTTOMLEFT")
    f.bandLine[1]:GetParent():SetPoint("TOPRIGHT", f.band, "BOTTOMRIGHT")
    f.bandLine[1]:GetParent():SetHeight(1)
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.title:SetPoint("LEFT", f.band, "LEFT", 8, 0)
    local L = T.ICON_LOCK
    f.lock = iconButton(f, L[1], L[2], L[3],
        function() return db().locked and ns.L.TOG_UNLOCK or ns.L.TOG_LOCK end,
        function() db().locked = not db().locked; T:UpdateLock() end)
    f.lock:SetPoint("RIGHT", f.band, "RIGHT", -6, 0)
    f.add = iconButton(f, ICON_ADD[1], ICON_ADD[2], ICON_ADD[3], function() return T.Leader() and ns.L.TOG_PICK_TIP or ns.L.TOG_SUGGEST_TIP end, function(b) T:PickMenu(b) end)
    f.add:SetPoint("RIGHT", f.lock, "LEFT", -GAP, 0)
    f.add.badge = badge(f.add)
    f.add.badge:Hide()
    -- the header in the tracker look: the game's objective header bar, the title in its font, its fold button
    f.thead = CreateFrame("Frame", nil, f)
    f.thead:SetPoint("TOPLEFT", 0, 0)
    f.thead:SetPoint("TOPRIGHT", 0, 0)
    f.thead:SetHeight(TRACK_HEAD - 4)
    f.thead.bg = f.thead:CreateTexture(nil, "BACKGROUND")
    if not ns.SetAtlas(f.thead.bg, "togTrackHead", { "ui-questtracker-primary-objective-header", "Objective-Header" }) then f.thead.bg:SetColorTexture(0, 0, 0, 0.4) end
    f.thead.bg:SetPoint("TOPLEFT", 0, 4)
    f.thead.bg:SetHeight(40)
    f.thead.text = f.thead:CreateFontString(nil, "OVERLAY", rawget(_G, "GameFontNormalMed2") and "GameFontNormalMed2" or "GameFontNormal")
    f.thead.text:SetPoint("LEFT", 8, 0)
    f.thead.toggle = CreateFrame("Button", nil, f.thead)
    f.thead.toggle:SetSize(16, 16)
    f.thead.toggle:SetPoint("RIGHT", -2, 0)
    f.thead.toggle.tex = f.thead.toggle:CreateTexture(nil, "ARTWORK")
    f.thead.toggle.tex:SetAllPoints()
    f.thead.toggle.hl = f.thead.toggle:CreateTexture(nil, "HIGHLIGHT")
    f.thead.toggle.hl:SetAllPoints()
    if not ns.SetAtlas(f.thead.toggle.hl, "togTrackHl", { "ui-questtrackerbutton-red-highlight" }) then f.thead.toggle.hl:SetColorTexture(1, 1, 1, 0.15) end
    f.thead.toggle.hl:SetBlendMode("ADD")
    f.thead.toggle:SetScript("OnClick", function()
        db().trackerCollapsed = not db().trackerCollapsed
        T:UpdateWindow()
    end)
    f.thead.toggle:SetScript("OnEnter", function(b)
        GameTooltip:SetOwner(b, "ANCHOR_LEFT")
        GameTooltip:SetText(db().trackerCollapsed and ns.L.TOG_EXPAND or ns.L.TOG_COLLAPSE, 1, 1, 1)
        GameTooltip:Show()
    end)
    f.thead.toggle:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f.thead:Hide()
    -- the quests a member lacks: a button with their number, its menu shares them (by zone)
    f.missBtn = iconButton(f, ICON_MISS[1], ICON_MISS[2], ICON_MISS[3], ns.L.TOG_MISSING_HEAD, function(b) T:MissingMenu(b) end)
    f.missBtn.badge = badge(f.missBtn)
    -- the quest comparison (Compare.lua): who has which quest, who lacks it
    f.cmpBtn = iconButton(f, ICON_CMP[1], ICON_CMP[2], ICON_CMP[3], ns.L.CMP_OPEN, function() ns.Compare:Toggle() end)
    -- the content scrolls when it is taller than the window may be (maxHeight, set with the grip in the corner)
    f.scroll = CreateFrame("ScrollFrame", nil, f)
    f.scroll:SetPoint("TOPLEFT", PAD, -TOP)
    f.scroll:SetPoint("BOTTOMRIGHT", -PAD, 22)   -- room below for the grip
    f.content = CreateFrame("Frame", nil, f.scroll)
    f.content:SetSize(W - 2 * padX(), 10)
    f.scroll:SetScrollChild(f.content)
    f.scroll:EnableMouseWheel(true)
    f.scroll:SetScript("OnMouseWheel", function(sf, delta)
        local maxY = math.max(0, (f.content:GetHeight() or 0) - (sf:GetHeight() or 0))
        sf:SetVerticalScroll(math.max(0, math.min(maxY, (sf:GetVerticalScroll() or 0) - delta * 30)))
    end)
    -- the grip: width and the highest the window may get
    f:SetResizable(true)
    if f.SetResizeBounds then f:SetResizeBounds(240, 120, 700, 1000) elseif f.SetMinResize then f:SetMinResize(240, 120) end
    f.grip = CreateFrame("Button", nil, f)
    f.grip:SetSize(16, 16)
    f.grip:SetPoint("BOTTOMRIGHT", -9, 9)   -- inside the border
    f.grip:SetFrameLevel(f:GetFrameLevel() + 10)
    f.grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    f.grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    f.grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    f.grip:SetScript("OnMouseDown", function() f.sizing = true; f:StartSizing("BOTTOMRIGHT") end)
    f.grip:SetScript("OnMouseUp", function()
        f:StopMovingOrSizing()
        f.sizing = false
        db().width = math.floor(f:GetWidth() + 0.5)
        db().maxHeight = math.floor(f:GetHeight() + 0.5)
        T:UpdateWindow()
    end)
    f.grip:SetScript("OnEnter", function(gb)
        GameTooltip:SetOwner(gb, "ANCHOR_RIGHT")
        GameTooltip:SetText(ns.L.TOG_GRIP, 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    f.grip:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- the group's XP at the top (GroupXP.lua), unless it has a window of its own
    f.xp = CreateFrame("Frame", nil, f.content)
    f.xp.head = f.xp:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.xp.head:SetPoint("TOPLEFT", 0, -4)
    f.xp.host = CreateFrame("Frame", nil, f.xp)
    f.xp.host:SetPoint("TOPLEFT", 0, -20)
    f.xp.host:SetPoint("RIGHT")
    f.xp.sec = T.SectionHeader(f.xp, "xp")
    f.xp.sec:SetPoint("TOPLEFT", 0, 0)
    f.xp.sec:SetPoint("TOPRIGHT", 0, 0)
    f.qhead = T.SectionHeader(f.content, "quests")
    f.xp.line = CreateFrame("Frame", nil, f.xp)
    f.xp.line:SetPoint("BOTTOMLEFT"); f.xp.line:SetPoint("BOTTOMRIGHT"); f.xp.line:SetHeight(1)
    fadeLine(f.xp.line)
    f.empty = f.content:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    f.empty:SetJustifyH("LEFT")
    f.empty:SetJustifyV("TOP")
    f.empty:SetWordWrap(true)
    f.foot = f.content:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.foot:SetJustifyH("LEFT")
    f.blocks, f.order = {}, {}
    f:Hide()
    self.frame = f
    self:UpdateLock()
    return f
end

function T:UpdateLock()
    local f = self.frame
    if not f then return end
    f.lock:SetOn(db().locked)
end

-- the missing quests' button: a menu by zone to share them
function T:MissingMenu(owner)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle(ns.L.TOG_MISSING_HEAD)
        local missing = T:Missing()
        if #missing == 0 then root:CreateTitle("|cff9d9d9d" .. ns.L.TOG_SAME .. "|r") end
        T.ShareEntries(root, missing)
    end)
end

-- the missing quests into a menu: one submenu per zone; a quest the game does not let you share is greyed
function T.ShareEntries(root, missing)
    local L = ns.L
    for _, g in ipairs(T.ByZone(missing)) do
        local share = 0
        for _, m in ipairs(g.items) do if m.pushable then share = share + 1 end end
        local sub = root:CreateButton(g.zone .. "  |cff9d9d9d(" .. #g.items .. ")|r")
        for _, m in ipairs(g.items) do
            local label = T.ColoredTitle(m.id, m.title) .. "  |cff9d9d9d(" .. table.concat(m.missing, ", ") .. ")|r"
            if m.pushable then
                -- the menu stays open, so several quests can be shared one after another
                sub:CreateButton(L.TOG_SHARE:format(label), function() T.Share(m.id); return T.KeepOpen() end)
            else
                sub:CreateTitle("|cff7f7f7f" .. m.title .. "  " .. L.TOG_NOTSHAREABLE .. "|r")
            end
        end
    end
end

-- the button's number: how many quests someone lacks; red while some can be shared, grey if none can
function T:UpdateMissingButton(f, missing, x)
    local b = f.missBtn
    if #missing == 0 then b:Hide() return x end
    local share = 0
    for _, m in ipairs(missing) do if m.pushable then share = share + 1 end end
    b.badge.text:SetText(#missing)
    -- red like the game's own notification numbers (it stands out against the orange icons); grey if none can be shared
    if share > 0 then b.badge.bg:SetVertexColor(0.78, 0.08, 0.06) else b.badge.bg:SetVertexColor(0.35, 0.35, 0.35) end
    b:SetOn(share > 0)
    b:ClearAllPoints()
    b:SetPoint("RIGHT", x, "LEFT", -GAP, 0)
    b:Show()
    return b
end

-- A section header in the tracker look ("Quests" in the game's tracker): the secondary header art, the title, the
-- small fold button on the right. key: the setting that folds it (db().fold[key]).
function T.SectionHeader(parent, key)
    local h = CreateFrame("Frame", nil, parent)
    h:SetHeight(TRACK_SEC - 4)
    h.bg = h:CreateTexture(nil, "BACKGROUND")
    if not ns.SetAtlas(h.bg, "togTrackSec", { "ui-questtracker-secondary-objective-header", "Objective-Header" }) then h.bg:SetColorTexture(0, 0, 0, 0.3) end
    h.bg:SetPoint("TOPLEFT", 0, 2)
    h.bg:SetHeight(30)
    h.text = h:CreateFontString(nil, "OVERLAY", rawget(_G, "GameFontNormalMed2") and "GameFontNormalMed2" or "GameFontNormal")
    h.text:SetPoint("LEFT", 6, 0)
    h.toggle = CreateFrame("Button", nil, h)
    h.toggle:SetSize(16, 16)
    h.toggle:SetPoint("RIGHT", -2, 0)
    h.toggle.tex = h.toggle:CreateTexture(nil, "ARTWORK")
    h.toggle.tex:SetAllPoints()
    h.toggle.hl = h.toggle:CreateTexture(nil, "HIGHLIGHT")
    h.toggle.hl:SetAllPoints()
    if not ns.SetAtlas(h.toggle.hl, "togTrackSecHl", { "ui-questtrackerbutton-yellow-highlight" }) then h.toggle.hl:SetColorTexture(1, 1, 1, 0.15) end
    h.toggle.hl:SetBlendMode("ADD")
    h.toggle:SetScript("OnClick", function()
        local d = db()
        d.fold = type(d.fold) == "table" and d.fold or {}
        d.fold[key] = not d.fold[key] or nil
        T:UpdateWindow()
    end)
    function h:Update(text)
        local folded = T.Folded(key)
        self.text:ClearAllPoints()
        self.text:SetPoint("LEFT", tx() + 3, 0)
        -- as far past the frame's right as it starts left of it (the scroll area reaches out that far)
        self.bg:SetPoint("RIGHT", self, "RIGHT", tx(), 0)
        self.text:SetText(text)
        local look = T:TrackerLook()
        if look.headFont then self.text:SetFont(unpack(look.headFont)) end
        ns.SetAtlas(self.toggle.tex, folded and "togSecExpand" or "togSecCollapse", folded and { "ui-questtrackerbutton-secondary-expand", "Objective-Tracker-Expand" }
            or { "ui-questtrackerbutton-secondary-collapse", "Objective-Tracker-Collapse" })
    end
    h:Hide()
    return h
end
function T.Folded(key) local f = db().fold; return type(f) == "table" and f[key] and true or false end

-- the leader's "+": every quest you hold that is not shown yet
-- (others: the same list, a click suggests the quest to the leader)
function T:PickMenu(owner)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        local leader = T.Leader()
        if leader then
            local sug = T:Suggestions()
            if #sug > 0 then
                root:CreateTitle(ns.L.TOG_SUGGESTIONS)
                for _, q in ipairs(sug) do
                    root:CreateButton(T.ColoredTitle(q.id, q.title) .. "  |cff9d9d9d(" .. table.concat(q.names, ", ") .. ")|r",
                        function() T:Pick(q.id); return T.KeepOpen() end)
                end
                root:CreateDivider()
            end
        end
        root:CreateTitle(leader and ns.L.TOG_PICK or ns.L.TOG_SUGGEST)
        local list = T:Pickable()
        if #list == 0 then root:CreateTitle("|cff9d9d9d" .. ns.L.TOG_PICK_NONE .. "|r") end
        T.PickEntries(root, list)
    end)
end

-- A quest of yours in the game's quest window - only through the game's own button (see T:CoverTitle, laid over the
-- title under the mouse). Addon code never opens the game's windows itself: ShowUIPanel, the details window's own
-- functions or fields set on it would taint the game's window manager, and the map opened through it later (with M)
-- gets blocked. Here (a click the cover did not catch, e.g. in combat): the quest is selected and a hint given.
function T.OpenQuest(id)
    if T.testing and id > 900000 then return end
    if not T.mine[id] then
        print("|cffffd100" .. ns.title .. "|r: " .. ns.L.TOG_NOT_IN_LOG)
        return
    end
    if C_QuestLog and C_QuestLog.SetSelectedQuest then pcall(C_QuestLog.SetSelectedQuest, id) end
    print("|cffffd100" .. ns.title .. "|r: " .. ns.L.MAP_USE_KEY_QUEST)
    ns.Debug.Set("openQuest", "hint " .. tostring(id))
end

-- The quest log lives in the map here, and the map must not be opened by addon code (its pins would stay tainted
-- for the session, the game then blocks them). A secure button opens it instead - as the panel's zone cell does:
-- one shared cover, laid over the title under the mouse (out of combat only; not a child of the window, so the
-- window can still move in combat), clicked: the game's own code opens the quest log at this quest.
function T:CoverTitle(b, id)
    if InCombatLockdown() then return false end
    -- the game's own button opens the quest log (see ns.OpenerMacro); without one: the details window or a hint
    local macro, opener = ns.OpenerMacro("quests")
    if not macro then return false end
    local c = self.titleCover
    if not c then
        local ok, btn = pcall(CreateFrame, "Button", "ForeverQoLPanelQuestCover", UIParent, "SecureActionButtonTemplate")
        if not ok or not btn then return false end
        c = btn
        c:SetFrameStrata("DIALOG")
        c:RegisterForClicks("AnyUp", "AnyDown")
        c:RegisterForDrag("LeftButton")
        c:SetAttribute("type1", "macro")
        c:SetScript("OnEnter", function(s) if s.block then s.block:TitleTip(s) end end)
        c:SetScript("OnLeave", function(s)
            GameTooltip:Hide()
            if s.block then s.block.title:SetTextColor(T.TitleColor(s.id)) end
            if not InCombatLockdown() then s:Hide() end
        end)
        c:SetScript("PostClick", function(s, _, down) if not down then GameTooltip:Hide(); ns.Debug.Set("openQuest", "cover " .. tostring(s.id) .. " via " .. tostring(s.opener)) end end)
        -- the window still moves by its titles (own window)
        c:SetScript("OnDragStart", function() local f = T.frame; local fn = f and f:GetScript("OnDragStart"); if fn then fn(f) end end)
        c:SetScript("OnDragStop", function(s)
            local f = T.frame; local fn = f and f:GetScript("OnDragStop"); if fn then fn(f) end
            if not InCombatLockdown() then s:Hide() end
        end)
        c:Hide()
        ns.On("PLAYER_REGEN_DISABLED", function() c:Hide() end)
        self.titleCover = c
    end
    local btn = b.titleBtn
    local l, t = btn:GetLeft(), btn:GetTop()
    if not (l and t) then return false end
    local sc = btn:GetEffectiveScale() / UIParent:GetEffectiveScale()
    c.block, c.id = b, id
    -- the quest is selected first (the game's state, not its code), then the game's button opens the quest log
    if C_QuestLog and C_QuestLog.SetSelectedQuest then pcall(C_QuestLog.SetSelectedQuest, id) end
    c:SetAttribute("macrotext1", macro)
    c.opener = opener
    c:ClearAllPoints()
    c:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", l * sc, t * sc)
    c:SetSize(btn:GetWidth() * sc, btn:GetHeight() * sc)
    c:Show()
    b:TitleTip(c)
    return true
end

local ITEM_SIZE, ITEM_W = 24, 26   -- a quest item's symbol (bigger than the quest's own); how far left of it it sits
-- Quest items ("use the item"): shown at the quest's block like in the game's tracker, with a click to use it.
-- Read from the quest log: { itemID, link, icon, charges, index } or nil. Only your own quests (the item is yours).
function T.QuestItem(id)
    if not (id and T.mine[id] and db().questItems ~= false) then return nil end
    local QL = C_QuestLog
    local index
    if QL and QL.GetLogIndexForQuestID then
        local ok, i = pcall(QL.GetLogIndexForQuestID, id)
        if ok then index = readable(i) end
    end
    if not index then
        local byId = rawget(_G, "GetQuestLogIndexByID")
        if byId then local ok, i = pcall(byId, id); if ok then index = readable(i) end end
    end
    local info = rawget(_G, "GetQuestLogSpecialItemInfo")
    if not (index and index > 0 and info) then return nil end
    local ok, link, icon, charges, showDone = pcall(info, index)
    link, icon = ok and readable(link), ok and readable(icon)
    if not (link and icon) then return nil end
    if T.mine[id].done and not readable(showDone) then return nil end
    local itemID = tonumber(link:match("item:(%d+)"))
    if not itemID then return nil end
    return { itemID = itemID, link = link, icon = icon, charges = readable(charges), index = index }
end

-- The click: a secure button of the game (type "item") of its own, never part of the window (the window moves and
-- changes in a fight, a secure button may not). Out of combat each lies exactly over its block's item symbol; in a
-- fight they stay where they are - one whose symbol moved meanwhile turns invisible, and is laid right after it.
T.itemBtns = {}
function T:ItemButton(id)
    local c = self.itemBtns[id]
    if c then return c end
    local ok, btn = pcall(CreateFrame, "Button", "ForeverQoLPanelQuestItem" .. id, UIParent, "SecureActionButtonTemplate")
    if not ok or not btn then return nil end
    c = btn
    c:RegisterForClicks("AnyUp", "AnyDown")
    c:SetAttribute("type", "item")
    c.hl = c:CreateTexture(nil, "HIGHLIGHT")
    c.hl:SetAllPoints()
    c.hl:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
    c.hl:SetBlendMode("ADD")
    c:SetScript("OnEnter", function(s)
        if not s.link then return end
        GameTooltip:SetOwner(s, "ANCHOR_LEFT")
        GameTooltip:SetHyperlink(s.link)
        GameTooltip:Show()
    end)
    c:SetScript("OnLeave", function() GameTooltip:Hide() end)
    c:Hide()
    self.itemBtns[id] = c
    return c
end

-- lays every item button over its symbol (out of combat); in combat only what moved is made invisible
function T:SyncItemButtons()
    local f = self.frame
    local combat = InCombatLockdown()
    local want = {}
    if f and f:IsShown() and (f:GetAlpha() or 1) > 0 then
        for id, b in pairs(f.blocks or {}) do
            local it = b.item
            if b:IsShown() and it and it:IsShown() and it.itemID and not b.folding then want[id] = it end
        end
    end
    for id, it in pairs(want) do
        local c = self.itemBtns[id] or (not combat and self:ItemButton(id))
        if c then
            local l, t = it:GetLeft(), it:GetTop()
            local sc = it:GetEffectiveScale() / UIParent:GetEffectiveScale()
            local pos = l and t and (math.floor(l * sc + 0.5) .. ":" .. math.floor(t * sc + 0.5)) or nil
            if combat then
                -- may not move now: where it lies no longer fits, it turns invisible (laid right after the fight)
                if c.pos ~= pos or c.item ~= it.itemID or not c:IsShown() then c:SetAlpha(0); self.itemPending = true else c:SetAlpha(1) end
            elseif pos then
                c:SetAttribute("item", "item:" .. it.itemID)
                c.link, c.item, c.pos = it.link, it.itemID, pos
                c:ClearAllPoints()
                c:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", l * sc, t * sc)
                c:SetSize(it:GetWidth() * sc, it:GetHeight() * sc)
                c:SetFrameStrata(f:GetFrameStrata())
                c:SetFrameLevel(math.min(10000, f:GetFrameLevel() + 50))
                c:SetAlpha(1)
                c:Show()
            end
        end
    end
    for id, c in pairs(self.itemBtns) do
        if not want[id] then
            if combat then
                if c:IsShown() then c:SetAlpha(0); self.itemPending = true end
            else
                c:Hide()
            end
        end
    end
    if not combat then self.itemPending = nil end
end

-- the symbol at the block (shown, its count and cooldown); the click lies over it (see above)
function T:DrawItem(b, id, tracker)
    local it = T.QuestItem(id)
    local s = b.item
    if not it or b.folding then
        if s then s:Hide(); s.itemID = nil end
        return false
    end
    if not s then
        -- on the window, not the block: the block cuts off what reaches past its left edge
        s = CreateFrame("Button", nil, self.frame)
        s:SetSize(ITEM_SIZE, ITEM_SIZE)
        b:HookScript("OnHide", function() s:Hide() end)
        s.icon = s:CreateTexture(nil, "ARTWORK")
        s.icon:SetAllPoints()
        s.ring = s:CreateTexture(nil, "OVERLAY")
        s.count = s:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
        s.count:SetPoint("BOTTOMRIGHT", 3, -2)
        local ok, cd = pcall(CreateFrame, "Cooldown", nil, s, "CooldownFrameTemplate")
        if ok and cd then cd:SetAllPoints(); s.cd = cd end
        -- in a fight before the click was laid over it: the item's tooltip at least
        s:SetScript("OnEnter", function(x)
            if not x.link then return end
            GameTooltip:SetOwner(x, "ANCHOR_LEFT")
            GameTooltip:SetHyperlink(x.link)
            GameTooltip:Show()
        end)
        s:SetScript("OnLeave", function() GameTooltip:Hide() end)
        b.item = s
    end
    s.itemID, s.link = it.itemID, it.link
    -- framed like the panel's items (its icon border: round with a ring by default); in the own window's narrower
    -- margin a little smaller
    local size = tracker and ITEM_SIZE or 16
    s:SetSize(size, size)
    ns.StyleIcon(s, it.icon, "panel", size)
    local round = s.masked and true or false
    if s.cd and s.cd.round ~= round then
        s.cd.round = round
        if round then
            pcall(s.cd.SetSwipeTexture, s.cd, "Interface\\CharacterFrame\\TempPortraitAlphaMask")
            pcall(s.cd.SetUseCircularEdge, s.cd, true)
        else
            pcall(s.cd.SetSwipeTexture, s.cd, "")
            pcall(s.cd.SetUseCircularEdge, s.cd, false)
        end
    end
    s.count:SetText(it.charges and it.charges > 1 and it.charges or "")
    if s.cd then
        local cdf = rawget(_G, "GetQuestLogSpecialItemCooldown")
        local ok, start, dur, enable = false, nil, nil, nil
        if cdf then ok, start, dur, enable = pcall(cdf, it.index) end
        start, dur = ok and readable(start), ok and readable(dur)
        if start and dur and dur > 0 and enable ~= 0 then s.cd:SetCooldown(start, dur) else s.cd:Clear() end
    end
    -- left of the quest's symbol (tracker look) or title (own window), centred on the title line, in the margin
    s:ClearAllPoints()
    if tracker then
        s:SetPoint("CENTER", b, "TOPLEFT", tx() + 1 - ITEM_W, -11)
    else
        s:SetPoint("CENTER", b, "TOPLEFT", -8, -14)
    end
    s:SetFrameLevel(b:GetFrameLevel() + 5)
    s:Show()
    return true
end

-- what a menu entry answers so the menu does not close after the click
function T.KeepOpen() return MenuResponse and MenuResponse.Open or nil end

-- the pickable quests into a menu: one submenu per zone, with the number of quests
function T.PickEntries(root, list)
    for _, g in ipairs(T.ByZone(list)) do
        local sub = root:CreateButton(g.zone .. "  |cff9d9d9d(" .. #g.items .. ")|r")
        for _, q in ipairs(g.items) do
            local label = T.ColoredTitle(q.id, q.title)
            if q.done then label = label .. "  |cff20ff20(" .. ns.L.TOG_DONE .. ")|r" end
            if T.suggested[q.id] and not T.Leader() then label = label .. "  |cff9d9d9d(" .. ns.L.TOG_SUGGESTED_TAG .. ")|r" end
            sub:CreateButton(label, function() T:Suggest(q.id); return T.KeepOpen() end)
        end
    end
end

local function block(f, id)
    local b = f.blocks[id]
    if b then return b end
    b = CreateFrame("Frame", nil, f.content)
    b:SetHeight(0.1)
    b:SetClipsChildren(true)
    b.sep = CreateFrame("Frame", nil, b)
    b.sep:SetPoint("TOPLEFT"); b.sep:SetPoint("TOPRIGHT"); b.sep:SetHeight(1)
    fadeLine(b.sep)
    -- the glow of a new quest
    b.glow = b:CreateTexture(nil, "BACKGROUND")
    b.glow:SetAllPoints()
    b.glow:SetColorTexture(1, 0.82, 0.3, 1)
    b.glow:SetAlpha(0)
    b.title = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    b.title:SetPoint("TOPLEFT", 0, -7)
    b.title:SetPoint("RIGHT", -22, 0)
    b.title:SetJustifyH("LEFT")
    b.title:SetWordWrap(false)
    -- a click on the title opens the quest in the quest log (its text, where to go); dragging still moves the window
    b.titleBtn = CreateFrame("Button", nil, b)
    b.titleBtn:SetPoint("TOPLEFT", 0, -3)
    b.titleBtn:SetPoint("RIGHT", -22, 0)
    b.titleBtn:SetHeight(20)
    b.titleBtn:RegisterForDrag("LeftButton")
    b.titleBtn:SetScript("OnDragStart", function() local s = f:GetScript("OnDragStart"); if s then s(f) end end)
    b.titleBtn:SetScript("OnDragStop", function() local s = f:GetScript("OnDragStop"); if s then s(f) end end)
    b.titleBtn:SetScript("OnClick", function() T.OpenQuest(id) end)
    b.titleBtn:SetScript("OnEnter", function(s)
        -- out of combat the secure cover lies over the title (it opens the quest log in the map); in combat the
        -- click lands here: the details window, else a hint
        if T.mine[id] and id < 900000 and T:CoverTitle(b, id) then return end
        b:TitleTip(s)
    end)
    function b:TitleTip(owner)
        b.title:SetTextColor(1, 1, 1)
        GameTooltip:SetOwner(owner, "ANCHOR_TOPLEFT")
        GameTooltip:SetText(b.title:GetText() or "", 1, 0.82, 0)
        -- what is to be done, in words (the rows only have counts)
        local summary, goals = T.WhatToDo(id)
        if summary then GameTooltip:AddLine(summary, 1, 1, 1, true) end
        if #goals > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(ns.L.TOG_TODO, 1, 0.82, 0)
            for _, g in ipairs(goals) do
                GameTooltip:AddLine("- " .. (g.need and (g.need .. " x ") or "") .. g.text, 0.9, 0.9, 0.9, true)
            end
        end
        if summary or #goals > 0 then GameTooltip:AddLine(" ") end
        if T.mine[id] then
            GameTooltip:AddLine(ns.L.TOG_OPEN_QUEST, 0.82, 0.82, 0.82)
        else
            GameTooltip:AddLine(ns.L.TOG_NOT_IN_LOG, 0.82, 0.82, 0.82)
        end
        GameTooltip:Show()
    end
    b.titleBtn:SetScript("OnLeave", function()
        b.title:SetTextColor(T.TitleColor(id))
        GameTooltip:Hide()
    end)
    -- the tracker look: the quest's icon in front of its title (in progress / done by everyone)
    b.poiBase = b:CreateTexture(nil, "ARTWORK")
    b.poiBase:SetSize(TRACK_POI, TRACK_POI)
    b.poiBase:SetPoint("CENTER", b, "TOPLEFT", 12, -9)
    b.poiBase:Hide()
    b.poi = b:CreateTexture(nil, "ARTWORK", nil, 1)
    b.poi:SetSize(TRACK_POI * 0.75, TRACK_POI * 0.75)
    b.poi:SetPoint("CENTER", b.poiBase)
    b.poi:Hide()
    b.poiGlow = b:CreateTexture(nil, "ARTWORK", nil, 2)
    b.poiGlow:SetSize(TRACK_POI * 2, TRACK_POI * 2)
    b.poiGlow:SetPoint("CENTER", b.poiBase)
    b.poiGlow:SetBlendMode("ADD")
    b.poiGlow:SetAlpha(0)
    b.hide = iconButton(b, ICON_HIDE[1], ICON_HIDE[2], ICON_HIDE[3], ns.L.TOG_HIDE, function() T:Hide(id) end, 14)
    b.hide:SetPoint("TOPRIGHT", 0, -6)
    -- the leader's arrow: one place up (the first quest is the one the group plays now)
    -- a bold golden arrow beside the cross (the game's yellow arrow, turned upwards, in its own colour)
    b.up = iconButton(b, "togUpArrow3", {}, "Interface\\Buttons\\UI-MicroStream-Yellow", ns.L.TOG_MOVE_UP,
        function() T:MoveUp(id) end, 16)
    b.up.tint = false
    for _, t in ipairs({ b.up.tex, b.up.hl }) do
        t:SetTexture("Interface\\Buttons\\UI-MicroStream-Yellow")
        t:SetTexCoord(0, 1, 1, 0)
        t:SetDesaturated(false)
        t:SetVertexColor(1, 1, 1)
    end
    b.up:SetPoint("RIGHT", b.hide, "LEFT", -4, 0)
    b.rows = {}
    b.new = true
    f.blocks[id] = b
    return b
end

local function row(b, i)
    local r = b.rows[i]
    if r then return r end
    r = {}
    r.flash = b:CreateTexture(nil, "BACKGROUND", nil, 1)
    r.flash:SetColorTexture(1, 0.82, 0.3, 1)
    r.flash:SetAlpha(0)
    r.icon = b:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(12, 12)
    r.name = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.name:SetPoint("LEFT", r.icon, "RIGHT", 4, 0)
    r.name:SetJustifyH("LEFT")
    r.name:SetWordWrap(false)
    r.prog = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.prog:SetJustifyH("RIGHT")
    -- the tracker look: a dash in front of each line, as the game writes objectives
    r.dash = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.dash:SetText("-")
    r.dash:Hide()
    r.far = b:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    r.far:SetPoint("LEFT", r.name, "RIGHT", 6, 0)
    r.far:SetText(ns.L.TOG_TOO_FAR)
    r.far:Hide()
    b.rows[i] = r
    return r
end

-- Too far away to get the kill or the loot: about 100 yards, as far as the game shares kill credit. Measured where
-- the client allows it; else: the game no longer draws them (that is about as far), or another zone, or offline.
T.RANGE = 100
function T.FarAway(name)
    if T.testing and name == T.TEST_NAME then return T.testFar or false end
    local unit = T.Roster()[name]
    if not unit or unit == "test" then return false end
    if UnitIsConnected and readable(UnitIsConnected(unit)) == false then return true end
    if UnitDistanceSquared then
        local ok, d2, checked = pcall(UnitDistanceSquared, unit)
        d2, checked = readable(d2), readable(checked)
        if ok and checked and type(d2) == "number" then return d2 > T.RANGE * T.RANGE end
    end
    if UnitIsVisible then
        local v = readable(UnitIsVisible(unit))
        if v ~= nil then return not v end
    end
    return false
end

-- the rows of members too far away: dimmed, "too far away" behind the name (looked at every two seconds)
function T:UpdateRange()
    local f = self.frame
    if not (f and f:IsShown()) then return end
    for _, b in pairs(f.blocks) do
        for _, r in ipairs(b.rows) do
            if r.member and r.name:IsShown() then
                local note = self:RowNote(r.member)
                local a = note and 0.45 or 1
                r.name:SetAlpha(a); r.icon:SetAlpha(a); r.prog:SetAlpha(a)
                if note then r.far:SetText(note) end
                r.far:SetShown(note and true or false)
            else
                r.far:Hide()
            end
        end
    end
end

-- a short fading light on a texture (new quest, new progress)
local function flash(tex, peak, secs)
    if ns.db.panel.animations == false then return end
    tex.fT = 0
    tex.peak, tex.secs = peak, secs
    tex.ticker = tex.ticker or CreateFrame("Frame")
    tex.ticker:SetScript("OnUpdate", function(s, elapsed)
        tex.fT = tex.fT + elapsed
        local k = math.min(1, tex.fT / tex.secs)
        tex:SetAlpha(tex.peak * (1 - k))
        if k >= 1 then s:SetScript("OnUpdate", nil) end
    end)
end

-- the block's glow in a colour: a plain colour as own window; in the tracker look the game's glow art, tinted
local function glowColor(b, r, g, bl)
    if b.trackerGlow then b.glow:SetVertexColor(r, g, bl) else b.glow:SetColorTexture(r, g, bl, 1) end
end
-- the additive glow art of the tracker look needs a stronger peak than the plain colour
local function peak(b, v) return b.trackerGlow and math.min(1, v * 3) or v end

-- a block's glow lit once (all done: golden)
T.Glow = function(b, pk, secs)
    glowColor(b, 1, 0.82, 0.3)
    flash(b.glow, peak(b, pk), secs)
end

-- a block pulsing red while a quest waits for the others to turn it in (until the leader confirms)
local function alarmPulse(b, on)
    b.alarmer = b.alarmer or CreateFrame("Frame", nil, b)
    if not on then
        if b.alarming then
            b.alarmer:SetScript("OnUpdate", nil)
            b.glow:SetAlpha(0)
            glowColor(b, 1, 0.82, 0.3)
            b.alarming = false
        end
        return
    end
    if b.alarming then return end
    b.alarming = true
    if b.glow.ticker then b.glow.ticker:SetScript("OnUpdate", nil) end
    glowColor(b, 0.9, 0.1, 0.05)
    local t = 0
    b.alarmer:SetScript("OnUpdate", function(_, elapsed)
        t = t + elapsed
        b.glow:SetAlpha(peak(b, 0.08 + 0.32 * (0.5 + 0.5 * math.sin(t * 5))))
    end)
end

-- The note next to the window (to the right of the quest): who turned it in, who has not yet. The leader confirms it
-- ("Got it": ends it for everyone); the others can only close their note (the pulse goes on until the leader's word).
function T:ShowTurnInNote(id)
    local f = self.frame
    local b = f and f.blocks[id]
    if not b then return end
    self.notes = self.notes or {}
    local n = self.notes[id]
    if not n then
        n = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
        n:SetSize(250, 108)
        n:SetFrameStrata("DIALOG")
        n:SetClampedToScreen(true)
        n.title = n:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        n.title:SetPoint("TOPLEFT", 14, -14)
        n.title:SetPoint("RIGHT", -14, 0)
        n.title:SetJustifyH("LEFT")
        n.title:SetWordWrap(false)
        n.gave = n:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        n.gave:SetPoint("TOPLEFT", n.title, "BOTTOMLEFT", 0, -8)
        n.gave:SetPoint("RIGHT", -14, 0)
        n.gave:SetJustifyH("LEFT")
        n.open = n:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        n.open:SetPoint("TOPLEFT", n.gave, "BOTTOMLEFT", 0, -4)
        n.open:SetPoint("RIGHT", -14, 0)
        n.open:SetJustifyH("LEFT")
        n.btn = CreateFrame("Button", nil, n, "UIPanelButtonTemplate")
        n.btn:SetSize(110, 22)
        -- some room between the button and the frame
        n.btn:SetPoint("BOTTOMRIGHT", -16, 16)
        n.hint = n:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        n.hint:SetPoint("BOTTOMLEFT", 14, 21)
        n.hint:SetPoint("RIGHT", n.btn, "LEFT", -6, 0)
        n.hint:SetJustifyH("LEFT")
        ns.UI.Skin(n)
        self.notes[id] = n
    end
    n.id = id
    n.title:SetText(T.TitleOf(id))
    local gave, holding = self:TurnInState(id)
    n.gave:SetText("|cff20ff20" .. ns.L.TOG_GAVE_IN .. "|r " .. (#gave > 0 and table.concat(gave, ", ") or "–"))
    n.open:SetText("|cffff5040" .. ns.L.TOG_NOT_YET .. "|r " .. (#holding > 0 and table.concat(holding, ", ") or "–"))
    if self.Leader() then
        n.btn:SetText(ns.L.TOG_GOT_IT)
        n.btn:SetScript("OnClick", function() T:Acknowledge(id) end)
        n.hint:SetText("")
    else
        n.btn:SetText(CLOSE or "Close")
        n.btn:SetScript("OnClick", function() n:Hide(); T:LayoutNotes() end)
        n.hint:SetText(ns.L.TOG_LEADER_CONFIRMS)
    end
    n:Show()
    self:LayoutNotes()
end

-- The leader's popover for suggestions (where: see T:PlacePopover), the first open suggestion with who made it, "Accept" (shown for the group) and "Decline"; more waiting: "+N more".
local POP_W, POP_H = 250, 96
function T:SuggestPopover()
    local p = self.popover
    if p then return p end
    p = CreateFrame("Frame", "ForeverQoLPanelTogetherSuggest", UIParent, "BackdropTemplate")
    p:SetSize(POP_W, POP_H)
    p:SetFrameStrata("DIALOG")
    p:SetClampedToScreen(true)
    p.head = p:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    p.head:SetPoint("TOPLEFT", 14, -12)
    p.head:SetPoint("RIGHT", -14, 0)
    p.head:SetJustifyH("LEFT")
    p.head:SetWordWrap(false)
    p.title = p:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    p.title:SetPoint("TOPLEFT", p.head, "BOTTOMLEFT", 0, -6)
    p.title:SetPoint("RIGHT", -14, 0)
    p.title:SetJustifyH("LEFT")
    p.title:SetWordWrap(false)
    p.more = p:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    p.more:SetPoint("TOPLEFT", p.title, "BOTTOMLEFT", 0, -3)
    p.more:SetJustifyH("LEFT")
    p.yes = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
    p.yes:SetSize(104, 22)
    p.yes:SetPoint("BOTTOMLEFT", 16, 14)
    p.yes:SetText(ns.L.TOG_ACCEPT)
    p.yes:SetScript("OnClick", function() if p.id then T:Pick(p.id) end end)
    p.no = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
    p.no:SetSize(104, 22)
    p.no:SetPoint("BOTTOMRIGHT", -16, 14)
    p.no:SetText(ns.L.TOG_DECLINE)
    p.no:SetScript("OnClick", function() if p.id then T:Decline(p.id) end end)
    ns.UI.Skin(p)
    p:Hide()
    self.popover = p
    return p
end

-- where the popover goes: beside the window, in the middle of its height, on the side with room for it (right or
-- left; else above or below) - in both looks. Its own width, made for its two buttons.
function T:PlacePopover()
    local p, f = self.popover, self.frame
    if not (p and p:IsShown()) then return end
    p:ClearAllPoints()
    p.side = nil
    p:SetWidth(POP_W)
    local bw = math.floor((POP_W - 2 * 16 - 10) / 2)
    p.yes:SetWidth(bw); p.no:SetWidth(bw)
    local l, r, t, b = f and f:IsShown() and f:GetLeft(), f and f:GetRight(), f and f:GetTop(), f and f:GetBottom()
    if not (l and r and t and b) then
        p:SetPoint("TOP", UIParent, "TOP", 0, -160)
        return
    end
    local sc = f:GetEffectiveScale() / UIParent:GetEffectiveScale()
    l, r, t, b = l * sc, r * sc, t * sc, b * sc
    -- in the tracker look the header art reaches past the frame's right: the popover keeps clear of it
    local reach = T.AsTracker() and tx() or 0
    local sw, sh, gap = UIParent:GetWidth(), UIParent:GetHeight(), 8
    local roomR, roomL, roomU, roomD = sw - r - reach, l, sh - t, b
    if math.max(roomR, roomL) >= POP_W + gap then
        if roomR >= roomL then p:SetPoint("LEFT", f, "RIGHT", gap + reach, 0); p.side = "right"
        else p:SetPoint("RIGHT", f, "LEFT", -gap, 0); p.side = "left" end
    elseif roomU >= roomD then
        p:SetPoint("BOTTOM", f, "TOP", 0, gap); p.side = "up"
    else
        p:SetPoint("TOP", f, "BOTTOM", 0, -gap); p.side = "down"
    end
end

function T:UpdatePopover()
    local list = self.Leader() and db().enabled and self.InGroup() and self:Suggestions() or {}
    if #list == 0 then
        if self.popover then self.popover:Hide(); self.popover.id = nil end
        return
    end
    local p = self:SuggestPopover()
    local q = list[1]
    local fresh = p.id ~= q.id or not p:IsShown()
    p.id = q.id
    p.head:SetText(ns.L.TOG_SUGGEST_FROM:format(table.concat(q.names, ", ")))
    p.title:SetText(T.ColoredTitle(q.id, q.title))
    p.more:SetText(#list > 1 and ns.L.TOG_SUGGEST_MORE:format(#list - 1) or "")
    p:Show()
    self:PlacePopover()
    if fresh and ns.db.panel.animations ~= false and UIFrameFadeIn then UIFrameFadeIn(p, 0.25, 0, 1) end
end

-- The notes beside the window, on the side with room (left of it when the window stands in the right half of the
-- screen). Each next to its quest, but never over the one above it: then right below that one.
function T:LayoutNotes()
    local f = self.frame
    if not (f and self.notes) then return end
    local cx, sw = f:GetCenter(), UIParent:GetWidth()
    local left = cx and sw and cx > sw / 2
    local order = {}
    for i, id in ipairs(f.order or {}) do order[id] = i end
    local list = {}
    for id, n in pairs(self.notes) do
        if n:IsShown() and f.blocks[id] then list[#list + 1] = n else n:Hide() end
    end
    table.sort(list, function(a, b) return (order[a.id] or 999) < (order[b.id] or 999) end)
    -- the suggestion popover on the same side: the notes start below it
    local pop = self.popover
    local prev = pop and pop:IsShown() and pop.side == (left and "left" or "right") and pop or nil
    for _, n in ipairs(list) do
        local b = f.blocks[n.id]
        n:ClearAllPoints()
        local top, below = b:GetTop(), prev and prev:GetBottom()
        if prev and not (top and below and top + 6 <= below - 6) then
            -- it would cover the note above: right below it
            n:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, -6)
        elseif left then
            n:SetPoint("TOPRIGHT", b, "TOPLEFT", -(PAD + 10), 6)
        else
            n:SetPoint("TOPLEFT", b, "TOPRIGHT", PAD + 10, 6)
        end
        prev = n
    end
end

-- the blocks one below the other at their current heights, then the footer
function T:Layout()
    local f = self.frame
    if not f then return end
    local c = f.content
    local y = 0
    if f.xp:IsShown() then
        f.xp:ClearAllPoints()
        f.xp:SetPoint("TOPLEFT", c, "TOPLEFT", 0, 0)
        f.xp:SetPoint("RIGHT", c, "RIGHT", 0, 0)
        y = f.xp:GetHeight() + (T.AsTracker() and 2 or 6)
    end
    local tracker = T.AsTracker()
    local qFolded = tracker and T.Folded("quests")
    f.qhead:SetShown(tracker)
    if tracker then
        f.qhead:Update(ns.L.TOG_SEC_QUESTS)
        f.qhead:ClearAllPoints()
        f.qhead:SetPoint("TOPLEFT", c, "TOPLEFT", 0, -y)
        f.qhead:SetPoint("RIGHT", c, "RIGHT", 0, 0)
        y = y + TRACK_SEC + 2
    end
    for _, id in ipairs(f.order) do
        local b = f.blocks[id]
        if b and qFolded then b:Hide() end
        if b and b:IsShown() then
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", c, "TOPLEFT", 0, -y)
            b:SetPoint("RIGHT", c, "RIGHT", 0, 0)
            y = y + b:GetHeight()
        end
    end
    if qFolded then f.empty:Hide() end
    if f.empty:IsShown() then
        f.empty:ClearAllPoints()
        f.empty:SetPoint("TOPLEFT", c, "TOPLEFT", T.AsTracker() and tx() + 3 or 0, -y - 6)
        f.empty:SetPoint("RIGHT", c, "RIGHT", 0, 0)
        -- as many lines as the text needs at this width
        y = y + 6 + math.ceil(f.empty:GetStringHeight() or 14) + 8
    end
    if (f.foot:GetText() or "") ~= "" then
        f.foot:ClearAllPoints()
        f.foot:SetPoint("TOPLEFT", c, "TOPLEFT", 0, -y - 4)
        f.foot:SetPoint("RIGHT", c, "RIGHT", 0, 0)
        y = y + 18
    end
    c:SetHeight(math.max(1, y))
    -- as tall as the content, at most maxHeight (then it scrolls); while the grip is held the user decides
    if f.sizing then return end
    -- the scroll area ends 22 above the window's bottom (the grip's strip): the window is that much taller
    if T.AsTracker() then
        -- as tall as the content, at most as tall as Blizzard's objectives are set (Edit Mode)
        local maxH = (self.trackRect and self.trackRect[4]) or 600
        f:SetHeight(db().trackerCollapsed and TRACK_HEAD or math.min(TRACK_HEAD + y + 4, math.max(TRACK_HEAD + 20, maxH)))
    else
        local maxH = db().maxHeight or 600
        f:SetHeight(math.min(TOP + y + 24, math.max(120, maxH)))
    end
    local maxY = math.max(0, y - (f.scroll:GetHeight() or 0))
    if (f.scroll:GetVerticalScroll() or 0) > maxY then f.scroll:SetVerticalScroll(maxY) end
end

-- a block's height glides to its target (unfolding a new quest, folding a finished one)
local function glide(b, to, done)
    if ns.db.panel.animations == false then b:SetHeight(math.max(0.1, to)); b:SetAlpha(to > 0 and 1 or 0); if done then done() end return end
    local from, t = b:GetHeight(), 0
    b:SetScript("OnUpdate", function(s, elapsed)
        t = math.min(1, t + elapsed / 0.4)
        local e = t * t * (3 - 2 * t)
        local h = from + (to - from) * e
        s:SetHeight(math.max(0.1, h))
        if to > from then s:SetAlpha(math.min(1, 0.2 + e)) else s:SetAlpha(1 - e) end
        T:Layout()
        if t >= 1 then s:SetScript("OnUpdate", nil); if done then done() end end
    end)
end

-- The two looks of the window. Own window: the panel's frame, the golden title bar, lock, grip. In place of
-- Blizzard's objectives: no frame, the game's header bar with the title and a fold button, the quests in the
-- tracker's fonts with the quest icon in front.
function T:ApplyStyle(f, tracker)
    if f.styled == tracker then return end
    f.styled = tracker
    f.band:SetShown(not tracker)
    f.bandLine[1]:GetParent():SetShown(not tracker)
    f.title:SetShown(not tracker)
    f.lock:SetShown(not tracker)
    f.grip:SetShown(not tracker)
    f.thead:SetShown(tracker)
    f.add:ClearAllPoints()
    if tracker then f.add:SetPoint("RIGHT", f.thead.toggle, "LEFT", -10, 0) else f.add:SetPoint("RIGHT", f.lock, "LEFT", -GAP, 0) end
    f.scroll:ClearAllPoints()
    if tracker then
        f.scroll:SetPoint("TOPLEFT", 0, -TRACK_HEAD)
        f.scroll:SetPoint("BOTTOMRIGHT", tx(), 0)   -- past the frame's right: room for the section art
    else
        f.scroll:SetPoint("TOPLEFT", PAD, -TOP)
        f.scroll:SetPoint("BOTTOMRIGHT", -PAD, 22)
    end
end

-- Blizzard's objective tracker (newer clients) or the classic quest watch: where it stands and how big it is set
local function blizzTracker()
    return rawget(_G, "ObjectiveTrackerFrame") or rawget(_G, "QuestWatchFrame")
end
T.BlizzTracker = blizzTracker

-- Placed exactly where the game's objectives are, as wide, at most as tall (in UIParent's units). Never anchored to
-- them: they hold protected buttons. Read again every two seconds (Edit Mode may move them); the last known place
-- is kept for when they cannot be read.
function T:PlaceAsTracker(f)
    local t = blizzTracker()
    local l, top, w, h = t and t:GetLeft(), t and t:GetTop(), t and t:GetWidth(), t and t:GetHeight()
    if l and top and w and h and w > 10 then
        local k = (t:GetEffectiveScale() or 1) / (UIParent:GetEffectiveScale() or 1)
        -- the game draws its header art and the quest icons left of the frame itself: from the left edge of the
        -- header's art (else about 16 further left), so ours covers the same width
        local artL
        local head = t.Header
        if type(head) == "table" and head.GetRegions then
            for _, r in ipairs({ head:GetRegions() }) do
                if r.GetObjectType and r:GetObjectType() == "Texture" and r:IsShown() then
                    local rl = r:GetLeft()
                    if rl and (not artL or rl < artL) then artL = rl end
                end
            end
        end
        local extra = artL and math.max(0, math.min(40, l - artL)) or 16
        l, w = l - extra, w + extra
        self.trackExtra = extra
        db().trackExtra = extra
        self.trackRect = { l * k, top * k, w * k, h * k }
        db().trackRect = self.trackRect
    end
    local r = self.trackRect or db().trackRect
    f:ClearAllPoints()
    if r then
        f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", r[1], r[2])
        f:SetWidth(math.max(160, r[3]))
    else
        f:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -60, -260)
        f:SetWidth(W)
    end
    ns.Debug.Set("togTrackerPlace", { found = t and (t:GetName() or "?") or "none", rect = r and table.concat(r, ", ") or "none",
        extra = self.trackExtra })
end

-- Blizzard's objectives made invisible while our window stands in their place, or while most of the group uses the
-- addon (minimizeTracker). Only their alpha is touched: hiding them could be blocked in a fight (protected buttons),
-- and folding them from addon code taints the tracker's state, so the game's own code then trips over secret auras
-- (objective tracker, Edit Mode). While they are invisible but not covered by our window, a click catcher lies over
-- them, so no invisible line can be clicked.
local catcher
local placeCatcher
function placeCatcher(t)
    if not catcher then
        catcher = CreateFrame("Frame", nil, UIParent)
        catcher:SetFrameStrata("MEDIUM")
        catcher:EnableMouse(true)
        catcher:Hide()
        -- the tracker grows and shrinks with its quests: its place is read again every second
        local acc = 0
        catcher:SetScript("OnUpdate", function(c, el)
            acc = acc + el
            if acc < 1 then return end
            acc = 0
            local tr = blizzTracker()
            if tr then placeCatcher(tr) else c:Hide() end
        end)
    end
    local l, top, w, h = t:GetLeft(), t:GetTop(), t:GetWidth(), t:GetHeight()
    if not (l and top and w and h) or ns.Secret(l) or ns.Secret(h) then catcher:Hide() return end
    local k = (t:GetEffectiveScale() or 1) / (UIParent:GetEffectiveScale() or 1)
    catcher:ClearAllPoints()
    catcher:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", l * k, top * k)
    catcher:SetSize(w * k, h * k)
    catcher:Show()
end

function T:ApplyTrackerAlpha()
    local t = blizzTracker()
    if not t then return end
    local off = self.trackerFaded or self.trackerMinimized
    if off then
        if t:GetAlpha() ~= 0 then t:SetAlpha(0) end
        if self.trackerMinimized and not self.trackerFaded then placeCatcher(t) elseif catcher then catcher:Hide() end
    else
        if t:GetAlpha() ~= 1 then t:SetAlpha(1) end
        if catcher then catcher:Hide() end
    end
end

function T:FadeTracker(on)
    if on then self.trackerFaded = true
    elseif self.trackerFaded then self.trackerFaded = nil
    else return end
    self:ApplyTrackerAlpha()
end

-- The look of the game's tracker: read from its own text where it shows a quest (title font, objective font and
-- colour, header font), else the game's font objects; the quest icons from the client's art. What was read goes to
-- the debug data, with the tracker's parts (to match its look more closely).
T.POI_BASE = { "ui-questpoi-questnumber", "questobjective" }
T.POI = { "quest-in-progress-icon-yellow", "Objective-Nub" }
T.POI_DONE = { "ui-questpoi-questbangturnin", "questturnin" }
function T:TrackerLook()
    if self.look and (self.look.read or GetTime() - (self.look.at or 0) < 10) then return self.look end
    local look = self.look or {}
    look.at = GetTime()
    self.look = look
    look.titleObj = rawget(_G, "ObjectiveTrackerHeaderFont") or rawget(_G, "ObjectiveFont") or GameFontNormal
    look.lineObj = rawget(_G, "ObjectiveTrackerLineFont") or rawget(_G, "ObjectiveFont") or GameFontHighlight
    look.lineColor = look.lineColor or { 0.8, 0.8, 0.8 }
    look.poiBase, look.poi, look.poiDone = T.POI_BASE, T.POI, T.POI_DONE
    local t = blizzTracker()
    if not t or not t.GetChildren then return look end
    -- quest titles of your log, to know a title line when it is seen
    local titles = {}
    for _, q in pairs(self.mine or {}) do if q.title then titles[q.title] = true end end
    local dump, seen = {}, 0
    -- the tracker's text is in its own scale (Edit Mode's size): converted to ours
    local k = (t:GetEffectiveScale() or 1) / (UIParent:GetEffectiveScale() or 1)
    local function sized(font, size, flags) return { font, math.floor(size * k + 0.5), flags or "" } end
    local function walk(frame, depth, path)
        if depth > 7 or seen > 400 then return end
        for _, r in ipairs({ frame:GetRegions() }) do
            seen = seen + 1
            local kind = r.GetObjectType and r:GetObjectType()
            if kind == "FontString" then
                local text = readable(r:GetText())
                local font, size, flags = r:GetFont()
                if text and font then
                    local plain = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
                    local key = r.GetParentKey and r:GetParentKey()
                    local parent = r:GetParent()
                    -- a quest's title: the block's HeaderText, or a text matching a title of your log
                    if not look.titleFont and (key == "HeaderText" or titles[plain] or titles[(plain:gsub("^%[[^%]]*%]%s*", ""))]) then look.titleFont = sized(font, size, flags) end
                    -- an objective line: its dash or its text (in a line frame with a Dash)
                    if not look.lineFont and (key == "Dash" or plain:find("^%-") or (key == "Text" and parent and parent.Dash)) then
                        look.lineFont = sized(font, size, flags)
                        look.lineColor = { r:GetTextColor() }
                    end
                    -- a header ("Quests", "All Objectives"): the text beside a fold button
                    if not look.headFont and key == "Text" and parent and parent.MinimizeButton then look.headFont = sized(font, size, flags) end
                    local fo = r.GetFontObject and r:GetFontObject()
                    if #dump < 60 then dump[#dump + 1] = ("%s.%s FS %q %s %s %s"):format(path, tostring(key), plain:sub(1, 30), tostring(font):match("[^\\/]+$") or "?",
                        tostring(size), fo and fo.GetName and tostring(fo:GetName()) or "-") end
                end
            elseif kind == "Texture" and #dump < 140 then
                local atlas = r.GetAtlas and readable(r:GetAtlas())
                local tex = r.GetTexture and readable(r:GetTexture())
                if atlas or tex then dump[#dump + 1] = ("%s TX %s"):format(path, tostring(atlas or tex)) end
            end
        end
        for _, c in ipairs({ frame:GetChildren() }) do
            walk(c, depth + 1, path .. "/" .. (c.GetName and c:GetName() or c.GetParentKey and c:GetParentKey() or "?"))
        end
    end
    pcall(walk, t, 0, t:GetName() or "tracker")
    -- read as pure white (text coloured by its markup): the game's objective grey instead
    if (look.lineColor[1] or 1) > 0.95 and (look.lineColor[2] or 1) > 0.95 and (look.lineColor[3] or 1) > 0.95 then look.lineColor = { 0.8, 0.8, 0.8 } end
    look.read = look.titleFont ~= nil and look.lineFont ~= nil and look.headFont ~= nil
    ns.Debug.Set("togTrackerLook", { title = look.titleFont and table.concat(look.titleFont, " ", 1, 2) or "default",
        line = look.lineFont and table.concat(look.lineFont, " ", 1, 2) or "default",
        head = look.headFont and table.concat(look.headFont, " ", 1, 2) or "default", scale = k, parts = dump })
    return look
end

function T:UpdateWindow()
    local d = db()
    local f = self:Frame()
    local editing = self.AsTracker() and EditModeManagerFrame and EditModeManagerFrame.IsShown and EditModeManagerFrame:IsShown()
    if not (d.enabled and d.window and self.InGroup()) or editing then f:Hide(); self:FadeTracker(false); self:UpdatePopover() return end
    local tracker = self.AsTracker()
    self:ApplyStyle(f, tracker)
    -- folded (tracker look): only the header bar
    local folded = tracker and d.trackerCollapsed
    f.scroll:SetShown(not folded)
    if tracker then
        local tg = f.thead.toggle
        ns.SetAtlas(tg.tex, folded and "togExpand" or "togCollapse", folded and { "ui-questtrackerbutton-expand-all", "Objective-Tracker-Expand" }
            or { "ui-questtrackerbutton-collapse-all", "Objective-Tracker-Collapse" })
        f.thead.bg:SetWidth(f:GetWidth() + tx())   -- as Blizzard's header art: as far past its frame right as left
        f.thead.text:ClearAllPoints()
        f.thead.text:SetPoint("LEFT", tx() + 4, 0)
        local look = self:TrackerLook()
        if look.headFont then f.thead.text:SetFont(unpack(look.headFont)) end
    end
    local st = state()
    local ids = {}
    for id in pairs(st.active) do if self:Shown(id) and not (f.blocks[id] and f.blocks[id].folding) then ids[#ids + 1] = id end end
    for id, b in pairs(f.blocks) do if b.folding then ids[#ids + 1] = id end end
    local missing = self:Missing()
    local xpList = ns.GroupXP and not d.xpSeparate and ns.GroupXP:List()
    -- in a group the window stays, also without a quest: the leader picks one here, missing ones are shared here
    self:Ordered(ids)
    f.order = ids
    f.title:SetText(ns.L.SEC_TOGETHER)
    f.thead.text:SetText(ns.L.SEC_TOGETHER)
    local leader = self.Leader()
    -- the "+": the leader picks (lit while members suggested something), the others suggest
    local sugs = leader and #self:Suggestions() or 0
    f.add:SetShown(#self:Pickable() > 0 or sugs > 0)
    -- the number of open suggestions in a badge on the "+"
    if f.add.badge then
        f.add.badge.text:SetText(sugs)
        f.add.badge.bg:SetVertexColor(0.78, 0.08, 0.06)
        f.add.badge:SetShown(sugs > 0)
    end
    -- the buttons from the right: lock, "+" (if shown), the missing quests (if any)
    local last = self:UpdateMissingButton(f, missing, f.add:IsShown() and f.add or (tracker and f.thead.toggle or f.lock))
    f.cmpBtn:ClearAllPoints()
    f.cmpBtn:SetPoint("RIGHT", last, "LEFT", -GAP, 0)
    f.cmpBtn:Show()
    local names = { me() }
    for name in pairs(self.Roster()) do names[#names + 1] = name end
    table.sort(names, function(a, b) if a == me() then return true elseif b == me() then return false end return a < b end)
    local shown = {}
    for n, id in ipairs(ids) do
        local b = block(f, id)
        shown[b] = true
        b.sep:SetShown(n > 1 and not tracker)
        -- the tracker look: icon, title beside it in the tracker's font; else the title at the left edge
        b.title:ClearAllPoints()
        b.titleBtn:ClearAllPoints()
        -- the quest's item (use it): left of the quest's symbol and title, out in the margin (nothing moves for it)
        self:DrawItem(b, id, tracker)
        if tracker then
            local look = self:TrackerLook()
            local st = state()
            local done = (st.allDone and st.allDone[id]) and true or false
            -- the game's quest icons: a ring with three dots while in progress, the question mark when done by all
            b.poiBase:Show(); b.poi:Show()
            ns.SetAtlas(b.poiBase, "togPoiBase", look.poiBase)
            ns.SetAtlas(b.poi, done and "togPoiDone" or "togPoi", done and look.poiDone or look.poi)
            -- just done by all: the icon pops with a glow, like the game's tracker
            if done and b.wasDone == false then self:PoiPop(b) end
            b.wasDone = done
            b.title:SetPoint("TOPLEFT", tx() + TRACK_INDENT, -5)
            -- the icon just left of where the game's frame begins (as there)
            b.poiBase:ClearAllPoints()
            b.poiBase:SetPoint("CENTER", b, "TOPLEFT", tx() + 1, -11)
            b.titleBtn:SetPoint("TOPLEFT", 0, -1)
            if look.titleFont then b.title:SetFont(unpack(look.titleFont)) else b.title:SetFontObject(look.titleObj) end
            -- glows in the tracker's art: behind the title (new, done, waiting) and under a line (progress)
            if not b.trackerGlow then
                b.trackerGlow = true
                ns.SetAtlas(b.glow, "togBarGlow", { "ui-questtracker-objfx-barglow" })
                b.glow:SetBlendMode("ADD")
                b.glow:ClearAllPoints()
                b.glow:SetPoint("TOPLEFT", -8, 4)
                b.glow:SetPoint("RIGHT", 0, 0)
                b.glow:SetHeight(28)
                b.glow:SetVertexColor(1, 0.82, 0.3)
                ns.SetAtlas(b.poiGlow, "togPoiGlow", { "ui-questpoi-outerglow" })
            end
        else
            if b.trackerGlow then
                b.trackerGlow = nil
                b.glow:SetBlendMode("BLEND")
                b.glow:ClearAllPoints()
                b.glow:SetAllPoints()
                b.glow:SetColorTexture(1, 0.82, 0.3, 1)
            end
            b.poiBase:Hide()
            b.poi:Hide()
            b.title:SetPoint("TOPLEFT", 0, -7)
            b.titleBtn:SetPoint("TOPLEFT", 0, -3)
            b.title:SetFontObject(GameFontNormal)
        end
        local right = (leader and n > 1) and -40 or -22
        b.title:SetPoint("RIGHT", right, 0)
        b.titleBtn:SetPoint("RIGHT", right, 0)
        -- "[25] Title", "[25+]" for group quests, as the game's tracker writes it
        local q = T.mine[id]
        local lvl = q and tonumber(q.level)
        b.title:SetText((lvl and lvl > 0 and ("[" .. lvl .. (q.elite and "+" or "") .. "] ") or "") .. (T.TitleOf(id) or ""))
        b.title:SetTextColor(T.TitleColor(id))
        b.hide:SetShown(leader and not b.folding and true or false)
        b.up:SetShown(leader and not b.folding and n > 1 and true or false)
        -- the X: the game's golden X in the tracker look, its red X in the own window (both in their own colours)
        if b.hide.lookTracker ~= tracker then
            b.hide.lookTracker = tracker
            for _, t in ipairs({ b.hide.tex, b.hide.hl }) do
                t:SetDesaturated(false); t:SetVertexColor(1, 1, 1)
                if tracker or not ns.SetAtlas(t, ICON_HIDE[1], ICON_HIDE[2]) then t:SetTexture(ICON_HIDE[3]); t:SetTexCoord(0, 1, 0, 1) end
            end
        end
        -- waiting for the others to turn it in: red pulse, the note kept up to date
        local w = self.watch[id]
        alarmPulse(b, w and w.alarm and not b.folding)
        if w and w.alarm and self.notes and self.notes[id] and self.notes[id]:IsShown() then self:ShowTurnInNote(id) end
        b.lastProg = b.lastProg or {}
        local look = tracker and self:TrackerLook()
        local width = f.content:GetWidth()
        -- each member's state: still at it (with the counts), or a word (done, lacks it, turned in, no addon)
        local people = {}
        for _, name in ipairs(names) do
            local q = name == me() and self.mine[id] or (self.members[name] and self.members[name].quests[id])
            local known = name == me() or self.members[name] or ns.Comm.seen[name]
            local gaveIn = self.turnedIn[name] and self.turnedIn[name][id]
            local word
            if not q and gaveIn then word = "|cff20ff20" .. ns.L.TOG_TURNEDIN .. "|r"
            elseif not known then word = "|cff9d9d9d" .. ns.L.TOG_NOADDON .. "|r"
            elseif not q then word = "|cff9d9d9d" .. ns.L.TOG_LACKS .. "|r"
            elseif q.done then word = "|cff20ff20" .. ns.L.TOG_DONE .. "|r" end
            local parts = {}
            if not word then for have, need in tostring(q.prog or ""):gmatch("(%d+)/(%d+)") do parts[#parts + 1] = { tonumber(have), tonumber(need) } end end
            people[#people + 1] = { name = name, word = word, parts = parts, prog = q and q.prog }
        end
        -- The lines: with the quest's goals known, each member still at it gets their name and below it their goals
        -- ("- Kobold Vermin slain: 3/10") - so each number says what it counts. A goal everyone has in full glows
        -- once and then leaves the list. Who is done (or lacks it) gets one line ("Name: done"). Goals not known
        -- (not in your log): one line per member with the counts, as before.
        local _, goals = T.WhatToDo(id)
        local lines = {}
        local busy = {}
        for _, p in ipairs(people) do if not p.word then busy[#busy + 1] = p end end
        local byGoal = #goals > 0 and #busy > 0
        if byGoal then for _, p in ipairs(busy) do if #p.parts ~= #goals then byGoal = false end end end
        if byGoal then
            -- goals done by everyone: shown a moment longer (they glow), then they fold up and are left out
            b.goalDone = b.goalDone or {}
            local now = GetTime()
            local size = {}   -- [gi] = 1 shown, 0..1 folding, 0 gone
            local animate = ns.db.panel.animations ~= false
            for gi in ipairs(goals) do
                local all = true
                for _, p in ipairs(busy) do if p.parts[gi][1] < p.parts[gi][2] then all = false end end
                size[gi] = 1
                if not all then
                    b.goalDone[gi] = nil
                else
                    b.goalDone[gi] = b.goalDone[gi] or now
                    local t = now - b.goalDone[gi] - T.GOAL_FADE
                    if t >= 0 then size[gi] = (animate and t < T.GOAL_FOLD) and (1 - t / T.GOAL_FOLD) or 0 end
                    T.GoalTicker(b)
                end
            end
            for _, p in ipairs(busy) do
                lines[#lines + 1] = { who = p.name, key = p.name }
                for gi, g in ipairs(goals) do
                    if size[gi] > 0 then
                        local have, need = p.parts[gi][1], p.parts[gi][2]
                        lines[#lines + 1] = { goal = g.text, member = p.name, sub = true, key = p.name .. "#" .. gi, size = size[gi],
                            text = (have >= need and "|cff20ff20" or "") .. have .. "/" .. need .. (have >= need and "|r" or "") }
                    end
                end
            end
            for _, p in ipairs(people) do if p.word then lines[#lines + 1] = { name = p.name, text = p.word, key = p.name } end end
        else
            for _, p in ipairs(people) do
                lines[#lines + 1] = { name = p.name, key = p.name, text = p.word or tostring(p.prog or ""):gsub(",", "  ·  ") }
            end
        end
        local k, acc = 0, 0
        for _, ln in ipairs(lines) do
            k = k + 1
            local r = row(b, k)
            local name = ln.name or ln.who
            local size = ln.size or 1
            -- in the tracker look the lines sit right under their title, the space goes between the quests (law of
            -- proximity: what belongs together stands together)
            local yy = (tracker and -TRACK_TITLE or -HEAD - 6) - acc
            acc = acc + ROW * size
            local left = (tracker and (tx() + TRACK_INDENT) or 6) + (ln.sub and 12 or 0)
            r.icon:ClearAllPoints(); r.icon:SetPoint("TOPLEFT", left, yy)
            r.name:ClearAllPoints()
            r.prog:ClearAllPoints()
            r.dash:ClearAllPoints()
            local fonts = { r.dash, r.name, r.prog }
            if tracker then
                for _, fs in ipairs(fonts) do
                    if look.lineFont then fs:SetFont(unpack(look.lineFont)) else fs:SetFontObject(look.lineObj) end
                end
            else
                for _, fs in ipairs(fonts) do fs:SetFontObject(GameFontHighlightSmall) end
            end
            local grey = tracker and look.lineColor or { 0.82, 0.82, 0.82 }
            local text = ln.text or ""
            if ln.goal then
                -- one of the member's goals: "- Kobold Vermin slain: 3/10" (the count right of the window, own window)
                r.icon:Hide()
                r.dash:SetPoint("TOPLEFT", left, yy - 1); r.dash:Show()
                r.dash:SetTextColor(unpack(grey))
                r.name:SetPoint("TOPLEFT", r.dash, "TOPRIGHT", 2, 0)
                r.name:SetText(ln.goal .. (tracker and ":" or ""))
                r.name:SetTextColor(unpack(grey))
                if tracker then r.prog:SetPoint("LEFT", r.name, "RIGHT", 4, 0) else r.prog:SetPoint("TOPRIGHT", 0, yy) end
                r.member = nil
                r.far:Hide()
            else
                if tracker then
                    -- "Name:" over the member's goals, or "-Name: done" for one who is not at it
                    r.icon:Hide()
                    if ln.who then
                        r.dash:Hide()
                        r.name:SetPoint("TOPLEFT", left, yy - 1)
                    else
                        r.dash:SetPoint("TOPLEFT", left, yy - 1); r.dash:Show()
                        r.dash:SetTextColor(unpack(grey))
                        r.name:SetPoint("TOPLEFT", r.dash, "TOPRIGHT", 1, 0)
                    end
                    r.prog:SetPoint("LEFT", r.name, "RIGHT", 4, 0)
                else
                    r.dash:Hide()
                    r.icon:Show()
                    classIcon(r.icon, name)
                    r.name:SetPoint("LEFT", r.icon, "RIGHT", 4, 0)
                    r.prog:SetPoint("TOPRIGHT", 0, yy)
                end
                r.name:SetText(T.ShowName(name, width) .. ((tracker or ln.who) and ":" or "")); r.name:SetTextColor(classColor(name))
                r.member = name
                -- no answer from them: what we have may be old, so it is grey with a "?"
                local note, stale = self:RowNote(name)
                local known = name == me() or self.members[name] or ns.Comm.seen[name]
                if stale and known and text ~= "" then
                    text = "|cff9d9d9d" .. text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") .. " ?|r"
                end
                r.far:SetText(note or ns.L.TOG_TOO_FAR)
            end
            -- new progress: the line lights up
            if b.lastProg[ln.key] and b.lastProg[ln.key] ~= text and not b.new then flash(r.flash, tracker and 0.9 or 0.35, tracker and 0.9 or 1.2) end
            b.lastProg[ln.key] = text
            r.prog:SetText(text)
            r.prog:SetTextColor(unpack(tracker and grey or { 1, 1, 1 }))
            -- nothing runs past the edge: the name (or goal) gets shorter, else cut; the counts end at the edge
            local progW = math.min(r.prog:GetStringWidth() or 0, width - left - 60)
            local room = width - left - 16 - progW - 12
                - (r.member and r.member ~= me() and ((r.far:GetStringWidth() or 0) + 6) or 0)
            if name and (r.name:GetStringWidth() or 0) > room then r.name:SetText(T.ShowName(name, 0) .. ((tracker or ln.who) and ":" or "")) end
            r.name:SetWidth(math.max(30, math.min((r.name:GetStringWidth() or 0) + 2, room)))
            r.prog:SetWidth(progW + 2)
            r.prog:SetWordWrap(false)
            r.flash:ClearAllPoints()
            if tracker then
                -- the tracker's line glow under the row
                if not r.trackerFlash then
                    r.trackerFlash = true
                    ns.SetAtlas(r.flash, "togLineGlow", { "ui-questtracker-objfx_lineglow" })
                    r.flash:SetBlendMode("ADD")
                end
                r.flash:SetPoint("TOPLEFT", left - 6, yy - ROW + 4); r.flash:SetPoint("RIGHT"); r.flash:SetHeight(8)
            else
                if r.trackerFlash then r.trackerFlash = nil; r.flash:SetBlendMode("BLEND"); r.flash:SetColorTexture(1, 0.82, 0.3, 1) end
                r.flash:SetPoint("TOPLEFT", 0, yy + 2); r.flash:SetPoint("RIGHT"); r.flash:SetHeight(ROW)
            end
            r.name:Show(); r.prog:Show()
            -- a folding line fades as it shrinks
            for _, part in ipairs({ r.name, r.prog, r.dash, r.icon }) do part:SetAlpha(size) end
        end
        for x = k + 1, #b.rows do b.rows[x].name:Hide(); b.rows[x].prog:Hide(); b.rows[x].icon:Hide(); b.rows[x].far:Hide(); b.rows[x].dash:Hide() end
        b.full = tracker and (TRACK_TITLE + acc + TRACK_GAP) or (HEAD + 10 + acc)
        b:Show()
        if b.new then
            -- a new quest unfolds and glows
            b.new = false
            b:SetHeight(0.1)
            b:SetAlpha(0)
            glide(b, b.full)
            flash(b.glow, peak(b, 0.28), 1.6)
        elseif not b.folding and not b:GetScript("OnUpdate") then
            b:SetHeight(b.full)
        end
    end
    for id, b in pairs(f.blocks) do if not shown[b] then b:Hide(); f.blocks[id] = nil end end
    -- no quest followed yet
    -- the hint to the "+" only when there is something to pick
    f.empty:SetText(#self:Pickable() == 0 and ns.L.TOG_NONE or leader and ns.L.TOG_NONE_LEADER or ns.L.TOG_NONE_MEMBER)
    f.empty:SetShown(#ids == 0)
    -- placed and sized first: the XP bars are drawn as wide as the window is now (in the tracker's place on the first
    -- draw it was still as wide as the own window, the bars stuck out past the screen's edge)
    if tracker then
        self:PlaceAsTracker(f)
    else
        local pos = d.pos
        f:ClearAllPoints()
        if pos then f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", pos[1], pos[2]) else f:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -260, -260) end
        if not f.sizing then f:SetWidth(d.width or W) end
    end
    f.content:SetWidth(math.max(10, f:GetWidth() - 2 * padX()))
    -- the group's XP section
    if xpList then
        f.xp.head:SetText(ns.L.SEC_GROUPXP)
        f.xp.head:SetShown(not tracker)
        f.xp.sec:SetShown(tracker)
        f.xp.line:SetShown(not tracker)
        f.xp.host:ClearAllPoints()
        f.xp.host:SetPoint("TOPLEFT", tracker and tx() or 0, tracker and -TRACK_SEC or -20)
        f.xp.host:SetPoint("RIGHT")
        if tracker then f.xp.sec:Update(ns.L.SEC_GROUPXP) end
        if tracker and T.Folded("xp") then
            -- folded: only its header
            f.xp.host:Hide()
            ns.GroupXP.HideRows(f.xp.host)
            f.xp:SetHeight(TRACK_SEC)
        else
            f.xp.host:Show()
            local h = ns.GroupXP:Render(f.xp.host, xpList, f.content:GetWidth() - (tracker and tx() or 0))
            f.xp.host:SetHeight(h)
            f.xp:SetHeight((tracker and TRACK_SEC or 20) + h + (tracker and 0 or 6))
        end
        f.xp:Show()
    else
        f.xp:Hide()
        if ns.GroupXP then ns.GroupXP.HideRows(f.xp.host) end
    end
    local without = self:WithoutAddon()
    f.foot:SetText(#without > 0 and ns.L.TOG_WITHOUT:format(table.concat(without, ", ")) or "")
    f.content:SetWidth(math.max(10, f:GetWidth() - 2 * padX()))
    self:Layout()
    if tracker then ns.UI.Unskin(f) else ns.UI.Skin(f) end
    f:Show()
    self:PlacePopover()   -- follows the window's width and height
    self:FadeTracker(tracker)
    self:UpdatePopover()
    self:UpdateRange()
    -- the quest items' clicks over their symbols (again when the blocks have glided into place)
    self:SyncItemButtons()
    if C_Timer and not self.itemSyncSoon then
        self.itemSyncSoon = true
        C_Timer.After(0.6, function() T.itemSyncSoon = nil; ns.Debug.Call("Together", T.SyncItemButtons, T) end)
    end
    -- the distance is looked at again every two seconds while the window is up
    if not self.rangeTicker and C_Timer.NewTicker then
        self.rangeTicker = C_Timer.NewTicker(2, function()
            ns.Debug.Call("Together", T.UpdateRange, T)
            ns.Debug.Call("Together", T.SyncItemButtons, T)
            -- in the objectives' place: follow them when Edit Mode moved or resized them
            local fr = T.frame
            if fr and fr:IsShown() and T.AsTracker() then ns.Debug.Call("Together", function() T:PlaceAsTracker(fr); T:Layout() end) end
        end)
    end
end

-- a hidden quest folds away at once; one finished by everyone first pulses golden three times, so it is seen
-- the quest icon pops when everyone is done: a little bigger with the game's glow behind it, then back
function T:PoiPop(b)
    if ns.db.panel.animations == false then return end
    b.poiFx = b.poiFx or CreateFrame("Frame", nil, b)
    local t = 0
    b.poiFx:SetScript("OnUpdate", function(s, elapsed)
        t = t + elapsed
        local k = math.min(1, t / 0.6)
        local sz = TRACK_POI * (1 + 0.3 * math.sin(math.pi * k))
        b.poiBase:SetSize(sz, sz); b.poi:SetSize(sz * 0.75, sz * 0.75)
        b.poiGlow:SetAlpha(math.sin(math.pi * k) * 0.9)
        if k >= 1 then s:SetScript("OnUpdate", nil); b.poiBase:SetSize(TRACK_POI, TRACK_POI); b.poi:SetSize(TRACK_POI * 0.75, TRACK_POI * 0.75); b.poiGlow:SetAlpha(0) end
    end)
end

function T:Fold(id, finished)
    local f = self.frame
    local b = f and f.blocks[id]
    if not (b and b:IsShown()) then self:Changed() return end
    b.folding = true
    b.hide:Hide()
    local function away()
        glide(b, 0, function()
            b:Hide()
            f.blocks[id] = nil
            T:Changed()
        end)
    end
    if not finished or ns.db.panel.animations == false then away() return end
    -- the rows show "done" while it pulses
    self:UpdateWindow()
    local t, secs = 0, 1.8
    -- stop the glow of a fresh quest (it runs on its own frame; textures have no scripts)
    if b.glow.ticker then b.glow.ticker:SetScript("OnUpdate", nil) end
    local ticker = b.pulser or CreateFrame("Frame")
    b.pulser = ticker
    ticker:SetScript("OnUpdate", function(s, elapsed)
        t = t + elapsed
        local k = math.min(1, t / secs)
        b.glow:SetAlpha(peak(b, 0.32 * (0.5 - 0.5 * math.cos(k * 3 * 2 * math.pi))))   -- three pulses
        if k >= 1 then s:SetScript("OnUpdate", nil); b.glow:SetAlpha(0); away() end
    end)
end

-- Something changed: the window, the panel element and Blizzard's tracker follow. Gathered: messages from the group
-- come in bursts (a bundle of quests, XP and bags at a level up), and drawing everything for each of them cost up to
-- 60 ms at once - now it is drawn once, a tenth of a second after the first change. (immediate: at once, for tests)
function T:Changed()
    if self.immediate then return self:ChangedNow() end
    if self.changedPending then return end
    self.changedPending = true
    C_Timer.After(0.1, function()
        T.changedPending = false
        ns.Debug.Call("Together:Changed", T.ChangedNow, T)
    end)
end

-- The game's own quest tracking: the group's active quests in your log are tracked ("Track quest") and the first one
-- becomes the game's focused quest (it shows its way, like clicking it in the tracker). Setting trackActive. Only what
-- the addon tracked is untracked again; the focus is set only when the first quest changes, so picking another one
-- yourself stays until the leader changes the order.
local function logIndex(id)
    if C_QuestLog and C_QuestLog.GetLogIndexForQuestID then return readable(C_QuestLog.GetLogIndexForQuestID(id)) end
    if GetQuestLogIndexByID then local i = readable(GetQuestLogIndexByID(id)); return i and i > 0 and i or nil end
end
local function watched(id)
    if C_QuestLog and C_QuestLog.GetQuestWatchType then return C_QuestLog.GetQuestWatchType(id) ~= nil end
    local i = logIndex(id)
    if i and IsQuestWatched then return readable(IsQuestWatched(i)) and true or false end
    return false
end
local function watch(id, on)
    if C_QuestLog and C_QuestLog.AddQuestWatch then
        if on then C_QuestLog.AddQuestWatch(id) else C_QuestLog.RemoveQuestWatch(id) end
        return
    end
    local i = logIndex(id)
    if not i then return end
    if on and AddQuestWatch then AddQuestWatch(i) elseif not on and RemoveQuestWatch then RemoveQuestWatch(i) end
end

function T:SyncTracking()
    -- Not in combat: tracking and the focus make the game redraw its map pins at once, and from our code that is
    -- blocked in combat (ADDON_ACTION_BLOCKED "SetPassThroughButtons"). Done after the fight instead.
    if InCombatLockdown and InCombatLockdown() then self.trackingPending = true; return end
    self.trackingPending = nil
    -- kept apart from the group's state: when the group ends, what the addon tracked is still untracked
    local d = db()
    d.ourWatch = d.ourWatch or {}
    local st = d
    local want = {}
    local on = db().enabled and db().trackActive ~= false and self.InGroup() and not self.testing
    local first
    if on then
        for _, id in ipairs(self:ActiveOrdered()) do
            if self.mine[id] and self:Shown(id) then
                want[id] = true
                first = first or id
            end
        end
    end
    local log = {}
    for id in pairs(want) do
        if not watched(id) then
            local ok = pcall(watch, id, true)
            if ok then st.ourWatch[id] = true end
            log[#log + 1] = "+" .. id
        end
    end
    for id in pairs(st.ourWatch) do
        if not want[id] then
            if self.mine[id] then pcall(watch, id, false); log[#log + 1] = "-" .. id end
            st.ourWatch[id] = nil
        end
    end
    -- the first quest: the game's focus, set when it changes
    if first and first ~= self.focus and C_SuperTrack and C_SuperTrack.SetSuperTrackedQuestID then
        pcall(C_SuperTrack.SetSuperTrackedQuestID, first)
        log[#log + 1] = "focus " .. first
    end
    self.focus = first
    if #log > 0 then ns.Debug.Set("togTracking", { at = date("%H:%M:%S"), did = table.concat(log, " ") }) end
end

function T:ChangedNow()
    if ns.Elements and ns.Elements.UpdateTexts then ns.Elements:UpdateTexts() end
    ns.Debug.Call("Together:Window", T.UpdateWindow, T)
    ns.Debug.Call("Together:Tracker", T.CheckTracker, T)
    ns.Debug.Call("Together:Tracking", T.SyncTracking, T)
end

-- Blizzard's quest tracker ---------------------------------------------------------------------------------------
-- In a group where most members use this addon (you included), the game's own quest tracker folds up (setting
-- minimizeTracker): our window shows the group's quests. It unfolds again when that is no longer so, but only if we
-- folded it (not if you did). Not in combat (the game may not allow it then): after the fight.

-- how many in the group use the addon (you included), and how big the group is
function T:AddonShare()
    local roster, n, users = self.Roster(), 1, 1
    for name in pairs(roster) do
        n = n + 1
        if self.members[name] or ns.Comm.seen[name] or (ns.GroupXP and ns.GroupXP.members[name]) then users = users + 1 end
    end
    return users, n
end

local function tracker() return rawget(_G, "ObjectiveTrackerFrame") end

function T:CheckTracker()
    local d = db()
    local users, n = self:AddonShare()
    local want = d.enabled and d.minimizeTracker and not self.AsTracker() and self.InGroup() and not self.testing and n > 1 and users * 2 > n
    self.trackerMinimized = want or nil
    self:ApplyTrackerAlpha()
    -- the old quest watch of classic clients has no protected parts: hidden as before
    local qw = not tracker() and rawget(_G, "QuestWatchFrame")
    if qw and not (InCombatLockdown and InCombatLockdown()) then
        if want and qw:IsShown() then qw:Hide(); self.folded = "watch"
        elseif not want and self.folded == "watch" then qw:Show(); self.folded = nil end
    end
end

-- Test -----------------------------------------------------------------------------------------------------
-- Step by step, at your own pace (development copy only): start the test (a made-up partner, nothing sent; the
-- quests are the ones in your log - their real goals, their tooltip - and made-up ones only once those run out), add a quest (it unfolds), update one (a row flashes), finish one (it pulses, then folds away).
-- Every third added quest is missing for the partner (the "missing" section and the element show it).
T.TEST_NAME = "Testpartner"
local TEST_BASE = 900000

function T:Test()
    if self.testing then return self:EndTest() end
    self.saved = { mine = self.mine, members = self.members, state = db().state, turnedIn = self.turnedIn,
        suggestions = self.suggestions }
    self.turnedIn, self.suggestions = {}, {}
    self.testing = true
    -- a clean window: no quest of the real group left in it (not even one still folding away)
    local f = self.frame
    if f then for id, b in pairs(f.blocks) do b:SetScript("OnUpdate", nil); b:Hide(); f.blocks[id] = nil end end
    self.testN = 0
    -- your real quests (in log order), used first: then the window shows what you really have to do
    self.testReal = {}
    local real = self.saved.mine or {}
    local QL = C_QuestLog
    for i = 1, (QL and QL.GetNumQuestLogEntries and QL.GetNumQuestLogEntries() or 0) do
        local info = QL.GetInfo and QL.GetInfo(i)
        local id = info and not info.isHeader and readable(info.questID)
        if id and real[id] and not real[id].done then self.testReal[#self.testReal + 1] = id end
    end
    db().state = nil
    self.mine = {}
    self.members = { [T.TEST_NAME] = { quests = {} } }
    -- the partner's XP for the XP window
    -- (low on arrows, to see the warning)
    if ns.GroupXP then ns.GroupXP.members[T.TEST_NAME] = { level = 26, xp = 4500, max = 12000, rested = 2000, quest = 2600, new = true,
        free = 3, slots = 64, ammo = 150 } end
    self:Changed()
end

local function copyMine()
    local m = {}
    for id, q in pairs(T.mine) do m[id] = { done = q.done, prog = q.prog, title = q.title, zone = q.zone, level = q.level, elite = q.elite } end
    return m
end

-- a progress ("3/10,0/1") with every count at nothing, one step further (never done), or all done
local function eachPart(prog, fn)
    local parts = {}
    for have, need in tostring(prog or ""):gmatch("(%d+)/(%d+)") do parts[#parts + 1] = { tonumber(have), tonumber(need) } end
    if #parts == 0 then parts[1] = { 0, 10 } end
    fn(parts)
    local out = {}
    for i, p in ipairs(parts) do out[i] = p[1] .. "/" .. p[2] end
    return table.concat(out, ",")
end
T.TestZero = function(prog) return eachPart(prog, function(ps) for _, p in ipairs(ps) do p[1] = 0 end end) end
T.TestDone = function(prog) return eachPart(prog, function(ps) for _, p in ipairs(ps) do p[1] = p[2] end end) end
T.TestStep = function(prog)
    return eachPart(prog, function(ps)
        for _, p in ipairs(ps) do
            if p[1] < p[2] - 1 then p[1] = math.min(p[2] - 1, p[1] + math.random(1, math.max(1, math.ceil(p[2] / 4)))) return end
        end
    end)
end

function T:TestAdd()
    if not self.testing then return end
    self.testN = self.testN + 1
    local m = copyMine()
    local realId = self.testReal and self.testReal[self.testN]
    local id
    if realId then
        -- one of your quests, as it stands in your log (the partner starts it from nothing)
        local q = self.saved.mine[realId]
        id = realId
        m[id] = { done = false, prog = q.prog ~= "" and q.prog or "0/1", title = q.title, zone = q.zone, level = q.level, elite = q.elite }
    else
        id = TEST_BASE + self.testN
        -- test quests in two zones (the one you are in and a made-up one), to see the zone grouping
        local zone = self.testN % 2 == 1 and readable(GetRealZoneText and GetRealZoneText()) or ns.L.TOG_TEST_ZONE
        m[id] = { done = false, prog = "0/10", title = ns.L.TOG_TEST_QUEST:format(self.testN), zone = zone }
        T.todo[id] = { goals = { { text = ns.L.TOG_TEST_GOAL, need = 10 } } }
    end
    self:ApplyMine(m)
    if self.testN % 3 ~= 0 then
        self:OnQuest(T.TEST_NAME, id, false, T.TestZero(m[id].prog))
        self:Pick(id, true)
    else
        -- every third: the partner suggests it to you (the popover beside the window)
        self:OnSuggest(T.TEST_NAME, id)
    end
    self:Changed()
end

-- the shown quests not done yet, oldest first
local function openTests()
    local out, st = {}, state()
    for id in pairs(st.active) do if T.mine[id] and not T.mine[id].done then out[#out + 1] = id end end
    table.sort(out)
    return out
end

function T:TestUpdate()
    if not self.testing then return end
    local open = openTests()
    if #open == 0 then return end
    -- the partner gains some XP as well
    local gx = ns.GroupXP and ns.GroupXP.members[T.TEST_NAME]
    if gx then gx.xp = math.min(gx.max - 1, gx.xp + math.random(300, 900)); ns.GroupXP:Update() end
    local id = open[math.random(#open)]
    self.testFlip = not self.testFlip
    local step = T.TestStep
    local partner = self.members[T.TEST_NAME].quests[id]
    if self.testFlip and partner then
        self:OnQuest(T.TEST_NAME, id, false, step(partner.prog))
    else
        local m = copyMine()
        m[id].prog = step(m[id].prog)
        self:ApplyMine(m)
    end
end

-- every member reaches one goal of a quest in full (not the last): to see it glow and leave the list
function T:TestGoal()
    if not self.testing then return end
    local partners = self.members[T.TEST_NAME].quests
    for _, id in ipairs(openTests()) do
        local mine, theirs = self.mine[id], partners[id]
        if mine and theirs and not mine.done and not theirs.done then
            local a, c = {}, {}
            for have, need in tostring(mine.prog or ""):gmatch("(%d+)/(%d+)") do a[#a + 1] = { tonumber(have), tonumber(need) } end
            for have, need in tostring(theirs.prog or ""):gmatch("(%d+)/(%d+)") do c[#c + 1] = { tonumber(have), tonumber(need) } end
            local open = 0
            for i in ipairs(a) do if c[i] and (a[i][1] < a[i][2] or c[i][1] < c[i][2]) then open = open + 1 end end
            if #a >= 2 and #a == #c and open >= 2 then
                for i in ipairs(a) do
                    if a[i][1] < a[i][2] or c[i][1] < c[i][2] then
                        a[i][1], c[i][1] = a[i][2], c[i][2]
                        break
                    end
                end
                local function join(t) local o = {} for i, v in ipairs(t) do o[i] = v[1] .. "/" .. v[2] end return table.concat(o, ",") end
                self:OnQuest(T.TEST_NAME, id, false, join(c))
                local m = copyMine()
                m[id].prog = join(a)
                self:ApplyMine(m)
                return id
            end
        end
    end
    print("|cffffd100" .. ns.title .. "|r: " .. ns.L.TOG_TEST_GOAL_NONE)
end

function T:TestFinish()
    if not self.testing then return end
    local id = openTests()[1]
    if not id then return end
    local m = copyMine()
    local partner = self.members[T.TEST_NAME].quests[id]
    if partner then self:OnQuest(T.TEST_NAME, id, true, T.TestDone(partner.prog)) end
    m[id].done, m[id].prog = true, T.TestDone(m[id].prog)
    self:ApplyMine(m)
end

-- the shown quests both hold, oldest first (to turn in)
local function sharedTests()
    local out, st = {}, state()
    local partner = T.members[T.TEST_NAME] and T.members[T.TEST_NAME].quests or {}
    for id in pairs(st.active) do if T.mine[id] and partner[id] then out[#out + 1] = id end end
    table.sort(out)
    return out
end

-- the partner turns in a quest you still hold: after a few seconds (60 for real) the reminder comes
-- the partner walks away or comes back (to see "too far away")
function T:TestFar()
    if not self.testing then return end
    self.testFar = not self.testFar
    self:UpdateRange()
end

function T:TestPartnerTurnIn()
    if not self.testing then return end
    local id = sharedTests()[1]
    if not id then return end
    self.members[T.TEST_NAME].quests[id] = nil
    self:OthersTurnIn(T.TEST_NAME, id)
    self:CheckDone(id)
    self:Changed()
end

-- you turn in a shown quest: if the partner still holds it, the reminder comes; if not, it folds away
function T:TestMyTurnIn()
    if not self.testing then return end
    local st, id = state(), nil
    for qid in pairs(st.active) do if self.mine[qid] and (not id or qid < id) then id = qid end end
    if not id then return end
    self:MyTurnIn(id)
    local m = copyMine()
    m[id] = nil
    self:ApplyMine(m)
end

function T:EndTest()
    if not self.testing then return end
    for id in pairs(self.watch) do self:StopAlarm(id, true) end
    self.testing = false
    local f = self.frame
    if f then for id, b in pairs(f.blocks) do b:Hide(); f.blocks[id] = nil end end
    self.mine, self.members, db().state = self.saved.mine, self.saved.members, self.saved.state
    self.turnedIn = self.saved.turnedIn or {}
    self.suggestions = self.saved.suggestions or {}
    if ns.GroupXP then ns.GroupXP.members[T.TEST_NAME] = nil; ns.GroupXP:Update() end
    self.saved = nil
    self:Changed()
end

-- Events --------------------------------------------------------------------------------------------------

local pending
local function scanSoon()
    if pending then return end
    pending = true
    C_Timer.After(0.5, function()
        pending = false
        if T.testing then return end   -- the test's made-up log stays until it ends
        ns.Debug.Call("Together", function() T:ApplyMine(T.Scan()) end)
    end)
end

-- a quest you turned in already (the game remembers it)
local function turnedIn(id)
    local f = (C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted) or IsQuestFlaggedCompleted
    if not f then return false end
    local ok, yes = pcall(f, id)
    return ok and readable(yes) and true or false
end

-- A quest someone reports that is not in your list: you hold it after all (under a folded header) -> looked at
-- again; you turned it in already -> the group is told (D|id), so it shows "turned in" instead of "lacks it".
local toldDone = {}
function T:CheckHeld(id)
    local QL = C_QuestLog
    if self.mine[id] or self.testing then return end
    if T.InLog(id) then scanSoon() return end
    if turnedIn(id) and GetTime() - (toldDone[id] or -60) > 30 then
        toldDone[id] = GetTime()
        ns.Comm:SendGroup("D", id)
    end
end

-- what the group looks like, for the debug data (who counts as a member)
function T:Describe()
    local r = {}
    for name, unit in pairs(self.Roster()) do r[#r + 1] = name .. "=" .. tostring(unit) .. ":" .. tostring(T.ClassOf(name)) end
    ns.Debug.Set("togetherRoster", { me = me(), group = IsInGroup and IsInGroup() or false, raid = IsInRaid and IsInRaid() or false,
        members = r })
end

function T:RosterChanged()
    self:Describe()
    if not self.InGroup() then
        -- the group is over: everything of it forgotten
        self.members, self.blocked, self.turnedIn, self.watch = {}, {}, {}, {}
        self.suggestions, self.suggested = {}, {}
        for _, n in pairs(self.notes or {}) do n:Hide() end
        db().state = nil
        self:Changed()
        return
    end
    -- another leader (a new group, or logged in into another one): the old group's list is not this group's. The new
    -- leader keeps theirs (they had the group's list) and sends it; the others wait for it.
    local leader = self.Leader() and me() or nil
    if not leader then
        for name, unit in pairs(self.Roster()) do
            if unit ~= "test" and UnitIsGroupLeader and readable(UnitIsGroupLeader(unit)) then leader = name end
        end
    end
    local st = state()
    local names = {}
    for name in pairs(self.Roster()) do names[#names + 1] = name end
    -- the same group: most of the members we knew are still in it (a leader promoted in it keeps the list)
    local same = false
    if type(st.members) == "table" and #st.members > 0 then
        local now, still = {}, 0
        for _, n in ipairs(names) do now[n] = true end
        for _, n in ipairs(st.members) do if now[n] then still = still + 1 end end
        same = still * 2 >= #st.members and still > 0
    end
    if leader and st.leader ~= leader then
        if st.leader and not (leader == me() and same) then
            ns.Debug.Set("togNewGroup", { old = st.leader, new = leader, same = same, at = date("%H:%M:%S") })
            db().state = nil
            st = state()
            self:Changed()
        end
        st.leader = leader
    end
    st.members = names
    -- members who left
    local roster = self.Roster()
    for name in pairs(self.members) do if not roster[name] then self.members[name] = nil end end
    for name in pairs(self.blocked) do if not roster[name] then self.blocked[name] = nil end end
    for name in pairs(self.turnedIn) do if not roster[name] then self.turnedIn[name] = nil end end
    self:AskAll()
    self:SendAll()
    self:Changed()
end

ns.OnLogin(function()
    if not ns.Comm then return end
    ns.Comm:On("Q", function(f, _, sender)
        local id = tonumber(f[1])
        if id and db().enabled then T:OnQuest(sender, id, f[2] == "1", f[3] or ""); T:CheckHeld(id) end
    end)
    ns.Comm:On("R", function(f, _, sender) local id = tonumber(f[1]); if id then T:OnRemoved(sender, id) end end)
    ns.Comm:On("H", function(f, _, sender) local id = tonumber(f[1]); if id then T:OnHidden(sender, id) end end)
    -- asked for everything (someone joined or logged in): answered always, even right after our own SendAll
    -- Y|name: only that member is asked (their list no longer matched); everything and our check go back
    ns.Comm:On("Y", function(f)
        if not db().enabled or (f[1] and f[1] ~= "" and f[1] ~= me()) then return end
        -- several members asking at once (joining): one full list answers them all
        T:SendAll(GetTime() - (T.lastAll or -10) >= 4); T:SendActive(); T:SendBeat()
    end)
    ns.Comm:On("C", function(f, _, sender) if db().enabled then T:OnBeat(sender, f[1]) end end)
    ns.Comm:On("Z", function(_, _, sender) if db().enabled then T:OnFullStart(sender) end end)
    ns.Comm:On("E", function(f, _, sender) if db().enabled then T:OnFullEnd(sender, f[1]) end end)
    ns.Comm:On("O", function(f, _, sender) T:OnOrder(sender, f[1]) end)
    ns.Comm:On("P", function(f, _, sender) local id = tonumber(f[1]); if id then T:OnPicked(sender, id) end end)
    ns.Comm:On("G", function(f, _, sender) local id = tonumber(f[1]); if id and db().enabled then T:OnSuggest(sender, id) end end)
    ns.Comm:On("J", function(f, _, sender) local id = tonumber(f[1]); if id then T:OnDeclined(sender, id) end end)
    ns.Comm:On("A", function(f, _, sender) T:OnActive(sender, f[1]) end)
    ns.Comm:On("U", function(f, _, sender) local id = tonumber(f[1]); if id then T:OnShare(sender, id, f[2]) end end)
    ns.Comm:On("N", function(f, _, sender) local id = tonumber(f[1]); if id then T:Refused(sender, id, "no") end end)
    ns.Comm:On("B", function(f, _, sender) if db().enabled then T:OnBundle(sender, f[1]) end end)
    ns.Comm:On("T", function(f, _, sender) local id = tonumber(f[1]); if id then T:OthersTurnIn(sender, id) end end)
    ns.Comm:On("K", function(f, _, sender)
        local id = tonumber(f[1])
        if id and fromLeader(sender) then T:StopAlarm(id) end
    end)
    pcall(ns.On, "QUEST_TURNED_IN", function(_, id)
        if readable(id) then T.gone[readable(id)] = true end
        ns.Debug.Call("Together", T.MyTurnIn, T, readable(id))
    end)
    ns.Comm:On("D", function(f, _, sender) local id = tonumber(f[1]); if id then T:OnTurnedIn(sender, id) end end)
    pcall(ns.On, "QUEST_DETAIL", function() ns.Debug.Call("Together", T.QuestDetail, T) end)
    pcall(ns.On, "QUEST_ACCEPTED", function(_, a, b)
        local id = type(b) == "number" and b or readable(a)
        if id then T.gone[id] = nil end
        ns.Debug.Call("Together", T.Accepted, T, a, b)
    end)
    pcall(ns.On, "QUEST_REMOVED", function(_, id) id = readable(id); if id then T.gone[id] = true end end)
    pcall(ns.On, "QUEST_ACCEPT_CONFIRM", function(_, ...) ns.Debug.Call("Together", T.AcceptConfirm, T, ...) end)
    pcall(ns.On, "CHAT_MSG_SYSTEM", function(_, msg) ns.Debug.Call("Together", T.SystemMessage, T, msg) end)
    T.mine = T.Scan()
    -- in the objectives' place: Edit Mode shows the game's objectives to move them; our window steps aside meanwhile
    local em = rawget(_G, "EditModeManagerFrame")
    if em and em.HookScript then
        em:HookScript("OnShow", function() T:Changed() end)
        em:HookScript("OnHide", function() T:Changed() end)
    end
    -- test quests a development copy sent before it kept them to itself: out of the saved group state
    local st0 = db().state
    if type(st0) == "table" then
        for _, set in pairs(st0) do
            if type(set) == "table" then
                for id in pairs(set) do if type(id) == "number" and id >= ns.Comm.TEST_IDS then set[id] = nil end end
            end
        end
    end
    -- What was known of the others before a /reload (kept for 15 minutes): the window is complete at once and only
    -- refreshed by their answers. Members no longer in the group drop out at the roster check below.
    local c = db().cache
    db().cache = nil
    if type(c) == "table" and type(c.at) == "number" and time() - c.at < 900 then
        T.members = type(c.members) == "table" and c.members or {}
        T.turnedIn = type(c.turnedIn) == "table" and c.turnedIn or {}
        if ns.GroupXP and type(c.xp) == "table" then
            for _, m in pairs(c.xp) do m.new = false end
            ns.GroupXP.members = c.xp
        end
        for name, m in pairs(T.members) do
            ns.Comm.seen[name] = GetTime()
            for id in pairs(type(m.quests) == "table" and m.quests or {}) do
                if id >= ns.Comm.TEST_IDS then m.quests[id] = nil end
            end
        end
    end
    pcall(ns.On, "PLAYER_LOGOUT", function()
        if T.testing or not T.InGroup() then return end
        db().cache = { at = time(), members = T.members, turnedIn = T.turnedIn, xp = ns.GroupXP and ns.GroupXP.members }
    end)
    pcall(ns.On, "QUEST_LOG_UPDATE", function() if db().enabled then scanSoon() end end)
    pcall(ns.On, "PLAYER_REGEN_ENABLED", function()
        if T.trackerPending then ns.Debug.Call("Together", T.CheckTracker, T) end
        if T.trackingPending then ns.Debug.Call("Together:Tracking", T.SyncTracking, T) end
        ns.Debug.Call("Together:Share", T.ShareWaiting, T)
        -- the quest items' clicks laid right again after the fight
        ns.Debug.Call("Together", T.SyncItemButtons, T)
    end)
    -- an item's cooldown changed: drawn again
    pcall(ns.On, "BAG_UPDATE_COOLDOWN", function() if T.frame and T.frame:IsShown() then T:Changed() end end)
    if C_Timer.NewTicker then
        T.healthTicker = C_Timer.NewTicker(10, function() ns.Debug.Call("Together:Health", T.Health, T) end)
    end
    pcall(ns.On, "GROUP_ROSTER_UPDATE", function() C_Timer.After(1, function() ns.Debug.Call("Together", T.RosterChanged, T) end) end)
    -- soon after logging in: your log read again (it may not have been there at once) and the group asked
    C_Timer.After(2, function()
        if not T.InGroup() then return end
        if not T.testing then T.mine = T.Scan() end
        ns.Debug.Call("Together", T.RosterChanged, T)
    end)
end)

-- The preview in the options: the window as it looks, drawn the same way, with a made-up partner and two made-up
-- quests, in a loop. It follows the settings while it shows: own window or in the place of Blizzard's objectives,
-- the group's XP in it or apart. "window": the counts go up (a new count lights its line), who has all gets one
-- line "done", done by both: the quest lights up golden (in the tracker look its icon turns). "turnin": the partner
-- turned the first quest in, you not yet: it pulses red, the note beside it asks.
T.PV_PARTNER = { "Mira", "MAGE" }
T.PV_LOOP = 14
-- the made-up quests: the goals' counts needed; per member [quest][goal] = { start, per second }
local PV_QUESTS = { { goals = { { "TOG_PV_GA", 8 }, { "TOG_PV_GB", 5 } } }, { goals = { { "TOG_PV_GC", 6 } } } }
local PV_PACE = {
    { { { 0, 0.9 }, { 2, 0.6 } }, { { 1, 0.3 } } },
    { { { 1, 0.85 }, { 1.5, 0.55 } }, { { 0, 0.25 } } },
}

-- the partner's class, for the rows drawn by the shared code (ClassOf); never for a real member of that name
function T.PreviewClass(name)
    if name == T.PV_PARTNER[1] and not T.Roster()[name] then return T.PV_PARTNER[2] end
end

local function pvMembers() return { me(), T.PV_PARTNER[1] } end
local function pvLevel() local l = UnitLevel and UnitLevel("player"); return (l and l > 0) and l or 20 end

local function pvRow(b, i)
    local r = b.rows[i]
    if r then return r end
    r = {}
    r.flash = b:CreateTexture(nil, "BACKGROUND", nil, 1)
    r.flash:SetAlpha(0)
    r.icon = b:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(12, 12)
    r.name = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.name:SetJustifyH("LEFT")
    r.name:SetWordWrap(false)
    r.prog = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.prog:SetJustifyH("RIGHT")
    r.dash = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.dash:SetText("-")
    b.rows[i] = r
    return r
end

local function pvBlock(f)
    local b = CreateFrame("Frame", nil, f.content)
    b.sep = CreateFrame("Frame", nil, b)
    b.sep:SetPoint("TOPLEFT"); b.sep:SetPoint("TOPRIGHT"); b.sep:SetHeight(1)
    fadeLine(b.sep)
    b.glow = b:CreateTexture(nil, "BACKGROUND")
    b.glow:SetAlpha(0)
    b.title = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    b.title:SetJustifyH("LEFT")
    b.title:SetWordWrap(false)
    b.poiBase = b:CreateTexture(nil, "ARTWORK")
    b.poiBase:SetSize(TRACK_POI, TRACK_POI)
    b.poi = b:CreateTexture(nil, "ARTWORK", nil, 1)
    b.poi:SetSize(TRACK_POI * 0.75, TRACK_POI * 0.75)
    b.poi:SetPoint("CENTER", b.poiBase)
    b.hide = b:CreateTexture(nil, "ARTWORK")
    b.hide:SetSize(14, 14)
    b.hide:SetPoint("TOPRIGHT", 0, -6)
    b.rows = {}
    return b
end

function T.MakePreview(parent)
    local v = CreateFrame("Frame", nil, parent)
    v.bg = v:CreateTexture(nil, "BACKGROUND")
    v.bg:SetAllPoints()
    v.bg:SetColorTexture(0, 0, 0, 0.35)
    v:SetClipsChildren(true)
    local ok, f = pcall(CreateFrame, "Frame", nil, v, "BackdropTemplate")
    if not ok or not f then f = CreateFrame("Frame", nil, v) end
    v.win = f
    -- the own window's title bar, as T:Frame draws it
    f.band = f:CreateTexture(nil, "ARTWORK")
    f.band:SetPoint("TOPLEFT", 8, -8)
    f.band:SetPoint("TOPRIGHT", -8, -8)
    f.band:SetHeight(24)
    f.band:SetColorTexture(1, 1, 1, 1)
    if f.band.SetGradient and CreateColor then
        f.band:SetGradient("VERTICAL", CreateColor(0.55, 0.42, 0.18, 0.05), CreateColor(0.55, 0.42, 0.18, 0.4))
    else
        f.band:SetVertexColor(0.55, 0.42, 0.18, 0.25)
    end
    f.bandLine = CreateFrame("Frame", nil, f)
    f.bandLine:SetPoint("TOPLEFT", f.band, "BOTTOMLEFT")
    f.bandLine:SetPoint("TOPRIGHT", f.band, "BOTTOMRIGHT")
    f.bandLine:SetHeight(1)
    fadeLine(f.bandLine)
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.title:SetPoint("LEFT", f.band, "LEFT", 8, 0)
    local noop = function() end
    local LK = T.ICON_LOCK
    f.lock = iconButton(f, LK[1], LK[2], LK[3], ns.L.TOG_LOCK, noop)
    f.lock:SetPoint("RIGHT", f.band, "RIGHT", -6, 0)
    f.cmp = iconButton(f, ICON_CMP[1], ICON_CMP[2], ICON_CMP[3], ns.L.CMP_OPEN, noop)
    f.grip = f:CreateTexture(nil, "OVERLAY")
    f.grip:SetSize(16, 16)
    f.grip:SetPoint("BOTTOMRIGHT", -9, 9)
    f.grip:SetTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    -- the header bar of the tracker look
    f.thead = CreateFrame("Frame", nil, f)
    f.thead:SetPoint("TOPLEFT", 0, 0)
    f.thead:SetPoint("TOPRIGHT", 0, 0)
    f.thead:SetHeight(TRACK_HEAD - 4)
    f.thead.bg = f.thead:CreateTexture(nil, "BACKGROUND")
    if not ns.SetAtlas(f.thead.bg, "togTrackHead", { "ui-questtracker-primary-objective-header", "Objective-Header" }) then f.thead.bg:SetColorTexture(0, 0, 0, 0.4) end
    f.thead.bg:SetPoint("TOPLEFT", 0, 4)
    f.thead.bg:SetHeight(40)
    f.thead.text = f.thead:CreateFontString(nil, "OVERLAY", rawget(_G, "GameFontNormalMed2") and "GameFontNormalMed2" or "GameFontNormal")
    f.thead.toggle = f.thead:CreateTexture(nil, "ARTWORK")
    f.thead.toggle:SetSize(16, 16)
    f.thead.toggle:SetPoint("RIGHT", -2, 0)
    ns.SetAtlas(f.thead.toggle, "togCollapse", { "ui-questtrackerbutton-collapse-all", "Objective-Tracker-Collapse" })
    f.content = CreateFrame("Frame", nil, f)
    f.xp = CreateFrame("Frame", nil, f.content)
    f.xp.head = f.xp:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.xp.head:SetPoint("TOPLEFT", 0, -4)
    f.xp.host = CreateFrame("Frame", nil, f.xp)
    f.xp.sec = T.SectionHeader(f.xp, "xp")
    f.xp.sec:SetPoint("TOPLEFT", 0, 0)
    f.xp.sec:SetPoint("TOPRIGHT", 0, 0)
    f.xp.sec.toggle:EnableMouse(false)
    f.xp.line = CreateFrame("Frame", nil, f.xp)
    f.xp.line:SetPoint("BOTTOMLEFT"); f.xp.line:SetPoint("BOTTOMRIGHT"); f.xp.line:SetHeight(1)
    fadeLine(f.xp.line)
    f.qhead = T.SectionHeader(f.content, "quests")
    f.qhead.toggle:EnableMouse(false)
    f.blocks = { pvBlock(f), pvBlock(f) }
    -- the note beside the window (turn-in view)
    local okN, n = pcall(CreateFrame, "Frame", nil, v, "BackdropTemplate")
    if not okN or not n then n = CreateFrame("Frame", nil, v) end
    n:SetSize(180, 108)
    n.title = n:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    n.title:SetPoint("TOPLEFT", 14, -14)
    n.title:SetPoint("RIGHT", -14, 0)
    n.title:SetJustifyH("LEFT")
    n.title:SetWordWrap(false)
    n.gave = n:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    n.gave:SetPoint("TOPLEFT", n.title, "BOTTOMLEFT", 0, -8)
    n.gave:SetPoint("RIGHT", -14, 0)
    n.gave:SetJustifyH("LEFT")
    n.open = n:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    n.open:SetPoint("TOPLEFT", n.gave, "BOTTOMLEFT", 0, -4)
    n.open:SetPoint("RIGHT", -14, 0)
    n.open:SetJustifyH("LEFT")
    n.btn = ns.UI.Button(n, 110, 22, nil, true)
    n.btn:SetPoint("BOTTOMRIGHT", -16, 16)
    v.note = n
    v.t, v.last = 0, {}
    v:SetScript("OnUpdate", function(self, elapsed)
        self.t = (self.t + elapsed) % T.PV_LOOP
        -- a setting changed (where it stands, the XP in it or apart): drawn anew in that look
        local d = db()
        local key = tostring(T.AsTracker()) .. tostring(d.xpSeparate)
        if key ~= self.key then T.FillPreview(self, self.width, self.spec) return end
        T.DrawPreview(self)
    end)
    return v
end

-- the made-up state at second t: per quest, per member { counts }, done, turned in
local function pvState(t, turnin)
    local st = {}
    for qi, q in ipairs(PV_QUESTS) do
        st[qi] = {}
        for mi = 1, 2 do
            local m = { parts = {} }
            local all = true
            for gi, g in ipairs(q.goals) do
                local pace = PV_PACE[mi][qi][gi]
                local have = turnin and (qi == 1 and g[2] or math.floor(g[2] / 2))
                    or math.max(0, math.min(g[2], math.floor((t - pace[1]) * pace[2])))
                m.parts[gi] = { have, g[2] }
                if have < g[2] then all = false end
            end
            m.done = all
            m.gaveIn = turnin and qi == 1 and mi == 2
            st[qi][mi] = m
        end
    end
    return st
end

function T.FillPreview(v, width, s)
    v.spec, v.width = s, width or v.width or 300
    v.mode = s and s.mode or "window"
    local d = db()
    local tracker = T.AsTracker()
    v.key = tostring(tracker) .. tostring(d.xpSeparate)
    local f = v.win
    local turnin = v.mode == "turnin"
    local fw = tracker and math.min(250, v.width - 24 - tx()) or math.min(W, v.width - 16)
    if turnin then fw = math.min(fw, v.width - 200) end
    f:SetWidth(fw)
    f:ClearAllPoints()
    if turnin then f:SetPoint("TOPRIGHT", v, "TOPRIGHT", tracker and -tx() or -8, -8)
    else f:SetPoint("TOP", v, "TOP", tracker and -tx() / 2 or 0, -8) end
    -- the look: own window (skinned, title band) or the tracker's (bare, its header art)
    f.band:SetShown(not tracker); f.bandLine:SetShown(not tracker); f.title:SetShown(not tracker)
    f.lock:SetShown(not tracker); f.grip:SetShown(not tracker)
    f.thead:SetShown(tracker)
    f.title:SetText(ns.L.SEC_TOGETHER)
    f.thead.text:SetText(ns.L.SEC_TOGETHER)
    f.cmp:ClearAllPoints()
    f.cmp:SetPoint("RIGHT", tracker and f.thead.toggle or f.lock, "LEFT", -(tracker and 10 or GAP), 0)
    f.content:ClearAllPoints()
    if tracker then
        local look = T:TrackerLook()
        f.thead.bg:SetWidth(fw + tx())
        f.thead.text:ClearAllPoints()
        f.thead.text:SetPoint("LEFT", tx() + 4, 0)
        if look.headFont then f.thead.text:SetFont(unpack(look.headFont)) end
        f.content:SetPoint("TOPLEFT", 0, -TRACK_HEAD)
        f.content:SetWidth(fw)
        ns.UI.Unskin(f)
    else
        f.content:SetPoint("TOPLEFT", PAD, -TOP)
        f.content:SetWidth(fw - 2 * PAD)
        ns.UI.Skin(f)
    end
    -- the note (turn-in view), left of the window
    local n = v.note
    n:SetShown(turnin)
    if turnin then
        n:ClearAllPoints()
        n:SetPoint("TOPRIGHT", f, "TOPLEFT", tracker and -(tx() + 8) or -8, -(tracker and 60 or 80))
        n:SetWidth(math.max(150, v.width - fw - 30 - (tracker and tx() or 0)))
        n.title:SetText(ns.L.TOG_PV_QA)
        n.gave:SetText("|cff20ff20" .. ns.L.TOG_GAVE_IN .. "|r " .. T.PV_PARTNER[1])
        n.open:SetText("|cffff5040" .. ns.L.TOG_NOT_YET .. "|r " .. me())
        n.btn:SetText(ns.L.TOG_GOT_IT)
        ns.UI.Skin(n)
    end
    for _, b in ipairs(f.blocks) do b.last = {}; b.wasDone = nil end
    v.full = 0
    T.DrawPreview(v)
    -- as tall as the most it needs in the loop (the most lines at the start)
    local h = (v.full or 300) + 16
    v.height = h
    return h
end

-- one frame of the scene, drawn like T:UpdateWindow draws the window
function T.DrawPreview(v)
    local f, t = v.win, v.t or 0
    local turnin = v.mode == "turnin"
    local tracker = T.AsTracker()
    local look = tracker and T:TrackerLook()
    local d = db()
    local width = f.content:GetWidth()
    local names = pvMembers()
    local st = pvState(turnin and T.PV_LOOP or t, turnin)
    local animate = ns.db.panel.animations ~= false
    local y = 0
    -- the group's XP: the shared rows (GroupXP), filling slowly
    if not d.xpSeparate and ns.GroupXP then
        local lv = pvLevel()
        local function e(i, name, lvl, share, rested, quest, free, ammo)
            local mx = 1000 + lvl * 100
            return { name = name, level = lvl, xp = math.floor(mx * share), max = mx, rested = math.floor(mx * rested),
                quest = math.floor(mx * quest), free = free, slots = 64, ammo = ammo, self = i == 1 }
        end
        local grow = turnin and 0 or 0.25 * (t / T.PV_LOOP)
        local list = { e(1, names[1], lv, 0.4 + grow, 0.15, 0.08, 31, nil), e(2, names[2], lv + 1, 0.22 + grow, 0, 0.1, 9, 150) }
        f.xp.head:SetText(ns.L.SEC_GROUPXP)
        f.xp.head:SetShown(not tracker)
        f.xp.sec:SetShown(tracker)
        f.xp.line:SetShown(not tracker)
        if tracker then f.xp.sec:Update(ns.L.SEC_GROUPXP) end
        f.xp.host:ClearAllPoints()
        f.xp.host:SetPoint("TOPLEFT", tracker and tx() or 0, tracker and -TRACK_SEC or -20)
        f.xp.host:SetPoint("RIGHT")
        local h = ns.GroupXP:Render(f.xp.host, list, width - (tracker and tx() or 0))
        f.xp.host:SetHeight(h)
        f.xp:ClearAllPoints()
        f.xp:SetPoint("TOPLEFT", f.content, "TOPLEFT", 0, 0)
        f.xp:SetPoint("RIGHT", f.content, "RIGHT", 0, 0)
        f.xp:SetHeight((tracker and TRACK_SEC or 20) + h + (tracker and 0 or 6))
        f.xp:Show()
        y = f.xp:GetHeight() + (tracker and 2 or 6)
    else
        f.xp:Hide()
    end
    f.qhead:SetShown(tracker)
    if tracker then
        f.qhead:Update(ns.L.TOG_SEC_QUESTS)
        f.qhead:ClearAllPoints()
        f.qhead:SetPoint("TOPLEFT", f.content, "TOPLEFT", 0, -y)
        f.qhead:SetPoint("RIGHT", f.content, "RIGHT", 0, 0)
        y = y + TRACK_SEC + 2
    end
    for qi, b in ipairs(f.blocks) do
        local q = PV_QUESTS[qi]
        local lvl = pvLevel() + qi - 1
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", f.content, "TOPLEFT", 0, -y)
        b:SetPoint("RIGHT", f.content, "RIGHT", 0, 0)
        b.sep:SetShown(qi > 1 and not tracker)
        b.title:ClearAllPoints()
        local doneAll = st[qi][1].done and (st[qi][2].done or st[qi][2].gaveIn)
        if tracker then
            b.poiBase:Show(); b.poi:Show()
            ns.SetAtlas(b.poiBase, "togPoiBase", look.poiBase)
            ns.SetAtlas(b.poi, doneAll and "togPoiDone" or "togPoi", doneAll and look.poiDone or look.poi)
            b.poiBase:ClearAllPoints()
            b.poiBase:SetPoint("CENTER", b, "TOPLEFT", tx() + 1, -11)
            b.title:SetPoint("TOPLEFT", tx() + TRACK_INDENT, -5)
            if look.titleFont then b.title:SetFont(unpack(look.titleFont)) else b.title:SetFontObject(look.titleObj) end
            b.hide:SetTexture(ICON_HIDE[3]); b.hide:SetTexCoord(0, 1, 0, 1)
            if not b.trackerGlow then
                b.trackerGlow = true
                ns.SetAtlas(b.glow, "togBarGlow", { "ui-questtracker-objfx-barglow" })
                b.glow:SetBlendMode("ADD")
                b.glow:ClearAllPoints()
                b.glow:SetPoint("TOPLEFT", -8, 4)
                b.glow:SetPoint("RIGHT", 0, 0)
                b.glow:SetHeight(28)
            end
        else
            b.poiBase:Hide(); b.poi:Hide()
            b.title:SetPoint("TOPLEFT", 0, -7)
            b.title:SetFontObject(GameFontNormal)
            if not ns.SetAtlas(b.hide, ICON_HIDE[1], ICON_HIDE[2]) then b.hide:SetTexture(ICON_HIDE[3]); b.hide:SetTexCoord(0, 1, 0, 1) end
            if b.trackerGlow or not b.plainGlow then
                b.trackerGlow, b.plainGlow = nil, true
                b.glow:SetBlendMode("BLEND")
                b.glow:ClearAllPoints()
                b.glow:SetAllPoints()
                b.glow:SetTexture("Interface\\Buttons\\WHITE8x8")
            end
        end
        b.title:SetPoint("RIGHT", -22, 0)
        b.title:SetText("[" .. lvl .. "] " .. ns.L[qi == 1 and "TOG_PV_QA" or "TOG_PV_QB"])
        local cr, cg, cb = 1, 0.82, 0
        if GetQuestDifficultyColor then
            local ok, c = pcall(GetQuestDifficultyColor, lvl)
            if ok and type(c) == "table" and c.r then cr, cg, cb = c.r, c.g, c.b end
        end
        b.title:SetTextColor(cr, cg, cb)
        -- the glow: red pulse while waiting for you to turn it in; golden once when both are done
        local pk = b.trackerGlow and 3 or 1
        if turnin and qi == 1 then
            b.glow:SetVertexColor(0.9, 0.1, 0.05)
            b.glow:SetAlpha(math.min(1, pk * (0.08 + 0.32 * (0.5 + 0.5 * math.sin(t * 5)))))
        else
            if doneAll and b.wasDone == false then b.doneAt = t end
            b.wasDone = doneAll
            if not doneAll then b.doneAt = nil end
            b.glow:SetVertexColor(1, 0.82, 0.3)
            local since = b.doneAt and (t - b.doneAt) or 99
            b.glow:SetAlpha(animate and since < 2.4 and math.min(1, pk * 0.28 * (0.5 + 0.5 * math.cos(since * 2 * math.pi / 0.8))) or 0)
        end
        -- the lines: a member still at it with their goals below; who is done gets one line with the word
        local lines = {}
        for mi, name in ipairs(names) do
            local m = st[qi][mi]
            if m.gaveIn then lines[#lines + 1] = { name = name, text = "|cff20ff20" .. ns.L.TOG_TURNEDIN .. "|r", key = name }
            elseif m.done then lines[#lines + 1] = { name = name, text = "|cff20ff20" .. ns.L.TOG_DONE .. "|r", key = name }
            else
                lines[#lines + 1] = { who = name, key = name }
                for gi, g in ipairs(q.goals) do
                    local have, need = m.parts[gi][1], m.parts[gi][2]
                    lines[#lines + 1] = { goal = ns.L[g[1]], sub = true, key = name .. "#" .. gi,
                        text = (have >= need and "|cff20ff20" or "") .. have .. "/" .. need .. (have >= need and "|r" or "") }
                end
            end
        end
        local acc = 0
        local grey = tracker and look.lineColor or { 0.82, 0.82, 0.82 }
        for k, ln in ipairs(lines) do
            local r = pvRow(b, k)
            local name = ln.name or ln.who
            local yy = (tracker and -TRACK_TITLE or -HEAD - 6) - acc
            acc = acc + ROW
            local left = (tracker and (tx() + TRACK_INDENT) or 6) + (ln.sub and 12 or 0)
            r.icon:ClearAllPoints(); r.icon:SetPoint("TOPLEFT", left, yy)
            r.name:ClearAllPoints(); r.prog:ClearAllPoints(); r.dash:ClearAllPoints()
            for _, fs in ipairs({ r.dash, r.name, r.prog }) do
                if tracker then
                    if look.lineFont then fs:SetFont(unpack(look.lineFont)) else fs:SetFontObject(look.lineObj) end
                else
                    fs:SetFontObject(GameFontHighlightSmall)
                end
            end
            if ln.goal then
                r.icon:Hide()
                r.dash:SetPoint("TOPLEFT", left, yy - 1); r.dash:Show()
                r.dash:SetTextColor(unpack(grey))
                r.name:SetPoint("TOPLEFT", r.dash, "TOPRIGHT", 2, 0)
                r.name:SetText(ln.goal .. (tracker and ":" or ""))
                r.name:SetTextColor(unpack(grey))
                if tracker then r.prog:SetPoint("LEFT", r.name, "RIGHT", 4, 0) else r.prog:SetPoint("TOPRIGHT", 0, yy) end
            else
                if tracker then
                    r.icon:Hide()
                    if ln.who then
                        r.dash:Hide()
                        r.name:SetPoint("TOPLEFT", left, yy - 1)
                    else
                        r.dash:SetPoint("TOPLEFT", left, yy - 1); r.dash:Show()
                        r.dash:SetTextColor(unpack(grey))
                        r.name:SetPoint("TOPLEFT", r.dash, "TOPRIGHT", 1, 0)
                    end
                    r.prog:SetPoint("LEFT", r.name, "RIGHT", 4, 0)
                else
                    r.dash:Hide()
                    classIcon(r.icon, name)
                    r.name:SetPoint("LEFT", r.icon, "RIGHT", 4, 0)
                    r.prog:SetPoint("TOPRIGHT", 0, yy)
                end
                r.name:SetText(T.ShowName(name, width) .. ((tracker or ln.who) and ":" or ""))
                r.name:SetTextColor(classColor(name))
            end
            local text = ln.text or ""
            -- new progress: the line lights up (as in the window)
            if animate and b.last[ln.key] and b.last[ln.key] ~= text then r.flashAt = t end
            b.last[ln.key] = text
            local since = r.flashAt and (t - r.flashAt) or 99
            if since < 0 then since = 99 end
            local secs, top = tracker and 0.9 or 1.2, tracker and 0.9 or 0.35
            r.flash:ClearAllPoints()
            if tracker then
                if not r.trackerFlash then
                    r.trackerFlash = true
                    ns.SetAtlas(r.flash, "togLineGlow", { "ui-questtracker-objfx_lineglow" })
                    r.flash:SetBlendMode("ADD")
                end
                r.flash:SetPoint("TOPLEFT", left - 6, yy - ROW + 4); r.flash:SetPoint("RIGHT"); r.flash:SetHeight(8)
            else
                if r.trackerFlash or not r.plainFlash then
                    r.trackerFlash, r.plainFlash = nil, true
                    r.flash:SetBlendMode("BLEND"); r.flash:SetColorTexture(1, 0.82, 0.3, 1)
                end
                r.flash:SetPoint("TOPLEFT", 0, yy + 2); r.flash:SetPoint("RIGHT"); r.flash:SetHeight(ROW)
            end
            r.flash:SetAlpha(since < secs and top * (1 - since / secs) or 0)
            r.prog:SetText(text)
            r.prog:SetTextColor(unpack(tracker and grey or { 1, 1, 1 }))
            r.prog:SetWordWrap(false)
            r.name:Show(); r.prog:Show()
        end
        for x = #lines + 1, #b.rows do
            local r = b.rows[x]
            r.name:Hide(); r.prog:Hide(); r.icon:Hide(); r.dash:Hide(); r.flash:SetAlpha(0)
        end
        local bh = tracker and (TRACK_TITLE + acc + TRACK_GAP) or (HEAD + 10 + acc)
        b:SetHeight(bh)
        b:Show()
        y = y + bh
    end
    f.content:SetHeight(math.max(1, y))
    local fh = tracker and (TRACK_HEAD + y + 4) or (TOP + y + 24)
    f:SetHeight(fh)
    v.full = math.max(v.full or 0, fh)
end
