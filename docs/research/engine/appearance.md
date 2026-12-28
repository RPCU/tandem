# Appearance and V's entity

Index, sources and tags: [`../engine-knowledge.md`](../engine-knowledge.md). Paths (`data/…`, `nco-commits.md`) are relative to `docs/research/`.

## 5. Appearance / character customization

**Pipeline used for remote players (works on 2.5)** (`App/World/AppearanceSystem.cpp:272-643`)

1. ccstate bytes from the server → `CreateHandle_CharacterCustomizationState` (**2710710832**) →
   `CharacterCustomizationState::Serialize(state, stream)` (**108403442**, a CMPStream reader).
   Reject a blob that doesn't consume exactly its size (short blobs used to deserialize "successfully"
   into garbage) (`:352-367`).
2. Set `PuppetPS.unk72[0] = 1` (checked during item add for &TPP) (`:373-380`). [2.31 field, still used]
3. Clothes: on 2.5 via script `TransactionSystem` (GiveItem + AddItemToSlot); the native path used
   `ItemID_Create` (**3020231866**, seed −1), `GetItemRecord` (**3236045910**), `GetPlacementSlot`
   (**1934369954**), `EvalCName` (**3648983380**), `GetItemAppearanceName` (**3029088864**) then SDK
   virtuals → crashed on 2.5 at `exe+0x887DC4` reading 0xFFFFFFFF right after
   "[Appearance] holstered_default" (`929d924f`). Remote outfits may render with the item's default
   variant (no garment appearance name in the script path). Give and equip must be independent steps
   (muppets arrive with Panam's loadout, so a `!HasItem` guard skipped the equip, `394f941f`).
4. Keys: `GetHeadCustomization("TPP"|"face"|"hairs"|"beards" if male)`, `GetBodyCustomization("TPP_Body",
"breast", "lifted_feet", "flat_feet")`, `GetArmsCustomization("holstered_default","nails")` — the set
   that dresses remotes correctly on 2.5 (`Game/CharacterCustomizationSystem.h:72-104`). "genitals"
   pokes through clothes; "character_customization" does all.
5. `RuntimeSystemEntityAppearanceChanger` + **386815609** (NCO name
   `ScheduleSynchronizedAppearanceChanges`; CW name `AppearanceChangeSystem_ChangeAppearance2`)
   `(changer, WeakHandle<Object>&, Span<Key>* old, Span<Key>* new, std::function<void()> const&, u32
priority)`. **Async: keep the key array alive in the completion callback** (a stack DynArray was a
   use-after-free, more on female states) (`:557-628`). [2.5-verified, CW confirms hash]

- Head/body/arm group names seen: head `TPP, FPP, hairs, character_customization, TPP_proxy, FPP_proxy,
FPP_hairs, TPP_photomode, beards(ma), face, finalSceneBruises`; body `FPP_Body, TPP_Body,
character_creation, genitals, breast, lifted_feet, flat_feet`; arms `holstered_default(_tpp/_fpp),
holstered_strong…, character_customization, personal_link_*, *_launcher, *_mantis, nails`
  (`AppearanceSystem.cpp:414-498`).
- **Don't re-apply an identical ccstate**: re-scheduling an appearance the puppet already wears 15× in
  16 min crashed the observer (exit 0x80000003). Hash the ccstate per entity; same hash → clothes only
  (`MAP:1248-1264`, `AppearanceSystem.cpp:500-527`). Clothing and customization in one message plus a
  holstered weapon toggling the visual item count (4→5→4) caused the re-sends.
- **tandem (2026-11-18, [2.5-verified])**: no ccstate serialization is
  needed: the 15 keys collected from a state (resource path hash + CName
  hash, 16 bytes each) are portable; sent over the network and scheduled on
  another game's puppet they dress it with the sender's face, body and hair.
  Clothes go as the wardrobe's visual item ids, worn as preview items.
- **The schedule only adds what is new; what goes is named as old**
  ([2.51-offline], Ghidra, 2026-12-13): `0x14176E470` makes one 0x88-byte
  job per old key and one per new key (a resource is fetched for the new
  ones only, `0x14176B230`); a caller of the game's own, `0x1431FA941`,
  fills one of two key lists from the state's head-keys getter (vtable
  +0x190) by a flag and passes them as old and new: a group taken off or
  put on. tandem names no old key, so a second, different look scheduled
  on an entity is added to the first (two hairs, two arms): `look.cpp`
  refuses it and the puppet is built again (`puppets::RelookStep`). Naming
  the first look's keys as old would change it in place; whether a key is
  safely taken off while its add still loads is [unverified].
- **V's third-person arms by arm cyberware** ([2.51-offline], TweakDB and
  archives read 2026-12-23): the holstered item of `Items.MantisBlades`,
  `Items.StrongArms`, `Items.NanoWires` and `Items.ProjectileLauncher`
  (equip area `EquipmentArea.ArmsCW`, all four tagged
  `UnequipHolsteredArms`) has the appearance `holstered_mantis`,
  `holstered_strong`, `holstered_nanowire`, `holstered_launcher`;
  `Items.HolsteredFists`' is `holstered_default`: the arms groups' names.
  The third-person app of the holstered blades
  (`arms\mantisblade\tpp\a0_000_holstered_mantisblade__base_tpp.app`) is
  only holstered meshes, one appearance per skin tone; the unholstered
  apps are first person only. Drawn, photo mode gives its fake V the
  weapon item and takes the holstered arms item off once the cyberware's
  arms show (`PhotoModePlayerEntityComponent.ReevaluateArmsVisibility`).
  That the state's arms getter gives keys for those groups in third person
  is [unverified] (`look.cpp`'s fallback `arms look` says when not).
- Remote equipment must travel as **numeric TweakDBIDs**; `TDBID.ToStringDEBUG` returns empty strings
  in release builds (no debug name table) (`AppearanceSystem.cpp:81-87`).
- `AddItemToSlot failed` on remotes (~106/evening) — cosmetic, uninvestigated (`MAP:1517-1518`).

**The +0x78 problem / IsGame231Layout** (`Game/CharacterCustomizationSystem.h:111-160`)

- 2.31: `gameuiCharacterCustomizationSystem` (RTTI size **0x388**) holds the _creator's_ state handle
  at **+0x78**, null outside the creator — so "is it null?" told you "am I in the creator".
- 2.5: class is **0x3D8**; +0x78 is **never empty** in play and holds the template/default body. The
  90-second autosave serialized it and overwrote the player's stored face every 90 s (2026-11-01;
  6283-byte male → 6571-byte default woman, test.70, `463bc4d1`).
- CAMP's guest character restore also writes through `ccSystem+0x78`: `InitializeState()` → native
  `ImportCustomizationState(base64)` (Serialize **108403442** into the +0x78 state) → `SetLifePath` →
  `SetIsExpansionStandalone(true)` → `FinalizeState()` → `StartNewGame(state)`
  (`campaign/code/assets/redscript/Plugins/CampaignLobby.reds:995-1027`) — inside the creator flow, where
  +0x78 was valid on 2.31. [2.31-only; re-check on 2.5]
- `IsGame231Layout()` = `GetClass("gameuiCharacterCustomizationSystem")->size == 0x388`; used as the
  only available build fingerprint to gate every 2.31 decode. On 2.5 the +0x78 read is disabled
  (creator/ripperdoc appearance saves OFF). [2.31-only decode; fingerprint itself works on 2.5]
