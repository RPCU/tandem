# Progression, economy and saves in co-op

How a V's level, XP, money, items and saves behave in a session, who owns
each, what was read in the game's scripts and what tandem does about it.
Audited and built 2026-11-19, with the game machine out of reach: what has
run in game since is in [`coverage.md`](coverage.md). How a V's progression
is kept between solo and co-op: [Save progression](#save-progression). The engine facts and their sources are
in [`research/engine/progression.md`](../research/engine/progression.md)
(§13.38, cited by its parts below); trade between players has its own file,
[`trade.md`](trade.md).

The principle (the authority table): **a V is its player's own.** Level,
XP, perks, inventory and money live in that player's game and reach that
player's save; nothing of them is shared, copied or computed for someone
else. The world they are earned in is the host's.

## The table

"Verified" is what the game's scripts say (read offline); "built" is what
tandem does, with the scenario that checks it in game.

<!-- prettier-ignore -->
| Mechanic | Rule in co-op | Owner | Verified from the scripts | Built |
| --- | --- | --- | --- | --- |
| Character level, attributes, perks, respec | each player's own, as in solo | that player's game and save | `PlayerDevelopmentSystem` keeps one entry per attached **player**; a puppet is an NPC entity and gets none, earns nothing, answers no perk test (§13.38.3) | nothing needed; nothing leaks (below, "Leaks") |
| Enemy level | scaled to the **mean of the players' levels** (decided 2026-11-18), by the game's own curve for each NPC | host | a content assignment's curve maps a player level to the content's; the game's own debug scaling adds one additive `PowerLevel` modifier to NPCs that have one; `AddModifier` is not saved (§13.38.1) | `PlayerLevel` → `SessionLevel` → a modifier on each NPC the host shares (`Levels.reds`, `core/include/tandem/progress.hpp`); scenario `levels-host` |
| A proxy's level | its owner's NPC's, exactly (the host's, or a guest's own: regions.md) | the NPC's owner says, the games that show it apply | a hit is computed against the target's stats, which follow `PowerLevel`; skill XP is worth the target's level (§13.38.1, §13.38.2) | `NpcLevel` per NPC, the same modifier on the proxy, and the owner's maximum health matched by one multiplier (a body's rarity is its own, §13.223; below, 5); scenario `levels-guest` |
| Damage between a V and an NPC | each side by its own game's rules, on equal NPC stats | attacker's game, target's game | `ProcessLevelDifference` has no caller in 2.50: the levels act only through the stats (§13.38.1) | was (Combat.reds, Outcomes.reds); parity now holds for mixed levels |
| Skill XP for damage | each player for the share of health their own hits took | that player's game | queued per hit by the target's level, paid when the body is neutralized (§13.38.2) | was for guests; **done: the host's assist is paid too** (it stayed queued in the host's save) |
| Kill XP, street cred, bounty | the killer's; the XP and street cred everyone's who took part ("XP rules") | each player's game | `RewardKiller` pays only a `PlayerPuppet` killer: on the host a guest's kill pays nobody; on the guest `Kill(V)` on the proxy pays it (§13.38.2) | was; **done: a guest's own knock-out pays the defeat's reward** (it paid skill XP only) |
| Assists | skill XP (above), and the kill's level XP and street cred for who took part | each player's game | solo has no assist; the queue is per body (§13.38.2) | `Assists.reds`, `combat::TookPartIn`; not run in game |
| XP markers (quickhack, utility grenade) | each player's own "paid once" | that player's game | the marker is a status effect on the target (§13.38.2) | **done: never forwarded to the host's NPC** (it took the host's own XP for that NPC away) |
| Other XP (finishers, takedowns, movement, crafting, breach, parry) | local | that player's game | all paid to the acting game's player (§13.38.2) | nothing needed |
| Quest, gig and NCPD rewards | both players, once | each game pays its own V | `GiveReward` pays the local player by its own level (§13.38.2) | was (`QuestReward`); **now through the carry-over ledger** in the guest's save (`quest-carryover.md`: once per quest and reward, whoever hosts; nothing for a quest the guest finished alone; a helper's own copy of a gig pays nothing again) |
| Loot | rolled per player in their own game | each player's game | picked-up items are scaled to the **picker** (§13.38.4); whether the NPC's level enters the native roll is not in the scripts | was (Loot.reds). Open: measure a scaled NPC's drops in game |
| Money | each player's own | that player's game | an item in V's inventory; bounties, shards and rewards pay the local player (§13.38.2, §13.38.5) | nothing needed |
| Vendors: stock, prices, money | each player's own; the NPC is the world's | each player's game (`MarketSystem`, its save) | a vendor is created per entity whose record has a vendor id; the buyer is always `GetPlayer` (§13.38.5); the screen is bound to an entity, found by id (§13.80) | **built, not run in game**: beside another game's vendor, our own game's vendor of the same NPC opens (see "Vendors" below); scenario `vendor-guest` |
| Ripperdocs, clothing stores | as vendors | each player's game | the same vendor, type ripperdoc; cyberware goes on the local V (§13.38.5); the hub shows the ripperdoc's tabs for a vendor of that type (§13.80) | as vendors; the new look reaches the others when the screen closes (the look resend, `activities.md`) |
| Vending machines, drop points | each player's own device | each player's game | the game's own device, `GetPlayer` pays, the can is dropped in that game's world (§13.38.5, §13.80), and by every other game's copy of the machine (`loot.md`, "A vending machine's sale") | nothing needed (gig hand-ins stay the host's: its quests) |
| Crafting, upgrading, disassembling | each player's own | that player's game | `CraftingSystem` holds one craft book, the local player's (§13.38.5) | nothing needed |
| Stash | each player's own | that player's game | a device of the player's own world with its own inventory (§13.38.5) | a guest in the host's world stores and takes back its own, nothing else ("Not carried") |
| Owned vehicles (details: [`garage.md`](garage.md)) | each player's own garage; a partner drives one by its owner's word (`lend`) | that player's game | the native `VehicleSystem`, per save (§13.38.5) | was (a summoned car is its driver's; the others get a copy); built: lending, vehicles earned together credited in the ledger |
| Apartments | each player's own; the host's door is the host's | each player's game | a door's lock is persistent state of each game's own door (§13.38.5) | the host's door state reaches the guest (`devices.md`): a guest follows the host in; not run in game (see "Doors") |
| Fast travel points | each player's own map | that player's game | `FastTravelSystem`'s list is persistent per save, registered locally (§13.38.5) | was (a regroup never adds a point: Travel.reds) |
| Trade between players | items and eddies, both agree, the host arbitrates | each player's game applies its own side | [`trade.md`](trade.md) | on by default since 0.2.1 (`trade = off` refuses); scenarios `trade-peer`, `trade-off` |
| Saves | below | | §13.38.6 | below |

## Levels: how the mean is applied

1. Every game reads its V's `PowerLevel` once a second and tells the host
   when it changes, at each session's start and every half minute
   (`PlayerLevel`; `TandemLevels.Tick`). The level is never relayed: it is
   its player's business.
2. The host's endpoint keeps everyone's and works out the mean, rounded
   (`progress::MeanLevel`), capped at **`level_gap`** levels above the
   lowest player (`progress::SessionLevelOf`, below); when it changes (a join, a leave, a vanish, a
   level-up) it tells everyone (`SessionLevel{level, players}`, kept for
   late joiners). A player that has not said its level yet is left out.
3. The host's game, for each NPC it shares (`TandemLevels.Host`, once per
   NPC and again whenever the session's level or the host's own changes;
   a guest's game the same for the NPCs it owns, [`regions.md`](regions.md),
   from its own V's level):
   - reads the NPC's content assignment. A **curve**: the wanted change is
     `curve(session) - curve(host)`, the game's own answer to "what level
     is this content for a player of that level" (district floors and caps
     included). A **constant**, or **no assignment**: the NPC keeps its
     level (the game does not scale it to the player either);
   - adds one additive `PowerLevel` modifier for it (`progress::NpcShift`:
     never outside 1..the stat's maximum, never twice), keeps the NPC's
     health at the same share of its new maximum, and tells the games that
     show it its level (`NpcLevel`, the owner's word: a guest owner's goes
     through the host, which checks the sender owns the NPC; kept for late
     joiners until the NPC goes; `tests/regions_endpoint_test.cpp`, "an
     NPC's level is its owner's word"); a body whose stats are gone reads
     level 0 and says nothing (`progress::SaysNpcLevel`: 1..`kMaxLevel`);
   - takes the modifier off when the NPC is no longer shared and when the
     session ends. It is a plain `AddModifier`: never saved.
4. Every game gives each proxy its owner's level (`progress::ProxyShift`:
   one modifier for the difference from what its own game gave the body),
   before the owner's health is applied to it (`Outcomes.reds`: any NPC it
   does not run, the host's game included).
5. **A proxy's health.** The level is not all of a maximum: the engine gives
   each body a rarity of its own, whose modifiers scale health (Trash
   ×0.615, Rare ×1.5, Boss ×9.5), and a proxy's is not its owner's NPC's
   (research engine/combat.md §13.223: a HomelessMan of 78 there, 47.97 on
   its proxy). So `NpcLevel` also carries the owner's NPC's maximum health
   before enemy scaling (protocol 38), and each proxy carries one Health
   multiplier, `progress::ProxyHealthFit` (the owner's ÷ its own, enemy
   scaling's and its own multiplier divided out; within 1/16..16), its share
   of health kept. Owner and proxies read both again every second
   (`Levels.Say`, `TandemNpcs.RefitProxies`): what the engine sets on a body
   after it spawns is said and followed too. Logged at debug (`levels: npc N …
said at level L, health H (rarity R)`, `levels: proxy N health xF (H here,
rarity R; its owner's O)`); doctest "a proxy takes its owner's NPC's
   maximum health…".
6. **A proxy's rarity.** The rarity is read by the hit itself: a V's
   bonus against bosses, elites and rares, the share of health some
   attacks take by rarity, `ScalePlayerDamage`'s base health, `IsBoss` (the
   boss bar, a boss's rules), and it scales two defences a hit reads:
   `HitShapeArmor` (Armor ×1.0 Trash … ×1.25 Boss, none without a rarity)
   and `DamageReductionExplosion` (0.35 an Elite or a Boss, 0.6 MaxTac).
   The owner says its NPC's rarity with `HitShapeArmor` ÷ `Armor` and
   `DamageReductionExplosion` (`NpcRarity`, protocol 39; `Levels.SayRarity`,
   each second, on a change). The proxy's body is given the rarity and its
   record as the engine sets them (`TandemNative.SetNpcRarity`,
   `engine/rarity.cpp`: gamePuppet +0x588, +0x58C), and, when the body had
   no rarity of its own (no modifiers on it), the engine's own function
   puts that rarity's modifiers on it (a boss's immunities and armour
   too); otherwise the body keeps its own rarity's modifiers and the
   health fit above corrects its health. Each defence then carries one
   modifier, `progress::ProxyStatFit` (the owner's − its own; a combined
   `HitShapeArmor` + Armor × fit, an additive blast reduction). Again each
   second (the puppet updater sets a body's rarity again from its own
   stats: research engine/combat.md §13.223). Off when the engine's code
   is not 2.50's (`npc rarity`, degradations.md). Logged at debug
   (`levels: npc N … said of rarity R…`, `levels: proxy N rarity A -> B
(its owner's)`, `… hit-shape armour …`, `… blast reduction …`);
   doctest "a proxy's defences are its owner's NPC's…".

Alone, or with everyone at the host's level, nothing is touched. Guests are
told once ("Co-op: enemies are scaled to level N").

**The level gap** (`level_gap`, the host's tandem.ini and settings page,
a host's rule: `Rules.levelGap` carries it to every game, the host's
endpoint applies it as it sends it, so a change applies at once, and a
guest's menu shows the host's; default 8, `off` for the plain mean; 2026-11-21,
not yet run in game; tests "level_gap keeps the session's level…", "the
host's level_gap caps…", "the host's rules carry its level_gap…",
`tests/progress_test.cpp`). A new V (level 1)
beside a level-40 host: the mean is 21, enemies 20 levels above the new V,
whose health and damage are a level-1 V's (the levels act only through the
stats, §13.38.1): it is downed in a hit or two, while the host meets
enemies half its level. Capped, the session's level is 9: the new V can
fight and earn (skill XP is worth the target's level), the host's fights
are easy, its own enemy scaling (`npcs.md`) still adds health per player.
The cap favours the weaker player on purpose: a co-op game the new player
cannot survive is no co-op game; the veteran can turn it off. Two new Vs
(a new co-op game) are at the same level: nothing changes. One cap for all
the NPCs a host shares; a guest's own NPCs follow the same session level.
To see in game: whether 8 is the right number (scenario `levels-host`
with `--level 1`); the cap itself and its switch off at once: scenario
`levels-gap` (not yet run in game).

Enemy scaling for the players near an NPC (`npcs.md`) is another
modifier on the same NPCs, a Multiplier on health, poise and armour: it
stacks with the level's (the level moves the base, ours multiplies the
result) and pays no more XP or loot.

