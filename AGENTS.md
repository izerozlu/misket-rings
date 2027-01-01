# MisketRings — agent guide

## Overall goal

MisketRings is a companion addon for **OPie** on the **WoW Forever** client
(a custom Classic-era client, TOC Interface 16002 / 16001 for game versions
1.60.2 and 1.60.1). It keeps three OPie rings
in sync with what is actually in the player's bags:

- **Food & Drink** (root ring, id `food`): the best plain food, the best plain
  drink, and one nested slice that opens the Buff Food ring, plus any items
  the player manually added. Nothing else by default.
- **Buff Food** (nested ring, id `buff`): every "Well Fed" style buff food in
  the bags, plus player additions/removals.
- **Camping** (standalone ring, id `camp`): campfire kits and camp features
  for the WoW Forever camping system, including items stored in the bank,
  plus player additions/removals.

The addon never uses items itself — OPie handles opening rings, picking
slices, and using items. The user binds keys in OPie's settings
(Options > AddOns > OPie > Ring Bindings).

## Files

| File | Purpose |
| --- | --- |
| `MisketRings.toc` | Addon metadata. Depends on OPie, one SavedVariable: `MisketRingsDB`. |
| `MisketRings.lua` | The entire addon (~1310 lines, single file by design). |
| `build.mjs` | Dev tooling — bumps the version in the `.toc` and builds the publish archive (`node build.mjs`). |
| `MisketRings.zip` | The publish archive — rebuilt before each release, always kept in this folder (git-ignored). |
| `assets/icon.jpeg` | Addon icon for the project listing (not shipped in the publish archive). |
| `DESCRIPTION.md` | Project description for the CurseForge page. |
| `AGENTS.md` | This guide. |

There are no tests. Publishing uses `node build.mjs` (see Publishing below). Verification is in-game:
`/reload`, then `/misket` (status), `/misket add|remove|custom|reset` (customization),
and `/misket debug [name-or-id]` (per-item classification dump). A Lua syntax
check (`luajit -e "assert(loadfile('MisketRings.lua'))"` or `luac -p`) is useful if available.

## Publishing

Use the build script (requires Node; run it from anywhere — paths resolve relative to the addon folder):

```sh
node build.mjs               # bump patch (1.0.0 -> 1.0.1) and build
node build.mjs patch         # same as above
node build.mjs minor         # bump minor (1.0.0 -> 1.1.0)
node build.mjs major         # bump major (1.0.0 -> 2.0.0)
node build.mjs --to 1.2.0    # set an exact version (no bump)
node build.mjs --dry-run     # preview the version change, write nothing
```

It bumps `## Version:` in the `.toc`, rebuilds `MisketRings.zip` from scratch, and verifies the archive contains exactly `MisketRings.toc` and `MisketRings.lua` under a `MisketRings/` folder, with the zipped `.toc` carrying the new version. Development docs, `build.mjs`, git metadata, and the previous archive stay out of the zip. Upload the resulting `MisketRings.zip` to the addon publishing site.

## Layout of MisketRings.lua (top to bottom)

1. API shims — the Forever client mixes old and new APIs; every container/item
   call goes through a `C_*`-or-legacy fallback local.
2. `CAMP_ITEMS` — camping item table (ID, name, kind `campfire`/`feature`),
   plus `ClassifyCampItem` (ID → exact name → spell-text fallback).
3. `ClassifyItem` / `HasDuration` — food classification ("buff"/"plain"/nil).
4. `ScanBags` — bag sweep (keyring −2 through reagent bag 5) plus an optional
   bank sweep; returns sorted `plain, buff, camp` lists, deduped by item ID.
5. `FOOD_PRIORITY` / `DRINK_PRIORITY` — ordered best-pick lists, plus
   `ITEM_RESTORE` restore-value keys used for equal-value tie-breaking.
6. `COLOR_PATTERNS`, `SliceColor`, `CampColor` — slice tinting by name keyword.
7. OPie wiring — ring definitions (with `id`, `title`, `tokenPrefix`),
   customization helpers (`RingCustom`, `NormalizeCustomData`, `ResolveRing`,
   `MakeCustomEntry`), `BestFromList`, `BuildRingLists`, `SyncRing`,
   `RemoveOldRings`, `Refresh`/`SafeRefresh`, event frame, self-heal OnUpdate.
8. Customization commands (`ResolveItemArg`, `HandleCustomAdd/Remove/Reset/List`)
   and the slash command dispatcher — `/misket`, `/misketrings`.

## Features

- **Best picks**: first entry of the priority lists that the player owns
  (`GetItemCount > 0`); buff entries are skipped. The best drink excludes the
  best food's ID so the two slices are never the same item. Among owned items
  with the same `ITEM_RESTORE` value as that first pick, the one with the
  smallest owned count wins (ties keep the earlier list entry), so equal-value
  stacks are finished first. Restore keys come from the AutoPotion Forever
  item tables; items missing a key fall back to list order.
