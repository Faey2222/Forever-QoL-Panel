### Readycheck 2.4.5 – Fix for using items from the bags

#### Fixed
- Items in the bags (quest items, recipes and others) could refuse to be used with a right click, sometimes with "Action forbidden: UNKNOWN()" or "UseContainerItem()". Since 2.4.1 the addon asked the game at login which bags are open, and that alone could make the game treat the bags as the addon's. It no longer calls any of the game's bag functions

If items still cannot be used with this version, please send us the report (Options > Lua errors).

Ideas, wishes or bugs? Let us know on CurseForge, GitHub or at www.readycheck.org.