- Safe on 2.5: dispatch customization methods against the **interface**
  `gameuiICharacterCustomizationSystem` (24 functions: InitializeState, InitializeOptionsFromFinalizedState,
  FinalizeState, ReFinalizeState, CancelFinalizedStateUpdate, ClearState, GetState, Get{Head,Body,Arms,
  United}Options, RandomizeOptions, ApplyEditTag, ApplyUIPreset, ApplyChangeToOption, … ; redscript sees
  only `HasCharacterCustomizationComponent` + `GetState`; the concrete class has 0 functions)
  (`MAP:1391-1394`, `8558b7b1`, `78713d7a`); `GetState()` works in ordinary gameplay
  (equipmentSystem.script:4992) (`MAP:1395-1397`). **On 2.5 read the live state through `GetState`**
  (`17599f98`). [2.5-verified]
- **Capture timing on 2.5** (`ce05d986`): mid-creator autosave = 23-byte unpopulated state; the save at
  `OnBeforeWorldDetach` as the New Game world tears down = the real creator look (10263 bytes, female) —
  **the only moment that works**; after the MP world loads = template body. [2.5-verified]
- **Re-saving a restored look corrupts it** (`286c0312`): the restore writes the stored look _into_ a
  state still holding the template body; whatever the look doesn't mention survives: 6283 → 6571 bytes
  with `female_base`, `full_breast_big`, female genital options added while the body flag stays male.
  Restored characters must save possessions only; a clean write needs an emptied/fresh state.
  [2.5-verified]
- Body type must be chosen before world load: two template saves `MultiplayerStart` (female) and
  `MultiplayerStartMale`; a male look on the female template changes nothing on screen (`c05b8ba6`).
  Server refuses a save that flips `is_male` on an established character (`3903a8a3`).
- Blob sizes seen: 5435, 6283, 6518, 6586, 7138, 8588, 9141, 9206, 10263 bytes; a 23-byte half-built
  blob exists — require ≥1 KB on both ends (`8558b7b1`).
- Since 2.0 wardrobe outfits override slots and `GetPaperDollEquipAreas` doesn't report the outfit —
  read the Outfit slot explicitly (`32e6a486`). `GetItemList` = carried items only; equipped weapons
  and cyberware via `GetPaperDollEquipAreas` + `GetVisualItemInSlot`; unequip before RemoveItem
  (`642663dd`).
- **RED4ext SDK trap**: `ExecuteFunction` with a null out-slot returns false **without calling** a
  function that has a return type; `InitializeState`, `ReFinalizeState`, `FinalizeState` return Bool so
  never ran; void `InitializeOptionsFromFinalizedState` "worked" but does not rebuild the body
  (`MAP:1590-1599`, `Scripting/Utils-inl.hpp`).
- Own body: still open on 2.5 — "a player sees themself as the template body while everyone else sees
  them right". Candidate ("Route A"): stored look into a FRESH state, same key collection, scheduled on
  the local player (`MAP:1590-1599`). [unverified]
- SDK carries `CharacterCustomizationState` 0xF0→**0x110** and `Item_Record` 0x478→**0x488** on 2.5 as
  opaque growth, insertion point unknown (`NCO-PROVENANCE.md:73-75`). [2.31-only internals]
- Never hand an appearance blob to the engine while on the main menu: `GetState` returns nothing; keep
  the bytes until a live state exists (`MAP:1114-1126`).
- Morph targets (used by tandem: §13.501): `SetTargetWeightWithNormalize` **633871992** (CW: `MorphTargetManager_ApplyMorphTarget`),
  `ResetWeights` **1054086242**, weight array at component+0x98. [2.51-offline]

**Session/character flow lessons**

- Load one fixed template save always and let the server own identity; picking "newest save" chose a
  random character by file timestamp (`MAP:1547-1576`). Template inventory/balance arrives ~88 s after
  load (save data arriving late), strip it once by detection, not timer (`MAP:1414-1429`).
- Lock saving with the engine's `SaveLocksManager` (`AddSaveLock(reason)`; covers F5/menu/autosave;
  saveLocksManager.script:29) — not by hiding menu entries (`code/assets/redscript/SaveLock.reds`).
- Save the character at the top of `OnBeforeWorldDetach` (last moment the body is the server's); a
  `Live` lifecycle state gates all saves (`MAP:1482-1493`, `MAP:1087-1096`).

### 13.4 What V's entity is made of

`tools/re/live.py player` lists it: about 150 components on the local V
(`PlayerPuppet`, native vtable `gamePuppet`). Worn clothes are
**components of V's own entity**, not item entities:
`entGarmentSkinnedMeshComponent` named after the mesh with a 4-digit suffix
(`t2_206_pma_jacket__tw3_coat1761`, `t0_000_pma_base__full`, …), next to
`entSkinnedMeshComponent`s `legs`, `shoes`, `torso` and
`entMorphTargetSkinnedMeshComponent`s for head and nails. Also on the
entity: `gameAttachmentSlots` "AttachmentSlots", `gameInventory`
"Inventory", `entVisualControllerComponent`, `gameTPPRepresentationComponent`
and the customization controllers. For the open clothes problem (12.1): a
puppet that shows clothes needs these garment components on its entity,
whatever its slots answer. [2.5-verified]

**Clothes on tandem's puppet, measured 2026-11-18** (live slot data read with
`tools/re`, slot events from a script `AttachmentSlotsScriptCallback` kept
alive on the puppet — a listener nobody holds is dropped):

- `gameAttachmentSlots` (RTTI 0x118): slot table at **+0xB0** (count +0xB8),
  entries `gameAttachmentSlotData` of 0x90 bytes: +0x00 slot TweakDBID,
  **+0x08 the item object handle** (a `gameGarmentItemObject` for V's
  clothes), +0x18 the item id being placed, +0x58 appearance item id, +0x68
  the slot record. V has 23 slots; the puppet (record based on
  `Character.Panam`) **33 of its own, Head, Chest, Torso, Legs, Feet and
  Outfit included**: `puppet.tweak` used to add them again, making
  duplicates (removed). [2.5-verified]
- On the puppet, clothing placed either way — the paper doll's
  `GivePreviewItemByItemID` + `AddItemToSlot(CreatePreviewItemID(item))`, or
  `GiveItem` + `AddItemToSlot(item)` — is accepted (both calls true, the id
  written at +0x18/+0x58) but **no item object ever spawns and no slot event
  fires**. A pistol (`GiveItem` + `AddItemToSlot(WeaponRight)`) on the same
  puppet spawns at once (`OnItemEquipped`, `OnItemEquippedVisual`, object
  at +0x08): the refusal is specific to garments on this body. [2.5-verified]
