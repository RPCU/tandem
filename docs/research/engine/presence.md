# Presence

Index, sources and tags: [`../engine-knowledge.md`](../engine-knowledge.md). Paths (`data/…`, `nco-commits.md`) are relative to `docs/research/`.

### 13.35 Presence: a remote V seen and heard (2026-11-19, scripts and RTTI only)

What the game offers to make a remote V **seen and heard** on its puppet,
and a host's NPC on its proxy: audio, hit reactions, bullets, the HUD. The
design is in [`../../architecture/presence.md`](../../architecture/presence.md).

**Sources.** `final.reds:N` is line N of the decompiled 2.50 scripts
(`~/.cache/tandem/ref/gamescripts/vanilla/final.reds`); `CW` is Codeware's
script imports (`~/.cache/tandem/ref/codeware/scripts`); `SDK` is
`vendor/RED4ext.SDK`; `RTTI` is `docs/research/data/rtti-*-2.50.tsv`. Read on
2026-11-19. Nothing was copied from CyberpunkMP or NCO.

**Tags**, as in `engine-knowledge.md`: [2.5-untested] = read in the 2.50
game's own scripts or data, compiled against them (`task scripts:check`),
not yet run in game; [to-hear] / [to-see] = built, and only a person in the
game can tell whether it sounds or looks right; [native] = decided inside
the engine, no script lever found. Nothing here is [2.5-verified] yet: the
game machine was off limits while this was written.

#### Playing a sound on an entity, in 3D

- `GameObject.PlaySoundEvent(self, eventName)` queues an `AudioEvent`
  (`entAudioEvent`: `eventName`, `emitterName`, `nameData`, `floatData`,
  `eventType`, `eventFlags`) on the entity (`final.reds:12131`). The audio
  system plays it from the entity's emitter: attenuation and occlusion are
  the event's own. `GameObject.PlaySound(self, name, opt emitter)` is the
  same for an entity with an id (`:12079`). `AudioSystem.Play(name, opt
entityID, opt emitter)` with no entity is 2D (`:149579`): never used
  here. [2.5-untested]
- Whether an event is positional is a property of the Wwise event, not of
  the call: an event authored for the player's own ears (`ui_*`,
  `w_feedback_*`, `time_dilation_focused_enter`) stays 2D even when queued
  on a puppet. Player-authored locomotion events (`lcm_*`) on another
  entity: [to-hear].
- Voice: `GameObject.PlayVoiceOver(self, voName, debugContext, opt delay,
opt answeringEntity, opt canPlayInVehicle)` queues `SoundPlayVo` on the
  entity (`:12047`); it returns silently for an entity mounted in a vehicle
  unless `canPlayInVehicle`. The line is resolved natively from the
  context name and the entity's voice (its Character record's `voiceTag`,
  `:19242`): no gender switch is set from scripts. [2.5-untested]
  - V's own contexts: `onPlayerHit` (`:42998`), `meleeAttack`
    (`:288665`), `meleeDeflect` (`:42725`), `regularLanding` (`:558026`),
    `hardLanding` (`:281030`), `veryhardLanding` (`:281044`, also the
    death landing), `climbStart` (`:529542`), `Vault` (`:556460`). No death
    context for V exists in scripts (its death cry is [native]).
  - NPC contexts: `hit_reaction_light` (`:468815`), `hit_reaction_heavy`
    (`:469696`), `vo_any_damage_hit` (`:23603`), `stlh_death` (`:168424`),
    `start_dead` (`:168426`), `battlecry_curse`, `grenade_throw`, `bump`.
  - **Open** [to-hear]: tandem's puppet records have `voiceTag = ""`
    (`tweaks/tandem/puppet.tweak`). Whether V's contexts resolve on such a
    body, and in whose voice, needs ears; `tools/game.sh cmd presence vo
NAME` plays any context on every puppet to find out. The likely fix,
    if silent, is V's own voice tag on the puppet records by body.