What this does not do, on purpose: change anyone's own level, XP curve or
gear; scale a quest's XP or a vendor's stock (each game's own); move an NPC
of a fixed level (bosses the game itself does not scale).

To check in game: that health, armour and damage follow the modifier
(§13.38.1 [I]); how many NPCs have a curve (`tools/game.sh cmd progress` counts
curve / constant / none); what a scaled NPC drops.

## XP rules, as they stand

- **A hit**: the hitter's game queues skill XP for the share of health it
  took, worth the NPC's level (the same on every game now).
- **A kill, a knock-out or a defeat that leaves it alive** (`NpcGone`'s
  killer; `NpcDefeat`, npcs.md "Outcomes"): the killer's game pays the kill's level XP,
  street cred and bounty by its own rules, and its queued skill XP. Every
  other player who hit that body is paid their queued skill XP (the assist).
  The host is "every other player" too when a guest lands the kill.
  A kill with no hit (a takedown, a thrown body, a body disposed of, a kill
  effect) is its V's, whoever shot the body last: the game would pay the
  last one who did (`TandemAssists.Kills`, research `combat.md` §13.563). A
  guest's takedown, which the host's game gives its own V, is the guest's
  (`TandemAssists.Taken`): its pay, and its crime.
  The owner's game pays a share, and takes the body's scaling off, only once the
  game has named and paid the killer, a task after the death (`PayFallen`; half
  a second when it names nobody): before, our V's own kill was paid twice.
- **Who took part** is paid the kill's level XP and street cred too (a
  bounty's eddies stay the killer's), whole, worked out from that enemy's level, by its own game, once per NPC (the user, 2026-12-26; core
  `combat::TookPartIn`, `Assists.reds`; paid before the body's scaling for the
  players goes, as its killer is: the reward grows with its health): its V within 100 m, in the same
  world, and one of: its own hits took 10 % of the enemy's health (5 % of a
  boss's), the last within 120 s; a harmful effect or quickhack of its own on
  it within 60 s (no ping); it sits in the car of who brought it down; it
  fought beside, within 50 m: that enemy had detected it as an enemy too
  within 10 s, and within 20 s it did such a part (the 10 %, or an effect) in
  another enemy within 30 m of that one; or it is reviving or down, and that
  enemy fought it within 120 s. Never for a civilian, nor for standing by. Only for one a player brought down: an NPC's or an accident's
  end pays nobody, as alone, and what a partner, an NPC or a device did is
  nobody else's part.
- **Street cred** comes with kills and bounties (as above), and with
  quest and gig rewards (both players, by the reward rule).
- All five skills go through the same damage queue (the game picks the
  skill from the weapon and the hit); the other sources are local actions.

## Leaks: what was checked

- A puppet (another V's body here) is an `NPCPuppet` of a tandem record,
  spawned with `persistState` and `persistSpawn` off: no development data,
  no XP, no perks of ours on it, and its items (its look, its held weapons)
  are in its own unsaved inventory.
- Perk tests on a puppet answer nothing; no path applies our perks to it
  (`research/coop-perks.md` §1.1).
- The one cross-player leak found: the XP markers (above), fixed.
- The host's own queued skill XP for NPCs a guest finished stayed in its
  **save** (the queue is persistent): fixed (paid as an assist).

## Vendors

Each player's own stock and money, with the vendor NPC shared in the world:
that is how the game already keeps them (per game, per entity: §13.38.5,
§13.80). Before this was built, a guest near the host could not shop: its
own placed vendor within 60 m of its V was hidden with every other NPC of
its own (what `TandemNpcs.HideOwn` did; regions hide the twin, or what
spawns inside the host's region),
the host's vendor was a proxy (another entity, with the brain off), and no
script opens an NPC's shop (§13.38.5): the "trade" choice is a quest or
scene node of the guest's own, now hidden, vendor. Away from the host it
always could.

**What is built** (option 1 of the two weighed then, recommended and
decided: a guest keeps its own vendors; `scripts/tandem/Vendors.reds`,
`core/include/tandem/vendors.hpp`, `proto::NpcVendor`):

1. **The owner names the vendor.** A game that announces an NPC that is a
   vendor (`ScriptedPuppet.IsVendor()`) of the world says the id every game
   gives it (`NpcVendor`'s entity; `TandemVendors.IdOf`), kept
   with the NPC's records for late joiners, a link that forms and resyncs.
   That id is its placed id when it has one (`TandemPlaced.IdOf`,
   `regions.md` §14: Viktor, by his community). Else (a stall's seller is
   the crowd's and has none: `Character.Packed_Food` 37 m from vik-clinic
   was refused as "not placed", the only NPC with a vendor id there,
   2026-11-21) its record's vendor id (`MarketSystem`'s own key) and the
   16 m cell it stands in, since two stalls may share a vendor id. Ours is
   that vendor when the id is the one of a cell within 4 m of ours
   (`TandemVendors.Is`: a vendor near a cell's edge stands in the next cell
   in another game); of two, the nearest to our V. Its twin is known by
   record and place (no `NpcPlaced`), its death is the vendors' alone (the
   ledger has no crowd NPC). A spawned NPC of a vendor record (a mod's, a
   body of ours) is nobody's shop: never named. The vendor id's part is
   **not yet run in game**.
2. **Our own copy stays behind the proxy.** On a guest, its own placed
   vendor gives way to the host's proxy as every twin does (`regions.md`
   §3): brain off, hidden, never announced. It is still in the guest's
   world, under the same id, with the guest's `MarketSystem` vendor.
   What it goes by is read as it is hidden (`TandemVendors.Keep`, from
   `TandemNpcs.Suppress`) and the shop looks it up there: hidden, it is on
   no list of the NPCs around, and the stall's seller hidden at the join
   was "not in our world" 1.7 m from our V (`vendor-guest`, 2026-11-21;
   whether its body had left the world is what the "stays shut" line now
   says: our entity, hidden or in sight, alive, accessible, or "was hidden
   N s ago and has left our world since", or the vendor ids around).
   **Not yet run in game.**
3. **The prompt.** Beside a vendor's proxy (2.5 m, in front of our V), the
   proxy carries "Trade" as the game's own interaction
   ([`prompts.md`](prompts.md); its key opens the shop the same way), or,
   on a body that does not take it or with `native_prompts = off`, the
   prompt we draw says "Trade" under the vendor's name; a
   partner's revive and a trade prompt come first; none while a
   conversation holds our V (its choices own the key: Viktor's own
   dialogue offers his shop). A press opens **our
   own game's vendor of that entity**: `UISystem.RequestVendorMenu` (as
   the drop point does) with our hidden copy's entity, so the screen finds
   our copy, our save's stock, prices and sold items, our money, our
   street cred gates (`Vendor.GetItemsForSale` asks our V). A ripperdoc is
   the same vendor: its screen is the ripperdoc's, cyberware goes on our V.
   Opening it on the proxy itself would wipe and restock the proxy's
   inventory (`FillVendorInventory`) and leave a dead vendor entry in the
   save at every respawn: never done.
4. **Our story decides** (`vendors::Decide`, a notice for each):
   - our world has no such vendor there (our story has not placed it, the
     community does not spawn it yet): "doesn't trade with you yet";
   - its record's access rules refuse our V (`MarketSystem.IsAccessible`,
     `AccessPrereqs`): "isn't open to you yet";
   - our own copy is dead in our world (our save killed it): "is dead";
   - our V is fighting, down, in a scene, at a trade, away from its body:
     "can't trade right now".
5. **A vendor killed in the session is dead in every game** (the same dead
   stay dead): the host hears the owner's `NpcGone` (dead; a knock-out
   then a death too) and tells everyone `NpcVendor` with `kVendorDead`
   (kept for the session: late joiners hear it). Each game hides its own
   copy of that entity until the session ends, even apart from the host,
   and again whenever it streams in; the host's save load inside the
   session ends that for every vendor said dead before it (its new world
   runs them again: `proto::WorldRewound`, consistency.md "A host's save
   load"). A guest's own save is untouched (it
   never saves in a session; a hidden NPC is not saved): back in its own
   world after the session the vendor stands again, as in its own story,
   once it has streamed out (Viktor's desk was still empty 2 min after a
   session hid him, our V beside it: `vendor near` found none, 2026-11-21;
   and an hour later, after away and back and a new start of the game:
   whether a community's NPC comes back is open, `engine/regions.md`).
6. **No vendor for a proxy.** A vendor NPC's body attaching to the world
   asks `MarketSystem` for a vendor of its own (`NPCPuppet.PrepareVendor`):
   for a proxy that would be a new entry in the saved list under a dynamic
   id at every spawn, in the guest's save (and in the host's, for a guest's
   vendor). The attach is skipped for our proxies, and a detach never
   makes a vendor for a dynamic entity that never had one (§13.80).
