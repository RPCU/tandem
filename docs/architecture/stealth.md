# Stealth, takedowns and reactions

## Inside the plugin

- **Takedowns, finishers, carried bodies** (`scripts/tandem/Takedowns.reds`,
  not yet run in game): the actor's game plays its V's side at once on its
  proxy (the takedown state machine, the finisher, the carry) and sends
  `NpcAction` (grab, release, takedown, knock-out, other takedown
  animation, finisher, pick up, drop, throw, dispose) to the host. Its
  requests are caught where vanilla runs the NPC's side:
  `TakedownGameEffectHelper.FillTakedownData`, the grapple's break-free and
  release, `FinisherAttackEvents.PlayFinisherGameEffect`, the body's
  `CarriedObject` states and `DisposalDevice`. An end with no state of
  its own is told from vanilla's clean-ups (2026-12-13, by reading, not
  run; `takedowns-letgo`: a grapple ended by our V downed): `CarriedObjectEvents.CleanUpCarryStateMachine` (a forced drop by a
  scene, a device or a status effect; the state machine removed),
  `TakedownUtils.CleanUpGrappleState` and
  `GrappleForceShovePreyEvents.OnEnter` (our V downed with the NPC in its
  arms, a fall, a shove) queue a let-go, sent only if our V still holds
  the NPC that way on the tick (`OurLetGo`): unsaid, the owner kept it on
  our puppet until our game left. The host validates (the NPC
  is there, alive for a grab or takedown, a body for a pick up, nobody else
  holds it, within 6 m, the finisher's health no higher than the guest saw
  or its guard broken), answers the asker alone (`NpcActionReply`: a
  request that waited over 3 s in the plugin's queue is dropped unanswered,
  and the host's endpoint answers only a request of the asker's game now in
  the session, none its game asked before it left or came back, as for
  uploads, `combat.md`) and plays
  the NPC's side on the real one with the guest's puppet as activator: the
  same `takedowns` or `playFinisher` game effect, the mount on the
  `leftShoulder` slot with the carried pose, the throw's kill, ragdoll and
  impulse, the disposal's kill and hide; the kill or knock-out is applied
  4–5 s later if the effect did not do it, credited to the puppet. Who holds
  what goes to everyone (`NpcHold`, kept for late joiners, released when
  the holder leaves), so each game puts its proxy in the same grapple or on
  the same shoulder of that V, holds the proxy's movement controller
  meanwhile (`TandemNative.HoldPuppet`) and switches its takedown prompts
  off. A refused grab breaks free on the guest, vanilla's end for a failed
  grapple; a refused pick up is a forced drop. A disposed body is gone for
  everyone (`NpcGone` reason 2: proxies deleted). A guest's proxy killed by
  the host during its own takedown dies once its animation is over (dead for its
  owner until then, no orphan: `DeathWaits`); one only
  grappled dies in its arms at once. Let go, a proxy has the prompts the game
  gives that body as it attaches (`ToggleInteractionLayers`), none when down.
  - _The grapple as the game's own mount_ (2026-11-22, not yet run in
    game). Vanilla's grapple is two steps: the takedown effect (the NPC's
    workspot, which gives it `BaseStatusEffect.Grappled`), then the NPC
    mounted on V, slot `grapple` (`GrappleMountEvents.OnEnter`);
    `TakedownUnmountPreyEvents` unmounts it. With a puppet as activator the
    effect's workspot does not take (engine facts §13.46), and tandem held
    the NPC by teleporting it 0.6 m in front of the puppet every tick, the
    last per-tick teleport of a character. Now each puppet's body is looked
    at once as it comes (`ProbePuppets`: its slot component has a
    `grapple` slot, `NoGrappleSlot`), and said: `takedowns: player N's
puppet: grapple by the game's mount | by the fallback: WHY`. With the
    slot, the NPC's owner mounts the real NPC on the puppet's grapple slot
    (`MountGrapple`, right after the effect) and every other game its proxy
    on its own puppet of that player (`OnHold`); half a second on the
    mount is read back (`GrappleMountFault`: the mounting facility has the
    NPC on that holder's grapple slot, within 2 m of it) and undone when it
    did not take. The owner then says which way the hold goes: `… grapple
by the game's mount`, `… by the game's workspot (no mount: WHY)` or
    `… by the fallback: WHY (held in front of the puppet)`, the teleport as
    before; the Grappled status is applied where the workspot did not give
    it, in every case. Anything that follows the grapple (a takedown, a
    release, the shoulder, the holder gone, the session's end) unmounts
    first. `cmd takedown probe` (each puppet's slots), `cmd takedown mount`
    (the nearest proxy onto the first puppet's grapple slot whatever the
    probe said, read back, unmounted); scenarios `takedowns-mount`,
    `takedowns-host`.
  - _A hold's end by the animation's workspot_ (2026-11-22, not yet run in
    game): a takedown's or finisher's hold ended on a timer (6 s for our own
    on a proxy, 4 and 5 s on the owner). It now ends when the body, seen in
    the animation's workspot, has left it (`WorkspotGameSystem.IsActorInWorkspot`,
    read each tick for the held bodies only: `AnimationOver`), the timer
    kept as the limit (no workspot with a puppet as activator: unproven
    either way); a death that waited for our animation is flushed with it.
    The log says which: `… hold (how 3) ended after S s (its workspot's
end | the L s limit: no workspot seen)`. On the owner, the holder's next
    action on the body (a pick-up, a throw) ends a hold still running
    first, the outcome it owes paid: `(cut short by its pick up)`
    (`CutShort`; takedowns-host 2026-12-07: a carry 3 s in had replaced a
    kill's hold, its end never said).
  - _A throw is told at its release_: `ThrowEvents.OnExit` (vanilla's
    release; `OnEnter` is the wind-up), with the impulse `OnExit` gives the
    body (the camera's way at the release, its strength by the camera's
    pitch between `ragdollMaxImpulse` and `ragdollMinImpulse`, 30 when
    combat is not allowed), not the wind-up's camera at full strength. Its
    aim assist (a turn of a few degrees towards a target of the thrower's
    game) is not carried.
- **"The player" reactions on the host** (`scripts/tandem/Reactions.reds`):
  NPC code that reacts to "the player" uses whoever acted. An NPC entering
  combat with a guest's puppet gives the host's V no second chance or gag
  (per NPC: the dodge's `NPCPuppet.PuppetIsNotVisible` answers "unseen" for
  that NPC only while its `OnCombat` runs, the gag's `GagOpportunity` it
  gained there taken off; a squad entering combat at once at both Vs keeps
  each answer, 2026-12-14);
  a guard a guest broke offers the host's V no finisher; both go to that
  guest's game as `NpcCue`, which runs them on its own V with its proxy (the
  second chance's memory wipe comes back as an `NpcEffect` request, which
  the host applies only if its NPC does not see the puppet, and answers
  with the `OutOfSight` cue for the sound and cooldowns). A memory wipe
  that takes one V out of combat (Emergency Cloaking's, the second
  chance's) empties the NPC's whole tracker; the host puts the other Vs it
  hunted back, so only that V gets away (`TandemStealth.OthersHunted`,
  `research/coop-perks.md` §4). A guest's Bait/Whistle walks the NPC to
  that guest's puppet. The call sites still acting for the host's V only:
  [`../research/engine/stealth.md`](../research/engine/stealth.md) §13.46.

- **Movement noise** (`Stealth.reds`, `presence::NoiseGate`; engine facts
  [`../research/engine/stealth.md`](../research/engine/stealth.md) §13.91;
  not run in game). A V's own state machine decides what it gives out, as
  in solo: a footstep stimulus while it runs (`FootStepRegular`, above
  2.5 m/s standing), sprints, slides from a sprint or dodges
  (`FootStepSprint`), a landing by how hard (`LandingRegular`, `Hard`,
  `VeryHard`); none crouched, none with the stats that silence it
  (`CanWalkSilently`, `CanRunSilently`, `CanLandSilently`). The wrap of
  `StimBroadcasterComponent.TriggerSingleBroadcast` relays exactly those,
  with the radius vanilla passed (0: the stimulus record's own, read by the
  receiving game from the same TweakDB), so no rule is rebuilt. Rate: the
  two footstep kinds together 4 a second (vanilla broadcasts one every
  frame of a run), any other kind 10; `tests/budget_test.cpp` carries them
  in the on-foot session. The NPC's owner broadcasts each from the puppet
  (`TandemStealth.HearGuests`). Two vanilla gates ask "is this the
  player's" and are answered for a puppet: a stimulus tagged `Stealth` is
  judged by the NPC's attitude to that puppet (hostile, or neutral and
  guarding a zone it trespasses: `ReactOnPlayerStealthStim`, wrapped); one
  tagged `PlayerOnly` passes for a puppet's footsteps and landings (our V
  lent as the instigator while `ShouldStimBeProcessed` judges it, taken
  back before the NPC reacts, so it reacts to the puppet). Detection stays
  per player: the stimulus's source is that V's puppet, the NPC turns to
  and looks for it, and what it then sees is that puppet (its own
  `detected` bit, its own awareness). Logs: `stealth: a puppet's
FootStepSprint: radius R m, reaction stim B, tags Stealth B, PlayerOnly
B…` (once a kind: which gate the game's data needs), `stealth: ID reacts
to player N's FootStepSprint` (debug). Scenario `stealth-footsteps`;
  `tandem-peer --footsteps`.

## Out of combat

Our V's combat state is the engine's count of the trackers of its own game
that hold it as hostile, or'd with the other games' word (`Stealth.reds`).
The engine drops that count for good when V dies, and a V that goes down in a
session dies the engine's way (research `engine/stealth.md` §13.527): on
either game, one that went down hunted stayed in combat until a load (join,
trade and fast travel refused, the slow health regeneration, the music), one
that went down out of a fight entered none of its own game's again.

- **The cause**: in a session the plugin leaves that end out for our V
  (`hunter count`, `engine/guards.cpp`; `TandemNative.KeepHunterCount` names
  the V every half second, none out of a session), so the engine counts on
  through the down and the revive.
- **While the engine counts, its word stands** (`Hunted.reds`,
  `combat::HuntWordOf`). In combat for 10 s with nobody known to hunt our V
  (no other game's NPC by its owner's word, nobody of ours within 200 m: an
  NPC with its brain on, a turret, a camera) is a line in the log, once a
  fight. A let-out there took a guest out of its fist fight with a host's NPC,
  whose proxy's tracker had started the count (pair-arms, 2026-12-27).
- **A count lost all the same** (the feature off, a death before the
  session), until a load: who is found around our V decides, both ways, out
  after 2 s; another game's NPC that hunts it counts as found.

## Stealth scaling

The one stealth change for a group (the user, 0.2.0): the NPCs notice the
Vs faster for each extra player in the session, ×(1 + 0.2·(n−1)): ×1.2
with two, ×1.4 with three, ×1.6 with four (`scaling::DetectionFor`,
`kDetectionPerPlayer`; core `tandem/scaling.hpp`, `tests/scaling_test.cpp`).

- **The host's rule**: `tandem.ini` `stealth_scaling = on|off` (on by
  default), a row of the settings page (`Settings-Detection`, changed
  at once); `Rules` carries it as a flag, `kRuleStealthScaling` (protocol
  45), with the amount since 57 (`Rules.detection`, percent per extra
  player; `stealth_scaling_detection`, 0.2 by default, 0 to 1). Every game follows the last
  `Rules` it heard; a guest before the host's word, and every game out of a
  session, plays vanilla. The session's rules line says it (`outcomes: the
session's rules: … stealth scaling on (detection +20 % per extra
player)`).
- **The engine's own knob** (`scripts/tandem/StealthScaling.reds`): the
  detection multiplier of the visible object NPC senses see a V by, which
  vanilla sets from the V's `Visibility` stat
  (`PlayerPuppet.UpdateVisibilityModifier` queues a
  `VisibleObjectDetectionMultEvent`; research `engine/stealth.md` §13.44,
  §13.254).
  Each game puts `Visibility` × the multiplier on the Vs its own NPCs see:
  its V (`scaling::CheckOurSeen`: the game's own value, the stat, is the
  base, so camo's lowered value is scaled and 0 stays 0; queued again
  four times a second, since vanilla queues its unscaled value on each
  change of the stat: that holds 0.25 s at most; nothing reads it back,
  the engine's getter writes a byte, §13.255) and each puppet (its
  player's `Visibility` as said, given again when it or the multiplier
  changes or the body is new). A proxy's senses are off, so only the NPCs
  a game runs see these: each owner scales its own NPCs' detection
  (`regions.md`), cameras and turrets included. The count is the session's
  (`SessionStatus().players`): it changes as players join and leave. No
  stat and nothing saved: at the session's end our V's multiplier is its
  `Visibility` again.
- **Not the NPC's side**: the sense component's per-target multiplier
  (`SenseComponent.SetDetectionMultiplier`) is set again by vanilla at
  every sighting (`OnSenseVisibilityEvent` →
  `RefreshCombatDetectionMultiplier`: 1, 2, 10 or 100 by combat state), and
  difficulty's detection speed is the sense preset's
  (`DetectionDifficultyModifier*`, read by the engine), no stat. Ours
  multiplies whatever the NPC's own is.
- **No silent fallback**: our V without a visible object to carry ours
  for a second (four checks, `kDetectionMisses`) registers `stealth