- A status effect's sounds are data: `StatusEffect_Record.SFX(out
[StatusEffectFX_Record])`, each with `Name()` and `ShouldReapply()`
  (`:18233`, `:203977`); the game plays them with `GameObject.PlaySound(
this, sfx.Name())` when the effect is applied and stops them when it is
  removed (`GameObject.StartStatusEffectSFX` / `StopStatusEffectSFX`,
  `:12274`, `:12303`). So the sounds of an effect can be played on another
  entity without applying the effect. [2.5-untested]

#### What makes each sound of a V

<!-- prettier-ignore -->
| Sound | Where it comes from in the game | Lever for a puppet | Tag |
| --- | --- | --- | --- |
| Footsteps | Animation: a clip's `animAnimEvent_FootPlant` raises `entFootPlantedEvent {customAction: CName, footSide: animEventSide}` on the entity (`RTTI`, `SDK`, `CW`); the footstep system (`gameFootstepSystem`, `audioFootstepsMetadata`) picks the sound from the surface, the footwear and the speed. No script | Queue `entFootPlantedEvent` on the puppet (constructible through `CW`) | [2.5-untested] [to-hear] |
| …seen by scripts as | `AudioEvent`s on the entity: `MinotaurMechComponent.OnAudioEvent` reads `enm_mech_minotaur_loco_fs_heavy` (`:292585`), the exoskeleton `lcm_npc_exo_*` (`:294097`) | `@addMethod(NPCPuppet) cb OnAudioEvent` tells whether a puppet's own clips step audibly | [2.5-untested] |
| Footsteps off / on | `GameObject.PlaySoundEvent(player, n"disableFootsteps" / n"enableFootsteps")` (`:44277`) | A kill switch if the puppet's own and ours ever double | [2.5-untested] |
| Jump | Animation only (`PushAnimationEvent(n"Jump")`, `:557420`); double, charged and hover jumps post `lcm_player_double_jump` (`:557507`, `:557584`, `:557740`) and the effect `charged_jump` | A foot plant; `lcm_player_double_jump` on the puppet | [to-hear] |
| Landing | Voice `regularLanding`; hard: effect `landing_hard` + voice `hardLanding`; very hard: `landing_very_hard` + `veryhardLanding`; death: `landing_death` (`:281021-281058`, `:558026`) | Two foot plants, the voice, the effect by name | [to-hear] [to-see] |
| Dash, slide | `lcm_dash` + effect `dash` (`:553664`), `lcm_dash_katana` (`:555501`); the end of a slide `lcm_fs_additional_slide_stop` (`:553426`); a plain dodge posts nothing | The same events on the puppet | [to-hear] |
| Climb, vault | Voices `climbStart` (`:529542`), `Vault` (`:556460`) | The voice | [to-hear] |
| Shot | [native]: `WeaponObject.TriggerWeaponEffects(weapon, gamedataFxAction, opt blackboard)` (`:54864`) and `AI_ShootAt` (`:54056`) are natives; an NPC's shot also pushes the anim event `Shoot` to owner and weapon (`:173344`). No script names a shot sound | `TriggerWeaponEffects(Shoot / SilencedShoot)` + `PushEventToReplicate(weapon, n"Shoot")`; the real shot of §4 for the bullet | [to-hear] |
| Automatic fire | `weapon.SetupBurstFireSound(n)` once per burst (`:54044`, `:172952`); the loop ends with `TriggerWeaponEffects(ExitShoot)` (`AIWeapon.OnStopShooting`, `:173118`) | `ExitShoot` 0.3 s after a puppet's last shot | [to-hear] |
| Reload | `TriggerWeaponEffects(EnterReload / ExitReload)` and the anim event `Reload` on the weapon (`:438283-438315`); no audio name in scripts | The same | [to-hear] |
| Melee swing | `weapon.AI_PlayMeleeAttackSound(isQuickMelee)` (native, `:54054`); V's effort is the voice `meleeAttack` | Both | [to-hear] |
| Melee impact | `TriggerWeaponEffects(weapon, MeleeHit, blackboard)` in the weapon's hit handler (`:55308`); blocks `MeleeBlock` (`:528203`); per-material impact audio is [native] (`gameaudioeventsHitEvent`) | `MeleeHit` on the puppet's weapon when its player's swing landed (`PlayerPuppet.OnMeleeHitEvent`, `:45746`, is the local hook) | [to-hear] |
| Draw | [native]: `AudioNotifyItemEquippedEvent {itemName}` (`:316373`) is never built in scripts; the engine sends it when an item enters a slot | Nothing to add if `AddItemToSlot` on the puppet triggers it | [to-hear] |
| Holster | `AudioNotifyItemUnequippedEvent {itemName = record.EntityName()}` queued on the owner (`:59820`) | The same event on the puppet | [2.5-untested] [to-hear] |
| Sandevistan, Kerenzikov | No audio is posted from scripts: the status effects `BaseStatusEffect.SandevistanPlayerBuff` (`:494085`) and `KerenzikovPlayerBuff` (`:525574`) carry their `SFX` records | Their `SFX` names played on the puppet (§1) | [2.5-untested] [to-hear] |
| Mantis blades, arms | Items like any weapon: equip is the engine's notification, swings `AI_PlayMeleeAttackSound`; only relic-perk charges are script-posted (`w_cyb_mantis_spy_perk_charged`, `:55179`…) | Held + Shot as for any weapon | [to-hear] |
| Pain | `PlayerPuppet.OnHitSounds`: voice `onPlayerHit` and `w_feedback_player_damage` (the hit's own 2D feedback) (`:42952`) | The voice only | [to-hear] |
| Flashlight | None: vanilla V has only debug hooks for components its entity does not have (`OnTogglePlayerFlashlightEvent`, `:43071`, behind `!IsFinal()`). No weapon light exists | Nothing to sync | [2.5-untested] |

#### Hit reactions

- The chain: `NPCPuppet.OnHitAnimation` (`:128385`) → `HitReactionRequest`
  → `HitReactionComponent.EvaluateHit` (`:184601`) → `GetReactionType`
  (`:186654`) → `StoreHitData` fills `m_animHitReaction`
  (`AnimFeature_HitReactionsData`, `:187899`: `hitDirection`,
  `hitIntensity`, `hitType`, `hitBodyPart`, `npcMovementSpeed`,
  `npcMovementDirection`, `stance`, `animVariation`, `hitSource` as Int32;
  `useInitialRotation`, `hitDirectionWs: Vector4`, `angleToAttack`,
  `initialRotationDuration`). [2.5-untested]
- `EvaluateHit` counts every hit it takes first (`IncrementHitCountData`,
  `GetHitCountDataArrayCurrent()`, `:185039`); an NPC mounted in a vehicle
  or grappled then gets a twitch (`StoreHitData`,
  `SendTwitchDataToAnimationGraph`) and returns without stamping
  `m_previousHitTime` (`GetLastHitTimeStamp()` unchanged, `:184642`).
  Seen on a seated puppet in soak-host, 2026-12-05 (tandem's
  `hit shown by twitch` fallback, fixed). [2.5-untested]
- **Only a twitch is the component's own**:
  `SendTwitchDataToAnimationGraph()` (`:187759`) applies the feature under
  `n"hit"` and pushes the event `n"hit"`. Every other reaction is the
  **AI's**: `SendDataToAIBehavior` only stores a stim name; the behaviour
  tree runs a task (`AIHitReactionTask`, `:459454`, with `Impact`,
  `Stagger`, `Knockdown`, `Pain`, `Guardbreak` subclasses) whose
  `SendDataToAnimationGraph` (`:459725`) launches the native animation
  action `ActionHitReactionScriptProxy` (`Stop()`, `Setup(data, opt
fastForward)`, `Launch()`; the component's
  `GetHitReactionProxyAction()`, `:184012`) and applies the feature; block
  and parry are the feature plus the events `PlayBlock` / `PlayParry`.
  **A brain-off proxy therefore plays no reaction beyond a twitch.**
- Death: `OnDeath` → the tree's `AIDeathReactionsTask` (`:457921`):
  `PlayHitReactionAction` (`:458028`, the same action with `hitType` 7) or
  `TurnOnRagdoll` (`:458007`). `NPCPuppet.Kill` (`:125843`) only zeroes
  health: **a brain-off proxy that is killed plays no death animation**
  (this was the open "hit reactions and ragdolls" of NPC animation).
- Enums: `animHitReactionType` (`:565`) None 0, Twitch 1, Impact 2,
  Stagger 3, Pain 4, Knockdown 5, Ragdoll 6, Death 7, Block 8, GuardBreak
  9, Parry 10, Bump 11; `EAIHitDirection` Left 0, Back 1, Right 2, Front 3;
  `EAIHitIntensity` Light 0, Medium 1, Heavy 2, Explosion 3;
  `EAIHitBodyPart` Head 1 … RightLeg 6; `EAIHitSource` Ranged 0,
  MeleeSharp 1, MeleeBlunt 2, QuickMelee 3; `stance` 0 standing, 1
  crouching.
- Ragdoll: `QueueEvent(CreateForceRagdollEvent(reason))` (`:188095`), an
  impulse 0.1 s later with `CreateRagdollApplyImpulseEvent(position,
impulse, radius)` (`:188128`), `CreateDisableRagdollEvent` (`:216196`);
  the state arrives as `NPCPuppet.OnRagdollEnabledEvent` /
  `OnRagdollDisabledEvent` (`:127397`, `:128004`), `IsRagdolling()`
  (`:128184`). The component gives `GetOverridenHitDirection()` and
  `GetRagdollImpulse()` (`:184074`, `:184088`).
- The action extracts motion (`HitReactionStopMotionExtraction`,
  `:376696`): on a proxy the entity is moved by tandem's controller, so the
  open point is whether the two fight for a frame. [to-see]
- Whether `Launch()` plays with the AI component off cannot be read from
  scripts. [to-see] (`tools/game.sh cmd presence react TYPE` plays any
  reaction on every proxy.)
- V itself: `PlayerPuppet.OnHitAnimation` (`:42755`) pushes
  `AnimFeature_PlayerHitReactionData` under `HitReactionData` and the event
  `Hit` (a camera shake and a first-person flinch); staggers and
  knockdowns are status effects driving its state machine (`Knockdown`,
  `Felled` in `LocomotionDetailed`). What V's body does is in its pose
  stream; a V has no hit reaction component (so no wounds: Outcomes.reds
  keeps a puppet's limbs).

#### Bullets: tracer, impact, decal

- No script draws a tracer, an impact or a decal. An NPC's shot is one
  native call, `weapon.AI_ShootAt(targetPositionProvider, targetObject,
instigator, ammoCost, projectileParams, projectilesPerShot, charge, opt
maxSpread, opt muzzleOffset)` (`:54056`), after
  `AIWeapon.SetAttackBasedOnTimeDilation(owner, weapon, opt attack)`
  (`:173366`) picks the weapon's NPC attack; the ray, the tracer
  (`gameEffectPostAction_BulletTrace`), the impact and its decal
  (`gameEffectExecutor_BulletImpact`) and their sounds belong to the
  attack's game effect. Which bullets carry a tracer is not in scripts
  (stats `WeaponVFX_TracerFxScale`, `WeaponVFX_DecalFxScale`). [native]
- Pieces exist to do it by hand (`WeaponItem_Record.FxPackage()`:
  `NPC_vfx_hitscan_trail()`, per-material `Vfx_impact_*()` with
  `Impact_decal()`; `FxSystem.SpawnEffect(FxResource, WorldTransform)`,
  `FxInstance.UpdateTargetPosition`), but decals have no spawn function and
  the material under the impact would have to be traced. Not used.
- No attack flag makes a bullet "visual only". `hitFlag.DealNoDamage` (16)
  still runs the pipeline; `DisableVFX` (4) is never read by scripts.
- **So a remote shot's bullet is a real NPC shot from the body's weapon at
  the point the shooter's game says it ended**, with no ammunition, the Vs
  present ignored by its collision (`gameprojectileWeaponParams.
