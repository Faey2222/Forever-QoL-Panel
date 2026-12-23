### Readycheck 2.4.4 – Fix for the roll window

#### Fixed
- Lua error in the roll window ("attempted to index a table that cannot be indexed with secret keys", RollFrames.lua:205) when a player's gear changed while the game kept that player's ID hidden. While an ID is hidden, that player simply shows no upgrade percentage

#### Known issue
- Learning a recipe from the bags can show "Action forbidden: UNKNOWN()". We are still looking for the cause. If it happens to you, please send us the new report (Options > Lua errors)

Ideas, wishes or bugs? Let us know on CurseForge, GitHub or at www.readycheck.org.
