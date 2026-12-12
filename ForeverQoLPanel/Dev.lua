local _, ns = ...

-- Development tools: one window with every test of the addon, only in the development copy (ForeverQoLPanel_Dev).
-- Opened with /fqp dev or the button at the bottom of the options. Texts are not translated (only for development).
-- The proc page can show another class's procs while you play your own (Procs.lua: P:Simulate).
local D = {}
ns.DevTools = D

function D.Available() return ns.name == "ForeverQoLPanel_Dev" end

local CLASSES = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }

local function className(cls)
    local m = LOCALIZED_CLASS_NAMES_MALE
    return m and m[cls] or cls
end
local function btn(label, list) return { type = "button", label = label, buttons = list } end
local function text(t) return { type = "text", label = t } end
local function head(t) return { type = "header", label = t } end

-- the debug data as lines ("key: value")
local function debugLines(key)
    local v = ns.db.debug and ns.db.debug[key]
    if v == nil then return "|cff808080" .. key .. ": –|r" end
    if type(v) ~= "table" then return key .. ": " .. tostring(v) end
    local out = {}
    for k, x in pairs(v) do
        if type(x) == "table" then
            local inner = {}
            for k2, y in pairs(x) do inner[#inner + 1] = tostring(k2) .. "=" .. tostring(y) end
            x = "{ " .. table.concat(inner, ", ") .. " }"
        end
        out[#out + 1] = "  " .. tostring(k) .. ": " .. tostring(x)
    end
    table.sort(out)
    return key .. ":\n" .. table.concat(out, "\n")
end

D.PAGES = {
    { icon = "Interface\\Icons\\Spell_Shaman_MaelstromWeapon", title = "Procs", build = function()
        local P = ns.Procs
        local values = {}
        for _, c in ipairs(CLASSES) do values[#values + 1] = { c, className(c) } end
        local list = {
            text("Zeigt die Proc-Anzeige einer beliebigen Klasse – auch wenn du eine andere spielst. Die Bilder des Tests "
                .. "zeichnet das Addon selbst; im Kampf übernimmt das Spiel (nur für die eigene Klasse sinnvoll)."),
            head("Klasse"),
            { type = "choice", label = "Procs der Klasse", values = values,
                get = function() return P.Class() end, set = function(v) P:Simulate(v); D:Render() end },
            btn("Test", { { "Procs zeigen (8 s)", function() P:Test() end },
                { "Ton abspielen", function() ns.Warnings.PlaySound(ns.db.procs.soundChoice) end },
                { "Eigene Klasse", function() P:Simulate(nil); D:Render() end } }),
        }
        -- the proc page of the options for that class (tiles, look, sound)
        for _, s in ipairs(ns.Options.ProcSpecs(P.Class())) do
            if s.type ~= "text" then list[#list + 1] = s end
        end
        list[#list + 1] = head("Debug")
        list[#list + 1] = text(debugLines("procs") .. "\n\n" .. debugLines("procFull") .. "\n\n" .. debugLines("procArt"))
        return list
    end },
    { icon = "Interface\\Icons\\INV_Misc_Book_09", title = "Startseite", build = function()
        local values = {}
        for _, c in ipairs(CLASSES) do values[#values + 1] = { c, className(c) } end
        local cls = D.startClass or select(2, UnitClass("player"))
        local list = {
            text("So sieht die Seite „Start“ der Einstellungen für eine Klasse aus. Die Schalter wirken echt; "
                .. "Einstellungen, die eine andere Klasse brauchen (z. B. Jäger), bleiben grau, wenn du sie nicht spielst."),
            { type = "choice", label = "Klasse", values = values,
                get = function() return cls end, set = function(v) D.startClass = v; D:Render() end },
            head("Vorschau"),
        }
        for _, s in ipairs(ns.Options.StartSpecs(cls)) do list[#list + 1] = s end
        return list
    end },
    { icon = "Interface\\Icons\\INV_Misc_Book_08", title = "Zusammen questen", build = function()
        local T = ns.Together
        return {
            text("Ein erfundener Gruppenpartner mit Quests, Fortschritt und Abgaben."),
            head("Partner"),
            btn("Test", { { T.testing and "Test beenden" or "Test starten", function() T:Test(); D:Render() end },
                { "Quest dazu", function() T:TestAdd() end }, { "Fortschritt", function() T:TestUpdate() end },
                { "Ziel fertig", function() T:TestGoal() end }, { "Quest fertig", function() T:TestFinish() end } }),
            btn("Abgaben", { { "Partner gibt ab", function() T:TestPartnerTurnIn() end },
                { "Ich gebe ab", function() T:TestMyTurnIn() end }, { "Partner weit weg", function() T:TestFar() end } }),
            head("Fenster"),
            btn("Quest-Vergleich", { { "Öffnen", function() ns.Compare:Open() end } }),
        }
    end },
    { icon = "Interface\\Icons\\Ability_Hunter_EagleEye", title = "Feindradar", build = function()
        local R = ns.Radar
        return {
            head("Meldungen"),
            btn("Test", { { "Gesehen", function() R:Test("seen") end }, { "Verstohlen", function() R:Test("stealth") end },
                { "Visiert an", function() R:Test("target") end }, { "Gemischt", function() R:Test("mixed") end } }),
        }
    end },
    { icon = "Interface\\Icons\\INV_Misc_Bag_10_Blue", title = "Beute & Panel", build = function()
        return {
            head("Beute-Optimierer"),
            btn("Fenster „Bessere Ausrüstung“", { { "Öffnen", function() ns.LootOpt:TestUpgrade() end } }),
            head("Panel"),
            btn("Breiten-Animation", { { "Abspielen", function() ns.Elements:TestWidths() end } }),
            btn("Seite „Weitere Addons“", { { ns.db.devMoreMissing and "Wie installiert" or "Als fehlend zeigen", function()
                ns.db.devMoreMissing = not ns.db.devMoreMissing or nil; D:Render() end } }),
            btn("Verschiebe-Modus", { { "Öffnen", function() ns.Mover:Toggle(true) end } }),
        }
    end },
    { icon = "Interface\\Icons\\INV_Misc_Note_06", title = "Assistent & Update", build = function()
        local Wz = ns.Wizard
        return {
            text("Der Einrichtungsassistent beim ersten Start und das Fenster mit den Neuerungen nach einem Update."),
            head("Fenster"),
            btn("Einrichtung", { { "Öffnen", function() Wz:Open(true) end } }),
            btn("Neuerungen " .. ns.VERSION, { { "Öffnen", function() Wz:OpenNews() end } }),
            btn("Update vortäuschen", { { "Beim nächsten /reload", function()
                ns.db.wizard = "1.8.8"; print("|cffffd100" .. ns.title .. "|r: Neuerungen erscheinen nach /reload") end } }),
        }
    end },
    { icon = "Interface\\Icons\\INV_Misc_Gear_08", title = "Debug-Daten", build = function()
        local keys = {}
        for k in pairs(ns.db.debug or {}) do if k ~= "perf" and k ~= "errors" then keys[#keys + 1] = k end end
        table.sort(keys)
        local lines = {}
        for _, k in ipairs(keys) do lines[#lines + 1] = debugLines(k) end
        local errs = ns.db.debug and ns.db.debug.errors or {}
        return {
            btn("Oberfläche", { { "Neu laden (/reload)", function() ReloadUI() end } }),
            head("Fehler (" .. #errs .. ")"),
            text(#errs > 0 and table.concat(errs, "\n") or "keine"),
            head("Werte"),
            text(table.concat(lines, "\n")),
        }
    end },
}

function D:Render()
    local f = self.frame
    if not (f and f:IsShown()) then return end
    local nav = { { header = "Dev-Werkzeuge" } }
    for i, p in ipairs(D.PAGES) do nav[#nav + 1] = { icon = p.icon, title = p.title } end
    self.index = self.index or 1
    f:SetNav(nav, self.index + 1, function(n) if n > 1 then D.index = n - 1; D:Render(); f:FadeContent() end end)
    local page = D.PAGES[self.index]
    f:SetHead(page.icon, page.title, "Dev " .. ns.VERSION)
    f:Render(page.build(), function() D:Render() end)
end

function D:Open()
    if not D.Available() then return end
    if not self.frame then
        self.frame = ns.UI.Window("ForeverQoLPanelDevTools", { width = 820, height = 620 })
        -- resized: the page laid out again for the new width
        self.frame.onLayout = function() D:Render() end
    end
    self.frame:Show()
    self:Render()
end

function D:Toggle()
    if self.frame and self.frame:IsShown() then self.frame:Hide() else self:Open() end
end