AddObjectToIgnoreCollisionWith`), and its hits dropped where every hit
  enters (`DamageSystem.ProcessPipeline`): the shooter's game decided what
  it hit. Shots.reds fires a host NPC's shot at a guest's own V the same
  way, there to decide the hit. [2.5-untested] [to-see]
- A native struct local is not cleared by the script VM
  (`gameprojectileWeaponParams`, `:173689`): set every field the shot
  reads (`targetPosition`, `smartGunSpreadOnHitPlane`, `charge`,
  `smartGunAccuracy`, `smartGunIsProjectileGuided`, `hitPlaneOffset`,
  `shootingOffset`, `ignoreWeaponOwnerCollision`, `range`,
  `ignoreMountedVehicleCollision`).
- Where the local V's shot ended: `TargetingSystem.GetLookAtPosition(
instigator, opt withLOS, opt ignoreTransparent) -> Vector4` and
  `GetLookAtObject` (`:108386`, `:108382`), the game's own crosshair
  query. Zero when nothing is there. [2.5-untested]

#### HUD

- Vanilla HUD bars are bound through the `.inkhud`: scripts rarely name
  their `.inkwidget`. The companion bar is the Flathead's only
  (`CompanionHealthBarGameController`, `:441305`); the boss bar
  (`BossHealthBarGameController`, `:190914`) shows a name and
  `NameplateBarLogicController.SetNameplateBarProgress(value / 100)`. The
  cut multiplayer's player list (`gameuiPlayerListGameController`,
  `:438964`) and HUD root (`CpoHudRootGameController`, `:438343`) point at
  `multi\gameplay\gui\widgets\…` resources that are assumed not to ship.
- A script-built widget on the HUD: `GameInstance.GetInkSystem().GetLayer(
n"inkHUDLayer").GetVirtualWindow()` (`CW`: `inkSystem`,
  `inkLayerWrapper`) and `widget.Reparent(window)`. The HUD's space is
  3840 × 2160 whatever the screen. A widget covering it must never be
  interactive. [2.5-untested]
- The native look from script: font
  `base\gameplay\gui\fonts\raj\raj.inkfontfamily` (`SetFontFamily`,
  `SetFontStyle(n"Medium" | n"Regular" | n"Semi-Bold")`), colours through
  `SetStyle(r"base\gameplay\gui\common\main_colors.inkstyle")` +
  `BindProperty(n"tintColor", n"MainColors.Red" | n"MainColors.Blue" …)`
  (names seen in scripts: Red, Blue, PanelRed, PanelDarkRed, SupBlue,
  MildRed, ActiveBlue, Purple, Grey, DarkRed, ActiveYellow, ActiveRed,
  ActiveGreen). No arrow or skull atlas part is named in scripts, Codeware
  or the modding docs: the arrow is drawn from two `inkRectangle`s.
- Projected widgets are methods of `inkProjectedHUDGameController`
  (`RegisterScreenProjection`, `:266527`), protected: a system cannot
  register one. The vanilla nameplate shows one entity, the one aimed at
  (`UI_NPCNextToTheCrosshair.NameplateData`), within a range, never all
  the nearby ones: an always-on nameplate is our own widget.
- The engine's screen projection, from the 2.50 scripts
  (`~/.cache/tandem/ref/gamescripts/game/final.reds`, lines of that
  file) [2.5-untested]:
  - `inkProjectedHUDGameController` (`:259213`): protected natives
    `RegisterScreenProjection(inkScreenProjectionData) ->
ref<inkScreenProjection>`, `UnregisterScreenProjection`,
    `SetShouldNotifyProjections(Bool)`, `EnableSleeping(Bool)`, `WakeUp()`;
    public `ApplyProjectionMarginOnWidget(widget, margin)`. An
    `@addMethod` on a subclass reaches the protected ones.
  - `inkScreenProjectionData` (`:317811`): `entity`, `slotComponentName`,
    `slotName`, `slotFallbackName`, `staticWorldPosition`,
    `fixedWorldOffset`, `userData`, `adjustWithDistance`,
    `extraOffsetAtMaxDistance`. No distance culling field in 2.50.
  - `inkScreenProjection` (`:317957`): read-only `distanceToCamera`,
    `previousPosition`, `currentPosition`, `uvPosition`;
    `RegisterListener(object, functionName)` (any `IScriptable`; the
    function takes the projection), `IsInScreen()`, `SetEntity`,
    `ResetEntity`, `SetSlotName`, `SetStaticWorldPosition`,
    `SetFixedWorldOffset`, `SetEnabled`.
  - The engine computes a place, script puts the widget there: every
    vanilla user sets its widget's margin to `currentPosition` in its
    handler (`sampleScreenProjectionLogicController`, `:536877`;
    `NarrativePlateGameController`, `:445931`), the widget a child of the
    controller's root; `ChattersGameController` reads its root's
    `GetSize()` as the screen in the same units (`:418355`).
    `uvPosition` is -1..1 across the screen, +1 right and top, beyond
    when off it (the photo mode light indicator clamps it, `:360492`).
  - Two ways to hear: the controller's `cb func OnScreenProjectionUpdate(
gameuiScreenProjectionsData)` with all of them (`data`), or one
    listener per projection. `DamageDigitsGameController` (`:341270`) is
    the only one on the second: `SetShouldNotifyProjections(false)`,
    `EnableSleeping(true)`, `WakeUp()` at each batch of hits, each digit's
    logic controller `RegisterListener(this, n"OnScreenProjectionUpdate")`
    and `SetEnabled(true)` while it shows. `NpcNameplateGameController`
    (`:414918`) reads `projections.data[0..3]` by index and sleeps too;
    the chatter and subtitle controllers cast each `GetUserData()` to
    their own line controller.
  - Slots: the vanilla nameplate reads `UI_Slots` / `UI_Interaction`
    (`fixedWorldOffset` Z 1.18 with `adjustWithDistance`, 0.22 up close,
    `:414842`), devices `Nameplate`; damage digits `roleMappin`; a
    target without the slot still gets its digits (devices, cars), so a
    missing slot does not fail the projection. A hit that does not stick
    to its target is `ResetEntity()` + `SetStaticWorldPosition(point)`.
  - Ours (`PartyHud.reds`): carried by `DamageDigitsGameController`, one
    listener per projection. Unknown until run: that this controller is
    on the HUD layer at all times and its root shown outside a fight;
    that its root's space is the projection's (3840 x 2160); whether it
    falls asleep while a projection of ours is enabled; whether a
    listener is told every frame or on a change; `IsInScreen` behind the
    camera; that a puppet's body has `roleMappin`. `test query
