local _, ns = ...

-- Colour themes: one setting (ns.db.theme) colours everything the addon draws itself: the panel, its windows (group
-- quests, comparison, radar, warnings, ...), the options and the setup wizard.
--   forever     the game's own look: dark brown fill, the bronze (or silver / dark) frame of the rim setting, gold
--   readycheck  the colours of the logo and the website: deep night blue, a golden frame, blue highlights
-- A theme is only colours: every frame keeps its shape. Frames drawn in the panel's look are remembered (UI.Skin),
-- so a new theme recolours them at once.
local Th = {}
ns.Theme = Th

Th.LIST = {
    forever = {
        fill = { 0.03, 0.025, 0.02, 0.92 },       -- classic frame fill
        mfill = { 0.05, 0.05, 0.06, 0.94 },       -- modern frame fill
        card = { 0.07, 0.06, 0.05, 0.6 },         -- boxes inside a window (options list and page)
        line = { 0.45, 0.4, 0.32, 0.55 },         -- hairlines, inactive tab borders
        accent = { 1, 0.82, 0 },                  -- titles, chosen entries
        hi = { 1, 0.82, 0.3 },                    -- highlights: chosen tab, hover, focus
        glow = { 0.55, 0.42, 0.18 },              -- the warm light behind headers
        sub = { 0.62, 0.6, 0.55 },                -- quiet text
    },
    readycheck = {
        fill = { 0.027, 0.043, 0.078, 0.94 },     -- #070b14
        mfill = { 0.051, 0.078, 0.141, 0.95 },    -- #0d1424
        card = { 0.067, 0.102, 0.18, 0.7 },       -- #111a2e
        line = { 0.58, 0.69, 0.88, 0.22 },
        accent = { 0.976, 0.812, 0.361 },         -- #f9cf5c, the ring's gold
        hi = { 0.098, 0.639, 0.871 },             -- #19a3de, the check's blue
        glow = { 0.04, 0.31, 0.55 },              -- #0a4f8c
        sub = { 0.56, 0.61, 0.70 },               -- #8f9bb2
        -- the frame: the neutral (silver) art tinted in the ring's gold; the rim setting does not apply
        rimSuffix = "-silver", rimTint = { 0.98, 0.78, 0.36 }, mborder = { 0.79, 0.64, 0.35, 1 },
    },
}
Th.ORDER = { "forever", "readycheck" }

local RIM_TINT = { bronze = { 1, 1, 1 }, silver = { 1, 1, 1 }, dark = { 0.42, 0.42, 0.42 } }
local MBORDER = { bronze = { 0.52, 0.4, 0.24, 1 }, silver = { 0.56, 0.56, 0.6, 1 }, dark = { 0, 0, 0, 1 } }

function Th.Name() return (ns.db and Th.LIST[ns.db.theme] and ns.db.theme) or "forever" end
function Th.Get() return Th.LIST[Th.Name()] end
function Th.Color(key) return unpack(Th.Get()[key]) end

-- the frame art: texture suffix ("" bronze, "-silver"), vertex tint for the classic art, line colour of the modern box
function Th.Rim()
    local t, p = Th.Get(), ns.db.panel
    if t.rimSuffix then return t.rimSuffix, t.rimTint, t.mborder end
    return (p.rim == "bronze" and "" or "-silver"), RIM_TINT[p.rim] or RIM_TINT.bronze, MBORDER[p.rim] or MBORDER.bronze
end

-- the rim setting only counts in the Forever theme
function Th.OwnRim() return Th.Get().rimSuffix == nil end

-- Frames in the panel's look (weak: a frame thrown away is forgotten)
Th.frames = setmetatable({}, { __mode = "k" })
function Th.Remember(f) Th.frames[f] = true end

-- what uses theme colours of its own (the options, the wizard): fn() after a change
Th.listeners = {}
function Th.OnChange(fn) Th.listeners[#Th.listeners + 1] = fn end

function Th.Set(name)
    if not Th.LIST[name] then return end
    ns.db.theme = name
    ns.Refresh()
end

-- every refresh looks whether the theme changed (the options, the wizard and /fqp set it): if so, every frame in the
-- panel's look and everything that listens is coloured anew
function Th.Check()
    local name = Th.Name()
    if Th.applied == name then return end
    -- (the first look sets it too: a change before any refresh was otherwise taken for the start and not shown)
    Th.applied = name
    for f in pairs(Th.frames) do
        if f.GetWidth and not f.themeOff then ns.Debug.Call("Theme:Skin", ns.UI.Skin, f, f.themeSkin) end
    end
    for _, fn in ipairs(Th.listeners) do ns.Debug.Call("Theme:Listener", fn) end
end
