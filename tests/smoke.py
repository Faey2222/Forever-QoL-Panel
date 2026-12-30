"""Loads the addon against a mocked WoW API (tests/smoke.lua), logs in, runs timers and slash commands.

    python tests/smoke.py
"""
import pathlib
import re
import sys

from lupa import luajit21 as lupa

ROOT = pathlib.Path(__file__).resolve().parent.parent
ADDON = ROOT / "ForeverQoLPanel"


def check_locale() -> bool:
    """Every text has all six languages, every key the code uses exists."""
    src = (ADDON / "Locale.lua").read_text(encoding="utf-8")
    keys, ok = set(), True
    for m in re.finditer(r"^\s+([A-Za-z_]+) = \{ (.*) \},\s*$", src, re.M):
        keys.add(m.group(1))
        n = len(re.findall(r'"(?:[^"\\]|\\.)*"', m.group(2)))
        if n != 6:
            print(f"Locale.lua: {m.group(1)} has {n} languages")
            ok = False
    used = set()
    for f in ADDON.glob("*.lua"):
        code = f.read_text(encoding="utf-8")
        used |= set(re.findall(r"\bL(?:\(\))?\.([A-Z][A-Za-z_]+)", code))
    for key in sorted(used - keys):
        print(f"Locale.lua: missing {key}")
        ok = False
    return ok