nameplate` and the `hud: nameplates placed by …` line answer each.
- The camera for our own projection: `CameraSystem.
GetActiveCameraWorldTransform(out Transform)`, `GetActiveCameraForward()`,
  `GetActiveCameraRight()`, `GetActiveCameraFOV()` (`:174219-174229`);
  `ProjectPoint(Vector4) -> Vector4` (`:174233`) has no script caller, so
  its convention is unknown. `GetActiveCameraFOV` is the **vertical**
  angle: vanilla's scope sway falls back to 0.89 rad for it (`:443995`),
  51°, the height of the settings' 80° wide 16:9 frame; read as
  horizontal, a partner 4 m ahead was never in view (its feet below a
  15° half height, its head off a 25° half width) while plainly on
  screen (hud-linked, 2026-11-21). `tools/game.sh cmd presence hud
camera` logs the engine's projection next to both readings, `presence
hud fov v` (the default) or `fov h` switches. [inferred]
- A puppet just spawned stands at the world's origin until it is put in
  place (the HUD read it 2100 m away at the test field for one tick):
  the remote position until then. [seen]
- The engine's own frustum test: `IsInCameraFrustum(object, height,
radius)` (`:174237`; vanilla `2.0, 0.75` for a body, `:130122`). Not
  used (our projection decides). [2.5-untested]
- Hiding: photo mode `GameInstance.GetPhotoModeSystem(game).
IsPhotoModeActive()` (`:53351`) and the blackboard
  `PhotoMode.IsActive` (`:248383`); cinematics the player state machine's
  `SceneTier` (GameplayTier 1..5, `:3104`; 3 and up take the controls);
  menus `UI_System.IsInMenu` (`:247977`); braindances `Braindance.IsActive`
  (`:48378`). Whether the HUD layer is hidden whole in photo mode is not
  in scripts (no HUD controller listens to it): hidden explicitly.
  [2.5-untested]
- A blackboard listener fires while a menu pauses the world; a
  `DelaySystem` tick does not. The menu flag of Presence is sent from the
  listener.
- V's health for display: `StatPoolsSystem.GetStatPoolValue(id,
gamedataStatPoolType.Health, true)` is a percentage 0..100 (`:83547`,
  as the boss bar divides it by 100, `:190946`).

#### A world label's distance is written by the engine each frame

`QuestMappinController`'s native frame update (it ends at `0x1430A09EB`)
calls the bodies of `UpdateDistanceText` (`0x1430A09F0`) and
`UpdateDisplayName` (`0x1430A0FC0`) itself, outside the script's
`OnUpdate`, while the root is shown and its opacity is over a floor. The
first returns at once on an empty `distanceText` reference (`+0x2E0`), and
rewrites the text only when the rounded distance (`+0x2C0`) changed.
`RequestForcedUpdate` sets a byte (`+0xE2`) and nothing else; who reads it
was not found. [2.51-offline]

### 13.93 Swimming's effects and sounds, a projectile put on a path (2026-11-20, read in final.reds, not run)

**Swimming.** V's swimming is a state machine of its own
(`LocomotionSwimming*`, PSM `Swimming`: 0 none, 1 surface, 2 diving, 3
climbing out; `PlayerState::flags` carries it). What each state plays, all
on V's entity (`final.reds:N`):

<!-- prettier-ignore -->
| Moment | What the scripts start | Tag |
| --- | --- | --- |
| on the surface (`SwimmingSurfaceEvents.OnEnter` / `OnExit`) | effect `swimming_surface`, started and stopped (`:524022`, `:524033`); status effect `BaseStatusEffect.WaterCollision` | [2.5-untested] |
| a stroke on the surface | effect `swimming_surface_stroke` every `timeBetweenSurfaceSwimmingStroke` while swimming forward (`:523953`); fast: `swimming_surface_stroke_fast` every `timeBetweenSwimmingStroke` (`:526468`) | [2.5-untested] |
| going under (`SwimmingTransitionEvents.OnEnter`) | sound `hold_breath` (a `SoundPlayEvent` on V, `:245499`), effect `swimming_enter_dive`, a rumble (`:527582`) | [2.5-untested] |
| under (`SwimmingDivingEvents`) | effect `swimming_diving`, started and stopped (`:528133`, `:528148`); strokes `swimming_diving_stroke` every `timeBetweenDivingStroke` (`:528114`), fast `swimming_diving_stroke_fast` (`:528639`) | [2.5-untested] |
| back up (`SwimmingSurfaceEvents.OnEnterFromDiving`) | sound `surface_from_dive` (`:524001`) | [2.5-untested] |
| leaving the water (`LocomotionSwimmingEvents.ExitCleanup`) | both loop effects stopped (`:522159`) | [2.5-untested] |

- The stroke intervals are TweakDB parameters of the states (script
  default 1.0 s each): not readable outside the state machine. tandem
  strokes once a second while the puppet moves, every 0.6 s above 3.2 m/s
  (`presence::Observer`): by eye against the pose. [to-hear]
- No script names a splash for V entering water: it is in the effects, or
  native. A body in water has script-named world sounds: an NPC's ragdoll
  plays `w_melee_water_medium_splash` for its torso and `w_bul_hit_water`
  for a limb (`NPCPuppet.OnRagdollBodyPartWaterImpactEvent`, `:128235`),
  `gmp_ragdoll_floor_splash` (`:127710`); a grenade `w_bul_hit_water_heavy`
  (`:175829`).
- **Open** [to-hear] [to-see]: the effects are named on V's own entity
  (`player_*_fpp.ent`); whether the puppet's body
  (`player_*_tpp_cutscene.ent`) carries them, and whether they hold the
  swimming sounds, is not in scripts. tandem plays both layers, the
  effects and the NPC splashes (`presence swim both|fx|sound` picks one).

**A projectile on a path.** `ProjectileComponent` (`:177321`):
`ClearTrajectories()`, `AddParabolic(ParabolicTrajectoryParams)`,
`AddLinear`, `AddFollowCurve`, `SetDesiredTransform(Transform)`,
`SetOnCollisionAction`, `SetEnergyLossFactor` (a grenade's bounciness, set
once in `OnProjectileInitialize`, `:175625`).
`ParabolicTrajectoryParams.GetAccelVelParabolicParams(accel, vel, opt
zVelocityClamp)` has a speed and no direction: the direction is the
projectile's orientation (`DropToFloor` falls with 0.0001, `:177051`).
`SetDesiredTransform` is how a homing miss turns a round before its next
trajectory (`:538565`). So a grenade copy is put on the real one's path by:
`ClearTrajectories`, a teleport to the point facing the velocity,
`SetDesiredTransform` of the same, `AddParabolic` with the grenade's gravity
(`DeliveryMethod().AccelerationZ()`) and the speed. Whether the trajectory
starts from the desired transform or from where the entity was that frame
is not in scripts. [2.5-untested] [to-see] A grenade's bounces arrive as
`BaseGrenade.OnCollision(gameprojectileHitEvent)` (`:175816`), a per-entity
callback: hooked to queue only (`TandemPointKind.ThrowBounce`, the place
and the engine time), said on the tick. Its `hitInstances` hold
`position` (the contact), `projectilePosition`, `velocity` (at impact),
`traceResult.normal` (`gameprojectileHitInstance`, `:177664`); its user is
`GetUser()` (`m_user`). A rolling grenade's collisions come every frame
_(inferred: the landed-on-ground branch and the impact-sound cooldown of
0.2 s)_. [2.5-untested]

### 13.97 An item taken from a slot still spawning it is destroyed (2026-11-21, decompiled, not run)

The transaction system's attachment slot (0x90 bytes; `FUN_1401be0f0`
finds it by slot id) holds the item's entity at +0x08 and the item it is
spawning at +0x18 (an `ItemID`). `AddItemToSlot` sets +0x18 when it asks
for the spawn (`FUN_14089b6f0`) and two callbacks of the spawn follow:
the first puts the new entity at +0x08 and leaves +0x18 set
(`FUN_1402e655c`, through `0x141324774`), the second clears +0x18
(`0x141326824`, when `FUN_1407545a4` says the spawn is done). Between them
`GetItemInSlot` (native `0x1401ad894`, which reads +0x08 only) already
returns the entity, and `IsSlotSpawningItem(obj, slot, item)` (native
`0x142175c70`: +0x18 valid and equal to `item`) is still true.
`RemoveItemFromSlot(obj, slot, shouldDestroyEntity)` (native
`0x14063cec4`, then `FUN_140602614`) destroys the entity when
`shouldDestroyEntity` **or** +0x18 is set: in that window, `false` does not
keep it. An item launched the frame it appears in a slot (a grenade the AI's
way, `AISubActionThrowItem.ThrowItem`, final.reds:440036) is destroyed
there, its launch with it: tandem waits for `IsSlotSpawningItem` false
(`TandemThrows.LaunchGrenade`). Vanilla's own give-and-throw
(`GrenadeChangedCallback`, final.reds:303338) waits for
`OnItemEquippedVisual` before `RemoveItemFromSlot(…, false)`.
[2.5-untested]

- `RemoveItemFromSlot`'s native reads `shouldDestroyEntity` into a buffer
  that starts at 1 (`0x14063cec4`): left out, it is true _(inferred)_.

### 13.133 Tracers, ricochets, a charge's glow, an NPC's guided round (2026-11-21, read in final.reds, not run)

- **A trail by hand.** `WeaponItem_Record.FxPackage()` (`:18405`) is a
  `WeaponFxPackage_Record` (`:236645`) whose `NPC_vfx_hitscan_trail()` (and
  `_thermal`, `_electric`, `_chemical`) and `Vfx_hitscan_trail_ricochet()`
  are `ResRef`s. An `FxResource` takes one through Codeware's field
  (`FxResource.effect`, `ResourceAsyncRef.SetPath`); `FxSystem.SpawnEffect(
resource, WorldTransform)` (`:111944`) and `FxInstance.UpdateTargetPosition`
  (`:111961`) place it. Whether those trails stretch to their target
  position or fly along their orientation is not in scripts. An effect has
  no collision: nothing is hit. [2.5-untested] [to-see]
- **A ricochet tells scripts only its hit.** A bounced bullet's hit carries
  `AttackData.GetNumRicochetBounces() > 0` (`:52513`, read by
  `DamageSystem.ProcessRicochet`, `:86287`); no event names the bounce point
  or a bounce that hit nothing (the hitscan's `gameEffectExecutor_Ricochet`,
  `:525264`, only outlines its target). The first bounce is where the
  crosshair's ray ended (13.35, Bullets). [2.5-untested]
- **The player's charge** is its weapon blackboard's `Weapon.ChargeStep`
  (`WeaponDataDef`, `:173674`, a `gamedataChargeStep` variant): `ChargeEvents`
  sets Charging, `ChargeReadyEvents` Charged, `ChargeMaxEvents` Overcharging,
  `DischargeEvents` Discharging (`:554387`-`:554752`), every other ranged
  state Idle (`OnEnterNonChargeState`, `:287713`). The 2.50 bundle has no
  `PlayerStateMachineDef.Weapon`, though the dump shows one (scc: member not
  found). How charged: `WeaponObject.GetWeaponChargeNormalized` (`:54483`).
  [2.5-untested]
- **The glow** is the weapon's own `charge` effect, started with a
  `worldEffectBlackboard` whose `chargeValue` follows the pool
  (`WeaponObject.OnUpdateWeaponCharge`, `:55087`); never stopped there, it
  fades with the value. An NPC's charge adds `TriggerWeaponEffects(
EnterCharge)`, `charging_tpp`, `AI_PlayChargeStartedSound`
  (`AIWeapon.StartCharging`, `:172812`), and at its end `charging_tpp`
  killed, the `charged` loop broken, `discharge_tpp` when it was not full
  (`OnStopShooting`, `:173113`). [2.5-untested] [to-see]
- **An NPC's guided round**: `AIWeapon.Fire` with `shouldTrackTarget`
  (`:173148`) aims at `GetBestComponentOnTargetObject(…, Shooting)` (a
  player's `GetPrimaryTargetingComponent()` instead: the best found none on
  our V, `npcs-shoot-guest-smart` 2026-11-21) and sets
  `smartGunAccuracy` 1, `smartGunIsProjectileGuided`, `trackedTargetComponent`;
  a round the time between hits says misses ignores the target's collision.
  `shouldTrackTarget` is the AI's (`ShouldTrackTarget`, `:450386`): a smart
  weapon locked on (`IsTargetLocked`) and not jammed, or a missile rain.
  [2.5-untested]

### 13.161 Where a ragdoll keeps its bones (2026-11-28, live RTTI of 2.50, final.reds, tried on instances a and c)

- The ragdoll lives in the animation graph and in its own component: two
  graph nodes, `animAnimNode_RagdollControl` (size 0xe8: `blendInDuration`
  +0x58, `blendOutDuration` +0x5c, `inputPoseNode` +0x60, the animation it
  blends the physics with) and `animAnimNode_RagdollPose` (0x48, no
  properties); and `entRagdollComponent` (0x220, `isEnabled` +0x8b; an
  NPC gets it by `RequestComponent(n"RagdollComponent",
n"entRagdollComponent")`, `final.reds:106800`). [2.5-verified] (RTTI)
- The cut multiplayer replicated a ragdoll as its bodies' transforms:
  `entRagdollComponentReplicatedState : netIComponentState` (0x38:
  `transforms: array:Transform` +0x20, `isSleeping: Bool` +0x30). That is
  the engine's own way to put one game's ragdoll on another's copy: apply
  that state to the copy's component. Its apply is the component's vtable
  slot 53 (§13.162). [2.5-verified] (RTTI, Ghidra, in game)
- Script events on the entity: `RagdollRequestCollectAnimPoseEvent` (the
  ragdoll's bodies take the animated pose: `DropEvents.OnEnter`,
  `final.reds:535890`, a carried body put down), `RagdollPutToSleepEvent`,
  `CreateForceRagdollEvent`, `CreateDisableRagdollEvent`,
  `CreateRagdollApplyImpulseEvent`. [2.5-verified] (final.reds)
- Tried on a guest's copies of three killed and thrown gangers (#124):
  neither a teleport of the entity nor tandem's pose write at the root
  graph's commit (252 writes in 2 s), nor `CreateDisableRagdollEvent`, nor
  `RagdollRequestCollectAnimPoseEvent` 0.3 s after the write began then
  `RagdollPutToSleepEvent` moved or posed a ragdolled copy: each stayed
  where and as its own fall left it (0.7–1.1 m from the owner's, heads the
  other way; screenshot pairs). So the write at the commit is not the
  pose the ragdoll collects, and a dead copy's entity takes no teleport.
  [2.5-verified] (in game)
- Next: the replicated state (above), or the ragdoll's bodies through the
  physics system; or write the pose before the graph's ragdoll nodes (the
  `RagdollControl` node's input) rather than at the commit. Done: the
  replicated state's apply (§13.162). [2.5-verified]

### 13.162 A ragdoll's replicated state: its read and its apply (2026-11-28, Ghidra of 2.50, in game on instances a and c)

- `entRagdollComponent`'s vtable (`0x14305b1e8`, 69 slots) overrides
  slots 52 and 53, empty in `entIComponent`: they are the cut
  multiplayer's write and apply of `entRagdollComponentReplicatedState`.
  The component keeps its state at +0x58 and its physics ragdoll's id at
  +0x1F4. [2.5-verified] (Ghidra, in game)
  - Slot 52 (hash 317854601, `0x142992dcc`): fills the state's
    `transforms` from physics (hash 1828463752: (out array, id)) and
    `isSleeping` from the physics object (+0x345 when its type byte +0x34
    is 0x0C, a ragdoll).
  - Slot 53 (hash 352523151, `0x142992d84`): calls physics hash 646325763
    with (id, {first, end} of the transforms, sleeping): when the count is
    the ragdoll's body count (hash 1627852665), every body is set to its
    transform (world space), and at rest its linear and angular velocities
    are zeroed; it returns false on another count.
  - The read (hash 1828463752) looks the object up (hash 1570510966, the
    call at +0x19) and reads its cached bodies (+0x1B0, count +0x1BC;
    positions as fixed-point integers × `0x1437b97dc`'s scale, then a
    quaternion): it dereferences the object without a check when it is no
    ragdoll, so a caller checks type 0x0C first.
- In game (`tools/scenarios/pair-corpse-pose.sh`, three gangers killed and thrown
  on the host, `engine/ragdoll.cpp`): a Tyger Claw's ragdoll has a fixed
  body count, the same on both games; the owner's settled bodies, set on
  the guest's ragdolled copy with that apply, put each copy's bodies within
  0.01 and 0.03 m of the owner's (read back from the copy's ragdoll), its
  pose the owner's; a body still sliding when read lay 0.46 m off (sent
  again since when it slides on). The entity's teleport is not needed (it
  follows the ragdoll). [2.5-verified] (in game)
- 2.51 (exe 3.0.88.65183): slot 53 (hash 352523151, `0x1417a17f0`, the
  vtable `0x144699d48`'s slot as the hash's, no jump stub) has the set
  inlined; hash 646325763 is gone. It reads only the component's +0x58
  (the state: `transforms` entries +0x20, size +0x2C, stride 0x20;
  `isSleeping` +0x30) and +0x1F4 (the id), compares the count with the
  proxy's actor count (the object's vtable +0x48) and sets nothing,
  silently, on another; no return value. `engine/ragdoll.cpp` calls slot
  53 on a stand-in holding those two fields, after reading the ragdoll's
  body count itself. The read (hash 1828463752, `0x1406eec60`) calls the
  lookup (hash 1570510966, `0x1406b3e80`) at +0x17, its type check at
  +0x1C; +0x1B0/+0x1BC and type 0x0C unchanged. [2.51-offline] (capstone
  of both exes)
- A dismembered copy has fewer bodies: every corpse sent in the logs had
  22 (37 reads, 14 runs: gangers, police, bosses) and 25 copies were laid,
  but pair-arms' partner (round 15, `anya-t3`
  `.cache/scenarios/pair-arms-133144-on-a`, an `NpcWound` in its traffic
  table) had a ganger's copy of 20 against its owner's 22 (who cut what:
  §13.431). The body-part enum
  (`physicsRagdollBodyPartE`: upper, lower and palm of each arm, upper,
  lower and foot of each leg, head, body) and a rig's ragdoll description
  (`animRig.ragdollDesc`: each body's part and parent body) make a lower
  limb's cut two bodies. Over the 16 ganger reads, a body's position in
  another's frame holds within 0.4 to 2.5 cm across poses for about 25
  pairs (a joint's parent and child, coincident bodies) and scatters for
  the rest. [2.5-verified] for the counts and the pairs; which bodies the
  cut takes, and that the rest keep their order [inferred]

### 13.203 When a forced ragdoll gets its physics body (2026-12-05, Ghidra of 2.50, instance c read live with tools/re, b29 to b32 logs; the fix not run yet)

- A ragdoll request (`entRagdollActivationRequestEvent`; `Forced` is 2,
  `Animated` 1, `Default` 0) sets `entRagdollComponent` +0x1d8 and its type
  +0x1b0. A job over the ragdoll manager's components (`0x140287850`) sets
  +0x1db and, for types 1 and 2, calls the creation (`0x14052a15c`); type 0
  first passes a test (`0x140529bf0`) or is dropped. [2.5-verified] (Ghidra)
- The creation runs only when the component is on (+0x8b), the manager's
  pose for it has bones (+0x16c), both cached pose buffers have entries
  (DynArrays +0xd8 and +0xe8, 0x20 bytes a bone, sizes +0xe4, +0xf4) and no
  ragdoll is active (+0x1d9). It then makes the physics ragdoll from that
  pose, stores its id at +0x1f4 and sets +0x1d9; it clears no request when a
  condition fails: the request waits. [2.5-verified] (Ghidra)
- The per-frame update (`0x140286edc`) copies the animation's output pose
  into the component only while +0x1db is set or +0x1d0 > 0; +0x1d0 is a 5 s
  timer set (`0x140b7cde8`) for a body within 50 m (positions in units of
  2⁻¹⁷ m) and inside the camera's view cone (cos 0.96 near, 0.99 at 25 m),
  when the entity's visibility byte allows it (`0x140325ca8`). So a ragdoll
  needs a pose the animation system made: a body it does not animate (off
  screen, far) keeps its request pending and +0x1f4 at 0 (read from the
  code, not watched on one body). [2.5-untested] Live on instance c (2026-12-05): of 62 ragdoll components, one
  had its pose buffers filled (71 bones), the others none (empty arrays,
  id 0xFFFFFFFF). [2.5-verified] (tools/re)
- In the logs (b29 to b32): of 24 bodies made to ragdoll with "none of its 1
  ragdoll component(s) has a physics body", 5 had one a second later and 19
  never did in 10 s, at 4 to 94 m from V, two of them in workspots (one
  played a workspot death, `stlh_death`). [2.5-verified] (logs)
- The engine's lever for an unseen body: the animation system's forced
  visibility (`AnimationSystem.SetForcedVisible`, through
  `AnimationSystemForcedVisibilityManager` and a
  `ToggleVisibilityInAnimSystemRequest` by entity id and source name, as
  vanilla's distraction devices and pinged NPCs); and a body leaves its
  workspot first (`StopNpcInWorkspot`, as vanilla before a grapple).
  `TandemCorpses.Ragdoll` does both before `CreateForceRagdollEvent`, asked
  again each second, and lets the visibility go once the body is read or
  given up, a copy's once laid twice and measured. [2.5-untested] First run
  (corpse-rest, instance c 2026-12-05): copies laid 1 s after the request;
  with the visibility let go right after that first lay, the next lay 1 s
  later never took (its reason not logged then). [2.5-verified] (logs)
  Second run (instance a, 2026-12-05), the visibility held: 1 s after the
  first lay the copy's ragdoll id named a physics object that is no ragdoll
  any more, `IsRagdolling` false, 93.5 m from V: the engine ended the laid
  ragdoll (why: open; what pose the body keeps after: not looked at).
  [2.5-verified] (logs)
- The light crowd's bodies never get one even made to ragdoll
  (`regions.md`, "Corpses"): still the `corpse pose` fallback.
  [2.5-untested]
- With the forced visibility held, one body still never got one: soak-host
  (2.51, instance a, 2026-12-22), a crowd NPC (record `D49C9BFC:15`, its
  name not in our table) shot dead in its death animation (`stlh_death`),
  14 m from V, made to ragdoll each second for 10 s: no physics body,
  `IsRagdolling` false, its component on, no `DisableRagdoll` effect, no
  workspot. Another crowd NPC killed into a ragdoll the same minute was
  read at once. Why: open. [2.5-verified] (logs)
  Again on soak-guest (instance c, 2026-12-22), the same record, 20 m from
  V, killed by another game's device on its pools only (no hit event):
  it told no reaction at all (no death task's death, no ragdoll enabled),
  never got a physics body in 10 s; two crowd NPCs of other records killed
  by hits there ragdolled at their death (told) and were read.
  [2.5-verified] (logs)

### 13.564 Why a far body never ragdolls again, and why a laid one never slept (2026-12-27, capstone of the 2.51 exe 3.0.88.65183, pair-corpse-far's and pair-corpse-pose's logs of 2bbf702a0)

- **`entRagdollComponent`'s event handlers** (registered by its type,
  `0x14179FEA0`): the activation request (`0x1417A28A0`) and the animated one
  (`0x1417A2930`) return at once while +0x1D9 (active) is set and +0x1DF is
  not; the disable event (`0x1417A2910`) ends the ragdoll when active;
  `RagdollRequestCollectAnimPoseEvent` sets +0x1DB; the impulse; two that write
  one byte. [2.51-offline]
- **A far body**: its component said it ragdolls (script `IsRagdolling`, set by
  the enabled event), the id at +0x1F4 named no live object (ids carry a
  generation: `0x1406A3BD0`), and ten asks at 40 m did nothing (npc 124,
  17:32:54 to 17:33:04). So the physics was freed under a component still
  active, and every ask dropped. Who frees it, and from what distance on: not
  read. [2.51-tested] the state, [2.51-offline] the drop
- **Off and on**: the component's toggle handler (vtable slot 60,
  `0x1417A0C60`) ends an active ragdoll (`0x1417A36B0`, hash 2251559066):
  +0x1D8, +0x1D9 cleared, the pose buffers emptied, the physics proxy of
  +0x1F4 released if its id is still live, the disabled event queued. It touches
  no other component: cloth, hit shapes, cuts and loot are not in it. The
  scripts' `OnRagdollDisabledEvent` clears the ragdoll's instigator and gives
  the body its standing collision back, for a dead one too (undone in our
  wrap). [2.51-offline]
- **`RagdollPutToSleepEvent` does nothing**: its class (`0x144FC8898`) is
  referenced by its own registration alone; no component, and no script,
  handles it. [2.51-offline]
- **The engine's own sleep** (`0x1417A39B0`, hash 1160449814, called by the
  ragdoll manager's job, never by an event): a write batch on the proxy, code
  0x0D with one byte 1 for each actor, committed; then +0x1DC. The applier's
  code 0x0D (`0x1406F17E5`): `isSleeping`, else `putToSleep` (1), or `wakeUp`
  (0). It is what `entPhysicalBodyInterface.SetIsSleeping` writes. [2.51-offline]
- **Slot 53 wakes what it lays**: its pose write (code 3) is a `setGlobalPose`
  with autowake (its last byte 0), its velocity writes (4, 5) autowake too. So a
  laid copy was awake, whatever `isSleeping` said, and slid on in contact with
  the next body (109: 0.37 m a second after each lay, 0.70 m at the end).
  [2.51-offline] the wake, [2.51-tested] the slide
- Used: `WriteRagdoll` writes code 0x0D for each actor after slot 53;
  `TandemCorpses.Restart`. [2.51-tested] both (`pair-corpse-pose`, `pair-corpse-far`,
  2026-12-27): a laid copy stays, and wakes to a shove (0.06 m, as an unlaid
  body) and a blast (0.49 m); a body started anew was read 1 s later, 80 m off.

### 13.315 An NPC's blood pool (2026-12-11, read in final.reds of 2.51, not run)

- The pool under a dead NPC is no decal call: `AIDeathReactionsTask`'s
  activation (`final.reds (2.51)`:462262) calls `SpawnBloodPuddle` (462384) for a
  human whose `ScriptedPuppet.ShouldSpawnBloodPuddle()` is true (a quest
  turns it off with `ScriptedPuppet.SetBloodPuddleSettings(puppet, false)`,
  23304), unless it sits in a vehicle: a `BloodPuddleEvent`
  (`m_slotName` `Chest`, `cyberBlood` from the visual tag `CyberTorso`)
  delayed 3 s on the puppet. [2.5-untested]
- `ScriptedPuppet.OnBloodPuddleEvent` (23320) runs once a body
  (`m_bloodPuddleSpawned`): the effect `npcBloodPuddle` (`blood`, or
  `cyber` when more cyber limbs than flesh were cut) at the slot's place
  as the event is handled (the entity's place without the slot), aimed
  down, range 1.5 m. So the pool lies under the chest where the body is
  then, and a body moved after keeps it where it was. [2.5-untested]
- A brain-off proxy runs no death task (§13.35, "Hit reactions"), so it
  gets no pool of its own; the event queued on it by hand spreads one, its
  own handler's (`regions.md`, "Corpses": once the copy is laid).
  [2.5-untested] [to-see]

### 13.464 Which sounds have a place (2026-12-24, `eventsmetadata.json` of 2.51)

- `base\sound\event\eventsmetadata.json` (`audio_1_general.archive`; a cooked
  `audioAudioEventArray`) lists 23,634 events with their durations and, for
  12,946, a `maxAttenuation` in metres. Read as: with one, the event is heard
  from its emitter; without, flat. [2.51-static] for the list,
  [to-hear] for the reading.
- No `ui_*` event a mark uses has one (`ui_menu_map_pin_created`,
  `ui_jingle_chip_malfunction`, `ui_hacking_access_granted`). The quickhacks'
  have 50 m: `quickhack_ping` (3.5 to 3.7 s), `quickhack_reboot_optics` (1.2
  s), `quickhack_memory_wipe` (1.3 s); `dev_surveillance_camera_detect` 30 m
  (0.8 s). [2.51-static]

### 13.529 The glow in people's eyes: four effects everyone has, and who wears which (2026-12-27, the 2.51 archives and TweakDB read; not run)

- **On every body**: the component `fx_npc_base` (`entEffectSpawnerComponent`) of
  both of V's cutscene templates has `eye_glow_blue`, `eye_glow_gold`,
  `eye_glow_red` and `eye_glow_purple`
  (`base\fx\characters\common\eyes\eye_glow_*.effect`), placed at the slots
  `EyeLeft` and `EyeRight` (the man's bones: `l_J_eye_pupil_JNT`,
  `r_J_eye_pupil_JNT`). V's own `eye_glow` (`eye_glow_v.effect`) names a file no
  archive read has. [2.51-offline]
- **Each** is 1.5 s with a loop from 0.5 to 1.0 s: it stays until its loop is
  ended, then plays its last half second. Meshes on the iris and the pupil
  (emitters `eye_scan_circuits`, `eye_scan_digital_noise`, `eye_pupil_glow`), the
  same in each colour. [2.51-offline]
- **On a holocall, V**: `q307_03a_friends_holocall.scene` starts `eye_glow_gold`
  on V's third-person body, the man's and the woman's (`tpp_male_v`,
  `tpp_female_v`). [2.51-offline] Placide's in `q110_04_netrunners_den.scene`,
  on the call's screen and in the room, are blue. [2.51-offline]
- **Hacking**: a netrunner's quickhack actions (TweakDB: `animFeature`
  `QuickHacking` or `CoverQuickHacking`, cooldowns `HackCyberware`,
  `HackLocomotion`) have `eye_glow_red` among their loop's sub-actions, for as
  long as they last. [2.51-offline] Some melee attacks start it too.
- **Blue** is the most used: 170 of the 5,822 scenes read outside those on calls
  and netrunners, 55 for gold, 10 red, 8 purple (the dolls of Clouds). A doorman's
  for 2 s (`sts_cct_dtn_02_bouncer_main_door.scene`), receptionists', guards',
  vendors'. That it means a look or a transfer: read from who wears it, no script
  says so. [unverified]
- Scenes end it with `Break` (it fades) or `Kill` (at once). [2.51-offline]
- No workspot or animation about phones or netrunners names one. [2.51-offline]

### 13.665 Johnny's appearing glitch and the game's teleport glitches: which of V's bodies have which, their length and sound (2027-01-02, the cached 2.51 archives: entity packages, `.effect` files, scenes counted; not run)

- **On V's third-person body** (`player_wa_tpp_cutscene.ent`,
  `player_ma_tpp_cutscene.ent`, the puppets'): the component `fx_npc_base` has
  `johnny_appear_glitch`
  (`base\\fx\\characters\\main_npc\\johnny_silverhand\\johnny_silverhand_appear_glitch.effect`),
  the one the game's scenes play on Johnny's own body
  (`mq016_01_freezer.scene`, `q103_12_tunnel_ambush.scene`: a loop broken
  after 1.8 to 2 s; `mq000_03_secret_room.scene`: not ended).
  Its file is not in the cache: length and look unread. The same bodies have
  `teleport` (`ch_cyberspace_teleport_medium.effect`, unread too). [2.51-offline]
- **Not on it**: `johnny_teleport_start` and `johnny_teleport_end`, names of
  Johnny's template. Their files
  (`…\\johnny_silverhand\\johnny_teleport_start.effect`, `_end.effect`) hold one
  camera-facing particle of 1 by 1.5 m (`screen_glitch.mt`, strength 1 to
  0.2 in the first third, then to 0) and a sound: start 0.17 s,
  `vfx_johny_teleprot_start`; end 0.06 s, `vfx_johny_teleprot_stop`.
  Nothing in them needs a body: `FxSystem.SpawnEffect` by path.
  [2.51-offline; the look unseen]
- **On V's first-person body** (`player_wa_fpp.ent`, `player_ma_fpp.ent`,
  component `FX_Glitches`): `fast_travel_glitch` (1.32 s: the HUD's glitch
  parameter, 0.76 at 0.04 s, low to 0.4 s, 1 from 0.55 s, 0 at 0.82 s, a second
  bump to 1.08 s; sound `vfx_fast_travel_glitch_01`), `fast_travel_glitch_long`
  (2 s), `time_skip_glitch` (3 s), `cyberspace_teleport` (1.55 s of data mosh
  and magenta). `fast_travel_glitch` is what scenes and quests play on V over a cut:
  more than 800 of their nodes, a dozen of them stopping it early. [2.51-offline]
- `johnny_sickness_teleport` (component `fx_player`) is on V's first-person body,
  some 150 uses, in the sickness's and Johnny's scenes; its file is unread.
  [2.51-offline]

### 13.643 What silences every voice and effect at once, and how a queued line plays (2027-01-01, the 2.51 exe read with Ghidra, `init.bnk` of `audio_2_soundbanks.archive` parsed; not heard)

- **The sound bank's mutes.** Wwise's buses `vo` and `sfx` (the ambience,
  the vehicles and the UI under `sfx`) both go to -108 dB in the states
  `st_loading_screen` = `st_loading_screen_on`, `st_bink`'s (a full-screen
  video) and one group's whose name is not known (3681847189). Music is not
  under them. `st_pause` = `st_pause_game_paused` takes `sfx` to -30 dB,
  `st_menu` = `st_menu_on` both to about -20. [2.51-offline]
- **Who sets them.** The event `ST_Loading_Screen_On_Set_State` as a loading
  screen starts (`0x1436ecedc`); `ST_Loading_Screen_Off_Set_State` when the
  loading state asks its screen to go (`0x1436edb50`), **not when the screen
  is already gone by then**, and when the last of the audio's pause sources
  (`SystemMenuPause`, `GameSession`, `UI_System_Pause_Callback`) lets go
  (`0x1409f79e0`, with `ui_menu_unmute`, `sys_sfx_and_vo_unpause`,
  `st_pause`, `st_menu`). That a hidden travel of ours leaves it on is
  [unverified]. [2.51-offline]
- **`CameraComponent.Activate(_, true)`** (`0x141c24590`) moves the listener to
  the active camera (the audio system's vtable +0x1d0) and sets
  `ST_Camera_View` = `Active`, a surveillance feed's mix: on the buses a
  low-pass of 47 on the ambience alone. `SetBDCameraListenerOverride` moves
  the listener the same way without that state. `AudioSystem.State` sets a
  state by name (`0x141def510`). [2.51-offline]
- **A line queued on a body**: its `gameaudioSoundComponent` takes the event
  (`0x1420da370`), looks the recording up by string id and gender
  (`0x1409d3a10`: 1 the first, any other value the second, so an NPC's line
  left at 0 plays: its two paths are one file) and posts `vo_matrix`, in the
  world, or `vo_2d_V`, in the head, for `isPlayer`. The playback speed is
  not read there. V's third-person templates have the component. The end of
  the sound sends the body `gameaudioeventsDialogLineEnd` (`0x1420d9beb`).
  [2.51-offline]