7. **Busy, and the look.** The vendor's screen is the shop activity
   (`activities.md`: the puppet held where it stands, "busy in a shop");
   leaving it sends our look again (a clothing store's or a ripperdoc's
   purchase on the puppet); an unchanged look goes to nobody.

Vending machines and drop points need nothing: they are devices of the
guest's own world (`devices.md`), the purchase its money, the can dropped
in its world for its V (§13.80) and shared as a world item (`loot.md`).

Edge cases:

- **A vendor the guest's story has not unlocked**: its own world decides
  (above, 4): shut, with a notice.
- **A vendor whose shop is a side character's conversation** (Viktor's
  ripperdoc, the named gunsmiths, food shops and ripperdocs of
  `default_dialogs.questphase`): apart from the host, the guest opens it
  through the conversation itself, a repeatable one or one with its
  quest options closed (`story.md`, "A guest's own story waits"); one
  that is a quest's (Wilson's, `wat_kab_netrunner_01`) has no talk
  choice for the guest apart: beside its vendor (`VendorReach`), free,
  our V is told once per visit (`Vendor-StoryHeld`, `Vendors.reds`
  `TellRefused`, core `conversations::TellRefusedShop`; the vendor record
  per scene in `conversations.inc`, the refused ones kept by the quest
  hook while the freeze lasts, `engine::NoteRefusedConversation`);
  near the host, its proxy's Trade. Zane's, the Kabuki bar's barman and
  the Japantown junk shop run for a guest with their story writes muted
  or closed (`../research/engine/story.md` §13.436).
- **The host's vendor dies**: its proxy is a corpse (no prompt); the guest's
  copy is hidden for the rest of the session (above, 5).
- **A vendor handed over** (regions): the receiver's body is the proxy it
  woke up, never a shop; the prompt is offered on it too, and opens the
  receiver's own copy.
- **Items with a modded record**: nothing crosses games. What a guest buys
  is its own game's item from its own vendor's stock, so a record only
  the host has never reaches it (no mod-compat resolver is in
  `integration`); a vendor record missing in the guest's game is "not in
  our world".

The vendor greets our V as it comes beside it (built 2026-12-19, not run
in game): vanilla's look-at reaction says VO `greeting` for its own game's
V only, and a proxy's own lines are left unsaid (its owner's word says
them), so our game says it on the proxy, once an approach, not twice within
30 s (`TandemVendors.Greet`).

Not built: the ripperdoc's chair for a partner's ripperdoc (the guest's
screen opens where it stands; at its own ripperdoc, away from the host, the
chair's scene plays as in solo). The chair is a section of the ripperdoc's
own scene (its workspots `player__sit_ripper_chair_lean_back__01`…:
research `story.md`), started by its quest graph from the conversation's
choice; scripts have no call that starts a scene, and the scene's actor
would be our own hidden ripperdoc, not the partner's in front of our V.
Where the ripperdoc's own conversation holds our V (Viktor), its choice
runs our own scene, the chair with it if the scene has it (to see in
game: `vendor-guest`).

To check in game (scenario `vendor-guest`): the prompt beside the proxy
(or, Viktor's dialogue holding our V, his shop's choice opening his screen),
our own vendor's stock and our money on the screen, a purchase and a sale,
a ripperdoc's tabs, a locked vendor's notice, the dead vendor hidden.

## Doors

Synced since the devices work (`devices.md`, "What is synced"): every
door's open, locked and sealed state is the host's, a guest's own copy
changing first, and a guest's world is put back as it was when it leaves.
The host's apartment door is one of them: open on the host, it is open on
the guest, so a guest follows the host into an apartment its own save has
not bought (each game's lock is its own door's persistent state otherwise,
§13.38.5). Not yet run in game for an apartment (scenarios `devices-door`,
`devices-guest`).

## Saves

### The rules

- **The world is the host's save.** Quests, the dead, the city, the clock:
  the host's game records them, in the host's saves, as in solo. The host
  saves and autosaves freely with guests present.
- **A guest's save keeps its own story and its V.** In a session a guest
  never saves the world it plays in. Its own save keys save its V alone
  (decided by the user 2026-12-06: "A guest's save in a session", below);
  what its V earned (XP, street cred, money, items, traded items, the
  reward ledger) reaches its save file at the trip home, or with the first
  save made after the session.
- **Nothing of co-op is ever saved**, on either side (the audit below).
- **The host's quest progress never enters a guest's story.** The reward
  ledger is the one thing kept on purpose: a quest paid in co-op pays
  nothing again in the guest's own story.
- **What a guest keeps**: everything its V earned (XP, level, street cred,
  money, loot, iconics, traded items, quest rewards); the ledger (quests
  taken part in, with whom, completed or not; rewards paid; vehicles
  earned). What it gives back on leaving: the host's quest props (items
  tagged `Quest`, keycards), first thing in its leave, before saving
  unlocks (decided 2026-11-19; the session items of `quest-carryover.md`).
- **Phantom Liberty is required** on every game (decided 2026-11-19;
  checked at join, the release work).

### Save progression