def main() -> int:
    if not check_locale():
        return 1
    toc =(ADDON / "ForeverQoLPanel.toc").read_text(encoding="utf-8")
    files = [l.strip() for l in toc.splitlines() if l.strip() and not l.startswith("#")]
    for f in files:
        code = (ADDON / f).read_text(encoding="utf-8")
        if re.search(r"\bgoto\b|::\w+::", code):
            print(f"{f}: goto/labels are not Lua 5.1")
            return 1
    lua = lupa.LuaRuntime(unpack_returned_tuples=True)
    lua.execute((ROOT / "tests" / "smoke.lua").read_text(encoding="utf-8"))
    ns = lua.table()
    for f in files:
        chunk = lua.eval("function(s, n) local f, e = loadstring(s, n); if not f then error(e) end; return f end")(
            (ADDON / f).read_text(encoding="utf-8"), "@" + f)
        chunk("ForeverQoLPanel", ns)
    lua.globals().ns = ns
    lua.execute("""
        -- 2.3.0: combo points at the old default height follow the cast bar
        do
            local old = ForeverQoLPanelDB
            ForeverQoLPanelDB = { version = 6, rolls = { upgrades = false }, nameplates = { comboY = 0 },
                lootopt = { enabled = true, bagsFull = false, weights = { MAGE = {} }, dual = true, upgrade = false, ignoreUpgrade = { [6] = true }, ignore = { [5] = true }, skip = { i7 = { id = 7 } } } }
            MOCK_fire("ADDON_LOADED", "ForeverQoLPanel")
            local d = ForeverQoLPanelDB
            assert(d.nameplates.comboY == nil and d.version == 8, "2.3.0 migration")
            -- 2.6.0: the gear comparison's settings go, those for full bags and ignored loot stay
            local l = d.lootopt
            assert(d.rolls.upgrades == false and l.weights == nil and l.dual == nil, "2.6.0: old settings kept")
            assert(l.bagsFull == false and l.ignore[5] and l.skip.i7, "2.6.0: settings lost")
            assert(l.upgrade == false and l.ignoreUpgrade[6], "2.7.0: the choice for better gear lost")
            d.nameplates.comboY = 7
            MOCK_fire("ADDON_LOADED", "ForeverQoLPanel")
            assert(d.nameplates.comboY == 7, "own choice not kept after the migration")
            ForeverQoLPanelDB = { version = 6, nameplates = { comboY = -9 } }
            MOCK_fire("ADDON_LOADED", "ForeverQoLPanel")
            assert(ForeverQoLPanelDB.nameplates.comboY == -9, "own height lost in the migration")
            ForeverQoLPanelDB = old
        end
        MOCK_fire("ADDON_LOADED", "ForeverQoLPanel")
        MOCK_fire("PLAYER_LOGIN")
        MOCK_runTimers()
        MOCK_fire("PLAYER_XP_UPDATE"); MOCK_fire("PLAYER_MONEY"); MOCK_fire("QUEST_LOG_UPDATE")
        MOCK_runTimers()
        for _, cmd in ipairs({ "pin", "style rail", "gap 20", "rim silver", "sep dot", "border square", "pad 14", "width 400",
                               "ticks 25", "ticks 5", "ticks 0", "toggle fps", "toggle addons", "toggle honor", "toggle favor",
                               "toggle ammo", "toggle materials", "border none", "style edge", "help", "rim dark", "sep none" }) do
            SlashCmdList.FOREVERQOLPANEL(cmd)
        end
        -- menus, options, language, features off and on
        for _, st in ipairs({ "glow", "line", "stripes", "shimmer", "frame", "veil" }) do ForeverQoLPanelDB.panel.questStyle = st; ns.XP:Update() end
        ForeverQoLPanelDB.panel.readyPulse = true; ns.XP:Update()
        ns.Elements:ShowMenu(UIParent)
        ns.Minimap:ShowMenu(UIParent)
        ns.Options:Open()
        -- characters filed under an empty realm (realm not known yet right after loading) go to their real realm
do
    local real = GetRealmName()
    local g = ForeverQoLPanelDB.gold
    g[real] = g[real] or {}; g[real].Alliance = g[real].Alliance or {}
    g[real].Alliance.Alt = { money = 5, level = 11 }
    g[""] = { Alliance = { Alt = { money = 9, level = 12 }, NewOne = { money = 1, level = 3 } } }
    ForeverQoLPanelDB.items[""] = { ["Alliance:Alt"] = { bags = { [1] = 2 }, bank = {} } }
    ns.FixEmptyRealm()
    -- the known one goes to its realm, the one known nowhere else waits under the empty realm
    assert(g[real].Alliance.Alt.money == 9 and g[""].Alliance.NewOne and not g[""].Alliance.Alt, "empty realm not merged")
    assert(ForeverQoLPanelDB.items[""] == nil and ForeverQoLPanelDB.items[real]["Alliance:Alt"], "empty realm items not merged")
    g[real].Alliance.Alt, g[""] = nil, nil
    ForeverQoLPanelDB.items[real]["Alliance:Alt"] = nil
    -- Forever answering "" all the time: the realm where this character is known
    local realGRN, realNorm = GetRealmName, GetNormalizedRealmName
    GetRealmName = function() return "" end
    GetNormalizedRealmName = nil
    ns.lastRealm = nil
    local me = UnitName("player")
    g["Some Realm 6 PvP"] = { [UnitFactionGroup("player")] = { [me] = { money = 1 } } }
    local saved = g[real]; g[real] = nil
    local realGUID = UnitGUID
    UnitGUID = function() return "Player-1234-0ABC" end
    assert(ns.Realm() == "Some Realm 6 PvP", "realm from the known character: " .. tostring(ns.Realm()))
    -- the realm learned for the server: a new character of it (known nowhere) finds it too
    assert(ForeverQoLPanelDB.realmIds["1234"] == "Some Realm 6 PvP", "server's realm not learned")
    g["Some Realm 6 PvP"] = nil; ns.lastRealm = nil
    assert(ns.Realm() == "Some Realm 6 PvP", "realm from the server: " .. tostring(ns.Realm()))
    -- a character under no realm put where it belongs by hand (Characters page)
    ForeverQoLPanelDB.realmIds = nil; ns.lastRealm = nil
    g[""] = { Alliance = { Newbie = { money = 3, level = 6 } } }
    ForeverQoLPanelDB.items[""] = { ["Alliance:Newbie"] = { bags = { [1] = 1 }, bank = {} } }
    ns.MoveCharacter("", "Alliance", "Newbie", "Some Realm 6 PvP")
    assert(g["Some Realm 6 PvP"].Alliance.Newbie.level == 6 and g[""] == nil and ForeverQoLPanelDB.items["Some Realm 6 PvP"]["Alliance:Newbie"], "character not moved")
    g["Some Realm 6 PvP"] = { [UnitFactionGroup("player")] = { [me] = { money = 1 } } }
    g[""] = { [UnitFactionGroup("player")] = { [me] = { money = 2, level = 7 } } }
    ns.MoveCharacter("", UnitFactionGroup("player"), me, "Some Realm 6 PvP")
    assert(ForeverQoLPanelDB.realmIds["1234"] == "Some Realm 6 PvP", "moving yourself did not teach the server's realm")
    ForeverQoLPanelDB.items["Some Realm 6 PvP"] = nil
    -- the Characters page: one under no realm gets a button per known realm
    g[""] = { Alliance = { Newbie = { money = 3, level = 6 } } }
    local chars
    for _, p in ipairs(ns.Options.PAGES) do if p.title == "SEC_CHARS" then chars = p end end
    local moveBtns
    for _, sp in ipairs(ns.Options.Compact(chars.build())) do
        if sp.type == "button" and sp.label and sp.label:find("Newbie") then moveBtns = sp.buttons end
    end
    assert(moveBtns and #moveBtns >= 2 and moveBtns[1][1]:find("PvP"), "no move buttons for a character without realm")
    moveBtns[1][2]()
    assert(g[""] == nil, "move button did not move")
    for i, p in ipairs(ns.Options.PAGES) do if p == chars then ns.Options:Open(i) end end
    ForeverQoLPanelDB.realmIds = nil
    UnitGUID = realGUID
    g[real] = saved; g["Some Realm 6 PvP"] = nil
    GetRealmName, GetNormalizedRealmName = realGRN, realNorm
    ns.lastRealm = nil
end
-- panel elements: tracking (the client's tracking list) and WIM (only with WIM 3, through its data broker object)
do
    local E = ns.Elements
    local tracked = { false, true }
    C_Minimap = C_Minimap or {}
    local realCM = { C_Minimap.GetNumTrackingTypes, C_Minimap.GetTrackingInfo, C_Minimap.SetTracking }
    C_Minimap.GetNumTrackingTypes = function() return 2 end
    C_Minimap.GetTrackingInfo = function(i) return ({ "Kräutersuche", "Mineraliensuche" })[i], 136025, tracked[i] end
    C_Minimap.SetTracking = function(i, on) tracked[i] = on end
    assert(E:Available("tracking"), "tracking element not available")
    assert(E.defs.tracking.text() == "Mineralien", "tracking text: " .. E.defs.tracking.text())
    ForeverQoLPanelDB.panel.opt.trackingIconOnly = true
    assert(E.defs.tracking.text() == "" and E.defs.tracking.minWidth() == 0, "tracking icon only")
    ForeverQoLPanelDB.panel.opt.trackingIconOnly = false
    C_Minimap.GetNumTrackingTypes, C_Minimap.GetTrackingInfo, C_Minimap.SetTracking = realCM[1], realCM[2], realCM[3]
    assert(not E:Available("wim"), "WIM element without WIM")
    local clicked
    local obj = { OnClick = function(_, button) clicked = button end, OnTooltipShow = function(tt) tt:AddLine("WIM") end }
    local realLS = LibStub
    LibStub = function() return { GetDataObjectByName = function(_, name) return name == "WIM" and obj or nil end } end
    WIM = { Notifications = { { tag = "Mario", text = "2", color = "ffffff" } } }
    assert(E:Available("wim") and E.defs.wim.text():find("1"), "WIM element: " .. tostring(E.defs.wim.text()))
    assert(E.defs.wim.pulse(), "WIM element does not ask for attention")
    WIM.Notifications = {}
    ForeverQoLPanelDB.panel.opt.wimHideEmpty = true
    assert(E.defs.wim.text() == "" and E.defs.wim.minWidth() == 0, "WIM text without news")
    ForeverQoLPanelDB.panel.opt.wimHideEmpty = false
    WIM.Notifications = { { tag = "Mario", text = "2", color = "ffffff" } }
    E.defs.wim.click(UIParent, "LeftButton")
    assert(clicked == "LeftButton", "WIM menu not opened")
    -- WIM's own minimap button goes while the element is shown
    WIM3MinimapButton = CreateFrame("Button", "WIM3MinimapButton", Minimap)
    ForeverQoLPanelDB.panel.items.wim = true; ns.Refresh()
    assert(not WIM3MinimapButton:IsShown(), "WIM minimap button still shown")
    WIM3MinimapButton:Show(); assert(not WIM3MinimapButton:IsShown(), "WIM shows its button again")
    ForeverQoLPanelDB.panel.items.wim = false; ns.Refresh()
    assert(WIM3MinimapButton:IsShown(), "WIM minimap button not back")
    WIM, LibStub = nil, realLS
end
-- the hunter pet's XP bar in its five places
do
    local P = ForeverQoLPanelDB.panel
    local realUE, realGPE = UnitExists, GetPetExperience
    UnitExists = function(u) return u == "pet" or (realUE and realUE(u)) end
    GetPetExperience = function() return 300, 1200 end
    local saveRep, saveXP = P.repPlace, P.xpPlace
    P.petBar, P.xpPlace, P.repPlace = true, "panel", "attach"
    local D, bar = ns.Dock, ForeverQoLPanelPetBar
    P.petPlace = "side"; ns.Refresh()
    assert(D:PetMode() == "side" and bar:IsShown() and D:RepMode() == "below", "pet bar beside the XP bar")
    assert(bar:GetParent() == D and ns.PetXP.w < P.barWidth / 2, "pet bar share of the width")
    P.petPlace = "attach"; ns.Refresh()
    assert(D:PetMode() == "attach" and bar:IsShown() and D:RepMode() == "below", "pet bar hanging from the XP bar")
    -- the pet's level: the round box takes its room from the hanging bar, on the bar and off give it back
    do
        local Pet, realUL = ns.PetXP, UnitLevel
        UnitLevel = function(u) return u == "pet" and 17 or realUL(u) end
        for _, skin in ipairs({ "classic", "modern" }) do
            local saveSkin = P.skin
            P.skin = skin
            P.petLevel = "off"; ns.Refresh()
            local full = Pet.w
            assert(not bar.badge:IsShown() and not bar.level:IsShown() and Pet:At(0) == 0, "pet level off")
            P.petLevel = "beside"; ns.Refresh()
            local _, ext = Pet.Badge(Pet.h, true)
            assert(bar.badge:IsShown() and tostring(bar.badge.text:GetText()) == "17", "pet level beside the bar")
            assert(Pet.w == full - ext and Pet:At(0) > 0 and Pet:At(1) == Pet.w, "pet bar with the round box: " .. Pet.w .. " / " .. full)
            P.petLevel = "on"; ns.Refresh()
            assert(not bar.badge:IsShown() and bar.level:IsShown() and Pet.w == full, "pet level on the bar")
            P.petLevel, P.skin = "beside", saveSkin
        end
        UnitLevel = realUL
    end
    P.petPlace = "free"; ns.Refresh()
    assert(D:PetMode() == "free" and ForeverQoLPanelPetHolder:IsShown(), "free pet bar")
    assert(D:RepMode() == "attach", "reputation bar not back")
    PetFrame = CreateFrame("Frame", "PetFrame", UIParent); PetFrame:SetSize(128, 50)
    P.petPlace = "portrait"; ns.Refresh()
    assert(D:PetMode() == "portrait" and ForeverQoLPanelPetHolder:IsShown(), "pet bar below the portrait")
    assert(ns.PetXP.w == 128, "pet bar as wide as the pet's frame: " .. tostring(ns.PetXP.w))
    P.petPortraitWidth = 90; ns.Refresh()
    assert(ns.PetXP.w == 90, "pet bar width below the portrait")
    P.petPortraitWidth = 0
    P.petPlace = "minimap"; ns.Refresh()
    assert(D:PetMode() == "minimap" and ForeverQoLPanelPetRing and ForeverQoLPanelPetRing:IsShown(), "pet ring")
    -- with the XP ring there, the pet's ring cannot be: it hangs from the XP bar's place instead
    P.xpPlace = "minimap"; ns.Refresh()
    assert(not ForeverQoLPanelPetRing:IsShown() and D:PetMode() ~= "minimap", "pet ring together with the XP ring")
    P.petBar, P.xpPlace, P.repPlace = false, saveXP, saveRep
    UnitExists, GetPetExperience, PetFrame = realUE, realGPE, nil
    ns.Refresh()
    assert(not bar:IsShown() and not ForeverQoLPanelPetHolder:IsShown(), "pet bar left")
end
-- disenchanting: the results by quality, item level and kind, the lines for the tooltip
do
    local DE = ns.Disenchant
    local r, skill = DE.Results(2, 22, 4)
    assert(r and r[1][1] == 10940 and r[1][2] == 75 and skill == 25, "green armour disenchant")
    r = DE.Results(2, 22, 2)
    assert(r[1][1] == 10998 and r[1][2] == 75, "green weapon disenchant: essence first")
    r = DE.Results(3, 60, 4)
    assert(#r == 2 and r[2][1] == 20725, "blue item with nexus crystal")
    assert(DE.Results(4, 30, 4) == nil and DE.Results(1, 30, 4) == nil and DE.Results(2, 30, 15) == nil, "not disenchantable")
    local realInfo = ns.ItemInfo
    ns.ItemInfo = function(x)
        if x == "|Hitem:12345::|h[Gürtel]|h" then return "Gürtel", nil, 2, 33, 30, nil, nil, nil, "INVTYPE_WAIST", 1, 100, 4, 2 end
        return "Mat", nil, 1, 1, 1, nil, nil, nil, "", 134000
    end
    local lines = DE.Lines("|Hitem:12345::|h[Gürtel]|h")
    assert(lines and #lines == 5, "disenchant tooltip lines: " .. tostring(lines and #lines))
    ForeverQoLPanelDB.tooltip.deOnlyEnchanter = true
    local realRank = ns.Tooltip.Rank
    ns.Tooltip.Rank = function() return 0 end
    assert(DE.Lines("|Hitem:12345::|h[Gürtel]|h") == nil, "disenchant shown without enchanting")
    ForeverQoLPanelDB.tooltip.deOnlyEnchanter = false
    ns.ItemInfo, ns.Tooltip.Rank = realInfo, realRank
end
-- enemy radar: new enemies with a sound, stealth with another sound and the warning, the element's text and list
do
    local R, played = ns.Radar, {}
    local realPS = ns.Warnings.PlaySound
    ns.Warnings.PlaySound = function(s) played[#played + 1] = s end
    ForeverQoLPanelDB.radar.quietResting = false
    R:Seen("Grimbash", "WARRIOR", 27)
    assert(R:Count() == 1 and played[1] == ForeverQoLPanelDB.radar.sound, "new enemy sound")
    R:Seen("Grimbash", "WARRIOR", 27)
    assert(#played == 1, "known enemy announced again")
    R:Seen("Shadevex", "ROGUE", 26, true)
    assert(played[2] == ForeverQoLPanelDB.radar.stealthSound and ForeverQoLPanelStealthWarning:IsShown(), "stealth alert")
    assert(ForeverQoLPanelStealthTarget:IsShown() and ForeverQoLPanelStealthTarget:GetAttribute("macrotext"):find("/targetexact Shadevex", 1, true),
        "stealth warning does not target: " .. tostring(ForeverQoLPanelStealthTarget:GetAttribute("macrotext")))
    local list = R:Sorted()
    assert(list[1].name == "Shadevex", "stealthed enemy not on top")
    -- a skull: at least your level + 10; later the real level is remembered for the name
    R:Seen("Totenkopf", "WARRIOR", -1)
    local me = UnitLevel("player")
    assert(R.LevelText(R.list.Totenkopf) == (math.min(me + 10, MAX_PLAYER_LEVEL or 60) .. "+"), "skull level: " .. R.LevelText(R.list.Totenkopf))
    R:Seen("Totenkopf", "WARRIOR", 44)
    assert(R.LevelText(R.list.Totenkopf) == "44" and ForeverQoLPanelDB.radar.levels.Totenkopf == 44, "real level not kept")
    R.list.Totenkopf = nil
    R:Seen("Totenkopf", "WARRIOR", -1)
    assert(R.LevelText(R.list.Totenkopf) == "44", "known level not used for a skull")
    R.list.Totenkopf = nil
    -- a Spy user in the guild reports an enemy with its real level: taken over
    R:Seen("Hochkant", "MAGE", -1)
    R:Received("[Spy]", "1.3.8|Hochkant-Stein|MAGE|52||Elwynn|||||", "GUILD", "Gildenfreund")
    assert(R.LevelText(R.list.Hochkant) == "52", "level from a Spy user: " .. R.LevelText(R.list.Hochkant))
    R.list.Hochkant = nil
    -- Spy still installed: its stored levels once
    SpyPerCharDB = { PlayerData = { ["Altbekannt-Fels"] = { level = 58, isGuess = false }, Geraten = { level = 40, isGuess = true } } }
    ForeverQoLPanelDB.radar.spyImported = nil
    R:ImportSpy()
    assert(ForeverQoLPanelDB.radar.levels.Altbekannt == 58 and not ForeverQoLPanelDB.radar.levels.Geraten, "Spy import")
    SpyPerCharDB = nil
    -- sharing on: a new sighting is sent in Spy's format
    local sentMsgs = {}
    C_ChatInfo = C_ChatInfo or {}
    local realSend = C_ChatInfo.SendAddonMessage
    C_ChatInfo.SendAddonMessage = function(prefix, msg, ch) sentMsgs[#sentMsgs + 1] = { prefix, msg, ch } end
    local realGuild = IsInGuild
    IsInGuild = function() return true end
    local realInst = IsInInstance; IsInInstance = function() return false, "none" end
    ForeverQoLPanelDB.radar.shareSend, ForeverQoLPanelDB.radar.shareSpy = true, true
    R:Share({ name = "Zeiger", full = "Zeiger-Berg", class = "HUNTER", level = 33 })
    local spyMsg, ownMsg
    for _, m in ipairs(sentMsgs) do
        if m[1] == "[Spy]" then spyMsg = m[2] elseif m[1] == "FQP" then ownMsg = m[2] end
    end
    assert(spyMsg and spyMsg:find("^0%.0%.1|Zeiger%-Berg|HUNTER|33|"), "share message in Spy's format")
    assert(ownMsg and ownMsg:find("^S|Zeiger|Zeiger%-Berg|HUNTER|33|"), "share message on our channel: " .. tostring(ownMsg))
    -- a stealthed one goes only to our channel, with its flag
    ns.Comm:Flush()
    sentMsgs = {}
    R:Share({ name = "Zeiger", full = "Zeiger-Berg", class = "HUNTER", level = 33 }, "s")
    ns.Comm:Flush()
    assert(#sentMsgs == 1 and sentMsgs[1][1] == "FQP" and sentMsgs[1][2]:find("|s$"), "stealth sighting share")
    ForeverQoLPanelDB.radar.shareSend, ForeverQoLPanelDB.radar.shareSpy = false, false
    C_ChatInfo.SendAddonMessage, IsInGuild, IsInInstance = realSend, realGuild, realInst
    -- another user reports a stealthed enemy in your zone: into the list, with the warning; a plain one quietly
    local zone = GetZoneText and GetZoneText() or ""
    played = {}
    ns.Comm:Received("FQP", "S|Lauerer|Lauerer-Busch|ROGUE|29|" .. zone .. "|s", "GUILD", "Freundin-Hain")
    assert(R.list.Lauerer and R.list.Lauerer.stealth and R.list.Lauerer.reported == "Freundin", "reported stealthed enemy")
    assert(played[#played] == ForeverQoLPanelDB.radar.stealthSound, "reported stealth without its sound")
    local n = #played
    ns.Comm:Received("FQP", "S|Wanderer||WARRIOR|30|" .. zone .. "|", "GUILD", "Freundin-Hain")
    assert(R.list.Wanderer and #played == n, "reported plain enemy not quiet")
    ns.Comm:Received("FQP", "S|Fernab||MAGE|31|Anderswo|", "GUILD", "Freundin-Hain")
    assert(not R.list.Fernab and ForeverQoLPanelDB.radar.levels.Fernab == 31, "enemy from another zone")
    R.list.Lauerer, R.list.Wanderer = nil, nil
    -- a newer version among the others: said once
    local said = 0
    local realPrint = print
    print = function(msg) if tostring(msg):find("9%.99%.0") then said = said + 1 end end
    ns.Comm.told = nil
    ns.Comm:Received("FQP", "V|9.99.0", "GUILD", "Freundin-Hain")
    ns.Comm:Received("FQP", "V|9.99.0", "GUILD", "Freundin-Hain")
    print = realPrint
    assert(said == 1, "version hint: " .. said)
    assert(ns.Elements.defs.radar.text():find("2"), "radar element text: " .. ns.Elements.defs.radar.text())
    -- seen through a nameplate: an enemy player becomes an entry
    local realUE, realUIP, realUIE, realUN, realUC, realUL = UnitExists, UnitIsPlayer, UnitIsEnemy, UnitName, UnitClass, UnitLevel
    UnitExists = function(u) return u == "nameplate3" end
    UnitIsPlayer = function() return true end
    UnitIsEnemy = function() return true end
    UnitName = function(u) if u == "nameplate3" then return "Plattenmann" end return realUN(u) end
    UnitClass = function(u) if u == "nameplate3" then return "Paladin", "PALADIN" end return realUC(u) end
    UnitLevel = function(u) if u == "nameplate3" then return 30 end return realUL(u) end
    R.plates.nameplate3 = true
    -- in a battleground with "only stealth" a plain enemy is not listed
    local realII = IsInInstance
    IsInInstance = function() return true, "pvp" end
    R:ScanAll()
    assert(not R.list.Plattenmann, "plain enemy listed in a battleground")
    IsInInstance = realII
    R:ScanAll()
    assert(R.list.Plattenmann and R.list.Plattenmann.class == "PALADIN", "enemy from a nameplate")
    -- the enemy takes you as its target: its own sound and the warning
    local realUIU = UnitIsUnit
    UnitIsUnit = function(a, b) return a == "nameplate3target" and b == "player" end
    local before = #played
    R:Scan("nameplate3")
    assert(R.list.Plattenmann.targetsMe and played[before + 1] == ForeverQoLPanelDB.radar.targetSound, "targets me")
    assert(ForeverQoLPanelAttackerTarget:GetAttribute("macrotext"):find("/targetexact Plattenmann", 1, true), "targets-me warning not clickable")
    assert(ForeverQoLPanelTargetWarning:IsShown() and ForeverQoLPanelStealthWarning:IsShown(), "both warnings at once")
    assert(ForeverQoLPanelTargetWarning.text:GetText():find("%(30%)"), "level missing in the warning: " .. tostring(ForeverQoLPanelTargetWarning.text:GetText()))
    assert(ForeverQoLPanelStealthTarget:GetAttribute("macrotext"):find("Plattenmann", 1, true) == nil, "stealth target overwritten")
    R:Scan("nameplate3")
    assert(#played == before + 1, "targets-me sound repeated at once")
    -- a new enemy that targets you at once: only the targets-you sound, not the new-enemy one too
    R.list.Plattenmann = nil
    before = #played
    R:Scan("nameplate3")
    assert(#played == before + 1 and played[#played] == ForeverQoLPanelDB.radar.targetSound, "two sounds for a new enemy targeting you")
    UnitIsUnit = realUIU
    -- a target long out of sight does not keep an enemy in the list
    local realVis = UnitIsVisible
    UnitIsVisible = function() return false end
    R.list.Plattenmann = nil
    R:Scan("nameplate3")
    assert(not R.list.Plattenmann, "enemy out of sight counted")
    UnitIsVisible = realVis
    R:Scan("nameplate3")
    -- a secret name is skipped
    local S = {}; MOCK_secret[S] = true
    UnitName = function(u) if u == "nameplate3" then return S end return realUN(u) end
    R.list.Plattenmann = nil
    R:Scan("nameplate3")
    assert(not R.list.Plattenmann, "secret name used")
    MOCK_secret[S] = nil
    UnitExists, UnitIsPlayer, UnitIsEnemy, UnitName, UnitClass, UnitLevel = realUE, realUIP, realUIE, realUN, realUC, realUL
    R.plates.nameplate3 = nil
    -- the list below the element when the element is on the panel
    ForeverQoLPanelDB.panel.items.radar = true; ns.Refresh()
    ns.Elements.cells.radar.IsVisible = function() return true end
    R:UpdateList()
    assert(ForeverQoLPanelRadarList:IsShown(), "radar list not open")
    R:Toggle(); assert(not ForeverQoLPanelRadarList:IsShown(), "radar list not closed by a click")
    -- the test fills and overflows the list
    for _, fn in ipairs(MOCK_timers or {}) do end
    R:Test()
    assert(R.testing and R.pinned, "radar test not started")
    ForeverQoLPanelDB.panel.items.radar = false
    R.list = {}; R:Changed()
    ns.Warnings.PlaySound = realPS
    ForeverQoLPanelDB.radar.quietResting = true
end
-- questing together: the group's quests over our channel, what someone lacks, the quests actually worked on
do
    local T = ns.Together
    -- changes in a burst are drawn once (the mock keeps the timer: nothing drawn yet, one timer waiting)
    local drawn, realNow = 0, T.ChangedNow
    T.ChangedNow = function(self) drawn = drawn + 1 end
    T.immediate, T.changedPending = nil, false
    for _ = 1, 5 do T:Changed() end
    assert(drawn == 0 and T.changedPending, "changes not gathered")
    T.ChangedNow, T.changedPending = realNow, false
    -- the rest of the test looks at the window right away
    T.immediate = true
    local realIG, realUN, realUC, realLeader = IsInGroup, UnitName, UnitClass, UnitIsGroupLeader
    IsInGroup = function() return true end
    UnitName = function(u) if u == "party1" then return "Partner" end return realUN(u) end
    UnitClass = function(u) if u == "party1" then return "Mage", "MAGE" end return realUC(u) end
    UnitIsGroupLeader = function(u) return u == "party1" end
    T.members, ForeverQoLPanelDB.together.state = {}, nil
    -- Forever's names: first and last name; your last name is never a member of its own, names shorten when narrow
    local realUNp = UnitName
    UnitName = function(u)
        if u == "player" then return "Abrakadabra", "Alfred" end
        if u == "party1" then return "Partner", "Stein" end
        return realUNp(u)
    end
    local meName = UnitName("player")
    assert(T.ShowName("Partner", 300) == "Partner S." and T.ShowName("Partner", 400) == "Partner Stein", "short names")
    T.mine = { [100] = { done = false, prog = "2/8", title = "Wölfe" }, [200] = { done = false, prog = "0/1", title = "Brief" } }
    -- the partner has quest 100 only: 200 is missing for them
    ns.Comm:Received("FQP", "Q|100|0|2/8", "PARTY", "Partner")
    local missing = T:Missing()
    assert(#missing == 1 and missing[1].id == 200 and missing[1].missing[1] == "Partner", "missing quest for the partner")
    -- fallback: the check matches -> nothing asked; it differs -> the partner alone is asked again
    T.askedOne = {}
    T:OnBeat("Partner", T.Digest({ [100] = { done = false, prog = "2/8" } }))
    assert(not T.askedOne.Partner and T.members.Partner.beat, "a matching check asked again")
    T:OnBeat("Partner", T.Digest({ [100] = { done = false, prog = "3/8" } }))
    assert(T.askedOne.Partner, "a differing check was not asked again")
    -- a full list (Z ... E) drops what is no longer in it
    ns.Comm:Received("FQP", "Q|300|0|0/5", "PARTY", "Partner")
    ns.Comm:Received("FQP", "Z", "PARTY", "Partner")
    ns.Comm:Received("FQP", "B|100:0:2/8", "PARTY", "Partner")
    ns.Comm:Received("FQP", "E", "PARTY", "Partner")
    assert(T.members.Partner.quests[100] and not T.members.Partner.quests[300] and not T.members.Partner.sync, "full list")
    -- no answer after the group was asked: silent, greyed, not counted as a holder
    T.askedAt = GetTime() - 20
    ns.Comm.seen.Partner = GetTime() - 30
    assert(T:StaleReason("Partner") == "silent", "silent member not noticed")
    assert(#T:LiveHolders(100) == 1 and #T:Holders(100) == 2, "a silent member still holds a quest")
    local rn, rs = T:RowNote("Partner")
    assert(rn == ns.L.TOG_SILENT and rs, "silent note")
    ForeverQoLPanelDB.together.window = true
    T:UpdateWindow()
    ns.Comm:Received("FQP", "C|0-0", "PARTY", "Partner")
    assert(T:StaleReason("Partner") == nil, "an answer did not end silent")
    T.askedAt, T.askedOne, T.members.Partner.beat = nil, {}, nil
    -- quests done already (a "talk to ..." quest is done from the start): pickable (marked) and shareable
    T.mine[300] = { done = true, prog = "", title = "Sprich mit Zarah" }
    local p300
    for _, q in ipairs(T:Pickable()) do if q.id == 300 then p300 = q end end
    assert(p300 and p300.done, "a done quest is not pickable")
    local m300
    for _, m in ipairs(T:Missing()) do if m.id == 300 then m300 = m end end
    assert(m300, "a done quest the partner lacks is not offered to share")
    -- not the leader: the "+" suggests (G); the leader collects it, picking it ends the suggestion
    T:Suggest(300)
    assert(T.suggested[300] and not ForeverQoLPanelDB.together.state.active[300], "a member picked instead of suggesting")
    local realL = T.Leader
    T.Leader = function() return true end
    ns.Comm:Received("FQP", "G|300", "PARTY", "Partner")
    assert(T.suggestions[300] and T.suggestions[300][1] == "Partner" and #T:Suggestions() == 1, "suggestion not received")
    -- the leader's popover beside the window, with Accept / Decline (no chat)
    T:UpdatePopover()
    local pop = ForeverQoLPanelTogetherSuggest
    assert(pop and pop:IsShown() and pop.id == 300, "suggestion popover not shown")
    do
        local p1, rel, p2 = pop:GetPoint(1)
        -- own window: beside it, at its own width; both buttons inside it
        assert(pop:GetWidth() == 250, "popover not at its own width")
        assert(pop.yes:GetWidth() * 2 + 2 * 16 + 10 <= 250, "popover buttons wider than the popover")
    end
    -- declined: gone, the popover closes; suggested again: back
    pop.no:GetScript("OnClick")()
    assert(not T.suggestions[300] and not pop:IsShown(), "decline did not end the suggestion")
    ns.Comm:Received("FQP", "G|300", "PARTY", "Partner")
    T:UpdatePopover()
    assert(pop:IsShown() and pop.id == 300, "a new suggestion did not bring the popover back")
    T:Pick(300, true)
    assert(ForeverQoLPanelDB.together.state.active[300] and not T.suggestions[300], "suggestion not picked")
    T:UpdatePopover()
    assert(not pop:IsShown(), "popover still up after accepting")
    T:Hide(300)
    local again
    for _, q in ipairs(T:Pickable()) do if q.id == 300 then again = true end end
    assert(again, "a hidden done quest cannot be shown again")
    T.Leader = realL
    T.mine[300], T.suggested, T.suggestions = nil, {}, {}
    ForeverQoLPanelDB.together.state.hidden[300] = nil
    -- sharing: the game says the partner already has it -> no longer offered
    ERR_QUEST_PUSH_ONQUEST_S = "%s hat diese Quest bereits."
    ERR_QUEST_PUSH_INVALID_S = "%s kann diese Quest nicht annehmen."
    T.Share(200)
    T:SystemMessage("Partner Stein hat diese Quest bereits.")
    assert(#T:Missing() == 0, "a quest the partner already has is still offered")
    T.blocked = {}
    -- the partner's addon reports that the game refused it -> listed, but not shareable
    T.Share(200)
    ns.Comm:Received("FQP", "N|200", "PARTY", "Partner")
    local refused = T:Missing()
    assert(#refused == 1 and refused[1].pushable == false, "a refused quest is still shareable")
    T.blocked = {}
    -- shared with us through the addon: its window is accepted; a refusal naming the title goes back to the sharer
    local accepted, realAQ, realGQ, realGT = false, AcceptQuest, GetQuestID, GetTitleText
    AcceptQuest = function() accepted = true end
    GetQuestID = function() return 555 end
    GetTitleText = function() return "Tharil'zun" end
    ns.Comm:Received("FQP", "U|555|Tharil'zun", "PARTY", "Partner")
    T:QuestDetail()
    assert(accepted, "a shared quest was not accepted")
    ns.Comm:Received("FQP", "U|556|Oh Bruder", "PARTY", "Partner")
    T:SystemMessage('Der Versuch von Partner Stein, die Quest "Oh Bruder" zu teilen, ist fehlgeschlagen.')
    assert(T.expect == nil, "the game's refusal was not noticed")
    AcceptQuest, GetQuestID, GetTitleText = realAQ, realGQ, realGT
    -- by zone: the zone you are in first, then by name, "Other" last
    local realZT = GetRealZoneText
    GetRealZoneText = function() return "Mitte" end
    local zg = T.ByZone({ { id = 1, title = "a", zone = "Zeta" }, { id = 2, title = "b" }, { id = 3, title = "c", zone = "Alpha" },
        { id = 4, title = "d", zone = "Mitte" } })
    assert(zg[1].zone == "Mitte" and zg[2].zone == "Alpha" and zg[3].zone == "Zeta" and zg[4].zone == ns.L.TOG_OTHER_ZONE, "zone order")
    GetRealZoneText = realZT
    -- the missing quests: a button in the title bar with their number (no list in the window any more)
    T.mine[200].zone = "Wald"
    T:UpdateWindow()
    local mb = ForeverQoLPanelTogether.missBtn
    assert(mb:IsShown() and tostring(mb.badge.text:GetText()) == "1", "missing button: " .. tostring(mb.badge.text:GetText()))
    -- a click the cover did not catch: addon code opens no game window itself (it would taint the window manager)
    local shown, mapped = nil, false
    local realQMF = QuestMapFrame_OpenToQuestDetails
    QuestMapFrame_OpenToQuestDetails = function() mapped = true end
    QuestLogPopupDetailFrame = CreateFrame("Frame")
    QuestLogPopupDetailFrame:Hide()
    QuestLogPopupDetailFrame_Show = function(arg) shown = arg end
    T.OpenQuest(200)
    assert(not shown and not mapped and not QuestLogPopupDetailFrame:IsShown() and QuestLogPopupDetailFrame.questID == nil, "addon code opened a game window")
    QuestLogPopupDetailFrame_Show = nil
    -- out of combat a secure cover over the title opens the quest log in the map (the game's own code, by macro)
    do
        local st = ForeverQoLPanelDB.together.state
        local was = st.active[200]
        st.active[200] = st.active[200] or true
        T:UpdateWindow()
        local blk = ForeverQoLPanelTogether.blocks[200]
        assert(blk, "no block for quest 200")
        if blk then
            blk.titleBtn.GetLeft = function() return 100 end; blk.titleBtn.GetTop = function() return 500 end
            -- without one of the game's buttons to click: no cover (a /run line would taint the map)
            blk.titleBtn:GetScript("OnEnter")(blk.titleBtn)
            assert(not (ForeverQoLPanelQuestCover and ForeverQoLPanelQuestCover:IsShown()), "cover without a game button to click")
            QuestLogMicroButton = CreateFrame("Button", "QuestLogMicroButton", UIParent)
            blk.titleBtn:GetScript("OnEnter")(blk.titleBtn)
            local cov = ForeverQoLPanelQuestCover
            assert(cov and cov:IsShown() and cov:GetAttribute("type1") == "macro" and cov:GetAttribute("macrotext1") == "/click QuestLogMicroButton",
                "no secure cover over the quest title: " .. tostring(cov and cov:GetAttribute("macrotext1")))
            cov:GetScript("OnLeave")(cov)
            assert(not cov:IsShown(), "cover stays after leaving")
        end
        -- a quest item ("use it"): its symbol at the block, a secure click laid over it; in a fight a moved one hides
        do
            local QL = C_QuestLog
            local realIdx = QL.GetLogIndexForQuestID
            QL.GetLogIndexForQuestID = function(id) if id == 200 then return 3 end end
            GetQuestLogSpecialItemInfo = function(i) if i == 3 then return "|Hitem:5880|h[Item]|h", 134400, 2, true end end
            T:UpdateWindow()
            local b2 = ForeverQoLPanelTogether.blocks[200]
            assert(b2 and b2.item and b2.item:IsShown() and b2.item.itemID == 5880, "quest item symbol")
            b2.item.GetLeft = function() return 300 end; b2.item.GetTop = function() return 400 end
            T:SyncItemButtons()
            local c = T.itemBtns[200]
            assert(c and c:IsShown() and c:GetAttribute("type") == "item" and c:GetAttribute("item") == "item:5880", "quest item click")
            -- in a fight the symbol moves: the click may not follow, it turns invisible; after the fight laid right
            c.SetAlpha = function(self, v) self.a = v end
            c.GetAlpha = function(self) return self.a end
            local realCombat = InCombatLockdown
            InCombatLockdown = function() return true end
            b2.item.GetTop = function() return 380 end
            T:SyncItemButtons()
            assert(c:GetAlpha() == 0 and T.itemPending, "moved click in a fight")
            InCombatLockdown = realCombat
            T:SyncItemButtons()
            assert(c:GetAlpha() == 1 and c.pos == "300:380" and not T.itemPending, "click laid again after the fight")
            -- no item any more: symbol and click gone
            GetQuestLogSpecialItemInfo = nil
            T:UpdateWindow()
            assert(not b2.item:IsShown() and not c:IsShown(), "quest item left behind")
            QL.GetLogIndexForQuestID = realIdx
        end
        st.active[200] = was
        T:UpdateWindow()
    end
    QuestLogPopupDetailFrame, QuestLogPopupDetailFrame_Show, QuestMapFrame_OpenToQuestDetails = nil, nil, realQMF
    -- the map opens through a secure cover on the zone cell, never by addon code
    MiniMapWorldMapButton = CreateFrame("Button", "MiniMapWorldMapButton", UIParent)
    ns.Elements:PlaceHearthButton()
    assert(ns.Elements.covers.zone and ns.Elements.covers.zone:GetAttribute("macrotext1") == "/click MiniMapWorldMapButton", "map cover")
    -- the character window too (durability, currencies): the micro button, and the currency tab found by its name
    CharacterMicroButton = CreateFrame("Button", "CharacterMicroButton", UIParent)
    CharacterFrameTab3 = CreateFrame("Button", "CharacterFrameTab3", UIParent)
    CharacterFrameTab3:SetText(CURRENCY or "Currency"); CURRENCY = CURRENCY or "Currency"
    ns.Elements:PlaceHearthButton()
    assert(ns.Elements.covers.durability and ns.Elements.covers.durability:GetAttribute("macrotext1") == "/click CharacterMicroButton", "durability cover")
    assert(ns.CurrencyMacro() == "/click CharacterMicroButton\\n/click CharacterFrameTab3", "currency macro: " .. tostring(ns.CurrencyMacro()))
    -- a click the cover did not catch opens nothing by addon code
    local toggled = false
    local realTC = ToggleCharacter
    ToggleCharacter = function() toggled = true end
    ns.Elements.defs.durability.click(UIParent, "LeftButton")
    ns.Elements.defs.honor.click(UIParent, "LeftButton")
    assert(not toggled, "addon code opened the character window")
    ToggleCharacter = realTC
    CharacterMicroButton, CharacterFrameTab3 = nil, nil
    -- the bags too: opened by addon code, the game refuses to use their items (UseContainerItem)
    do
        local keep = { ToggleAllBags, IsBagOpen, issecurevariable, C_CVar, ContainerFrameCombinedBags }
        local keepFrames = {}
        local open, combined, secure = {}, "0", true
        ToggleAllBags = function() error("addon code opened the bags") end
        -- not even asked: IsBagOpen builds the game's list of bag windows, built by addon code it taints every bag
        IsBagOpen = function() error("addon code called the game's IsBagOpen") end
        for i = 1, 6 do
            keepFrames[i] = _G["ContainerFrame" .. i] or false
            _G["ContainerFrame" .. i] = { IsShown = function() return open[i - 1] or false end, GetID = function() return i - 1 end }
        end
        ContainerFrameCombinedBags = { IsShown = function() return open.combined or false end }
        issecurevariable = function() return secure end
        C_CVar = { GetCVar = function(n) return n == "combinedBags" and combined or "0" end, SetCVar = function() end }
        MainMenuBarBackpackButton = CreateFrame("Button", "MainMenuBarBackpackButton", UIParent)
        for i = 0, 3 do _G["CharacterBag" .. i .. "Slot"] = CreateFrame("Button", "CharacterBag" .. i .. "Slot", UIParent) end
        local all = "/click MainMenuBarBackpackButton\\n/click CharacterBag0Slot\\n/click CharacterBag1Slot\\n/click CharacterBag2Slot\\n/click CharacterBag3Slot"
        assert(ns.BagsMacro() == all, "bags macro: " .. tostring(ns.BagsMacro()))
        open[2] = true; assert(not ns.BagsMacro():find("CharacterBag1Slot"), "an open bag would be closed")
        open[0] = true; assert(ns.BagsMacro() == "/click MainMenuBarBackpackButton", "closing the bags")
        open = {}; combined = "1"; assert(ns.BagsMacro() == "/click MainMenuBarBackpackButton", "combined bag")
        CharacterReagentBag0Slot = CreateFrame("Button", "CharacterReagentBag0Slot", UIParent)
        assert(ns.BagsMacro() == "/click MainMenuBarBackpackButton\\n/click CharacterReagentBag0Slot", "combined bag with the extra bag")
        open.combined = true; assert(ns.BagsMacro() == "/click MainMenuBarBackpackButton", "closing the combined bag")
        CharacterReagentBag0Slot = nil; open = {}
        ns.Elements:PlaceHearthButton()   -- at login and all the time: must not ask the game's bag code either
        combined = "0"; secure = false; assert(ns.BagsMacro() == "/click MainMenuBarBackpackButton", "another bag addon")
        secure = true
        for _, key in ipairs({ "bags", "materials", "ammo", "shards" }) do
            local b = ns.Elements.covers[key]
            assert(b, "no secure cover: " .. key)
            b:SetAttribute("macrotext1", ""); b:GetScript("PreClick")(b, "LeftButton", false)
            assert(b:GetAttribute("macrotext1") == all, "bags cover: " .. key)
            ns.Elements.defs[key].click(UIParent, "LeftButton")
        end
        MainMenuBarBackpackButton = nil
        for i = 0, 3 do _G["CharacterBag" .. i .. "Slot"] = nil end
        ToggleAllBags, IsBagOpen, issecurevariable, C_CVar, ContainerFrameCombinedBags = unpack(keep, 1, 5)
        for i = 1, 6 do _G["ContainerFrame" .. i] = keepFrames[i] or nil end
    end
    -- no "/run" in any secure macro: it counts as addon code and taints what it opens
    for _, b in pairs(ns.Elements.covers) do assert(not tostring(b:GetAttribute("macrotext1")):find("/run", 1, true), "a cover runs Lua") end
    MiniMapWorldMapButton, QuestLogMicroButton = nil, nil
    -- the partner turned quest 200 in already: "turned in", not offered to share
    ns.Comm:Received("FQP", "D|200", "PARTY", "Partner")
    assert(#T:Missing() == 0, "a quest the partner turned in is still offered")
    T.turnedIn = {}
    -- we hold a quest the partner reports, but it is turned in already: we tell them (D)
    local sentD, realSAM = nil, C_ChatInfo.SendAddonMessage
    C_ChatInfo.SendAddonMessage = function(_, msg) if msg:sub(1, 1) == "D" then sentD = msg end end
    local realFlag = C_QuestLog.IsQuestFlaggedCompleted
    C_QuestLog.IsQuestFlaggedCompleted = function(id) return id == 777 end
    ns.Comm:Received("FQP", "B|777:0:1/5;100:0:2/8", "PARTY", "Partner")
    ns.Comm:Flush()
    assert(sentD == "D|777", "turned-in quest not reported: " .. tostring(sentD))
    assert(T.members.Partner.quests[777] and T.members.Partner.quests[777].prog == "1/5", "bundle not read")
    C_QuestLog.IsQuestFlaggedCompleted, C_ChatInfo.SendAddonMessage = realFlag, realSAM
    T.members.Partner.quests[777] = nil
    -- the bundle of all our quests goes out in one message
    local bundles = {}
    C_ChatInfo.SendAddonMessage = function(_, msg) if msg:sub(1, 1) == "B" then bundles[#bundles + 1] = msg end end
    T:SendAll(true); ns.Comm:Flush()
    C_ChatInfo.SendAddonMessage = realSAM
    assert(#bundles == 1 and bundles[1]:find("100:0:2/8", 1, true) and bundles[1]:find("200:0:0/1", 1, true), "bundle: " .. tostring(bundles[1]))
    -- nobody moved yet: no quest is active
    assert(not next(ForeverQoLPanelDB.together.state.active), "quest active without progress")
    -- the partner makes progress: the quest becomes active for the group, the window shows it
    ns.Comm:Received("FQP", "Q|100|0|3/8", "PARTY", "Partner")
    -- only the leader (the partner here) makes it active, and tells the group
    assert(not ForeverQoLPanelDB.together.state.active[100], "a member made a quest active itself")
    ns.Comm:Received("FQP", "P|100", "PARTY", "Partner")
    assert(ForeverQoLPanelDB.together.state.active[100], "progress does not make the quest active")
    -- the leader's list replaces ours: a quest left over from another group goes
    ForeverQoLPanelDB.together.state.active[555] = true
    ns.Comm:Received("FQP", "A|100", "PARTY", "Partner")
    assert(ForeverQoLPanelDB.together.state.active[100] and not ForeverQoLPanelDB.together.state.active[555], "old group's quest kept")
    -- another leader with other members (a new group): the old list is gone
    do
        local st = ForeverQoLPanelDB.together.state
        st.leader, st.members = "Someone", { "Other1", "Other2" }
        T:RosterChanged()
        assert(not next(ForeverQoLPanelDB.together.state.active) and ForeverQoLPanelDB.together.state.leader == "Partner", "new group kept the old list")
        ns.Comm:Received("FQP", "A|100", "PARTY", "Partner")
    end
    assert(ForeverQoLPanelTogether and ForeverQoLPanelTogether:IsShown(), "group quests window not shown")
    -- my own progress on a quest only I have: not active (it needs two holders)
    T:ApplyMine({ [100] = { done = false, prog = "2/8", title = "Wölfe" }, [200] = { done = false, prog = "1/1", title = "Brief" } })
    assert(not ForeverQoLPanelDB.together.state.active[200], "a quest of one active")
    -- both finish quest 100: a sound, it stays until turned in
    local played, realPSF = {}, PlaySoundFile
    PlaySoundFile = function(path) played[#played + 1] = path end
    T:ApplyMine({ [100] = { done = true, prog = "8/8", title = "Wölfe" }, [200] = { done = false, prog = "1/1", title = "Brief" } })
    assert(ForeverQoLPanelDB.together.state.active[100], "finished by one only, gone already")
    ns.Comm:Received("FQP", "Q|100|1|8/8", "PARTY", "Partner")
    local st = ForeverQoLPanelDB.together.state
    assert(st.active[100] and st.allDone[100], "done by all: gone before turning in")
    -- a moment later it folds out of the window (still followed for the turn-in reminder)
    T:Tuck(100)
    assert(st.tucked[100] and not T:Shown(100) and st.active[100], "done by all: not folded away")
    T.watch[100] = { alarm = true }
    assert(T:Shown(100), "the turn-in reminder does not bring it back")
    T.watch[100] = nil
    assert(played[1] and played[1]:find("questdone", 1, true), "no sound when all are done")
    -- my own quest got done in a group: said in the group chat (a moment later; the mock keeps the timer), once
    assert(T.announced.mine[100], "own completed quest not announced")
    local chatted2, realSCM2 = {}, SendChatMessage
    SendChatMessage = function(msg, ch) chatted2[#chatted2 + 1] = { msg, ch } end
    T:Say(ns.L.TOG_ANN_MINE_A:format(T.QuestLink(100)))
    SendChatMessage = realSCM2
    assert(chatted2[1] and chatted2[1][2] == "PARTY" and chatted2[1][1]:find("^%[Readycheck%]: ") and chatted2[1][1]:find("Wölfe", 1, true),
        "own quest message: " .. tostring(chatted2[1] and chatted2[1][1]))
    -- the partner turns it in, I do not: the reminder (its timer is not run by the mock), the leader's word ends it
    ns.Comm:Received("FQP", "T|100", "PARTY", "Partner")
    ns.Comm:Received("FQP", "R|100", "PARTY", "Partner")
    assert(T.watch[100] and st.active[100], "turn-in not watched")
    T:Alarm(100)
    assert(T.watch[100].alarm and played[2] and played[2]:find("turnin", 1, true), "no reminder")
    local gave, holding = T:TurnInState(100)
    assert(gave[1] == "Partner" and holding[1] == meName, "turn-in note: " .. tostring(gave[1]) .. " / " .. tostring(holding[1]))
    assert(T.notes[100]:IsShown(), "turn-in note not shown")
    ns.Comm:Received("FQP", "K|100", "PARTY", "Partner")
    assert(not T.watch[100].alarm and not T.notes[100]:IsShown(), "the leader's word does not end it")
    -- now I turn it in as well: nobody holds it any more, it folds away for good
    T:MyTurnIn(100)
    T:ApplyMine({ [200] = { done = false, prog = "1/1", title = "Brief" } })
    assert(not st.active[100] and st.finished[100], "turned in by all, still there")
    PlaySoundFile = realPSF
    T.mine[100] = { done = true, prog = "8/8", title = "Wölfe" }
    -- the leader hides a quest for everyone
    ForeverQoLPanelDB.together.state.active[300] = true
    ns.Comm:Received("FQP", "H|300", "PARTY", "Partner")
    assert(not ForeverQoLPanelDB.together.state.active[300] and ForeverQoLPanelDB.together.state.hidden[300], "leader's hide")
    assert(ns.Elements.defs.together.text():find("1"), "together element text: " .. ns.Elements.defs.together.text())
    -- a member's XP arrives: the XP window shows both
    ns.Comm:Received("FQP", "X|25|3000|10000|500|1200", "PARTY", "Partner")
    assert(ns.GroupXP.members.Partner.quest == 1200, "quest XP of a member")
    -- with bag slots and ammunition (a newer version)
    ns.Comm:Received("FQP", "X|25|3000|10000|500|1200|7|80|150", "PARTY", "Partner")
    assert(ns.GroupXP.members.Partner.free == 7 and ns.GroupXP.members.Partner.ammo == 150, "bags and ammo of a member")
    -- a narrow row: ammunition and bag slots step aside, the name keeps some room
    local host = CreateFrame("Frame")
    ns.GroupXP:Render(host, { { name = "Partner", level = 25, xp = 3000, max = 10000, rested = 0, quest = 0, free = 7, slots = 80, ammo = 150 } }, 80)
    assert(host.xpRows[1].ammo:GetText() == "" and host.xpRows[1].bags:GetText() == "", "narrow row keeps bags and ammo")
    ns.GroupXP:Render(host, { { name = "Partner", level = 25, xp = 3000, max = 10000, rested = 0, quest = 0, free = 7, slots = 80, ammo = 150 } }, 400)
    assert(host.xpRows[1].ammo:GetText() ~= "" and host.xpRows[1].bags:GetText() ~= "", "wide row lost bags and ammo")
    -- bags and ammunition as icons in the panel's icon look, beside their numbers
    assert(host.xpRows[1].ammoIco:IsShown() and host.xpRows[1].bagsIco:IsShown() and host.xpRows[1].ammo:GetText():find("150"), "bag/ammo icons missing")
    -- "Name (level)", the percentage beside the bar, no class icon
    local xr = host.xpRows[1]
    assert(xr.name:GetText():find("(25)", 1, true) and xr.pct:GetText() == "30 %" and not xr.icon, "XP row: " .. tostring(xr.name:GetText()) .. " / " .. tostring(xr.pct:GetText()))
    -- at the highest level no bar, a shorter row
    local hh = ns.GroupXP:Render(host, { { name = "Partner", level = 60, xp = 0, max = 1, rested = 0, quest = 0, free = 7, slots = 80 } }, 400)
    assert(not host.xpRows[1].bar:IsShown() and host.xpRows[1].pct:GetText() == "" and hh < 40, "bar at the highest level")
    assert(ns.GroupXP.members.Partner and ns.GroupXP.members.Partner.level == 25 and ForeverQoLPanelTogether.xp:IsShown(), "group XP in the quest window")
    ForeverQoLPanelDB.together.xpSeparate = true; ns.GroupXP:Update()
    assert(ForeverQoLPanelGroupXP:IsShown() and not ForeverQoLPanelTogether.xp:IsShown(), "group XP in its own window")
    ForeverQoLPanelDB.together.xpSeparate = false; ns.GroupXP:Update()
    -- most of the group uses the addon (you and the partner of two): Blizzard's tracker goes invisible (never folded
    -- by addon code: that taints it), with a click catcher over it; visible again afterwards
    local trk = obj("Frame")
    trk.SetCollapsed = function() error("the tracker must not be folded by the addon") end
    MOCK_SetAlpha = function(self, a) self._alpha = a end
    MOCK_GetAlpha = function(self) return self._alpha or 1 end
    ObjectiveTrackerFrame = trk
    T:CheckTracker()
    assert(trk._alpha == 0 and T.trackerMinimized, "tracker not made invisible")
    ForeverQoLPanelDB.together.minimizeTracker = false; T:CheckTracker()
    assert(trk._alpha == 1 and not T.trackerMinimized, "tracker not visible again")
    ForeverQoLPanelDB.together.minimizeTracker = true
    ObjectiveTrackerFrame, MOCK_SetAlpha, MOCK_GetAlpha = nil, nil, nil
    -- a test quest from someone's development copy is never taken for a real one
    ns.Comm:Received("FQP", "P|900004", "PARTY", "Partner")
    ns.Comm:Received("FQP", "A|900005,-900006", "PARTY", "Partner")
    assert(not ForeverQoLPanelDB.together.state.active[900004] and not ForeverQoLPanelDB.together.state.active[900005], "a test quest got in")
    -- the leader picks a quest; a new member gets the leader's active quests
    ns.Comm:Received("FQP", "P|200", "PARTY", "Partner")
    assert(ForeverQoLPanelDB.together.state.active[200], "leader's pick")
    ForeverQoLPanelDB.together.state.active[200] = nil
    ns.Comm:Received("FQP", "A|200,-400", "PARTY", "Partner")
    assert(ForeverQoLPanelDB.together.state.active[200] and ForeverQoLPanelDB.together.state.hidden[400], "leader's active list")
    -- the window's rows: you, the partner, nobody named after your last name
    local rowNames = {}
    for _, blk in pairs(ForeverQoLPanelTogether.blocks) do
        for _, rw in ipairs(blk.rows) do if rw.name:IsShown() then rowNames[#rowNames + 1] = rw.name:GetText() end end
    end
    for _, n in ipairs(rowNames) do assert(n ~= "Alfred", "own last name as a member") end
    IsInGroup, UnitName, UnitClass, UnitIsGroupLeader = realIG, realUN, realUC, realLeader
    T:RosterChanged()
    -- the test: a made-up partner, the window and the element without a real group, everything back afterwards
    local before = T.mine
    T:Test()
    -- started, no quest yet: the window is there with its hint
    assert(ForeverQoLPanelTogether:IsShown() and ForeverQoLPanelTogether.empty:IsShown(), "window without a quest")
    -- nothing of the test reaches the group (made-up quests must not show up at real members)
    local leaked, realSAM2, realIG2 = {}, C_ChatInfo.SendAddonMessage, IsInGroup
    IsInGroup = function() return true end
    C_ChatInfo.SendAddonMessage = function(_, msg) leaked[#leaked + 1] = msg end
    T:TestAdd(); T:TestAdd(); T:TestAdd()
    ns.Comm:Flush()
    C_ChatInfo.SendAddonMessage, IsInGroup = realSAM2, realIG2
    assert(#leaked == 0, "the test sent to the group: " .. tostring(leaked[1]))
    assert(ForeverQoLPanelDB.together.state.active[900001] and ForeverQoLPanelTogether:IsShown(), "together test window")
    assert(T:Missing()[1] and T:Missing()[1].id == 900003, "third test quest missing for the partner")
    assert(ForeverQoLPanelTogether.xp:IsShown(), "group XP in the test")
    T:TestUpdate()
    -- in place of Blizzard's objectives: exactly where they stand, as wide, in the game's look; they turn invisible
    do
        local alpha = 1
        local obj = obj("Frame")
        obj.GetLeft = function() return 1500 end; obj.GetTop = function() return 800 end
        obj.GetWidth = function() return 260 end; obj.GetHeight = function() return 500 end
        obj.GetName = function() return "ObjectiveTrackerFrame" end
        obj.SetAlpha = function(_, a) alpha = a end; obj.GetAlpha = function() return alpha end
        obj.GetChildren = function() end; obj.GetRegions = function() end
        ObjectiveTrackerFrame = obj
        ForeverQoLPanelDB.together.place = "tracker"
        ForeverQoLPanelDB.together.width = 420; T.frame:SetWidth(420)
        -- redrawing must never play a sound or count as "done by all" (it once did on every update)
        local sounds, realPSF2 = 0, PlaySoundFile
        PlaySoundFile = function() sounds = sounds + 1 end
        T:UpdateWindow(); T:UpdateWindow(); T:UpdateWindow()
        PlaySoundFile = realPSF2
        assert(sounds == 0, "redrawing the tracker look played a sound")
        local f = ForeverQoLPanelTogether
        -- the XP bars as wide as the tracker's place, not as the own window was (they stuck out past the screen)
        for _, r in ipairs(f.xp.host.xpRows or {}) do
            if r:IsShown() then assert(r:GetWidth() <= 276, "XP bar wider than the window: " .. r:GetWidth()) end
        end
        -- the sections: group XP and quests with the tracker's header, foldable
        assert(f.qhead:IsShown() and f.xp.sec:IsShown() and not f.xp.head:IsShown(), "no section headers in the tracker look")
        f.xp.sec.toggle:GetScript("OnClick")()
        assert(T.Folded("xp") and not f.xp.host:IsShown(), "group XP not folded")
        f.xp.sec.toggle:GetScript("OnClick")()
        assert(not T.Folded("xp") and f.xp.host:IsShown(), "group XP not unfolded")
        f.qhead.toggle:GetScript("OnClick")()
        for _, blk in pairs(f.blocks) do assert(not blk:IsShown(), "quests not folded") end
        f.qhead.toggle:GetScript("OnClick")()
        local p1, rel, p2, x, y = f:GetPoint(1)
        assert(p1 == "TOPLEFT" and rel == UIParent and x == 1484 and y == 800 and f:GetWidth() == 276, "not in the objectives' place: " .. tostring(x) .. "," .. tostring(y))
        assert(f.thead:IsShown() and not f.band:IsShown() and not f.grip:IsShown(), "not in the tracker look")
        assert(alpha == 0, "Blizzard's objectives still visible")
        local anyPoi = false
        for _, blk in pairs(f.blocks) do if blk.poi:IsShown() then anyPoi = true end end
        assert(anyPoi, "no quest icon in the tracker look")
        -- with its goals known a quest is shown by goal: the goal's line, everyone's count below it
        local goalLine = false
        for _, blk in pairs(f.blocks) do
            for _, rw in ipairs(blk.rows) do if rw.name:IsShown() and (rw.name:GetText() or ""):find(ns.L.TOG_TEST_GOAL, 1, true) and not rw.member then goalLine = true end end
        end
        assert(goalLine, "no goal line under the quest")
        -- three goals ("0/10 · 5/5 · 10/10" said nothing): each member's name, their three goals below it
        local qid
        for id2 in pairs(f.blocks) do if T.mine[id2] and T.members[T.TEST_NAME].quests[id2] and not T.mine[id2].done then qid = id2 end end
        T.todo[qid] = { goals = { { text = "Totem" }, { text = "Wolf" }, { text = "Bear" } } }
        T.mine[qid].prog = "0/10,5/5,3/10"; T.members[T.TEST_NAME].quests[qid].prog = "1/10,0/5,0/10"
        T:UpdateWindow()
        local blk, goalsSeen, counts = f.blocks[qid], 0, 0
        for _, rw in ipairs(blk.rows) do
            if rw.name:IsShown() then if rw.member then counts = counts + 1 else goalsSeen = goalsSeen + 1 end end
        end
        assert(goalsSeen == 6 and counts == 2, "by member: " .. goalsSeen .. " goal lines, " .. counts .. " names")
        -- a goal everyone has in full glows a moment, then leaves the list
        T.mine[qid].prog = "10/10,5/5,3/10"; T.members[T.TEST_NAME].quests[qid].prog = "10/10,0/5,0/10"
        T:UpdateWindow()
        assert(blk.goalDone[1], "goal done by all not noticed")
        -- while it folds up: its lines shrink and fade, the block gets shorter
        local fullBefore = blk.full
        blk.goalDone[1] = GetTime() - T.GOAL_FADE - T.GOAL_FOLD / 2
        T:UpdateWindow()
        local listed = 0
        for _, rw in ipairs(blk.rows) do if rw.name:IsShown() and not rw.member then listed = listed + 1 end end
        assert(listed == 6 and blk.full < fullBefore and blk.full > fullBefore - 2 * 16, "goal not folding: " .. tostring(blk.full) .. " / " .. tostring(fullBefore))
        blk.goalDone[1] = blk.goalDone[1] - 5
        T:UpdateWindow()
        goalsSeen = 0
        for _, rw in ipairs(blk.rows) do if rw.name:IsShown() and not rw.member then goalsSeen = goalsSeen + 1 end end
        assert(goalsSeen == 4, "goal done by all still listed: " .. goalsSeen)
        -- the level in front of the title, "+" for group quests, as the game's tracker writes it
        T.mine[qid].level, T.mine[qid].elite = 25, true
        T:UpdateWindow()
        assert(blk.title:GetText():sub(1, 6) == "[25+] ", "no level before the title: " .. tostring(blk.title:GetText()))
        T.mine[qid].level, T.mine[qid].elite = nil, nil
        T.todo[qid] = nil
        -- folded: only the header
        ForeverQoLPanelDB.together.trackerCollapsed = true; T:UpdateWindow()
        assert(not f.scroll:IsShown(), "not folded")
        ForeverQoLPanelDB.together.trackerCollapsed = false
        -- back to its own window: Blizzard's objectives come back
        ForeverQoLPanelDB.together.place = "window"; T:UpdateWindow()
        assert(alpha == 1 and f.band:IsShown() and not f.thead:IsShown(), "own window not restored")
        ObjectiveTrackerFrame = nil
    end
    -- the tooltip says what to do: the goals in words, without the counts
    do
        local realGQO = C_QuestLog.GetQuestObjectives
        C_QuestLog.GetQuestObjectives = function() return { { text = "Kobold Vermin slain: 3/10", numRequired = 10 }, { text = "2/5 Linen Cloth", numRequired = 5 }, { text = "Speak to Marshal", numRequired = 1 } } end
        local _, goals = T.WhatToDo(123)
        assert(#goals == 3 and goals[1].text == "Kobold Vermin slain" and goals[1].need == 10 and goals[2].text == "Linen Cloth" and goals[3].need == nil, "goals: " .. tostring(goals[1] and goals[1].text))
        C_QuestLog.GetQuestObjectives = function() return {} end
        local _, kept = T.WhatToDo(123)
        assert(#kept == 3, "goals not remembered")
        C_QuestLog.GetQuestObjectives = realGQO
    end
    -- done by both: as leader (in the test you lead) the group message - only as a preview, nothing to the chat
    local chatted, realSCM = {}, SendChatMessage
    SendChatMessage = function(msg, ch) chatted[#chatted + 1] = msg end
    T:TestFinish()
    SendChatMessage = realSCM
    assert(T.announced.group[900001] == "said" and #chatted == 0, "group message in the test: " .. tostring(chatted[1]))
    -- the leader picks and hides a quest: said as well (in the test only as a preview), with the names and a link
    local printed, realPrint = {}, print
    print = function(...) printed[#printed + 1] = table.concat({ ... }, " ") end
    SendChatMessage = function(msg) chatted[#chatted + 1] = msg end
    T:Pick(900003)
    T:Hide(900003)
    SendChatMessage, print = realSCM, realPrint
    assert(#chatted == 0, "pick / hide sent to the chat in the test")
    local sawPick, sawHide = false, false
    for _, line in ipairs(printed) do
        if line:find("|Hquest:900003:", 1, true) and line:find(T.TEST_NAME, 1, true) then
            if line:find(ns.L.TOG_ANN_PICK_A:sub(1, 6), 1, true) or line:find(ns.L.TOG_ANN_PICK_B:sub(1, 6), 1, true) then sawPick = true end
            if line:find(ns.L.TOG_ANN_HIDE_A:sub(1, 6), 1, true) or line:find(ns.L.TOG_ANN_HIDE_B:sub(1, 6), 1, true) then sawHide = true end
        end
    end
    assert(sawPick and sawHide, "pick / hide preview: " .. tostring(printed[1]))
    local link = T.QuestLink(900001)
    assert(link:find("|Hquest:900001:", 1, true) and link:find(T.TitleOf(900001), 1, true), "quest link: " .. link)
    local tst = ForeverQoLPanelDB.together.state
    assert(tst.active[900001] and tst.allDone[900001], "test quest done by both, but not marked")
    -- the partner turns it in (the reminder), then I do: gone for good
    T:TestPartnerTurnIn()
    assert(T.watch[900001] and T.turnedIn[T.TEST_NAME][900001], "partner's turn-in in the test")
    T:Alarm(900001)
    assert(T.notes[900001]:IsShown(), "test turn-in note")
    -- a second quest waiting at the same time: its note stands below the first, not over it
    local second = 900002
    local rest = {}
    for k, v in pairs(T.mine) do if k ~= second then rest[k] = v end end
    T:MyTurnIn(second)
    T:ApplyMine(rest)
    assert(T.watch[second], "second turn-in not watched")
    T:Alarm(second)
    local n1, n2 = T.notes[900001], T.notes[second]
    assert(n1:IsShown() and n2:IsShown(), "both notes shown")
    local _, rel = n2:GetPoint(1)
    assert(rel == n1, "second note not below the first")
    -- after my own turn-in the note still knows the quest's name
    assert(not tostring(n2.title:GetText()):find("^#"), "turned-in quest lost its title: " .. tostring(n2.title:GetText()))
    T:Acknowledge(second)
    T:Acknowledge(900001)   -- in the test you lead
    assert(not T.notes[900001]:IsShown(), "test note not confirmed")
    T:TestMyTurnIn()
    assert(not tst.active[900001] and tst.finished[900001], "test quest not finished")
    -- too far away: the partner's rows dim
    T:TestFar()
    local farShown = false
    for _, blk in pairs(ForeverQoLPanelTogether.blocks) do
        for _, rw in ipairs(blk.rows) do if rw.far:IsShown() then farShown = true end end
    end
    assert(farShown, "too far away not shown")
    T:TestFar()
    T:Test()   -- the same button ends it
    assert(T.mine == before and not T.testing, "together test not cleaned up")
    assert(not next(T.members) and not ForeverQoLPanelDB.together.state, "group left, not forgotten")
    -- with quests in your log the test uses those first (their real goals and tooltip), made-up ones after them
    do
        local QL = C_QuestLog
        local rN, rI, rM = QL.GetNumQuestLogEntries, QL.GetInfo, T.mine
        QL.GetNumQuestLogEntries = function() return 2 end
        QL.GetInfo = function(i) return i == 1 and { isHeader = true, title = "Elwynn" } or { questID = 4711, title = "Kobolds" } end
        T.mine = { [4711] = { done = false, prog = "3/10,0/1", title = "Kobolds", zone = "Elwynn" } }
        T:Test(); T:TestAdd(); T:TestAdd()
        assert(T.mine[4711] and T.mine[4711].prog == "3/10,0/1", "real quest not used first")
        assert(T.members[T.TEST_NAME].quests[4711].prog == "0/10,0/1", "partner not from nothing: " .. tostring(T.members[T.TEST_NAME].quests[4711].prog))
        assert(T.mine[900002], "made-up quest not after the real ones")
        -- "Goal done": everyone reaches one open goal of a quest in full (not the last)
        assert(T:TestGoal() == 4711 and T.mine[4711].prog == "10/10,0/1" and T.members[T.TEST_NAME].quests[4711].prog == "10/10,0/1",
            "test goal: " .. tostring(T.mine[4711].prog) .. " / " .. tostring(T.members[T.TEST_NAME].quests[4711].prog))
        assert(T:TestGoal() == nil, "test goal done with only one open goal left")
        assert(T.TestStep("9/10,0/1") == "9/10,0/1" and T.TestDone("3/10,0/1") == "10/10,1/1", "test progress steps")
        T:Test()
        assert(T.mine == T.mine and not T.testing, "test with real quests not ended")
        QL.GetNumQuestLogEntries, QL.GetInfo, T.mine = rN, rI, rM
    end
end
-- the settings the newest version brought carry the "new" mark, and so does their page in the navigation
do
    local fresh = ns.Options.FreshSettings()
    local tog
    for _, p in ipairs(ns.Options.PAGES) do if p.title == "SEC_TOGETHER" then tog = p end end
    assert(tog, "together page")
    -- a new setting on the radar page (the list placed freely): marked there and on the page
    local rad
    for _, p in ipairs(ns.Options.PAGES) do if p.title == "SEC_RADAR" then rad = p end end
    local radFresh = { [ns.db.radar] = { listFree = true } }
    assert(rad and ns.Options.PageIsNew(rad, radFresh) and not ns.Options.FeatureIsNew(rad, radFresh), "radar page not marked new")
    local rspecs = ns.Options.Compact(rad.build())
    ns.Options.MarkPage(rad, rspecs, radFresh)
    local freeMarked = false
    for _, sp in ipairs(rspecs) do if sp.key == "listFree" and sp.isNew then freeMarked = true end end
    assert(freeMarked, "new radar setting not marked")
    -- the released copy shows no "Try it" tab of questing together (that test is for the development copy only)
    assert(ns.name == "ForeverQoLPanel", "smoke test runs as " .. tostring(ns.name))
    for _, sp in ipairs(ns.Options.Compact(tog.build())) do
        assert(not (sp.type == "header" and sp.label == ns.L.SEC_RADAR_TEST), "'Try it' tab for users")
        assert(sp.type ~= "button" or sp.label == ns.L.OPT_POS_RESET or sp.label == ns.L.CMP_TITLE, "test buttons for users: " .. tostring(sp.label))
    end
    -- new settings on an older page: marked there, the older ones not
    local partial = { [ns.db.together] = { announceMine = true } }
    assert(not ns.Options.FeatureIsNew(tog, partial) and ns.Options.PageIsNew(tog, partial), "partly new page")
    local specs = ns.Options.Compact(tog.build())
    ns.Options.MarkPage(tog, specs, partial)
    local markedNew, markedOld = false, false
    for _, sp in ipairs(specs) do
        if sp.key == "announceMine" and sp.isNew then markedNew = true end
        if sp.key == "turnInWatch" and sp.isNew then markedOld = true end
    end
    assert(markedNew and not markedOld, "new marks on the together page")
    -- a feature new as a whole (its main switch is new): marked in the navigation only, not on its settings
    local whole = { [ns.db.together] = { enabled = true, window = true } }
    assert(ns.Options.FeatureIsNew(tog, whole) and ns.Options.PageIsNew(tog, whole), "whole new feature")
    specs = ns.Options.Compact(tog.build())
    ns.Options.MarkPage(tog, specs, whole)
    for _, sp in ipairs(specs) do assert(not sp.isNew, "a setting of a whole new feature is marked") end
end
-- radar warnings: the target button sits over the warning but is not anchored to it (else the warning could not be
-- hidden in a fight); the warning goes away; stealth and "targets you" marks run out; the list placed freely
do
    local R = ns.Radar
    -- targeting needs the whole name (Forever: first and last name): both ways of writing it are tried
    local m = R.TargetMacro({ name = "Ha", full = "Ha-Ruth" })
    assert(m:find("/targetexact Ha\\n", 1, true) and m:find("/targetexact Ha-Ruth", 1, true) and m:find("/targetexact Ha Ruth", 1, true),
        "target macro: " .. m)
    assert(R.TargetMacro({ name = "Solo" }) == "/target Solo\\n/targetexact Solo", "target macro without a last name: " .. R.TargetMacro({ name = "Solo" }))
    -- an enemy known by the first name only: the whole name a group member reports is taken over
    R.list.Halb = { name = "Halb", full = "Halb", first = GetTime(), last = GetTime() }
    local realZone = GetZoneText
    GetZoneText = function() return "Wald" end
    R:Reported({ "Halb", "Halb-Mond", "ROGUE", "30", "Wald", "t" }, "PARTY", "Partner")
    GetZoneText = realZone
    assert(R.list.Halb and R.list.Halb.full == "Halb-Mond", "reported whole name not taken over: " .. tostring(R.list.Halb and R.list.Halb.full))
    R.list.Halb = nil
    assert(R.ShowName({ name = "Ha", full = "Ha-Ruth" }) == "Ha Ruth", "radar list name")
    R:ShowAlert({ name = "Ha", full = "Ha-Ruth", class = "ROGUE", level = 28 }, "target")
    assert(R.buttons.target:GetAttribute("macrotext"):find("Ha Ruth", 1, true), "warning button targets the first name only")
    local warn, btn = R.alerts.target, R.buttons.target
    assert(warn:IsShown(), "target warning not shown")
    local _, rel = btn:GetPoint(1)
    assert(rel ~= warn, "target button anchored to the warning")
    R:HideAlert("target")
    assert(not warn:IsShown(), "target warning stays")
    R.list.Schleicher = { name = "Schleicher", first = GetTime(), last = GetTime(), stealth = true, stealthAt = GetTime() - 25,
        targetsMe = true, tmSeen = GetTime() - 15 }
    R:Expire()
    assert(R.list.Schleicher and not R.list.Schleicher.stealth and not R.list.Schleicher.targetsMe, "marks do not run out")
    R.list.Schleicher = nil
    -- only reported (never seen by you): the row is faded; seen by you, even a while ago, it is full
    assert(R.InSight({ inSight = GetTime() - 2 }) and R.InSight({ inSight = GetTime() - 60 }) and not R.InSight({}), "seen by you")
    local fr = { name = obj("FontString"), icon = obj("Texture"), level = obj("FontString"), stealth = obj("Texture"), aim = obj("Texture") }
    local alphaSeen
    fr.name.SetAlpha = function(_, a) alphaSeen = a end
    R.RowAlpha(fr, {})
    assert(alphaSeen and alphaSeen < 1, "reported-only row not faded")
    R.RowAlpha(fr, { inSight = GetTime() - 60 })
    assert(alphaSeen == 1, "row seen by you faded")
    -- the order: dangerous first, then the nearest (within reach, nameplate, just seen, seen earlier, reported only)
    local now = GetTime()
    R.list = {
        Gemeldet = { name = "Gemeldet", first = now, last = now },
        Frueher = { name = "Frueher", first = now, last = now, inSight = now - 30 },
        Plakette = { name = "Plakette", first = now, last = now, inSight = now, plateAt = now },
        Nah = { name = "Nah", first = now, last = now, inSight = now, plateAt = now, nearAt = now },
        Gesehen = { name = "Gesehen", first = now, last = now, inSight = now },
        Schleicher = { name = "Schleicher", first = now, last = now, stealth = true, stealthAt = now },
    }
    local order = {}
    for i, e in ipairs(R:Sorted()) do order[i] = e.name end
    assert(table.concat(order, ",") == "Schleicher,Nah,Plakette,Gesehen,Frueher,Gemeldet", "radar order: " .. table.concat(order, ","))
    -- a heading with a line for each group: dangerous, near (2), seen (2), reported = 4
    ns.db.radar.listFree, R.dismissed = true, false
    R:UpdateList()
    local shownSeps = 0
    for _, s in ipairs(R.frame.seps or {}) do if s:IsShown() then shownSeps = shownSeps + 1 end end
    assert(shownSeps == 4, "radar group lines: " .. shownSeps)
    local heads = {}
    for _, h in ipairs(R.frame.heads or {}) do if h:IsShown() then heads[#heads + 1] = h:GetText() end end
    assert(heads[1] == ns.L.RADAR_GRP_DANGER and heads[4] == ns.L.RADAR_GRP_REPORTED, "radar group headings: " .. table.concat(heads, ","))
    -- placed freely: with its title band (below the panel element it has none)
    assert(R.frame.title:IsShown() and R.frame.title:GetText() == ns.L.ITEM_radar and tostring(R.frame.count:GetText()) == "6",
        "radar list title band")
    -- made-up enemies of the test: at their own nearness, nearness 5 counts as reported only (faded)
    assert(R.Nearness({ test = true, testNear = 1 }) == 1 and not R.InSight({ test = true, testNear = 5 })
        and R.InSight({ test = true, testNear = 3 }), "test enemies' nearness")
    ns.db.radar.listFree = false
    R.list = {}
    R:UpdateList()
    ns.db.radar.listFree, ns.db.radar.listPos = true, { 300, 700 }
    R.list.Frei = { name = "Frei", first = GetTime(), last = GetTime() }
    R.dismissed = false
    R:UpdateList()
    local lf = R.frame
    local point, relTo, relPoint, x, y = lf:GetPoint(1)
    assert(lf:IsShown() and point == "TOPLEFT" and relTo == UIParent and x == 300 and y == 700, "free radar list not at its place")
    -- never anchored to the panel element or a warning (its protected rows would make those protected too)
    ns.db.radar.listFree = false
    R:UpdateList()
    for i = 1, 3 do
        local _, anchor = lf:GetPoint(i)
        assert(anchor == nil or anchor == UIParent, "radar list anchored to " .. tostring(anchor and anchor.GetName and anchor:GetName() or anchor))
    end
    -- the box unticked: back to its usual place at once (the options call ns.Refresh)
    ns.db.radar.listFree = false
    ns.Refresh()
    local pointBack, _, _, xBack, yBack = lf:GetPoint(1)
    assert(not (lf:IsShown() and pointBack == "TOPLEFT" and xBack == 300 and yBack == 700), "radar list stays free after unticking")
    R.list.Frei, ns.db.radar.listPos = nil, nil
    R:UpdateList()
end
-- XP and reputation bar share a page with a tab each; the second tab shows the reputation settings
do
    local idx
    for i, p in ipairs(ns.Options.PAGES) do if p.title == "SEC_BARS" then idx = i end end
    assert(idx and #ns.Options.PAGES[idx].tabs == 3, "bars page with tabs")
    ns.Options.tabOf = { [idx] = 2 }
    ns.Options:Show(idx)
    local tabs = ns.Options.frame.body.tabs
    assert(tabs[2]:IsShown() and tabs[2].glow:IsShown() and not tabs[1].glow:IsShown(), "reputation tab not chosen")
    -- long pages are split into tabs at their section headers
    for _, title in ipairs({ "SEC_ELEMENTS", "SEC_WARNINGS", "SEC_LOOTOPT", "SEC_RADAR" }) do
        local i2
        for i, p in ipairs(ns.Options.PAGES) do if p.title == title then i2 = i end end
        ns.Options.tabOf = { [i2] = 2 }
        ns.Options:Show(i2)
        assert(tabs[2]:IsShown() and tabs[2].glow:IsShown(), "header tabs on " .. title)
    end
    ns.Options.tabOf = nil
end
-- nameplates: quest marks and combo points share a page, a tab each, with the sample plate on top
do
    local idx
    for i, p in ipairs(ns.Options.PAGES) do if p.title == "SEC_NAMEPLATES" then idx = i end end
    assert(idx and #ns.Options.PAGES[idx].tabs == 3, "nameplates page with tabs")
    for tab = 1, 3 do
        ns.Options.tabOf = { [idx] = tab }
        ns.Options:Show(idx)
        -- the preview in the window beside the options, not in the page
        local panel = ns.Options.frame.previewPanel
        local pv = panel and panel.pool.nppreview
        assert(panel:IsShown() and pv and pv[1] and pv[1]:IsShown() and pv[1].mark and pv[1].combo and pv[1].threat and pv[1].threat:IsShown() and pv[1].cast and pv[1].cast:IsShown(), "nameplate preview on tab " .. tab)
        local inPage = ns.Options.frame.pool.nppreview
        assert(not (inPage and inPage.n and inPage.n > 0), "preview in the page")
    end
    ns.Options:OpenPage("SEC_NAMEPLATES", 2)
    -- a changed size or look shows in the preview at once
    local npd = ns.db.nameplates
    local size, style = npd.comboSize, npd.comboStyle
    npd.comboSize, npd.comboStyle = 28, "jade"
    ns.Refresh()
    local row = ns.Options.frame.previewPanel.pool.nppreview[1].combo
    assert(row.size == 28 and row.styled == ns.ComboPlates.STYLES.jade, "combo preview follows size and look")
    npd.comboSize, npd.comboStyle = size, style
    ns.Refresh()
    local di
    for i, p in ipairs(ns.Options.PAGES) do if p.title == "SEC_DRUIDMANA" then di = i end end
    assert(di, "druid mana page")
    ns.Options:Show(di)
    local mp = ns.Options.frame.previewPanel.pool.manapreview
    assert(mp and mp[1] and mp[1].mana, "druid mana preview")
    -- the emote wheel's preview; a page without one closes the window
    local ei
    for i, p in ipairs(ns.Options.PAGES) do if p.title == "SEC_EMOTES" then ei = i end end
    ns.Options:Show(ei)
    local ep = ns.Options.frame.previewPanel.pool.emotepreview
    assert(ep and ep[1] and ep[1].wheel.count == 5 and ep[1].wheel.slots[1].token == "HELLO", "emote wheel preview")
    -- the notices: their examples in the set look; questing together: the window's picture
    for i, p in ipairs(ns.Options.PAGES) do if p.title == "SEC_WARNINGS" then ns.Options:Show(i) end end
    local wp = ns.Options.frame.previewPanel.pool.warnpreview
    assert(ns.Options.frame.previewPanel:IsShown() and wp and wp[1] and wp[1].stage.rows[2] and wp[1].stage.rows[2]:IsShown(), "notices preview")
    -- loot text and procs: animated examples in the set look
    for i, p in ipairs(ns.Options.PAGES) do if p.title == "SEC_LOOTTEXT" then ns.Options:Show(i) end end
    local lp = ns.Options.frame.previewPanel.pool.lootpreview
    assert(lp and lp[1] and lp[1]:IsShown(), "loot text preview")
    lp[1].scripts.OnUpdate(lp[1], 1)
    assert(lp[1].lines[1]:IsShown(), "loot line rises")
    for i, p in ipairs(ns.Options.PAGES) do if p.title == "SEC_PROCS" then ns.Options:Show(i) end end
    local pp = ns.Options.frame.previewPanel.pool.procpreview
    assert(pp and pp[1] and pp[1]:IsShown(), "proc preview")
    pp[1].scripts.OnUpdate(pp[1], 3.1)
    for i, p in ipairs(ns.Options.PAGES) do if p.title == "SEC_TOGETHER" then ns.Options:Show(i) end end
    local tp = ns.Options.frame.previewPanel.pool.togpreview
    assert(ns.Options.frame.previewPanel:IsShown() and tp and tp[1] and tp[1]:IsShown() and tp[1].mode == "window", "questing together preview")
    tp[1].t = 0
    tp[1].scripts.OnUpdate(tp[1], 1)
    assert(tp[1].win.blocks[1].rows[2].dash:IsShown() and not tp[1].win.thead:IsShown(), "preview: goals in the own window")
    tp[1].scripts.OnUpdate(tp[1], 10)
    assert(tp[1].win.blocks[1].rows[1].prog:GetText():find(ns.L.TOG_DONE, 1, true), "quest done in the preview")
    -- the look follows the setting while it shows
    local place = ns.db.together.place
    ns.db.together.place = "tracker"
    tp[1].scripts.OnUpdate(tp[1], 0.1)
    assert(tp[1].win.thead:IsShown() and tp[1].win.qhead:IsShown(), "preview in the tracker look")
    ns.db.together.place = place
    tp[1].scripts.OnUpdate(tp[1], 0.1)
    assert(not tp[1].win.thead:IsShown(), "preview back in the own window")
    local tv = ns.Together.MakePreview(UIParent)
    assert(ns.Together.FillPreview(tv, 520, { mode = "turnin" }) > 100 and tv.note:IsShown(), "turn-in preview")
    tv.scripts.OnUpdate(tv, 0.5)
    assert(tv.win.blocks[1].rows[2].prog:GetText():find(ns.L.TOG_TURNEDIN, 1, true), "turn-in preview: turned in")
    -- the radar: enemies come in, the stealth warning shows
    for i, p in ipairs(ns.Options.PAGES) do if p.title == "SEC_RADAR" then ns.Options:Show(i) end end
    local rp = ns.Options.frame.previewPanel.pool.radarpreview
    assert(rp and rp[1] and rp[1]:IsShown(), "radar preview")
    rp[1].t = 0
    rp[1].scripts.OnUpdate(rp[1], 5)
    assert(rp[1].list.rows[3]:IsShown() and rp[1].stealth:IsShown() and not rp[1].target:IsShown(), "radar scene at 5 s")
    for i, p in ipairs(ns.Options.PAGES) do if p.title == "SEC_GAMEPLAY" then ns.Options:Show(i) end end
    assert(not ns.Options.frame.previewPanel:IsShown(), "preview window on a page without one")
    ns.Options.tabOf = nil
end
-- options: the main sections in the icon bar, the list only the chosen section's pages; a click on a section
-- opens its last (else first) page
do
    local O, f = ns.Options, ns.Options.frame
    local groups = {}
    for _, p in ipairs(O.PAGES) do if not groups[p.group] then groups[p.group] = true; groups[#groups + 1] = p.group end end
    assert(f.rail and f.railRows[#groups] and f.railRows[#groups]:IsShown() and not (f.railRows[#groups + 1] and f.railRows[#groups + 1]:IsShown()), "icon bar")
    local ci
    for n, g in ipairs(groups) do if g == "NAV_COMBAT" then ci = n end end
    assert(ci, "combat section")
    f.railRows[ci].scripts.OnClick(f.railRows[ci])
    assert(O.PAGES[O.index].group == "NAV_COMBAT", "section click: " .. tostring(O.PAGES[O.index].group))
    local shown = 0
    for _, r in ipairs(f.navRows) do if r:IsShown() then shown = shown + 1 end end
    assert(shown == 6, "list of the combat section (title + 5 pages): " .. shown)
    -- the nameplates page, then away and back: the section opens it again
    local dm
    for i, p in ipairs(O.PAGES) do if p.title == "SEC_NAMEPLATES" then dm = i end end
    O:Show(dm)
    f.railRows[1].scripts.OnClick(f.railRows[1])
    f.railRows[ci].scripts.OnClick(f.railRows[ci])
    -- the start section has one page: no list, the page takes the width; a class head and tiles to other pages
    f.railRows[1].scripts.OnClick(f.railRows[1])
    assert(not f.nav:IsShown() and f.navOn == false, "start page without a list")
    -- the head names your class, the class's switches are tiles that switch on a click
    assert(f.body.title:GetText():find(select(1, UnitClass("player")), 1, true), "class in the head: " .. tostring(f.body.title:GetText()))
    local tiles = f.pool.jump
    assert(tiles and tiles[1] and tiles[1]:IsShown(), "start page tiles")
    local entry = O.CLASS_START[select(2, UnitClass("player"))]
    if entry and entry.quick then
        local tg = f.pool.toggle
        assert(tg and tg[1] and tg[1]:IsShown(), "quick settings as tiles")
    end
    tiles[1].scripts.OnClick(tiles[1])
    assert(O.PAGES[O.index].title == "SEC_PROCS" and f.nav:IsShown(), "start tile opens its page")
    assert(f.search:GetParent() == f, "search in the header")
    f.railRows[ci].scripts.OnClick(f.railRows[ci])
    -- the proc page (opened from the start tile) is in the combat section now: its last page
    assert(O.PAGES[O.index].title == "SEC_PROCS", "last page of a section not kept: " .. tostring(O.PAGES[O.index].title))
end
-- Lua errors: caught (ours and others'), counted up when the same again, the mark shown, listed with the full text
do
    local E = ns.Errors
    E.Clear()
    local played = {}
    local realPS = ns.Warnings.PlaySound
    ns.Warnings.PlaySound = function(c) played[#played + 1] = c end
    pcall(E.handler, "Interface/AddOns/ForeverQoLPanel/XPBar.lua:12: attempt to index a nil value")
    pcall(E.handler, "Interface/AddOns/ForeverQoLPanel/XPBar.lua:12: attempt to index a nil value")
    pcall(E.handler, "Interface/AddOns/OtherThing/Main.lua:3: boom")
    local list = ns.db.errors.list
    assert(#list == 2 and list[2].count == 2 and E.IsOurs(list[2].addon) and list[1].addon == "OtherThing", "errors caught")
    assert(#played == 1 and played[1] == "fsError", "error sound once: " .. #played)
    -- a second later: another error sounds again, the same one not yet
    local realGT = GetTime
    GetTime = function() return 102 end
    local saved = {}
    for i, x in ipairs(ns.db.errors.list) do saved[i] = { x, x.count } end
    pcall(E.handler, "Interface/AddOns/ForeverQoLPanel/XPBar.lua:12: attempt to index a nil value")
    assert(#played == 1, "twice in the same moment: a flood, quiet")
    pcall(E.handler, "Interface/AddOns/OtherThing/Main.lua:3: boom")
    assert(#played == 2, "the same error again, seconds later: its sound again")
    pcall(E.handler, "Interface/AddOns/OtherThing/Main.lua:9: bang")
    assert(#played == 2, "not over the last sound")
    GetTime = function() return 104 end
    pcall(E.handler, "Interface/AddOns/OtherThing/Main.lua:9: bang")
    pcall(E.handler, "Interface/AddOns/OtherThing/Main.lua:9: bang")
    assert(#played == 3, "next error: its sound")
    GetTime = function() return 106 end
    pcall(E.handler, "Interface/AddOns/OtherThing/Main.lua:9: bang")
    assert(#played == 3, "a flood stays quiet")
    table.remove(played)
    GetTime = realGT
    for i = #ns.db.errors.list, 1, -1 do ns.db.errors.list[i] = nil end
    for i, x in ipairs(saved) do x[1].count = x[2]; ns.db.errors.list[i] = x[1] end
    table.remove(played)
    -- the mark in the panel left of the pin (the panel opens for it), gone after a few seconds
    local El = ns.Elements
    local w0 = El.errShare
    El.TweenStep(1)
    assert(El.errOn and El.errMark:IsShown() and El.errShare == 1 and (w0 or 0) < 1, "error mark in the panel, gliding in")
    assert(E.popup and E.popup:IsShown() and E.popup.src:GetText():find("OtherThing", 1, true), "what happened, at the mark")
    El.errUntil = 0
    El.errMark.scripts.OnUpdate(El.errMark, 0.1)
    El.TweenStep(1)
    assert(not El.errOn and not El.errMark:IsShown() and not E.popup:IsShown(), "error mark gone")
    local all, ours = E.Counts()
    assert(all == 2 and ours == 1, "error counts")
    assert(E.Report(list[2]):find("attempt to index", 1, true), "error report")
    -- settings and the list: a tab each; the list with the addons' pictures, the text coloured, the copy plain
    ns.Options:OpenPage("SEC_ERRORS", 2)
    local v = ns.Options.frame.pool.custom_errors
    assert(v and v[1] and v[1].rows[1]:IsShown() and v[1].rows[2]:IsShown(), "error list in the options")
    -- the chosen error's text in the window beside the options
    local panel = ns.Options.frame.previewPanel
    local code = panel.pool.errorcode and panel.pool.errorcode[1]
    assert(panel:IsShown() and code and code:IsShown() and code.report and code.report:find("boom", 1, true), "error text beside the options")
    v[1].rows[2].scripts.OnClick(v[1].rows[2])
    code = panel.pool.errorcode[1]
    assert(code.report:find("attempt to index", 1, true), "picked error's text")
    -- more than ten: pages to turn
    for i = 1, 12 do pcall(E.handler, "Interface/AddOns/Many/A.lua:" .. i .. ": number " .. i) end
    ns.Options:Render(true)
    v = ns.Options.frame.pool.custom_errors
    assert(v[1].next:IsShown() and v[1].rows[10]:IsShown(), "pages")
    v[1].next.scripts.OnClick(v[1].next)
    v = ns.Options.frame.pool.custom_errors
    assert(E.page == 2 and v[1].rows[4]:IsShown() and not v[1].rows[5]:IsShown(), "second page: " .. E.page)
    E.page, E.sel = 1, 2
    assert(E.IconOf("ForeverQoLPanel") == ns.Tex("logo") and E.IconOf(nil):find("QuestionMark"), "addon pictures")
    local xp
    for _, e in ipairs(ns.db.errors.list) do if e.msg:find("XPBar", 1, true) then xp = e end end
    local pretty = E.Pretty(xp)
    assert(pretty:find("|cffffd200:12:|r", 1, true) and pretty:find("XPBar.lua", 1, true) and not E.Report(xp):find("|cff", 1, true), "coloured text, plain copy")
    -- copy: the plain text selected in a box (the game refuses its clipboard to addons)
    code = panel.pool.errorcode[1]
    code.copy.scripts.OnClick(code.copy)
    assert(code.edit:IsShown() and code.edit:GetText() == code.report, "text selected to copy")
    -- switched off: nothing caught
    ns.db.errors.enabled = false
    local before = #ns.db.errors.list
    pcall(E.handler, "Interface/AddOns/OtherThing/Main.lua:9: again")
    assert(#ns.db.errors.list == before and #played == 1, "off: nothing caught")
    ns.db.errors.enabled = true
    E.Clear()
    ns.Elements:HideErrorMark(); ns.Elements.TweenStep(1)
    ns.Warnings.PlaySound = realPS
end
-- combo points: a row at the target's plate, each point a bar over i-1..i fed with the plain value
do
    local C, realClass, realGCP, realUIU, realUCA = ns.ComboPlates, UnitClass, GetComboPoints, UnitIsUnit, UnitCanAttack
    local realPT, realPM = UnitPowerType, UnitPowerMax
    MOCK_SetValue = function(self, v) self._value = v end
    UnitClass = function() return "Rogue", "ROGUE" end
    UnitPowerType = function() return 3 end
    UnitPowerMax = function() return 5 end
    local pts = { target = 3, nameplate2 = 0 }
    GetComboPoints = function(_, u) return pts[u] or 0 end
    UnitIsUnit = function(a, b) return a == "nameplate1" and b == "target" end
    UnitCanAttack = function() return true end
    local plates = { nameplate1 = obj("Frame"), nameplate2 = obj("Frame") }
    local realNP = C_NamePlate.GetNamePlateForUnit
    C_NamePlate.GetNamePlateForUnit = function(u) return plates[u] end
    local realShown = ns.Nameplates.shown
    ns.Nameplates.shown = { nameplate1 = true, nameplate2 = true }
    C:Update()
    local row = C.rows[plates.nameplate1]
    assert(row and row:IsShown() and row.count == 5 and row.dots[3]._value == 3, "combo row on the target")
    assert(not (C.others[plates.nameplate2] and C.others[plates.nameplate2]:IsShown()), "no row without points")
    -- your points left on another enemy: a quieter row without sockets
    pts.nameplate2 = 2
    C:Update()
    local other = C.others[plates.nameplate2]
    assert(other and other:IsShown() and other.sockets == false, "row on the enemy holding the points")
    -- a druid outside Cat Form: nothing
    UnitClass = function() return "Druid", "DRUID" end
    UnitPowerType = function() return 0 end
    C:Update()
    assert(not row:IsShown() and not other:IsShown(), "druid without energy shows no points")
    ns.Nameplates.shown, C_NamePlate.GetNamePlateForUnit = realShown, realNP
    UnitClass, GetComboPoints, UnitIsUnit, UnitCanAttack, UnitPowerType, UnitPowerMax = realClass, realGCP, realUIU, realUCA, realPT, realPM
    MOCK_SetValue = nil
end
-- threat: a box at each enemy's level box, the game's numbers handed on; hidden off the threat list
do
    local T, realUDTS, realNP = ns.ThreatPlates, UnitDetailedThreatSituation, C_NamePlate.GetNamePlateForUnit
    local realUCA, realShown = UnitCanAttack, ns.Nameplates.shown
    local plate, other = obj("Frame"), obj("Frame")
    C_NamePlate.GetNamePlateForUnit = function(u) return u == "nameplate1" and plate or other end
    UnitCanAttack = function() return true end
    UnitDetailedThreatSituation = function(_, u) if u == "nameplate1" then return false, 2, 92, 105 end return nil, nil, nil, nil end
    ns.Nameplates.shown = { nameplate1 = true, nameplate2 = true }
    T:Update()
    local box = T.boxes[plate]
    assert(box and box:IsShown() and box.text:GetText() ~= "?", "threat box on the enemy")
    assert(not (T.boxes[other] and T.boxes[other]:IsShown()), "no box off the threat list")
    ns.db.nameplates.threatGroup = true
    T:Update()
    assert(not box:IsShown(), "only in a group")
    ns.db.nameplates.threatGroup = false
    -- aggro colour: a bar of ours over the health bar while the enemy is on you (non-tank colour), none when off
    ns.db.nameplates.threatTint = true
    UnitDetailedThreatSituation = function(_, u) if u == "nameplate1" then return true, 3, 100, 110 end return nil, nil, nil, nil end
    T:Update()
    local tint = T.tints[plate]
    assert(tint and tint:IsShown() and T.TintColor() == ns.db.nameplates.threatTintColor, "aggro colour on the enemy")
    assert(not T.tints[other], "aggro colour off the threat list")
    ns.db.nameplates.threatTint = false
    T:Update()
    assert(not tint:IsShown() and T.TintColor() == nil, "aggro colour while off")
    UnitDetailedThreatSituation, C_NamePlate.GetNamePlateForUnit, UnitCanAttack, ns.Nameplates.shown = realUDTS, realNP, realUCA, realShown
end
-- quick emotes: the key opens the wheel with the five default emotes; letting go over one does it, the middle
-- cancels; a short tap leaves it open; the options' count changes the wheel
do
    local E = ns.EmoteWheel
    local realGCP, realCI, realTime = GetCursorPosition, C_ChatInfo, GetTime
    local done = {}
    C_ChatInfo = { PerformEmote = function(t) done[#done + 1] = t end }
    local now = 100
    GetTime = function() return now end
    local cx, cy = 0, 0
    GetCursorPosition = function() return cx, cy end
    E:Frame()
    E.catcher.wheel.GetCenter = function() return 500, 400 end
    E.catcher.wheel.GetEffectiveScale = function() return 1 end
    ForeverQoLPanel_EmoteWheel("down")
    assert(E:IsOpen() and E.count == 5 and E.slots[1].token == "HELLO" and E.slots[5].token == "BYE", "emote wheel opened")
    assert(E.slots[4].token == "SIT" and E.slots[3].token == "LAUGH" and E.slots[2].token == "THANK", "default emotes")
    cx, cy = 500, 500   -- straight up: the first emote
    now = now + 0.5
    ForeverQoLPanel_EmoteWheel("up")
    assert(not E:IsOpen() and done[1] == "HELLO", "emote not done: " .. tostring(done[1]))
    -- a short tap in the middle: stays open; a click in the middle cancels
    cx, cy = 500, 400
    now = now + 1
    ForeverQoLPanel_EmoteWheel("down"); ForeverQoLPanel_EmoteWheel("up")
    assert(E:IsOpen(), "a tap closed the wheel")
    E.catcher.scripts.OnMouseDown(E.catcher, "LeftButton")
    assert(not E:IsOpen() and #done == 1, "the middle did an emote")
    -- eight emotes; switched off, the key does nothing
    ForeverQoLPanelDB.emotes.count = 8
    E:Open(false)
    assert(E.count == 8 and E.slots[8]:IsShown(), "eight emotes")
    E:Close()
    ForeverQoLPanelDB.emotes.count = 5
    ForeverQoLPanelDB.emotes.enabled = false
    ForeverQoLPanel_EmoteWheel("down")
    assert(not E:IsOpen(), "wheel while off")
    ForeverQoLPanelDB.emotes.enabled = true
    assert(BINDING_NAME_FOREVERQOLPANEL_EMOTES, "binding name")
    -- a mouse button as the key (Ctrl + middle button): the capture takes it, its release in the open wheel chooses
    local bound
    local realSB, realGBK = SetBinding, GetBindingKey
    local realAlt, realCtrl, realShift = IsAltKeyDown, IsControlKeyDown, IsShiftKeyDown
    SetBinding = function(key, action) if action then bound = key end end
    IsAltKeyDown, IsShiftKeyDown = function() return false end, function() return false end
    IsControlKeyDown = function() return true end
    E:CaptureBinding()
    ns.Radar.capture.scripts.OnMouseDown(ns.Radar.capture, "MiddleButton")
    assert(bound == "CTRL-BUTTON3", "mouse button not captured: " .. tostring(bound))
    IsAltKeyDown, IsControlKeyDown, IsShiftKeyDown = realAlt, realCtrl, realShift
    GetBindingKey = function(action) if action == E.BINDING then return "CTRL-BUTTON3" end end
    cx, cy = 500, 400
    now = now + 1
    ForeverQoLPanel_EmoteWheel("down")
    cx, cy = 500, 500
    now = now + 0.5
    E.catcher.scripts.OnMouseUp(E.catcher, "MiddleButton")
    assert(not E:IsOpen() and done[#done] == "HELLO", "release of the mouse button did not choose")
    SetBinding, GetBindingKey = realSB, realGBK
    GetCursorPosition, C_ChatInfo, GetTime = realGCP, realCI, realTime
end
-- druid mana: in Cat Form the frame art swaps to the one with a third slot, the bar fills it; grey below the cost
do
    local D, realClass, realPT = ns.DruidMana, UnitClass, UnitPowerType
    local realUP, realUPM, realSpell, realIPS = UnitPower, UnitPowerMax, C_Spell, IsPlayerSpell
    UnitClass = function() return "Druid", "DRUID" end
    UnitPowerType = function() return 3 end
    UnitPower = function() return 400 end
    UnitPowerMax = function() return 2000 end
    IsPlayerSpell = function(id) return id == 768 end
    C_Spell = setmetatable({ GetSpellPowerCost = function(id) return id == 768 and { { type = 0, cost = 500 } } or {} end }, { __index = realSpell })
    local art = obj("Texture")
    PlayerFrame = obj("Frame")
    PlayerFrame.PlayerFrameContainer = obj("Frame")
    PlayerFrame.PlayerFrameContainer.FrameTexture = art
    PlayerFrameManaBar = obj("StatusBar")
    MOCK_SetAlpha = function(self, a) self._alpha = a end
    assert(D.ShiftCost() == 500, "shift cost: " .. tostring(D.ShiftCost()))
    D:Update()
    assert(D.shown and art._alpha == 0 and D.art:IsShown() and D.holder:IsShown(), "mana bar in Cat Form")
    assert(D.state == "low" and D.bar.low:IsShown() and D.bar.mark:IsShown(), "grey below the cost: " .. tostring(D.state))
    UnitPower = function() return 1500 end
    D:Power()
    assert(D.state == "enough" and not D.bar.low:IsShown(), "enough for a shift")
    -- back in caster form: the game's art again
    UnitPowerType = function() return 0 end
    D:Update()
    assert(not D.shown and art._alpha == 1 and not D.holder:IsShown(), "mana bar gone in caster form")
    UnitClass, UnitPowerType, UnitPower, UnitPowerMax, C_Spell, IsPlayerSpell = realClass, realPT, realUP, realUPM, realSpell, realIPS
    PlayerFrame, PlayerFrameManaBar, MOCK_SetAlpha = nil, nil, nil
end
-- proc alerts: without the game's aura container the addon draws them itself
do
    local P = ns.Procs
    local realClass, realAuras, realSpell, realPS = UnitClass, C_UnitAuras, IsPlayerSpell, ns.Warnings.PlaySound
    local played = {}
    ns.Warnings.PlaySound = function(s) played[#played + 1] = s end
    UnitClass = function() return "Schamane", "SHAMAN" end
    local stacks
    C_UnitAuras = setmetatable({ GetPlayerAuraBySpellID = function(id)
        if id == 408505 and stacks then return { applications = stacks, expirationTime = GetTime() + 12 } end
    end }, { __index = realAuras or {} })
    ns.db.procs.enabled = true
    P:BuildNative()
    -- the mock's container makes no slots: every one is noted as refused, the addon draws the pictures itself
    local info = P.nativeInfo
    assert(info and info.built == 0 and #info.failed > 0, "refused slots noted")
    stacks = 3
    P:Tick()
    local h = P.holders.maelstrom
    assert(h and h.own[1]:IsShown() and h.stack == 3, "maelstrom picture at 3 stacks")
    assert(#played == 0, "maelstrom sounds before it is full")
    stacks = 5
    P:Tick()
    assert(#played == 1 and played[1] == "fsProc", "maelstrom full: the power-up sound once")
    P:Tick()
    assert(#played == 1, "proc sound not again")
    stacks = 3
    P:Tick()
    -- in combat (stacks unreadable): full told by Lightning Bolt, instant and free
    stacks = nil
    local realSpell = C_Spell
    C_Spell = setmetatable({ GetSpellPowerCost = function() return {} end,
        GetSpellInfo = function() return { castTime = 0 } end }, { __index = realSpell or {} })
    P.lastSound = {}   -- (the same second: past the guard against double sounds)
    P:Tick()
    assert(#played == 2, "full in combat told by the spell")
    C_Spell = realSpell
    stacks = 3
    stacks = nil
    P:Tick()
    assert(not h.own[1]:IsShown(), "maelstrom gone")
    -- switched off: never shown
    ns.db.procs.on.maelstrom = false
    stacks = 5
    P:Tick()
    assert(not h.own[1]:IsShown(), "switched-off proc shown")
    ns.db.procs.on.maelstrom = nil
    stacks = nil
    -- the start page of the options: the shaman's settings and jumps
    local labels = {}
    for _, sp in ipairs(ns.Options.StartSpecs()) do
        labels[sp.label or ""] = true
        for _, t in ipairs(sp.type == "toggles" and sp.items or {}) do labels[t.label] = true end
    end
    assert(labels[ns.L.OPT_MW_FROM] and labels[ns.L.OPT_MW_GLOW], "shaman start page")
    -- a warrior: Overpower lights up while usable, for its short window
    UnitClass = function() return "Krieger", "WARRIOR" end
    IsPlayerSpell = function(id) return id == 7384 end
    local realUsable = IsUsableSpell
    IsUsableSpell = function(id) return id == 7384 end
    P:Tick()
    assert(P.holders.overpower and P.holders.overpower.own[1]:IsShown(), "overpower lit")
    IsUsableSpell = realUsable
    -- not usable for a moment: stays (no flicker); for longer: gone
    P:Tick()
    assert(P.holders.overpower.own[1]:IsShown(), "overpower flickers")
    P.holders.overpower.usableAt = GetTime() - 1
    P:Tick()
    assert(not P.holders.overpower.own[1]:IsShown(), "overpower gone")
    UnitClass, C_UnitAuras, IsPlayerSpell, ns.Warnings.PlaySound = realClass, realAuras, realSpell, realPS
end
-- ignored loot: the list, looting around it (left on the corpse / picked up and deleted), shift-click, bag button
do
    local LI, O = ns.LootIgnore, ns.Options
    local d = ForeverQoLPanelDB.lootopt
    local ok = LI:Add("2589")
    assert(ok and d.skip.i2589 and d.skip.i2589.id == 2589, "add by id")
    assert(not LI:Add("2589"), "added twice")
    assert(LI:Add("Wolf Fang") and d.skip["nwolf fang"], "add by name")
    assert(LI.Matches("|Hitem:2589|h[Linen]|h", nil) and LI.Matches(nil, "wolf FANG") and not LI.Matches("|Hitem:5|h[x]|h", "x"), "matches")
    -- the game's auto loot taken over while the list holds anything
    assert(d.skipUserAuto == true, "auto loot kept")
    local cv = {}
    local realCV, realSet = GetCVarBool, SetCVar
    local auto = true
    GetCVarBool = function() return auto end
    SetCVar = function(_, v) auto = v == "1"; cv[#cv + 1] = v end
    -- the auto loot key (Shift) taken over too: else Shift would make the game loot everything itself
    local mod = "SHIFT"
    GetModifiedClick = function() return mod end
    SetModifiedClick = function(_, v) mod = v end
    LI:SyncAuto()
    assert(auto == false, "game's auto loot off")
    assert(mod == "NONE" and d.skipUserMod == "SHIFT", "auto loot key taken over: " .. tostring(mod))
    -- a corpse with linen (ignored), wolf fang (ignored by name) and a sword: only the sword looted, the window closed
    local slots = { { "|Hitem:2589|h[Linen]|h", "Linen" }, { nil, "Wolf Fang" }, { "|Hitem:25|h[Sword]|h", "Sword" } }
    local realNum, realLink, realInfo, realSlot, realClose = GetNumLootItems, GetLootSlotLink, GetLootSlotInfo, LootSlot, CloseLoot
    local looted, closed = {}, false
    GetNumLootItems = function() return #slots end
    GetLootSlotLink = function(i) return slots[i][1] end
    GetLootSlotInfo = function(i) return 134400, slots[i][2], 1, nil, 1 end
    LootSlot = function(i) looted[#looted + 1] = i end
    CloseLoot = function() closed = true end
    -- Shift held: looting by hand, nothing taken
    local realShift0 = IsShiftKeyDown
    IsShiftKeyDown = function() return true end
    LI.lastLoot = nil
    LI:Loot()
    assert(#looted == 0, "Shift: nothing looted")
    IsShiftKeyDown = realShift0
    LI.lastLoot = nil
    assert(LI:Loot(), "loot handled")
    MOCK_runTimers()
    assert(#looted == 1 and looted[1] == 3 and closed, "only the sword looted, window closed")
    -- picked up and deleted: the linen is looted; it went onto a stack of 3 (now 5): exactly 2 are split off and deleted
    d.skipMode = "delete"
    looted, LI.lastLoot = {}, nil
    local stack, locked = 3, false
    local realCI, realSplit, realPick = C_Container.GetContainerItemInfo, C_Container.SplitContainerItem, C_Container.PickupContainerItem
    C_Container.GetContainerItemInfo = function(bag, slot)
        if bag == 0 and slot == 1 then return { itemID = 2589, stackCount = stack, isLocked = locked } end
    end
    local split, deleted, onCursor = nil, 0, false
    C_Container.SplitContainerItem = function(_, _, c) split = c; onCursor = true end
    C_Container.PickupContainerItem = function() onCursor = true end
    local realHas, realDel, realClear = CursorHasItem, DeleteCursorItem, ClearCursor
    CursorHasItem = function() return onCursor end
    DeleteCursorItem = function() deleted = deleted + 1; onCursor = false end
    ClearCursor = function() onCursor = false end
    LI:Loot()
    assert(looted[1] == 3 and looted[2] == 1 and LI.pending[2589], "linen picked up to delete")
    stack = 5
    -- the slot still locked at the bag update (the item moving in): looked at again shortly
    locked = true
    LI:DeleteLooted()
    assert(#LI.toDelete == 0 and LI.pending[2589], "locked slot taken too early")
    locked = false
    MOCK_runTimers()
    assert(#LI.toDelete == 1, "locked slot not looked at again")
    LI.toDelete[1] = nil
    LI.pending[2589] = { at = GetTime(), before = 3, name = "Linen" }
    -- after the bag update nothing is deleted yet (the game allows it only on a click): a window offers it
    LI:DeleteLooted()
    assert(deleted == 0 and #LI.toDelete == 1 and LI.delWin and LI.delWin:IsShown(), "delete waits for a click")
    LI.delWin.delete:GetScript("OnClick")(LI.delWin.delete)
    assert(split == 2 and deleted == 1 and not LI.pending[2589] and #LI.toDelete == 0 and not LI.delWin:IsShown(), "only the looted part deleted: " .. tostring(split))
    -- "Keep": nothing deleted, the window goes
    LI.toDelete[1] = { id = 2589, bag = 0, slot = 1, count = 1, name = "Linen" }
    LI:DeleteWindow()
    LI.delWin.keep:GetScript("OnClick")(LI.delWin.keep)
    assert(deleted == 1 and #LI.toDelete == 0 and not LI.delWin:IsShown(), "keep")
    -- the game refuses: no more deleting this session
    LI.deleting = true
    LI:Blocked(ns.name, "UNKNOWN()")
    LI.deleting = false
    assert(LI.deleteBlocked, "blocked noticed")
    LI.deleteBlocked = nil
    d.skipMode = "leave"
    C_Container.GetContainerItemInfo, C_Container.SplitContainerItem, C_Container.PickupContainerItem = realCI, realSplit, realPick
    CursorHasItem, DeleteCursorItem, ClearCursor = realHas, realDel, realClear
    GetNumLootItems, GetLootSlotLink, GetLootSlotInfo, LootSlot, CloseLoot = realNum, realLink, realInfo, realSlot, realClose
    -- the options: the ignore tab opened from the bag button, shift-click adds while it is shown
    O:OpenIgnore()
    assert(O.IgnoreShown(), "ignore tab shown")
    local realShift = IsShiftKeyDown
    IsShiftKeyDown = function() return true end
    LI:Clicked("|Hitem:774|h[Malachite]|h")
    assert(d.skip.i774, "shift-click added")
    IsShiftKeyDown = realShift
    O.frame:Hide()
    LI:BagButtons()
    -- the list empty again: the game's own auto loot back
    for _, e in ipairs(LI.List()) do LI:Remove(e.key) end
    assert(next(d.skip) == nil and auto == true and d.skipUserAuto == nil, "auto loot given back")
    assert(mod == "SHIFT" and d.skipUserMod == nil, "auto loot key given back")
    GetModifiedClick, SetModifiedClick = nil, nil
    GetCVarBool, SetCVar = realCV, realSet
    -- who may loot: me yes, a partner (answered) no
    local tt = GameTooltip
    LI.owners.g1 = { [UnitName("player")] = true, Partner = false }
    tt.fqpOwnerGuid = "g1"
    local realIG, realNum2, realUN = IsInGroup, GetNumGroupMembers, UnitName
    IsInGroup = function() return true end
    GetNumGroupMembers = function() return 1 end
    UnitName = function(u) if u == "party1" then return "Partner" end return realUN(u) end
    LI:Show(tt)
    -- only who may loot (me, green, with a green ground); the partner may not: not listed
    assert(tt.fqpOwner and #tt.fqpOwner == 2 and not tt.fqpOwner[2][1]:find("Partner") and tt.fqpOwner[2][2] == 0.3 and tt.fqpOwnerMine, "owner lines")
    -- only the partner may: just the partner, no green
    LI.owners.g1 = { [UnitName("player")] = false, Partner = true }
    LI:Show(tt)
    assert(#tt.fqpOwner == 2 and tt.fqpOwner[2][1]:find("Partner") and not tt.fqpOwnerMine, "partner's line")
    assert(tt.fqpOwner[2][2] == 1 and tt.fqpOwner[2][3] == 0.35 and tt.fqpOwnerColor == "red", "partner in red, red ground")
    -- not me, the partner has no answer: "not you" in red
    LI.owners.g1 = { [UnitName("player")] = false }
    LI:Show(tt)
    assert(tt.fqpOwner and tt.fqpOwner[2][1] == ns.L.LI_OWNER_NOTYOU and tt.fqpOwnerColor == "red", "not you")
    -- tapped outside the group
    LI.owners.g1 = { [UnitName("player")] = false, Partner = false, foreign = true }
    LI:Show(tt)
    assert(tt.fqpOwner[2][1] == ns.L.LI_OWNER_FOREIGN, "someone outside")
    -- Forever's own line names the looter ("Plündern: Partner Surname"): read from the tooltip, no answer needed
    do
        local texts = { "Sandkriecher", "Sandkriecherfleisch: 3/6", "Partner Nachname", "Plündern: Partner Nachname" }
        local fake = { GetName = function() return "FakeOwnerTip" end, NumLines = function() return #texts end }
        for i, t in ipairs(texts) do _G["FakeOwnerTipTextLeft" .. i] = { GetText = function() return t end } end
        assert(LI.OwnerFromTooltip(fake) == "Partner", "looter from the game's line: " .. tostring(LI.OwnerFromTooltip(fake)))
        LI.owners.g1 = { [UnitName("player")] = false, gameOwner = "Partner" }
        LI:Show(tt)
        assert(tt.fqpOwner and tt.fqpOwner[2][1]:find("Partner") and tt.fqpOwnerColor == "red", "game's looter shown in red")
    end
    -- nobody may (all answered, nothing left): no box
    LI.owners.g1 = { [UnitName("player")] = false, Partner = false }
    LI:Show(tt)
    assert(tt.fqpOwner == nil, "box without anyone")
    IsInGroup, GetNumGroupMembers, UnitName = realIG, realNum2, realUN
    tt.fqpOwner, tt.fqpOwnerGuid, tt.fqpOwnerMine, tt.fqpOwnerColor = nil, nil, nil, nil
end
-- a quest under a folded zone header: asked for directly; kept while the client cannot tell and it did not leave
do
    local T, QL = ns.Together, C_QuestLog
    local realN, realInfo, realOn, realMine = QL.GetNumQuestLogEntries, QL.GetInfo, QL.IsOnQuest, T.mine
    QL.GetNumQuestLogEntries = function() return 1 end
    QL.GetInfo = function() return { isHeader = true, isCollapsed = true, title = "Elwynn" } end
    QL.IsOnQuest = function(id) return id == 301 end
    T.mine = {}
    T.members.Folder = { quests = { [301] = { done = false, prog = "1/5" }, [302] = { done = false, prog = "" } } }
    local out = T.Scan()
    assert(out[301] and not out[302], "folded quest not asked for")
    -- a client without the question: what we had stays (unless it left the log)
    QL.IsOnQuest = nil
    T.mine = { [303] = { done = false, prog = "2/5", title = "Kept" }, [304] = { done = false, prog = "", title = "Gone" } }
    T.gone[304] = true
    out = T.Scan()
    assert(out[303] and out[303].prog == "2/5" and not out[304], "folded quest not kept")
    T.gone[304] = nil
    T.members.Folder = nil
    QL.GetNumQuestLogEntries, QL.GetInfo, QL.IsOnQuest, T.mine = realN, realInfo, realOn, realMine
end
-- a quest accepted in a group is shared at once; one shared to us is not passed on
do
    local T = ns.Together
    local realIG, realShare, realPush = IsInGroup, T.Share, T.Pushable
    local shared = {}
    IsInGroup = function() return true end
    -- in a fight the game blocks sharing: nothing goes out until it is over, then one after another
    do
        local realICL, realPQ, realIdx, realMembers = InCombatLockdown, QuestLogPushQuest, ns.Abandon.Index, T.members
        local fight, pushed, gone = true, 0, {}
        InCombatLockdown = function() return fight end
        QuestLogPushQuest = function() assert(not fight, "shared in a fight"); pushed = pushed + 1 end
        ns.Abandon.Index = function(id) return not gone[id] and 1 or nil end
        T.Pushable = function() return true end
        T.members, T.fromShare, T.expect, T.lastShare = {}, nil, nil, nil
        T:Accepted(911); MOCK_runTimers()
        T.Share(912); T.Share(912); T.Share(913); T.Share(914)
        assert(pushed == 0 and #T.shareLater == 4 and not T.lastShare, "sharing in a fight not kept: " .. #T.shareLater)
        gone[913] = true   -- abandoned meanwhile
        fight = false
        MOCK_fire("PLAYER_REGEN_ENABLED")
        assert(pushed == 1 and T.lastShare.id == 911, "not shared after the fight: " .. pushed)
        for _ = 1, 4 do MOCK_runTimers() end
        assert(pushed == 3 and #T.shareLater == 0 and T.lastShare.id == 914, "waiting quests: " .. pushed)
        InCombatLockdown, QuestLogPushQuest, ns.Abandon.Index, T.members, T.lastShare = realICL, realPQ, realIdx, realMembers, nil
    end
    T.Share = function(id) shared[#shared + 1] = id end
    T.Pushable = function() return true end
    T.fromShare = { id = 901, at = GetTime() }
    T:Accepted(901)
    T:Accepted(nil, 902)
    MOCK_runTimers()
    assert(#shared == 1 and shared[1] == 902, "auto share: " .. #shared)
    ForeverQoLPanelDB.together.autoShare = false
    T:Accepted(903); MOCK_runTimers()
    assert(#shared == 1, "auto share off")
    ForeverQoLPanelDB.together.autoShare = true
    IsInGroup, T.Share, T.Pushable, T.fromShare = realIG, realShare, realPush, nil
end
-- the proc page: four tabs (Maelstrom Weapon is a section of "Your procs", not a tab)
do
    local O = ns.Options
    local idx
    for i, p in ipairs(O.PAGES) do if p.title == "SEC_PROCS" then idx = i end end
    ns.Procs:Simulate("SHAMAN")
    O:Open(); O:Show(idx)
    for n = 1, 4 do O.tabOf[idx] = n; O:Render() end
    local act = O.frame.body.action
    assert(act and act:IsShown(), "proc test button in the header")
    act:GetScript("OnClick")(act)
    assert(ns.Procs.testUntil, "header button starts the test")
    ns.Procs.testUntil = nil
    -- "Questing together": four tabs (Chat is a section of "Done & turned in"), the text how it works on the first only
    local ti
    for i, p in ipairs(O.PAGES) do if p.title == "SEC_TOGETHER" then ti = i end end
    local th, first = 0, nil
    for _, sp in ipairs(O.PAGES[ti].build()) do
        if sp.type == "header" and not sp.inTab then th = th + 1 end
        if not first then first = sp end
    end
    assert(th == 4 and first.type == "header", "together tabs: " .. th)
    -- the enemy radar the same way: four tabs, its test in the header
    local ri
    for i, p in ipairs(O.PAGES) do if p.title == "SEC_RADAR" then ri = i end end
    local rh, rfirst = 0, nil
    for _, sp in ipairs(O.PAGES[ri].build()) do
        if sp.type == "header" and not sp.inTab then rh = rh + 1 end
        if not rfirst and sp.type ~= "radarpreview" then rfirst = sp end
    end
    assert(rh == 4 and rfirst.type == "header", "radar tabs: " .. rh)
    O:Show(ri)
    assert(O.frame.body.action:IsShown(), "radar test in the header")
    O:Show(ti)
    for n = 1, 4 do O.tabOf[ti] = n; O:Render() end
    local heads = 0
    for _, s in ipairs(O.ProcSpecs("SHAMAN")) do if s.type == "header" and not s.inTab then heads = heads + 1 end end
    assert(heads == 4, "proc tabs: " .. heads)
    ns.Procs:Simulate(nil)
    O.frame:Hide()
end
-- development tools: every page, and the procs of another class
do
    local realName = ns.name
    ns.name = "ForeverQoLPanel_Dev"
    local D = ns.DevTools
    D:Open()
    assert(D:IsOpen() and ns.Options.PAGES[ns.Options.index].group == "NAV_DEV", "dev tools open in the options")
    ns.Procs:Simulate("MAGE")
    assert(ns.Procs.Class() == "MAGE" and ns.Procs.List()[1].key == "clearcasting", "mage simulated")
    local keys = {}
    for _, p in ipairs(ns.Procs.List()) do keys[p.key] = p end
    assert(keys.wakeoffire and keys.revelation and keys.revelation.art == 450915, "mage: wake of fire, revelation")
    for _, p in ipairs(ns.Procs.CLASS.ROGUE) do assert(p.key ~= "revelation", "revelation is no rogue proc") end
    ForeverQoLPanelDB.procs.textOutline = "none"; ForeverQoLPanelDB.procs.textFont = "morpheus"
    ns.Procs:Rebuild(); ns.Procs:Test(); ns.Procs:Tick()
    ForeverQoLPanelDB.procs.textOutline = "THICKOUTLINE"; ForeverQoLPanelDB.procs.textFont = "friz"
    for i = 1, #D.PAGES do D.index = i; D:Open() end
    for _, c in ipairs({ "WARRIOR", "HUNTER", "MAGE", "DRUID" }) do D.startClass = c; D.index = 2; D:Open() end
    D.startClass = nil
    ns.Procs:Test(); ns.Procs:Tick()
    assert(ns.Procs.holders.barrage and ns.Procs.holders.barrage.own[1]:IsShown(), "simulated mage proc shown")
    ns.Procs.testUntil = nil
    ns.Procs:Simulate(nil)
    D:Toggle()
    assert(not ns.Options.frame:IsShown(), "dev tools closed")
    ns.name = realName
end
for i = 1, #ns.Options.PAGES do
            ns.Options:Show(i)
            local pool = ns.Options.frame.pool.check
            if pool and pool[1] then pool[1].box.scripts.OnClick(pool[1].box); pool[1].box.scripts.OnClick(pool[1].box) end
            -- dropdowns: run the menu generator and pick the first value
            local choices = ns.Options.frame.pool.choice
            if choices and choices[1] and choices[1].dropdown and choices[1].dropdown.gen then
                local root = { CreateRadio = function(_, _, isSel, set) isSel(); MOCK_pick = MOCK_pick or set end }
                MOCK_pick = nil
                choices[1].dropdown.gen(choices[1].dropdown, root)
                if MOCK_pick then MOCK_pick() end
            end
        end
        assert(ns.Options.category, "settings stub missing")
        -- language switch while the window is open: footer and wizard buttons follow
        ns.SetLanguage("enUS"); ns.Options:Render(); ns.Wizard:Open(true); ns.Wizard:Finish()
        assert(ns.L.CLOSE_BTN == "Close", "language switch")
        ns.SetLanguage("auto"); ns.Options:Render()
        -- search across all pages
        ns.Options.query = "graue"; ns.Options:Render()
        assert(ns.Options.frame.pool.check and ns.Options.frame.pool.check.n >= 1, "search found nothing")
        ns.Options.query = "zzzz"; ns.Options:Render()
        ns.Options.query = "warnungen"; ns.Options:Render()
        ns.Options.query = ""; ns.Options:Render()
        local of = ns.Options.frame
        of:SetSize(1200, 800); of.scripts.OnSizeChanged(of); MOCK_runTimers()
        assert(of.contentWidth > 800, "options did not follow the size")
        of.grip.scripts.OnMouseUp(); assert(ForeverQoLPanelDB.windows.ForeverQoLPanelOptions.w == 1200, "size not saved")
        ForeverQoLPanelDB.panel.opt.xphTime = true; ForeverQoLPanelDB.panel.opt.zoneCoords = true
        ForeverQoLPanelDB.panel.opt.minimapClock = false; ForeverQoLPanelDB.panel.opt.serverTime = true
        ForeverQoLPanelDB.panel.xpbar = false; ns.Refresh()
        ForeverQoLPanelDB.panel.xpbar = true; ForeverQoLPanelDB.panel.hideBlizzardXP = false; ns.Refresh()
        ForeverQoLPanelDB.panel.collectButtons = false; ns.Refresh()
        ns.SetLanguage("deDE"); ns.Elements:UpdateTexts()
        assert(ns.L.ITEM_favor == "Händlergunst")
        ns.SetLanguage("auto")
        MOCK_fire("PLAYER_XP_UPDATE"); MOCK_fire("ZONE_CHANGED_NEW_AREA"); MOCK_fire("CURRENCY_DISPLAY_UPDATE")
        -- action bars: a new rank replaces the old one, a new spell takes the first free slot
        MOCK_book = { 101, 102, 201 }
        MOCK_fire("SPELLS_CHANGED"); MOCK_runTimers()
        assert(MOCK_actions[1] == 102, "rank not replaced")
        assert(MOCK_actions[2] == 201, "new spell not placed")
        SlashCmdList.FOREVERQOLPANEL("position bottom"); SlashCmdList.FOREVERQOLPANEL("pin"); SlashCmdList.FOREVERQOLPANEL("position top")
        ns.Elements.defs.stopwatch.click(); ns.Elements.defs.stopwatch.text(); ns.Elements.defs.stopwatch.click()
        ForeverQoLPanelDB.panel.enabled = false; ns.Minimap:Update(); assert(ForeverQoLPanelCollector:IsShown())
        ForeverQoLPanelDB.panel.enabled = true; ns.Minimap:Update()
        -- modern skin, square and round, top and bottom; manual action bar runs
        ForeverQoLPanelDB.panel.skin = "modern"; ns.Refresh()
        ForeverQoLPanelDB.panel.corners = "round"; ns.Refresh()
        SlashCmdList.FOREVERQOLPANEL("position bottom"); SlashCmdList.FOREVERQOLPANEL("style rail")
        ForeverQoLPanelDB.panel.xpbar = false; ns.Refresh(); ForeverQoLPanelDB.panel.xpbar = true
        ForeverQoLPanelDB.panel.skin = "classic"; SlashCmdList.FOREVERQOLPANEL("position top")
        SlashCmdList.FOREVERQOLPANEL("ranks"); SlashCmdList.FOREVERQOLPANEL("place")
        MOCK_fire("PLAYER_ENTERING_WORLD", true, false)
        -- gameplay, nameplates, warnings, tooltips, wizard
        MerchantFrame._shown = false   -- Blizzard shows its frame after the event
        MOCK_fire("MERCHANT_SHOW"); MOCK_runTimers()
        assert(MOCK_used == 1, "grey item not sold"); assert(MOCK_repaired, "not repaired")
        GetNumQuestChoices = function() return 2 end; GetQuestItemLink = function() return "item:1" end
        GetQuestItemInfo = function() return "x", 1, 1 end; QuestInfoRewardsFrameQuestInfoItem1 = obj("Button")
        MOCK_fire("QUEST_COMPLETE"); MOCK_fire("LOOT_READY")
        ns.Gameplay:MarkRewards()
        local mk = ns.Gameplay.marks and ns.Gameplay.marks[QuestInfoRewardsFrameQuestInfoItem1]
        assert(mk and mk.coin:IsShown(), "no coin on the most valuable reward")
        MOCK_fire("CHAT_MSG_LOOT", "You receive loot: |Hitem:2589|h[Linen]|hx2.")
        MOCK_fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
        assert(ns.Nameplates.marks[MOCK_plate]:IsShown(), "no quest marker")
        -- group tooltip: my objectives under "First Last" (Forever names), someone else's done
        local realGet, realName = C_TooltipInfo.GetUnit, UnitName
        UnitName = function() return "Aerilyn", "Sturmwind" end
        C_TooltipInfo.GetUnit = function() return { lines = { { type = 17, leftText = "A quest" },
            { type = 18, leftText = "Bob" }, { type = 8, leftText = "Kobold slain: 8/8" },
            { type = 18, leftText = "Aerilyn Sturmwind" }, { type = 8, leftText = "Kobold slain: 2/8" } } } end
        ns.Nameplates:Update("nameplate1"); assert(ns.Nameplates.marks[MOCK_plate]:IsShown(), "group: my objective missed")
        -- hidden lines: yes/no from the quest log
        local hidden = setmetatable({}, { __index = function() error("secret touched") end })
        MOCK_secret[hidden] = true
        C_TooltipInfo.GetUnit = function() return { lines = { { type = 8, leftText = hidden } } } end
        C_QuestLog.UnitIsRelatedToActiveQuest = function() return true end
        ns.Nameplates:Update("nameplate1"); assert(ns.Nameplates.marks[MOCK_plate]:IsShown(), "secret: no fallback")
        C_TooltipInfo.GetUnit, UnitName = realGet, realName
        local w = ns.Warnings:Check()
        assert(#w >= 2, "warnings missing: " .. #w)
        ns.Warnings:Update()
        -- XP status text, every part, on and below the bar, panel top and bottom
        local P = ForeverQoLPanelDB.panel
        P.xpText, P.xpTextTime, P.xpTextRested = true, true, true
        for _, pos in ipairs({ "on", "below" }) do
            P.xpTextPos = pos; ns.XP:UpdateStatus(); assert(ns.XP.frame.status:IsShown(), "no XP status text")
        end
        P.position = "bottom"; ns.XP:UpdateStatus(); P.position = "top"
        P.xpTextValues, P.xpTextPercent, P.xpTextTime, P.xpTextRested = false, false, false, false
        ns.XP:UpdateStatus(); assert(not ns.XP.frame.status:IsShown(), "empty status text shown")
        P.xpText, P.xpTextValues, P.xpTextPercent = false, true, true; ns.XP:UpdateStatus()
        -- released copy steps aside while the dev copy is on
        C_AddOns = C_AddOns or {}
        C_AddOns.GetAddOnEnableState = function(name) return name == "ForeverQoLPanel_Dev" and 2 or 0 end
        assert(ns.name == "ForeverQoLPanel_Dev" or ns.DevCopyActive(), "released copy does not step aside")
        C_AddOns.GetAddOnEnableState = nil
        -- width test: zone switches long/short and back, widths glide
        ns.Elements:TestWidths(); MOCK_runTimers()
        assert(ns.Elements.testText == nil or next(ns.Elements.testText) == nil, "test text left behind")
        -- hunter: low ammo warns; warlock: shard element; new mail glows
        local realClass = UnitClass
        UnitClass = function() return "Hunter", "HUNTER" end
        -- beast tooltip: Ragged Scavenger (1509) teaches Bite 1; the Beast Training window says Bite 2 is known
        do
            local tt = { lines = {}, scripts = {} }
            function tt:GetUnit() return "Ragged Scavenger", "mouseover" end
            function tt:AddLine(t) table.insert(self.lines, t) end
            function tt:Show() end
            UnitCreatureFamily = function() return "Wolf" end
            UnitGUID = function() return "Creature-0-1-2-3-1509-0000" end
            UnitAttackSpeed = function() return 1.5 end
            local realExists = UnitExists
            UnitExists = function(u) return u == "pet" end
            ns.Beasts:Unit(tt)
            local text = table.concat(tt.lines, " | ")
            assert(text:find("Begleiter %(Wolf%) kann es lernen"), "pet line: " .. text)
            UnitExists = realExists
            assert(text:find("Spell17253 %(Rang 1%)") and not text:find("Petopia") and text:find("1,5"), "beast tooltip: " .. text)
            GetNumCrafts = function() return 1 end
            GetCraftInfo = function() return "Biss", "Rang 2", "used" end
            GetCraftIcon = function() return "Interface\\\\Icons\\\\Ability_Druid_FerociousBite" end
            ns.Beasts:ReadTraining()
            tt.lines, tt.fqpBeast = {}, nil
            ns.Beasts:Unit(tt)
            text = table.concat(tt.lines, " | ")
            assert(text:find("Biss") and text:find("bekannt"), "beast tooltip after training: " .. text)
            -- Forever: Beast Training as a trainer window; Claw 3 known there, the "used" filter switched off
            GetNumCrafts, GetCraftInfo, GetCraftIcon = nil, nil, nil
            ForeverQoLPanelDB.beasts.known = {}
            local filters = { available = true, unavailable = true, used = false }
            GetTrainerServiceTypeFilter = function(t) return filters[t] end
            SetTrainerServiceTypeFilter = function(t, v) filters[t] = v == 1 end
            GetNumTrainerServices = function() return filters.used and 2 or 1 end
            GetTrainerServiceInfo = function(i) if i == 1 then return "Spell16827", "available", 132140, "Rang 3" end return "Spell17253", "used", 132278 end
            GetTrainerServiceIcon = function() return nil end
            UnitExists = function() return false end
            ns.Beasts:ReadTrainer("TRAINER_SHOW")
            assert(filters.used == false, "trainer filter not restored")
            local k = ForeverQoLPanelDB.beasts.known
            local mine; for _, v in pairs(k) do mine = v end
            assert(mine and mine.claw == 3 and mine.bite == 1, "trainer window not read")
            UnitCreatureFamily, UnitGUID, UnitAttackSpeed = nil, nil, nil
            GetNumTrainerServices, GetTrainerServiceInfo, GetTrainerServiceIcon, GetTrainerServiceTypeFilter, SetTrainerServiceTypeFilter = nil, nil, nil, nil, nil
        end
        -- ammo counted from the bags: 2 stacks of arrows (class 6/2) with a bow equipped, a gun's bullets ignored
        local realInfo, realInstant, realID = C_Container.GetContainerItemInfo, C_Item.GetItemInfoInstant, GetInventoryItemID
        C_Container.GetContainerItemInfo = function(bag, slot)
            if bag == 1 and slot <= 2 then return { itemID = 2512, stackCount = 200, hyperlink = "|Hitem:2512|h[Rough Arrow]|h" } end
            if bag == 1 and slot == 3 then return { itemID = 2516, stackCount = 200 } end
        end
        C_Item.GetItemInfoInstant = function(id)
            if id == 2512 then return id, "", "", "", 0, 6, 2 end
            if id == 2516 then return id, "", "", "", 0, 6, 3 end
            if id == 100 then return id, "", "", "", 0, 2, 2 end
        end
        GetInventoryItemID = function(_, slot) return slot == 18 and 100 or nil end
        -- like Forever: the ammo slot cannot be read
        local realLink = GetInventoryItemLink
        GetInventoryItemLink = function(_, slot) if slot ~= 0 then return realLink() end end
        MOCK_fire("BAG_UPDATE_DELAYED")
        local ammoN = ns.Elements.AmmoCount()
        assert(ammoN == 400, "ammo from bags: " .. tostring(ammoN))
        local found2 = false
        ForeverQoLPanelDB.warnings.ammoMin = 900
        for _, w in ipairs(ns.Warnings:Check()) do if w[4] == "ammo" then found2 = w[2] end end
        assert(found2 and not found2:find("Keine"), "warning should give the count, got " .. tostring(found2))
        C_Container.GetContainerItemInfo, C_Item.GetItemInfoInstant, GetInventoryItemID = realInfo, realInstant, realID
        GetInventoryItemLink = realLink
        MOCK_fire("BAG_UPDATE_DELAYED")
        ForeverQoLPanelDB.warnings.ammoMin = 900
        local found = false
        for _, w in ipairs(ns.Warnings:Check()) do if w[4] == "ammo" then found = true end end
        assert(found, "no low-ammo warning for a hunter")
        assert(ns.Elements:Available("ammo") and not ns.Elements:Available("shards"), "class-bound elements")
        ns.Elements.defs.ammo.text()
        UnitClass = function() return "Warlock", "WARLOCK" end
        assert(ns.Elements:Available("shards"), "shards for warlocks")
        ns.Elements.defs.shards.text(); ns.Elements.defs.shards.tip(GameTooltip)
        for _, w in ipairs(ns.Warnings:Check()) do assert(w[4] ~= "ammo", "ammo warning for a warlock") end
        -- sleeping bag: carried, its buff missing -> warning; the buff running out -> short note every 2.5 min, steady from 5
        do
            local W = ns.Warnings
            local realCount, realLvl, realTime = ns.ItemCount, UnitLevel, GetTime
            ns.ItemCount = function(id) return id == 211527 and 1 or realCount(id) end
            UnitLevel = function() return 30 end
            local function has(key) for _, w in ipairs(W:Check()) do if w[4] == key then return w end end end
            assert(has("bag"), "no warning without the sleeping bag buff")
            local t = 1000
            GetTime = function() return t end
            local list = { ["Gut erholt"] = { expires = t + 15 * 60 - 5, duration = 7200, mine = true, spellId = 4242 } }
            assert(W:BagWarning(list, t), "no note at 15 min (15 set)")
            assert(ForeverQoLPanelDB.warnings.bagBuffId == 4242, "buff id not learned")
            assert(not W:BagWarning(list, t + 30), "the short note did not go away")
            assert(W:BagWarning(list, t + 150), "no note 2.5 min after the first")
            assert(W:BagWarning(list, t + 600) and W:BagWarning(list, t + 650), "not steady in the last 5 minutes")
            -- learned id, another name; level 60: nothing
            local list2 = { Other = { expires = t + 3600, duration = 7200, mine = true, spellId = 4242 } }
            assert(not W:BagWarning(list2, t), "learned buff not recognized")
            UnitLevel = function() return 60 end
            assert(not W:BagWarning({}, t), "sleeping bag warning at level 60")
            ns.ItemCount, UnitLevel, GetTime = realCount, realLvl, realTime
            ForeverQoLPanelDB.warnings.bagBuffId = nil
        end
        -- a hunter of the group low on ammunition: a short note for everyone, once until restocked
        do
            local W, T, G = ns.Warnings, ns.Together, ns.GroupXP
            local realIG, realRoster, realTime, realMembers = T.InGroup, T.Roster, GetTime, G.members
            local t = 500
            GetTime = function() return t end
            T.InGroup = function() return true end
            T.Roster = function() return { Jaeger = "party1" } end
            G.members = { Jaeger = { ammo = 450 } }
            W.groupAmmo = {}
            local out = {}
            W:GroupAmmoWarnings(t, out)
            assert(out[1] and out[1][4] == "gammoJaeger", "no group ammo note")
            out = {}; t = 520; W:GroupAmmoWarnings(t, out)
            assert(#out == 0, "group ammo note did not go away")
            G.members.Jaeger.ammo = 900; W:GroupAmmoWarnings(t, {})
            G.members.Jaeger.ammo = 300; out = {}; W:GroupAmmoWarnings(t, out)
            assert(out[1], "no new note after restocking")
            T.InGroup, T.Roster, GetTime, G.members = realIG, realRoster, realTime, realMembers
            W.groupAmmo = {}
        end
        -- hidden in rested areas: all warnings but the sleeping bag's (unless switched off there too)
        do
            local W = ns.Warnings
            local realCheck, realRest = W.Check, IsResting
            W.Check = function() return { { 1, "Bag", "cons", "bag" }, { 2, "Food", "cons", "food" } } end
            IsResting = function() return true end
            ForeverQoLPanelDB.warnings.hideResting = true
            W:Update()
            assert(W.count == 1, "rested area: bag warning not alone: " .. tostring(W.count))
            ForeverQoLPanelDB.warnings.bagResting = false; W:Update()
            assert(W.count == 0, "bag warning shown in a rested area though switched off")
            ForeverQoLPanelDB.warnings.bagResting = true; ForeverQoLPanelDB.warnings.hideResting = false
            W.Check, IsResting = realCheck, realRest
            W:Update()
        end
        -- "Play" in the warnings' look: the examples outside move mode, for a while, in the chosen look
        do
            local W = ns.Warnings
            ForeverQoLPanelDB.warnings.background = "shadow"; ForeverQoLPanelDB.warnings.outline = "shadow"
            W:Preview()
            assert(not W.moving and W.previewing, "preview opened move mode")
            assert(W.frames.buffs:IsShown() and not ns.Mover.active, "preview not shown or in Edit Mode")
            assert(W.frames.buffs.rows[1].bg:IsShown(), "warning background not shown")
            W:Update()
            assert(W.frames.buffs:IsShown(), "preview cut short by the next update")
            W.previewing = nil
            -- every icon and text animation runs and ends with the row as before
            MOCK_GetFont = function() return "font", 15, "OUTLINE" end
            MOCK_GetShadowOffset = function() return 0, 0 end
            W.readyAt = 0; ForeverQoLPanelDB.motion = "full"
            for _, kind in ipairs({ "pulse", "bounce", "flash", "wave", "pop", "shake", "none" }) do
                for _, tk in ipairs({ "none", "wave", "pulse", "glow", "slide" }) do
                    ForeverQoLPanelDB.warnings.anim, ForeverQoLPanelDB.warnings.textAnim = kind, tk
                    ForeverQoLPanelDB.warnings.align = ({ pulse = "left", bounce = "right" })[kind] or "center"
                    W:Preview()
                    local r = W.frames.buffs.rows[1]
                    if kind ~= "none" or tk ~= "none" then assert(r.scripts.OnUpdate, "not animated: " .. kind .. "/" .. tk) end
                    if tk == "wave" then assert(r.letterCount and r.letterCount > 3 and not r.text:IsShown(), "letter wave not split") end
                    for _ = 1, 80 do if r.scripts.OnUpdate then r.scripts.OnUpdate(r, 0.1) end end
                    assert(not r.scripts.OnUpdate and r.text:IsShown() and (r.dx or 0) == 0 and (r.dy or 0) == 0, "animation left traces: " .. kind .. "/" .. tk)
                    W.previewing = nil
                end
            end
            MOCK_GetFont, MOCK_GetShadowOffset = nil, nil
            ForeverQoLPanelDB.warnings.anim, ForeverQoLPanelDB.warnings.textAnim, ForeverQoLPanelDB.warnings.align = "pulse", "none", "center"
            ForeverQoLPanelDB.warnings.background = "none"; ForeverQoLPanelDB.warnings.outline = "OUTLINE"
            W:Update()
        end
        -- the window for better gear, with Pawn's verdict (Upgrade.lua)
        do
            local U, UI, d = ns.Upgrade, ns.UI, ForeverQoLPanelDB.lootopt
            local keep = { ns.ItemInfo, GetInventoryItemLink, UnitClass, UnitLevel, C_Container.GetContainerNumSlots,
                C_Container.GetContainerItemInfo, U.TreePoints, InCombatLockdown, U.Equip, CanDualWield, IsPlayerSpell }
            local function pageSpec()
                for _, p in ipairs(ns.Options.PAGES) do
                    if p.title == "SEC_LOOTOPT" then
                        for _, s in ipairs(ns.Options.Compact(p.build())) do if s.key == "upgrade" then return s, p end end
                    end
                end
            end
            -- without Pawn: greyed out, no tick, nothing rated, no window
            assert(not U.Available() and U.Status() == nil and U.Rate("item:101") == nil, "rated without Pawn")
            local s = pageSpec()
            assert(s and s.offWhenMissing and UI.Missing(s.needs):find("Pawn", 1, true), "option not locked without Pawn")
            local idx
            for i, p in ipairs(ns.Options.PAGES) do if p.title == "SEC_LOOTOPT" then idx = i end end
            local function shownRow()
                ns.Options.tabOf = { [idx] = 1 }; ns.Options:Show(idx)
                local found
                for _, pool in pairs(ns.Options.frame.pool) do
                    for _, w in ipairs(pool) do if type(w) == "table" and rawget(w, "spec") and w.spec.key == "upgrade" then found = w end end
                end
                return found
            end
            local row, tick = shownRow(), nil
            assert(row, "no row for better gear in the options")
            local realSet = row.box.SetChecked
            row.box.SetChecked = function(_, v) tick = v end
            row = shownRow()
            assert(row.missing and tick == false, "tick or no lock without Pawn")

            local lvl, bags, gear, asked = 20, { "item:101" }, { [5] = "item:100" }, 0
            local answer
            UnitClass = function() return "Druid", "DRUID", 11 end
            UnitLevel = function() return lvl end
            InCombatLockdown = function() return false end
            IsPlayerSpell = function() return false end
            GetInventoryItemLink = function(_, slot) return gear[slot] end
            C_Container.GetContainerNumSlots = function(bag) return bag == 0 and #bags or 0 end
            C_Container.GetContainerItemInfo = function(bag, slot) return bag == 0 and bags[slot] and { hyperlink = bags[slot], itemID = 1 } or nil end
            local items = { ["item:100"] = { 5, "INVTYPE_CHEST", 4, 2 }, ["item:101"] = { 15, "INVTYPE_CHEST", 4, 2 }, ["item:102"] = { 15, "INVTYPE_CHEST", 4, 4 },
                ["item:103"] = { 15, "INVTYPE_FINGER", 4, 0 }, ["item:104"] = { 40, "INVTYPE_CHEST", 4, 2 }, ["item:105"] = { 1, "", 0, 0 } }
            ns.ItemInfo = function(link)
                local i = items[link]
                if i then return link, link, 2, 10, i[1], "", "", 1, i[2], 1, 100, i[3], i[4], 2 end
            end
            local visible = { bal = true, cat = true, bear = true, own = true }
            PawnCommon = { Scales = { bal = { SpecID = 1, LocalizedName = "Balance" }, cat = { SpecID = 2, LocalizedName = "Cat" },
                bear = { SpecID = 3, LocalizedName = "Bear" }, resto = { SpecID = 4, LocalizedName = "Resto" }, own = {} } }
            PawnIsReady = function() return true end
            PawnIsScaleVisible = function(n) return visible[n] end
            PawnGetItemData = function(link)
                return { Link = link, CanEquip = true, UnenchantedStats = link == "item:101" and { Strength = 10, Stamina = 4, CritRating = 1, SpellCritRating = 1, IsLeather = 1, Armor = 90 }
                    or { Strength = 4, Stamina = 9, IsLeather = 1, Armor = 90, Spirit = 3 } }
            end
            PawnCommon.Scales.cat.Values = { Strength = 1.3, Stamina = 0.3, CritRating = 5, IsShield = -1000000 }
            PawnIsItemAnUpgrade = function() asked = asked + 1; return answer end
            U.TreePoints = function() return { 0, 11, 3 } end
            assert(UI.Missing(pageSpec().needs) == nil, "option locked with Pawn")
            row = shownRow()
            assert(not row.missing and tick == true, "option not on with Pawn")
            row.box.SetChecked = realSet
            -- only the ratings for the own tree (a druid's feral tree has two) and those of no spec
            local sc = U.Scales()
            assert(sc.cat and sc.bear and sc.own and not sc.bal and not sc.resto, "ratings for the tree")
            assert(U.Status():find("Cat", 1, true) and not U.Status():find("Balance", 1, true), "status: " .. U.Status())
            -- an upgrade for another spec only: no window; for this one: the better of its two
            answer = { { ScaleName = "bal", PercentUpgrade = 0.9, ExistingItemLink = "item:100" } }
            assert(U.Rate("item:101") == nil, "upgrade for another spec offered")
            answer = { { ScaleName = "bal", PercentUpgrade = 0.9, ExistingItemLink = "item:100" }, { ScaleName = "bear", PercentUpgrade = 0.1, ExistingItemLink = "item:100" },
                { ScaleName = "cat", PercentUpgrade = 0.25, ExistingItemLink = "item:100" } }
            local r = U.Rate("item:101")
            assert(r and r.slot == 5 and r.pct == 25 and r.scale == "Cat" and r.oldLink == "item:100" and not r.known, "verdict")
            -- the stats that change, the biggest effect first, uncounted ones last, crit for weapons and spells in one row
            do
                local c, keys = U.Changes(r), {}
                for i, e in ipairs(c) do keys[i] = e.s[1] end
                assert(table.concat(keys, " ") == "Strength CritRating Stamina Spirit", "changes: " .. table.concat(keys, " "))
                assert(c[1].d == 6 and math.abs(c[1].points - 7.8) < 0.001 and c[3].points < 0 and not c[4].counted, "worth of the changes")
                assert(#U.Changes({ key = "cat", oldLink = "x", newStats = {} }) == 0, "changes without the worn piece's stats")
            end
            -- plate for a druid, a level too high, no gear: Pawn is not even asked; no item data: later
            asked = 0
            assert(not U.Rate("item:102") and not U.Rate("item:104") and not U.Rate("item:105") and asked == 0, "asked for a piece you cannot wear")
            assert(select(2, U.Rate("item:999")) == "wait", "missing item data")
            -- nothing to compare with: the empty ring slot
            gear[11] = "item:110"
            answer = { { ScaleName = "cat", PercentUpgrade = 100 } }
            r = U.Rate("item:103")
            assert(r and r.slot == 12 and r.pct == nil and r.oldLink == nil, "empty ring slot")
            -- compared with a piece that is not worn
            answer = { { ScaleName = "cat", PercentUpgrade = 0.25, ExistingItemLink = "item:120" } }
            assert(U.Rate("item:101").known, "piece not worn shown as worn")
            -- an error inside Pawn stays there
            PawnIsItemAnUpgrade = function() error("boom") end
            assert(U.Rate("item:101") == nil, "error in Pawn passed on")
            PawnIsItemAnUpgrade = function() asked = asked + 1; return answer end
            answer = { { ScaleName = "cat", PercentUpgrade = 0.25, ExistingItemLink = "item:100" } }
            ForeverQoLPanelDB.motion = "off"
            if U.up then U.up:Hide() end
            -- switched off: no window; on: it opens; "Ignore" is kept
            d.upgrade = false; U:Scan(false)
            assert(not (U.up and U.up:IsShown()), "window though switched off")
            d.upgrade = true; U:Scan(false)
            local up = U.up
            assert(up and up:IsShown() and up.link == "item:101" and up.pct:GetText():find("+25", 1, true) and up.source:GetText():find("Cat", 1, true), "window for better gear")
            assert(up.rows[1]:IsShown() and up.rows[1].d:GetText():find("+6", 1, true) and up.rows[1].bar:IsShown() and not up.rows[5]:IsShown(), "table in the window")
            assert(up.rows[2].new:GetText():find("^1[,.]0 %%"), "chance: " .. tostring(up.rows[2].new:GetText()))
            for i = 1, 4 do up.rows[i].scripts.OnEnter(up.rows[i]) end
            -- a fight begins: it steps aside and comes back
            InCombatLockdown = function() return true end
            MOCK_fire("PLAYER_REGEN_DISABLED")
            assert(not up:IsShown() and up.result == "combat" and U.waiting, "window stays in a fight")
            U:Next(); assert(not up:IsShown(), "window opened in a fight")
            InCombatLockdown = function() return false end
            local w = U.waiting; U.waiting = nil; w()
            assert(up:IsShown(), "window not back after the fight")
            -- put on
            local put
            U.Equip = function(_, link, slot) put = { link, slot } end
            up.equip.scripts.OnClick(up.equip)
            assert(put and put[1] == "item:101" and put[2] == 5 and not up:IsShown(), "put on")
            U:Scan(false); assert(up:IsShown(), "offered again")
            -- the piece leaves the bags: the window goes
            bags = {}; U:Scan(true); assert(not up:IsShown() and up.result == "gone", "window for a piece that is gone")
            bags = { "item:101" }; U:Scan(true); assert(up:IsShown(), "piece back in the bags")
            up.ignore.scripts.OnClick(up.ignore)
            assert(d.ignoreUpgrade[101] and not up:IsShown(), "ignore")
            U:Scan(false); assert(not up:IsShown(), "ignored piece offered")
            U:ResetIgnored(); assert(next(d.ignoreUpgrade) == nil, "ignored pieces not reset")
            up:Hide()
            -- the try-out puts nothing on; the opening animation ends at full size
            put = nil; ForeverQoLPanelDB.motion = "full"
            U:Test(); assert(up:IsShown() and up.testing, "try-out")
            for _ = 1, 40 do if up.anim.scripts.OnUpdate then up.anim.scripts.OnUpdate(up.anim, 0.05) end end
            assert(not up.anim.scripts.OnUpdate and up.pct:GetText():find("+42", 1, true), "opening animation: " .. tostring(up.pct:GetText()))
            ForeverQoLPanelDB.motion = "off"
            up.equip.scripts.OnClick(up.equip); assert(not put and not up:IsShown(), "try-out put the piece on")
            ForeverQoLPanelDB.motion = "full"
            -- the % in the roll list: anyone's class and spec, rated by Pawn against their gear
            do
                local worth = { ["item:100"] = 10, ["item:101"] = 15, ["item:103"] = 5, ["item:106"] = 20, ["item:107"] = 30, ["item:108"] = -1000000 }
                items["item:106"] = { 1, "INVTYPE_2HWEAPON", 2, 10 }
                items["item:107"] = { 1, "INVTYPE_WEAPONMAINHAND", 2, 4 }
                items["item:108"] = { 1, "INVTYPE_CHEST", 4, 1 }
                PawnCommon.Scales = { a = { ClassID = 8, SpecID = 3, Provider = "x" }, b = { ClassID = 11, SpecID = 2, Provider = "x" },
                    c = { ClassID = 11, SpecID = 4, Provider = "x" }, own = { ClassID = 11, SpecID = 2 } }
                local used
                PawnGetItemData = function(l) return worth[l] and { Link = l, UnenchantedStats = {} } or nil end
                PawnGetSingleValueFromItem = function(i, sc) used = sc; return 999, worth[i.Link] end
                assert(U.For("item:101", "DRUID", "DAMAGER", { [5] = "item:100" }, { 0, 9, 1 }, 20) == 50 and used == "b", "% for a cat")
                assert(U.For("item:101", "DRUID", "HEALER", { [5] = "item:100" }, nil, 20) == 50 and used == "c", "role without talents")
                assert(U.For("item:101", "MAGE", "DAMAGER", {}, nil, 20) == false, "leather for a mage")
                assert(U.For("item:102", "WARRIOR", "DAMAGER", {}, nil, 20) == false, "plate below 40")
                assert(U.For("item:101", "DRUID", "DAMAGER", {}, nil, 20) == math.huge, "empty slot")
                assert(U.For("item:103", "MAGE", "DAMAGER", { [11] = "item:100", [12] = "item:103" }, nil, 20) == 0, "weaker ring")
                assert(U.For("item:107", "DRUID", "DAMAGER", { [16] = "item:106" }, nil, 20) == "none", "one hand against two")
                assert(U.For("item:108", "DRUID", "DAMAGER", { [5] = "item:100" }, nil, 20) == "none", "left out by Pawn")
                assert(U.For("item:101", "DRUID", "DAMAGER", { [5] = "item:999" }, nil, 20) == nil, "still loading")
                assert(not U.Ratable("item:105") and U.Ratable("item:101"), "ratable")
                -- yours: Pawn's verdict, else the same comparison (here: worse)
                gear[5] = "item:100"
                answer = { { ScaleName = "own", PercentUpgrade = 0.25, ExistingItemLink = "item:100" } }
                U.TreePoints = function() return { 0, 11, 3 } end
                assert(U.Mine("item:101") == 25, "own %: " .. tostring(U.Mine("item:101")))
                answer, gear[5] = nil, "item:101"
                items["item:100"][1] = 1
                assert(math.abs(U.Mine("item:100") + 33.33) < 0.1, "own loss: " .. tostring(U.Mine("item:100")))
                assert(U.Mine("item:102") == false and U.Mine("item:999") == nil, "own: plate, no data")
                PawnGetSingleValueFromItem = nil
            end
            PawnCommon, PawnIsReady, PawnIsScaleVisible, PawnGetItemData, PawnIsItemAnUpgrade = nil, nil, nil, nil, nil
            ns.ItemInfo, GetInventoryItemLink, UnitClass, UnitLevel, C_Container.GetContainerNumSlots, C_Container.GetContainerItemInfo,
                U.TreePoints, InCombatLockdown, U.Equip, CanDualWield, IsPlayerSpell = unpack(keep, 1, 11)
            ns.Options.tabOf = nil
        end
        -- bags full while looting
        do
            local LO = ns.LootOpt
            local realItemInfo = ns.ItemInfo
            ns.ItemInfo = function(link)
                if type(link) == "string" and link:find("99999") then return nil end
                return realItemInfo(link)
            end
            -- our small tooltip below the item's: what disenchanting gives
            do
                local realShown = GameTooltip.IsShown
                GameTooltip.IsShown = function() return true end
                GameTooltip.fqpDE = { { "Dust", 1, 1, 1 } }
                LO.Place(GameTooltip)
                assert(ForeverQoLPanelLootTip:IsShown(), "small tooltip not shown")
                GameTooltip.fqpDE = nil
                LO.Place(GameTooltip)
                assert(not ForeverQoLPanelLootTip:IsShown(), "small tooltip without content")
                GameTooltip.IsShown = realShown
            end
            for _, ev in ipairs({ "LOOT_OPENED" }) do MOCK_fire(ev) end
            LO:BagsFull()
            assert(LO.full and LO.full:IsShown(), "bags full window")
            -- loot whose item data the game has not loaded yet: its real name from the loot window, no false hint
            local realNum, realLink, realInfo = GetNumLootItems, GetLootSlotLink, GetLootSlotInfo
            GetNumLootItems = function() return 1 end
            GetLootSlotLink = function() return "|cff1eff00|Hitem:99999::|h[Neuer Kilt]|h|r" end
            GetLootSlotInfo = function() return 134586, "Neuer Kilt", 1, nil, 2 end
            LO:RefreshFull(true)
            assert(LO.full.lootRow.name:GetText() == "Neuer Kilt", "loot row: " .. tostring(LO.full.lootRow.name:GetText()))
            assert(LO.full.hint:GetText() == "", "hint with unknown value: " .. tostring(LO.full.hint:GetText()))
            -- coins first, then a fish whose item data has no name yet: the coins are skipped, the fish shown by name
            GetNumLootItems = function() return 2 end
            GetLootSlotType = function(i) return i == 1 and 2 or 1 end
            GetLootSlotLink = function(i) if i == 2 then return "|cffffffff|Hitem:6362::|h[Fisch]|h|r" end end
            GetLootSlotInfo = function(i) if i == 1 then return 133784, "12 Kupfer", 0 end return 133888, "Fisch", 1, nil, 1 end
            LO:RefreshFull(true)
            assert(LO.full.lootRow.link and LO.full.lootRow.link:find("6362"), "loot row after coins: " .. tostring(LO.full.lootRow.link))
            assert(ForeverQoLPanelDB.debug.lootSlots and #ForeverQoLPanelDB.debug.lootSlots == 2, "loot slots in debug data")
            GetLootSlotType = nil
            GetNumLootItems, GetLootSlotLink, GetLootSlotInfo = realNum, realLink, realInfo
            -- ignored items are offered again; switched off, no window
            ForeverQoLPanelDB.lootopt.ignore[5] = true
            LO:ResetIgnored()
            assert(next(ForeverQoLPanelDB.lootopt.ignore) == nil, "ignored items not reset")
            LO.full:Hide()
            ForeverQoLPanelDB.lootopt.bagsFull = false
            LO:BagsFull()
            assert(not LO.full:IsShown(), "window for full bags though switched off")
            ForeverQoLPanelDB.lootopt.bagsFull = true
            ns.ItemInfo = realItemInfo
        end
        UnitClass = realClass; ForeverQoLPanelDB.warnings.ammoMin = 200
        HasNewMail = function() return true end
        GetLatestThreeSenders = function() return "Bob", "Alice" end
        ns.Elements:UpdateTexts(); ns.Elements.defs.mail.tip(GameTooltip)
        assert(ns.Elements.cells.mail.pulsing, "new mail does not glow")
        for _, eff in ipairs({ "glow", "blink", "icon", "none", "pulse" }) do
            ForeverQoLPanelDB.panel.noticeEffect = eff; ns.Elements:UpdateTexts()
            local fn = ns.Elements.cells.mail.scripts.OnUpdate; if fn then fn(ns.Elements.cells.mail, 0.3) end
        end
        for _, skin in ipairs({ "classic", "modern" }) do
            ForeverQoLPanelDB.panel.skin = skin; ForeverQoLPanelDB.panel.height = 36; ForeverQoLPanelDB.panel.fontSize = 14; ns.Refresh()
            assert(ns.Elements.cells.gold.h == 36, "panel height not applied (" .. skin .. ")")
        end
        ForeverQoLPanelDB.panel.skin = "classic"; ForeverQoLPanelDB.panel.height = 26; ForeverQoLPanelDB.panel.fontSize = 12; ns.Refresh()
        HasNewMail = function() return false end; ns.Elements:UpdateTexts()
        -- reputation strip: a watched faction adds it in both skins, the tooltip reads it
        GetWatchedFactionInfo = function() return "Darnassus", 5, 3000, 9000, 4500 end
        for _, skin in ipairs({ "classic", "modern" }) do
            ForeverQoLPanelDB.panel.skin = skin; ns.Dock.width = nil; ns.Dock:Relayout()
            assert(ns.Rep:Active() and ns.Rep.frame:IsShown(), "no reputation strip (" .. skin .. ")")
        end
        ns.Rep:ShowTooltip(ns.Rep.frame)
        -- at the highest level (and without the XP bar) it takes the XP bar's place
        local realLevel = UnitLevel
        UnitLevel = function() return 60 end
        for _, skin in ipairs({ "classic", "modern" }) do
            ForeverQoLPanelDB.panel.skin = skin; ns.Dock.width = nil; ns.Dock:Relayout()
            assert(ns.Dock:RepInSlot() and not ns.Dock.bar:IsShown() and ns.Rep.h == (skin == "classic" and 15 or 10), "rep bar not in the XP slot ("
                .. skin .. ") " .. tostring(ns.Dock:RepInSlot()) .. tostring(ns.Dock.bar:IsShown()) .. tostring(ns.Rep.h) .. "/" .. tostring(ns.XP.h)
                .. " max " .. tostring(GetMaxPlayerLevel and GetMaxPlayerLevel()))
        end
        UnitLevel = realLevel; ns.Dock.width = nil; ns.Dock:Relayout()
        -- placements: attached, below, free; the XP bar set free; move mode with the grid
        local P = ForeverQoLPanelDB.panel
        for _, skin in ipairs({ "classic", "modern" }) do
            P.skin = skin
            for _, place in ipairs({ "attach", "below", "free" }) do
                P.repPlace = place; ns.Dock.width = nil; ns.Dock:Relayout()
                assert(ns.Rep.frame:IsShown(), "no reputation bar (" .. skin .. ", " .. place .. ")")
                assert((place == "free") == ns.Dock.repHolder:IsShown(), "reputation holder (" .. place .. ")")
            end
            P.xpPlace = "free"; P.repPlace = "attach"; ns.Dock.width = nil; ns.Dock:Relayout()
            assert(ns.Dock.xpHolder:IsShown() and ns.XP.free and ns.Rep.free, "XP bar not free (" .. skin .. ")")
            P.xpPlace = "panel"; ns.Dock.width = nil; ns.Dock:Relayout()
            assert(not ns.Dock.xpHolder:IsShown() and not ns.XP.free, "XP bar not back on the panel")
        end
        P.skin = "classic"; P.repPlace = "attach"
        -- action buttons: out of range tints the icon, a cooldown gets a number, the global cooldown none
        do
            local BS = ns.ButtonState
            local b = CreateFrame("CheckButton", "ActionButton1", UIParent)
            local tint = {}
            b.icon = { SetVertexColor = function(_, r, g, bl) tint = { r, g, bl } end }
            b.action = 1
            b.IsVisible = function() return true end
            local cdHooks = {}
            b.cooldown = CreateFrame("Cooldown", nil, b)
            local realHook = hooksecurefunc
            HasAction = function() return true end
            IsUsableAction = function() return true, false end
            IsActionInRange = function() return false end
            BS:Collect(); BS:Tint(b)
            assert(tint[1] == 1 and tint[2] < 0.5, "out of range not tinted")
            b.fqpStart, b.fqpDur = 100, 30
            BS:Count(b, 110)
            assert(b.fqpCD and b.fqpCD.text, "no cooldown number")
            assert(BS.Format(12.4, ForeverQoLPanelDB.buttons) == "12" and BS.Format(90, ForeverQoLPanelDB.buttons) == "2m", "cooldown format")
            b.fqpStart, b.fqpDur = 100, 1.5
            BS:Count(b, 100.5)
            -- in combat the game keeps cooldowns and states secret: nothing compared, the game shows its own numbers
            local S1, S2 = {}, {}
            MOCK_secret[S1], MOCK_secret[S2] = true, true
            b.cooldown:SetCooldown(S1, S2)
            assert(b.fqpSecret and not b.fqpStart, "secret cooldown not set aside")
            BS:Count(b, 120)
            IsActionInRange = function() return S1 end
            BS:Tint(b)
            b.cooldown:SetCooldown(100, 30)
            assert(not b.fqpSecret and b.fqpStart == 100, "plain cooldown after a secret one")
            MOCK_secret[S1], MOCK_secret[S2] = nil, nil
            IsActionInRange = function() return false end
            ForeverQoLPanelDB.buttons.range = false; BS:Refresh(); ForeverQoLPanelDB.buttons.range = true
            HasAction, IsUsableAction, IsActionInRange = nil, nil, nil
        end
        -- target cast bar: hidden stays hidden while it fades itself in, free sits on its holder, default comes back
        do
            local bar = CreateFrame("StatusBar", "TargetFrameSpellBar", UIParent)
            local alpha = 1
            bar.SetAlpha = function(_, a) alpha = a end
            -- the interrupt animation the game plays on the bar
            local anim = { stopped = false }
            anim.HookScript = function(self, _, fn) self.onPlay = fn end
            anim.Stop = function(self) self.stopped = true end
            bar.GetAnimationGroups = function() return anim end
            local onShow
            bar.HookScript = function(_, name, fn) if name == "OnShow" then onShow = fn end end
            local CB = ns.CastBar
            ForeverQoLPanelDB.castbar.target = "hide"; CB:Refresh()
            bar:SetAlpha(1)
            assert(alpha == 0, "hidden cast bar visible again")
            alpha = 1; anim.onPlay(anim)
            assert(anim.stopped and alpha == 0, "interrupt animation shows the hidden cast bar")
            -- only invisible: never hidden by addon code (the game's OnHide would run tainted)
            assert(bar:IsShown(), "hidden cast bar was Hide()n")
            alpha = 1; bar:Show(); onShow(bar)
            assert(alpha == 0, "game shows the hidden cast bar again")
            -- Forever keeps the bar's layout values secret
            local S = {}; MOCK_secret[S] = true
            bar.GetNumPoints = function() return S end
            bar.GetWidth = function() return S end
            ForeverQoLPanelDB.castbar.target = "free"; CB:Refresh()
            assert(alpha == 1 and ForeverQoLPanelCastBar_target and ForeverQoLPanelCastBar_target:IsShown(), "free cast bar")
            ForeverQoLPanelDB.castbar.target = "default"; CB:Refresh()
            assert(not ForeverQoLPanelCastBar_target:IsShown(), "holder left after default")
            MOCK_secret[S] = nil
        end
        -- XP ring around the minimap: shown with its fills, the panel gives the bar up, a square minimap brings it back
        do
            local P = ForeverQoLPanelDB.panel
            local cds = {}
            local realCF = CreateFrame
            CreateFrame = function(kind, ...)
                local f = realCF(kind, ...)
                if kind == "Cooldown" then
                    cds[#cds + 1] = f
                    f.SetCooldown = function(self, start, dur) self.share = (GetTime() - start) / dur end
                end
                return f
            end
            Minimap.GetWidth = function() return 140 end
            P.xpPlace = "minimap"; ns.Refresh()
            CreateFrame = realCF
            local ring = ForeverQoLPanelXPRing
            assert(ring and ring:IsShown() and ns.Dock:XPPlace() == "minimap", "XP ring not shown")
            -- the ring may exist already (an earlier test): its arcs then
            if #cds == 0 and ring and ring.arcs then cds = { ring.arcs.log, ring.arcs.rested, ring.arcs.gold, ring.arcs.fill } end
            assert(#cds == 4 and cds[4].share and cds[4].share > 0, "XP ring fill: " .. tostring(cds[4] and cds[4].share))
            assert(ns.Dock:StackMain() ~= "xp", "XP bar still on the panel with the ring")
            -- folded without a bar in the panel, part of it stays at the screen edge for the mouse
            assert(ns.Dock.folded < ns.Dock:GetHeight(), "panel leaves the screen completely when folded")
            -- the reputation ring outside the XP ring, the reputation bar off the panel
            local realData = ns.Rep.Data
            ns.Rep.Data = function() return "Sturmwind", 5, 300, 1000 end
            P.repBar, P.repPlace = true, "minimap"; ns.Refresh()
            local rr = ForeverQoLPanelRepRing
            assert(rr and rr:IsShown() and ns.Dock:RepMode() == "minimap", "reputation ring not shown")
            assert(ns.RepRing.outer > ns.Ring.outer, "reputation ring not outside the XP ring")
            assert(rr.arcs.fill.share and math.abs(rr.arcs.fill.share - 0.3) < 0.01, "reputation ring fill")
            -- without the XP ring: right at the map
            P.xpPlace = "panel"; ns.Refresh()
            assert(rr:IsShown() and ns.RepRing.base == nil, "reputation ring alone")
            P.xpPlace = "minimap"; P.repPlace = "attach"; ns.Refresh()
            assert(not rr:IsShown(), "reputation ring left")
            ns.Rep.Data = realData
            -- the bar's look of finished quests applies to the ring too
            XP_CACHE_Q = ns.XP.cachedQuestXP
            ns.XP.cachedQuestXP = 500
            P.questStyle = "stripes"; ns.Refresh()
            assert(cds[3].tex and cds[3].tex:find("q%-stripes"), "ring ignores the quest style: " .. tostring(cds[3].tex))
            P.questStyle = "veil"; ns.Refresh()
            assert(cds[3].tex:find("%-gold"), "ring veil style: " .. tostring(cds[3].tex))
            ns.XP.cachedQuestXP = XP_CACHE_Q
            -- the tooltip when the mouse is on the band (centre 500/400 in the mock, outer radius about 80)
            ring.IsVisible = function(self) return self:IsShown() end
            local realCursor = GetCursorPosition
            GetCursorPosition = function() return 500 + 76, 400 end
            ns.Ring:CheckHover(); assert(ns.Ring.hover, "XP ring tooltip")
            -- the minimap cluster under the mouse (it takes the mouse on Forever): still the tooltip; a button: its own
            local cluster = CreateFrame("Frame", "FakeCluster", UIParent)
            cluster.IsObjectType = function(_, t) return t == "Frame" end
            GetMouseFoci = function() return { cluster } end
            ns.Ring.hover = false; ns.Ring:CheckHover(); assert(ns.Ring.hover, "XP ring tooltip over the minimap cluster")
            local btn = CreateFrame("Button", "FakeMMButton", Minimap)
            btn.IsObjectType = function(_, t) return t == "Button" end
            GetMouseFoci = function() return { btn } end
            ns.Ring:CheckHover(); assert(not ns.Ring.hover, "XP ring tooltip over a minimap button")
            GetMouseFoci = nil
            GetCursorPosition = function() return 500 + 76, 400 end
            ns.Ring:CheckHover()
            GetCursorPosition = function() return 500 + 20, 400 end
            ns.Ring:CheckHover(); assert(not ns.Ring.hover, "XP ring tooltip over the map")
            GetCursorPosition = realCursor
            -- our square minimap: a square frame of straight pieces, the minimap answers SQUARE, the border shows
            ForeverQoLPanelDB.minimap.shape, ForeverQoLPanelDB.minimap.look = "square", "modern"; ns.Refresh()
            assert(GetMinimapShape and GetMinimapShape() == "SQUARE", "square minimap shape")
            assert(ForeverQoLPanelMinimapBorder:IsShown(), "square minimap border")
            assert(ring:IsShown() and ns.Ring.shape == "square" and ring.sq.fill[1]:IsShown(), "XP frame around the square minimap")
            GetCursorPosition = function() return 500 + ns.Ring.h, 400 end
            ns.Ring:CheckHover(); assert(ns.Ring.hover, "square XP frame tooltip")
            GetCursorPosition = realCursor
            ForeverQoLPanelDB.minimap.shape = "round"; ns.Refresh()
            assert(GetMinimapShape == nil and not ForeverQoLPanelMinimapBorder:IsShown() and ns.Ring.shape == "round", "back to round")
            -- the classic border needs more room than the modern one
            ForeverQoLPanelDB.minimap.shape, ForeverQoLPanelDB.minimap.look = "square", "classic"; ns.Refresh()
            assert(ns.MinimapShape.BorderPad() == 9 and ns.MinimapShape.RingPad() == 5 and ForeverQoLPanelMinimapBorder:IsShown(), "classic square border")
            ForeverQoLPanelDB.minimap.shape = "round"; ns.Refresh()
            -- the game's elements at the minimap: hidden when unticked, back when ticked again
            GameTimeFrame = CreateFrame("Button", "GameTimeFrame", Minimap)
            local gtfAlpha = 1
            GameTimeFrame.SetAlpha = function(_, a) gtfAlpha = a end
            GameTimeFrame.GetAlpha = function() return gtfAlpha end
            ForeverQoLPanelDB.minimap.calendar = false; ns.Refresh()
            assert(GameTimeFrame:GetAlpha() == 0, "calendar still at the minimap")
            GameTimeFrame:SetAlpha(1); assert(GameTimeFrame:GetAlpha() == 0, "calendar shown again by the game")
            ForeverQoLPanelDB.minimap.calendar = true; ns.Refresh()
            assert(GameTimeFrame:GetAlpha() == 1, "calendar not back")
            -- Forever's day and night icon: an unnamed small frame in the minimap's container
            local cont = CreateFrame("Frame", nil, UIParent)
            MinimapCluster = MinimapCluster or CreateFrame("Frame", "MinimapCluster", UIParent)
            rawset(MinimapCluster, "MinimapContainer", cont)
            local diel = CreateFrame("Frame", nil, cont); diel:SetSize(40, 40)
            local dielAlpha = 1
            diel.SetAlpha = function(_, a) dielAlpha = a end
            diel.GetAlpha = function() return dielAlpha end
            cont.GetChildren = function() return diel end
            ForeverQoLPanelDB.minimap.calendar = false; ns.Refresh()
            assert(dielAlpha == 0, "day and night icon still shown")
            ForeverQoLPanelDB.minimap.calendar = true; ns.Refresh()
            assert(dielAlpha == 1, "day and night icon not back")
            rawset(MinimapCluster, "MinimapContainer", nil)
            -- coordinates under the map: found by their text, faded out and back
            MinimapCluster = MinimapCluster or CreateFrame("Frame", "MinimapCluster", UIParent)
            local coordFrame = CreateFrame("Frame", nil, MinimapCluster)
            local fs = coordFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            fs:SetText("65.0, 50.3")
            local alpha = 1
            fs.SetAlpha = function(_, a) alpha = a end
            fs.GetAlpha = function() return alpha end
            local realKids, realRegs = MinimapCluster.GetChildren, MinimapCluster.GetRegions
            MinimapCluster.GetChildren = function() return coordFrame end
            coordFrame.GetRegions = function() return fs end
            fs.GetObjectType = function() return "FontString" end
            ForeverQoLPanelDB.minimap.coords = false; ns.Refresh()
            assert(alpha == 0, "coordinates still shown")
            ForeverQoLPanelDB.minimap.coords = true; ns.Refresh()
            assert(alpha == 1, "coordinates not back")
            MinimapCluster.GetChildren, MinimapCluster.GetRegions = realKids, realRegs
            -- a shape the ring cannot follow: the XP bar goes back to the panel
            GetMinimapShape = function() return "CORNER-TOPLEFT" end
            ns.Refresh()
            assert(not ring:IsShown() and ns.Dock:XPPlace() == "panel", "XP ring with an odd minimap shape")
            GetMinimapShape = nil
            P.xpPlace = "panel"; ns.Refresh()
        end
        -- warning sounds: each category its own, only when its warning is new, the old switch migrated
        do
            local W, played = ns.Warnings, {}
            local oldPS = PlaySound
            PlaySound = function(id) played[#played + 1] = id end
            assert(ForeverQoLPanelDB.warnings.soundFood == "none", "sound migration: " .. tostring(ForeverQoLPanelDB.warnings.soundFood))
            ForeverQoLPanelDB.warnings.soundFood, ForeverQoLPanelDB.warnings.soundAmmo = "ready", "alarm"
            W.seen = {}
            local list = { { "x", "food", "cons", "food" }, { "x", "class", "buffs", "class123" } }
            W:Show(list)
            assert(#played == 1, "food sound: " .. #played)
            W:Show(list)
            assert(#played == 1, "sound repeated for a known warning")
            list[#list + 1] = { "x", "ammo", "cons", "ammo" }
            W:Show(list)
            assert(#played == 2, "ammo sound: " .. #played)
            W:Show({}); PlaySound = oldPS
            -- every sound has its name
            for _, k in ipairs(W.SOUND_ORDER) do assert(W.SOUNDS[k] and ns.L["SND_" .. k:upper()], "sound name " .. k) end
            ForeverQoLPanelDB.warnings.soundFood, ForeverQoLPanelDB.warnings.soundAmmo = "none", "none"
        end
        ns.Mover:Toggle(true); assert(ns.Mover.active and ns.Warnings.moving, "move mode not on")
        -- our boxes in the game's Edit Mode: a click picks one and opens its window, reset puts it back
        local function ovOf(f) for _, it in ipairs(ns.Mover.items) do if it.frame == f then return it.ov, it end end end
        local wov, wit = ovOf(ns.Warnings.frames.buffs)
        assert(wov and wov:IsShown(), "no Edit Mode box on the warnings")
        assert(ns.Warnings.frames.buffs.strata == "MEDIUM", "warnings above the Edit Mode window")
        wov.scripts.OnMouseDown(wov)
        assert(ns.Mover.selected == wit and ForeverQoLPanelEditDialog:IsShown(), "picked box without its window")
        assert(ForeverQoLPanelEditDialog.buttons[1]:IsShown() and ForeverQoLPanelEditDialog.buttons[2]:IsShown(), "reset / settings missing")
        ForeverQoLPanelDB.warnings.link = false
        ForeverQoLPanelEditDialog.buttons[1].scripts.OnClick()
        assert(ForeverQoLPanelDB.warnings.link and ForeverQoLPanelDB.warnings.link.follower == "cons", "reset did not group again")
        -- the game's grid: dropped frames land on it while it is shown and snapping is on
        EditModeManagerFrame = { IsSnapEnabled = function() return true end,
            Grid = { IsShown = function() return true end, gridSpacing = 20 } }
        assert(ns.Mover.GridSize() == 20, "game grid not read")
        local gx, gy = ns.Mover.SnapCenter(ns.Warnings.frames.buffs)
        EditModeManagerFrame.IsSnapEnabled = function() return false end
        assert(ns.Mover.GridSize() == nil, "grid used with snapping off")
        EditModeManagerFrame = nil
        local sx, sy = ns.Mover.SnapCenter(ns.Dock.xpHolder)
        ns.Mover:Toggle(false); assert(not ns.Mover.active and not ns.Warnings.moving, "move mode stuck")
        assert(not ForeverQoLPanelEditDialog:IsShown(), "window stays after Edit Mode")
        assert(ns.Warnings.frames.buffs.strata == "DIALOG", "warnings not back on their level")
        ns.Options:Open(); ns.Mover:Toggle(true); assert(not ns.Options.frame:IsShown(), "options not hidden for moving")
        ns.Mover:Toggle(false); assert(ns.Options.frame:IsShown(), "options not back after moving")
        -- our buttons cannot open Edit Mode: the options close and the way is told
        ns.Mover:Open(); assert(not ns.Options.frame:IsShown() and not ns.Mover.active, "Open did more than point the way")
        -- our "Edit Mode" buttons: a secure button over them shows Edit Mode in the game's secure code
        EditModeManagerFrame = CreateFrame("Frame", "EditModeManagerFrame", UIParent)
        local eb = CreateFrame("Button", nil, UIParent)
        eb.opensEditMode = true; eb.IsVisible = function() return true end; eb.GetTop = function() return 100 end; ns.Mover:CoverButton(eb)
        ns.Mover:Cover(eb)
        local op = ForeverQoLPanelEditModeOpener
        assert(op and op:IsShown(), "no secure opener over the button")
        assert(tostring(op:GetAttribute("_onclick")):find("em:Show()", 1, true), "opener does not show Edit Mode")
        op.scripts.OnLeave(op); assert(not op:IsShown(), "opener stays after the mouse left")
        EditModeManagerFrame = nil
        -- the overview beside Edit Mode: what can be moved now, and why not; the roll windows before the first roll too
        do
            local db, ML = ForeverQoLPanelDB, ns.MoverList
            local keep = { db.panel.xpPlace, db.castbar.target, db.gameplay.lootText, db.rolls.enabled, db.rolls.spot }
            db.panel.xpPlace, db.castbar.target, db.gameplay.lootText, db.rolls.enabled, db.rolls.spot = "panel", "default", true, true, "loot"
            ns.Refresh()
            ns.Mover:Toggle(true)
            local function st(id) for _, d in ipairs(ML.LIST) do if d.id == id then return ML.State(d) end end end
            assert(ML.frame and ML.frame:IsShown() and ML.frame.rows[1]:IsShown(), "no overview with Edit Mode")
            assert(st("rolls") == true, "roll windows without a box before the first roll")
            assert(st("loottext") == true and st("warnbuffs") == true, "overview: loot text or warnings not movable")
            local ok, text = st("xpPos")
            assert(ok == false and text:find(ns.L.PLACE_PANEL, 1, true), "overview: XP bar's fixed place not named: " .. tostring(text))
            assert(st("casttarget") == false, "overview: cast bar as in the game counts as movable")
            for _, d in ipairs(ML.LIST) do
                local _, t, tip = ML.State(d)
                assert(t and tip and ML.Label(d), "overview: a row without text " .. d.label)
            end
            -- every row leads to a page (and tab) that exists
            for _, d in ipairs(ML.LIST) do
                local page
                for _, p in ipairs(ns.Options.PAGES) do if p.title == d.page then page = p end end
                assert(page and (not d.tab or page.tabs and page.tabs[d.tab]), "overview: no page " .. d.page)
            end
            -- the menu of a row changes things right there: set free, the bar gets its box and is picked
            do
                local function def(id) for _, d in ipairs(ML.LIST) do if d.id == id then return d end end end
                local old, entries = MenuUtil, nil
                local function node()
                    return { CreateTitle = function() end, CreateDivider = function() end,
                        CreateButton = function(_, t, fn) entries[t] = fn end,
                        CreateCheckbox = function(_, t, is, fn) entries[t] = fn; entries.checked = is() end,
                        CreateRadio = function(_, t, is, fn) entries[t] = fn; if is() then entries.chosen = t end end }
                end
                MenuUtil = { CreateContextMenu = function(_, gen) entries = {}; gen(nil, node()) end }
                ML:Menu(ML.frame, def("xpPos"))
                assert(entries.chosen == ns.L.PLACE_PANEL and entries[ns.L.MOVE_SETTINGS .. "..."], "menu: place or settings missing")
                entries[ns.L.PLACE_FREE]()
                assert(db.panel.xpPlace == "free" and st("xpPos") == true, "menu: XP bar not free")
                assert(ns.Mover.selected and ns.Mover.selected.opts.id == "xpPos", "menu: freed bar not picked")
                ML:Menu(ML.frame, def("xpPos")); entries[ns.L.PLACE_PANEL]()
                assert(st("xpPos") == false and not ns.Mover.selected, "menu: XP bar not back on the panel")
                ML:Menu(ML.frame, def("loottext")); entries[ns.L.OPT_ENABLED]()
                assert(db.gameplay.lootText == false and st("loottext") == false, "menu: not switched off")
                ML:Menu(ML.frame, def("loottext")); assert(entries.checked == false); entries[ns.L.OPT_ENABLED]()
                assert(st("loottext") == true, "menu: not switched on again")
                for _, d in ipairs(ML.LIST) do ML:Menu(ML.frame, d) end
                MenuUtil = old
                ns.Mover:Select(nil)
            end
            -- a click on a movable row picks its box
            local r
            for _, x in ipairs(ML.frame.rows) do if x.def and x.def.id == "loottext" then r = x end end
            r.scripts.OnClick(r); assert(ns.Mover.selected == r.item and r.item, "overview: click did not pick")
            -- switched off / on while Edit Mode is open: box and row follow
            db.gameplay.lootText = false; ns.Mover:Sync(); ns.Mover:ShowItems()
            local ok2, text2 = st("loottext")
            assert(ok2 == false and text2 == ns.L.MOVE_ST_OFF and not ns.Mover.selected, "overview: switched off not seen")
            -- folded: only the title
            ML.frame.fold.scripts.OnClick(ML.frame.fold)
            assert(not ML.frame.rows[1]:IsShown(), "overview not folded")
            ML.frame.fold.scripts.OnClick(ML.frame.fold)
            ns.Mover:Toggle(false)
            assert(not ML.frame:IsShown() and not ns.RollFrames.moving and not ns.RollFrames.stack:IsShown(), "overview or rolls stay after Edit Mode")
            db.panel.xpPlace, db.castbar.target, db.gameplay.lootText, db.rolls.enabled, db.rolls.spot = unpack(keep, 1, 5)
            ns.Refresh()
        end
        -- combo points keep clear of the enemy's cast bar at every size and style of the game's plates
        do
            local np, CP, N = ForeverQoLPanelDB.nameplates, ns.ComboPlates, ns.Nameplates
            local oldC, oldY, oldPos = C_CVar, np.comboY, np.comboPos
            local size, style = "2", "2"
            C_CVar = { GetCVar = function(n) return n == "nameplateSize" and size or n == "nameplateStyle" and style or "1" end,
                GetCVarBitfield = function(_, i) return i == 1 end }
            np.comboPos, np.comboY = "below", nil
            assert(CP.OffsetY() == -17, "default height: " .. CP.OffsetY())
            for sz = 1, 5 do for sy = 0, 6 do
                size, style = tostring(sz), tostring(sy)
                assert(3 - CP.OffsetY() >= N.CastInfo().depth + 2 and CP.OffsetY() >= -40, "points over the cast bar " .. sz .. "/" .. sy)
            end end
            size, style = "2", "2"
            local i = N.CastInfo(); assert(i.name and not i.hasIcon and not i.target and i.height == 16, "cast bar options not read")
            np.comboY = 5; assert(CP.OffsetY() == 5, "own height ignored")
            np.comboY = nil; np.comboPos = "above"; assert(CP.OffsetY() == 0, "above needs no offset")
            C_CVar, np.comboY, np.comboPos = oldC, oldY, oldPos
        end
        ns.Mail:Alts(); ns.FullName()
        -- removing a character that no longer exists
        local before = #ns.Characters()
        local c = ns.Characters()[1]
        if c then ns.RemoveCharacter(c[1], c[2], c[3]); assert(#ns.Characters() == before - 1, "character not removed") end
        assert(not ns.Dock:RepInSlot() and ns.Dock.bar:IsShown(), "XP bar not back below max level")
        GetWatchedFactionInfo = function() return nil end; ns.Dock.width = nil; ns.Dock:Relayout()
        assert(not ns.Rep.frame:IsShown(), "reputation strip without a faction")
        ForeverQoLPanelDB.panel.skin = "classic"; ns.Dock.width = nil; ns.Dock:Relayout()
        -- mail recipient picker lists the other characters
        ns.Mail:Alts()
        IsResting = function() return true end; ForeverQoLPanelDB.warnings.hideResting = true; ns.Warnings:Update()
        ForeverQoLPanelDB.warnings.hideResting = false
        -- quests enough for the level: the preview runs into the bar's round end
        local q0 = ns.XP.cachedQuestXP; ns.XP.cachedQuestXP = 20000
        for _, st in ipairs({ "veil", "frame", "line", "stripes", "glow" }) do ForeverQoLPanelDB.panel.questStyle = st; ns.XP:Draw() end
        ForeverQoLPanelDB.panel.questStyle = "veil"; ns.XP:Draw()
        assert(ns.XP.frame.veilCap:IsShown(), "no cap at the round end")
        ns.XP.cachedQuestXP = q0; ns.XP:Draw()
        -- locked auras: reading throws, the last result stays
        -- locked auras (combat): carried on from the last readable list
        C_UnitAuras = { GetAuraDataByIndex = function(_, i)
            if MOCK_auraLock then error("Auras cannot be accessed when secret") end
            if i == 1 then return { name = "Spell324", duration = 600, expirationTime = 700, sourceUnit = "player", icon = 1, auraInstanceID = 77 } end
        end }
        ns.Warnings:Check()
        MOCK_auraLock = true
        local kept = ns.Warnings:Check(); assert(type(kept) == "table" and ns.Warnings.locked, "locked auras broke the check")
        assert(ns.Warnings.locked.Spell324, "buff not carried into the lock")
        assert(ns.Warnings:AuraChanged({ removedAuraInstanceIDs = { 77 } }) and not ns.Warnings.locked.Spell324, "removed aura stayed")
        -- Lightning Shield (324) with 3 charges: three hits 3.5 s apart empty it
        ns.Warnings.locked = { Spell324 = { expires = 0, duration = 0, mine = true, charges = 3 } }
        local t = 100; GetTime = function() return t end
        assert(not ns.Warnings:Hit("WOUND", nil, 50, 1)); t = 101
        assert(not ns.Warnings:Hit("WOUND", nil, 50, 1), "cooldown ignored")
        assert(ns.Warnings.locked.Spell324.charges == 2, "charges: " .. ns.Warnings.locked.Spell324.charges)
        t = 105; ns.Warnings:Hit("MISS", nil, 0, 1); assert(ns.Warnings.locked.Spell324.charges == 2, "miss spent a charge")
        ns.Warnings:Hit("WOUND", nil, 50, 1); t = 109
        assert(ns.Warnings:Hit("WOUND", nil, 50, 1) and not ns.Warnings.locked.Spell324, "empty shield stayed")
        ns.Warnings:Cast(324); assert(ns.Warnings.locked.Spell324 and ns.Warnings.locked.Spell324.charges == 3, "recast")
        GetTime = function() return 100 end
        MOCK_auraLock = nil
        ns.Warnings:Check(); assert(not ns.Warnings.locked, "readable again did not unlock")
        C_UnitAuras = nil
        GOLD_AMOUNT, SILVER_AMOUNT, COPPER_AMOUNT = "%d Gold", "%d Silber", "%d Kupfer"
        ns.Gameplay:MoneyMessage("Ihr erbeutet 1 Gold, 23 Silber, 5 Kupfer.")
        ns.Gameplay:MoneyMessage("Ihr erbeutet 7 Kupfer.")
        ns.Gameplay:SetLootMoving(true); ns.Mover.active = true
        local function ovOf(f) for _, it in ipairs(ns.Mover.items) do if it.frame == f then return it.ov end end end
        local lov = ovOf(ns.Gameplay.anchor)
        lov.scripts.OnDragStart(lov); lov.scripts.OnDragStop(lov)
        assert(ForeverQoLPanelDB.gameplay.lootPos, "loot position not saved")
        ns.Gameplay:SetLootMoving(false); assert(not ns.Gameplay.moving, "loot move stuck")
        for _, sh in ipairs({ "round", "square", "none", "panel" }) do ForeverQoLPanelDB.gameplay.lootShape = sh; ns.Gameplay:MoneyMessage("1 Gold") end
        ForeverQoLPanelDB.gameplay.lootScale = 1.3; ns.Refresh(); ns.Gameplay:ResetLootPosition()
        ns.Warnings:SetMoving(true); assert(ns.Warnings.frames.buffs:IsShown(), "move mode shows samples")
        local fb, fc = ns.Warnings.frames.buffs, ns.Warnings.frames.cons
        local cov = ovOf(fc)
        cov.scripts.OnDragStart(cov); cov.scripts.OnDragStop(cov)      -- grouped: moves the leader
        IsShiftKeyDown = function() return true end
        cov.scripts.OnDragStart(cov)                                     -- shift: out of the group
        assert(ForeverQoLPanelDB.warnings.link == false, "shift-drag did not split")
        cov.scripts.OnDragStop(cov)                                      -- dropped onto the other: grouped again
        assert(ForeverQoLPanelDB.warnings.link and ForeverQoLPanelDB.warnings.link.follower == "cons", "no snap")
        IsShiftKeyDown = function() return false end
        ns.Warnings:PreviewAnim()
        ns.Mover.active = false
        ns.Warnings:SetMoving(false); assert(not ns.Warnings.moving, "move mode stuck")
        ForeverQoLPanelDB.warnings.scale = 1.5; ns.Refresh(); ns.Warnings:ResetPosition()
        for _, a in ipairs({ "pulse", "bounce", "flash", "wave", "none" }) do
            ForeverQoLPanelDB.warnings.anim = a; ns.Warnings.frames.buffs.shown = {}; ns.Warnings:Show(ns.Warnings:Check())
        end
        -- frame-driven animation runs its course and stops
        assert(not ns.Warnings.frames.buffs.rows[1] or not ns.Warnings.frames.buffs.rows[1].scripts.OnUpdate, "animated behind the loading screen")
        ns.Warnings.readyAt = 0
        ForeverQoLPanelDB.warnings.anim = "pulse"; ForeverQoLPanelDB.warnings.animRepeat = "always"
        ns.Warnings.frames.buffs.shown = {}; ns.Warnings.frames.cons.shown = {}
        local current = ns.Warnings:Check()
        assert(#current > 0, "test needs a warning")
        ns.Warnings:Show(current)
        local r1
        for _, fr in pairs(ns.Warnings.frames) do
            for _, r in ipairs(fr.rows) do if r:IsShown() and r.scripts.OnUpdate then r1 = r end end
        end
        assert(r1, "no animation after the loading screen")
        for _ = 1, 40 do if r1.scripts.OnUpdate then r1.scripts.OnUpdate(r1, 0.1) end end
        assert(not r1.scripts.OnUpdate, "animation did not stop")
        ns.Warnings:Show(ns.Warnings:Check())
        ForeverQoLPanelDB.warnings.animRepeat = "once"
        ForeverQoLPanelDB.motion = "off"; ns.Refresh(); assert(ForeverQoLPanelDB.panel.animations == false, "motion off")
        ForeverQoLPanelDB.motion = "full"; ns.Refresh()
        ForeverQoLPanelDB.warnings.iconShape = "square"; ns.Warnings:Show(ns.Warnings:Check())
        ForeverQoLPanelDB.warnings.iconShape = "panel"
        for _, b in ipairs({ "round", "square", "none" }) do ForeverQoLPanelDB.panel.iconBorder = b; ns.Warnings:Show(ns.Warnings:Check()) end
        MOCK_tooltipPost[0](GameTooltip, { id = 2589, lines = {} })
        -- aura tooltips carry secret text: reading it must not throw
        local secret = setmetatable({}, { __index = function() error("secret value touched") end })
        local first = obj("FontString"); first.GetText = function() return secret end
        MOCK_secret[secret] = true; GameTooltipTextLeft1 = first; GameTooltip.name = "GameTooltip"
        ns.Tooltip:Object(GameTooltip)
        GameTooltipTextLeft1 = nil
        ns.Elements.defs.pvp.text(); ns.Elements.defs.pvp.tip(GameTooltip); ns.Elements.defs.pvp.click()
        ForeverQoLPanelDB.panel.border = 1; ns.Refresh(); ForeverQoLPanelDB.panel.border = 3; ns.Refresh()
        do
            -- warnings in the panel: the element counts them, a list below it says what is missing, the middle stays empty
            local W, E, wd = ns.Warnings, ns.Elements, ForeverQoLPanelDB.warnings
            local wasAt, wasItem = wd.showAt, ForeverQoLPanelDB.panel.items.warnings
            assert(E.defs.warnings and tContains(ForeverQoLPanelDB.panel.order, "warnings"), "no warnings element")
            ForeverQoLPanelDB.panel.items.warnings = true; wd.showAt = "panel"; ns.Refresh()
            local cell = E.cells.warnings
            cell.IsVisible = function() return true end
            local list = { { "Interface/Icons/Spell_Misc_Food", "Kein Essen-Buff", "cons", "food" },
                { "Interface/Icons/INV_Potion_97", "Kein Fläschchen", "cons", "flask" } }
            W.seen, W.dismissed, W.pinned = {}, false, false
            W:Show(list)
            assert(W.drop and W.drop:IsShown(), "warning list does not open below the element")
            assert(W.drop.rows[1].text:GetText() == "Kein Essen-Buff" and W.drop.rows[2]:IsShown(), "warning list rows")
            assert(not W.ToScreen(), "warnings still in the middle with the element on the panel")
            assert(E.defs.warnings.text():find("2", 1, true), "element does not count: " .. tostring(E.defs.warnings.text()))
            E.defs.warnings.tip(GameTooltip)
            E.defs.warnings.click(); assert(not W.drop:IsShown(), "click does not close the list")
            W:Show(list); assert(not W.drop:IsShown(), "closed list opens again without anything new")
            W:Show({ list[1], list[2], { "x", "Munition", "cons", "ammo" } }); assert(W.drop:IsShown(), "something new does not open the list")
            -- without the element: back in the middle
            cell.IsVisible = function() return false end
            assert(W.ToScreen(), "warnings lost without the element")
            W:Show({}); assert(not W.drop:IsShown(), "empty list shown")
            cell.IsVisible = nil
            wd.showAt, ForeverQoLPanelDB.panel.items.warnings = wasAt, wasItem; ns.Refresh()
        end
        do
            -- the colour scheme: one setting recolours the panel, the windows in its look and the options
            ns.Options:Open()
            assert(ns.Options.frame.titleText and ns.Options.frame.emblem, "options without the panel's header")
            ForeverQoLPanelDB.theme = "readycheck"; ns.Refresh()
            assert(ns.Theme.applied == "readycheck" and ns.Theme.Get().rimSuffix == "-silver", "theme not applied")
            assert(not ns.Theme.OwnRim() and ns.UI.Missing({ "themeRim" }), "rim choice not greyed in the Readycheck theme")
            ns.Options:Render(true)
            ForeverQoLPanelDB.theme = "forever"; ns.Refresh()
            assert(ns.Theme.applied == "forever" and ns.Theme.OwnRim(), "theme not back to Forever")
            ns.Options.frame:Hide()
        end
        do
            -- 1.9.0: quest comparison, the group's quests on the map and in the quest log, sharing, syncing
            local T, CMP, QM = ns.Together, ns.Compare, ns.QuestMap
            local realIG, realRoster, realLeader, realMembers, realMine = T.InGroup, T.Roster, T.Leader, T.members, T.mine
            local realSAM = C_ChatInfo.SendAddonMessage
            local sent = {}
            C_ChatInfo.SendAddonMessage = function(_, msg, ch) sent[#sent + 1] = msg; return 0 end
            T.InGroup = function() return true end
            local realIsIG = IsInGroup
            IsInGroup = function() return true end
            T.Roster = function() return { Bob = "party1", Cara = "party2" } end
            T.Leader = function() return true end
            T.mine = { [501] = { title = "Wanted: Gath'Ilzogg", prog = "0/1", zone = "Rotkammgebirge" },
                [502] = { title = "Wölfe", prog = "3/8", zone = "Rotkammgebirge", done = false } }
            T.members = { Bob = { quests = { [501] = { prog = "1/1", done = true }, [503] = { prog = "0/5" } } },
                Cara = { quests = { [502] = { prog = "8/8", done = true } } } }
            -- the comparison: a column for you and each member with the addon, the quests someone lacks first
            local cols = CMP.Columns()
            assert(#cols == 3 and cols[1] == "Aerilyn" and cols[2] == "Bob", "compare columns")
            local rows = CMP.Rows(cols, false)
            assert(#rows == 3, "compare rows: " .. #rows)
            local r501
            for _, r in ipairs(rows) do if r.id == 501 then r501 = r end end
            assert(r501.cells.Bob.kind == "done" and r501.cells.Cara.kind == "missing" and r501.cells.Aerilyn.kind == "has", "compare cells")
            assert(#CMP.Rows(cols, true) == 3, "only differences")
            CMP:Open()
            assert(CMP.frame:IsShown() and CMP.frame.rows[1]:IsShown() and CMP.frame.heads[3]:IsShown(), "compare window")
            CMP.frame.rows[1]:GetScript("OnEnter")(CMP.frame.rows[1]); CMP.frame.rows[1].cells[2]:GetScript("OnEnter")(CMP.frame.rows[1].cells[2])
            CMP.frame.all:GetScript("OnClick")(CMP.frame.all); assert(ForeverQoLPanelDB.together.compareAll == true, "all quests chip")
            CMP.frame.diff:GetScript("OnClick")(CMP.frame.diff)
            -- "Wanted" quests: IsPushableQuest says no, the quest log's own check (GetQuestLogPushable) says yes
            local realIPQ, realGQLP, realSel = C_QuestLog.IsPushableQuest, GetQuestLogPushable, C_QuestLog.SetSelectedQuest
            local selected
            C_QuestLog.IsPushableQuest = function() return false end
            C_QuestLog.SetSelectedQuest = function(id) selected = id end
            GetQuestLogPushable = function() return selected == 501 end
            T.pushCache = {}
            assert(T.Pushable(501) == true, "wanted quest not shareable")
            T.pushCache = {}
            assert(T.Pushable(502) == false, "unshareable quest shareable")
            -- the order of the active quests (leader's arrow) and the game's own tracking: tracked, the first focused
            do
                local st = ForeverQoLPanelDB.together.state or {}
                ForeverQoLPanelDB.together.state = st
                st.active = st.active or {}; st.hidden = st.hidden or {}; st.finished = st.finished or {}
                st.active[501], st.active[502], st.order = true, true, {}
                local realT, realGWT, realAdd, realRem, realST = T.testing, C_QuestLog.GetQuestWatchType, C_QuestLog.AddQuestWatch, C_QuestLog.RemoveQuestWatch, C_SuperTrack
                T.testing = false
                local watchedQ, focus = {}, nil
                C_QuestLog.GetQuestWatchType = function(id) return watchedQ[id] and 0 or nil end
                C_QuestLog.AddQuestWatch = function(id) watchedQ[id] = true end
                C_QuestLog.RemoveQuestWatch = function(id) watchedQ[id] = nil end
                C_SuperTrack = { SetSuperTrackedQuestID = function(id) focus = id end }
                T.focus = nil
                local o = T:ActiveOrdered()
                assert(o[1] == 501 and o[2] == 502, "order by id at first")
                T:SyncTracking()
                assert(watchedQ[501] and watchedQ[502] and focus == 501, "group quests not tracked / focused")
                sent = {}
                T:MoveUp(502)
                assert(T:ActiveOrdered()[1] == 502 and sent[1] == "O|502,501", "move up: " .. tostring(sent[1]))
                T:SyncTracking()
                assert(focus == 502, "top quest not focused")
                -- in a fight nothing is tracked or focused (the game's map pins would be blocked), after it yes
                local realICL = InCombatLockdown
                InCombatLockdown = function() return true end
                T:MoveUp(501)
                T:SyncTracking()
                assert(focus == 502 and T.trackingPending, "focus changed in a fight")
                InCombatLockdown = realICL
                MOCK_fire("PLAYER_REGEN_ENABLED")
                assert(focus == 501 and not T.trackingPending, "focus not set after the fight")
                -- abandoning for the group: the leader's own abandoning is sent, a member abandons it (in a fight: after)
                do
                    local A = ns.Abandon
                    local inLog, abandonQ, selQ = { [501] = 3, [502] = 4 }, nil, nil
                    local realIdx, realSAQ, realAQ, realGAQ = C_QuestLog.GetLogIndexForQuestID, C_QuestLog.SetAbandonQuest, C_QuestLog.AbandonQuest, C_QuestLog.GetAbandonQuest
                    local realSel2, realGSel = C_QuestLog.SetSelectedQuest, C_QuestLog.GetSelectedQuest
                    C_QuestLog.GetLogIndexForQuestID = function(id) return inLog[id] end
                    C_QuestLog.SetSelectedQuest = function(id) selQ = id end
                    C_QuestLog.GetSelectedQuest = function() return selQ end
                    C_QuestLog.SetAbandonQuest = function() abandonQ = selQ end
                    C_QuestLog.AbandonQuest = function() if abandonQ then inLog[abandonQ] = nil end; abandonQ = nil end
                    C_QuestLog.GetAbandonQuest = function() return abandonQ or 0 end
                    -- leader: the game asks, then abandons
                    ns.Comm:Flush(); sent = {}
                    selQ = 502; C_QuestLog.SetAbandonQuest(); A.noted = A.Noted(); C_QuestLog.AbandonQuest(); A:Abandoned(); ns.Comm:Flush()
                    assert(sent[1] and sent[1]:find("^W|502|"), "abandon not sent: " .. tostring(sent[1]))
                    inLog[502] = 4
                    -- member: from someone else than the leader nothing happens
                    local realFL = T.FromLeader
                    T.FromLeader = function(n) return n == "Bob" end
                    A:OnAbandon("Cara", 502, "Wölfe")
                    assert(inLog[502], "abandoned on a member's word")
                    -- auto: abandoned at once, your selection kept (the default asks)
                    assert(ForeverQoLPanelDB.together.abandonFollow == "ask", "default is not ask")
                    ForeverQoLPanelDB.together.abandonFollow = "auto"
                    selQ = 501
                    A:OnAbandon("Bob", 502, "Wölfe")
                    assert(not inLog[502] and selQ == 501, "not abandoned like the leader")
                    -- in a fight: after it
                    inLog[502] = 4
                    InCombatLockdown = function() return true end
                    A:OnAbandon("Bob", 502, "Wölfe")
                    assert(inLog[502] and A.later[502], "abandoned in a fight")
                    InCombatLockdown = realICL
                    MOCK_fire("PLAYER_REGEN_ENABLED")
                    assert(not inLog[502], "not abandoned after the fight")
                    -- the game would not: the window offers it, its button abandons it
                    inLog[502] = 4
                    C_QuestLog.AbandonQuest = function() end
                    A:OnAbandon("Bob", 502, "Wölfe")
                    MOCK_runTimers()
                    assert(A.win and A.win:IsShown() and #A.queue == 1, "no window when the game would not")
                    C_QuestLog.AbandonQuest = function() if abandonQ then inLog[abandonQ] = nil end; abandonQ = nil end
                    A.win.abandon:GetScript("OnClick")(A.win.abandon)
                    assert(not inLog[502] and not A.win:IsShown(), "window button did not abandon")
                    -- "ask": the window at once; "Keep" leaves it
                    inLog[502] = 4
                    ForeverQoLPanelDB.together.abandonFollow = "ask"
                    A:OnAbandon("Bob", 502, "Wölfe")
                    assert(A.win:IsShown() and inLog[502], "ask: no window")
                    A.win.keep:GetScript("OnClick")(A.win.keep)
                    assert(inLog[502] and not A.win:IsShown(), "keep abandoned it")
                    ForeverQoLPanelDB.together.abandonFollow = "auto"
                    T.FromLeader = realFL
                    C_QuestLog.GetLogIndexForQuestID, C_QuestLog.SetAbandonQuest, C_QuestLog.AbandonQuest, C_QuestLog.GetAbandonQuest = realIdx, realSAQ, realAQ, realGAQ
                    C_QuestLog.SetSelectedQuest, C_QuestLog.GetSelectedQuest = realSel2, realGSel
                end
                T:MoveUp(502)
                T:SyncTracking()
                -- a member gets the order from the leader
                T.Leader = function() return false end
                local realFL = UnitIsGroupLeader
                UnitIsGroupLeader = function() return true end
                T:OnOrder("Bob", "501,502")
                assert(T:ActiveOrdered()[1] == 501, "order from the leader not taken")
                UnitIsGroupLeader = realFL
                T.Leader = function() return true end
                -- off: what the addon tracked is untracked
                ForeverQoLPanelDB.together.trackActive = false
                T:SyncTracking()
                assert(not watchedQ[501] and not watchedQ[502], "tracking stays with the setting off")
                ForeverQoLPanelDB.together.trackActive = true
                st.active[501], st.active[502], st.order = nil, nil, nil
                T.testing, C_QuestLog.GetQuestWatchType, C_QuestLog.AddQuestWatch, C_QuestLog.RemoveQuestWatch, C_SuperTrack = realT, realGWT, realAdd, realRem, realST
            end
            -- the quest log's button: the leader tracks the quest for the group, then takes it out again
            local st = ForeverQoLPanelDB.together.state
            st.active[501], st.hidden[501] = nil, nil
            assert(QM.ButtonState(501) == "track", "log button state: " .. tostring(QM.ButtonState(501)))
            -- Forever's quest details: its buttons are found by what they say ("Share", "Back")
            QuestMapFrame = CreateFrame("Frame"); QuestMapFrame.DetailsFrame = CreateFrame("Frame", nil, QuestMapFrame)
            QuestMapFrame.DetailsFrame.questID = 501
            local function gameButton(text)
                local b = CreateFrame("Button", nil, QuestMapFrame.DetailsFrame)
                b:SetText(text); b.GetObjectType = function() return "Button" end; b.IsVisible = function() return true end
                return b
            end
            local share, back = gameButton("Teilen"), gameButton("Zurück")
            QuestMapFrame.GetChildren = function() return QuestMapFrame.DetailsFrame end
            QuestMapFrame.DetailsFrame.GetChildren = function() return back, share end
            QM.anyOpen = true
            QM:UpdateButtons()
            local qb = QM.buttons.map
            assert(qb and qb:IsShown() and qb.state == "track", "no track button in the quest log")
            local _, rel = qb:GetPoint(1)
            assert(rel == back, "track button not beside the game's Back button")
            qb:GetScript("OnEnter")(qb)
            qb:GetScript("OnClick")(qb)
            assert(st.active[501] and qb.state == "untrack", "track button did not track")
            -- with "Share for the group" beside it: both long, or (narrow) both short - never one cut
            do
                local realCan = QM.CanShare
                QM.CanShare = function() return true end
                QM:UpdateButtons()
                local sb = QM.shareButtons.map
                assert(sb and sb:IsShown() and sb:GetText() == ns.L.QL_SHARE and qb:GetText() == ns.L.QL_UNTRACK, "long labels")
                -- narrow: Back at 100..180, the game's Share centred at 300 -> room 2*300-100-180-8 = 312
                local bl, br, sc = back.GetLeft, back.GetRight, share.GetCenter
                back.GetLeft = function() return 100 end
                back.GetRight = function() return 180 end
                share.GetCenter = function() return 300, 0 end
                QM:UpdateButtons()
                local long = qb:GetText() == ns.L.QL_UNTRACK and sb:GetText() == ns.L.QL_SHARE
                local short = qb:GetText() == ns.L.QL_UNTRACK_SHORT and sb:GetText() == ns.L.QL_SHARE_SHORT
                assert(long or short, "mixed labels: " .. tostring(qb:GetText()) .. " / " .. tostring(sb:GetText()))
                assert(qb:GetWidth() + sb:GetWidth() + 8 <= 312 + 0.5, "buttons wider than the room")
                share.GetCenter = sc
                QM.CanShare = realCan
                back.GetLeft, back.GetRight = bl, br
                QM:UpdateButtons()
            end
            T.Leader = function() return false end
            T.suggested = T.suggested or {}
            assert(QM.ButtonState(502) == "suggest", "suggest state")
            T.Leader = function() return true end
            -- the map: a ring at the group quest's spot
            local realGQOM = C_QuestLog.GetQuestsOnMap
            C_QuestLog.GetQuestsOnMap = function() return { { questID = 501, x = 0.4, y = 0.6 } } end
            WorldMapFrame = CreateFrame("Frame"); WorldMapFrame.ScrollContainer = CreateFrame("ScrollFrame", nil, WorldMapFrame)
            WorldMapFrame.ScrollContainer.Child = CreateFrame("Frame", nil, WorldMapFrame.ScrollContainer)
            WorldMapFrame.GetMapID = function() return 1433 end
            WorldMapFrame.ScrollContainer.Child.GetWidth = function() return 1000 end
            WorldMapFrame.ScrollContainer.Child.GetHeight = function() return 660 end
            WorldMapFrame:Show()
            QM:Tick()
            assert(QM.overlay and QM.overlay:IsShown() and QM.overlay.rings[1] and QM.overlay.rings[1]:IsShown() and QM.overlay.rings[1].id == 501, "no ring on the map")
            ForeverQoLPanelDB.together.mapGlow = false; QM:Tick()
            assert(not QM.overlay:IsShown(), "ring stays with the setting off")
            ForeverQoLPanelDB.together.mapGlow = true
            -- a quest's details open: only that quest's ring (here another quest: none)
            QM.found.map = { share = share }
            QuestMapFrame.DetailsFrame.questID = 502
            QM:UpdateMap()
            assert(not QM.overlay:IsShown(), "rings of other quests while a quest's details are open")
            QuestMapFrame.DetailsFrame.questID = 501
            QM:UpdateMap()
            assert(QM.overlay:IsShown() and QM.overlay.rings[1]:IsShown(), "the shown quest lost its ring")
            -- every look on the map: a new style makes the markers anew
            for _, st in ipairs(QM.STYLES) do
                ForeverQoLPanelDB.together.mapStyle = st
                QM:UpdateMap()
                assert(QM.overlay.style == st and QM.overlay.rings[1].style == st and QM.overlay.rings[1]:IsShown(), "map style " .. st)
            end
            ForeverQoLPanelDB.together.mapStyle = "ring"
            local pick = ns.Options.MapStylePicker({ "together" })
            assert(pick.type == "pictures" and #pick.values == 4 and pick.values[2].live, "map style picker")
            QM.found.map = nil
            WorldMapFrame:Hide(); QM:Tick()
            -- the game's own "Share": the group is told (their addon accepts it), but not twice when we share
            C_QuestLog.GetSelectedQuest = function() return 502 end
            ns.Comm:Flush(); sent = {}
            QM:Pushed(); ns.Comm:Flush()
            assert(sent[1] and sent[1]:find("^U|502|"), "game's share not told: " .. tostring(sent[1]))
            T.sharing = true; QM.told = {}; sent = {}; QM:Pushed(); ns.Comm:Flush(); T.sharing = false
            assert(#sent == 0, "own share told twice")
            -- a full list with a lost piece: nothing taken away, asked again at once
            T.askedOne = {}
            T:OnFullStart("Bob")
            T:OnBundle("Bob", "501:1:1/1")
            T:OnFullEnd("Bob", T.Digest({ [501] = { done = true, prog = "1/1" }, [503] = { prog = "0/5" }, [504] = { prog = "0/1" } }))
            assert(T.members.Bob.quests[503], "incomplete list took quests away")
            ns.Comm:Flush()
            local asked = false
            for _, m in ipairs(sent) do if m == "Y|Bob" then asked = true end end
            assert(asked, "incomplete list not asked again")
            -- complete: what is not in it is gone
            T:OnFullStart("Bob"); T:OnBundle("Bob", "501:1:1/1")
            T:OnFullEnd("Bob", T.Digest({ [501] = { done = true, prog = "1/1" } }))
            assert(not T.members.Bob.quests[503], "complete list kept a gone quest")
            -- older versions: the end without a fingerprint
            T:OnFullStart("Cara"); T:OnFullEnd("Cara", "")
            -- a throttled message is sent again
            local tries = 0
            C_ChatInfo.SendAddonMessage = function() tries = tries + 1; return tries == 1 and 3 or 0 end
            ns.Comm:SendGroup("C", "x"); ns.Comm:Flush()
            assert(ns.Comm.retried and ns.Comm.retried >= 1, "throttled message not sent again")
            -- the queue keeps to the server's budget: a burst, then waits; a newer progress replaces the waiting one,
            -- the group's messages go before enemy sightings
            do
                local out = {}
                C_ChatInfo.SendAddonMessage = function(_, msg) out[#out + 1] = msg; return 0 end
                ns.Comm.tokens, ns.Comm.tokenAt, ns.Comm.slowUntil = 0, nil, nil
                ns.Comm:SendGroup("Q", 501, 0, "1/10")
                assert(#out == 0 and #ns.Comm.queue == 1, "sent beyond the budget")
                ns.Comm:SendTo({ "PARTY" }, "S", "Zeiger", "x")
                ns.Comm:SendGroup("Q", 501, 0, "2/10")
                ns.Comm:SendGroup("Q", 502, 0, "5/8")
                local q = ns.Comm.queue
                assert(#q == 3 and q[1][1] == "Q|501|0|2/10" and q[2][1] == "Q|502|0|5/8" and q[3][1]:find("^S|"), "queue: " .. #q .. " " .. tostring(q[1] and q[1][1]))
                ns.Comm:Flush()
                assert(#out == 3 and out[1] == "Q|501|0|2/10", "flush order")
                ns.Comm.tokens = ns.Comm.BURST
            end
            CMP.frame:Hide()
            C_QuestLog.IsPushableQuest, GetQuestLogPushable, C_QuestLog.SetSelectedQuest, C_QuestLog.GetQuestsOnMap = realIPQ, realGQLP, realSel, realGQOM
            C_QuestLog.GetSelectedQuest = nil
            QuestMapFrame, WorldMapFrame = nil, nil
            st.active[501] = nil
            T.InGroup, T.Roster, T.Leader, T.members, T.mine = realIG, realRoster, realLeader, realMembers, realMine
            C_ChatInfo.SendAddonMessage = realSAM
            IsInGroup = realIsIG
            T.pushCache = {}
        end
        ns.Wizard:Open(true)
        for _ = 1, 30 do ns.Wizard:Go(1) end
        assert(ForeverQoLPanelDB.wizard == ns.VERSION, "wizard not finished")
        -- first start: the short tour (overview, the topics, done), with presets
        ns.Wizard:Open(true)
        assert(#ns.Wizard.pages == #ns.Wizard.SETUP + 1 and ns.Wizard.pages[2].id == "s_look", "setup pages: " .. #ns.Wizard.pages)
        for i = 1, #ns.Wizard.pages do ns.Wizard:Jump(i) end
        ns.Wizard.ApplyPreset("lean")
        assert(ForeverQoLPanelDB.gameplay.questAccept == false and ForeverQoLPanelDB.radar.enabled == false, "lean preset")
        ns.Wizard.ApplyPreset("all")
        assert(ForeverQoLPanelDB.panel.repBar == true and ForeverQoLPanelDB.warnings.flask == true, "all preset")
        ns.Wizard.ApplyPreset("rec")
        assert(ForeverQoLPanelDB.gameplay.questAccept == ns.defaults.gameplay.questAccept and ForeverQoLPanelDB.panel.repBar == ns.defaults.panel.repBar, "recommended preset")
        ns.Wizard:Finish()
        -- an update from far back: at most NEWS_MAX pages, the important ones first
        ForeverQoLPanelDB.wizard = "0.1.0"; ns.Wizard:Open(false)
        assert(#ns.Wizard.pages == ns.Wizard.NEWS_MAX + 1 and ns.Wizard.more > 0, "update pages: " .. #ns.Wizard.pages)
        assert(ns.Wizard.pages[2].id == "rolls" and ns.Wizard.pages[3].id == "rename" and ns.Wizard.pages[4].id == "procs", "important first: " .. ns.Wizard.pages[2].id)
        for i = 1, #ns.Wizard.pages do ns.Wizard:Jump(i) end
        -- Lua errors: another addon keeping the error handler to itself is noticed (the options say so in red)
        do
            local keepGet = geterrorhandler
            geterrorhandler = function() return ns.Errors.handler end
            assert(ns.Errors.Active(), "our error handler not seen as ours")
            geterrorhandler = function() return function() end end
            assert(not ns.Errors.Active(), "another addon's error handler not noticed")
            geterrorhandler = keepGet
        end
        -- a blocked action keeps the calls that led there and names what an addon touched
        do
            local E = ns.Errors
            local keep = { issecurevariable, debugstack, ContainerFrame1 }
            debugstack = function() return "[C]: in function 'UseContainerItem'" end
            ContainerFrame1 = { Items = { { bagID = 0 } } }
            issecurevariable = function(t, key)
                if key == "bagID" then return false, "SomeAddon" end
                return true
            end
            local text = E.BlockedDetails("ForeverQoLPanel")
            assert(E.SourceOf(text) == "ForeverQoLPanel", "blocked action: source lost")
            assert(text:find("ContainerFrame1 1.bagID < SomeAddon", 1, true), "blocked action: touched value missing: " .. text)
            assert(text:find("UseContainerItem", 1, true), "blocked action: call stack missing")
            assert(not text:find("StaticPopup", 1, true), "blocked action: secure value listed")
            issecurevariable, debugstack = nil, nil
            assert(E.BlockedDetails("X") == "Interface/AddOns/X/\\nin combat: no", "blocked action without the client's functions")
            issecurevariable, debugstack, ContainerFrame1 = keep[1], keep[2], keep[3]
        end
        -- fishing: the game's settings change while fishing and go back exactly afterwards; the catch is looted
        do
            local Fi = ns.Fishing
            local cv = { Sound_SFXVolume = "0.4", Sound_MusicVolume = "0.7", Sound_AmbienceVolume = "0.5", Sound_EnableSFX = "1",
                Sound_EnableAllSound = "1", Sound_EnableSoundWhenGameIsInBG = "0", UnitNameNPC = "1",
                SoftTargetInteract = "1", SoftTargetInteractArc = "0", SoftTargetInteractRange = "10" }
            local keep = { GetCVar, SetCVar, GetBindingKey, InCombatLockdown, IsFishingLoot, GetNumLootItems, LootSlot, GetCVarBool }
            GetCVar = function(k) return cv[k] end
            SetCVar = function(k, v) cv[k] = v end
            GetBindingKey = function(b) if b == Fi.BINDING then return "F" end end
            InCombatLockdown = function() return false end
            Fi.active = false; ns.db.fishing.saved = nil
            Fi:Begin()
            assert(cv.Sound_MusicVolume == "0" and cv.Sound_SFXVolume == "1" and cv.UnitNameNPC == "0" and cv.SoftTargetInteract == "3",
                "fishing: settings not changed")
            Fi:End()
            assert(cv.Sound_MusicVolume == "0.7" and cv.Sound_SFXVolume == "0.4" and cv.UnitNameNPC == "1" and cv.SoftTargetInteract == "1"
                and ns.db.fishing.saved == nil, "fishing: settings not back")
            -- in combat the protected nameplate setting waits for its end
            cv.nameplateShowFriendlyNPCs = "1"
            Fi:Begin()
            InCombatLockdown = function() return true end
            Fi:End()
            assert(cv.nameplateShowFriendlyNPCs == "0" and ns.db.fishing.saved.nameplateShowFriendlyNPCs == "1", "fishing: protected restored in combat")
            InCombatLockdown = function() return false end
            Fi:Restore()
            assert(cv.nameplateShowFriendlyNPCs == "1", "fishing: protected not back after combat")
            -- the catch
            local looted = 0
            IsFishingLoot = function() return true end
            GetNumLootItems = function() return 2 end
            LootSlot = function() looted = looted + 1 end
            GetCVarBool = function() return false end
            Fi:Loot()
            assert(looted == 2, "fishing: catch not looted")
            GetCVar, SetCVar, GetBindingKey, InCombatLockdown, IsFishingLoot, GetNumLootItems, LootSlot, GetCVarBool = unpack(keep)
        end
        ns.Wizard:OpenNews(); assert(ns.Wizard.pages[2].id == "pawnup", "news: the window for better gear")
        ns.Wizard:Jump(2)
        ForeverQoLPanelDB.wizard = "2.2.0"; ns.Wizard:Open(false)
        do
            local ids = {}
            for i = 2, #ns.Wizard.pages do ids[#ids + 1] = ns.Wizard.pages[i].id end
            assert(table.concat(ids, " ") == "pawnup lootgone sessiontime petlevel movelist npcast", "news pages: " .. table.concat(ids, " "))
        end
        -- a news page whose feature has a preview shows it beside the window; one without hides it
        do
            local Wz = ns.Wizard
            Wz:Jump(7); assert(Wz.pages[7].id == "npcast")
            local pp = Wz.frame.previewPanel
            assert(pp and pp:IsShown() and pp.specs[1].type == "nppreview", "news: no preview beside the nameplates page")
            Wz:Jump(6)
            assert(not pp:IsShown(), "news: a preview beside the Edit Mode page")
            Wz:Jump(1)
        end
        ns.Wizard:Jump(2); ns.Wizard:Jump(3); ns.Wizard:Jump(4)
        -- the pages of 1.8.7 (seen coming from 1.8.6)
        ns.Wizard.NEWS_MAX = 50
        ForeverQoLPanelDB.wizard = "1.8.6"; ns.Wizard:Open(false)
        ns.Wizard.NEWS_MAX = 8
        -- the place is chosen by two screenshots; the page's text stands in a card as paragraphs and list points
        local placeAt
        for i, pg in ipairs(ns.Wizard.pages) do if pg.id == "togetherplace" then placeAt = i end end
        ns.Wizard:Jump(placeAt)
        local pics = ns.Wizard.frame.pool.picture
        assert(pics and pics.n == 2, "place pictures: " .. tostring(pics and pics.n))
        local was = ForeverQoLPanelDB.together.place
        local other = was == "tracker" and pics[1] or pics[2]
        other:GetScript("OnClick")(other)
        assert(ForeverQoLPanelDB.together.place ~= was, "picture click did not choose the place")
        ForeverQoLPanelDB.together.place = was; ns.Together:Changed()
        local pr = ns.Wizard.Prose("Intro\\n* one\\n* two\\nEnd")
        assert(#pr.paras == 4 and pr.paras[2].bullet and not pr.paras[4].bullet and pr.paras[3].text == "two", "prose parse")
        assert(ns.Wizard.frame.pool.para and ns.Wizard.frame.pool.para.n >= 4, "page text not as paragraphs")
        ns.Wizard.frame.tiles[1]:GetScript("OnClick")(ns.Wizard.frame.tiles[1])
        ns.Wizard:Finish()
        SlashCmdList.FOREVERQOLPANEL("reset")
        SlashCmdList.FOREVERQOLPANEL("")
    """)
    # loot rolls: chat lines, a made-up roll from start to finish, the card, the preview, the book
    lua.execute("""
        local R, F, B = ns.Rolls, ns.RollFrames, ns.RollBook
        do
            -- the preview window is as wide as the roll window with its list beside it
            local ro = ForeverQoLPanelDB.rolls
            local keepOpens = ro.opens
            ro.opens = "right"
            assert(F.PreviewWidth() >= F.W * (ro.scale or 1) + F.LIST_W * (ro.listScale or 1), "preview narrower than window and list")
            ro.opens = "below"
            assert(F.PreviewWidth() < F.W * (ro.scale or 1) + F.LIST_W * (ro.listScale or 1), "preview too wide for a list below")
            ro.opens = keepOpens
            assert(F.ShortName("Allería Aryona") == "Allería" and F.ShortName("Mira") == "Mira", "short names")
        end
        -- upgrades of others: their gear by inspecting, one at a time; an unanswered inspect does not stall the queue
        do
            local keep = { UnitName, UnitGUID, GetNumGroupMembers, CanInspect, NotifyInspect, GetTime, UnitClass }
            local now = 100
            GetTime = function() return now end
            UnitName = function(u) return ({ player = "Aerilyn", party1 = "Mira", party2 = "Brakka" })[u] end
            UnitGUID = function(u) return ({ party1 = "G1", party2 = "G2" })[u] end
            GetNumGroupMembers = function() return 3 end
            CanInspect = function() return true end
            local asked = {}
            NotifyInspect = function(u) asked[#asked + 1] = u end
            ForeverQoLPanelDB.rolls.upgrades = true
            -- without Pawn: nothing shown, nobody inspected
            assert(F.UpgradeOf({ link = "item:1" }, { name = "Mira-Realm", class = "MAGE" }) == nil, "% without Pawn")
            F:InspectNext(); assert(#asked == 0, "inspected without Pawn")
            local keepAv = ns.Upgrade.Available
            ns.Upgrade.Available = function() return true end
            local d = { link = "|cff0070dd|Hitem:6448::::::::|h[Tunic]|h|r", players = {} }
            local keepEq = ns.Upgrade.Ratable
            ns.Upgrade.Ratable = function() return true end
            assert(F.UpgradeOf(d, { name = "Mira-Realm", class = "MAGE" }) == "wait", "no wait shown while gear is read")
            ns.Upgrade.Ratable = function() return false end
            assert(F.UpgradeOf(d, { name = "Mira-Realm", class = "MAGE" }) == nil, "wait shown for a pattern")
            ns.Upgrade.Ratable = keepEq
            F.UpgradeOf(d, { name = "Mira-Realm", class = "MAGE" })
            F.UpgradeOf(d, { name = "Brakka Steinfaust", guid = "G2", class = "WARRIOR" })   -- surname: found by GUID
            F:InspectNext()
            assert(#asked == 1, "no inspect asked (realm in the name?)")
            now = now + 10                      -- no answer: the next one is asked
            F:InspectNext()
            assert(#asked == 2 and asked[1] ~= asked[2], "inspect queue stalled after no answer")
            -- a member puts something on: their gear is read again
            F.gear.G1, F.talents.G1 = { [5] = "x" }, { 1, 0, 0 }
            F:Forget("party1")
            assert(F.gear.G1 == nil and F.talents.G1 == nil, "gear kept after a member changed it")
            -- the game may keep a unit's GUID hidden: never compared, never used as a key (2.4.3 threw here)
            do
                local S = setmetatable({}, { __eq = function() error("hidden GUID compared") end })
                MOCK_secret[S] = true
                local plainGUID = UnitGUID
                UnitGUID = function() return S end
                setmetatable(F.gear, { __index = function(_, k) assert(k ~= nil and not MOCK_secret[k], "hidden GUID as a key") end })
                F.gear.G2 = { [5] = "y" }
                F:Forget("target"); F:Forget("party1"); F:Forget(S)
                F:InspectReady(S)
                now = now + 10
                F:InspectNext()
                assert(F.gear.G2, "gear forgotten for a hidden GUID")
                assert(F.UpgradeOf({ link = d.link }, { name = "Mira-Realm", class = "MAGE" }) == nil, "rated with a hidden GUID")
                setmetatable(F.gear, nil)
                F.gear.G2 = nil
                UnitGUID = plainGUID
                MOCK_secret[S] = nil
            end
            UnitName, UnitGUID, GetNumGroupMembers, CanInspect, NotifyInspect, GetTime, UnitClass = unpack(keep)
            ns.Upgrade.Available = keepAv
            now = 100
        end
        -- the game's own roll window is unseen and lets clicks through while ours are on, but stays open: closed early,
        -- its roll stays in the game's container, which then grows over the screen and takes the clicks (up to 2.4.1)
        do
            local function part(name)
                local f = CreateFrame("Frame", name, UIParent)
                f.mouse, f.alpha = true, 1
                f.EnableMouse = function(self, on) self.mouse = on end
                f.SetAlpha = function(self, a) self.alpha = a end
                f.HookScript = function(self, ev, fn) self.scripts[ev] = fn end
                return f
            end
            local box, g = part("GroupLootContainer"), part("GroupLootFrame1")
            GroupLootContainer, GroupLootFrame1 = box, g
            g.IconFrame, g.LootButtonContainer = part(), { LootButtons = { part(), part() } }
            g:Hide()
            -- the game's own bookkeeping: a roll goes into the container, and out of it only from an open window
            local held = {}
            local function start(id)
                if g:IsShown() then return end
                g.rollID = id; held[#held + 1] = id
                g:Show(); if g.scripts.OnShow then g.scripts.OnShow(g) end
            end
            local function stop(id)
                if g:IsShown() and g.rollID == id then g:Hide(); table.remove(held) end
            end
            F.took = nil; F:TakeOver(false)
            assert(g.mouse and box.mouse and g.alpha == 1, "game's roll windows touched with ours off")
            F:TakeOver(true)
            for id = 1, 5 do
                g.alpha = 1
                start(id)
                assert(g.alpha == 0 and not g.mouse and not g.IconFrame.mouse and not g.LootButtonContainer.LootButtons[2].mouse,
                    "the game's roll window shows or takes clicks beside ours")
                stop(id)
                assert(#held == 0, "a roll stays in the game's container")
            end
            assert(not box.mouse, "the game's roll container takes clicks")
            start(6)
            F:TakeOver(false)
            assert(g:IsShown() and g.alpha == 1 and g.mouse and g.IconFrame.mouse and box.mouse, "the game's roll window not back with ours off")
            stop(6)
            F:TakeOver(true); GroupLootFrame1, GroupLootContainer = nil, nil
        end
        local link = "|cff0070dd|Hitem:6448::::::::|h[Tunic]|h|r"
        local said = R.ReadChat("Need Roll - 54 for " .. link .. " by Brakka")
        assert(said and said.kind == "need" and said.who == "Brakka" and said.roll == 54, "need roll line")
        said = R.ReadChat("Mira won: " .. link)
        assert(said and said.kind == "won" and said.who == "Mira", "won line")
        assert(R.IsSpam("Brakka has selected Greed for: " .. link) and not R.IsSpam("Mira won: " .. link), "spam filter")
        assert(R.ReadChat("You passed on: " .. link).mine, "your own pass")
        -- a made-up roll: pick, the others pick, rolls, winner, then it stays its time and fades
        math.randomseed(7)
        local t = 100; local realGT = GetTime; GetTime = function() return t end
        R:Test(5, 1)
        local d = R.drops[#R.drops]
        assert(d.demo and #d.players == 5, "test roll players")
        local c = F.byDrop[d]
        assert(c and c.win:IsShown() and c.buttons.need:IsShown(), "test roll window with buttons")
        F.Pick(c, "greed")
        assert(R.MyPick(d) == "greed", "your pick")
        for i = 1, 40 do t = t + 0.25; F:Tick(0.25) end
        assert(d.done and (d.winner or d.allPassed), "test roll finished")
        assert(F.Summary(d):find(d.winner and d.winner.name or ns.L.ROLL_ALL_PASSED, 1, true), "summary names the winner")
        -- shrink: only the line once picked
        ForeverQoLPanelDB.rolls.picked = "shrink"
        assert(not F.WindowShown(d), "shrinks to its line")
        ForeverQoLPanelDB.rolls.picked = "keep"
        assert(F.WindowShown(d), "window stays")
        ForeverQoLPanelDB.rolls.picked = "shrink"
        -- the rows open on "always"
        ForeverQoLPanelDB.rolls.details = "always"
        for i = 1, 10 do F:Tick(0.1) end
        assert(c.box:IsShown() and c.box.rows[1]:IsShown(), "rows open")
        ForeverQoLPanelDB.rolls.details = "hover"
        -- after its time it goes
        t = t + 30
        for i = 1, 10 do t = t + 0.2; F:Tick(0.2) end
        assert(d.gone and not F.byDrop[d], "finished roll gone after its time")
        -- show last rolls brings it back
        F:ShowLast()
        assert(F.byDrop[d], "last rolls back")
        R:EndTest()
        assert(#R.recent >= 1 and #R.Log() == 0, "test rolls stay out of the book")
        -- several items, forty players
        R:Test(40, 4)
        assert(#R.drops >= 4, "four at once")
        local pd = F.PreviewDrop(0.5)
        assert(pd.samplePrice and pd.upg.Brakka == "wait" and F.PreviewDrop(5).upg.Brakka == -27, "preview: with a price and %")
        assert(R.drops[1].upg and next(R.drops[1].upg), "demo rolls carry sample upgrades")
        assert(F.PriceText("x", 4250), "sample price text")
        -- an open list below makes the next card move down instead of covering it (stack growing downward)
        do
            local o = ForeverQoLPanelDB.rolls
            local keepD, keepO, keepUp = o.details, o.opens, F.up
            o.details, o.opens, F.up = "always", "below", false
            for _ = 1, 120 do F:Tick(0.05) end
            local order = {}
            for _, c in pairs(F.byDrop) do order[#order + 1] = c end
            table.sort(order, function(x, y) return x.y < y.y end)
            local a, b = order[1], order[2]
            assert(a and b and (a.roomBelow or 0) > 0, "no open list in the test")
            assert(b.y >= a.y + (a.roomBelow or 0), "the next card sits under an open list")
            -- a list beside a card folded to its line hangs down: the next card makes room for it as well
            o.opens = "right"
            for _ = 1, 120 do F:Tick(0.05) end
            for _, c in pairs(F.byDrop) do
                local open = c.box:IsShown() and select(2, c.box:GetSize()) * (o.listScale or 1) or 0
                assert((c.roomBelow or 0) >= open - (select(2, c:GetSize()) + 1) - 0.01, "a list beside hangs over the next card")
            end
            -- folded to its line, a list on the right stays at the window's right edge (not the narrower line's)
            for _, c in pairs(F.byDrop) do
                if c.box:IsShown() and not c.win:IsShown() then
                    local _, rel, _, x = c.box:GetPoint(1)
                    assert(rel == c and math.abs(x * (o.listScale or 1) - (c.anim.slide * 40 + F.W * (o.scale or 1) + 4)) < 0.5,
                        "the list moves left once the window folds")
                end
            end
            o.details, o.opens, F.up = keepD, keepO, keepUp
        end
        R:TestHurry()
        for _ = 1, 80 do F:Tick(0.05) end
        local anyDone = false
        for _, d in ipairs(R.drops) do if d.demo and d.done then anyDone = true end end
        assert(anyDone, "hurry: the demo rolls finish")
        R:EndTest()
        GetTime = realGT
        -- the book: groups by boss, a click opens an item, the search filters
        local log = R.SampleLog()
        local lines = B.Lines(log, "")
        assert(lines[1].kind == "boss" and lines[2].kind == "item", "book groups by boss")
        B.opened[lines[2].e] = true
        local open = B.Lines(log, "")
        assert(open[3].kind == "pick", "book item opens")
        assert(#B.Lines(log, "zzzz") == 0, "book search")
        B:Toggle(); B:Toggle()
        -- a real winner counted for the run
        local real = R.NewDrop(link); real.rollID = 9
        R:ApplyChat("need", "Brakka", link, 77)
        R:ApplyChat("won", "Brakka", link)
        assert(real.done and R.WinsBefore(nil, "Brakka") == 1 and #R.Log() == 1, "real win in the run and the book")
        -- the options page and its preview
        ns.Options:OpenPage("SEC_ROLLS")
        local pv = ns.Options.frame.previewPanel.pool.rollpreview
        assert(pv and pv[1] and pv[1]:IsShown(), "roll preview")
        pv[1].t = 0
        pv[1].scripts.OnUpdate(pv[1], 7.5)
        assert(pv[1].state.winner == "Brakka", "preview scene: winner at 7.5 s")
        assert(ns.Options.PAGES[ns.Options.index].group == "NAV_LOOT", "rolls in the loot section")
        ForeverQoLPanel_Rolls("lists"); ForeverQoLPanel_Rolls("lists")
    """)
    # new spells: two characters with the same first name (the game answers "" for the realm) keep lists of their own
    lua.execute("""
        local keep = { UnitGUID, GetRealmName, C_SpellBook, Enum, ns.ActionBar.Handle, C_Spell, InCombatLockdown }
        local guid, book, got = "Player-1-A", { 100, 101, 102 }, {}
        UnitGUID = function() return guid end
        GetRealmName = function() return "" end
        InCombatLockdown = function() return false end
        Enum = setmetatable({ SpellBookSpellBank = { Player = 0 }, SpellBookItemType = { Spell = 1 } }, { __index = keep[4] })
        C_SpellBook = { GetNumSpellBookSkillLines = function() return 1 end,
            GetSpellBookSkillLineInfo = function() return { itemIndexOffset = 0, numSpellBookItems = #book } end,
            GetSpellBookItemInfo = function(i) return { itemType = 1, spellID = book[i] } end }
        ns.ActionBar.Handle = function(_, id) got[#got + 1] = id end
        ns.ActionBar:Scan()                              -- the high character: knows all three
        guid, book = "Player-1-B", { 100 }
        ns.ActionBar:Scan()                              -- the low one of the same name: its first run
        assert(#got == 0, "nothing new on a first run")
        book = { 100, 101 }
        ns.ActionBar:Scan()
        assert(#got == 1 and got[1] == 101, "a spell the other one knows is still new here")
        local a = ns.Session()
        guid = "Player-1-A"
        assert(ns.Session() ~= a, "sessions apart")
        for _, k in ipairs({ "Player-1-A", "Player-1-B" }) do
            ForeverQoLPanelDB.actionbar.seen[k], ForeverQoLPanelDB.session[k] = nil, nil
        end
        UnitGUID, GetRealmName, C_SpellBook, Enum, ns.ActionBar.Handle, C_Spell, InCombatLockdown = unpack(keep, 1, 7)
    """)
    # wealth: points over time, the chart's steps, picking characters, the page; the realm's gold tooltip has the session
    lua.execute("""
        local Wl = ns.Wealth
        local now = time()
        local key = Wl.Key("Realm", "Alliance", "Alt")
        Wl.Add(key, "Realm", "Alliance", "Alt", 10000, now - 5 * 86400)
        Wl.Add(key, "Realm", "Alliance", "Alt", 50000, now - 2 * 86400)
        local t0 = math.floor((now - 3600) / 600) * 600
        Wl.Add(key, "Realm", "Alliance", "Alt", 30000, t0 + 10)
        Wl.Add(key, "Realm", "Alliance", "Alt", 31000, t0 + 300)   -- in the same ten minutes: moves the last point
        local pts = ForeverQoLPanelDB.wealth[key].pts
        assert(#pts == 6 and pts[6] == 31000, "points: " .. #pts)
        assert(Wl.At(pts, now - 3 * 86400) == 10000 and Wl.At(pts, now) == 31000 and Wl.At(pts, now - 9 * 86400) == nil, "gold at a time")
        local days = Wl.Series({ key }, "day", now)
        assert(#days == 30 and days[30].value == 31000 and not days[1].known, "days")
        local sum = 0
        for _, d in ipairs(days) do sum = sum + (d.change or 0) end
        assert(sum == 21000, "changes add up: " .. sum)
        for _, u in ipairs({ "hour", "week", "month" }) do assert(#Wl.Series({ key }, u, now) == Wl.UNITS[u], u) end
        -- unpicked characters are left out
        ForeverQoLPanelDB.wealthOff = { [key] = true }
        for _, k in ipairs(Wl.Picked()) do assert(k ~= key, "unpicked") end
        ForeverQoLPanelDB.wealthOff = nil
        Wl.Thin(now + 400 * 86400)
        assert(#ForeverQoLPanelDB.wealth[key].pts <= 6, "thinned")
        ns.Options:OpenPage("SEC_WEALTH")
        assert(ns.Options.PAGES[ns.Options.index].group == "NAV_GENERAL", "wealth under general")
        for _, kind in ipairs({ "bars", "line" }) do
            ForeverQoLPanelDB.wealthChart = kind
            for _, u in ipairs({ "hour", "day", "week", "month" }) do ForeverQoLPanelDB.wealthUnit = u; ns.Options:Render(true) end
        end
        ForeverQoLPanelDB.wealthChart = nil
        assert(days[30].parts[key] == 31000, "a character's part of the sum")
        -- two of a class: two colours
        local cols = Wl.Colors({ { key = "a", e = { class = "MAGE" } }, { key = "b", e = { class = "MAGE" } } })
        assert(cols.a[1] ~= cols.b[1] or cols.a[2] ~= cols.b[2], "a colour per character")
        -- the realm's gold tooltip: also this session
        local lines = {}
        local tt = { AddLine = function(_, t) lines[#lines + 1] = tostring(t) end, AddDoubleLine = function(_, a) lines[#lines + 1] = tostring(a) end }
        ns.Elements.defs.gold.tip(tt)
        local has
        for _, l in ipairs(lines) do if l == ns.L.EARNED then has = true end end
        assert(has, "session in the realm's gold tooltip")
        -- a left-click on either gold element opens the wealth page
        for _, k in ipairs({ "gold", "session" }) do
            ns.Options:OpenPage("SEC_GENERAL")
            ns.Elements.defs[k].click(UIParent, "LeftButton")
            assert(ns.Options.PAGES[ns.Options.index].title == "SEC_WEALTH", k .. " click opens wealth")
        end
        ForeverQoLPanelDB.wealth[key] = nil
        -- a new character: gold that comes in right after the first point keeps that point, and today shows the change
        local nk = Wl.Key("Realm", "Alliance", "New")
        local t1 = math.floor(now / 600) * 600
        Wl.Add(nk, "Realm", "Alliance", "New", 20000, t1)
        Wl.Add(nk, "Realm", "Alliance", "New", 25000, t1 + 60)
        assert(#ForeverQoLPanelDB.wealth[nk].pts == 4, "first point kept")
        local today = Wl.Series({ nk }, "day", t1 + 120)
        assert(today[#today].change == 5000, "today's change: " .. tostring(today[#today].change))
        ForeverQoLPanelDB.wealth[nk] = nil
    """)
    dock = lua.globals().ForeverQoLPanelDock
    assert dock.width and dock.width > 300, dock.width
    assert ns.XP.cachedQuestXP == 3700, ns.XP.cachedQuestXP
    # every element renders its text and tooltip
    for key in lua.eval("function(ns) local t = {} for k in pairs(ns.Elements.defs) do t[#t+1] = k end return t end")(ns).values():
        lua.eval("function(ns, k) local d = ns.Elements.defs[k]; d.text(); if d.tip then d.tip(GameTooltip) end end")(ns, key)
    ns.XP.ShowTooltip(ns.XP)
    lua.eval("""function(ns)
    -- the XP tooltip: when the session began and how long it has lasted
    do
        local s, tt, realDouble = ns.Session(), GameTooltip, GameTooltip.AddDoubleLine
        local realBegan, realLevelStart, realLevelXP, realMax = s.began, s.levelStart, s.levelXP, GetMaxPlayerLevel
        local function tip()
            local got = {}
            tt.AddDoubleLine = function(_, a, b) got[a] = b end
            ns.XP:ShowTooltip()
            tt.AddDoubleLine = realDouble
            return got[ns.L.SESSION_BEGAN], got[ns.L.SESSION_LASTED]
        end
        assert(s.began, "a session knows its beginning")
        s.began = time() - 3 * 86400 - 3900
        local b, l = tip()
        assert(b == date("%d.%m. %H:%M", s.began) and l == string.format(ns.L.DURATION_HM, 73, 5), "session time: " .. tostring(b) .. " / " .. tostring(l))
        s.began = time()
        b, l = tip()
        assert(b == date("%H:%M", s.began) and l == string.format(ns.L.DURATION_M, 1), "session just begun: " .. tostring(b) .. " / " .. tostring(l))
        MOCK_fire("PLAYER_LEVEL_UP")
        s.began = time() - 7200
        MOCK_fire("PLAYER_LEVEL_UP")
        MOCK_fire("PLAYER_ENTERING_WORLD", false, true)
        assert(time() - s.began >= 7200, "a level up or /reload began a new session")
        -- XP per hour counts the whole session: a level up must not empty it (it did up to 2.4.5)
        local realXP = s.xp
        s.xp, s.began = 5000, time() - 7200
        MOCK_fire("PLAYER_LEVEL_UP")
        local ph = ns.XP.PerHour()
        assert(ph and math.abs(ph - 2500) < 5 and ns.XP.TimeToLevel(), "XP per hour after a level up: " .. tostring(ph))
        s.began, s.levelXP, s.levelStart = nil, 1000, time() - 3600
        ph = ns.XP.PerHour()
        assert(ph and math.abs(ph - 1000) < 5, "XP per hour of a session from an older version: " .. tostring(ph))
        s.xp, s.began = realXP, time()
        GetMaxPlayerLevel = function() return 1 end
        assert(tip(), "session time at the maximum level")
        GetMaxPlayerLevel = realMax
        s.began = nil
        assert(tip() == nil, "a session from an older version has no beginning")
        s.began, s.levelStart, s.levelXP = realBegan, realLevelStart, realLevelXP
    end
    end""")(ns)
    ns.XP.Describe(ns.XP)
    errors = lua.eval("function() return #ForeverQoLPanelDB.debug.errors end")()
    assert errors == 0, lua.eval("function() return ForeverQoLPanelDB.debug.errors[1] end")()
    assert ns.Minimap.List(ns.Minimap)[1].name == "Readycheck"
    names = lua.eval("function(ns) local t = {} for _, e in ipairs(ns.Minimap.entries) do t[#t+1] = e.name end return table.concat(t, '|') end")(ns)
    assert names == "Baganator|Darkmoon Arcade|Good Range|LFG Forever", names
    print(f"smoke ok: panel width {dock.width}, quest XP {ns.XP.cachedQuestXP}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
