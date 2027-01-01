# MisketRings

**Your food, drinks, buff food, and camping kit — one keypress away.**

MisketRings is a companion addon for **OPie** on the **WoW: Forever** client. It automatically keeps three OPie rings stocked with what is actually in your bags, so you spend less time digging through your inventory and more time playing.

MisketRings never uses items on its own. OPie opens the rings, lets you pick a slice, and uses the item — just like your other OPie rings.

## What You Get

- **Food & Drink** — your best plain food, your best plain drink, and one slice that opens the Buff Food ring.
- **Buff Food** — every "Well Fed" style buff food in your bags.
- **Camping** — campfire kits and camping features for the WoW Forever camping system, including camping items stored in your bank.

## Why You'll Like It

- **Always your best pick** — automatically chooses the best plain food and drink you own, so you never have to remember which stack is better.
- **Finishes smallest stacks first**: when several owned food or drink items restore the same amount, the one with the lowest count is picked first so that stack gets used up sooner.
- **No duplicate slices** — your best food and best drink are always different items.
- **Buff food, handled** — recognizes "Well Fed" style buff food and gathers it all in one nested ring.
- **Customizable rings** — add or remove items in any ring with `/misket add` and `/misket remove`. Changes are saved across reloads; removing your best food or drink automatically falls back to your next best owned item.
- **Camping made easy** — finds campfires and camping features, with campfire kits sorted before features.
- **Bank camping items included** — camping items in your bank show up too, muted so you know they're at the bank. Toggle them on or off with `/misket bankcamping`.
- **Color-coded slices** — drinks are tinted blue-ish, meat brown-ish, campfires ember orange, camping features green, and banked camping items a muted gray-green.
- **Updates itself** — the rings refresh as your bags change, with no unnecessary updates during combat or in PvP instances.
- **Quiet on login** — no chat spam when you log in or reload.
- **Fills in after login** — if item data is still loading, the rings fill themselves in automatically once it's ready.

## Commands

- `/misket` or `/misketrings` — prints the current status of the rings.
- `/misket add <food|buff|camp> <item>` — adds an item to a ring (item ID, item link, or name from bags/bank).
- `/misket remove <food|buff|camp> <item>` — removes an item from a ring.
- `/misket custom` — lists your custom additions and removals.
- `/misket reset [food|buff|camp]` — clears customizations for one ring or all rings.
- `/misket help` — shows customization usage.
- `/misket bankcamping` — toggles whether camping items stored in the bank are shown.