- **The cause: the record's `genders`.** `Character.Panam`'s single entry
  is female with `panam.ent`; the puppet records inherited it. With its own
  entry per puppet record (`genders = [{ initial = true; gender =
"Gender.Male"; entity = <its template>; }]`, as NCO's records did) the
  same preview items equip at once: `OnItemEquipped` and
  `OnItemEquippedVisual` for coat, shirt, pants and boots, and the puppet
  is drawn dressed in V's clothes, face and hair from the look, pose from
  the stream. (The items are placed twice in the first 2 s: by our call,
  then by the engine's refresh; harmless.) [2.5-verified]

**How the game itself dresses a puppet of V** (vanilla scripts, decompiled
reference `~/.cache/tandem/ref/gamescripts/vanilla/final.reds`; natives and
their handlers in `data/rtti-natives-2.50.tsv`) — not what 12.1 tried
(`GiveItem` + `AddItemToSlot` with the real item id): [unverified on a
tandem puppet]

- The inventory's paper doll (`OnPuppetReady(sceneName, puppet)`, line
  347417): for each area of `EquipmentSystem.GetData(player).GetPaperDollEquipAreas()`,
  the item is `GetVisualItemInSlot(area)` (the wardrobe's choice, not the
  stat item; skipped when `IsSlotHidden(area)`); clothing gets
  `GivePreviewItemByItemID(puppet, item)`, other items
  `GivePreviewItemByItemData(puppet, data)` then
  `AddItemToSlot(puppet, EquipmentSystem.GetPlacementSlot(item), CreatePreviewItemID(item))`.
  Then the head: `GiveItem` + `AddItemToSlot` of `Items.PlayerMaTppHead` /
  `Items.PlayerWaTppHead` by `puppet.GetResolvedGenderName()`.
- On the player (`EquipmentSystemPlayerData`, lines 58600–58836): a visual
  override is `GivePreviewItemByItemID(owner, item)` +
  `AddItemToSlot(owner, slot, CreatePreviewItemID(item), true)`; an equipped
  item with another look is `AddItemToSlot(owner, slot, item, visualItem)`;
  a hidden slot `AddItemToSlot(owner, slot, item, n"empty_appearance_default")`;
  and `OnItemAddedToEquipmentSlot(owner, item, opt garmentAppearance, opt appearanceItem)` /
  `OnItemRemovedFromEquipmentSlot` tell the engine about equipment changes.

### 13.462 The glamdoc's arm style is in V's look, its colours are the scene's (2026-12-24, `final-2.51.reds` and the 2.50 and 2.51 exes read, not run)

- `CyberwareCustomizationSystem` keeps the style (a switcher's name and
  index) and two colours. `SetIndexForCustomizationSwitcher`
  (`0x142196910` on 2.50) makes an option change of the character
  customization system, as a mirror does: the style is in the
  customization state, whose arms keys a look sends. A jacket with long
  sleeves changes the index (`PlayerPuppet.OnItemAddedToSlot`). [2.5-untested]
- `SetCustomizationParameters(enabled, primary, secondary)`
  (`0x1421967D0`; the call at `0x1423A3D98` on 2.51) hands the colours to
  the renderer for the whole scene (its vtable +0x168), no entity named:
  one pair of colours a game. A partner's styled arms would show ours.
  [2.5-untested]
- That call (2.51's wrapper `0x1423A3CB0`) keeps nothing itself: scene, enabled
  and the two colours go to the renderer. What a save has is the script's own
  `savedData`, which every change is written to before it is handed over
  (`RestoreCyberwareCustomization`,
  `OnSaveAndApplyCyberwareCustomizationColorRequest`). [2.51-offline]
- Of 94 arm meshes looked at, 38 name it, all of a brand (`pimp_chrome`):
  `metal_base_cyberware_customization.mt`; no plain arm, holstered or drawn,
  does. [2.51-offline]
- The material of a brand's plates, `metal_base_cyberware_customization.mt`
  (Arasaka's blades), has a mask for the two colours (`CWCustomizationMask`) and
  no colour of its own but `CWCustomizationDebugPrimary`, `…Secondary`: a body
  has none to be given. [2.51-offline]

- Twelve of the styles have an index of their own for long sleeves
  (`…_longsleeved` options: mantis 14 to 19, monowire 11 to 13, `strongarms`
  11 and 12, launcher 8, on both bodies), with other third-person parts than
  the short one's. `SetIndexForCustomizationSwitcher` changes the option at
  once, in the call. [2.51-offline]

### 13.499 A held arm cyberware's meshes are on the holder's own component list (2026-12-24, two games on 2.51's `pair-arms`; the arms entities of the 2.51 archives read)

- **Seen** [2.5-verified]: with `Items.MantisBlades` in a puppet's
  `WeaponRight` slot, the puppet's `GetComponents()` holds the item's
  skinned meshes (`a0_003_ma__mantisblade_left`,
  `a0_003_wa__mantisblade_right_blade`…) beside its look's
  (`a0_003_ma__mantisblade_holstered_right`…); so with
  `Items.StrongArms` and `Items.NanoWires`. `Toggle(false)` on them takes
  the drawn arms off the screen.
- **Told apart by name** [2.51-offline] (the part entities of the 207 arms
  `.app` files under `player_base_bodies\appearances\arms`): the holstered
  ones say `holstered`, `photo_mode`, `photomode` or `cableless`, the plain
  arms `a0_000_…`; the drawn ones none of those, but
  - `a0_003_ma__mantisblade_holstered_left4371`, `…_right4021` (styled
    blades) and `a0_006_wa__launcher_holstered_right` are in both;
  - a woman's drawn monowire, and a styled one of either, has only
    `a0_002_wa__monowire_whip_l_cableless`/`_r_cableless`, the holstered ones'
    names, and no `a0_002_wa__monowire_whip_l` (on her body in `arms-woman`,
    2026-12-26 [2.51-tested]); a man's
    plain one `a0_002_ma__monowire_whip_l`/`_r`;
  - a woman's plain arms are `a0_001_pwa_base_hq__full` and `…full8640`, not
    `a0_000_…` as a man's `a0_000_ma_base__full_ag_hq…`: `a0_001_` is hers and
    the personal link's, never an item's;
  - the wraiths' monowire is one file for both, and barghest's holstered
    gorilla arms (a man's) are named as the drawn ones: their holder's own
    arms stay on under the item's.
- **What unfolds the blades** [2.51-offline] (`a0_003__mantisblades.ent`,
  its graph `anim_graphs\melee_cyberware.animgraph`, read with
  `tools/archive/cr2w.py`): the item runs a graph of its own on a rig of
  its own (`…_mantisblade_skeleton.rig`, `l_blade01_JNT`…). It enters
  "Equip" while the feature `rightHandItemHandling`'s `itemState` is 1 or
  less, goes on to "Ready" at that clip's `equip_end`, and from any state
  at the event `ForceReady` or the wrapper `PhotoModePauseAnim`;
  `equipUnequipItem` is its other input of that kind. A V's equipment
  state machine sends it (`HandleWeaponEquip`); nothing does to an item on
  a puppet, and its blades stayed folded (seen, `pair-arms` 11:28). Sent
  by `TandemArms.Unfold` to the item: heard by nothing we could see, the
  blade 0.13 m from the wrist before and after [2.5-verified]. The rig's
  own reference pose has the blades out: `l_blade04_JNT` 0.40 m from
  `l_wristSuspension04_JNT`, what the blade hangs from [2.51-offline]. Its component `fx_slots` has
  `mantis_main_L` on `l_blade04_JNT` and `L_Light6_RimHand` on
  `l_wrist01_GRP`: `TandemArms.Reach`.

### 13.500 The character creator's options, read offline: what a look's keys are, for each body (2026-12-24, 2.51 archives and the exe read, not run)

- **Where**: `base\gameplay\gui\fullscreen\main_menu\{female,male}_cco.inkcharcustomization`,
  with Phantom Liberty `ep1\gameplay\gui\fullscreen\main_menu\{female,male}_cco_ep1.inkcharcustomization`
  (`gameuiCharacterCustomizationInfoResource`): groups of option names
  (`headGroups`, `bodyGroups`, `armsGroups`), the options (resource `.app`
  and the appearances in it), `perspectiveInfo`; the three starts in
  `ui_character_presets\ui_preset_{female,male}_{corpo,street,nomad}.charcustpreset`
  (option, active, index). A look key is the FNV-1a 64 of an option's `.app`
  path and of the chosen appearance's name: all 15 keys recorded from a real
  man's V are found so. [2.51-offline]
- **ArchiveXL renames three of them**: its `PlayerCustomization{Eyes,Lashes,Brows}Fix.xl`
  give eyes, lashes and brows an `archive_xl\…\{he,hel,heb}_000_{pwa,pma}__basehead….app`
  of each body. A key of them names nothing in a game without ArchiveXL
  (a release brings it). [2.51-offline]
  One V's look is read under ArchiveXL's names first and under the game's
  after its first style change, the appearances' names the same (two runs,
  2026-12-28; why is not known): `puppets::SameLook` and `ArmsAlone` take
  them for one. [2.51-tested]
- **A woman's arms**: her options have no group `holstered_default` (a man's
  do) but `holstered_default_tpp` and `_fpp`, which `perspectiveInfo` maps it
  to; the arms getter (`0x1430D13B0`, its lookup `0x1430D1C40`) goes through
  that map with the third-person flag, so the name tandem asks for gives
  both bodies their arms. [2.51-offline]
- **She alone** has `lifted_feet` and `flat_feet`: `l0_000_base__full.app`,
  whose part is the whole body's entity once more, and the bare flat feet
  (`l0_000_pwa_base__cs_flat`). tandem sends both; the game's own feet
  controller shows one at a time. That a puppet shows no foot too many is
  [unverified] (`partner-woman`).
- **Not in the keys**: the face's shape (`eyes`, `nose`, `mouth`, `jaw`,
  `ear`), `breast` and long nails are `gameuiMorphInfo`, morph targets, not
  appearances: the getters add an appearance alone per key. [2.51-offline]
  Where they are and how they are put on: §13.501.

### 13.501 A V's face shape and breast size: where the state keeps them, how they go on a body (2026-12-24, the 2.51 exe and archives read, not run)

- **In the customization state** (`gameuiCharacterCustomizationState`, vtable
  `0x14494EEF0`), beside the appearances the look's keys are made of: arrays
  of `gameuiCustomizationGroup` (0x28 bytes: name, `customization`,
  `morphs` at +0x18) for the head at +0x70, the body +0x80, the arms +0x90,
  under the lock +0x40; `gameuiCustomizationMorph` (0x20 bytes) is a
  `regionName` (+0x10) and a `targetName` (+0x18). No getter copies them:
  the virtual slots +0x1C8, +0x1D0, +0x1D8 (`0x1430D15A0`, `0x1430D1640`,
  `0x1430D16E0`) put a group's on an entity (`0x1430D1CB0`: its first
  `entMorphTargetManagerComponent`, every target at weight 1).
