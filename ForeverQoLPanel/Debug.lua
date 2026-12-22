local _, ns = ...

-- Facts about the client and caught errors, written to the SavedVariables (ForeverQoLPanelDB.debug) on
-- /reload or logout, so a test run can be read without screenshots. Reset on every login.
local D = {}
ns.Debug = D

function D.Set(key, value)
    if ns.db and ns.db.debug then ns.db.debug[key] = value end
end

function D.Error(where, err)
    if not (ns.db and ns.db.debug) then return end
    local list = ns.db.debug.errors
    if #list < 30 then list[#list + 1] = where .. ": " .. tostring(err) end
end

-- Time spent, per part of the addon (development copy only): how often, in all, the longest, how often over 5 ms.
-- Written to the debug data on /reload or logout (perf), the most costly first.
D.perf = {}
D.timing = ns.name == "ForeverQoLPanel_Dev" and debugprofilestop ~= nil
function D.Add(label, ms)
    local p = D.perf[label]
    if not p then p = { 0, 0, 0, 0 }; D.perf[label] = p end
    p[1], p[2] = p[1] + 1, p[2] + ms
    if ms > p[3] then p[3] = ms end
    if ms > 5 then p[4] = p[4] + 1 end
end

-- runs fn and notes how long it took (where timing is on)
function D.Timed(label, fn, ...)
    if not D.timing then return pcall(fn, ...) end
    local t0 = debugprofilestop()
    local ok, err = pcall(fn, ...)
    D.Add(label, debugprofilestop() - t0)
    return ok, err
end

-- Runs fn; an error is noted and also passed on to the normal error display.
function D.Call(where, fn, ...)
    local ok, err = D.Timed(where, fn, ...)
    if not ok then
        D.Error(where, err)
        geterrorhandler()(err)
    end
    return ok
end

local function writePerf()
    if not (D.timing and ns.db and ns.db.debug) then return end
    local list = {}
    for label, p in pairs(D.perf) do list[#list + 1] = { label, p } end
    table.sort(list, function(a, b) return a[2][2] > b[2][2] end)
    local out = {}
    for i = 1, math.min(30, #list) do
        local label, p = list[i][1], list[i][2]
        out[i] = string.format("%-34s n=%-6d total=%8.1fms  avg=%6.2fms  max=%7.2fms  >5ms=%d", label, p[1], p[2], p[2] / p[1], p[3], p[4])
    end
    ns.db.debug.perf = out
end

ns.OnLogin(function()
    local version, build, _, interface = GetBuildInfo()
    ns.db.debug = { errors = {}, client = { version = version, build = build, interface = interface }, at = date("%Y-%m-%d %H:%M") }
    ns.On("PLAYER_LOGOUT", writePerf)
end)

-- A right-click that lands on a frame instead of the world (the camera does not turn): which frame took it, with
-- its parents, and whether it is one of ours. Diagnosis only; the last 15 are kept.
local function framePath(f)
    local parts = {}
    for _ = 1, 6 do
        if not f then break end
        local name = f.GetName and f:GetName()
        local w, h = f.GetWidth and f:GetWidth(), f.GetHeight and f:GetHeight()
        parts[#parts + 1] = (name or ("<" .. (f.GetObjectType and f:GetObjectType() or "?") .. ">"))
            .. string.format(" %dx%d", math.floor(w or 0), math.floor(h or 0))
        f = f.GetParent and f:GetParent()
    end
    return table.concat(parts, " < ")
end
ns.On("GLOBAL_MOUSE_DOWN", function(_, button)
    if button ~= "RightButton" or not (ns.db and ns.db.debug) then return end
    local focus = (GetMouseFoci and GetMouseFoci()[1]) or (GetMouseFocus and GetMouseFocus())
    if not focus or focus == WorldFrame then return end
    local list = ns.db.debug.rightClicks or {}
    ns.db.debug.rightClicks = list
    if #list >= 15 then table.remove(list, 1) end
    local ok, path = pcall(framePath, focus)
    list[#list + 1] = date("%H:%M:%S") .. "  " .. (ok and path or "?")
end)
