### Forever QoL Panel 1.8.8 – Map fix

#### Fixes
- **World map blocked again:** opening the map from the panel (zone or coordinates) or from a quest title in "Questing together" could still leave the map tainted for the rest of the session – the game then blocked its quest pins ("SetPassThroughButtons"), even when the map was opened with M. The panel no longer runs any code for this: it clicks the game's own map or quest log button, so the game itself opens them. A click on a quest title opens the quest log with that quest selected

Ideas, wishes or bugs? Let us know on CurseForge or GitHub.