- **The regions** (`*_cco`): `eyes`, `nose`, `mouth`, `jaw`, `ear`, targets
  `h011` to `h215` for a woman and `h205` for a man (`h`, the slider's
  position, the region's digit; position 0 has none); `nails_l`, `nails_r`
  (long nails); a woman's `breast` (small and big have a target, the middle
  one none); the genitals' size, which tandem leaves out with their group.
  The same in the base game's and Phantom Liberty's.
- **The manager** (`ApplyMorphTarget`, 633871992, `0x1417D7EA0`; Codeware's
  `Entity.ApplyMorphTarget(target, region, value)` calls it): keeps
  {target, region, weight} at +0x98 and its mesh components at +0xD8, gives
  each what it has; a region's other targets are scaled down so that the
  region's sum is at most 1, so another target at 1 takes the place of the
  first, and None at 1 empties the region. A mesh component that comes later
  is given all it keeps (`0x1417D7C60`): once per body is enough, a garment
  or a head still loading takes it as it comes. Both puppet templates
  (`player_{wa,ma}_tpp_cutscene.ent`) have the component.
- [2.51-offline] for all of it; on a puppet: [unverified] (`partner-face`,
  `pair-face`).

### 13.502 The arm launcher drawn: V's clips move the left arm alone, and the launcher's own graph holds it open when told nothing (2026-12-24, the 2.51 archives read: anims decoded, not run; two games' stills)

- **The clips** (`base\animations\cyberware\launcher\pma_launcher.anims`, on
  `player_man_skeleton.rig`): `cw_charge`, `cw_charge_loop`, `cw_safe`,
  `cw_action_normal`, `cw_unequip`, `melee_first_equip` have no key for
  `RightArm`: it stays in the rig's reference pose, straight out to the side
  (the hand 0.74 m aside at 1.49 m), out of first person's sight.
  `cw_charge_loop` holds the left hand 0.48 m ahead of the shoulder's line, a
  little under the eyes, the wrist bent down under the launcher.
  [2.51-offline] Our pose stream showed just that on a puppet (`pair-arms`
  17:34): the right arm out, the left one aimed. [2.51-tested]
- **Decoding** (`animAnimationBufferCompressed`, a chunk at `dataAddress`):
  `numAnimKeys` keys of 10 bytes (time, bone word, three u16 for -1 to 1),
  `numAnimKeysRaw` of 16 (three floats), `numConstAnimKeys` of 16, then the
  tracks; the bone word: 13 bits of bone, 2 of kind (0 place, 1 turn), the
  sign of w. A turn v is (v·sqrt(2 - v²), 1 - v²). [2.51-offline]
- **The launcher** (`a0_006__launcher.ent`: `a0_006_ma__launcher.rig`,
  `cw_launcher_ma.anims`, `left_hand_cyberware.animgraph`): its graph's
  "READY" plays a clip by the feature `LeftHandCyberware`'s `is…Action` and,
  with none set, the rig's reference pose, where the launcher is open as in
  `cw_charge_loop` (its base 2.5 cm over the forearm's bone; folded: 2 cm
  under), only its round further back. So a puppet's, told nothing, is open,
  unlike the mantis blades' (§13.499). [2.51-offline] Not seen: the partner
  wore a coat, whose sleeve covers the forearm to the wrist. [unverified]
