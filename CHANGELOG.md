### Readycheck 2.2.0 – Combo points and threat on nameplates, druid mana in forms

#### New
- **Combo points on nameplates:** rogues, and druids in Cat Form, see their combo points at the target's health bar, in a look of the game's own art: combo bar, classic, sapphire, jade, arcane, golden runes or prism. This works in combat too, where the game hides the number from addons. After a target switch, the enemy that still holds your points shows them in a fainter row (can be switched off)
- **Druid mana in Cat and Bear Form:** the player frame takes the game's own art with a third bar, and your mana stays in sight there. The bar turns grey while your mana is short of a shift into Cat or Bear Form (colour of your choice), and a thin line marks what the shift costs. Both work in combat too
- **Threat on nameplates:** your threat on every enemy as a percentage, in a box in the look of the plate's level box. 100% is where you pull the enemy (or the raw number). Its rim takes the game's threat colour, reversed for tanks; the box fills as threat rises and pulses from a threshold you choose. Also in combat, where the game hides threat values from addons. Optionally the health bar takes a colour of your choice while the enemy is on you: one for non-tanks (a warning), one for tanks
- **Lua errors:** every Lua error is caught, from this addon and from any other, also when the game shows none, and kept across logins. A sound of its own (or one you pick; for every error, only a flood of the same one goes quiet) and a red mark in the panel, left of the pin, tell you at once (the panel glides wider for it), with a box dropping out of the panel that says which addon; a click opens the list. Under General → Lua errors, settings and the recorded errors have a tab each: when, how often, which addon (with its icon), ten to a page; the chosen error's full text, with colours, in a window beside the options, selected for Ctrl+C with one click
- **Quick emotes:** a wheel of emotes on a key of your choice, in the look of the game's ping wheel. Hold the key, point at an emote, let go. 2 to 8 emotes, each of your choice; by default Hello, Thank, Laugh, Sit and Bye
- **Dual spec in the loot optimizer:** switch it on and pick two specs (automatically from your primary and secondary talents, or by hand). The tooltip then shows one percentage per spec, and so does the upgrade window, which opens when a piece is better for at least one of them
- **Nameplates in one place:** quest markers, combo points and threat now share the Nameplates page, a tab each, with a preview of a sample enemy plate showing what you set. The druid mana page has a preview as well

#### Changed
- Notices (consumables, buffs and the like) now also show while you are mounted
- The settings window is easier to find your way in: a bar of icons on the left holds the main sections (Start, General, Interface, Combat, Automation, Group, Notices), the list beside it only the chosen section's pages. A section remembers the page you last had open. The search sits in the window's header. The start page "For your class" takes the full width: your class crest and name in its head, your procs and the class's switches as tiles, and tiles to the pages that matter for it. Nameplates and druid mana moved to the new Combat section
- Previews (nameplates, druid mana, action buttons, quick emotes, notices, questing together, radar) now sit in their own window beside the settings, so they stay in sight while you scroll and change things. Notices, proc alerts and loot text show animated examples in their set look; the radar and questing together play a short made-up scene in a loop, questing together drawn like its window in the look you chose (own window or Blizzard's objectives)
- The loot optimizer's stat weights are up to date with WoW Forever's latest patches (newer simulations, tuned for raids). Armor penetration and spell penetration on items now count too
- The loot optimizer's tooltip is slimmer: the spec and the percentage ("Fire: +12 %"), green when better, red when worse, without the sentence after it

#### Fixed
- Switching the colour scheme now shows at once (it took a second switch)
- In a group mostly using the addon, Blizzard's quest tracker is now hidden instead of folded up. Folding it from addon code made the game's objective tracker and Edit Mode run into "Auras cannot be accessed when secret" warnings

Ideas, wishes or bugs? Let us know on CurseForge, GitHub or at www.readycheck.org.
