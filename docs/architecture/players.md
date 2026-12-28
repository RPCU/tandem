# Players and their puppets

## Inside the plugin

- **Body poses** (`engine/posestream.cpp`, `core/src/pose.cpp`): the local
  V's pose is read after the engine's per-entity animation job, turned into
  local rotations on the third-person body rig and sent as `PoseState` at
  30 Hz; on the others it is written into the puppet's root graph output
  where the engine commits it, so the puppet's own deformation and face
  graphs follow (`docs/research/pose-streaming.md`). Both hooks run on job
  threads and only touch the pose buffers.
- **Weapons** (`scripts/tandem/Weapons.reds`): what each V holds travels as
  `Held` (the right and left hand items' TweakDB ids, reliable, cached for
  late joiners); the puppet gets the same items in the same slots and the
  pose stream moves them. Each shot, reload and melee swing (wraps of the
  player state machine's `ShootEvents.OnEnter`, `ReloadEvents.OnEnter/OnExit`,
  `MeleeAttackGenericEvents.OnEnter`, `QuickMeleeEvents.OnEnter`) travels as `Shot` (unreliable) and
  plays the weapon's own effects on the puppet
  (`WeaponObject.TriggerWeaponEffects`: flash, shells, report, reload; the
  NPC melee sound `AI_PlayMeleeAttackSound`), no projectile. Hits are
  separate (milestone 5). Verified in game 2026-11-18: held weapon, shots
  (28 in one session), reloads (start and end), quick melee; melee-weapon
  swings and every sound still to check. What else a puppet is heard and
  seen doing (steps, voice, bullets, flinches, the party HUD): `presence.md`.
