# MisketRings

An OPie companion addon for the **WoW: Forever** client (Interface 16001). It keeps three OPie rings in sync with what is actually in your bags.

MisketRings never uses items itself. OPie handles opening the rings, picking slices, and using items.

## Rings

- **Food & Drink** (root ring): the best plain food, the best plain drink, and a nested slice that opens the Buff Food ring.
- **Buff Food** (nested ring): every "Well Fed" style buff food in your bags.
- **Camping** (standalone ring): campfire kits and camp features for the WoW Forever camping system, including items stored in the bank.

## Features

- Best food and drink picks based on priority lists of what you own.
- Buff food and camping item detection from item data and use-spell descriptions.
- Banked camping items shown muted (on by default), with carried copies taking precedence.
- Slice tinting by keyword (drinks, meat, campfires, features, banked items).
- Signature-based updates, with no ring updates during combat or in PvP instances.
- Self-healing retry when item data is still loading after login.
- No chat output on load.

## Requirements

- The WoW: Forever client
- OPie with ActionBook compatible with `:compatible(2, 14)`

## Installation

1. Copy the `MisketRings` folder into `Interface/AddOns`.
2. Enable the addon in the in-game addon list and `/reload`.
3. Bind keys to each ring in **Options > AddOns > OPie > Ring Bindings**.

## Commands

| Command | Description |
| --- | --- |
| `/misket` or `/misketrings` | Print the current status of the rings. |
| `/misket bankcamping` | Toggle whether camping items stored in the bank are shown. |
| `/misket debug [filter]` | Dump the classification for each item. With a filter, also sweeps keyring and bank indices. |

## Files

| File | Purpose |
| --- | --- |
| `MisketRings.toc` | Addon metadata (`Interface: 16001`, depends on OPie, SavedVariables `MisketRingsDB`). |
| `MisketRings.lua` | The entire addon in a single file. |
| `AGENTS.md` | Development notes and design decisions. |

There is no build step and no test suite. Verify changes in-game with `/reload`, `/misket`, and `/misket debug`.
