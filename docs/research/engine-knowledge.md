# Cyberpunk 2077 co-op — knowledge harvested from Night City Online (NCO) and the campaign fork

Facts only, for a clean-room rebuild on game patch **2.50** (RED4ext C++ + redscript, Proton). No code
was copied; each fact names where it came from.

**Sources and abbreviations** (read on 2026-11-17; nothing below is copied code)

- `NCO` = Night City Online, https://github.com/ofmiceandcam98-eng/CyberpunkMP at `92474fc9e470`,
  a CyberpunkMP fork ported to patch 2.5. Paths written `cpmp/nco/...` or bare `code/...` are in
  that repository. Its own name for the game build: "2.5". Its history before 2026-11-01 ran on **2.31**.
- `CAMP` = the story co-op campaign fork (2.31 core + campaign plugin),
  https://github.com/ziomek123pl4-lang/CyberpunkMP at `f3b4df24435a` (`cpmp/campaign/...`).
- `CW` = Codeware (MIT), https://github.com/psiberx/cp2077-codeware at `60c4ab59035f`
  (2026-11-14) (`cpmp/codeware/src/...`) — the reference for what is known-good on 2.5.
- `addr` = the game's own `bin/x64/cyberpunk2077_addresses.json` from patch 2.50 (linker map
  2026-10-19). "in 2.50" means the hash exists in that list; most are unnamed there.
- `MAP` = NCO's `docs/MAP.md`.
- Commit hashes (8 hex) are NCO commits; their bodies are summarised in `nco-commits.md`; the
  campaign fork in `campaign-fork.md` (both next to this file).
- **Era**: game patch 2.5 shipped 2026-10-22 (`5e749fa6`); NCO's 2.5 port began 2026-11-01 (SDK
  vendored that day), so only commits from 2026-11-01 to 2026-11-10 (test.68…test.91) carry 2.5
  measurements. Everything in `MAP` dated August/September 2026 is 2.31 knowledge.

**Tags**: [2.5-verified] = NCO notes say it ran on 2.5, or CW uses it today; [2.31-only] = decoded/used
on 2.31 and not re-verified (or known different) on 2.5; [broken-on-2.5] = recorded as crashing/failing
on 2.5; [unverified] = built, never proven live; [2.5-untested] = read from the 2.50 game's own
scripts, not yet run in game; [to-hear] / [to-see] = built, only a person in the game can tell
whether it sounds or looks right; [native] = decided inside the engine, no script lever found. [2.51-offline] = re-measured
offline on patch 2.51's exe (3.0.88.65183; disassembly, Ghidra, a live RTTI dump), not yet run in game
(RED4ext had no 2.51 build then).

**The 2.31→2.5 rule NCO learned the hard way** (`code/client/Game/CharacterCustomizationSystem.h:111-119`):
"Every raw offset, hand-numbered vtable slot and engine-struct mimic in the client was decoded on 2.31
and carried into the 2.5 SDK merge unverified - and on 2.5 they have overwritten a character, crashed
every client dressing a remote player, and crashed every client moving one." Address-library _hashes_
survived the patch (every hash both repos use is present in the 2.50 list); hand offsets and vtable
slots did not.

## Where each section is

The facts live in `engine/<File>`; a citation such as "§13.19" is
found through this table, each number once.

