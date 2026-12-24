# Loot

Index, sources and tags: [`../engine-knowledge.md`](../engine-knowledge.md). Paths (`data/…`, `nco-commits.md`) are relative to `docs/research/`.

### 13.19 Loot: corpses, dropped items, quest items (2026-11-18, 2.50 scripts read)

Read from the 2.50 scripts (`final.reds` line numbers), used by
`scripts/tandem/Loot.reds`; none of it has run in a session yet.

- **A corpse's loot is rolled by its own death.** `Kill()` on a puppet
  (`ScriptedPuppet.Kill` 21286, `NPCPuppet.Kill` 125843) takes its health
  to zero; `OnDeath` (21683) → `OnDied` → `NPCPuppet.OnIncapacitated`
  (128876), which calls the native `ProcessLoot()` (128931, `gamePuppet` 19444) after `ScriptedPuppet.OnIncapacitated` (21797) has queued the
  loot interaction for `items.dropSettings.delayBeforeEnablingLootPickUp`
  (default 2 s, 22251). So a guest's proxy killed by the host's word rolls
  its own loot, from its record (the real NPC's: the proxy is spawned from
  it), in the guest's game only. `WasLootGenerated()` (19436) says whether
  it did; a corpse loaded from a save runs `GenerateLoot()` (19406,
  `NPCPuppet.OnGameAttached`, 125562). Quality and quest flags come from
  the inventory afterwards (`EvaluateLootQuality` 23381: items tagged
  `Quest` set `m_hasQuestItems`). [2.5-untested]
- **Weapons**: `ScriptedPuppet.DropHeldItems` (22027, private, no script
  caller: presumably called by `ProcessLoot`) drops the items in
  `AttachmentSlots.WeaponRight` / `WeaponLeft` when the record's
  `DropsWeaponOnDeath()` and the item's `DropObject()` allow, via
  `DropWeapons()`. Only what is **in the hands** drops: a proxy whose brain
  went off before it drew its weapon may drop none. [2.5-untested]
- **A body that goes leaves a bag**: vanilla's disposal and trunk paths
  (210096-210100, 92707) call `ProcessLoot()` if `!WasLootGenerated()`,
  else `DropLootBag()` (19432) if `!RPGManager.IsInventoryEmpty(body)`
  (36468). Whether the bag survives deleting the body a second later is
  unknown. [2.5-untested]
- **The player's drops**: the backpack and inventory menus queue what the
  player drops and drop it when they close
  (`BackpackMainGameController.OnCloseMenu` 350981,
  `gameuiInventoryGameController.OnCloseMenu` 429123): one item of
  quantity 1 through `ItemActionsHelper.DropItem` (69371, an item action),
  more through `RPGManager.DropManyItems` (38020): retrievable weapon mods
  back to the player (`ReturnRetrievableWeaponMods` 36198), then
  `LootManager.SpawnItemDropOfManyItems(player, [DropInstruction], n"playerDropBag",
position)` (202210), which presumably moves the items out of `player`'s
  inventory into one bag. `GameInstance.GetLootManager` (14188). Which
  class the `playerDropBag` spawns (`gameLootBag` 298042 or
  `gameItemDropObject` 294978, a `gameLootObject`) is unknown: tandem
  watches both with Codeware's `Entity/Attach` callback. [2.5-untested]
- **Making the same item in another game**: `ItemID.GetRngSeed(id)` and
  `ItemID.CreateFromSeedWithOffset(record, seed, 0)` (53824-53828);
  `ItemID.GetStructure(id)` tells a unique item (`gamedataItemStructure.Unique` 2) from a stackable one (`ItemID.FromTDBID`). Whether offset 0 gives back
  the same stats is unknown; crafting upgrades (stat modifiers on the item
  data) are not in the seed. [2.5-untested]