scaling` (`degradations.md`), over once it is back. A base vanilla or a
  test changes (camo, 0) is no degradation.
- Test: `tools/game.sh cmd stealth scale` (`WorldCommands.reds`) logs the
  rule, the count, and the multiplier given to each V's visible object
  (`held yes|no`: it is the one wanted); log `stealth: detection x1.20 for
2 players`. Scenario
  `stealth-scaling`.

## Open problems

- **Each player is detected on their own.** Stealth, detection and
  combat are per player, never shared: a host NPC can hunt one V while
  another sneaks past it unseen, each player with their own stealth
  meter, detection, "in combat" state and combat music. The host's game
  measures each NPC's detection of every V (its own, and each guest's
  puppet: `SenseComponent.GetDetection`, the NPC's threats) and sends it
  per player: `NpcEntry::detected` has a bit per player for "has detected
  them" (full detection meter, or in combat with them as a hostile threat:
  `NPCPuppet.IsInCombatWithTarget`), and `NpcAwareness` (5 Hz) the level
  of each NPC's meter for each guest it is noticing. A guest's game drives
  its own V from that (`scripts/tandem/Stealth.reds`): while any host NPC
  has detected it, its V is "tracked as hostile" through the game's own
  switch (the player combat controller's `OnStartedBeingTrackedAsHostile`,
  the call a local NPC's target tracker makes), so the PSM combat state
  and everything on it follow: combat music and HUD, the fast travel lock,
  stealth bonuses (`AttackData.IsPlayerInCombat`), combat-only perks; it
  leaves combat the same way when no host NPC has it any more (a local
  tracker, if any, keeps it in). The awareness levels drive the stealth
  meter: `UI_Stealth.highestDetectionOnPlayer` (what the detection perks
  listen to), each proxy's detection percentage, and the proxy's sense
  mappin (the indicator over an NPC) while it notices us. What host NPCs
  know of another V never counts. Verified 2026-11-18 (scenario
  `stealth-guest`: in and out of combat, the meter's log); whether the
  native meter draws a proxy's level is open. `detected` has a bit for
  each player id 1–8, and ids never pass 8: the host hands guests 2..8
  round, skipping those in use (`proto::kMaxPlayerId`,
  `Endpoint::NextFreePlayer`; four players at most), so every guest has
  its bit, one coming back too.
  The other way, **a guest's stealth reaches the host's NPCs**: every game
  sends its V's optical camo (the camo status effect, the relic's fully
  blocking state: V's visible object off under a camo while V holds the
  Relic's `CanPlayerExitCombatWithOpticalCamo`, never a teleport's 2 s
  off under a plain camo, research §13.433), its `Visibility` stat and whether it crouches as
  `Stealth` (reliable, kept for late joiners); the host puts it on the
  puppet where its NPC senses look (camo: the camo effect itself, its
  vision blocker, which every game also shows; the grafted visible object
  off only when the camo fully blocks, as vanilla's V's: a plain camo
  leaves it on, so what had detected the V stays so a while and Cerberus
  sees it cloaked, `combat::PuppetSeen`; off for any camo, the puppet's
  detection fell to 0 at once, boss-cerberus 2026-12-21; the visibility
  as the detection multiplier; crouch height for the visible point; fully
  blocking, the Relic's Emergency Cloaking: the NPCs around either V drop
  the puppet as a threat and forget its detection, with no memory wipe).
  Every second each puppet's visible object is held on or off as its V's
  fully blocking camo and spectating say (`TandemStealth.KeepSeen`,
  `combat::PuppetSeen`): vanilla switches an `NPCPuppet`'s off when the
  body is built and in its downed-body tasks, and a puppet left so was
  never detected (research §13.206). With it, its visible object is held
  at V's chest point (1.3 m over the feet, 0.6 crouched:
  `TandemStealth.Lift`, `combat::PuppetSightHeight`): the senses trace a
  puppet at that object's own point alone (the chest point is for a
  player-controlled target), an NPC's sits at its feet, and a puppet
  spawned where its V stood, a few millimetres under the floor, was never
  seen (research §13.444). The engine's senses trace every
  target only for NPCs within their tick distance of the local V, the
  local V alone farther (research §13.232): an NPC we run that is hostile
  to a puppet or within 50 m of one gets a tick distance override past our
  V (`TandemNpcs.KeepSight`, `combat::PuppetSightTick`), as vanilla does
  for a camera that must see NPCs. A V's noises (every
  stimulus its V broadcasts: gunshots, silenced shots, its movement) go to
  the games linked with it as `Noise` and are broadcast again from its
  puppet, for the NPCs each runs ("Movement noise" below). Grenade and other
  projectile explosions are broadcast by the projectile, not the V: a
  grenade's copy explodes on each game and gives out its own
  (`combat-coverage.md`, "Throws"). A gunshot given out as a noise from the puppet:
  `stealth-host`, passed 2026-12-22; whether an NPC turns to it is not
  checked. Each puppet
  has an attitude group of its own (`tandem_player_N`, Attitudes.reds),
  because in `player` hostility to one V becomes hostility to all: so
  hostility to one guest's V reaches neither the host's V nor another
  guest's.
- **A puppet against a V in the same spot** (measured 2026-11-22, engine
  facts §13.154): the senses fill their detection meter for any NPC body
  they see, a puppet's too, whatever the attitude (a neutral homeless man:
  the guest's puppet at 100, the host's V at 0, both on foot beside him),
  and the owner said "detected" at 100: the guest went into combat and out
  again as its puppet passed bystanders. An NPC now counts as having
  detected a V, and feeds that guest's meter, only while it is hostile to
  that V or in combat with it (`TandemNpcs.Detected`, `Notice`): what the
  game does for a V. The fix is not yet run in game. The owner logs
  `stealth: our npc N <record> has detected players MASK …` with its
  detection of and attitude to every V; `tools/game.sh cmd npc parity`
  lists the same for every NPC that notices a V. The puppets' visible
  object stays typed as the donor NPC body's (a V's is `Player`,
  `final.reds:40150`; `cmd npc sense player` types the puppets' as a
  player's, `npc sense npc` back: a probe, not run).
- **Movement noise, to verify in game**: the `stealth: a puppet's …` line
  (the footstep records' radius and tags); that a guard turns to a partner
  sprinting behind it and not to one crouch-walking; that it goes after the
  puppet and never after the host's V; that the lent instigator leaves no
  trace (the guard's combat target, when it finds the puppet, is the
  puppet).
