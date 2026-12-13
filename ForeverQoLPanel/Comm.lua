local _, ns = ...

-- Our own channel to other users of this addon: invisible addon messages under the prefix "FQP" to the group, the
-- raid and the guild (the guild only outside instances), like Spy does it. A message is "kind|field|field...";
-- modules register a handler per kind. Nothing goes to strangers: only people you play with anyway get it.
--   V|version                              the sender's version (a newer one is pointed out once)
--   S|name|full|class|level|zone|flags     an enemy sighting (Radar.lua); flags: s = stealthed, t = targeting the sender
local C = {}
ns.Comm = C

C.PREFIX = "FQP"
C.handlers = {}
C.seen = {}      -- name -> when the last message of theirs came
C.recvLog = {}
C.sentLog = {}

-- The server drops addon messages sent too fast and says so in its answer (3: addon messages throttled, 8: channel
-- throttled). Such a message stays first in the queue and the queue pauses (longer with each refusal), then goes on
-- at one message a second for a while: a lost piece of a member's quest list made their quests show as missing.
C.THROTTLED = { [3] = true, [8] = true }

-- one message out; what the game answered is noted for the debug data (the last 15). true: the server refused it
local function deliver(msg, ch, tries)
    local ok, res = pcall(C_ChatInfo.SendAddonMessage, C.PREFIX, msg, ch)
    if type(res) == "table" then res = res.result or res[1] end
    local log = C.sentLog
    log[#log + 1] = date("%H:%M:%S") .. " " .. ch .. " " .. msg:sub(1, 1) .. " ok=" .. tostring(ok) .. " res=" .. tostring(res)
        .. ((tries or 0) > 0 and (" try=" .. tries) or "") .. " wait=" .. (C.queue and #C.queue or 0)
    if #log > 15 then table.remove(log, 1) end
    ns.Debug.Set("commSent", log)
    return ok and type(res) == "number" and C.THROTTLED[res] or false
end

local function readable(v) if v == nil or ns.Secret(v) then return nil end return v end
-- your first name only (on Forever UnitName also gives the last name, as a second value)
local function me() return (UnitName("player")) end
-- the first name alone: without "-Realm" and without a last name after a space (Forever has both)
local function baseName(n) return type(n) == "string" and n:match("^([^%-%s]+)") or n end
C.BaseName = baseName

function C:On(kind, fn) self.handlers[kind] = fn end

-- where a message goes now: the raid or the group, and the guild outside instances
function C.Targets()
    local out = {}
    if IsInRaid and IsInRaid() then out[#out + 1] = "RAID"
    elseif IsInGroup and IsInGroup() then out[#out + 1] = "PARTY" end
    local inside = readable(select(1, IsInInstance()))
    if not inside and IsInGuild and IsInGuild() then out[#out + 1] = "GUILD" end
    return out
end

-- only the group or raid (not the guild): for things that concern the group alone (quests)
function C.GroupTargets()
    if IsInRaid and IsInRaid() then return { "RAID" } end
    if IsInGroup and IsInGroup() then return { "PARTY" } end
    return {}
end

-- kind and fields joined with "|" (the fields must not contain it)
--
-- The server lets a prefix send about ten messages at once and then about one a second: sent faster, it refuses them
-- (see above) and a refused message waits and is tried again - a member's progress then came late or, after many
-- refusals, never. So the queue keeps to that budget itself (C.BURST at once, C.RATE a second after that) and keeps
-- itself short:
--  * a newer state replaces a waiting older one of the same thing (a quest's progress Q|id, your XP X, the check C,
--    a sighting S|name): only the newest goes out, not every step on the way;
--  * questing together and the group's XP go before the rest (enemy sightings, versions), so a busy enemy radar does
--    not hold up the group's numbers.
local queue = {}
C.BURST, C.RATE = 8, 1
C.tokens, C.tokenAt = C.BURST, nil
function C:Send(kind, ...) return self:SendTo(C.Targets(), kind, ...) end
function C:SendGroup(kind, ...) return self:SendTo(C.GroupTargets(), kind, ...) end
-- what questing together sends: nothing of it while its test runs (made-up quests must not reach the real group)
C.TOGETHER = { Q = true, R = true, H = true, P = true, A = true, Y = true, U = true, N = true, D = true, T = true,
    K = true, B = true, X = true, C = true, Z = true, E = true, G = true, J = true, O = true }
-- the same thing in a newer state: [kind] = how many fields name the thing (0: the kind alone)
C.REPLACE = { Q = 1, X = 0, C = 0, S = 1 }
-- what may wait behind the group's messages
C.LOW = { S = true, V = true }

local function keyOf(kind, parts, ch)
    local n = C.REPLACE[kind]
    if not n then return nil end
    local k = kind .. "|" .. ch
    for i = 2, n + 1 do k = k .. "|" .. tostring(parts[i] or "") end
    return k
end

function C:SendTo(targets, kind, ...)
    if not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return end
    if C.TOGETHER[kind] and ns.Together and ns.Together.testing then return end
    local parts = { kind }
    for i = 1, select("#", ...) do
        local v = select(i, ...)
        parts[#parts + 1] = tostring(v == nil and "" or v):gsub("|", "/")
    end
    local msg = table.concat(parts, "|")
    if #msg > 250 then return end
    for _, ch in ipairs(targets) do
        local key = keyOf(kind, parts, ch)
        local placed = false
        for i, q in ipairs(queue) do
            -- the same message waiting already (e.g. a full list asked for by several members): once is enough
            if q[1] == msg and q[2] == ch then placed = true break end
            -- an older state of the same thing: dropped, the newer one goes to the end (after what came meanwhile,
            -- e.g. the quest's removal before it was accepted again)
            if key and q[4] == key then table.remove(queue, i) break end
        end
        if not placed then
            local item = { msg, ch, 0, key, low = C.LOW[kind] }
            local at = #queue + 1
            if not item.low then
                -- before the first waiting low one (not before one the server refused and that is tried again)
                for i = 1, #queue do if queue[i].low and queue[i][3] == 0 then at = i break end end
            end
            table.insert(queue, at, item)
        end
    end
    C.Pump()
end
C.queue = queue

-- the budget: C.BURST messages, refilled by C.RATE a second
local function refill()
    local now = GetTime()
    if C.tokenAt then C.tokens = math.min(C.BURST, C.tokens + (now - C.tokenAt) * C.RATE) end
    C.tokenAt = now
end

-- The queue goes out within the budget; after a refusal one every 1.5 s for 20 s. One chain of timers at a time
-- (gen: a Flush in between ends the old chain).
local ticking, gen = false, 0
function C.Pump()
    if ticking then return end
    ticking = true
    gen = gen + 1
    local mine = gen
    local function step()
        if mine ~= gen then return end
        local item = queue[1]
        if not item then ticking = false return end
        refill()
        if C.tokens < 1 then
            C_Timer.After(math.max(0.1, (1 - C.tokens) / C.RATE), step)
            return
        end
        C.tokens = C.tokens - 1
        if deliver(item[1], item[2], item[3]) and item[3] < 8 then
            item[3] = item[3] + 1
            C.retried = (C.retried or 0) + 1
            C.slowUntil = GetTime() + 20
            C.tokens = 0
            C_Timer.After(math.min(6, 1.5 * item[3]), step)
            return
        end
        table.remove(queue, 1)
        if GetTime() < (C.slowUntil or 0) then C_Timer.After(1.5, step) else step() end
    end
    step()
end

-- everything still waiting, at once (the waiting queue's timer is not needed then)
function C:Flush()
    gen = gen + 1
    while #queue > 0 do
        local item = table.remove(queue, 1)
        if deliver(item[1], item[2], item[3]) then C.retried = (C.retried or 0) + 1 end
    end
    ticking = false
end

function C:Received(prefix, message, channel, sender)
    if prefix ~= C.PREFIX or type(message) ~= "string" or ns.Secret(message) then return end
    if baseName(sender) == me() then return end   -- our own message coming back
    local kind, rest = message:match("^(%a)|?(.*)$")
    -- anyone who sends us anything uses the addon (even without quests or XP news); noted for the debug data
    local first = not C.seen[baseName(sender)]
    C.seen[baseName(sender)] = GetTime()
    if first and ns.Together and ns.Together.Changed then ns.Debug.Call("Comm", ns.Together.Changed, ns.Together) end
    if not first and ns.Together and ns.Together.Heard then ns.Together:Heard(baseName(sender)) end
    local log = C.recvLog
    log[#log + 1] = date("%H:%M:%S") .. " " .. tostring(sender) .. " " .. tostring(channel) .. " " .. tostring(kind)
    if #log > 15 then table.remove(log, 1) end
    ns.Debug.Set("commReceived", log)
    -- (a "Y" for one member only - Y|name - is answered by that member alone)
    if kind == "Y" and (rest == "" or rest == me()) and GetTime() - (C.lastHello or 0) > 5 then
        C.lastHello = GetTime()
        C:SendGroup("I")   -- "here I am": the asker learns of us even if we have nothing else to say
    end
    local h = kind and self.handlers[kind]
    if not h then return end
    local fields, start = {}, 1
    while true do
        local i = rest:find("|", start, true)
        if not i then fields[#fields + 1] = rest:sub(start); break end
        fields[#fields + 1] = rest:sub(start, i - 1)
        start = i + 1
    end
    -- a test quest of someone's development copy (ids from 900000): never taken for a real one
    local id = tonumber(fields[1])
    if C.TOGETHER[kind] and id and id >= C.TEST_IDS then return end
    h(fields, channel, baseName(sender))
end
C.TEST_IDS = 900000

-- Versions -------------------------------------------------------------------------------------------------------
-- a newer version among the people you play with: said once in the chat

local function parts(v)
    local a, b, c = tostring(v or ""):match("^(%d+)%.(%d+)%.(%d+)")
    return tonumber(a) or 0, tonumber(b) or 0, tonumber(c) or 0
end
function C.Newer(a, b)   -- is a newer than b?
    local a1, a2, a3 = parts(a)
    local b1, b2, b3 = parts(b)
    if a1 ~= b1 then return a1 > b1 end
    if a2 ~= b2 then return a2 > b2 end
    return a3 > b3
end

C:On("V", function(f)
    local v = f[1]
    if not ns.db.versionCheck or C.told or not v or not v:match("^%d+%.%d+%.%d+$") then return end
    if C.Newer(v, ns.VERSION) then
        C.told = true
        print("|cffffd100" .. ns.title .. "|r: " .. ns.L.NEW_VERSION:format(v, ns.VERSION))
    end
end)

local lastVersion = 0
function C:SendVersion()
    if not ns.db.versionCheck then return end
    local now = GetTime()
    if now - lastVersion < 60 then return end
    lastVersion = now
    self:Send("V", ns.VERSION)
end

ns.OnLogin(function()
    local reg = "missing"
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
        local ok, res = pcall(C_ChatInfo.RegisterAddonMessagePrefix, C.PREFIX)
        reg = tostring(ok) .. "/" .. tostring(res)
    end
    ns.Debug.Set("commPrefix", { registered = reg, me = me(),
        send = C_ChatInfo and C_ChatInfo.SendAddonMessage and true or false })
    pcall(ns.On, "CHAT_MSG_ADDON", function(_, prefix, message, channel, sender)
        ns.Debug.Call("Comm", C.Received, C, prefix, message, channel, sender)
    end)
    C_Timer.After(15, function() ns.Debug.Call("Comm", C.SendVersion, C) end)
    pcall(ns.On, "GROUP_JOINED", function() C_Timer.After(5, function() ns.Debug.Call("Comm", C.SendVersion, C) end) end)
end)