- **Dual wielding** (akimbo, patch 2.4; `Weapons.reds`; engine-knowledge
  §13.151; scripts compiled against 2.50, not run in game). No message
  says it: a dual wielding V is one whose `Held` names two weapons the game
  pairs (both records tagged `DualWield`, `TandemWeapons.IsPair`: the
  game's own test of two weapons in hand). Equip, holster, a switch, a late
  joiner and a puppet built again all follow from that one cached,
  idempotent `Held`.
  - _The puppet's hands:_ each item in its own slot (`WeaponRight`,
    `WeaponLeft`), then what the game's equip states set on V besides the
    items (`TandemWeapons.DualWield`): the body's `dual_wield` animation
    wrapper and each weapon's `RightHand` / `LeftHand` / `dualWield`
    wrappers (the game refreshes those itself when an item lands in a
    `ScriptedPuppet`'s slot; asked again 3 s after the items, log
    `dual wielding, a weapon in each hand`). The arms are the pose
    stream's: each hand holds its own grip, so no two-handed grip to
    correct.
  - _Each hand's own:_ the game runs one weapon state machine per held
    weapon (`WeaponRight`, `WeaponLeft`), so the wraps above run once per
    hand and say which (`IsLeftWeaponLogic`): `Shot.hand` (flash, shells,
    report, the weapon's `Shoot` event, the fire loop's end, the reload),
    the bullet's `kTraceLeftHand` (from the left muzzle), a ricochet's leg
    on from that hand's last shot, a charge per hand (`Cue` Charge, the
    hand in `at.y`), a smart round from the left weapon
    (`kThrowLeftHand`). Before, every left-hand shot was drawn as one more
    of the right hand's.
  - _Hits:_ no second path. The off hand's hit is the game's own damage
    pipeline with the left weapon as the attack's weapon, sent as the same
    `NpcStrike` (the NPC's owner decides, the same friendly fire rule, the
    same referee checks); `kStrikeLeftHand` only tells the owner which of
    the puppet's weapons made it (`TandemOutcomes.StrikeWeapon`: hit
    reaction, the wound's kind), the active one when the puppet holds none
    there yet.
  - _Limits:_ `Held` names records: a weapon's attachments and skin are
    its record's defaults, as for the right hand. The left weapon put away
    alone plays no holster sound (the observer hears the right hand;
    draws are the engine's own). The mock player sends no pose: its
    puppet's arms are the NPC stance's.
  - Protocol 16. Scenarios `presence-akimbo`, `outcomes-offhand`; `cmd test
query held [puppet | player N]`; the mock player's `--hold-left`,
    `--strike offhand`.
- **Looks** (`engine/look.cpp`, `scripts/tandem/Outfit.reds`): a V's face
  and body travel as the appearance keys the game's appearance changer takes
  (a resource path hash and a name hash each: the same in every copy of the
  game), its clothes as the TweakDB ids of what the wardrobe shows. Sent as
  `Appearance` (reliable) when the clothes, the arm cyberware or its glamdoc
  style change (`TandemArms.Style`: the game swaps the style only once a
  long-sleeved garment is on or off, after the clothes); the host keeps
  everyone's latest for late joiners. A puppet wears the clothes as preview items, the
  way the inventory paper doll dresses V. The shape chosen at the V's
  creation goes with the look (`Appearance.shape`: the face's regions, breast
  size, long nails, each not the default's: a region's name and its
  target's) and is given to the puppet's morph target manager
  (`TandemOutfit.Shape`, what differs alone: `puppets::ShapeSteps`), which
  keeps it for parts and clothes that come later; a new body is given it
  again, a mirror's change goes on in place (research `appearance.md`
  §13.501); a chosen breast size on a bare chest alone, as the game does
  (`puppets::ShownShape`, `TandemOutfit.ChestCovered`, §13.519). V's templates have no meshes of
  their own, so clothes are never shown on no body: a look with no keys
  (the mock player's random look) or keys that fail get a stand-in body,
  the last real look of that body seen this game (ours or another
  player's), else ours when our body is theirs, else the donor's whole NPC
  body (`Character.TandemStandIn{Wa,Ma}`: Panam's or Kerry's, V's skeleton,
  in its own clothes), built again as their V once their look has keys.
  A body wears one look for its life: the engine's appearance change only
  adds the keys it is given (research `appearance.md` §5), so a puppet whose
  player's keys change (a mirror's hair, their own look
  after a stand-in's) is built again and the new body dressed
  (`ApplyRemoteLook` -2, `puppets::RelookStep`; the same keys again are
  skipped; a new body's entity id forgets what an earlier entity of that id
  wore, `engine::ForgetLook`); clothes alone change in place. Not yet run in
  game (`look-mirror`). Limit, read in the exe and not verified in game: the
  glamdoc's arm colours are one pair for the whole scene (research
  `appearance.md` §13.462), so a partner's styled arms show our V's
  colours. A
  puppet is hidden for want of a look (`PuppetVisibility.reds`, reason
  `nolook`) only while that body is built, or if it cannot be. A new body
  is hidden the same way from its look until its clothes are on it
  (`Dressing.reds`, reason `undressed`; its name, marker and sounds stay),
  3 s of running world at most, 1.5 s for a body built again
  (`puppets::DressStep`; then shown as it is, `clothes late`), and shown at
  once when seated, down, hit or firing. The mock
  player's random look wears a real V body: the keys of every look it hears
  are kept per body, and one never heard is the creator's own
  ([`testing.md`](testing.md), "A mock's body";
  `~/.cache/tandem/looks/{female,male}.keys`,
  `--look-keys DIR`). Hiding hides every mesh of the body and of its item
  entities together, after the reason's delay; no fade is drawn (the call
  taken for one is the animation system's forced visibility: research
  `story.md`, "Hiding a puppet with a fade"; to see in game: `arrival-fade`
  passes on its log lines, the body pops).
- **What a partner's game lacks** ([`mod-compat.md`](mod-compat.md)): a
  held item or a piece of clothing from a mod our game does not have
  comes with a hint (`Held::rightHint`/`leftHint`, `Appearance::hints`: its
  item type and category) and is shown as a vanilla one of the same type
  (a handgun for a modded pistol, plain trousers), or left off (a hat, a
  jacket, a whole outfit); a body or face resource we lack (a modded hair)
  is left off, the rest of the look is theirs. Resolved in the natives
  (`RemoteHeld`, `RemoteItems`, `ApplyRemoteLook`), told on screen once per
  partner and kind.
- **What a look shows** (`TandemOutfit.Shown`, `Modest`): exactly what the
  sender's game renders. The paper doll's visual item per area, unless the
  slot is hidden: a scene that undresses V (a shower hides the slots or
  takes the clothes off, engine-knowledge §13.85) removes them from the
  look, and the underwear vanilla shows then (the bottom unless V has the
  genitals option, the top in a censored game) is in it, since it is in
  the paper doll's areas. Checked every 2 s, and four times a second
  during an interaction and 5 s after (`activities.md`, "V's homes"), so
  the puppet undresses and dresses with V. On the receiving side a
  censored game (`IsNudityAllowed` false) adds the basic underwear
  (`Items.Underwear_Basic_01_Top`, `_Bottom`) where the look leaves the
  body bare: never more than the sender's game shows; our setting changed in
  play dresses every partner again within 2 s (`FollowNudity`). To check in game:
  that the puppet's record takes items in the underwear slots.
- **Player markers** (`scripts/tandem/Markers.reds`,
  `tweaks/tandem/markers.tweak`): every remote player has a marker in the
  world, on the minimap and on the world map, the way the game marks your
  car: a mappin registered with `MappinSystem.RegisterMappinWithObject`
  on the puppet as soon as it exists (the `roleMappin` slot if the body has
  one, else 2 m above its feet), moved to the car the puppet sits in (the
  vehicle's `vehMappin` slot, as for your car's marker) and back, and
  unregistered when the player leaves (`TandemSystem.Leave`). The mappin
  system moves it with the entity. Its variant is the game's own for a
  remote player, `CPO_RemotePlayerVariant` (from the cut multiplayer; never
  registered in single player), so the UI changes touch no other marker:
  the world container draws it with the quest marker widget and the car's
  profile (`WorldMappinUIProfile.Vehicle`, spawned at any distance), the
  minimap with its point-of-interest widget, both with the `fixer` icon of
  the mappin atlas; the world map shows it whatever the zoom and filters.
  The player's name is the world label and the world map tooltip's title;
  the icon has the player's colour (`TandemMarkers.ColorOf`, by id: the
  same in every game, so four players tell their markers apart).
  Its definition, `Mappins.TandemPlayerMappin`, is the game's remote player
  definition with `showInWorld`, `showOnMinimap`, `showOnMap` forced on.
  `tools/game.sh cmd markers` logs the definition's flags and where each
  marker is; scenario `markers`. **Not yet verified in game**: that it
  shows at all in each of the three places (the definition's other fields,
  e.g. `visibilityRange`, are the base's), the icon and its colour (no
  mappin group knows the variant: the widgets fall back to their quest
  state), the name label in the world (the quest widget's display name or
  distance text) and on the map tooltip, and that the marker follows a
  seated player's car copy.
  **The label's distance is ours alone.** The engine writes it every frame
  of its own, outside `OnUpdate` (its update calls `UpdateDistanceText`
  itself, research `presence.md` §13.35), and once our `SetText` had reached
  a controller's text it showed its raw format there, "{0, number, 0}M":
  at each `OnUpdate` we wrote over it (2026-11-23), but `OnUpdate` comes
  only when the mark changed, so between two Vs standing still the raw text
  stayed (optics, 17 s, 2026-12-23; 0.2.0 to 0.4.0). Now the controller's
  reference to the text is taken for good (`TandemTakeText`; the engine's
  writer returns on an empty one), we write it for whatever mark the pooled
  controller holds, and `OnUpdate` asks for the next one
  (`RequestForcedUpdate`, as vanilla's stealth marks do). Not yet run in
  game.
  **Inside the picture**: a mark the game holds at an edge
  (`isCurrentlyClamped`) shows the distance alone under its icon, as the
  game's quest marks do: the game leaves no more room, and a name ran out of
  the frame (markers-film, 2026-12-24). A partner's shows its icon alone
  there while the party list gives their arrow and distance
  (`EntrySaysWhere`); the list starts right of the strip where the game
  holds marks, so an icon at the left edge never lies on a name
  (`TandemPartyHud.ListLeft`). A ping always keeps its distance. In the open the name goes before the
  distance only where the whole line fits (`presence::LabelNamed`, core: the
  mark's place projected, a letter's share of the frame, wide letters twice);
  a ping's label the same. The nameplate's line near a side is moved inwards
  (`TandemPlateAnchor.Inside`). Scenario `markers-edges`, not yet run.
  **One name, one icon** (`TandemPresence.MarkerHidden`, core): the marker is
  not drawn while the nameplate shows, which has its icon, the name and the
  distance on one line, nor over a V on foot in the frame nearer than 5 m,
  nameplates off too: up close the icon sat on the face or neck (pulled
  inside the screen by the game, by the look of the clips of 2026-12-23),
  a little farther over the name's letters. Over a V that lies, the marker hangs 0.7 m above its
  feet, not 2 m. A registration the game drops (its request queue full, a
  save loading with many mods: research `ui.md` §13.461) is asked again as
  the quest pins are (`story::PinLost`: `marker: player N's was dropped by
the game`), and one taken back that came all the same is taken off again
  for 30 s (`TakeOff`).
  **One distance on every display** (`TandemMarkers.DistanceTo`,
  2026-11-28): the world label, the off-screen arrow's and the party
  entry's text all show the 3D distance from our V to where the session
  has that V now (`TandemNative.RemotePosition`, the drawn moment), a V in
  another world where its body was left; written with one rounding
  (`TandemPresence.RoundedMetres`). Before, the arrow and the party entry
  measured from the active camera (a car's third-person camera, a watch or
  remote camera: metres to kilometres from our V) to the puppet's body (held,
  hidden or left where it was), and the label was the mappin's own distance
  to the body or car copy it hangs on: three sources, at times far apart
  (the user's "distance wrong sometimes"). The arrow keeps the camera's
  bearing. `tools/game.sh cmd markers distance` logs what the party entry
  and each world label hold (read back from their texts), the true, the
  puppet's and the mappin's distances, and `ok`/`off` (by more than
  max(5 m, 5 %)); scenario `pair-marker-distance` samples both games
  standing, walking and sprinting, after a teleport by either, 40 m up,
  600 m apart, in another world, driving and as a passenger. **Not yet run
  in game.**
- **Identity colour** (`TandemMarkers.ColorOf`): one colour per player id,
  the same in every game. In order from id 1 to 8 (`kMaxPlayerId`: ids go
  round 2..8 as guests come and go): cyan, yellow, green, pink, orange,
  violet, red, sky blue (`0.55, 0.75, 1.0`); white only for no player. It
  tints a player's marker, nameplate and
  party entry ([`presence.md`](presence.md)), pings, waypoint, team target
  and quickhack indicators ([`comms.md`](comms.md)), and the "Hacked by
  NAME" marker on an enemy's device a partner's hack holds
  ([`devices.md`](devices.md), "A partner's hack, marked"). One definition
  (`Markers.reds`; the `polish` and comms branches each had one, merged
  into it: `tools/scripts-duplicates.py` refuses a second). To check in game: readability against the game's own
  reds and cyans, and colour-blind pairs. Red/green (ids 3 and 7) and
  yellow/green (2 and 3) are the risky pairs, which is why the name always
  comes with the colour.
  - **The 8th colour** (2026-11-19; until then id 8 fell to white, the
    fallback): of every bright, saturated colour (one channel full,
    luminance ≥ 0.2, away from white), the one whose nearest palette colour
    is farthest in CIELAB under normal vision and simulated protanopia,
    deuteranopia and tritanopia (Machado et al. 2009, full severity). Sky
    blue's nearest: cyan for normal vision (ΔE 44), deuteranopia (23) and
    tritanopia (25), pink for protanopia (20). The seven's own closest
    pairs measured the same way are tighter: yellow/orange for
    deuteranopia (18), yellow/green for protanopia (27), cyan/green for
    tritanopia (9). Blue was the obvious pick and the worst: it is
    violet's twin for a protanope (ΔE 0.3).

## Two Vs on one spot

Two players in one place (a teleport, a fast travel to one point, a respawn
side by side, out of one car door) must not shove each other. Each game
draws the other V a few frames late, so two Vs that touch each see the
other's copy behind them, walking into them: each copy pushes its game's V
forward, that V's new place is sent, and the pair ran 104 m down a street
in 26 s (pair-glass, 2026-12-01; research §13.204). Each tick
(`PuppetDriving.reds` `DriveContact`) a copy's collider goes off while our
V is within 1.5 m of it on the flat (2.2 m up or down) and back on once our
V is 2.5 m away on the flat or 3.2 m up or down (core
`puppets::ColliderOff`). What pushes is V's template's own capsule, its
`Collider` (an `entColliderComponent` in the "Player Blocker" preset,
research §13.204): `SetCollider` toggles it as vanilla toggles a device's
`player_blocker`, with vanilla's switch for a body that must not push
(`NPCPuppet.DisableCollision`, a carried body's) and the AI component's
own collider; a downed or ragdolled copy keeps vanilla's say on the
latter. Switching only those two and the template's query-only
`SimpleColliderComponent`s left both copies pushing (94 m in 24 s,
2026-12-05). The Vs then pass through each other while they touch; NPCs
and shots (`HitPhysicalQueryMesh`, never switched) still meet the copy.
The line `player N: its collider off|on again (our V D m away)`, with what
it switched before the parenthesis closes (`AI collider Collider`), says
each change. Scenario `pair-same-spot` (both Vs on one spot, neither
moving 1 m in 10 s): passed in game four times since the blocker was
switched (2026-12-05 23:13, 2026-12-06 09:02, 11:04, 14:30, 2.50; logs
`its collider off (… AI collider Collider6044)`, the copy 0.00 m from its
target for 15 s); its two failures in between (04:08, 06:51) were an
undeclared `prop put back` fallback on the partner, the Vs still. Walking off:
`pair-same-spot-walk`; seen in `pair-input-check` on the test field
(2026-12-24 21:57, 21:59, 2.51): a V walked 3.6 m into and past a partner
3 m to its right, then 3.6 m on.

## A partner's own look

V's cutscene template carries the game's customization controllers: hair,
face, beard, nails, feet, breasts, arm cyberware, and one for the whole body.
As a body starts, each puts on what **our** V chose, when the body is of our
V's sex, and nothing on the other (research appearance.md §13.520). A partner
of our sex wore our V under its own look: two heads and two hairs in one,
unseen while both test Vs were alike (a man's puppet had each of them twice,
logs of 2026-12-24). `engine/ownlook.cpp` hooks what they all start by: a body
registered as a partner's puppet (`RegisterPuppet`, in the tick that asks for
it; every body: a first one, a respawn's, a changed look's) is given no
customization, as one of the other sex. Our own V, its doubles (photo mode, a
mirror, the menus' dolls) and a scene's V are never registered. Code or
classes not the ones measured, or a hook refused: `own look` off, said. A
partner then dresses by its look's keys, clothes and `Held` alone. A woman's
look has both pairs of her feet; her body wears the one her shoes ask for
(`puppets::SplitFeet`, `TandemOutfit.Feet`). Scenario
`partner-same-sex`: a dark man of the creator's on our man's game, each part
of his head once, and once more after a new body. Every partner's body is
counted so a second after it is shown: `player N: one look on its body`, or the
fallback `look twice` with what is there twice. In game: red before
(2026-12-26 19:00, ten parts of head, hair and body twice), once each on four
bodies with it (19:21).

## What a puppet's hands hold

Its player's `Held` alone (`System.reds` `Rearm`). V's cutscene template,
the puppets', is the game's stand-in for our own V: its impostor component
puts every item our V takes in the body's slots too (research appearance.md
§13.503), so each partner showed our gun or blades, on every game, until its
own `Held` changed, and wore our V's holstered arms beside its own (or in
their place: the same appearances, gone with ours). As the body is built,
every slot of our V's is left out of it (`TandemBodies.CopyNothing`): a
puppet is its player's look and `Held`, nothing of ours. `pair-arms` asks
both games that the V with nothing drawn shows its own arms alone. After a
man's monowire is put away its nails may be missing until its body is built
again (the item's hands share them).

## Arm cyberware

A V with mantis blades, gorilla arms, a monowire or a launcher shows them on
the others' screens as the game's own third-person V does (photo mode, the
inventory's doll). Holstered: its look is sent with the arms group of the
arm cyberware it wears, the appearance of that cyberware's holstered item
(`holstered_mantis`, `holstered_strong`, `holstered_nanowire`,
`holstered_launcher`; core `puppets::ArmsGroup`, `TandemArms.Ours`: what its
arms area holds, never the game's `GetActiveMeleeWare`, weapons only, which
left the launcher out, its category Cyberware), any
other the plain `holstered_default`; a group our V's state gives no keys
for sends the plain arms (fallback `arms look`). A change of arms at a
ripperdoc or a glamdoc is a change of look whose arms alone differ
(`puppets::ArmsAlone`: what comes after the torso): taken off and put on in one
change on the same body (`engine/look.cpp` `SwapArms`), where a new body is gone
for 1.5 s; drawn arms go first and come back after (`ApplyRemoteLook` -4,
`TandemArms.MakeRoom`). Scenario `arms-swap`, not yet run in game. Drawn: the cyberware's weapon item in the puppet's
hand brings arms and hands of its own, whose meshes the engine puts on the
body's own list of components, named as its own are. The puppet's own arms
(its look's: the plain arms, the holstered cyberware's, kind 1 of
`TandemArms.Kind`) are switched off only once the item's hands are seen
there, twice 0.25 s apart, looked at again each second, and on again as soon
as those are not seen or the hand holds something else (`TandemArms.Drive`,
`puppets::ArmsStep`); no hands of the item's in 5 s: its own stay (fallback
`arms look`, which names the item's parts on the body, or none). The engine
puts those meshes on from our own V's customization, and none on a body of the
other sex (research `appearance.md` §13.517). A puppet starts without
any of it (`own look`, below), and `TandemArms.Other` asks for the
drawn arms itself (`TandemNative.DrawArms`) and takes them off as they are put
away: the keys its player's game read of its own customization
(`Appearance.drawnArms`, `drawn`: skin, a mod's too, style, nails; core
`puppets::DrawnArmsToWear`), or the plain style in the skin of its look when
none were said, for another cyberware than the one drawn, or a file of theirs
is not here (`puppets::DrawnArmsKeys`; `arms-woman`, passed 2026-12-26), and
what it strikes with, by its damage (`puppets::ElementGroup`: the blades, the
cable). The item in the hand asked our V's customization for a set of its own
too, over theirs: pale hands on a dark man's monowire, and no blades on a
woman (`arms-man`, `arms-woman`, 2026-12-26); left out on a puppet (`own
look`'s third hook). With
`own look` off, a partner of our V's sex shows our V's skin and style. The style's two accent colours: below. Scenario `arms-man`: a dark man with a brand's
arms on our pale man's game (`tandem-peer --skin`, `--arms-style`); one set of
hands each, blades and cable there. Not yet run with the third hook. The item is told it is out
(`TandemArms.Unfold`), which is not
enough for the mantis blades: their own graph keeps them folded on a puppet
(`pair-arms` 13:10), so the plugin puts their bones where the rig's
reference pose has them, out, as that graph hands its pose over
(`blades::Unfold`, `HoldBladesOut`; an arm the graph plays out is left; a
distant body, sampled with fewer bones, keeps them folded; let go as its
hand holds something else or its puppet goes; seen out in `pair-arms` 13:34). Until 2026-12-24
the item's were switched off with its own: empty sleeves (`pair-arms`,
10:27). Photo mode takes V's holstered arms off the same way, once the
cyberware's show
(`PhotoModePlayerEntityComponent.ReevaluateArmsVisibility`). Lines: `arms:
player N's own arms hidden, RECORD drawn in its hand: K parts (names)`, `…
shown again: …`; `test query arms` counts what shows. Gorilla arms are
thicker than an arm and came through a long coat below the elbow; that skin is
one piece with the thumb's base, so it is not left out: while a garment goes
from the shoulder down to the wrist (`sleeves::Covered`, by its mesh's measure
in the bind pose, a man's and a woman's bar: the game's tag `LongSleeve` is on a
coat to the elbow too; a coat with sleeves decides over the shirt under it),
the forearms' own bones, on which no garment hangs, are drawn small as the
arms' graph hands its pose over (`sleeves::kForearms`, `SlimForearms`;
research appearance.md §13.531). Looked at once a second. Line: `pose stream:
player N's forearms small, under a sleeve …`, `… as they are …`
(`arms-sleeves`). Blades through a
sleeve and a launcher under one are the game's own look, as in photo mode:
nothing read in it changes a coat for a drawn arm (research §13.521; our V
in photo mode, in a coat, not looked at yet).
A style's
two colours are one pair a scene, the renderer's, our own V's, read by a style's
plates alone; `Appearance.armColours` says each player's. **A partner's plates
have a picture of their own**: made on the file thread from the arm's own two
pictures (light grey where a colour goes, a mask of which; `armpaint::Paint`,
some 30 ms and 1 MB of video memory a picture of 512 a side, a third more with its smaller
sizes), given to the engine as a texture (`engine/armpicture.*`) and put on a copy of the plates'
material, in an appearance added to the loaded mesh for that pair
(`engine/armtint.*`; research appearance.md §13.532). Looked at once a second
and each tick while an arm is drawn: the drawn arm's parts are off, its own arms
on, until theirs is there, 3 s at most (`TandemArms.Painted`, core
`puppets::PlatesStep`). A pair's pictures
are let go once nobody here wears it, after 10 s, all at once with the last; the
looks and materials stay in their mesh until the engine lets go of that (nothing
of ours is taken out of a loaded mesh), at most 16 pairs at once. A picture that cannot
be made: `arm tint` is degraded, and the scene's pair is the first styled
partner's while our own V has no style (`TandemArmColours`, core
`puppets::SceneArmColours`), looked at again when the game hands ours over
(`tandemSetOurs`), ours for all otherwise (`arm colours: player N's, our V has no
style`, `arm colours: our own V's again`). Lines: `arm tint: a picture
of …`, `arm tint: PART of LOOK in A and B: …`, `arm tint: nobody wears A and B:
let go`. Scenarios `arms-colours`, `pair-arms-colours`, `pair-arms-wear`; tests: `test style KIND N
A B`, `test scene A B`, `test noon` (`StyleTest.reds`). Scenario `pair-arms`: a
close-up of each arm, drawn and put away, before any fight; a line missing
is judged once every arm has its pictures. The launcher is drawn only while
its button is held (`launcher.pilot`). Its clips move V's left arm alone and
leave the right one in the rig's reference pose, straight out to the side:
with a launcher out and the right hand empty (`PoseLauncher`), the sender
hangs that arm (`pose::RestRightArm`, as far as it is in that pose, 0.3 s
after too). Its own graph keeps the launcher open in the forearm with
nothing told (research appearance.md §13.502); a long sleeve covers it, as
in photo mode: not yet seen on bare arms. `test query hands` says where the
puppet's hands are. What shows is counted, not what we
switched: drawn, the item's hands and none of its own, the blades moved out
of the forearms; put away, its own alone.

