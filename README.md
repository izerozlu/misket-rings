# MisketRings

An OPie companion addon for the **WoW: Forever** client (Interface 16002 / 16001; game versions 1.60.2 and 1.60.1). It keeps three OPie rings in sync with what is actually in your bags.

MisketRings never uses items itself. OPie handles opening the rings, picking slices, and using items.

## Rings

- **Food & Drink** (root ring, alias `food`): the best plain food, the best plain drink, and a nested slice that opens the Buff Food ring. You can add or remove items yourself.
- **Buff Food** (nested ring, alias `buff`): every "Well Fed" style buff food in your bags. You can add or remove items yourself.
- **Camping** (standalone ring, alias `camp`): campfire kits and camp features for the WoW Forever camping system, including items stored in the bank. You can add or remove items yourself.

## Features

- Best food and drink picks based on priority lists of what you own. When several owned items restore the same amount, the one with the smallest count is picked first so that stack is finished first.
- Buff food and camping item detection from item data and use-spell descriptions.
- Per-ring customization: add items by ID, item link, or bag/bank name, and remove auto-detected items. Customizations persist in `MisketRingsDB` across reloads. Removing the best food or drink pick falls through to the next best owned item.
- Banked camping items shown muted (on by default), with carried copies taking precedence.
- Slice tinting by keyword (drinks, meat, campfires, features, banked items).
- Signature-based updates, with no ring updates during combat or in PvP instances.
- Self-healing retry when item data is still loading after login.
- No chat output on load.

## Requirements

- The WoW: Forever client
- OPie with ActionBook compatible with `:compatible(2, 14)`

## Installation

1. Copy the `MisketRings` folder into `Interface/AddOns`, or extract `MisketRings.zip` there.
2. Enable the addon in the in-game addon list and `/reload`.
3. Bind keys to each ring in **Options > AddOns > OPie > Ring Bindings**.

## Commands

| Command | Description |
| --- | --- |
| `/misket` or `/misketrings` | Print the current status of the rings. |
| `/misket add <ring> <item>` | Add an item to a ring (`food`, `buff`, or `camp`). `<item>` can be an item ID, item link, or bag/bank item name. |
| `/misket remove <ring> <item>` | Remove an item from a ring (hides auto-detected items; best picks fall through to the next best owned item). |
| `/misket custom` or `/misket customize` | List your additions and removals per ring. |
| `/misket reset [ring]` | Clear customizations for one ring, or all rings if no ring is given. |
| `/misket help` or `/misket ?` | Show customization usage. |
| `/misket bankcamping` | Toggle whether camping items stored in the bank are shown. |
| `/misket debug [filter]` | Dump the classification for each item. With a filter, also sweeps keyring and bank indices. |

Ring names are case-insensitive and accept `food`/`fooddrink`/`root`, `buff`/`bufffood`, and `camp`/`camping`. Custom items appear after the auto-detected items; in Food & Drink the nested Buff Food slice stays last.

## Files

| File | Purpose |
| --- | --- |
| `MisketRings.toc` | Addon metadata (`Interface: 16002, 16001`, depends on OPie, SavedVariables `MisketRingsDB`). |
| `MisketRings.lua` | The entire addon in a single file. |
| `AGENTS.md` | Development notes and design decisions. |
| `build.mjs` | Development tooling — bumps the version in the `.toc` and builds the publish archive (`node build.mjs`). |
| `MisketRings.zip` | Publish archive containing only the `.toc` and `.lua` inside a `MisketRings/` folder (git-ignored). |
| `assets/icon.jpeg` | Addon icon for the project listing. |
| `DESCRIPTION.md` | Project description for the CurseForge page. |

## Development

Requires Node to run the build script. Run from anywhere; paths resolve relative to the addon folder:

```sh
node build.mjs               # bump patch and build
node build.mjs minor         # bump minor
node build.mjs major         # bump major
node build.mjs --to 1.2.0    # set an exact version
node build.mjs --dry-run     # preview the version change
```

The script bumps `## Version:` in the `.toc`, rebuilds `MisketRings.zip` from scratch, and verifies the archive contains only `MisketRings.toc` and `MisketRings.lua` under a `MisketRings/` folder. Development docs, the build script, git metadata, and the previous archive are excluded.

There is no test suite. Verify changes in-game with `/reload`, `/misket`, and `/misket debug`.