Designed and built 2026-12-13 (the user: "design the save progression too,
so it's seamless between playing coop or back to solo, with progression
saved correctly, make it as simple as possible (if that's not the case) so
that guest get progression (not story if it's too hard or too
complicated)"); **not run in game**. It is the trip home (below), made
exact.

**The rule, as a player reads it.** Your V is one V, in solo and in co-op.
When you join someone, your game is saved. While you play in their world
everything your V has (level and XP, street cred, skills, perks and
attributes, eddies, items and what is on them, cyberware and its capacity,
crafting specs, vehicles) is written down every 5 seconds, sooner after a gain. When the session
ends, however it ends (you leave, the host quits, either game crashes, you
close the game), your own save loads and your V has all of it, once. Join
again before going home and you play with it. Your own story, quests and
world are never touched, and you never do anything about saves. A host
plays and saves as in solo.

#### What was on `main` (f6af27b3)

<!-- prettier-ignore -->
| | On `main` |
| --- | --- |
| Carried | XP per proficiency (level, street cred, the five skills, Espionage), perks, attributes, unspent points, eddies, every item by record and seed with quantity, each unique item's 17 saved stats and its parts, the loadout, crafting specs, the reward ledger and the guest's own content (`quest-carryover.md`). Not: vehicles unlocked in the session, cyberware or carry capacity from shards, the stash |
| Mechanism | `vrecord` (core): a snapshot of the V at the join (baseline) and now; at home the gains by `Diff`, then `Restore` round by round until the V is the record's |
| Written | every 5 s in the session, and once the pack has rested 0.5 s after a gain (an item, eddies, a level), 2 s apart at least; whole at the guest's save keys and on the way out; to a temporary file, then renamed |
| Where | `vrecord-<stamp>.txt` beside `tandem.ini`, one file a session; the join's save in the game's own saves; nothing in the host's save |
| Whose record | by content: the loaded V's XP, eddies, perks, attributes and items equal the baseline (`Matches`) |
| Applied | marked applied on disk when the giving began, before the save |
| Run in game | no pass recorded: `coverage.md` has the `hostworld-*` rows, `hostworld-save` and `own-hustle-home` as `not run`. The scenarios were run while the trip home was built, against the mock player with saves off (the failures they found are cited in this file: 2026-11-29, 2026-11-30, 2026-12-06). With `host_world = off`: `saves-leave`, `exit-guest`, `exit-owed`, `saves-checkpoint` pass 11-22 |

#### What could go wrong, and what handles it now

"Test": doctests of `tests/vrecord_test.cpp` unless said; the scenarios are
not run.

<!-- prettier-ignore -->
| Case | On `main` | Now | Test |
| --- | --- | --- | --- |
| The game closed or crashed between the giving and the save after it (up to 120 s while the game's locks hold the save) | the record was applied already: **gains lost** | applied at a save's word only; the next load gives again | "v journeys"; VM `TestTheRecordIsAppliedAtASavesWord`; `hostworld-saved-home` |
| The game ended between that save and the record's mark | (could not happen: marked first) | the save says it took the record (`Stamps::took`): done with at the next load, not given twice, not held | "the save says whose it is"; `hostworld-record-taken` |
| A save written while the rounds run (an autosave) | a save with half the gains, a V matching nothing: the record applied, the rest lost | saving locked while they run (`tandem-home`) | script; `hostworld-saved-home` |
| The records read again from disk while the rounds run (`RecordLoad`: the test reset at a scenario's start; no player path found) | the record in hand let go: the next round took the empty record for the V's target, **every eddie, item and slot taken** (hostworld-save, 2026-12-20) | kept while it is given or owing (`vrecord::KeepsHand`); a round with none in hand sets nothing (`vrecord::RestoreFor`) | "home: a read of the records mid-giving…"; `hostworld-save` |
| A crash mid-session, then a join from the co-op menu (the usual way back) | the session began at once: the record never given, the session played without the first one's gains, the trip home gave only the newest record: **the first session lost** | given first, the host's world after; the session's record goes on with it (`vrecord::Begin`), one record home | "a session begun on gains no save holds…", "home: a session begun on a load…", "v journeys"; `hostworld-rejoin-carried` |
| A crash mid-session, then solo | given at the next load of the join's save (at most 5 s lost) | the same | `hostworld-crash` |
| Leaving in a fight, down, in a car, in a scene | the record is a file: written at any moment, then the load | the same | `hostworld-leave` |
| The host quits, crashes or loads an older save | the guests go home with what they earned in the running game; a replayed quest pays nothing twice (the ledger) | the same | `ledger_test.cpp` |
| The loaded V reads unlike the baseline though it is the right save (a mod's item at the load, a patch, its first frames) | held for ever, said at each load | the join's save is owed its record (`Stamps::owed`): given whatever the V reads | "the save says whose it is"; the co-op menu's save, which no stamp names: `Record::save`, "a join of the co-op menu comes home…" |
| The V read with no item (its world going) | written as the V now: every item taken at home | not written, the file keeps its last write (`v record unwritten`); no run ever showed it | "a read with no item is no V's…" |
| The same V in two sessions, one after the other without going home | two records from one save: the newest given, the other lost | one record goes on | as the fourth row |
| The same save joined from two machines or copies | each its own files; one save's V takes one record | the same | — |
| Another save loaded (another V, or this one played on) | held, said at each load | held; said once a game run, the status panel keeps it; never given to another V, never expires | "a held record is said once…"; VM `TestAHeldRecordIsSaidOnce` |
| The guest's solo save newer than its record | cannot be the join's save (it is given at that save's load); a save played on is another V: held | the same; and a save that took the record is done with | — |
| A record of an older release | versions 1 to 3 read (`StatFrom250`) | read; given by the content match (their session is no stamp) | "version 4 names its game…" |
| A record of another game patch | its enum numbers given as this patch's | version 4 names its patch; another's waits (`v record held`) until a build has its table | "a record of another game patch waits" |
| A mod's item the game no longer has | its give never takes: `v record failed` with the count, the rest given | the same | VM `TestWhatNeverTakesIsSaid` |
| Power lost while the record is replaced | a torn file is no record: the session's gains lost | the write before is kept beside it (`.bak`), read when the file is torn (`vrecord::ReadBest`) | "a write cut short…" |
| The game killed at any moment of a write | the same | the steps' order (`vrecord::kWriteSteps`): the file is replaced only by a rename of a whole text; a `.new` left behind is removed at the next load, said | "a kill between or inside any two steps…" |
| The record cannot be written (no rights, disk full) | the gains since the last write lost to a crash, unsaid | logged with the step and the system's word; `v record unwritten` until a write is made | "each file a load drops says why" (the load's side) |
| Trade | both games apply a commit once; what a V holds is in its record ([`trade.md`](trade.md)) | the same; what a V holds out of its inventory for a table (agreed, not yet committed) is counted in its record (`SnapHeld`), the record written at once after a commit | `trade_test.cpp` |
| Loot | rolled per player; in the V's inventory, in the record | the same | — |
| A vehicle bought or kept in the session | **lost** at home | in the record, unlocked at home | "the garage's vehicles and the boosts…" |
| A cyberware capacity shard used in the session | **lost** (the shard gone, its capacity too) | `Humanity` in the record, set last by what it lacks | the same; `hostworld-capacity` |
| A carry capacity shard, or a permanent food of the black market, used in the session | **lost** (the item gone, what it gave too) | counted where the game adds it (`UsedForGood.reds`: the effect's tag `CarryShard`; `ConsumeAction.ProcessPermanentFood`), the count in the record (`Snapshot::used`), at home each used once more the game's way: +2 `CarryCapacity`, a food's own next step from the save's counter (`vrecord::EatFood`). The count and what it counts are both the V in memory's until a save holds them, so a crash anywhere gives each once; one used in the frames around the record's last write before a crash may be lost, never given twice | "v journeys", "v record: what was used for good…", "…a food eaten…"; VM `UsedForGood.reds`; `hostworld-capacity` (these not run) |
| Weapons handed to a security locker (a club's door) in the host's world, the session over before they came back | **lost** at home (the locker is the guest's own world's; `DisarmComponent` moves every weapon and quick slot item into it) | counted as the V's while its record is in force (`TandemVRecord.ReadLockers`): given back at home; a deposit made before the session and taken back in it is counted out of the V now (`CountOut`: our save's locker keeps it; until pass 3 it was there twice), and if the V no longer has it at the end (sold, dropped, traded) it is taken out of that locker at home (`vrecord::LockerKept`, `TakeFromLockers`); the lockers followed go on with a checkpoint's join again | VM `TestALockerFilledBeforeIsCountedOut` (not run); "v record: its file…" (the locker lines) |
| The stash or a car's trunk used in the host's world | deposits lost, withdrawals doubled at home (the stash is the guest's own world's, never saved) | the storage screen moves nothing from the join's save to the gains given at home (`Home::StorageLocked`), a notice says why; a trade's table still moves | "home: our world's stash moves nothing…"; VM `TestStorageLocked`; `hostworld-stash` |

#### The design

One mechanism, the V's record, and one rule for it: **the record is the V
until a save of the game holds it.**

- **Authoritative**: solo, the game's save. In a session, the V in memory;
  on disk its record (at most 5 s old) over the join's save. At home, the
  record's V at the session's end is the target and the loaded save the
  base (`Restore` sets the V to the target, it adds no difference twice);
  from the save's word on, the save.
- **Whose record** (`vrecord::Judge`): the save says it, in two numbers
  saved with it (`TandemStorySystem`'s persistent `m_vOwed`, `m_vTook`;
  `vrecord::Stamps`). The join's save is written with `owed` = the
  session's stamp (the wall-clock number its record's file is named by);
  the save after the gains with `took` = that stamp. Owed: give. Took:
  done with. Neither (a save the co-op menu's join loaded): the record names
  the save it began on, its playthrough's time and id as the game told them
  at the load (`Record::save`, `vrecord::SameSave`; the same time to the
  tenth at each load of one save in the test games' logs): that save loaded
  again, give, whatever its V reads. Else (an older record) the loaded V is
  the baseline (`Matches`, read each second for 10 s as before). By the
  baseline alone, one read right after the load (a host that answers at
  once) or before a mod gave its item held the gains for good: a V's first
  frames read otherwise in 1 of 5 runs, 2026-11-30. The token and the gains are in one file, written at
  once: that is what makes "exactly once" hold over any crash.
- **Written**: the record every 5 s, soon after a gain (`progress::WritesNow`; its text made off the game thread since 2026-12-27), at the save keys and on the way out,
  to `.new` then renamed over the file, the write before copied to `.bak`
  first, in the order of `vrecord::kWriteSteps`: killed at any moment, the
  disk holds the write before or the new one whole (`vrecord_test.cpp`, a
  kill between or inside any two steps of two writes in a row). A file that
  no longer reads (spoilt from outside) is not copied: the `.bak` before it
  stays (`vrecord::RecordFiles`). A failed
  step is logged with its reason and is `v record unwritten` until a write
  is made; the first write of each file is said ("our V's record … written").
  The writes are made off the game thread (`vrecord::Writer`,
  `tandem/vrecord_writer.hpp`; the record was 233 KB, 2026-12-23): the
  5 s write posts the text and goes on, a text not begun when a newer comes
  is dropped (never the newest), each write's steps in their order; a save,
  a leave, home and a save that applied the record wait for theirs (at most
  3 s, `kVRecordWait`: past it `v record unwritten`, "not written within"),
  and the unload writes what waits (`StopVRecordWriter`). A crash loses what
  came since the last write, as before (`vrecord_writer_test.cpp`: the
  steps' order, the newest on the disk, a failure said, the wait's limit,
  the last write at the stop). The perf line's `v record text` and `v
record write` time each side.
  At a load each record file says what became of it (`vrecord::LoadFile`:
  waits, its last-good copy read, not ours, given and saved already:
  removed), a `.new` left by a kill is removed and said, and none at all is
  said too. The game's saves by the game: the join's quick save, the home
  quick save, with its own "game saved".
- **A join gives what waits first** (`progress::Home`): a session begun
  while a load settles with a record waiting for the loaded V runs the
  rounds before the host's world applies (some 5 to 10 s in its own world,
  a save key answers "in a moment"), writes no save (the session's lock is
  on) and goes on in that record: its baseline stays the save's V, so the
  one file brings both sessions home. A record of another V delays that
  join by the 10 s of its match.
- **No loss, nothing twice**: the journey as a model (`tests/vrecord_test.cpp`,
  "v journeys": the saves with their stamps, the records, joins from in
  game and the menu, crashes at any step, saves that fail) holds after
  every load that the V is exactly what was last made durable.
- **What came after version 4** stands after the file's `end`, where 0.4.0
  stops reading (`vrecord::Write`: `more` … `more-end`, an unknown key
  passed over): 0.4.0 gives all it knows and leaves out the shards and
  foods used in the session, lost as they were there before, never twice
  (`tests/vrecord_040.hpp`, its own reader). A file cut in that block is no
  whole record: its last-good copy is read, else what stands before `end`.
- **Without tandem** the save loads as it is: what it holds of the V are the
  game's own items, stats and counters. `tools/no-tandem-check.sh` reads
  them on both sides (not run yet).
- **A copy is given once a giving** (`vrecord::GiveOnce`): what the first
  round lacked, less what each round gave, plus what one took. The game uses
  some items the moment they come (`OnItemAddedToInventory`: a skill or
  capacity shard, a permanent food, a readable, a money shard); one in the
  pack at the record's last write was given at home, used at once, seen
  missing and given again, up to seven times (read 2026-12-24, in 0.4.0 too;
  not seen in game). Now it is given, and used, once. They stay items of the
  record: left out, one our save's pack held unused before the session would
  stay there with its gain come home as well.
- **Two items of one record and seed** (0.5.0). What a guest had before the
  session comes home as its own save has it, with what the session did to
  that very item, whatever came beside it; what it gained stands beside it as
  an item of its own. The record knows an item by record and seed, and a
  shared item has one seed in every game: a V may hold its own and the
  partner's copy. So a weapon, a garment or a piece of cyberware is named
  once, by the game's own id, for as long as V holds it (`VRecord.reds`
  `NameItems`): its seed, or the next one free, under which it is given at
  home (its state is given; what the game rolls from the seed alone may
  differ). Mods are not named: equal ones are counted together. Read from
  the code, 0.4.0 keeps one state for both, the last read: a plain copy
  strips V's own at home. Open: two that a save itself holds under one seed
  (0.4.0's) are told apart by the order the game lists them in, and a record
  0.4.0 began on such a save waits (`v record held`); a twin counted out for
  a locker filled before the session (`TakeOut`) is the first listed.
- **A boost waits for one item only** (`vrecord::BoostsLast`): for the level,
  perks and points, and for the cyberware capacity booster
  (`Items.CapacityBooster…`, the slot `kBoosterArea`), the only item of 2.51
  with a share in a boosted stat (`OwnStats`: capacity): counted before it is
  on, its share would stay in the boost for good. No other item, worn or in
  the pack, keeps a boost back; what cannot be settled is said by name
  (`home: left: …`).
- **What the game uses as it comes, or as V uses it** (a carry, capacity or
  skill shard, a permanent food, a money shard, junk a perk takes apart) is
  out of the pack some frames before its effect is on V. V's record is not
  read in those frames (2026-12-27, not run in game; until then a leave or a
  crash right there lost it): not for 0.5 s after the pack last changed
  (`progress::kPackSettle`, `UsedForGood.reds`), at the way home waited for
  1.5 s at most, the 5 s write put off 2 s at most. A crash takes what came
  since the last write, as of anything.
- **What is lost, never given twice** (known: the journeys' model): every
  boost of the session where the capacity booster's own slot cannot be
  settled at home (`v record failed`, the slot named: given anyway, the
  booster's share would stay for good).
- **What the player sees**: the game's own saving icon at the join and at
  home; one line each in the game's notice: `HostWorld-JoinSaving`,
  `HostWorld-In` (or `HostWorld-Carried` when it plays on with the last
  session's gains), once our V is beside the host (`strings.md`, "A guest's notes"), `HostWorld-HomeFrom` with the way back to that host
  (`SayHome`; `HostWorld-Home` for one with no name), or why it ended
  (`HostWorld-HomeLost`, `HostWorld-HomeEnded`: `sessionrules::EndOf`, kept by
  the plugin across the load), then the evening's sum (`Evening-Sum`,
  `Evening.reds`: level, street cred, eddies, unique items, story quests done,
  the V after the giving against the V its save loaded; nothing when nothing
  grew, nothing with `host_world = off`, whose V loads no save; 2026-12-26, not
  run in game); when something is lesser,
  `HostWorld-Held` (once a game run), `HostWorld-Waiting`,
  `HostWorld-SaveNow`, `HostWorld-HomePart` (steps not made) or
  `HostWorld-HomeBooster` (the capacity booster's slot among them: no boost
  given) in place of it, and the status panel's `v record held`, `v record
failed`. No menu, no question.
- **The host's save holds nothing of a guest.** A guest's save holds two
  numbers of ours more (the stamps), beside the ledger.
- **Nothing per quest or item**: the record lists what the game's systems
  say; the two lists it has are the game's own (the 17 stats its scripts
  save on an item, the one it saves on V for capacity).

#### Not carried, and why

- **Story progress** (story-coop decision 3): a quest's state on a save
  whose graph did not produce it corrupts it (Should a guest be offered…,
  below). Nothing fell out for free. What a guest did itself apart is set
  done at home (`quest-carryover.md`).
- **The stash**, and a car's trunk (the same storage), as our own save has
  it: in memory in the host's world, never in the record. **What our V puts
  in** there stays its own (`Stored.reds`, 2026-12-26, not run in game; until
  then nothing moved): counted in the V now as what a security locker holds
  (below), with its state read as it goes in, so it is in V's pack at home,
  however the session ends. **Only what it put in comes out again**, counted
  by the item's own id: what the storage held before is our save's and would
  be there twice (`HostWorld-StorageBefore`). A move is read back from what
  V holds before and after it, at once and for 3 s more, never assumed. From
  the session's end until our own save loads nothing moves (`TripHome`): what
  went in there would be in neither. Every
  move of the screen ends in `VendorDataManager.TransferItem` (a click, the
  quantity picker, the equipped-item confirmation), the call a trade's table
  already takes over. Refused whole outside the host's world while the
  record is in force (`progress::Home::StorageLocked`: the join's save, the
  gains' rounds at home), `HostWorld-StorageLocked`; a trade's table (its
  storage object the partner's puppet) moves as before.
- **A security locker** (a club's or a venue's weapons check: Clouds,
  Black Sapphire…) takes every weapon and quick slot item into its own
  inventory (`DisarmComponent.DisarmOwner`) until V takes them back
  (`ArmOwner`). It cannot be refused (the venue's door asks for it), so
  while the V's record is in force the lockers V handed them to are
  followed (`SecurityLocker.OnUseSecurityLocker`, queued to the record's
  tick) and what they hold is counted in the V now: a session that ends
  before they came back gives them back at home, where the guest's own
  locker never had them (2026-12-14, read offline; not run). A deposit
  made in the guest's own world before the session and taken back in the
  host's world (the locker's items read by the wrap before its queued
  `Arm` gives them) is counted out of the V now by record and seed
  (`TandemVRecord.CountOut`): the locker of its save still holds it at
  home (until pass 3 it was given too, there twice). Such an item sold,
  dropped or traded in the session (what the snapshot had left to count
  out) is written in the record with its locker (`vrecord::LockerKept`,
  `KeptInLockers`); the trip home keeps the list in the save
  (`TandemStorySystem`'s persistent `m_lockerKept*`, `LockersFromRecord`)
  and takes those items out of that locker once it is in our world
  (`TakeFromLockers`, every 2 s out of a session), so it is not both gone
  and kept (2026-12-15, read offline; not run). A record given at a load
  inside the session carries its list on (`VLockersCarried`: the script's
  lockers are forgotten at a load). A checkpoint's join again keeps the
  lockers followed with its record (`vrecord::Continues`).
- **`host_world = off`** and a session whose join's save failed (`host
world`, said): no record; the V's gains are in memory until the leave's
  save (Leaving, below). It goes with story-coop decision 7.
- What a V wears for a time (effects, health, a clip's rounds), items
  dropped, the host's quest props (given back at the leave).

#### Open, with what was taken

Each "decided by default, 2026-12-13" (Decisions, 10 to 17).

1. **A held record's way out.** Kept, said once a run, until the player
   sets it aside (built 2026-12-19, not run in game): the pause menu's
   Co-op page, out of a session, shows "Set aside earlier co-op gains"
   while a record waits for another V (`coopmenu::Entries`, `waiting`);
   asked yes or no, then every record waiting but the one in hand is
   renamed `aside-vrecord-<stamp>.txt` (its `.bak` too: `vrecord::
ToSetAside`, `AsideName`; `RecordsSetAside`), never deleted: no V takes
   it any more, and renamed back it waits again. Giving one to another V
   is not built: `Restore` sets the loaded V to the record's state, so it
   would take that V's own items (a way to move gains between characters
   needs a differences-only give).
2. **The stash.** What our V stores in the host's world is in its pack at
   home, not in the stash (taken 2026-12-26). Or: the stash in the record,
   set back at home (needs the game).
3. **Carry capacity.** Its shards are counted where the game adds them and
   carried (the user, 2026-12-24).
4. **The join's save for a join of the co-op menu.** None is written (the
   save it loaded is that world; taken): its record goes by the content
   match. Or one more quick save at each such join, stamped.
5. **Applied records.** Removed at the next load (taken). Or kept a few,
   so the join's save loaded again later gives its V the gains again.

### The trip home (the host's world)

With `host_world = on` (the default since 2026-11-29; `story.md`, "The
host's world") a guest plays in the host's world, which its game may
never save, so **every way out loads the guest's own save** and its V's
gains are given back to it (decided by the user 2026-11-29: the co-op
games' model; tier 1 only, `quest-carryover.md`). Driven by
`progress::Home` (`core/include/tandem/progress.hpp`), the V's record by
`vrecord` (`core/include/tandem/vrecord.hpp`); `scripts/tandem/Saves.reds`
and `VRecord.reds`:

1. **The join's save**: before the overlay applies, one quick save of
   the guest's own world (the game's own, `QuickSave()`; a join from in
   game saves, then joins: `TandemJoinSave.SaveThenJoin`, on
   `TandemSystem`'s tick, solo too; until 2026-12-21 it was the story
   side's (`TandemHostWorld.SaveThenJoin`), which runs only in a
   session: from a solo world no save, after a leave a join that waited
   for ever, `hostworld-saved-home`). None is asked under a save lock,
   as the game's quick save key: the join waits (`progress::JoinHoldOf`),
   first for the last session's gains to be given and saved (30 s at
   most), then for the lock: any lock until 15 s after a load, else 10 s
   for one that passes, none for one that lasts (combat, a scene, no room).
   Asked again meanwhile, the last join is made; a leave, or hosting,
   drops it. Until 2026-12-27 one look decided: joined 0.9 s after the
   load, the whole session had no host's world. Not saved in the end, or
   unanswered in 30 s: the join goes on, our own world that
   session (`host world`), unless its world
   was loaded for this join (the co-op menu's join, `HoldEarly`: the save
   it loaded is that world) **and the game has a checkpoint of its
   playthrough** (`HasLastCheckpoint`, the death menu's own test before
   the same `LoadLastCheckpoint(true)`; `progress::OwnSaveOnDisk`,
   `tests/saving_test.cpp`). A new V made for the join (Create a new V)
   is saved as its opening lets it go, before its quests are frozen
   (`TandemNewVSave`, 2026-12-31, not run in game: until then it had none,
   and `HasLastCheckpoint`, true with any other playthrough's save, sent it
   home into another V). Unsaved after all (a lock for 3 minutes, no word in
   30 s: `HostWorld-NewVUnsaved`), it counts as without a checkpoint: no
   overlay for that session (`host world`), it keeps its own world and the
   old steps below, in place and free to save; its next join, by Your V
   from last time, has the host's world. Before 2026-12-13 its leave
   loaded nothing: the V and what it earned ended with the game (read
   offline; `hostworld-checkpoint` and its hand check, not run). The save
   carries the session's stamp (Save
   progression, below). A record waiting for the loaded V is given first
   (step 4's rounds, no save), and the session's record goes on with it.
   Then the baseline: its V's tier 1
   (`vrecord::Snapshot`). The overlay waits for the save's word
   (`OnSavingComplete(success)`); no word in 30 s, or a failure: no
   overlay for the session (`host world`, a notice).
2. **The session**: the game's saves locked as before. The V's record
   (baseline and now) is written to its own file beside `tandem.ini`
   (`vrecord-<stamp>.txt`: "The records waiting", below) every 5 s, at a save the player asks for (whole: "A guest's save in a
   session") and on the way out.
3. **Out** (leave, the host's goodbye, the host lost for 5 s, the pause
   menu's Exit, a checkpoint): the session ended, the record written with
   the V as it leaves, read whole once more (`TandemVRecord.WriteOnLeave`,
   from `Saves.reds`; until pass 6 only the last 5 s snapshot was, and a
   reward or a pick-up of the session's last seconds was lost at home), then
   `LoadLastCheckpoint` (no save between: the newest is the join's).
   The join ends with it: no retry every 5 s (each failed try held our own
   story and the save behind it); solo until a session is chosen again (the
   co-op menu, or tandem.ini's join at the next start; a test reset takes
   tandem.ini's role back). Exiting the game writes the record and exits:
   step 4 runs at its next load.
4. **Home**: once the loaded world plays (2 s), if a record is the loaded
   V's (`vrecord::Judge`: its save is owed it, or the V is the record's
   baseline, `vrecord::Matches`), the ledger is set as the session left it,
   then **rounds, one a second** (at most 7; 5 until 2026-12-13, when the
   giving before them, `vrecord::Diff`, went: one path), the game's saving
   locked while they run (`tandem-home`): the V read as it stands (snapshot 3) against the record's V at the session's end, and what differs set
   (`vrecord::Restore`, `tests/vrecord_test.cpp`; the glue in
   `tests/scripts/VRecord.reds`): the XP first, per proficiency
   (`AddExperience`: level, street cred, every skill, so level-ups give
   their points, read back before any point is counted), then perks and
   attributes still missing (`BuyAttribute`, `BuyNewPerk`), unspent points
   (the target's plus what the purchases left still cost,
   `AddDevelopmentPoints` as a reward adds them), money, item quantities (`GiveItem` by record and seed,
   `RemoveItem`), each unique item's own state (the 17 stats the game keeps
   on it as saved modifiers, loot rolls before the tier and upgrades before
   the level, each set by `AddSavedModifier` of what it lacks, tried first
   as a modifier that is not saved and saved only if it moved the read:
   one the game does not take is never saved, and a worn `Gen_Misc`
   item's Quality refused so is set aside, not counted as left:
   `Items.HolsteredFists`, whose Quality the game forces from the drawn
   arms' at each draw (3 at home, 4 at the leave, hostworld-leave
   2026-12-23; research `progression.md` §13.448), so nothing is lost; why
   hostworld-leave passed before (t3-reg2) is not known, perhaps no arms
   drawn there; one that counts a share of what it is given, a `LootLevel`
   times its item's own roll, gets the step that makes up for it, and a
   `PowerLevel` of 0 its modifiers taken off, as the game does; its parts,
   `InstallItemPart`/`RemoveItemPart` of the item modification system, but
   not a factory part (its record's `slotPartListPreset`) the slot has
   already under another seed: `FindBuilt`), the
   loadout (`EquipRequest`/`UnequipRequest` per slot of the areas a player
   fills), the crafting specs (`AddRecipeRequest`), the garage's vehicles
   (`EnablePlayerVehicleID`) and, last, the V's own boosted stats
   (cyberware capacity: a saved modifier of what `Humanity` lacks once all
   else is set). Nothing is taken back but money and items. Once nothing
   differs, one quick save with the game's "game saved" (a test game,
   `saves = off`, counts it written, its own save lock blocking nothing);
   **the record is applied at that save's word** (or the next save
   written, the player's or an autosave), never before; what never takes
   is the fallback `v
record failed`, with its count. The V now's unique items' own state is
   read 24 items a tick in the session (the 5 s snapshot reads quantities
   only). A perk level's point is a Primary one, a Relic perk's
   Espionage ones (3 for a milestone: `vrecord::Restore`'s `PerkCost`;
   until 2026-12-14 a Relic perk gave a spare Primary point at each trip
   home). Known limits: `story.md`, "What is not overlaid, and why".
5. **A crash** (either game, any moment): the disk has the join's save
   and the last record (about 0.6 s behind a gain). The next load of that V runs
   step 4. A record that is not the loaded V's waits (`v record
held` at each load, its notice once a game run) until that V is loaded.

Gains given with no save since (`owing`: a session that had no host's
world, a save that failed) have one copy on disk, their record. A session
begun again in the same world, no load between, keeps that record in hand
(`vrecord::Begins`), and a record's file goes only by the stamps the loaded
save had (`vrecord::Taken`, `VSaveStamps`): until 2026-12-27 it went
by the running game's stamps, and a crash before any save lost the gains.
The join's save, once written, applies it (`TandemVRecord.JoinSaved`), and
its stamp is the new session's record's (cleared in between until
2026-12-27: the record was then known by its V alone).

#### The records waiting

A record held is never written over (the gap found 2026-12-06: one
`vrecord.txt`, written over by the next session's join, so a guest whose
game crashed in a session, who loaded another save and joined again, lost
the first session's gains for good). Each session's record is **a file of
its own**, `vrecord-<stamp>.txt` (the stamp: the session's start, wall-clock
milliseconds, moved on past any file there: `vrecord::FileFor`); an older
build's `vrecord.txt` reads as the oldest. At each load every record is
read (`TandemWorldOverlay.RecordLoad`; an applied one, given and saved or
the player told to save, is removed). The loaded V takes **only the record
taken from it**: of those waiting whose baseline it is (`vrecord::Matches`),
the newest (`vrecord::Pick`); none is this V's: each waits on (`v record
held`, the newest's differences and how many wait: `vrecord::Held`). A
session begun with records waiting for another V tells the player
(`HostWorld-Waiting`: the earlier gains are kept and wait for the save that
session was joined from). Rules: `tests/vrecord_test.cpp` ("v records: …");
in game: `hostworld-held-kept`. A record whose save is gone waits
(held at each load, said once a game run) until the player sets it aside
("Open, with what was taken", 1, above; `hostworld-held-kept` checks it); two records
from the same save give the one the save is owed, else the newest (the
other was another future of that V: since 2026-12-13 a session begun on a
waiting record goes on with it, so none is made that way). A join by Load game with a save that
is not its playthrough's newest comes home to the newest
(`LoadLastCheckpoint(true)`: the same playthrough's last), where the
record waits for the joined save.

#### A load inside the session

A guest that loads a save from the pause menu stays in the session
(`session.md`, "A save loaded inside the session"). Its loaded V is judged
as at any load (`progress::Home`: given the session's record when it is
the join's save, else held after `kHomeHeldAfter`). Held, the loaded save
is our own world on disk as a co-op menu join's is (`OwnSaveOnDisk`'s
`loadedInSession`: a guest at the world's attach, with a checkpoint of its
playthrough): the host's world goes on over it and a record begins whose
baseline is the V as it loaded, read at the first settled read
(`TandemVRecord`'s `m_loadBaseline`), so what the V earns while it is
judged (up to 10 s) is in that record's gains. Until 2026-12-15 the
baseline was read after the judging (those gains in no record), or, with
the game's saves on, no join's save came and the session went on without
the host's world (`host world`). The old V's play since its record's last
write (at most 5 s) goes with the world the player chose to leave, as any
load discards play since the last save. Read offline; not run.

#### Own bags after a load

The bags a guest's V dropped in the session before such a load are the
session's (`Endpoint::KeepWorldItem`); its pack after the load is either
the record's V (the join's save given the session's record, whose drops
are not in it) or a save's from before those drops (another save, its
record held; an earlier session's record given; `host_world = off`, or no
record). One copy is real, by `progress::OwnBagsReal`: the bags' only when
the loaded V is given the very record that was in force as the load began
(`VBagsRecord`). Until the verdict (the trip home's settle and rounds, no
pickup while they set the V) our own bags are not shown to the new world
(`Endpoint::OurWorldAnew`); then `OurBagsAnew` shows them, or claims each
stack for us and gives it to nobody, so the host takes it out of every
game and nobody picks it up (the pack's copy is the real one). Bags are
ours by the token of each drop in the session (`m_droppedTokens`), asked
about at every load: a bag shown after one load (the record given) is in
the pack again when a later load is of a save from before it (kept per load
until pass 5, 2026-12-15: shown, and in the pack).
Tests: `endpoint_test.cpp` ("the host loads a save inside the session…"),
`saving_test.cpp`. Read offline; not run.

The old steps (`leave = stay|save|reload`, below) are the path with
`host_world = off`: the guest's world was never the host's, so it is put
back in place (as is a session whose join's save failed); both are
registered (`host world`, chosen or state). With the trip home the leave
puts nothing back in place (one way home: `story.md`, "Going home"). A `checkpoint`
with the host's world on writes the record and joins again, nothing
loaded: the record already bounds a crash's loss to 5 s, and the same
record goes on into the session joined again (`vrecord::Continues`: a
record in hand, no load since; until 2026-12-14 a second one began from
the V with the first leg's gains, which no save matched).

### A guest's save in a session

Decided by the user 2026-12-06: **a guest can save in a session, but only
its V, never the world** (the host's story, quest facts, world nodes and
open-world progress stay the host's save's). Its save keys are the
game's own: the quick save key (`gameuiInGameMenuGameController.HandleQuickSave`)
and the pause menu's Save and Quick save (`PauseMenuGameController`'s
`HandlePressToSaveGame`, `HandlePressToQuickSaveGame`), each wrapped in
`Coop.reds`. The wrap only asks `TandemProgress.AskSave` (an atomic, any
thread; `progress::SaveIsOurs`: a guest in a session), which holds the save
for `Saves.reds`' tick (`TakeSave`; under a partner's pause, `AskedWhileHeld`); anyone else's save is the game's own,
under the game's own locks. The pause menu closes on ours (it pauses our
tick); its Save never opens the save list. What the tick does is
`progress::GuestSaveOf` (`tests/saving_test.cpp`; glue
`tests/scripts/SavesTick.reds`):

<!-- prettier-ignore -->
| The guest's world | The save | Its notice |
| --- | --- | --- |
| the host's (the overlay applies) | **its V's record**, written whole now (`TandemVRecord.SaveNow`: every unique item's own state read at once, the ledger, beside `tandem.ini`); no save of the game is written. The join's save stays its own world's and is given this V at its next load: the trip home, after a crash, or at a later start. Any moment (combat, a car, down): it writes a file, nothing leaves | `Saves-GuestCharacter` (what is kept, and that the host's world is not), `Saves-GuestFailed` when the file is not written |
| its own (`host_world = off`, or no join's save) | **a checkpoint** (Leaving, below): the leave puts its world back, the game's quick save, the same session joined again | `Checkpoint-Saving` …; `Saves-GuestBlocked` with why (a car, combat, a scene, down: no leave now), `Saves-GuestNoRejoin` (a session it cannot join again on its own) |
| the join's save on its way | nothing: that save is its world's | `Saves-GuestJoinSaving` |

An exit or a checkpoint under way saves already: nothing more. **Where
the saved V stands**: in its own world, as its own save has it (the join's
save: where it joined from; a checkpoint: where the leave left it, after
the strand rules of `story.md` "Stranded at the leave", whose move comes a
second after the leave and the save two at the earliest: that order is not
checked in game); never in the host's world. **The game's
autosave** stays dropped in a session: the record's 5 s write is the V's
autosave. The game's own "game saved" is not shown for the record (no game
save is written); its own notice says what the save holds.

**The guest's own gigs and activities** (the user, 2026-12-06: a guest may
do gigs and open-world activities on its own, apart from the host; only
the story and its quests stay the host's; its save keeps what it did
itself). What is kept today, and what is not:

<!-- prettier-ignore -->
| What the guest did itself | `host_world = off` (a checkpoint) | the host's world (the record) |
| --- | --- | --- |
| rewards: XP, street cred, money, items, iconics | kept (its own world, saved) | kept (the record) |
| completion: the gig's journal and `*_done` facts, the fixer's counters (reputation, calls, reward car), the hustle's map pin | kept: its own quest graph ran it in its own world, and the leave leaves its gig entries as they were apart (`quest-carryover.md`, rule (a)) | **noted** in the record (its ledger) and **set at home** after the trip home the game's own way: its facts the rest of the game reads (the fixer's loop counts them), its journal quest, its pin; a gig's own quest phase is refused there from then on (the graph position, below); an activity's graph is not moved (no setter: research `story.md` §13.395): its scene can play again at its spot |
| not paid twice at home | yes (done in its own save) | yes: the rewards our own world paid for it are in the ledger, held back at home a moment after it is set and at its pin |

**The graph position** (inventory 61; built 2026-12-21, not run in game).
No call sets a phase's place (§13.395); a gig done apart that stands at
home has its own quest phase refused there instead, by the quest node hook
(`engine/quests.cpp` `ApartRefuses`, core `own::ApartGigs`), in or out of
a session, at every load: its scene is never set again at its spot, its
debrief and rewards never come again; its bugfixing phase runs on the
facts set. No output is run: a gig phase has one output node at most,
mostly no one's signal, and the fixers' loops read the facts (§13.420).

- **Which phases**: `core/src/own_gig_phases.inc`, generated with the
  catalogue (`tools/archive/owncontent.py`; `task exceptions:check`
  regenerates it from the archive cache): per gig, the phase node holding
  all its scenes, by its node path under its gig root (a `phase … gig`
  line of `dist/exceptions.txt`) and the resource it starts; 77 phases
  for 76 gigs. No story name in code.
- **At run time**: the root's path is learnt from its resource, read
  from the quests system's tree of running phases when the gigs are told
  (`RunningPhases`, each phase's children, §13.422; off: the
  `quest phase tree` entry) or from the phase or
  an ancestor on the quest context's stack when a node runs (a phase whose
  graph is inline has no resource: 0); a gig phase running when told is
  confirmed at once (`own::ApartGigs::Learn`); a phase at a gig's path
  is refused, with all under it, only once its resource is the one read
  from the files; another resource there leaves it running
  (`own content partly done`, said once). A gig with no phase known, or
  the hook not in, is the same fallback.
- **Which gigs**: the save's ledger's own content that is a gig made to
  stand here (`own::StandingGigs`), told at each world's attach in or out
  of co-op, the world before's replaced (`Story.reds` `TellGigsApart`,
  `TandemStory.OwnGigsApart`), and again when one more stands or the
  record's ledger comes (`OwnContent.reds` `SendApart`).
- Checked: `tests/owncontent_test.cpp`, `tests/scripts/OwnContent.reds`;
  in game, `own-gig-home` (every gig told as done apart: the root's line
  and the tree's count at once, a gig phase refused, no mismatch). Run
  2026-12-21 on main 471d42cd: no gig node ran in 60 s and the root was
  never met (§13.422), hence the tree's read.

Built 2026-12-06, not run in game (`quest-carryover.md`, "A guest's own
content at home"): the record notes each of the guest's own completions
(an activity by its pin's journal path hash, a gig by its journal quest)
with the rewards its own world paid for it, and the trip home, or a later
load that gives the record, makes each stand in the join's save's world
(`OwnContent.reds`). A guest's own gigs run apart from the host (the
street stories are gig phases, `phase … gig` of `dist/exceptions.txt`, and
`SetApart` follows the same lead as the NCPD activities, `OpenWorld.reds`;
not yet run in game), as NCPD hustles and other open-world activities do.

### Leaving: from the session back to a guest's own saves

`scripts/tandem/Saves.reds`, driven by `progress::Leave`
(`core/include/tandem/progress.hpp`, tested in `tests/progress_test.cpp`);
the script's own tick asks core too (`TandemSaveRules`: `ExitOwes`,
`SavesIdle`, `NoticeOf`, `CheckpointDue`…, `tests/saving_test.cpp`; its
glue in `tests/scripts/SavesTick.reds`):

1. **Session**: a guest in a session. The game's saving is locked (its
   save keys save its V alone, above; three locks, one
   would do: `TandemSystem.IsSavingLocked`, the story's, the
   `SaveLocksManager` reason; queued autosaves are dropped).
2. **Cleaning**: the session is over (we left, or the host is gone). Every
   part of tandem puts our own world back, and `TandemSystem.LeftOver`
   says what is still there:

   <!-- prettier-ignore -->
   | Left | What | Put back by |
   | --- | --- | --- |
   | story | the host's journal entries, our frozen story, the story's lock | `TandemStorySystem.GuestLeave` (journal to its baseline, checked; freeze off) |
   | holds | combat lock, god mode, story effects held for the host's scenes | `ReleaseHolds`, `TakeOffEffects` |
   | difficulty | the host's difficulty | `TandemOutcomes.End` |
   | bodies | puppets, proxies, bodies on their way out | `RemoveAllPuppets`, `TandemNpcs.End`, `ProcessLeaving` |
   | levels | level and enemy scaling modifiers on our own NPCs (host, or a guest owner) | `TandemLevels.Release`, `TandemScaling.End` |
   | world | the host's weather (our weather cycle is off while it is on), our crowd switched off | `TandemWorld.End` (**new**: the cycle stayed off for good), `TandemNpcs.Stop` |
   | down | our V down, out or dying | Revive.reds |

   While anything is left, **no save**. Nothing left for 2 s: clean. Still
   something after 20 s: the lock stays for good, the player is told to
   load their last save, and only a load (or another session's clean end)
   lifts it. A save must never hold co-op state.

   A session begun before that verdict (left and hosting at once, both in
   one opening of the pause menu):
   - we host: only what the session before left counts (its leaving
     puppets, the story's and difficulty's bits, a V left down); the new
     one's puppets, shared NPCs and crowd do not (`progress::LeftOver`,
     `hosting`; they locked saving for good, 2026-12-27). No offer to save,
     and `reload` saves without the load;
   - we join another: its hold of our quests counts, so no verdict (and no
     unlock) until it is in, or given up: the 20 s begin then;
   - our world is still the host's (`TripHome`): nothing begins in it.
     `TandemSystem.AfterHome` leaves, our own save loads, and the session
     chosen begins in that world. Begun at once, the way home was forgotten
     and saving unlocked in the host's world. A session begun again in it
     all the same (a checkpoint's join) keeps its record and its way home.

3. **Clean**: saving unlocks. `tandem.ini` `leave` decides what follows:
   - `stay` (the default): nothing more is done for the player. The guest
     goes on in place, in its own world; the game's next autosave, or the
     player's save, keeps what the V earned. The choice is offered in
     plain words (`TandemSaves.Offer`, 2026-11-28, not yet run in game),
     whether the guest left or the host quit: "Back in your own world.
     Your V keeps all it earned in NAME's game: save to keep it for good"
     (`Saves-Offer`, the host the last one in `recent.txt`; `Saves-OfferAlone`
     without a name), with the game's own quick save key as the HUD's hint
     ("Save your V", action `QuickSave`) for 30 s or until a session starts
     again. The game's own quick save is the yes; playing on is the no (the
     pause menu's Exit still saves first, below). Scenario
     `coop-remembered-v`.
   - `save`: one quick save, the game's own (`QuickSave()`, the one F5
     makes, with its "game saved" notice), as soon as the game's own save
     locks allow it (not in combat, not in a scene; given up after two
     minutes, with a notice).
   - `reload`: that save, then `LoadLastCheckpoint`: the world is rebuilt
     from the guest's own save. **Only with the game's word that the save
     was written** (`OnSavingComplete(success)`; no word in 30 s counts as
     a failure and nothing is loaded), and only when the player chose to
     leave: a host that is lost may be back in seconds, so that is a `save`.

Two more ways out want that save whatever `leave` says, and never load it
(`LeaveInput::save`; tested in `tests/progress_test.cpp`; built
2026-11-21, **not yet run in game**):

- **The pause menu's Exit** (Exit to main menu, `PauseMenuAction.ExitToMainMenu`,
  and Close game, `ExitGame`, which `ShowActionsList` adds on PC): while
  our V's session gains are not on disk (`TandemSaves.ExitOwes`: a guest in
  a session, the steps under way, or `Leave::Owed`, a session that ended
  and wrote nothing since, as `stay` does), the wrap of
  `PauseMenuGameController.OnMenuItemActivated` (`Coop.reds`) holds the
  action. It only reads, then stores the action with
  `TandemProgress.AskExit` (an atomic: the wrap is a UI callback in
  `scripts-threads.known`, not proven to run on the game thread) and closes
  the menu, since the pause menu pauses everyone and our tick with it. The
  tick takes it (`TakeExit`, `Saves.reds`), or the frame call while a
  partner's pause menu holds our world and our tick (`Pause.reds`
  `AskedWhileHeld`: else no exit before they come back): leave as the co-op menu's Leave
  does, with "saving your V before exiting" (`Exit-Saving`); clean, the
  quick save; written, the game's own exit through the system requests
  handler (`GotoMainMenu`, after `ResetChoice`, or `ExitGame`). Waiting for
  the game's locks is cut to 15 s (`kLeaveSaveSoonBy`): not saved, the game
  does not exit and says so (`Exit-NotSaved`: out of the session, save, or
  exit again, which is then the game's own). When no save can be made at
  the press (`TandemSystem.SaveBlocker`, its rule `progress::SaveBlocker`
  beside `SavingLocked` and `LeftOver`, `tests/saving_test.cpp`: combat; a scene, quest or tier
  lock; our V down; co-op state that stayed; any game lock but `Script`,
  the reason assumed for ours and other scripts', unverified), a popup
  says why in words (`Exit-CannotSave`, `Exit-Why-*`) and asks: Yes exits
  without the save (the game's own Exit, re-run through the wrap), No
  stays. A host owes nothing, but its Exit is held too while it is in a
  session, and with guests in it a popup names them and asks
  (`Exit-HostAsk`, 2026-12-26, not run in game): the main menu detaches no player in 2.50, so the game's own
  Exit left it hosting from the main menu, its guests on a world gone
  (`exit-host`, 2026-11-21). The tick ends the session (`EndForExit`: the
  goodbye), then exits.
- **The checkpoint** (tandem.ini `checkpoint`, minutes, 0 to 240; `0`, off,
  by default, as `save` and `reload`: it writes the player's saves): every
  N minutes in a session, at a safe moment (`CheckpointBlocker`: playing,
  not in a vehicle, nothing `SaveBlocker` names), a guest that joined by a
  choice it can make again (`TandemProgress.KeepRejoin`: role join, its
  address or code) leaves with "checkpoint: saving your V", saves, and
  joins the same session again (`Rejoin`, then `BeginSession`), saved or
  not (`Checkpoint-Saved`, `Checkpoint-Failed`). The smallest safe form of
  the in-place checkpoint weighed under Crashes: it reuses the leave steps
  as they are, so the save holds nothing of co-op, at the price of a leave
  and a join (the others see us go and come back, puppets and proxies
  rebuilt, the clock back to ours and then the host's again).

Our own clock: the host's clock moves a guest's while it follows it. When
the player leaves by choice the guest's clock goes back to what it would
say had it played alone (the game time minus what the host's moved it);
when the host is lost it stays the host's until the session is back or the
player leaves (a clock that jumps twice is worse than one that is ahead).

Parked car copies stay (deleting one froze the game) and are never saved.
A guest's own NPCs that were hidden near the host stay hidden until they
stream out: `stay` and `save` live with that; `reload` does not.

### Weighed

`reload` is the clean answer (one loading screen on leaving a session, as
any co-op game has, and the guest's world is exactly its save plus its V);
`save` is the safe middle (the V's gains are on disk within seconds of
leaving). Both **write the player's saves**, so they are off until someone
has looked at them in game with a save they can lose: the default is
`stay`, which writes nothing and is what the scenarios run; the user kept
it (Decisions). Before offering the others: check `saves-leave` (stay),
then `leave = save` by hand, then `reload`.

### Should a guest be offered the host's quest progress?

No, not into its story. Reasons: a quest's state is thousands of facts and
phase positions the guest's own graph did not produce (the freeze exists
because writing them corrupts a save); the guest's own choices in that
quest would be overwritten by the host's; and rejoining the same host later
needs none of it (the host's save has it). What is kept instead is what the
player can see they earned: the rewards (once, by the ledger) and
everything their V picked up.

What could be offered later, as a choice at the end of a session and built
on the node-level replay of milestone 6: "mark the quests we finished
together as done in my game" for quests the guest had **not started**,
by running their own completion in the guest's graph. Not before the
story work makes that safe.

### Autosaves on the host

The host's autosaves and saves go on as in solo. They hold no co-op state
(the audit below); the level modifiers are unsaved by construction. A
host's save freezes its game for a moment: guests extrapolate its V and
NPCs through it like any hitch.

### Crashes

<!-- prettier-ignore -->
| Who crashes | What is left |
| --- | --- |
| A guest, mid-session | Its newest save is from before the session (the join's save with the host's world), or its last checkpoint: its story is intact. With the host's world on, its V's record (about 0.6 s behind a gain, 2.5 s in a stream of them; 7 s for XP alone and while the pack never rests) is given at its next load (The trip home), before the host's world when that load is a join; off, **what its V earned since is lost**, and the reward ledger entries with it (paid once or never). The host's world is untouched; the guest's revive, hold, pause, trade and seat end within 5 s. |
| A guest, after leaving with `stay` and before any save | The same loss: `leave = save` closes this window, and the pause menu's Exit saves first (`Leave::Owed`). |
| The host | Its last autosave: the world goes back to it for everyone. The guests' session ends; their own worlds come back (the leave steps), their Vs keep what they earned since joining, **including rewards of quest steps the host's save no longer has**. When the host replays those steps, the guests' ledger pays nothing twice. Kill XP and loot from the lost stretch stay with whoever got them: a few minutes of gains, the price of no shared ledger. |
| The host exits (the pause menu) | Not a crash: its guests hear its goodbye at once (`Bye` "left the session", sent as its world detaches, `EndSession` then `TandemNative.Stop`, or at the latest as the plugin unloads on quit); a guest that hears nothing ends 5 s later all the same. Their leave steps run as for a lost host: their Vs keep what they earned in the running game, and their own Exit saves it first. Checked in the code, unchanged; scenario `exit-host`. |
| Either, during a trade | Before the commit: nothing changed hands; what a guest held for the table is in its record. After it: each game that heard the commit applied it once, a guest's record written at once; a guest that left before that is settled at its return to the session ([`trade.md`](trade.md)); one that never comes back to it, or is home alone first, is the window left |

A guest saves its V mid-session by its own save keys ("A guest's save in
a session": the record in the host's world, a checkpoint in its own) or
the timed checkpoint (Leaving, above): it leaves, saves and joins again.
An in-place save of its own world, without the
leave, would have to put the journal back, be sure no quest signal is held
by the freeze (a save written with one held loses it on load), switch
difficulty and weather back, save, and take it all again, under a fade:
possible, once the leave save is proven in game; until then the checkpoint
goes the leave's way.

**Quitting the game without leaving the session**: the pause menu's Exit
runs the leave steps and the save first (Leaving, above). Alt-F4, a crash
or a killed process cannot be caught: the world goes away before anything
can be saved, so what the V earned since its last save is lost, as in the
first row. The checkpoint is the answer to those: it bounds the loss to its
period (with `checkpoint` off, the default, to the whole session).

### Saved state: the audit

Nothing co-op-only may reach a save. What was checked, on a guest (which
only saves after the steps above) and on the host (which saves any time):

<!-- prettier-ignore -->
| State | Saved? | Why not, or what handles it |
| --- | --- | --- |
| Puppets, proxies, car copies, their items | no | dynamic entities with `persistState` and `persistSpawn` off; a puppet's look and weapons are in its own inventory |
| NPC level modifiers | no | `AddModifier` (the saved kind is `AddSavedModifier`); taken off at the session's end |
| Enemy scaling modifiers (`npcs.md`) | no | `AddModifier` too; taken off when an NPC is no longer shared and at the session's end |
| Attitudes of puppets and proxies | no | set on unsaved entities; group relations are never written (Attitudes.reds) |
| The host's difficulty on a guest | no | given back at the session's end; a save is locked while it is on |
| The host's journal on a guest, its frozen story | no | restored and checked before saving unlocks; a mismatch keeps the lock |
| Restrictions and holds on our V (scene holds, god mode, ride-along, story effects, revive floor) | no | released at the session's end; "holds" keeps the lock until they are; a load clears what a save could have kept (Transit.reds) |
| The host's weather on a guest | no | **fixed here**: the weather cycle is given back at the session's end, and the lock holds until it is |
| The host's clock on a guest | the number, yes | harmless: a clock ahead is a time skip; put back when the player leaves by choice |
| A guest's crowd switched off | no | given back at the session's end; "world" keeps the lock until it is |
| Status effects a guest's hits put on the host's NPCs | yes, on purpose | they are what happened to the host's world |
| XP markers of a guest on the host's NPCs | no | **fixed here**: no longer forwarded |
| The host's queued skill XP for NPCs a guest killed | no longer | **fixed here**: paid as an assist |
| The reward ledger | yes, on purpose | a quest paid in co-op pays nothing again |
| A vendor entry for a proxy in a guest's `MarketSystem` | no | **fixed here**: a proxy's attach request is skipped, a detach never makes one (Vendors.reds); a shop opens on our own copy only |
| A trade's table | no | nothing moves before the commit ([`trade.md`](trade.md)) |

## Decisions

Decided by the user 2026-11-19 (the recommendations, and `stay`):

1. **`leave = stay`**: a guest that leaves stays where it is; `save` and
   `reload` stay options, off until checked in game with a spare save.
2. **The clock on leaving**: back to the guest's own timeline (built).
3. **Vendors**: option 1 above, a guest keeps its own vendors (built,
   "Vendors"). Open: a dead vendor stays hidden only for the session (the
   host's save has it dead; a guest's own save keeps it alive).
4. **The host's quests in a guest's story**: no; later an offer for quests
   the guest had not started.
5. **Assists**: skill XP only; changed 2026-12-26: level XP and street
   cred too for who took part ("XP rules").
6. **Guest checkpoints mid-session**: after the leave save is proven.
   Built 2026-11-21 as leave, save, join again (Leaving), off by default
   (`checkpoint = 0`) until checked in game with a spare save; not yet run
   in game.
7. **The pause menu's Exit as a guest**: runs the leave steps first (a
   short "saving your V" step), not a warning. Built 2026-11-21 (Leaving),
   with a question only when no save can be made; not yet run in game.
8. **NPCs with no content assignment** keep their level. If the game shows
   that most enemies have none, they should follow the mean by the plain
   difference instead (`progress::NpcShift` already does that when no curve
   is read): a one-line change after the first in-game count.
9. **A guest saves in a session, its V only** (the user, 2026-12-06: "a
   guest should be able to save but only his characters then (not the
   world etc)"). Built 2026-12-06 ("A guest's save in a session"); not yet
   run in game.

Decided by default, 2026-12-13 (the user asked for the design to be built;
each is the recommendation of [Save progression](#save-progression), to
overturn there):

10. **One mechanism**: the V's record and the trip home; no second path
    grows (`host_world = off` and `leave` go with story-coop decision 7).
11. **The save says whose a record is** (two numbers saved with it), the
    content match kept for saves with no stamp and older records.
12. **A join gives what waits first**; the host's world waits for it.
13. **No story on a guest's save** (story-coop decision 3 stands): nothing
    fell out for free.
14. **A held record never expires** and is never given to another V; its
    notice once a game run.
15. **A record of another game patch waits** until a build has its table.
16. **Cyberware capacity is carried by its stat; carry shards and the
    permanent foods by their count** (a booster cannot be told from a shard
    by reading the stat, and the save's counter of a food stops at the
    fourth of its five steps).
17. **The stash moves nothing in the host's world** (2026-12-14; until
    then its gap was documented): the storage screen is looked at, never
    moved from, while the V's record is in force (Not carried, below).

## Tests and tools

- Core: `tests/progress_test.cpp` (the mean, the NPC and proxy modifiers,
  every path of the leave steps, the levels over a session: joins,
  level-ups, leaves, a vanish, late joiners), `tests/protocol_test.cpp`,
  `tests/vendors_test.cpp` (every answer of `vendors::Decide`, the book,
  `NpcVendor` on the wire; over a session: the host's and a guest's
  vendor reach who sees them and late joiners, only the owner names one,
  a death, a knock-out then a death, is everyone's once).
- Mock player: `--level N` (its V's level), `host --npc-level L` (the
  level it says its NPCs have), `host --vendor REC@X,Y,Z#ENTITY` (a
  vendor NPC of ours named as that vendor's id; `--vendor-crowd`: not a
  placed NPC), `--vendor-dies N`.
- In game: `tools/game.sh cmd progress` logs the leave step, our lock, the
  game's locks, what is left of a session, the save owed, the exit held,
  the checkpoint, and the levels; `cmd exit check` what the pause menu's
  Exit would see (owed, the blocker, the game's locks by reason);
  `cmd exit menu|desktop [dry]` that Exit from the tick (no popup: a
  blocker is only logged; `exit menu anyway` answers its "exit anyway"); `cmd checkpoint [dry]` a checkpoint now (`dry`:
  the save counted as written and the exit only logged, so scenarios never
  write the player's saves); `cmd save [dry]` the save keys' ask
  (`AskSave`; `dry` taken at once, a checkpoint's save counted as written);
  `cmd vendor`
  the vendors' proxies and their answer, `vendor near` / `goto` our own
  nearest vendor, `vendor open` / `close` the shop, `vendor own` the screen of a vendor of our
  own world, `vendor trunk` the storage screen of the vehicle V sits in.
- Save progression: `tests/vrecord_test.cpp` (whose record by the save's
  stamps, versions 1 to 4, another patch's record, the session that goes on
  with a record, the vehicles and boosts, the last-good copy, and "v
  journeys": 300 seeded runs of joins, crashes and failed saves on a model
  of the game's saves, nothing lost and nothing twice), `tests/saving_test.cpp`
  (a save asked while a record is given before the host's world), the VM
  glue `tests/scripts/HostWorld.reds` and `VRecord.reds`; test commands
  `test query vitem capacity | shard N | stamps | took N`
  (`VRecordTest.reds`); scenarios (not run yet) `hostworld-rejoin-carried`,
  `hostworld-record-taken`, `hostworld-saved-home` (the one that saves, on
  a test instance), `hostworld-capacity`.
- Scenarios (not run yet): `levels-host`, `levels-guest`, `saves-leave`,
  `exit-guest`, `exit-owed`, `exit-host` (a real exit to the main menu: the
  guest hears the host's goodbye), `saves-checkpoint`, `story-session-items`, `trade-peer`, `garage-guest`, `garage-lend`,
  `vendor-guest`, `hostworld-save` (a guest's save in the host's world: the
  record read back at once, then killed: its own save loads as before the
  join with the V the save kept), `saves-guest-own` (in its own world: a
  checkpoint, dry).
