### Readycheck 2.0.0 – New name, proc alerts, a short setup tour, quest comparison, the group's quests on the map

Forever QoL Panel is now called **Readycheck – Quality of Life Tools**. Your settings, positions and characters stay as they are, and /fqp keeps working.

#### New
- **Proc alerts for every class:** Clearcasting, Shadow Trance, Fingers of Frost, Wake of Fire, Revelation (the weapon enchant, for every spellcasting class) and more glow around your character with the game's own proc art, in combat too. Overpower, Revenge, Riposte, Counterattack and Mongoose Bite light up for their short window after a dodge or parry. Each proc can be switched off and placed (both sides, left, right, above, below); size, opacity, pulse, countdown, sound (new: "Power-up", CC0 from freesound; played by the game itself, so in combat too) and hiding the game's own proc pictures are in Notices › Proc alerts
- **Maelstrom Weapon for shamans:** the picture builds up with every stack and pulses when full, with its time left in the middle (or the number of stacks, or nothing), its sound only once it is full (in combat told by Lightning Bolt turning instant), an option to show it only from a number of stacks on, and Lightning Bolt / Chain Lightning glowing on your action bars at 5 stacks, all in combat too
- **Proc alerts set up as tiles:** one tile per proc with its picture – a click switches it on or off, the button below picks where it shows; look (now with font, size, outline, colour and opacity of the numbers on the pictures), sound and the game's own proc pictures each have a tab, and the button to try them out sits in the page's header, always in view
- **A short setup tour:** the first start now shows six topics (look, levelling, loot and gold, combat, reminders, together) with the settings most worth a look, and lets you start from a preset: lean, recommended or everything on. /fqp setup opens it again
- **Update window with the important news first,** with screenshots; long gaps between versions show the most important pages and mark the rest as new in the options
- **Ignore loot:** items on a list (by name, item ID or shift-click in the bags) are left on the corpse with auto loot – or picked up and deleted with a click in a small window that offers it (option, with a warning; the game allows deleting only on a click). A button on the backpack (the game's bags and Baganator) opens the list
- **Who may loot a dead enemy:** below its tooltip – you in green, or in red who may instead (known from members using the addon)
- **Website link:** at the bottom of the options beside the version, www.readycheck.org – a click shows the link to copy
- **Quest items in the group's window:** a quest that needs an item used shows it left of its title, framed like the panel's items – a click uses it (with count and cooldown)
- **Quests shared at once:** a quest you accept in a group goes to the group right away (if it can be shared); quests shared to you are not passed on
- **"Share for the group" in the quest details:** next to "Track for the group"; members with the addon accept the quest at once
- **Options start page for your class:** the options open on a page with the settings that matter most for the class you play and buttons that jump to its pages and tabs
- **Screenshots in the options:** the panel, the XP ring, the enemy radar, the group window, turned-in quests and the move mode are shown where they are set up
- **Colour scheme "Readycheck":** one setting (General) colours the panel, its windows and the options in the night blue and gold of the new logo; "Forever" keeps the bronze look
- **Options in the panel's look:** the options and the setup wizard now wear the panel's frame, with the new emblem, calmer cards and buttons in the colour scheme
- **Quest comparison:** a new window shows at one glance who in the group has which quest, with progress, "Done", "Turned in", or a red cross when it is missing. Quests someone lacks come first, grouped by zone. A click on a row shares your quest with everyone who lacks it. Open it from the group window's title bar, the panel element's menu or with /fqp compare
- **The group's quests on the map:** the quests in the group window get a golden marker on the world map (only the shown quest while its details are open; option "Highlight the group's quests on the map"). Four looks to choose from, each shown live in the options: pulsing ring, waves, a bobbing arrow or subtle
- **"Track for the group" in the quest log:** in the quest details the group leader puts a quest into the group window (and takes it out again with "Stop group tracking"); everyone else suggests it (option in the Questing together settings)
- **The group's quests tracked in the game:** they are set to "Track quest", and the top one becomes the game's focused quest, which shows its way. The group leader orders the quests with an arrow in the group window (option "Track the group's quests in the game")
- **Sharing with the quest log's own button:** the others' addon now accepts the quest for them, just like sharing from the panel
- **Warnings in the panel:** a new "Warnings" element shows its icon, and a red count while something is missing. A list opens below it with each warning and its icon: food, flask, buffs, ammunition, sleeping bag and more. A click closes the list until the next new warning. Under Warnings › Behaviour you choose whether warnings appear in the middle of the screen (as before), in the panel or in both places, and whether the list opens by itself

#### Fixed
- The XP bar options show the picture of the ring around the minimap only while the ring is chosen
- Panel elements sorted better in the options: Warnings and Questing together are now under "Character and progress"
- The ignored-loot button on the game's backpack could be hidden behind the bag's contents
- The proc sound at full Maelstrom Weapon (5 stacks) did not play in combat
- Tabs in the options no longer change their size when chosen
- Proc pictures no longer glaring: drawn over the scene instead of added to it (bright ground no longer turns white); their numbers always on top
- Proc pictures no longer flicker when the game hides aura data for a moment in a fight
- Questing together: quests under a folded zone header in the quest log no longer show as missing (and their progress comes through)
- Questing together: only the leader's quests are the group's – none left over from an earlier group, none made active by single members
- Ignored loot: Shift while looting loots by hand again (the auto loot key is taken over too while ignoring)
- The arrow that moves a quest up in the group window is now a clear arrow in the colour of the cross beside it
- The "Questing together" and "Enemy radar" options are tidier and look alike: four tabs each, the explanation only on the first tab, smaller screenshots; the enemy radar's "Try it" moved from its own tab to a button in the page's header, always in view
- "Better gear" no longer offers mail (hunters, shamans) or plate (warriors, paladins) at level 40 before you have learned it from your class trainer
- "Wanted" quests that the quest log can share are no longer listed as not shareable
- Group sync: messages the server dropped for sending too fast are sent again, and an incomplete quest list no longer makes a member's quests show as "missing" (the list is asked for again right away)
- Errors "Auras cannot be accessed when secret while tainted" (objective tracker, Edit Mode): hiding the target's cast bar no longer runs the game's own code
- Blocked map pins ("SetPassThroughButtons") after opening the options from the game's settings or a quest from the group window: the addon no longer opens or closes the game's windows itself

Ideas, wishes or bugs? Let us know on CurseForge or GitHub.