- **Picking up** from a bag or drop is native (no script hook before the
  transfer); `gameItemDropObject` sees it after the fact
  (`OnItemRemoveddEvent` 295221, `OnInventoryEmptyEvent` 295198). "Take
  all" on a corpse is `TransactionSystem.TransferAllItems(body, player)`
  (22557, 52091). [2.5-untested]
- **Every item our V gets** passes through
  `PlayerPuppet.OnItemAddedToInventory(evt: ItemAddedEvent)` (41260:
  `itemID`, `itemData`, `currentQuantity`, `flaggedAsSilent`), which also
  writes the pickup log; tandem wraps it to share important items. What
  makes one important: `gameItemData.HasTag(n"Quest")`, item type
  `gamedataItemType.Gen_Keycard` (`RPGManager.GetItemType`, 36087), or
  `RPGManager.IsItemIconic` (the `IsItemIconic` stat, 35655); bought ones
  carry the stat `ItemPurchasedAtVendor` (41291). `TransactionSystem.GiveItem`
  (52046) adds an item the way loot does (the same event). [2.5-untested]
- **Rewards**: `RPGManager.GiveReward(gi, rewardID)` (37406) pays a reward
  record's items, XP (street cred included) and currencies, scaled by the
  receiving V. [2.5-untested]

### 13.482 An item's id: what the game compares, and why one made again is another (2.51, 2026-12-24)

- **Compared**: `==` on two `ItemID`s and the inventory's own look-up
  (`TransactionSystem.GetItemQuantity`, `HasItem`, `GetItemData`,
  `RemoveItem`: each item of the owner in turn) compare record, seed, the
  16-bit `uniqueCounter` and the flags byte. If either's seed is 1 (a
  `CreateQuery`), the record alone. [read in the 2.51 exe: `==` and the
  look-up of `GetItemQuantity`]
- **Made**: `CreateFromSeedWithOffset(record, seed, offset)` gives a unique
  item's id the next value of a counter of the whole process, at each call:
  two made of one record and seed are not equal. A stack's id has seed 2
  and no counter, so one made again is that stack. [`==` run outside the
  game on ids of a record no TweakDB knew: not equal; the rest read]
- **`FromTDBID`** of a record that is not a stack rolls a random seed at
  each call; of a stack: seed 2. [read]
- **Which is which**: the record's `isSingleInstance`. True for components,
  eddies, grenades, healing items; false for clothes, the player's weapons
  (throwing knives and axes too), scopes, launcher rounds, arms cyberware.
  [2.51's TweakDB]
- **Two of one record and seed**: the unmodded game rolls each unique
  item's seed at random (32 bits), so V holds two of one seed only by
  chance; its scripts copy a seed for cyberware stats shards alone, parts
  the old piece goes with [read]. In co-op both players may hold a copy of
  one seed, and one V both of them once the other drops its own: the V's
  record names them apart (`docs/architecture/progression.md`).
- **One id is one item**: `GiveItem` makes a single item for an id, whatever
  the amount [read]; so a restore gives unique items one by one
  (`VRecord.reds` `GiveItems`).
- **A mod's category**: `ItemCategory` is `WeaponMod` or `Part` for weapon
  mods, clothing mods, fragments and stats shards, and none for scopes,
  muzzles, magazines and receivers (`Prt_ShortScope`, `Prt_Muzzle`…): their
  item type says it. [2.51's TweakDB]
- Hence: an item known by record and seed (the wire, a file) is looked for
  in `GetItemList`, and its own id used. Until 0.5.0's `Trade.reds` a trade
  settled at a return never found a weapon or a garment.
- **A preview copy's id** (`CreatePreviewItemID`, `0x141F57CB0`; what
  `GivePreviewItemByItemID` gives) is the item's own with the lowest bit of
  its flags set: of a garment made again by `FromTDBID`, another copy's.
  [read in the 2.51 exe]
- So what we give a puppet or a proxy is kept by the id it was given
  (`Throws.reds`, `Scenes.reds`) or found by its record
  (`TandemWeapons.ItemOf`: `Outfit.reds`, a launcher round).