## Open problems

- **Players linking up**: built ([`comms.md`](comms.md): consent by the
  scanner's tag key or `link = auto`, Ping reveals, scans and tags on both
  HUDs; `hud-linked` passed 12-14 on 2.51, `comms-link` last failed
  11-22, `coverage.md`). Seeing through a partner's optics and
  quickhacking what it sees: built, run in no game
  ([`remote-views.md`](remote-views.md), "Through a partner's optics";
  `optics-look`, `optics-hack`): whether the game aims quickhacks from
  the view is measured as it runs (`optics own eyes`).
- **Every way a V moves, on the puppet.** Walking on flat ground works; the
  rest must too: stairs and slopes, ladders, climbing and vaulting
  (mantling ledges), jumps and double jumps, falls and landings, sliding,
  dodges and air dashes, swimming on the surface and diving, elevators and
  moving platforms, being carried or knocked down. The pose stream gives
  the body its animation; placement is the hard part: the movement
  controller moves an NPC body along the ground and may refuse or snap
  positions an NPC could not reach (off the navmesh, mid-air, in water, on a
  ladder). Options per case: let the controller follow the streamed
  position freely (no ground snap) while the player is airborne, climbing
  or swimming (`LocomotionDetailed` says which); teleport for jumps up a
  ledge; check that an NPC body can enter water at all (else a dedicated
  "swim" placement). Each case gets a recorded-pose test and a scripted
  mock-player path (stairs, ladder, water). Facts:
  `research/coop-player-vehicles.md` §5 (locomotion specials).
  **State (2026-11-18, built and unit-tested, not yet tried in game):** our
  V sends how it moves (`PlayerState::flags`, see "How a V moves" in `smoothing.md`);
  the controller follows the stream freely in the air, climbing, on a
  ladder, swimming, in an elevator or a workspot and when knocked down,
  eases the height back on landing, and has the game thread teleport a
  body left behind (a ledge, a refused move); a body in the air keeps
  falling while its states are late; no walk cycle under the pose on a
  ladder, in the water or climbing; puppets are spared the NPC rule that
  kills a body with its head under water (`NPCPuppet.KillIfUnderwater`).
  What the engine does with the controller's delta (kinematic, or a
  character controller with gravity and collisions) is not known: the
  health line (`puppet N: … m from target, …, <placement>, K teleports`)
  and the `teleport #` lines tell. To check in game:
  `tandem-peer join <game> --mode course` (scenario `movement-course`; dead
  stops: `--stops`, `movement-stops`),
  then `--save-path` a real jump/ladder/swim session and replay it with
  `--mode path`. Since built elsewhere: elevators (each V carried by its
  own game's cabin, the cabins leaving together: `devices.md`,
  `pair-devices-lift`, passed on 2.51); landings and splashes (the
  landing's plants, voice and `landing_hard` effects, the swimming
  states' splashes and strokes on the puppet: `presence.md`,
  `presence-moves`, passed on 2.51); being carried in a scene (the
  scene's workspot, a grab's, is first person only: hidden or watched;
  its animation outside a workspot idles the puppet, protocol 55:
  `fpp-poses.md`; placed freely, `Platform`). The collision capsule is V's
  own template's (`Collider`, the Player Blocker capsule r 0.3 m, h 1.3,
  §13.204): switched off while our V touches the copy, on for NPCs,
  vehicles and the world; shots meet its hit mesh. The engine filters the
  controller's delta against the world: the logs of 2026-12-01 to 12-06
  show bodies held on a ledge (227 ground teleports at a rise or drop of
  more than 0.6 m) and held up above a falling target after a teleport (8
  air teleports, 0.8 to 2.4 m, one a second), each caught by the
  placer's snap (`teleport #N`). [2.5-verified] from those logs.