- **Buff food detection**: a use spell named "Food"/"Drink" with a duration
  ("N min"/"N hour" in the spell description) is buff food; other buff food
  must be consumable class + "Food & Drink" subclass. Camping items are
  excluded from the food rings entirely.
- **Camping detection**: known IDs first, exact item names second (client
  builds sometimes shift IDs), then any consumable whose use-spell description
  mentions "campfire". Campfire kits sort before features.
- **Bank camping items**: shown muted (usable only at the bank), on by
  default, toggled with `/misket bankcamping`. The bank is only known to the
  client after it has been opened this session; carried copies win over bank
  copies (deduped by ID). The reagent bag (index 5) is carried, so it is not
  part of the bank sweep.
- **Slice colors**: keyword-based tints via `OPie.UI:SetDisplayOptions`
  (drinks blue-ish, meat brown-ish, etc.); camping uses ember orange for
  campfires, green for features, muted gray-green for banked items.
- **Self-heal**: if item data is still loading and an action slot can't be
  created, the ring signature is not cached and an OnUpdate timer retries
  once per second until every slice fits.
- **Customizable rings**: `MisketRingsDB.custom[ring.id]` stores
  `{ added = { itemIDs... }, hidden = { [itemID] = true } }` for `food`,
  `buff`, and `camp`. Added items are appended after auto-detected entries
  (root ring keeps the nested Buff Food slice last); hidden items are
  suppressed from auto-detection. In the root ring, hiding the best pick lets
  `BestFromList` fall through to the next best owned item. Items are resolved
  by numeric ID, item link, or bag/bank item name (with `CAMP_ITEMS` exact
  name fallback). Data is normalized on `ADDON_LOADED`. The item ring ID is
  separate from the OPie ring key so existing key bindings (`MisketRings...`)
  and slice tokens (`MRF`/`MRB`/`MRC` + item ID) stay stable.
- **Slash commands**: `/misket` prints ring status; `/misket add|remove <food|buff|camp> <item>`
  customizes rings; `/misket custom` lists changes; `/misket reset [ring]`
  clears them; `/misket help` shows usage; `/misket bankcamping` toggles bank
  items; `/misket debug [filter]` dumps classification per item (with a filter
  it also sweeps keyring/bank indices and prints slot counts).

## Decisions made in the past (do not undo without reason)

- **No chat output on addon load.** All load-time prints were removed on
  request (banner, PLAYER_LOGIN messages, and the OPie-incompatibility
  warning — the addon returns early and stays idle silently in that case).
  Keep the runtime `update error:` print in `SafeRefresh` and all slash
  command output.
- **Priority lists are copied from the AutoPotion addon**
  (`Core/Food/Forever.lua`, `Core/Drink/Forever.lua`), highest tier first.
  They are intentionally duplicated here, not shared.
- **OPie slice tokens must be unique across all rings.** Each ring has a
  `tokenPrefix` (`MRF`/`MRB`/`MRC`) + item ID; the nested slice uses the fixed
  token `MRiBuffFood`. Tokens are stable per item ID so OPie keeps per-slice
  settings (hotkeys) across ring updates. A buff food that is also a best
  pick stays only in the root ring.
- **Buff ring is registered before the root ring** in `Refresh`, because the
  root ring's nested slice needs the buff ring's "ring" action slot.
- **Signature-based diffing** (`lastSig` per ring): bag events fire often and
  each sync rewrites secure attributes, so updates are pushed only when the
  item list actually changed. `lastSig` is only cached when `SyncRing`
  reports every slice got an action slot.
- **No updates in combat or PvP**: `Refresh` defers during
  `InCombatLockdown()` and in arena/battleground instances (secure frame
  restrictions); `pending` triggers a re-sync on `PLAYER_REGEN_ENABLED` or
  the next zone change.
- **Container access is pcall-guarded** (`BagSlots`, `GetSlotItem`) because
  the client rejects some container indices; item links are the fallback
  when `GetContainerItemID` returns nothing.
- **Old FoodPie rings are removed on load** (`RemoveOldRings`) — this addon
  replaced an earlier FoodPie layout.
- **`db.bankCamping` defaults to true** (`~= false` normalization on load).
- **Customization is additive in `db.custom`**: hidden auto-detected items
  stay hidden until `/misket reset` or re-adding them; custom items are
  appended after auto-detected items and never reorder the built-in picks.
  Removing a custom-only item records it as hidden too (harmless) and clears
  it from `added`. Normalization drops duplicate IDs and clears `hidden` for
  any ID present in `added`.

## Gotchas

- The Forever client is not retail or standard Classic: item IDs in the
  279xxx/250xxx/260xxx ranges are Forever-specific, the reagent bag sits at
  index 5, and APIs are a mix of old and new. Always go through the shims.
- `GetItemInfo` can return nil right after login (data still loading); the
  self-heal retry exists for exactly this. Don't treat nil names as errors.
- OPie's ActionBook must be compatible with `:compatible(2, 14)`; if not, the
  addon intentionally does nothing.
- Keep the addon a single Lua file unless there is a strong reason to split.