- **Drawn at a friendly, it goes away after 2 s**: `LeftHandCyberwareSafe` is
  entered when the drawing V aims at a friendly (`IsAimingAtFriendly`: in
  combat too, unlike a gun's safe), in the scanner's vision, stunned or in a
  safe zone, and ends in `Unequip` after 2.00 s, the button held or not. Out
  and charging it stays, whatever it points at: let go at a friendly, it is
  put away unfired. The flag is read again only as the look-at object changes.
  A partner's puppet is a friendly, as a companion is. Seen in
  two `pair-arms` (2026-12-26, the `hands:` line's `left arm`): our V under
  the crosshair, 4 then 1 (Safe), away 2.1 s after; turned 30 degrees aside,
  4 then 5 (charging) for the 12 s its button was held. [2.51-tested]

### 13.503 The impostor component: V's cutscene body copies what our V has in its slots (2026-12-24, the exe and the templates read; two games' logs)

- **Where**: `gameImpostorComponent`, in `player_ma_tpp_cutscene.ent` and
  `player_wa_tpp_cutscene.ent`, the puppets' templates. The game has the same
  bodies without it: `player_{ma,wa}_tpp_cutscene_no_impostor.ent` (a man's
  differs by that component alone; a woman's also has no
  `gameuiCharacterCustomizationHairstyleController`, and one animated
  component more). [2.51-offline]
- **What it does**: attached (`ImpostorComponent_OnAttach`, 4002093843), it
  takes the local player, puts each item of its slots in the body's own by
  the transaction system, and listens to those slots
  (`gameImpostorComponentSlotListener`): an item added is given to the body
  and put in the same slot, one removed is taken out. A slot in
  `slotIDsToOmit` (+0xB8) is passed over in all three. `isCharacterReplica`
  (+0xB2) limits the attach to one kind of entity, not read. [2.51-offline]
- **Seen**: on the game whose V drew mantis blades, gorilla arms, monowire
  or launcher, the other V's puppet held the same item 60 to 170 ms later
  and until it was put away, while that V's game said `none / none` (twelve
  draws of twelve, `pair-arms` 17:33); a gun and fists too, until the next
  `Held` put the hands right (`pair-hand-grip` 2026-12-21), though not every
  time (fists, `pair-arms` 17:33:03: not seen). [2.51-tested]
- **The holstered arms** (`RightArm`: `Items.HolsteredFists`, or the
  cyberware's `holsteredItem`, entity `holstered_arms`): the item shows its
  `appearanceName`'s group of the customization (`holstered_default`: the
  arms, nails and personal link; `holstered_mantis`…). Taken out, it takes
  those appearances off the body, a look's same ones too. `pair-arms` 19:36
  with the two weapon slots alone left out: a partner with a launcher in its
  look showed 11 parts beside our plain arms, 3 (its launcher's) as our V
  drew, its nails and link gone with ours; one with plain arms, none at all.
  [2.51-tested] for the parts, [2.51-offline] for the groups
- **The arms controller** (`gameuiCharacterCustomizationArmCyberwareController`)
  reads the body's own `WeaponRight`, `WeaponLeft` and `RightArm`: only items
  whose record `isCustomizable` (arm cyberware and holstered arms, no gun)
  and the visual tag `hide_ArmCyberware`; with none there it changes nothing.
  [2.51-offline]
- **A body that copies nothing**: the game has records for it
  (`Character.TPP_Player_Cutscene_No_Impostor_Male`). Ours keep the template
  and leave out all the slots of `Character.Player_Puppet_Base` (23): the
  woman's no-impostor template differs elsewhere. On a puppet: [unverified]

### 13.517 Drawn arm cyberware on a body: our own V's sex alone (2026-12-26, both exes and the archives read; not run)

- **The weapon items have no mesh.** `ep1\characters\cyberware\player\a0_00{2,3,5,6}__*_ep1.ent`
  hold an animated skeleton, lights and effects; the records of the four
  (`Items.MantisBlades`, `StrongArms`, `NanoWires`, `ProjectileLauncher`)
  have no `appearanceName` and no `appearanceSuffixes`: nothing asks for a
  `_TPP` or a `&Female` look. [2.51-offline]
- **The meshes come from the body's
  `gameuiCharacterCustomizationArmCyberwareController`** (vtable
  `0x14317da10` on 2.50; the same component with the same properties in both
  puppets' templates). For an item drawn it takes a group of the
  customization (`unholstered_mantis`, `_strong`, `_nanowire`, `_launcher`)
  and gives the keys of that group to the appearance changer (386815609, as
  tandem's looks), the group before it as the old keys, in one call.
  [2.50 code read]
- **Whose customization**: as it starts (4190576795, `0x1431FB4F0` on 2.51) it
  compares the body's own gender (its record's `genders`) with Male and asks
  the customization system for the state of that sex (vtable +0x1F0,
  2330602565, `0x1430D56D0`): our own V's state when it is of that sex,
  else null, and then the controller does nothing at all. So all four fail
  on a woman's puppet on a man's game and on a man's on a woman's.
  [2.51-offline] Seen for a woman's monowire and launcher (three scenarios,
  2026-12-25). With the keys below asked for by us, `arms-woman` had the
  hands of all four on her body. [2.51-tested]
- **Its two parts**, +0xF8 (its default group, `defaultGroupName` +0xE0) and
  +0x160 (the drawn one's, the group's name +0xC8): §13.520.
- **The groups** `unholstered_*` have no third-person name of their own: the
  getter gives the same keys for both views. A brand's option keeps the base
  one's skin (`__base.app`) and brings its own `cyberware_01`, with one look
  a sex (`male`, `female`); its wire has both in one, by skin. The monowire's
  group has the look's plain nails too (a woman's: first person's).
  [2.51-offline]
- With the item, before any key of ours, a second set of plain arms comes on
  the body in the first skin (pale hands on a dark woman while her drawn arms
  were dark, until every `a0_001_` part was switched off with her own).
  [2.51-tested] Whose key brings it: not read.
- The drawn blades and launcher poke through a long sleeve at the elbow and
  forearm, on a man by the engine's own way as on her. [2.51-tested]
- For a body of our V's sex the arms are in **our V's skin, nails and
  style**, not its player's. [2.51-offline]
- **The keys** (both creators, options with no brand): `arms\mantisblade`,
  `arms\strong_arms` and `arms\launcher` have `a0_000_unholstered_*__base.app`
  and `__cyberware_01.app`, the monowire
  `arms\monowire_whip\a0_000_unholstered_monowire_whip.app` alone, each with
  `female__SKIN` and `male__SKIN` for the creator's twelve skins, named as
  the torso's `t0_000_p{w,m}a_base__SKIN`. The drawn blades' and launcher's
  nails apps name their appearances as `a0_000_base__nails.app` does.
  Core's `puppets::DrawnArmsKeys`. [2.51-offline]

### 13.519 A V's chosen breast size shows on a bare chest alone (2026-12-26, the 2.50 exe and the archives read; a film of two games)

- **Seen**: a woman's puppet with the creator's corpo shape (`breast`
  `t0_000_wa_base__full_breast_big`) in `Items.FormalShirt_02_basic_03` and
  `Items.FormalJacket_04_basic_02`: two round patches of her skin through
  both, from the front and the side. [2.51-tested]
- **The option `breast` is a morph alone** (group `breast`, no appearance);
  the garments are cut for the default one. [2.51-offline]
- **`gameuiCharacterCustomizationGenitalsController`** (vtable `0x14317dcc0`,
  in both puppets' templates, `upperBodyGroupName` `breast`,
  `bottomBodyGroupName` `genitals`) puts the group on, or takes it off, as
  the slots change (`0x140759cb4`; what it asks: `0x14075639c`). The upper
  one is off while an item is in `AttachmentSlots.Torso` or `Chest`, or one
  worn has the visual tag `hide_T1` or `hide_T2`; the bottom one while one is
  in `Legs` or `UnderwearBottom`, or has `hide_L1` or `hide_Genitals`.
  [2.50 code read]
- As the arms' (§13.517), it works from our own V's state of the body's sex:
  a bare puppet of our V's sex gets ours (until §13.520's hooks), one of the
  other sex nothing. [2.50 code read]
- `gameuiCharacterCustomizationFeetController` (`0x14075bc20`) shows one of
  `lifted_feet` and `flat_feet`: lifted while a thing is in the slot it asks
  (`Feet`) or has the visual tag `hide_S1`, flat with none. A puppet's look
  has both keys, so a barefoot woman showed both until 2026-12-26
  (`puppets::SplitFeet`). [2.50 code read]

### 13.520 V's cutscene body puts our own V's look on as it starts (2026-12-26, the 2.51 exe read; logs of 2026-12-24)

- **The controllers** in both of V's cutscene templates:
  `gameuiCharacterCustomization` + `BodyController`, `HairstyleController`,
  `FaceController`, `BeardController` (a man's), `NailsController`,
  `FeetController` (a woman's), `GenitalsController`,
  `ArmCyberwareController`. [2.51-offline]
- **As they start** each asks the customization system for the state of the
  body's own sex (its record's gender; vtable +0x1F0): our V's when it is of
  that sex, else null. The body controller (`0x1431F9010`, 1582048687) puts it
  on the whole body (`0x14176DE60`), or does nothing on null. The others fill
  their parts (`0x1431FB4F0`, 4190576795, called by those starts alone); hair,
  face and beard then schedule their group's keys at once (`0x1431FD620`).
  [2.51-offline]
- **A part**: a lock +0x08, busy +0x10, the state it shows +0x14 (1 off, 2
  on), the appearance changer +0x28, the customization +0x30 and the body
  +0x40 (weak handles). A slot's change (`0x1431FB740`, 294729374, then
  `0x1431FB7A0`, 1239562427) and the customization's (`0x1431FBB50`,
  1707758916: a mirror's) do nothing with +0x30 or +0x28 empty. Parts at: feet +0xD0, +0x120; breasts and genitals +0xE0, +0x130;
  nails, hair, face, beard +0xC8; arms +0xF8, +0x160 (their start
  `0x1431FFE10`, 2741119205). [2.51-offline]
- **Seen**: a man's puppet on a man's game (four logs, `puppet parts`) had
  each mesh of head, hair, body and arms twice; a woman's on that game its
  head and hair once. [2.51-tested] The arms' second set was the impostor's
  (§13.503), left out since that evening; head, hair and body stayed twice
  (2026-12-26 19:00), and are there once with the two starts hooked (four
  bodies, 19:21). [2.51-tested]

### 13.521 A thing in a slot puts its customizable parts' look on the body from our own V's customization (2026-12-27, the 2.51 exe read; two games' logs)

- **An arm cyberware's meshes are its parts'**: part records with
  `isCustomizable` and an `appearanceName` that is a customization group:
  `unholstered_mantis`, `elemental_mantis_base`… (TweakDB). [2.51-offline]
- **Where**: `0x142565630` (3484229115), the step of a slot's thing that puts
  its look on the holder, and takes it off (its second argument). The job has
  the groups' names (+0xB8, count +0xC4; gathered by `0x1424F16F0`, a part at a
  time), its sex (+0x118) and the holder (its vtable +0x58: a handle). For
  each: the state of that sex (vtable +0x1F0) and the group's keys; on null
  the game's default arms (+0x290: a pale plain pair, §13.517's second set) or
  head (+0x280). With no group: neither. [2.51-offline]