<!-- prettier-ignore -->
| § | Title | File |
| --- | --- | --- |
| 1 | Networking stack and protocol | `networking.md` |
| 2 | Spawning remote player puppets | `puppets.md` |
| 3 | Moving puppets — every method tried | `puppets.md` |
| 4 | Animation | `animation.md` |
| 5 | Appearance / character customization | `appearance.md` |
| 6 | Vehicles | `vehicles.md` |
| 7 | Quests / facts / scenes (campaign fork + NCO) | `story.md` |
| 8 | Combat / NPC / damage | `combat.md` |
| 9 | HUD / UI / archives / tweaks / saves / Steam | `ui.md` |
| 10 | Build gotchas (NCO, Windows/MSVC) | `build.md` |
| 11 | Address-hash table | `build.md` |
| 12 | tandem's own measurements | `measurements.md` |
| 12.1 | V's body for a remote player | `measurements.md` |
| 13 | Reverse engineering of the running game | `re.md` |
| 13.1 | RTTI, as the game holds it | `re.md` |
| 13.2 | Animation: from an entity to its pose | `animation.md` |
| 13.3 | Animation: where a frame's pose is produced | `animation.md` |
| 13.3b | The whole per-entity animation job | `animation.md` |
| 13.4 | What V's entity is made of | `appearance.md` |
| 13.5 | NCO's hand-numbered slots, checked against 2.50 | `re.md` |
| 13.6 | Moving a vehicle we do not simulate | `vehicles.md` |
| 13.7 | Naming NPCs across games | `npcs.md` |
| 13.8 | Crashes that look like freezes, and three ways to cause them | `re.md` |
| 13.9 | A guest's own NPCs off | `npcs.md` |
| 13.10 | Damage to an NPC another game owns | `combat.md` |
| 13.11 | Host NPCs against a guest's puppet | `combat.md` |
| 13.12 | Splitting a hit between the attacker's game and the target's | `combat.md` |
| 13.13 | Calling a script static function from the plugin | `re.md` |
| 13.14 | Quickhacks between games | `combat.md` |
| 13.15 | Quest phases: making a node wait | `story.md` |
| 13.16 | Story levers in the scripts | `story.md` |
| 13.17 | Attitude groups and a puppet's record traits | `npcs.md` |
| 13.18 | Fast travel and regroup | `travel.md` |
| 13.19 | Loot: corpses, dropped items, quest items | `loot.md` |
| 13.20 | Down, revive, respawn: the levers; seated, in water, spots | `revive.md` |
| 13.21 | An NPC's animation state, for a brain-off proxy | `npcs.md` |
| 13.22 | Every way a V moves: the signals, and NPC bodies in water | `puppets.md` |
| 13.23 | Scenes: what kind, from the game's data | `story.md` |
| 13.24 | A hit's whole outcome | `combat.md` |
| 13.25 | The main menu and the pause menu, for a co-op entry | `ui.md` |
| 13.26 | Other worlds: cyberspace, braindances, replacers | `elsewhere.md` |
| 13.27 | The NCART metro, rides and quest vehicles | `transit.md` |
| 13.28 | Firing an NPC's shot from a proxy | `combat.md` |
| 13.29 | What a quest's completion is made of, and what quests test | `story.md` |
| 13.30 | Devices and world objects | `devices.md` |
| 13.31 | Per-player regions: brains, state, pins, crowd | `regions.md` |
| 13.32 | Traffic and world vehicles | `traffic-police.md` |
| 13.33 | Police: the prevention system | `traffic-police.md` |
| 13.34 | Traffic and police: open questions (need the game) | `traffic-police.md` |
| 13.35 | Presence: a remote V seen and heard | `presence.md` |
| 13.36 | The Relic tree's levers | `combat.md` |
| 13.37 | Phantom Liberty: the game's own check | `ui.md` |
| 13.38 | Progression, economy, saves, items (levels, XP, vendors, trade) | `progression.md` |
| 13.39 | Pings, tags, reveals and waypoints, for comms | `ui.md` |
| 13.40 | The scanner's slow time | `time.md` |
| 13.41 | Vehicle combat: the hooks and setters | `vehicles.md` |
| 13.42 | Time dilation in a shared world | `time.md` |
| 13.43 | The car radio and the pocket radio | `vehicles.md` |
| 13.44 | Combat state, detection and stealth for a guest | `stealth.md` |
| 13.45 | Gameplay restrictions, and a guest wearing the host's | `story.md` |
| 13.46 | Takedowns, finishers, carried bodies and "the player" reactions | `stealth.md` |
| 13.50 | Enemy scaling: the stats and how modifiers stack | `combat.md` |
| 13.55 | Does this game have a record, and its vanilla stand-in | `mods.md` |
| 13.60 | Breach Protocol: where a breach's outcome becomes effects | `combat.md` |
| 13.65 | Interactions: where a choice goes, what casts the doer | `story.md` |
| 13.70 | World vehicles changing hands, the owner's turret, passenger combat in a copy | `vehicles.md` |
| 13.75 | A status effect's look, without its gameplay | `combat.md` |
| 13.80 | Vendors: what the shop's screen is bound to, from a proxy | `ui.md` |
| 13.85 | Apartment interactions: what runs them, what they change | `apartments.md` |
| 13.90 | The world's objects: a ping's beams, a turret's fire, physics destruction | `devices.md` |
| 14.1 | What a script can do | `autopilot.md` |
| 14.2 | Virtual input | `autopilot.md` |
| 13.91 | A V's movement noise, and the gates that ask for the player | `stealth.md` |
| 13.92 | Contests: what the game's own data says of a fist fight, a race, a shooting competition | `story.md` |
| 13.93 | Swimming's effects and sounds, a projectile put on a path | `presence.md` |
| 13.94 | Placed NPCs: static ids, the ledger's hiding and bodies | `regions.md` |
| 13.95 | The overlap: the crowd's density in parts, null areas, a despawn probe | `regions.md` |
| 13.96 | Spectating: what makes a scripted moment, a V the NPCs do not see | `story.md` |
| 13.97 | An item taken from a slot still spawning it is destroyed | `presence.md` |
| 13.98 | Two engine crashes on an entity gone: the transform update, the AI workspot's end | `re.md` |
| 13.99 | One journal change moves others: the engine's rules | `story.md` |
| 13.100 | The physics queue while the world is paused | `time.md` |
| 13.101 | Removing a car copy: the stub path, and what crashed | `vehicles.md` |
| 13.102 | The strategy pre-check needs all seven strategies | `traffic-police.md` |
| 13.110 | Viktor's clinic: where, and when the story has it | `revive.md` |
| 13.111 | Quest prefabs: how a phase loads an interior, and how another game can | `story.md` |
| 13.112 | The story's gates: the Watson lockdown and Dogtown's gate | `story.md` |
| 13.120 | The runtime mode, and the gate every replication native has | `multiplayer-leftovers.md` |
| 13.121 | Who controls an entity: three per-object fields | `multiplayer-leftovers.md` |
| 13.122 | The player system has a per-peer table; the single-player manager has one player | `multiplayer-leftovers.md` |
| 13.123 | What vanilla reads to treat an object as a player | `multiplayer-leftovers.md` |
| 13.124 | The Muppet, the multiplayer's remote character | `multiplayer-leftovers.md` |
| 13.125 | Smaller leftovers checked | `multiplayer-leftovers.md` |
| 13.130 | A new game from the main menu, and a fresh V's first moments | `ui.md` |
| 13.131 | The campaign's quest ids, as the 2.50 scripts name them | `story.md` |
| 13.132 | Whether the game lets V fast travel now | `story.md` |
| 13.133 | Tracers, ricochets, a charge's glow, an NPC's guided round | `presence.md` |
| 13.134 | Which workspot an actor plays: the game's instance map | `npcs.md` |
| 13.140 | A dynamic entity deleted before its stub exists: freed under the population system | `vehicles.md` |
| 13.141 | A teleport of the player's mount every frame stops every spawn; the vehicle's kinematic move | `vehicles.md` |
| 13.142 | An NPC detached in the middle of an action: its dismemberment component read after its own detach | `re.md` |
| 13.150 | CrystalCoat / TwinTone: a vehicle's custom paint | `vehicles.md` |
| 13.151 | Dual wielding (akimbo): two weapons, two state machines, what tells them apart | `combat.md` |
| 13.153 | A choice of our own on a puppet's interaction component | `story.md` |
| 13.154 | Two crashes of a guest riding with the host (an NPC mounted while V is mounted; HideIrreversibly on an armed NPC); the senses' meter on an NPC body | `npcs.md` |
| 13.155 | A vehicle's physics state, the engine's kinematic drive (DriveToPoint's bit 0x100), the move on a kinematic body, what reads a vehicle's speed | `vehicles.md` |
| 13.156 | Traffic lights: the native crossing tells each light its colour; a crossing's walk markings (`TrafficZebra`) | `traffic-police.md` |
| 13.157 | A Dispose during the scene's detach phase: one entity detached on two threads; a stub left pointing at a disposed entity; the dispose gate | `vehicles.md` |
| 13.158 | The crowd's spawners: its managers, the parking-space spawner, the quest's crowd switch | `traffic-police.md` |
| 13.159 | Where an NPC's voice line starts: one event on the entity, whoever asks | `npcs.md` |
| 13.160 | The quest's own fade, and the game's choice widget | `story.md` |
| 13.161 | Where a ragdoll keeps its bones: its graph nodes, its component, the cut multiplayer's replicated state; what did not pose a copy | `presence.md` |
| 13.162 | A ragdoll's replicated state: the component's read and apply of its bodies (vtable slots 52, 53), used for corpses | `presence.md` |
| 13.163 | A call of the game's for a contact that is no journal entry: the phone system takes any name, the call UI a `gameJournalContact` made at run time | `ui.md` |
| 13.164 | A scene's camera is a baked animation (no camera stream into a scene); the cut multiplayer ran scenes on every peer, players cast by network id | `story.md` |
| 13.165 | The summoned car: its states and events, one body per garage vehicle | `vehicles.md` |
| 13.166 | The garage's sweep: a summoned car it no longer needs goes far and out of view | `vehicles.md` |
| 13.167 | An NCPD activity's pin by its journal path, its phase read and set from outside | `story.md` |
| 13.168 | A map pin tracked again from outside (the system's own tracker); Dogtown's open-world pins are points of interest; Dogtown's quest phases and what starts them | `story.md` |
| 13.169 | Physics props: what a script reaches of a prop's body, and which props have no entity | `devices.md` |
| 13.170 | The prevention system's stars follow its agent registry, not its viewers; what a viewer does | `traffic-police.md` |
| 13.171 | How many of the city's physics props are world nodes: about 9 in 10 near V; their name, what is known of their bodies | `devices.md` |
| 13.172 | Voice triggers: the audio system's own lines for an NPC (combat and idle chatter), `entTriggerVOEvent` built and queued | `npcs.md` |
| 13.173 | An explosive's exploded look without its blast (its resolve's `ToggleVisibility`); its kin; an automatic door | `devices.md` |
| 13.174 | Every replicated state: components' fill/apply in vtable slots 52/53, entities' in 47/48, all null in single player; the table of owners, addresses and hashes | `multiplayer-leftovers.md` |
| 13.175 | The entity states: puppets, devices, grenades, attachments (a puppet's actions, events, health and armor; a device's versioned script apply; an attach's record) | `multiplayer-leftovers.md` |
| 13.176 | NPC animation and AI states: the cut pair is the path tandem already takes | `multiplayer-leftovers.md` |
| 13.177 | Hands, status effects: thin over the transaction and status effect systems | `multiplayer-leftovers.md` |
| 13.178 | The weapon's shot replay: attack record, target, offset on the target; the shoot under `AI_ShootAt` | `multiplayer-leftovers.md` |
| 13.179 | Dead ends, and the cut design against tandem's (vehicles, props, destruction, inventory, weather, game systems; domain by domain) | `multiplayer-leftovers.md` |
| 13.180 | Playing one scene on every game: CreateSceneInstance from code, the one actor dispatcher, findNetworkPlayer in single player, the cut multiplayer's client path, what a copy emits | `story.md` |
| 13.181 | Bosses' own scripts: phases as status effects moved by health listeners and tags, weak spots, the boss bar's triggers, what reads the local player, boss takedowns | `npcs.md` |
| 13.182 | Remote views: what takes the player's camera off V's body | `devices.md` |
| 13.183 | V's poses with no third-person animation: two rigs, what scenes and workspots author for each body (no scene's player set on a base rig, most scene workspots first person), V's lipsync sets, no face in first person | `story.md` |
| 13.184 | Where a scene attaches lipsync to an actor: the lipmap lookup by scene and voicetag, the per-performer anim-set requests (eight kinds), the face component a lipsync request needs; outside a scene none: NPCs' barks are voiceset scenes | `story.md` |
| 13.188 | A device's quickhack: its action by class, its state's start and end (`IsInvestigated`), the entity's look, its `Distract` stimulus and instigator, what the hacker pays | `devices.md` |
| 13.191 | What sets the world a quest leaves (its nodes, not its facts), the 372 world-visible facts a frozen guest's open world reads (the Watson lockdown is `watson_prolog_lock`), the story's own community entries, nodes and variants | `story.md` |
| 13.192 | A crowd manager switched off keeps its agents: the crowd's walk writes through a freed entity; the managers' spawn, cleanup, drop mark and released-stubs listener | `vehicles.md` |
| 13.193 | Where `questWorldStateSystem` keeps the world nodes shown (+0x70) and the prefab variants (+0xe8), their setters' slots and hashes, the replicated state | `story.md` |
| 13.194 | A passer-by hidden from a script tick (`HideIrreversibly`, the scene's detach request): the crowd's walk writes through it freed; the stub system's entity links, a manager's update stopping when the player stays | `vehicles.md` |
| 13.195 | The arm Projectile Launch System: its item, its rounds (parts), how a round is fired, and why a copy's action is the local player's | `combat.md` |
| 13.196 | What puts a follower in combat: the player's combat or a combat command (`CommandCombatTarget`), never a threat alone; when it is asked again | `npcs.md` |
| 13.197 | An NPC's shot at a point (no target: Placide, the Defender droid) and whom it is at; melee NPCs that stand and taunt at a puppet, what the logs show and the navigation probe | `combat.md` |
| 13.198 | The crash at exe+0x53A742 (b30, b32): a vehicle teleported while its physics object lacks +0x68 (the physics state's setter), not a controller's Detach; the vehicle teleport guard | `puppets.md` |
| 13.199 | Bosses against a puppet (b32): Placide's and the droid's shots name a target that is no puppet, Chimera's all aimed to miss, Sasquatch's grab repeated without a hit; the AI action target `Player` and `IsTargetObjectPlayer`; the probes | `combat.md` |
| 13.200 | A forwarded area attack (a grenade's `PlayerHit`) reaches the damage pipeline's first script step with no damage; an NPC on the open ground under a landing cannot shoot a V on it | `combat.md` |
| 13.201 | A non-lethal last blow (a bleed tick, gorilla arms) knocks out an NPC that can be defeated, never kills it; the deflected bullet's attack; gorilla arms' charged blows: short reach (1.5 m), yet missing a proxy from 0.7 m too (open, probed); a proxy's health in points is not its owner's (a guest's last blow is only logged; why: §13.223) | `combat.md` |
| 13.202 | Whom an NPC fights among two Vs: vanilla's threat sum keeps its first target (hysteresis) until damage, distance or sight change; a turret's `RecognizeTarget` gates; Woodman is rarity Normal, no boss | `combat.md` |
| 13.203 | When a forced ragdoll gets its physics body: only from a pose the animation system made (a body on screen within 50 m, or forced visible); a request otherwise waits | `presence.md` |
| 13.204 | Two Vs on one spot shove each other down the street (each copy drawn behind its V walks into ours): V's template's "Player Blocker" capsule (`Collider`) pushes, toggled off while touching; vanilla's collider switch for a body that must not push | `puppets.md` |
| 13.205 | Who comes to look at a distraction: the device's willing investigators, filled by the quickhack wheel's hover over the action's stim range (12 m for a vending machine) | `devices.md` |
| 13.206 | Melee NPCs against a puppet: `NPCPuppet.OnPostInitialize` switches its visible object off (detection 0, taunts); a boss's grab at a puppet loops on the owner while only the victim's game plays the pair; the AI's sub actions a script sees | `combat.md` |
| 13.207 | Placide and the Defender droid at a puppet: the owner's shooting action holds in Shoot and never reaches `AIWeapon.Fire` (no `NpcShot`), while the partner's proxy fires its own rounds; the probes | `combat.md` |
| 13.208 | The AI's player-only conditions in TweakDB: the Sasquatch archetype grabs until its target wears the grab's mark (`NetwatcherGeneral`); `Condition.TargetIsPlayer` (19 lists: the shooting pause, accuracy, hacks, grenades) is false for a puppet; Cerberus's grab in its behaviour tree | `combat.md` |
| 13.209 | Cerberus's behaviour tree: it turns and sprints to the local V (`AIActionTarget.Player`) but grabs its combat target along its own facing, so at a puppet it swept past every second; its grab is a finisher pair with no half for an NPC rig | `combat.md` |
| 13.210 | Where the world places traps (mines) and sniper nests: quest phases (Dogtown's `loc_ma_ij_02`, the Badlands' `ma_bls_ina_se1_08`), then Dogtown's sectors, exact (90 mines, one nest: q303's) | `devices.md` |
| 13.211 | A move component holds one controller (`AttachController` replaces ours unless the current one's priority at `+0xC` holds); a proxy's own behaviour tree, in combat with its tracker on again, took it and walked the body off; tracker off and ours back once the idle controller runs | `puppets.md` |
| 13.212 | A world node prop's body (the instance's physics proxy at +0x160, actor = instance index; a body interface reaches it), its name in every game (no global id: a hash of its setup's pose), its instances (attach/detach) | `devices.md` |
| 13.213 | A world node prop's break (its controller's health bytes, its hit listener at +0x100, the engine's own break of one instance); the dynamic mesh (+0x108) and physical destruction (+0x1E8, pieces as actors) nodes' bodies | `devices.md` |
| 13.214 | A proxy's stopped shots came after our V was down (the probe's ray at a downed V's head slot under the floor); the blocks reached the blade; pair-blade-deflect failed on its V going down under `god immortal` | `combat.md` |
| 13.215 | A world node instance's wake (its woke bit, a hit with no impulse); a body's changes queued, a later one of a kind overwriting the first; the fracture notice at a wake; the bag and postal box by the test field | `devices.md` |
| 13.216 | How a vendor's default dialogue waits for V: its talk choice's reach (Misty: 2.8 m, 82°, the scene's interaction shape); where Misty and Viktor stand (sectors); the targeting system did not list Misty, never shared by the host | `story.md` |
| 13.217 | A crowd car's riders: spawned by its occupant spawner only with the car's full appearance (17.3 m gate), kept mounted but detached while far from the camera: not found, not shareable | `traffic-police.md` |
| 13.564 | Why a far body never ragdolls again, and why a laid one never slept: the engine drops requests while its component says active, and no handler takes `RagdollPutToSleepEvent`; the engine's own sleep of a ragdoll (code 0x0D per actor) | `presence.md` |
| 13.563 | A kill with no hit is paid to whoever did the body its last damage, whenever that was (takedown, thrown body, kill effect): `FindAndRewardKiller` reads the damage history before the V `Kill` names | `combat.md` |
| 13.562 | V's own attacks drop every living friend from what they struck, before a hit is made: the engine's `PlayerIgnoreFriendlyAndAlive` (guns, `strongmelee`, `quickmelee`), the scripts' `IgnoreFriendlyTargets` (`melee`, monowire); grenades and thrown blades ask neither | `combat.md` |
| 13.561 | A car joins the traffic in one frame out of the camera's sight, by driving in it: 82 of 165 handed over jumped 4.85 m; none in our V's sight, `useKinematic` on or off | `traffic-police.md` |
| 13.560 | A crowd car whose look is a family's first: drawn as any of the family (`parentAppearance`), saying the first: other colours on a partner's screen; the paint is on its body's mesh | `traffic-police.md` |
| 13.651 | A crash as a vehicle's part came off: the part's entity marked moved while its root component has no owner; what left it so is not known | `vehicles.md` |
| 13.660 | A quest's world node and variant switches only queue the change (near the player or not); a node's hash in the sectors leaves its `#` out; quest prefabs and spawners counted; the environment and cyberspace nodes | `story.md` |
| 13.571 | The physics state's bits 0x20 and 0x40: a vehicle not yet in the engine's physics | `vehicles.md` |
| 13.218 | The shooting pause's two gates at a puppet: Placide and the droid hold on the host's screen with the right arm's look-at never `Active` (facing and tracker fine; why: §13.228); a guest's strike on a protected boss's proxy never reached its owner (invulnerability check, then a body with no health); Cerberus's repeated AI events; how the senses' chest and hip view traces run (exe); a mock's puppet whose grafted senses stayed where it spawned | `combat.md` |
| 13.219 | A guest's block met a knife from a proxy its own behaviour had walked 6.5 to 7 m off its owner's NPC: vanilla's `ProcessDefensiveState` defends only from more than 135 degrees of the attacker's (the proxy's) facing; the `AttachController` hook refuses the game's controllers while ours keeps a standing proxy | `puppets.md` |
| 13.220 | A native no script declares (`entPhysicalBodyInterface.SetLinearVelocity`, `GetLinearVelocity`, `SetIsSleeping`, `SetSimulationFilter`): no parameter or result in the RTTI, so `Red::CallVirtual` refuses it; its handler reads a frame of param opcodes | `devices.md` |
| 13.221 | Why a crowd car's riders exist only near its game's camera and V: full appearance from the camera alone (16.0 scaled, about 17 m); riders are population entities, attached near V or within the population system's forced places (`+0x1C80`, six, the GPS route's among them): a partner's place appended there | `traffic-police.md` |
| 13.222 | An entity's breakable part (a lamp post's `desctructible_pole`, an `entPhysicalDestructionComponent`, no mesh component): its body by its RTTI-only `CreatePhysicalBodyInterface` (proxy +0x310, the actor index); its proxy's actors are the whole, then each piece after the fracture (+0x388, +0x164); vanilla breaks it by its proxy's contact and impulse damage | `devices.md` |
| 13.223 | A body's own rarity scales its health: an NPC's maximum is its level's curve times its rarity's multiplier (Trash x0.615 … Boss x9.5), the rarity each body's own (`gamePuppet` +0x588, its record +0x58C), set at attach from its `NPCRarity` stat for what the population system spawned as an NPC (a crowd body keeps none), its modifiers put on once; the hit reads it (boss and elite bonuses, `IsBoss`) and the defences it scales (HitShapeArmor, blast reduction); a proxy now takes its owner's NPC's rarity, health and those defences | `combat.md` |
| 13.224 | V's god modes: a quest's Mortal overrides hide them (`HasGodMode` reads any override first; the test saves' V carries three, from The Heist); a script's `EnableOverride` takes only the source `SecondHeart` (the revive's never applied); stat pool changes land after the hit (two hits in a frame read the same health) | `combat.md` |
| 13.225 | The host's copy of a guest's V lost our controller to an NPC's knife blows and never got it back: pushed 7 m off its V, the NPC and its proxy with it, the proxy facing the copy, so no blow could be blocked; the `AttachController` hook keeps a remote V's puppet as a proxy | `puppets.md` |
| 13.226 | A script array erased from two threads at once: the access violation at `0x1407BB8A0` (an `entEntityID` element's `Assign`, its source null past the shrunk size); `AIWeapon.Fire` and the AI's sub-actions run on job threads, several NPCs at once; reading a minidump's stacks | `combat.md` |
| 13.227 | The hit queue's pipelines run in a parallel job: `DamageSystem/ProcessHitEventQueue` (bucket stage `PhysicsFlushBufferedState`) hands the frame's hits to a parallel for, each job running script `ProcessPipeline` per hit, two hits on two threads at once; what our wraps keep per hit is on the hit (`tandemStrike`, `tandemForwarded`, `tandemShown`) | `combat.md` |
| 13.228 | An NPC's animation graph runs only while the local camera sees it: one fighting a puppet behind a wall from the host (the Defender droid: 72 updates in a fight) never moves its right arm's look-at status (`rightArmLookAtStatus`, sent by `AnimParamsEvent` only on a change), so vanilla's shooting pause held; the anim params' watch list (`entAnimatedComponent` +0x278), the look-at requests (`AnimationControllerComponent` +0x120), their position providers; forced visible in the animation system while its target is a puppet | `combat.md` |
| 13.229 | The frame's update: groups and stages one after another, one job: tick groups in order, the Buckets group's three buckets in turn, each of their 12 stages in order, a wait after each group and stage; our script tick (`[U]/DelaySystem/Tick`, `PostBuckets`) never runs beside a bucket stage (the hit queue's job, entity events, AI, blackboard callbacks, the puppets' update), only beside the other 20 `PostBuckets` updates | `re.md` |
| 13.230 | A proxy's own shots against the shots handed to it: a hit names no shot (`source` is the shooter, `attackTime` the hit's processing); an NPC gun's shot is hitscan (a `BaseBullet` only under a global time dilation), so no round event runs; every proxy's `AIWeapon.Fire` is dropped at its shot | `combat.md` |
| 13.231 | A crowd car's riders are population kind 2: pooled out of the camera's sight even near V (the pooling update's lists, its pool of 50), never held by a forced place (kinds 0 and 1 only); the records' layout (`+0xF8`); the places' read cannot take a C++ detour (its callers keep `rdx`, `r9`-`r11`: every game crashed): its seven callers, the assembly thunk that keeps every register but `al`; a rider at its sphere's edge attached and detached every half second (held 10 m past once attached) | `traffic-police.md` |
| 13.232 | Which targets an NPC's senses trace: every one only while the NPC is within its tick distance of the local V, farther only `Player`-typed bodies (the local V); `senses_tracing.csv` (who traces whom by type and attitude); a visible object's type, `IsAgentVisible`, the senses' LOD switch; why the ganger farther from the host's V never saw the puppet; the pair's attitude is the agents' own (`GetAttitudeTowards`), not the groups'; a sensor's `+0x120`, `+0x140`, `+0x144` live | `combat.md` |
| 13.233 | PhysX's solver faulted after a held proxy blew up: `ScBeforeSolverTask`'s `BodySim::updateForces` read the static touch count of an island `-1` (an active dynamic body in no island); a car about to blow up leaves the kinematic hold first | `vehicles.md` |
| 13.234 | What PhysX lets a body be: §13.233's fault is a force on an active kinematic (no island by design); the game's PhysX is a release build, no API check; the body natives' commands as applied (sleep has no kinematic test); a read sees queued writes; tandem's props now freeze kinematic first, give back the filter while kinematic, sleep only dynamic bodies | `vehicles.md` |
| 13.235 | A boss's grab finds the Player collision layer alone (`melee.es` tags `grab`, `cerberus_grab_*`, `kurt_takedown_*`), which no puppet is on: its owner hands it at a puppet to that V's game (`NpcShotAt` `kShotAtMelee`), whose proxy makes it with the AI's own sub action | `combat.md` |
| 13.236 | An engine crash in the targeting system's look-at tick (`TargetingSystem::Tick_UsersLookAt`: a user's +0x38 object null, `0x14021C480`), no tandem frame; a minidump unwound with the exe's `.pdata` | `re.md` |
| 13.237 | What pushes a held body: only NpRigidDynamic's addForce, addTorque, clearForce, clearTorque (vtable RVA 0x20B2E8 of the 2.50 DLL); on a kinematic any of them breaks it (the solver fault, or its mass lost); the game's pushers found; the kinematic force guard drops them as the checked build does | `vehicles.md` |
| 13.238 | How a vehicle quickhack ends: `ActivateNetrunnerQuickhack` sets its flag (+0x6F0 brakes, +0x6F1 accelerate) and queues a delayed event whose handler (`0x142B95930`) clears it, whoever drives; the police hack on V's car is `ForceBrakesUntilStoppedOrFor` alone, its end heard by its callback | `combat.md` |
| 13.239 | A held crowd car stays on its lane: physics state bit `0x1` runs the traffic object's lane drive (`0x1401f83d0`), which places the car each frame whatever else holds it; every stalled body since 12-01 was such a car; 2725384453 takes a car out of the crowd; tandem clears the bit on a held car; the engine may clear the hold bit and set `0x1` again after the hold (a parked crowd car handed over with its riders), so the hold is asked at every move | `vehicles.md` |
| 13.240 | Why the guest never took Misty's talk choice: its hub came up as its scene began and was gone 27 s on (its own Misty held back, then lent, between); the host's hub at her counter is mq033's (its story); a scene's own quest nodes never reach the freeze's hook; `default_dialogs.questphase` is frozen on a guest; Misty meditates 3.9 m from her counter | `story.md` |
| 13.241 | Vanilla Cerberus: a hunt with no ordinary attack (its grab ends in `ForceKill`, q305 kills a grabbed V; the ranged kill where it cannot reach), nothing hurts it (record: immortal, `IsInvulnerable`, no health; `Invulnerable` at each grab), it sees through a cloak until it sees one; in co-op its grab puts the partner's V out on its game | `combat.md` |
| 13.242 | An instanced node's fracture notice: the destructible spots system's slot 0x1B0 acts on `systemsToNotifyFlags` bits (`0x8`: the script's `OnNotifyAboutFracture`); the node sends it once (its copy at +0x222 cleared), from its attach for woken instances or its break, at its node's place most often, not its instance's; flags live 14 / 0 once sent | `devices.md` |
| 13.243 | What takes a default dialogue's hub 0.3 s after it comes up: its talk choice is a pie on the actor's front (2.8 m, 82° for Misty's), and V stood behind meditating Misty (the host loses its own the same way); Viktor's (360°) is in reach from `vik-stool`; his dialogue starts within 8 m | `story.md` |
| 13.244 | An engine crash as the player takes control of V at a load (`0x140AFA460`): the targeting system's slot 0x1C0 reads its `+0x310` helper, made only by its `OnWorldAttached`, before that ran; no tandem frame; three dumps; the targeting guard keeps the control until the attach | `re.md` |
| 13.245 | Why a frozen guest has no Viktor of its own: `default_dialogs.questphase` activates his spawn set (`#victor_vector` `ripperdoc`) once V is within 25 m of his clinic, and the freeze refused it as the story; his scene's spawnSet actors cast `not yet`, the listen-in went out with 0 actors; the file's 61 spawn sets, 43 journal, 15 phone, 16 map pin nodes | `story.md` |
| 13.246 | What takes a thrown blade's copy: the projectile pool destroys only entities released to it (its update at `0x140F38308` keeps any template with one in use); a spawner's detach releases only its attached projectile; `MeleeProjectile` releases through `TryToReleaseProjectile` alone (touch pickup, lifetime, its weapon's `ThrowRecovery` refill, a listener never unregistered); combat-throw-knife's copy released before the tick bound it | `combat.md` |
| 13.247 | What in `default_dialogs.questphase` starts a character's conversation with V: its 71 `questSceneNodeDefinition`s (default dialogues, holocalls, the romances' apartment interactions, named vendors'), no interaction node; Viktor's starts within 8 m or, after q001, with no distance; the named vendors' at 30-50 m; on a frozen guest they are refused and dropped | `story.md` |
| 13.248 | What makes an NCPD activity or a gig done in the game data: its `*_finished` fact (the bugfixing phase puts a completed pin back without it; the district's community and achievement and a fixer's loop count it), its pin, its journal quest; one reward record per activity; no phase position set from outside | `story.md` |
| 13.249 | Which side characters' conversations a guest may have: the 61 scenes of `default_dialogs.questphase` by what their own quest nodes write (41 repeatable, 12 mixed: Viktor's debt and the chip's talk, Misty's Minor Arcana, Nix's q305, Takemura's q112, the romances' sleep, the melee trainer's mq025 (§13.435), three shops (§13.436); 8 a quest's: Wilson's, Judy's, Delamain's…); a talk choice closed by its `questCondition`, as CDPR's `FAKE_FACT_DONT_TOUCH_THIS`; `open_world_content`'s children that name no quest; the street stories' roots; Wilson's counter in H10's mall | `story.md` |
| 13.250 | Whose content a quest phase or a conversation is, by the game's data alone: the journal types every quest (409; NCPD's Contract, one car dealer's MinorQuest); a phase names no owner, only what it writes; a rule by its journal's quest types agrees with today's lists on 2590 of 3413 phases (combat events, holocalls, bugfixing, Dogtown's events differ); conversations by their journal entries' quests unchanged (0 of 61), facts by their readers 18 differ | `story.md` |
| 13.251 | Why a frozen guest was offered Fool on the Hill's talk with Viktor: the quest's scene, loaded with the save, waits at his clinic out of the freeze's reach; the scene system keeps its scenes at `scnSceneSystem` +0x118 (0x30-byte entries, the resource's handle +0x18, no loader token while it plays); scene categories by folder; mq033 also runs under `default_dialogs`; Viktor's dialogue starts 200 ms into his 25 m subphase past the prologue | `story.md` |
| 13.252 | A running choice node: its own copy of the options (+0x90), their mask (+0xC0), its condition manager (+0xF0: the scene's path +0x08, back pointer +0x30); conditions registered from the copy once attached, the options pass (0xD34E2E8C) at every update, so a definition changed later is never read; a story topic's way in (Viktor's "Let's talk Johnny and the chip.") | `story.md` |
| 13.253 | An engine crash in the loot manager's tick (`0x1401BF05C`, `LootManager/Tick` → `GetItemRecord`): TweakDB's record object of a dead NPC's gun written over (no vtable); no tandem frame; a stack-only minidump, who wrote it not readable; one dump of 91 | `re.md` |
| 13.254 | What sets an NPC's detection speed | `stealth.md` |
| 13.255 | `GetDetectionMultiplier` writes one byte, not the float | `stealth.md` |
| 13.256 | The quest side on 2.51: ExecuteNode, ExecutePath, CreateContext, the options pass, SetMode and the world state's setters at the same hashes (bodies, no jump stub), same arguments and layouts; ExecuteGraph inlined into its callers; the options pass walks the mask by address (its checked reads at +0x29, +0x37); `CResource.path` without its RTTI description, still +0x30; the prefab handler's offsets as SetMode and a phase's end (3229161081) read them | `story.md` |
| 13.270 | Scenes, conversations, map pins and device casts on 2.51: the load by path inlined (IssueLoadingRequest with its request), the scene create's params built by the constructor and set insert 2.50's wrappers called, the extra's handles released one by one; casting, map pin and casts layouts unchanged; who fills a class's listeners (`RegisterListener`, the script loader's pass) and how | `story.md` |
| 13.271 | Which workspot an actor plays on 2.51: the instance lookup inlined, the system's map read in place as `IsActorInWorkspot`'s function does; the instance's fields without their RTTI description, same constructors | `npcs.md` |
| 13.284 | The remote player's body on 2.51: movement, animation driver, pose stream, pose hook, looks, body slots found again at the same hashes, same arguments and layouts; `worldTransform` +0xE0 without its RTTI description | `animation.md` |
| 13.312 | World node props on 2.51: the node attach and detach wrappers inlined, each prop class's own (slots 0x168, 0x170, hashed) hooked instead; GetNumActors inlined, counted by the proxy's object's vtable +0x48; layouts unchanged | `devices.md` |
| 13.313 | The crash guards on 2.51: transform update, dismemberment notify, slide controller (its base inlined), vehicle teleport, targeting control (two setter calls), dispose gate (FindStub by hash 2978355632); same faults, new offsets | `re.md` |
| 13.314 | RED4ext.SDK and Codeware on 2.51: the SDK's address table (25 hashes gone, 11 called by tandem.dll, `Handle_DecWeakRef` 0xE6CF17E4) and Codeware's 39 used gone hashes: moved, or inlined and rewritten | `re.md` |
| 13.315 | An NPC's blood pool is the death task's `BloodPuddleEvent` 3 s after a death (humans, a quest's setting, not seated), the `npcBloodPuddle` effect under the Chest slot where the body is then; a brain-off proxy gets none of its own | `presence.md` |
| 13.330 | A vehicle's lamps and dents from a script: the controller's light mask, the destruction grid set | `vehicles.md` |
| 13.331 | How a dialog line's lipsync clip reaches the face on 2.51: the play command, `animMixerSlotParams` pushed to the controller (`0x1418ae8f0`), `animAnimNode_FacialMixerSlot`'s lipsync slot; `entAnimGraphCustomDataEvent` and `entSceneAnimSetEvent` carry both outside a scene; what is not traced | `story.md` |
| 13.341 | The rain's wetness: the weather runtime system's moisture (+0x100) and puddles (+0x104), built up and dried by its update from the area's rain and speeds, blended with a quest's override by the script getters; a value written there carries on | `time.md` |
| 13.541 | A change of weather: the state's name comes first, the sky minutes after; where its progress is, and how a load puts it | `time.md` |
| 13.342 | No lightning in the open world's weather (nine states, three effects: rain, toxic rain, sandstorm), no bird flocks (no class, no entity): nothing to share | `time.md` |
| 13.343 | A vending machine's sale: the purchase's dispense request, the drop by `SpawnItemDrop` from the machine on the buyer's game alone; free drops (quests, hacks, ice) | `devices.md` |
| 13.344 | Engine access on 2.51 against the exe and the official 2.51 DLLs: tandem's 88 hashes (13 shared, same arguments as 2.50), the startup checks recomputed, the SDK table against what the DLLs resolve, `~CStackFrame`'s two hashes one function, the vault's free dispatch, the 2.50 functions 2.51 inlined run in an emulator | `re.md` |
| 13.345 | Which vehicles are the crowd's own: `IsCrowdVehicle` (a traffic slot), `IsVehicleParked` (the stub's class `<PARKED_CROWD>`), a crowd manager's name on its agents' stubs (`<CROWD_VEHICLE>`, kept after the slot), the quest bit of the physics state | `vehicles.md` |
| 13.346 | A quest's phase under an open-world phase: what was tried to tell it, and the two the fixes phase starts: `mq059` whole and `mq044`'s main phase ran on a frozen guest; a journal node, the journal's folder and a second parent tell them from the open world's own on no count; two `phase … story` lines | `story.md` |
| 13.347 | A romance's night, told from the scenes' own data: V undressed by the quest; the two it misses: the `UndressPlayer` quest event (15 scenes, none a false one) makes it private while it lasts; Kerry's and Judy's undress nobody and cast three: no signal, two `scene` exception lines | `story.md` |
| 13.348 | What the quest conditions take for "the player": an area's `isPlayerActivator` is the player-controlled bit, the wheel and the inventory the host's local V; a remote V's puppet fires none; a vehicle area fires for the host's own body of the car | `story.md` |
| 13.349 | A save loaded in game: the scriptable systems container releases every script system and creates each class anew at the world's attach, and drops the queued `PlayerDetachRequest` at the detach (no `OnPlayerDetach`); the session outlives the load, the scripts do not | `re.md` |
| 13.352 | A device's state is always there: `GetConstAccessToPSObject` finds or makes the id's entry (create 1), reads its data back or makes the class's default object; a placed device's data is its world's (`persistentStateData`), so a never-visited device has its initial state | `devices.md` |
| 13.388 | The endings' credits and the point of no return in the quest data: the base game's and the Tower's open `MenuScenario_FinalBoards`, Phantom Liberty's (q305, q306) `MenuScenario_FinalBoardsEp1` and the game goes on (`loadPointOfNoReturnSave` false); q115's warning is a tutorial popup, `ShowPointOfNoReturnPrompt` the rewards screen after an ending | `story.md` |
| 13.389 | The point of no return's own signal: `questCheckpointNodeDefinition.pointOfNoReturn`, set on 2 of 4360 checkpoints (q115's in a phase, seen by the quest node hook; q307's in a scene, by the scene node hook: §13.405); the 124 pausing quest popups are tutorials but for the two warnings, told apart only by a journal path | `story.md` |
| 13.390 | The quest context's teardown: every `CreateContext` (3144298192) is paired with `0x142c42cc0` (3669494853), which frees the phase stack `CreateContext` grows to 16 and the arrays and maps the run filled; the freeze's replay never called it and leaked them per signal given back | `story.md` |
| 13.391 | A quest's forced attitude on a camera or turret, against a player's turn: `IsAttitudeChanged` set by a quest's `QuestForceAttitude` (any group: `hostile`, `neutral`, `friendly`, `player`; 33 quest and scene files, q108 to q305) and by the player's `SetDeviceAttitude` (Friendly Mode, a daemon); told apart by the state's own handlers, `OnQuestForceAttitude` against `OnSetDeviceAttitude` | `devices.md` |
| 13.392 | A home's interaction scene, told by the scene's own data: no signal holds (category, actors, facts read); the 13 are the exception file's `scene … home` lines | `apartments.md` |
| 13.540 | A record player's music in V's homes: a signpost, one music event, an emitter of the world beside it; the fact while it plays; where the three stand | `apartments.md` |
| 13.393 | Blackwall, Songbird's cyberspace and Mikoshi: no generic signal marks them as another world (the `Cyberspace`-tagged restriction and the cyberspace districts are the base game's q101, q110, q201 alone; Mikoshi swaps V for Johnny, a replacer); each plays as a scene the moment rule reads | `story.md` |
| 13.394 | An ad screen's pick and loop are native: a world node or a device's `AdvertisementWidgetComponent` names a group, the chosen ad and loop phase are not exposed | `devices.md` |
| 13.650 | A quest's Play FX node and a scene's named effects reach the entity as events: which, how many, on what; no light events | `devices.md` |
| 13.652 | A lift's cabin, its speed with and without V, a quest's jumps | `devices.md` |
| 13.395 | A gig's graph position at home: no setter; the freeze's node refusal and `ExecutePath` would stand in, the success socket unmeasured (none needed: §13.420) | `story.md` |
| 13.396 | A quest's "unseen" condition reads a combat state (the host's V by default, or a named NPC), never detection; a guest's detection counts through the NPC it puts in combat | `story.md` |
| 13.397 | A quest phase's class from its node classes: no signature holds (22 unlisted phases share a world phase's exact class set) | `story.md` |
| 13.398 | A romance partner's contact from the journal's data: no field says so (the four keep every field at its default, as 130 others) | `story.md` |
| 13.399 | A dynamic mesh node's body filter: no getter on the body, none on the node (per shape in its mesh's physics resource); the setter's property path (code 0x20 through the proxy's vtable +0x58) has a reader (+0x50, `0x1406b4190`), answered by §13.421 | `devices.md` |
| 13.400 | What lights a vehicle's brake and reverse lamps and its indicators (the drive update, the gearbox, the traffic's turn), its horn and doors | `vehicles.md` |
| 13.401 | A vehicle's glass: the scripts' way to break a pane, none to read one | `vehicles.md` |
| 13.402 | A car's radio is the game's station: song by name, no position | `vehicles.md` |
| 13.403 | A V's line's own clip without a scene: the facial mixer slot's fields and per-frame time, `entSceneAnimSetEvent`'s null target (every animated component), the clip names and English set in the scene's screenplay and player actors, the lipmap's path | `story.md` |
| 13.404 | A dialog line the scene system voices (`0x142eebc50`, 2891796383) is a `gameaudioeventsDialogLine` appended to its speaker's event queue (entity +0xD8): a `cb func` on the speaker hears every line, a voiceset's or a chat's too | `story.md` |
| 13.405 | Where a scene runs its own quest nodes: `scnQuestNode`'s slot +0x148 (`0x142e24ba0`, 3646963829 on 2.51) calls the embedded node's +0x168 past `ExecuteNode`; the scene node hook reads a checkpoint's `pointOfNoReturn` there (Phantom Liberty's, `q307_01_pickup.scene` node 617, behind two choices) | `story.md` |
| 13.406 | A conditional's `null` written into a wref (`c ? w : null`): redscript 0.5.32 emits a bare `Null`, which releases the slot's old object as a strong reference; in a loop it drained a journal entry's count (`JournalManager.GetEntry` on a freed entry, DEP at `0x300000004`) | `re.md` |
| 13.407 | A vehicle's guns aim at a world point the update sets; the Basilisk's turret is two animgraph variables | `vehicles.md` |
| 13.408 | A pane of a vehicle's glass, broken: its component turned off (`0x1426D3F70`), a bit of the persistent state; scripts read it as the component's `IsEnabled` | `vehicles.md` |
| 13.409 | A car radio's song point: Wwise's own calls (`PostEvent`, `SeekOnEvent`, `GetSourcePlayPosition`) are exports of the exe; the game's sounds are posted with themselves as the cookie, their event CName at +0x08 | `vehicles.md` |
| 13.410 | Where a body rides in a vehicle: the `trunk_body` occupant slot of `OccupantSlots`, absent from the Excalibur, the Manticore, the Basilisk, every bike and about three cars in four; `canStoreBody` is not the slot, `SlotComponent.GetSlotTransform` reads it | `vehicles.md` |
| 13.411 | The NPCs' paths go around V by its `influenceObstacle` (a `gameinfluenceObstacleComponent` of V's template); the puppets' template has none; V's first-person body exists only as the player entity's own template | `puppets.md` |
| 13.412 | A boss's grab of V is a `melee.es` finisher pair (six: the animals' boss and Sasquatch, Cerberus front and back, Kurt's three); V's half has sets for the first-person skeletons only, the base rigs listed empty (an empty set was read as authored); `ExtendedWorkspotInfo.playingSyncAnim` says V's pair | `combat.md` |
| 13.413 | The finisher plays an NPC target as one (no target test; refused only in a workspot; `IsPlayerControlled` picks the player's path, any other entity the NPC's); V's `HitPhysicalQueryMesh` capsule (preset `Player Hitbox`) is the one shape a grab's sweep finds: a puppet carrying a copy is found as V is | `combat.md` |
| 13.414 | Seeing through another camera with no takeover object: the takeover's hold on V (`NoCameraControl`, the third-person body, the audio listener, `camera_mask`), its axes' scale (0.10 mouse, 3.50 stick, by the zoom), the proxy executor a surveillance camera's alone (`TryGetControlledProxy`), the targeting look-at native | `devices.md` |
| 13.415 | A scene's sections, its fades, a held prop's grip, from outside it: the scene system's listener registry (vtable +0x268/+0x288), delivery by slot 1 with the instance, section events (0x50: path +0x20, kind 0x10 +0x30, CName +0x40, left +0x48); quest fades by RTTI; the watch camera's DoF not reachable; no scene letterbox; a held prop's grip settable by script | `story.md` |
| 13.416 | Why deleting a car someone had just left froze the game: `RemoveEntity` disposes of it on the caller's thread, §13.157's double detach beside the scene's detach phase (§13.6's freeze); removed only on the game thread's frame through the dispose gate, nobody in it for 5 s | `vehicles.md` |
| 13.417 | A vehicle's horn before its attach: `ToggleHorn` (`0x142635720`) reads +0x608's +0x138, null until the vehicle's attach (vtable +0x160 → `0x142618E70` → `0x142644CF0`); entity attach sets status 4 after it, so `IsAttached` guards it | `vehicles.md` |
| 13.418 | A radio station's songs are its own sounds: the station an emitter (vtable `0x1444EEF70`) whose sounds at +0x58 (count +0x64) hold each song's CName (+0x08) and playing id (+0x44); every sound posted by the exported `PostEvent` by id alone; the station list at `[[0x144FC5C20]+0xC8]+0xE0` | `vehicles.md` |
| 13.419 | Other plugins' hooks on the functions tandem reads: RedHotTools hooks `WorldNodeInstance_Initialize`, audioware a sound's post, CET the script listeners; a hook's jump leaves the image, the code past it is the engine's (node props followed it and went off) | `re.md` |
| 13.420 | A gig's own phases in the cooked graphs: one phase node per gig holds all its scenes (node path under its gig root, its resource), at most one output node per gig phase, mostly unconnected: refusing that subtree stops a gig done apart, no socket to choose | `story.md` |
| 13.421 | A held body's own filter, read: the body property read (`0x1406b4190`) through any proxy class's +0x50 to an actor's read, code 0x19 its shape count, 0x20 a shape's `getSimulationFilterData` (PhysX 3.4 `PxShape` vtable +0xA8, 16 bytes through rdx, the setter's bytes as they lie) | `devices.md` |
| 13.422 | The running phases' tree: a phase's children at +0x88 (Handle[], size +0x94), each one id deeper; a traced phase's resource 0 is an inline graph (the chain matched the files); the base gig root at 0.2.82.3.19.2, idle for 60 s | `story.md` |
| 13.423 | A character's navigation query (`CalculatePathForCharacter`…) on a body not yet set up reads a null in its navigation filter's rebuild (`0x1421ac1b0`) and crashes: ask only of an attached owner, near the body (`TandemThreats.NavReady`) | `npcs.md` |
| 13.424 | Cerberus's grab sets its victim's maximum health to 0 while its effect (`CerberusGrabAttackEffect01`, `…Back`: no duration) lasts, with `ForceKill`; a V that survives it keeps 0 until it comes off | `combat.md` |
| 13.425 | A body's filters put back shape by shape: `SetSimulationFilter`'s write batch (`0x14069f560` begin, `0x14069ecd0` write, `0x1406b3ee0` commit) with one shape named sets that shape alone (the applier's code 0x20); an instanced node whose `filterDataSource` is Collider takes its colliders' own filters | `devices.md` |
| 13.426 | The radio's songs asked for their point: Wwise 2023.1.19's position flags (`0x100000`, `0x200000`, no callback) ORed by the `PostEvent` hook into each post of a song named by the audio metadata `radio_tracks_metadata` (`0x140511BE0`, its `radioTracks` +0x38); the game posts its songs asking none | `vehicles.md` |
| 13.427 | Cerberus's grabs all start in AISubActionAttackWithWeapon (`_inline5` of each grab action, no game effect of its own); a proxy's own tree grabbed its V before the owner did | `combat.md` |
| 13.428 | A physical destruction node's piece let go has no actor (`[[proxy+0x1E0]+piece*8]` null): the proxy's read fails for every code but 0x18/0x0E/0x0C (its shape count, its pose: the origin), its write does nothing; a held piece gone here needs no filter | `devices.md` |
| 13.429 | Cerberus's grab also puts `TakedownsUnequipWeapons` (9999 s) on its victim: in any workspot, a seat included, it keeps hands empty (`TemporaryUnequipDecisions`); a V that got up drew nothing from a seat | `combat.md` |
| 13.430 | The quest trace's journal nodes: `questIJournal_NodeType` has no field; ten journal kinds declare `path` (handle:gameJournalPath; +0x38, +0x50 for BulkUpdate), read by RTTI per kind | `story.md` |
| 13.431 | A dismemberment request names ragdoll bodies (`gameDismBodyPart` is a `physicsRagdollBodyPartE` mask: `LEFT_ARM` 14 its upper arm, forearm and hand); `DoDismemberment` queues it with wound -1 and the engine picks the wound (the joint) itself; `GetDismemberedLimbCount` counts bodies | `combat.md` |
| 13.432 | Passenger combat's `GameplayRestriction.Firearms` (tags `Firearms`, `NoGrenadeOrGadget`: firearms only) outlives a forced exit: `CombatEvents` has no `OnForcedExit`, and the base one's `SetVehicleStatusEffects(false)` skips it | `vehicles.md` |
| 13.433 | Optical camo records: 14 `CamoActiveOnPlayer` effects, all tagged alike; the cyberware's are `OpticalCamoPlayerBuff<Tier>` (4-7 s); blocking (visible object off) is V's Relic flag `CanPlayerExitCombatWithOpticalCamo` in combat, not a record | `stealth.md` |
| 13.434 | sq026_07_judys' "inspect" choices: four nodes (1219-1222), a world object's choice (`attachToGameObject`, shape `small`) on the dialogue board like a talk's; given back to a guest at its session's end, a hub at the test field | `story.md` |
| 13.435 | Wilson's and the melee trainer's default dialogues at H10's mall: each gated by its `default_on` fact, its loading entity's distance (80 m, 100 m), its spawn and V's distance (30 m, 50 m); Wilson's also by sq_q001_wilson's journal (mappin nodes); a guest's own save stopped Wilson before his scene (not our freeze); the melee trainer's mq025 tease is his scene's only own write, behind pause 63: closed, his scene is mixed | `story.md` |
| 13.436 | Three shops a guest could not use apart: Zane's (`mq030_zane_met`, which mq030's pause 12 waits for; his discount), the Kabuki bar's barman (q004's map pin, its own facts), the Japantown junk shop (`q105_04c_shop_visited`); on a guest the writes are muted (`kMute`: a fact of ours written) and the pin's conditions closed (`kGate`), so the three are mixed; Zane's price event sets 0.7, never stacks; Wilson's (sq_q001's journal) and the Kabuki netrunner's (q305) stay refused | `story.md` |
| 13.437 | A body's queued writes are keyed by code, actor and shape (`0x1406b4320`, in place on a match, appended otherwise, dropped on a stale generation): a zero on every shape does not replace a put back shape by shape, so a release, a hold and a release leave a body let go zero; an instanced node's instances share one mesh's colliders and filters | `devices.md` |
| 13.438 | A latent quest node's finish reads its instance unchecked: `questSpawnManagerNodeDefinition` (+0x158 `0x142bd1780`) on socket `Nothing` finishes through `0x142d30ef0`, the top phase's node instance (`0x142c74790`, 607920519) read at +0x28 with no null check; a held wake given back after the engine's own finished the node crashed a guest at its session's end; the latent node classes that finish so | `story.md` |
| 13.439 | A target tracker's threat status is set once when the threat is made (`AddThreat`'s `isHostile` only then); an unknown threat is settled from the attitude only while seen, so a puppet the senses noticed and lost stays unknown and is never fought; `RemoveThreat` waits for the tracker's update; boss-grab-owner's Cerberus held one at detection 84 | `combat.md` |
| 13.440 | The continuous line of sight a shot reads (`GetContinuousLineOfSightToTarget`): one entry per target, from `-TBHsMinimumLineOfSightTime` at a stat's rate; the senses' trace only for a player-controlled target (`+0x1fc & 4`), the cover trace only while the shooter holds a cover and the target is a hostile threat; a puppet shot from the open reads none and every shot was aimed to miss (npcs-shoot-puppet's npc 280); the NPC's own sight stands in; 2.51 the same | `combat.md` |
| 13.441 | A car's radio names its song by its key: `GetRadioReceiverTrackName` (`0x142637280`) answers the song's `primaryLocKey` (+0x10 of its `radio_tracks_metadata` entry), while `RequestSongOnRadioStation` takes its `trackEventName`; a passenger asked with the key never got the driver's song | `vehicles.md` |
| 13.442 | What holds a world still after a scene is cut: its own clock pause by source (`SetPausedState`'s handler reads `(paused, source)` off the frame, vtable `+0x208`; q101_07c pauses by `q101_player`, the end request skips the unpause) and a shop's screen's `VendorStash` stop, unset only by its controller's `OnUninitialize` (a ripperdoc hidden without it froze a guest's world for minutes) | `time.md` |
| 13.443 | A drawn melee weapon idle 7 s while the PSM's `Combat` is not 1 goes to public safe (`MeleeWeapon` 4) and is unequipped 15 s later (`meleeIdle.safeTransition` 7, `meleePublicSafe.timeToAutoUnequipWeapon` 15); combat beginning meanwhile does not stop it, a block, strike, sprint or reload does; world time, stopped by a stall: pair-blade-deflect's 27.8 s | `combat.md` |
| 13.444 | A puppet spawned where its V stands can sit 2.6 to 3.1 mm under the floor (spawned in place, not teleported: pair-blade-deflect after pair-aggro); the senses trace an NPC body at its visible object's point, its feet (the chest point for a player-controlled target only), so no NPC saw it (`trace end` 0.0077 m short at 4.5 m, 0.025 at 14.6 m); lifted to V's chest point (`combat::PuppetSightHeight`, 1.3 m, 0.6 crouched), as vanilla lifts a downed NPC's by 1 m | `combat.md` |
| 13.445 | The vendors' service point pins: all 43 journal nodes of `default_dialogs.questphase` name a `points_of_interest/service_points/` entry; most run once before a vendor's distance gate, some at each visit just before his scene (the Japantown junk shop's node 6, Christine Markov's 9); held as the story's on a frozen guest, the junk shop never started; they run since (`story::CharacterJournal`) | `story.md` |
| 13.446 | The New Game's pages, each a menu scenario chained by `OnAccept`, their controllers `BaseCharacterCreationController`s; what each page's own button does (base game, `SetDifficulty`, `SetLifePath`, body, `ConfirmCustomizedCharacter`, `NextMenu`, the summary's `StartNewGame`), none with a default on PC; the appearance page is also the mirror's in game | `ui.md` |
| 13.447 | The game's own 0.05 slow motion as a loading screen or a fade to black ends, global: two seconds after it hides its HUD's damage numbers until they are back (a frame after a save's load or a teleport, 3 s at a fast travel's end); set by no script, under a reason none of ours names | `time.md` |
| 13.448 | A holstered arms item's Quality (`Items.HolsteredFists`, `Gen_Misc`, `RightArm`) is forced at each draw from the drawn arms' (`ForceQualityAndDuplicateStatsShard`, `StatsSystem.ForceModifier`): no added or saved modifier moves it (seven saved +1 piled on it on the trip home, hostworld-leave) | `progression.md` |
| 13.451 | The engine moves what it drives kinematically in PreBuckets (group 3: `vehicleMoveSystem/Update`, `TransformAnimator/OnTick`; the group registrar 4259268103, the systems registered in groups 3 and 11 on 2.50 and 2.51), before the buckets place what rides it; our script tick moves a copy in PostBuckets, after V is placed in it | `vehicles.md` |
| 13.452 | A frame's undilated step: `FrameInfo.details->deltaTime` in PreBuckets equals the world's step in normal time, the real time in slow motion (`timeDilation` beside it), 66 ms in a freeze as the world's | `time.md` |
| 13.463 | A handle field written from two threads: the engine's store is not atomic, both writers release the old value; `TargetShootComponent.m_weaponRecord`, rewritten for each shot of a different gun: measured in game, a gun's TweakDB record loses a reference about every two minutes of four gangers' fire; leading cause of the record destroyed on 2026-12-23, not shown to have caused it | `re.md` |
| 13.453 | A struct temporary given to a native's `script_ref` (`EntityID.ToHash(npc.GetEntityID())`) reads another value: one constant for 39 NPCs in game; a local is read right (AsRef takes the frame's last lvalue address over the temporary's buffer) | `re.md` |
| 13.454 | A seated puppet's own graph puts its WeaponRight bone 0.42 m off its hand (the slot follows the bone, the item its slot; on foot 0.08 m); V's shadow arms rest on the door in a seat's combat while its own arms aim | `animation.md` |
| 13.460 | The pictures a phone contact can show: any `UIIcon` record; the phone's atlases have no picture of V, the wardrobe's person outline is one | `ui.md` |
| 13.464 | Which sounds have a place (`eventsmetadata.json`, `maxAttenuation`): no `ui_*` a mark uses, the quickhacks' own 50 m | `presence.md` |
| 13.461 | A map marker asked for while the mappin system's queue (4096 requests) is full is dropped although it gets an id; an unregister too; `GetMappin` a second later tells | `ui.md` |
| 13.462 | The glamdoc's arm style is a customization option (in V's look); its two colours are the renderer's, one pair for the scene | `appearance.md` |
| 13.469 | A bike has one seat and no passenger's animation (records, templates, sets of 2.51); a seat's data is found by a walk of `slotData`, counted at the attach and the detach; which readers of a vehicle's seats go by the record, the mounts or the slots; the mount prompt hidden by an NPC in the seat | `vehicles.md` |
| 13.470 | The world's collision offline: `worldCookedCollisionNode` groups, shapes in one PhysX geometry cache, terrain height fields; ground heights within 3 cm of where V settled at 78 of 122 places | `re.md` |
| 13.471 | A passenger may scan and quickhack: the input contexts, restrictions and hack lists of 2.51 refuse a seat nothing (Take Control of a car aside); the scanner slows time from a passenger's seat as on foot; in game the scanner and the panel worked on an NPC through the windscreen, though a look without line of sight answers V's own car | `vehicles.md` |
| 13.472 | A crash inside the engine's allocator: a handle's counter written after it was freed (`0x1406d407d`, a write to `0xFFFFFFFE`); what to read on a live game to name it | `re.md` |
| 13.474 | A vehicle deleted with V in it: V at the world's origin, its vehicle state still seated; the vehicle camera's placing (`0x1426A3FD0`) reads its vehicle unchecked as that state enters or leaves seated combat (2, 6) | `vehicles.md` |
| 13.481 | A dropped answer made from a wref is written to address 8: a function that returns a `wref` as a `ref`, called as a plain statement, faults in the VM's WeakRefToRef | `re.md` |
| 13.482 | An item's id: what the game compares, and why one made again is another (2.51, 2026-12-24) | `loot.md` |
| 13.491 | An NPC's own mind mounts it again: its behaviour tree's `MountRequest` stays open when the body is taken out before the in-vehicle branch started, and puts it back every 0.27 s; the game's scripts null it and queue `InstantUnmount` | `vehicles.md` |
| 13.492 | A workspot can put a status effect on who enters it (`statusEffectID`): 27 lay down the dead with `WorkspotStatus.Death`, a puppet in one lost its clothes, head and arms | `npcs.md` |
| 13.495 | Who sits where, in a save (`MountingStorage`): the street's passengers too; at a load the game drops each mount whose child or vehicle is a throw-away id the save does not list, a partner's puppet among them | `vehicles.md` |
| 13.496 | How many of V's lines have a lipsync clip (2026-12-24, 2.51's archives read with `tools/archive`: every scene, the English lipmap and sets; not run) | `story.md` |
| 13.499 | A held arm cyberware's meshes are on the holder's own component list, told from its look's by name | `appearance.md` |
| 13.500 | The character creator's options offline (`female_cco`, `male_cco`): which parts tandem's look keys are, a woman's and a man's, and how they differ | `appearance.md` |
| 13.501 | A V's face shape and breast size: in the customization state's groups (`morphs`), put on a body by its morph target manager, which keeps them for parts that load later | `appearance.md` |
| 13.502 | The arm launcher drawn: V's clips leave the right arm out to the side; the launcher's own graph holds it open when told nothing; how an `.anims` buffer is read | `appearance.md` |
| 13.503 | The impostor component of V's cutscene body: it copies our V's slots into the body's (`slotIDsToOmit` leaves some out); the templates without it | `appearance.md` |
| 13.516 | The meshes of a V's head by component name and class: morph target meshes under names that say nothing, and the body's own | `appearance.md` |
| 13.517 | Drawn arm cyberware on a body: the arms controller puts it on from our own V's customization, by sex; a body of the other sex gets none; the keys of each drawn arm | `appearance.md` |
| 13.521 | A thing in a slot puts its customizable parts' look on the body from our own V's customization: an arm cyberware's hands, blades and cable; where, and what the other sex gets | `appearance.md` |
| 13.526 | A child of the crowd has no hit, death or ragdoll animation: what the game does to spare one, and what a dead one looks like | `npcs.md` |
| 13.528 | A look's key whose resource is no `.app`: the engine looks an appearance up in a null, and dies; a file nobody has is skipped | `appearance.md` |
| 13.529 | The glow in people's eyes: four effects every body has on both eyes, their loop, and who wears which (gold V on a holocall, red a netrunner who hacks, blue who looks V over) | `presence.md` |
| 13.520 | V's cutscene body puts our own V's hair, face, body, nails, feet and arms on as it starts, when it is of our V's sex: the controllers, what they start by, a part's layout | `appearance.md` |
| 13.527 | V's combat state is a count its own target tracker keeps of who holds it as hostile; V's death or defeat zeroes it, turns the tracker off for good and tells V nothing: a V that got up again stays in combat for good, or never enters one of its own game's | `stealth.md` |
| 13.530 | A person's look that is a family's first (`parentAppearance`) is drawn as any of the family, rolled as the body is built, the entity answering the first: other clothes on a partner's screen; the request's field that names one | `appearance.md` |
| 13.519 | A V's chosen breast size and genitals show on a bare body alone: the controller, the slots and tags it asks, and what a puppet's follows | `appearance.md` |
| 13.531 | The gorilla arms have a rig of their own: the forearms' plates, twist and elbow bones are leaves no garment hangs on; which of their pieces hold the hand | `appearance.md` |
| 13.532 | A styled arm's plates: their picture is light grey where a colour goes, a mask says which; the material's own pair is read by nothing; the engine takes a picture made at run time | `appearance.md` |
| 13.533 | The parts of a body that hang from no other are gathered in a list of 192, with no check: one more crashes the game; Barghest's holstered gorilla arms are named as drawn ones | `appearance.md` |
| 13.515 | A bump throws an NPC off its bike by script (`HandleBikeCollisionReaction`): a ragdoll at 0.30 s, out of the seat at 0.40 s, from 6.5 m/s (a player's 13); a partner's puppet on a copy too | `vehicles.md` |
| 13.518 | A car hitting V on foot (`gameOnCarHitPlayer`): two makers, the push 0 to 500 as the car's speed goes 0 to 50 m/s | `vehicles.md` |
| 13.525 | The routes on the minimap and the world map: a line widget each (quest, tracked by hand, Delamain, autodrive), the first two bound to one yellow, Delamain's to a purple | `ui.md` |
| 13.640 | One release too many, and how the allocator then fails (`0x140291c43`, `0x1406d407d`); every handle tandem's C++ holds, read | `re.md` |
| 13.641 | The move component's lock: around a controller's Attach and Detach, not around its send (`0x14223A881`); two threads never detach one controller; a send meeting a detach of the game's not excluded, closed on our side | `puppets.md` |
| 13.642 | An NPC our lists held past its world, and the release too many it makes: `gameComponent.persistentState` let go with no reference left, as the next world's systems are made; the lists weak now | `re.md` |
| 13.643 | What silences every voice and effect at once (`st_loading_screen`, `st_bink`), who sets it, and how a queued dialog line plays: gender, event, its end | `presence.md` |
| 13.665 | Johnny's appearing glitch and the game's teleport glitches: which of V's bodies have which, their length and sound | `presence.md` |
| 13.670 | What turns V's own first person: the raw axis value, the player's sensitivity and inversion (`FPP_MouseX`…), `SensitivityConfig.Base.mouse` and `.pad`, the 80 degree limits; what the scripts judge from V's body (a car's quickhacks 100 m, a scan in a car 25 m) | `devices.md` |

## Top traps (one line each)

1. Hand offsets/vtable slots from 2.31 broke silently on 2.5 (ccSystem+0x78, ITransactionSystem 0x250+,
   component+0x90 owner, render context); hashes survived. Fingerprint the build (class sizes) and gate.
2. Engine callbacks reached from redscript run on job threads — never touch your own world/ECS there.
3. Never put an epoch-ms tick in a float (131 s resolution); drop tick 0.
4. NPC-record puppets on 2.5 are owned by their AI/move component: transform writes and
   TeleportationFacility don't move them; use an engine move controller (MMC) or AI move commands.
5. `ExecuteFunction` with a null out-slot silently skips functions that return a value.
6. Replacing `prototype_hud.inkhud` goes stale every patch; one bad `.reds` disables every script.
7. Panam-derived records bring god-mode tags, name and AI — strip/blank all three.
8. Re-applying an identical appearance repeatedly crashes the observer; key by ccstate hash.
9. A leaf function's callers in the exe may keep volatile registers across the call; a C++
   detour clobbers them (the forced places' read: every game crashed, §13.231); hook one with an
   assembly thunk that gives back every register (`riders_thunk.hpp`, its register test).
