# Loot

## Inside the plugin

- **Loot** (`scripts/tandem/Loot.reds`, decided 2026-11-18): **per-player
  loot.** Every corpse and container is looted by each player in their own
  game, rolled from its loot tables by that game's V (its level, its
  perks): nobody takes from the other, and a body one player emptied is
  still full for the other. No item crosses the network for a corpse: the
  host's loot never appears on a guest. The host's NPCs roll their loot
  when they die, as in solo; a guest's proxy, killed by the host's word,
  dies the game's way and its death rolls the guest's own loot from the
  real NPC's record (`NPCPuppet.OnIncapacitated` → `ProcessLoot`); a
  second later tandem checks that it did (and rolls it the save-load way
  if not). **Weapons** an enemy drops at death are part of its loot, so
  per player too: each game's corpse drops what its copy holds (sharing
  them would make players race for the enemy's gun). **Quest and
  important items are every player's for the session** (decided by the
  user 2026-11-18: no quest may break; narrowed 2026-11-19: a guest gives
  the host's quest props back when it leaves, see below): an item tagged `Quest` (quest items, their keys
  and shards) or a keycard (`Gen_Keycard`), wherever it came from, or an
  iconic item (the `IsItemIconic` stat) not bought at a vendor
  (`ItemPurchasedAtVendor`; until 2026-11-21 that exempted a quest item
  bought at a shop too; not yet run in game), that comes into a V's
  inventory goes into every other V's too (`SharedItem`), by the game's own
  item-add path and its pickup notification, unless that V has one
  already. **Not an item our V had before**, by its own id (unique items):
  one back from a weapons check, the stash or a trunk (`TandemLoot.Back`,
  queued before it moves), taken and given back by a quest, or out of a bag a
  V dropped is no news and no second copy (`Returns`; until 2026-12-26 a
  locker's give-back sent every iconic of that V to every player, thirteen in
  `hostworld-locker`'s trace of 2026-12-25, and an own iconic that came back
  after a partner had looted one of its kind was deleted as the gift's second
  copy). A guest's goes through the host, which gives it to its own V
  first, so the host's quests see it whoever looted it. The important
  items on a host NPC's corpse are also put on the guests' proxy corpses
  (a guest finds them where the host would); a second copy of an item
  co-op already gave is taken back out when it arrives. **A guest keeps
  the iconics; the quest props (tag `Quest`, keycards) are session
  items**: noted as they come in (`TandemLoot.QuestProp`,
  `TandemStorySystem.NoteSessionItem`) and removed from its inventory
  when it leaves the session, before it can save, because its own quests
  test its inventory for them (`quest-carryover.md`). A quest prop a guest
  takes from a **placed** container or the world while grouped is a quest
  interaction too (`story.md`, "Quest interactions"): the host's V takes
  the host's copy of it out of the host's world (its quest sees the item
  leave its object), the second copy co-op already gave taken back out as
  above. **Rewards**
  (quest and gig rewards: items, money, XP, street cred) are the story's
  `QuestReward`: the host's game pays its own V as in solo and every
  guest that took part gets the same reward record through
  `RPGManager.GiveReward`, once (Story.reds). When the host's body goes
  (streamed out, disposed), a guest's proxy corpse leaves what it still
  holds as a loot bag, as vanilla does for a disposed body. **Items a V
  drops on purpose** (the backpack or inventory menu) are shared world
  items, the host's: the dropper's game drops them in one bag as vanilla
  does and sends `WorldItem` (records, seeds for a unique item's stats,
  quantities, where); the host numbers it, keeps it for late joiners and
  sends it to everyone; every other game spawns a copy of the bag there,
  from the dropper's puppet. Picking a stack up is immediate and a claim
  to the host (`WorldItemTaken`): the host grants the first and tells
  everyone, who take it out of their copy; the loser of a race (two
  pickups within a ping) gives it back with a notice. When a guest's
  session ends, its copies of the others' drops go, and so does what is
  left in its own bags: the host keeps those drops (late joiners, anyone
  may take them), so a guest that keeps its own world (no trip home) had
  them twice, one each (until 2026-12-14). The host keeps every bag, its
  copies of the guests' too (until 2026-12-16 it emptied those: a guest's drop
  or a can it paid for, never picked up, was then in no world); a guest's
  drop the host never numbered (its record of 256 bags full: `loot not
shared`) stays in the guest's world. A claim's answer is waited for
  before a bag is forgotten, and a stack another player took that our V
  picked up between two reads (0.25 s) goes back from our V as a lost race
  does (both kept it until pass 6). A guest's bag out of its world at the
  session's end is emptied when it comes back (`Leftovers`). Important
  items arriving in our V's inventory are queued by its callback and
  handled on the loot tick (`TakeAdded`). **The host's own save load**
  inside the session: the bags its V dropped (and its machines') are
  taken by nobody for everyone (`WorldItemTaken` to nobody: its pack is
  the save's again, the items would have been twice), the others' kept
  and shown to its new world (`Endpoint::OurRecordsAnew`; read offline,
  not run). **A guest's own save load**: every bag lying in the session
  is shown to its new world from its endpoint's copy of the host's word
  (`Endpoint::KeepWorldItem`; pass 4, read offline, not run); those its V
  dropped in the session wait for the trip home's verdict, at every load: shown when its
  V is given the record they left, else claimed and given to nobody (its
  pack, a save's from before them, holds the items: `Endpoint::OurBagsAnew`,
  [`progression.md`](progression.md), "Own bags after a load"). Mock player
  `--drop-item`, `--take-items`, `--remove-corpses`, `--loot-quest`;
  scenarios `loot-drop`, `loot-corpse`, `loot-quest`.
  **A vending machine's sale** (research `devices.md` §13.343; built
  2026-12-11, not run in game) is a world item too, with its machine
  (`WorldItem.machine`, the machine's entity id; protocol 47): the
  game whose machine dropped it, as vanilla does, sends it
  (`Vendor.DispenseItemFromVendor` wrapped: what left the machine's stock
  across the call is what fell, the dispense's own test; vanilla takes the
  money first and drops only what the stock had, so "paid" alone is no
  drop; `MarketSystem.OnDispenseRequest` is wrapped only to mark the
  dispense paid, `Vendor.tandemPaid`); every
  other game has its own copy of that machine drop it, the machine's own
  `SpawnItemDrop` from its inventory and its fall's sound
  (`VendingMachine.TandemDropCopy`; no stock taken, nobody pays), and the
  first V to pick one up keeps it, as a bag's stack. With no copy of the
  machine within 30 m of our V 5 s after it was said, the can lies in a
  bag where it fell (`vending can`, a fallback). Free drops (a quest's, a
  hack's, an ice machine's) are shared the same way by the game that made
  them; our copy of a machine playing another V's hack drops none of its
  own free cans (`TandemDevices.ReplayedBy`: that V's game shares its
  cans), but our V's purchase there drops (paid; until 2026-12-14 the
  money was taken and nothing fell). A
  quest's free drops all come from content one game runs, the host's
  (`tools/exceptions.py` `DISPENSES`, checked against the cached archives:
  mq037's scene, a single can; mws_cc_01, a mini world story under
  `open_world_content`, frozen on a guest, a stack through
  `Vendor.DispenseItemStackFromVendor`, wrapped the same way and shared with
  its quantity). Test command `loot vend`
  (our V buys the nearest machine's first item); scenarios `vending-can`,
  `pair-vending-can`.
  **A partner's gun is never on the ground to take**: one their puppet lets
  fall (the game drops a body's weapon by itself) is a copy, emptied within a
  tick of the loot watch (`TandemLoot.PuppetGuns`). Known by the item itself,
  record and seed, among the last eight the puppet's hands held: two players
  often own the same gun, and a real one stays. The game's drop keeps
  the seed (2402568572 given and fallen, `loot-puppet-gun`, 2026-12-24).
  **Not yet verified in game** (engine-knowledge §13.19): that a proxy's
  death rolls its loot and drops its weapon (a proxy whose brain went off
  before it drew its weapon may drop none), which class the drop bag is,
  that a copy from a puppet's inventory and a seed has the same stats,
  and that the bag a removed corpse drops stays.