- **So** a body of our V's sex gets our drawn arms by this way too, whatever
  its controllers were given (§13.520); the other sex gets plain pale arms and
  no blade, no cable. [2.51-offline]
- **Seen**, with §13.520's hooks and our own keys on a dark man of a brand
  (`arms-man`, 2026-12-26 19:25, 2026-12-27 06:34): `whip1_l` and every part of three arms
  twice, a brand's set and a plain one; of the monowire our V's hands alone
  shown (`a0_002_ma__monowire_whip_l`), his (`a0_002_wa__…_cableless`) hidden as
  his own: pale. A woman's blades: hands, no `_blade` part. [2.51-tested]
- **With the step hooked** (its count set to 0 for a partner's puppet): one
  set on a man and a woman, plain and of a brand, on a man's game; blades and
  cable there, a dark man's plain arms dark (`arms-man`, `arms-woman`,
  2026-12-27 06:54 to 07:01). [2.51-tested]
- **A holstered monowire's hands and a brand's drawn ones have one name**
  (`a0_002_wa__monowire_whip_{l,r}_cableless`), two meshes: the plain
  holstered `.ent` also has `…_l_cableless4788`, a brand's `…1231`. Both showed
  on a branded man (`arms-respawn`, 2026-12-27 07:19). [2.51-tested]