- **Cyberware, skills and perks in a shared world.** Every ability a V has
  must work in co-op, on real enemies and on the other players' screens,
  with the game's own sound and visual feedback ("seen and heard"): arm
  cyberware (mantis blades, gorilla arms, monowire, projectile launcher),
  legs (double jump, charge jump), Sandevistan, Kerenzikov, Berserk, optical
  camo, quickhacks and the RAM they use, skill and perk effects (slow
  motion, damage bonuses, finishers, health and stamina effects). Rule to
  start from: the player's own game runs the ability for that V (input,
  animation, cost, cooldown, its local effects); what it does to shared
  state goes through the owner of that state (a quickhack or perk effect on
  an NPC is a request to the host, like a hit); the others see and hear the
  ability on the puppet (status effect VFX, weapon and cyberware visuals,
  sounds). Abilities that bend time follow the time rules (`time.md`). Facts per
  ability: `research/coop-player-vehicles.md` §4, `research/coop-time.md`,
  `research/coop-npcs-combat.md` (quickhacks, finishers).

  Every perk, relic perk, cyberware ability and quickhack has been read for
  co-op risk (`research/coop-perks.md`, 2026-11-18, scripts only). Most
  perks are attacker-side modifiers and already work through the guest's
  hit pipeline. The blockers have a few root causes: on the host a guest's
  puppet has no perks (`PlayerDevelopmentSystem.GetData` is null for it)
  and NPC-side code reacting to "the player" acts for the host's V (second
  chance, gag, finisher offers, Bait, quickhack alerts and reveals, spread
  stats, NPC netrunners hacking only the host); a V's defensive side
  (blade deflect, armour cyberware, dodge, health floors) must run on the
  guest for NPC hits (done: the host sends the attack, the guest runs the
  hit on its own V; see Fights, `combat.md`); camo and visibility must reach the host's senses;
  carrying, throwing, finishers and Breach Protocol daemons change host
  NPCs and devices. Rules to adopt with them: a hit carries its whole
  outcome (poise, non-lethal, cap at 1 HP, reaction, dismemberment); the
  guest predicts kills so on-kill perks fire at the hit, and queues its
  skill XP itself (done: see Fights, `combat.md`); area and spreading effects run on one game;
  the session plays at the host's difficulty.
