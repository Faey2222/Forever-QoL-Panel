### Forever QoL Panel 1.8.6 – Map fix, quests fold when done

#### Changes
- **Questing together:** a quest done by everyone holding it glows golden and folds out of the window a few seconds later (before, it stayed until everyone had turned it in); if only some turn it in, the turn-in reminder brings it back
- **Questing together:** a click on a quest title opens the quest's details window instead of the map

#### Fixes
- **World map and quest log blocked:** opening the map from the panel (zone or coordinates) or from a quest title could leave the map tainted for the rest of the session – the game then blocked its pins ("SetPropagateMouseClicks", "SetPassThroughButtons"), even when the map or quest log was opened with M or L, and quests in the log could no longer be opened. The panel now opens the map through a secure button, just like pressing M; in combat a click only points to the key

Ideas, wishes or bugs? Let us know on CurseForge or GitHub.