- **A brand's plates hide the skin**: Arasaka's blade arms, the Mox's fists
  and Darra's launcher have appearances `male` and `female` alone, no skin's
  (the Mox's mesh names `arm_01_ca_pale` itself); a brand's monowire has one a
  skin. [2.51-offline]
- **V's own third-person double** (`gameTPPRepresentationComponent`) asks the
  same of the customization by code of its own (`0x141F81F80`, 3921300146, and
  `0x141F7F930`): only our V has that component; a hook there did nothing for a
  puppet (2026-12-27). [2.51-tested]
- **`elemental_*`**: a group an arm and a damage, each with a brand's variants;
  resources `a0_003__mantisblade\appearances\a0_003_wa__mantisblades_edge.app`,
  `a0_002_wa__monowire_whip_cable.app`, `a0_005_wa_strongarms_knuckles.app`,
  `a0_006_ma__launcher_fragment.app`, appearances `male_base`,
  `female_thermal`… [2.51-offline]
- **Nothing found changes a coat as an arm is drawn**: photo mode's script puts
  the arm on V and takes the holstered ones off, no garment asked
  (`PhotoModePlayerEntityComponent`); garments' `appearanceSuffixes` are the
  body's gender, the camera, the hair and `Partial`, none an arm's; the arms
  controller's choice (`0x143200480`) only asks what is worn for the tag
  `hide_ArmCyberware`, and with a drawn arm keeps that arm on. So blades through
  a sleeve and a launcher under one are the game's own look; its answer is a
  style's own long-sleeved version (§13.462). [2.51-offline] Our V in photo mode
  in a coat, beside a partner: not looked at. [unverified]

### 13.516 The meshes of a V's head, by component name and class (2026-12-24, every option of both creators read offline, up to four appearances of each `.app`; two puppets' logs)

- **Where**: the puppets' templates (`player_{ma,wa}_tpp_cutscene.ent`) have
  no mesh: all come with the look's keys (§13.500) and the slots' items. The
  `.app`s of the head groups `TPP`, `face`, `hairs` and `beards` hold the
  head's. [2.51-offline]
- **Most of a face is `entMorphTargetSkinnedMeshComponent`, under names that
  say nothing**: `h0_000__basehead.app` (the head itself, a man's and a
  woman's) has `MorphTargetSkinnedMesh6675`, `7243`, `7561`, a
  `t0_000_{pma,pwa}_base__full_seamfix` (`entSkinnedMeshComponent`, the skin
  under the neck) and `ht_000_{pma,pwa}__basehead`; lips `…1265`, others
  `…2004`, `…5012`; face tattoos `morph_{m,w}__tattoo_NN`, piercings
  `i1_000_{pma,pwa}__morphs_earring_NN`, eyes and lashes both
  `he_000_pma__basehead`, brows `heb_…`, make-up `hx_…`, stubble `beard…`.
  Hair is `entSkinnedMeshComponent` `hh_…` (one is a garment mesh).
  [2.51-offline]
- **On a puppet**: a woman's, logged: `ht_000_pwa__basehead
MorphTargetSkinnedMesh7243 MorphTargetSkinnedMesh7561
t0_000_pwa_base__full_seamfix MorphTargetSkinnedMesh2004 …`. [2.51-tested]
- **The body's own morph target meshes**: `t0_…`, `tx_…` (tattoos), `i0_…`,
  `a0_…` nails and `MorphTargetSkinnedMesh0531` (`TPP_Body`). No other name
  of the 464 read is on the wrong side of "a morph target mesh not of the
  body's names, an `h…_` name or the seam is the head's". [2.51-offline]
- **A garment's meshes are on the puppet's own body, not on the item's**
  (`optics-look`: a cap's hair, `short`, among them). [2.51-tested] Every
  `.app` of the clothing factories read (`base` and `ep1`
  `factories\items\clothing.csv`, up to twelve appearances of each): caps, hats
  and scarves (`h1_*.app`) bring the hair that shows under them, named
  `short`, `long`, `long2`, `buzz`, `dreads`; facewear has `f1_…_shadow`,
  `{pma,pwa}_dec` and one `i1_020_{pma,pwa}_neck__goggles`. On the body under
  names with no area: `i1_…` gear, `SkinnedMeshNNNN` (trousers, boots,
  jackets), `cuff`, `shadowmesh`. [2.51-offline]
- **Seen**: a partner's eyes with those names left out of the hide: walking,
  two eyelid rims and a strip of the face from inside, its skin culled from
  behind (`optics2`). That they are the head's mesh is inferred, not
  switched off one by one. [unverified]
- An `IComponent`'s `appearancePath` (Codeware) should be the `.app` it came
  from; not read on a puppet. [unverified]

### 13.528 A look's key whose resource is no appearance: the engine dies

Read in the 2.51 exe (offline), from the appearance changer's schedule
(386815609, 0x14075D354) down. [2.51-offline], not run in game.

- One job loads every key's resource (`EntityBuilder_LoadAllCustomAppearance`,
  0x140A0D5CC), one per key looks its appearance up
  (`EntityBuilder_LoadCustomAppearance`, 0x140BA59DC). There:
  - a load that failed (the token's +0x5C) is skipped: a path nobody has is
    harmless;
  - a loaded one is taken as an `appearanceAppearanceResource` by a checked
    cast (0x140199C64: the class 0x143BC31D8, whose getter is the first slot
    of that class's vtable 0x14303F3F0): null for any other class;
  - the lookup (0x140199AC8) is then called on it with no test: it takes the
    lock at +0xF0 of a null.
- So the path of any file of the game that is no `.app` (a mesh, an entity),
  sent as a piece of a V's look, ends every game that dresses that V.
  `ResourceDepot::ResourceExists` says only that there is such a file.
- Both the changer and we load by the same call (`IssueLoadingRequest`,
  0x1403E7240), so ArchiveXL's virtual `archive_xl\…` pieces (eyes, lashes,
  brows) come to us as to it. `ResourceExists` alone does not know them: 60
  kept logs say "does not see our own look (11 of 15 pieces)", 9 "15 of 15".
- `lookkind.cpp` loads each piece by path first (the loader's request, as
  conversations and lipsync do) and reads its class.

### 13.530 A person's look that is a family's first: one of the family is rolled as the body is built (2026-12-27, the 2.51 exe and the appearance files read; two screens of one street)

- **Seen**: one walker in orange on one screen, grey and green on the other,
  both games naming its look the same. [2.51-tested]
- **Families**: a look in a person's `.app` may have children
  (`parentAppearance`, the definition's +0x38; its own name +0x30): 102 of
  532 files, some 904 firsts, 3,083 children (2,423 of them passers-by). Of
  1,511 bodies in two nights' logs 403 (27 %) were named by a first, 10 by a
  child. The cars': §13.560. [2.51-offline]
- **The roll**: `0x1418791A0` (2956074170: the resource, where the name goes,
  the look), a uniform pick among the look and its children whose +0xE0 is 0,
  from the thread's own generator. One caller: the job that builds an
  entity's appearance, `0x1418D3550` (368711144; its work: the builder +0x00,
  the template's appearance +0x18, that one's name in the `.app` +0x10). [2.51-offline]
- **The request** (the builder's +0xA0): the entity's id +0x20, the look
  +0x28, the variant +0x30, whether to roll +0xCB. A variant it already names
  is taken if it is one of that look's children, else the job rolls; what was
  drawn is written back to +0x30. So a body streamed in again keeps its own.
  The look itself, named there, is no child: it is rolled again. [2.51-offline]
  In game each of 101 and 384 copies was built in the variant named for it, the
  first time (`pair-people-looks`, 2026-12-27). [2.51-tested]
- **The builder may be gone as the job runs.** The job looks at "called off"
  first (work +0x08, its +0x5C), then takes a weak handle to the builder (work
  +0x20, the count +0x28; 0: it returns) and only then reads it; it lets go by
  2816742918 (true: the last), 2574584325 and 1100747769. [2.51-offline] Seen
  with the count 0 and a triangle list in the builder's place: our hook read
  first, and a partner's game died (`pair-regroup-seated`, 2026-12-28 00:59).
  [2.51-tested]
- People's `.ent` files list no child (0 of 96 looks in three read): one
  cannot be spawned by its name, and `GetCurrentAppearanceName` answers the
  first. [2.51-offline]

### 13.531 The gorilla arms have a rig of their own, and a forearm in one piece with the hand (2026-12-27, the meshes, the rig and a coat of 2.51 read; `arms-sleeves` 13:33)

- **Seen**: below the elbow of a hanging arm, their skin through
  `Items.Coat_01_basic_03`, plain or styled; the coat off and on again changes
  nothing. Chunk 4 of `a0_005_ma__strongarms_l` (3 of `_r`) off cures it and
  takes the wrist's band and the thumb's base with it. [2.51-tested]
- **Pieces** (the man's left): 1 the upper arm to 2 cm below the elbow, 14 to
  17 the rings there, 2 the inner arm and 4 the forearm's skin, both from the
  elbow to the palm; a styled pair's (`…_mox`) 12 and 13 two plates of the
  forearm alone, 13 up to 9 mm outside the coat in the bind pose. Each arm is
  drawn by two components with opposite `chunkMask`s. [2.51-offline]
- **The rig** `a0_005_ma__strongarms.rig` (both bodies'; 170 bones):
  `l_plate_a`, `_b`, `l_plate_up_a`, `_b`, `l_plate_dn_a`, `_b` and
  `l_forearmTwist01_JNT` hang from `LeftForeArm`, `l_elbow_bend_A_mscl_JNT`
  and `_B` from their offset; nothing hangs from any of them. The forearm's
  skin is on them (the plates all of it from a quarter of the way down), the
  coat's on the body rig's (`l_Wrist_0_JNT`…). [2.51-offline]
- At 0.7 (plates) and 0.3 (twist, elbow) of their size the least room under
  that coat goes from 8 to 17 mm below the elbow; past the wrist nothing moves.
  In game the arms are drawn so, and nothing comes through a man's three long
  sleeves (`arms-sleeves` 14:04). [2.51-tested] A woman's sleeves are tighter:
  her suit's (`t2_103_pwa_jacket__agent`) is 38 to 45 mm from the axis, a man's
  coat 50 to 64, and at those sizes 6 to 9 mm were left: skin and the
  mechanism inside (`…_int_l`) came through it. [2.51-tested] The plates'
  bones are brought to the axis too, and the twist's turned inward
  (`sleeves::kForearms`): 17 mm in his coat and 12 in her suit from below the
  elbow to the cuff, 14 and 2 to 6 at the elbow itself. [2.51-offline] In game
  no skin comes through on either body (`arms-sleeves` 15:43 to 15:46).
  [2.51-tested]
- **A bone the body's rig has by the same name is one with the body's**: the
  elbow's (`l_elbow_bend_A_mscl_JNT`, `_B`) turned inward pinched every sleeve
  to half its width there (14:58). The plates, the twist, the pistons and the
  muscles are the arms' own. [2.51-tested]
- **A garment's reach** to the side (`CMesh.boundingBox` in the bind pose; the
  elbow at 0.36 m): of the 112 torso garments with sleeves, a man's to the elbow
  or a little past it 0.38 to 0.474, to the wrist from 0.489; a woman's 0.38 to
  0.446 and from 0.451. `Coat_04_rich_02` ends at the elbow with a wide cuff
  (0.458, 0.416) and is tagged `LongSleeve`. A shirt under a coat may have its
  sleeves not drawn, its measure the same. [2.51-offline]

### 13.532 A styled arm's plates: their picture is light grey where a colour goes, and the engine takes one made at run time (2026-12-27, the files, 2.50 and 2.51 read; `arm-tint` 13:08 and 13:47)

- **The material's own pair is read by nothing**: `CWCustomizationDebug` 1 with
  a `…Primary` and a `…Secondary` on a copy of the material leaves the plates in
  the scene's pair, while the same copy with `CWCustomizationMask` black and a
  `BaseColorScale` shows it. So a material added to a loaded mesh, under a name
  an added `meshMeshAppearance` has for its chunks, is drawn. [2.51-tested]
- A mesh finds a material by name in `materialEntries` (its lock +0x218), first
  the entry's weak handle (`0x140DA4960`); an appearance has its mesh at +0x50.
  The mesh's own materials are let go when nobody shows their look. Every
  reader of the entries takes that lock; a load that ends (`0x140DA6467`) looks
  for its entry by number, within the size, and by name, and leaves one that has
  a material of its own. The appearances have no lock. [2.51-offline]
- **The plates** (42 pairs of picture and mask, every brand): `BaseColor` is grey
  (140 to 254) wherever a colour goes, to be multiplied by it; the mask is red
  for the first, green for the second, black on bare metal, skin and print, both
  sRGB. One piece mostly has both. [2.51-offline]
- **A texture made in memory**: a new `CBitmapTexture` (`setup` +0x54:
  `TCM_None`, `TRF_TrueColor`, `isGamma`) whose +0x88 is a new
  `rendRenderTextureBlobPC` (0xD0): header version 2 (1 or 2 are taken), `flags`
  bit 0 (else it is refused), one `mipMapInfo` a size, a row 4 bytes a pixel, the
  sizes one after the other, and in `textureData` the bytes as `raw` with state 2
  (loaded). `PostLoad` (2.51 `0x14061CC80`) makes the texture on the video card
  at once (its vtable's +0x158, +0x160 `0x14061CD90`), kept at +0x68; the game's
  own `fx_dirt_3x3.xbm` is such a file. [2.51-offline] In game the plates are in
  their player's colours (`arms-colours` 16:43, `pair-arms-colours` 16:54).
  [2.51-tested]
- `DynamicTexture` with an `ImageTextureGenerator` (+0x88; vtable +0x110, 2.51
  `0x1434613D0`, 3750239561, takes a PNG; `dataFormat` +0x58) has one size only and is uploaded a
  frame later: given at once, the plates were black. [2.51-tested] Not used.
- A `CBitmapTexture`'s data can be asked for again once it is on the video card:
  its blob (+0x88) has a deferred buffer (+0x78), `LoadRefAsync` (3857663888)
  gives a copy, whose +0x18 is set when it is there. [2.51-offline]

### 13.533 The parts of a body that hang from no other are gathered in a list of 192, with no check (2026-12-27, a dump of two games' styled arms at 16:56, 2.51 read)

- **The crash**: a write in `0x1417AD4E0` (2098209992), at `0x1417AD605`. As
  parts are put on an entity (its caller `0x1417A9FB0`) it goes through the
  entity's components (+0xA0, count +0xAC) and gathers each placed one
  (`entIPlacedComponent`) that hangs from no other (`0x1417A9040`, 2134974303: no
  `entITransformAttachment` that is on), to hang it from the body's root or
  skeleton: 16 bytes each on its stack, the count right behind the 192nd. The
  193rd overwrites the count with its own address, the 194th is written wherever
  that points. [2.51-offline]
- What an earlier pass hung (an attachment's +0x50, bit 2) is taken off first
  (`0x1417A9140`, 4011596609), so all of them are gathered each time. Both read
  the entity's list and nothing else of it; each part is looked at by itself. So
  a list can be handed over in stretches, and no part is left out. [2.51-offline]
- **Called several times for one body.** The root is a handle passed by address:
  it is read (`r13`: `[r13]`, `[r13+8]`, a count taken for each copy) and never
  written nor let go; the function's end lets go of the gathered parts alone.
  Each caller lets go of its own once, after it: `0x1417A9FB0` makes it at
  `[rbp+0x60]` (`0x140314F30`) and calls `0x140288DE0` on it at `0x1417AA17F`, the
  other (its call at `0x1417AB3E8`) on `[rbp-0x58]` at `0x1417ABCFE`. [2.51-offline]
- Nothing is done once a call: after the loop there is that end alone. Each part
  taken off (`0x1418154A0`) or hung (`0x1418152B0`) tells itself and the root, once
  each, as in one go. The root's list keeps its order as one is taken out
  (`0x1419019A0` moves the rest down) and a new one goes last, so after the last
  stretch it has the order of one go: what was there before, then the parts in
  the body's. In between, the parts of the later stretches still hang as before,
  where one go has none of them hanging. [2.51-offline]
- In the dump the 192 are 192 different parts, the count is the 193rd's address,
  27 more components were to come. By the timing it was our V, 0.17 s after a
  third glamdoc's style was put on it, its gorilla arms just drawn. [2.51-offline]
- **What filled it: our own V's parts pile up over changes of style.**
  `pair-arms-wear`, tint off, 18:31: 158 parts, 29 of them loose, at rest; then
  183/37, 192/40, 626/190 and 2120/687 after each `test style off`, most of them
  `fx_spawner` (147, then 221), which each knuckles file and the plain drawn
  arms have. A partner's body stayed at 151 to 175. [2.51-tested]
- The step that puts a thing's look on its holder and takes it off (`0x142565630`,
  §13.521) asks the customization's state for the group's keys both times: a
  style changed in between, it takes off keys that are not there and the first
  ones stay. There the style went 0.27 s after the holster. That each change
  multiplies what is there is not explained by it. [2.51-offline]
- **Only when the two overlap, and with no session** (one game, 18:49 to 18:59,
  the plugin loaded): 4 s between arms away and style off, eight rounds: 175
  parts, 41 loose at most, no growth; 0 s: 183/37 after the fourth, 398/114 after
  the seventh, 1478/474 and a crash after the eighth. Changed with the arms
  out, three times, does it too: 815 parts, then 1486 and a crash as a test reset
  took arms and style off together (2026-12-28 09:24). The 256 list
  again: the overrun count taken for a size, hence the assertion. So the parts
  guard cannot cure it; the style waits until the arms are away for 3 s
  (`TandemArmStyleWait`, a wrap of `RestoreCyberwareCustomization`, solo too): the
  game asks for one at each jacket put on or off, arms out or not
  (`PlayerPuppet.OnItemAddedToSlot`). From which gap on is not
  known, nor whether a load clears them. [2.51-tested]
- A style taken off with the arms away leaves its holstered arms beside the
  plain ones until the next draw: 37 or 41 loose parts by the style where V at
  rest has 29, the same in ten rounds, and 29 with none of them once drawn
  (2026-12-28). Twelve changes in a row with no draw do
  not add up: 29 and 41 by turns, 29 once drawn (`arms-style-undrawn`).
  [2.51-tested]
- A second list with no check: `0x141810360` gathers what hangs from one part,
  256 places, the count right behind; the crash at `0x14181043A` (18:32:24, 2120
  parts). A third end, at 1478: the engine's own assertion on an offset over 32
  bits. [2.51-tested]
- Barghest's holstered gorilla arms (`…_barghest__cyberware_01_tpp.app`) name
  their parts as drawn ones (`a0_005_ma__strongarms_l`), the only brand of the
  gorilla arms that does; its drawn hand has 25 and 24 materials, its holstered
  one 17 and 16, the plain one 18 and 17. [2.51-offline]
