# Prompts on a player and on a partner's vendor

`scripts/tandem/Prompts.reds`, `tweaks/tandem/prompts.tweak`. Built
2026-11-22; "[F] Trade" seen on a stand-in body on instance b the same
day (`prompts-game`, `prompts-revive`); "To see" below is what is left.
Engine facts: engine-knowledge §13.153.

## What it is

"Trade" and "Revive" on another player's puppet, and "Trade" on the proxy
of a vendor a partner's game runs, are the game's own interactions: a
choice on the body's interaction component, pressed with the game's
interaction key. The game then decides what our scripts decided before:
range, that our V looks at the body, line of sight, no prompt from a seat,
which prompt wins when a door or a container is nearer, the key as the
player bound it, the prompt on the body.

Who may be offered what stays with each feature: `Revive.reds` (a downed
player, our V able), `Trade.reds` (`Free`: trade on, no combat, scene tier,
on foot, no trade open; the partner up and in our world), `Vendors.reds`
(`Nearest`, `Decide`, `VendorPrompts`). Each calls `TandemPrompts.OfferOn`
every tick its rules hold. `true`: the game shows it, the key comes back
through `TakePress`. `false`: the feature draws the prompt itself, as
before (an `InteractionChoiceHubData` written into the `UIInteractions`
blackboard, the key from its own input listener).

## The carrier

| What        | Which                                                                                                                                                                                                                            | Why                                                                                                                                                                                                                                                                                                                                           |
| ----------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| component   | the body's own `Interaction` (`gameinteractionsComponent`), the one `ScriptedPuppet` resolves in `OnTakeControl` and vanilla sets an NPC's Talk, Loot and Grapple on                                                             | an NPC proxy has it (a real NPC template; `Takedowns.reds` already switches its layers); `ScriptedPuppet.EnableInteraction` and the choice event's handler are the puppet class's own                                                                                                                                                         |
| on V's body | V's `player_*_tpp_cutscene.ent` is not known to have one: `Body.reds` (`MakeInteractive`) keeps the template's own, else clones the donor's (Panam's, Kerry's) into the body being built, beside the senses and the hit mesh     | the same graft, the same event; the stand-in bodies are whole NPC templates                                                                                                                                                                                                                                                                   |
| layer       | `ReturnTalk` when the body's interaction descriptor has it, else `GenericTalk` (`TandemPrompts.LayerOf`)                                                                                                                         | a talk layer: vanilla pushes there only the record's actions, and ours have none (`puppet.tweak` removes `GenericInteraction.Talk` and `.ReturnTalk`). `GenericTalk` is the crowd talk's: it blinks off and on every ~2 s. Never `Grapple` or a takedown layer: any choice on those starts a takedown (`ProcessSyncedAnimationPuppetActions`) |
| choice      | `InteractionComponent.SetChoices([choice], layer)` in a wrap of `ScriptedPuppet.OnInteractionActivated`, after vanilla's handler; `choiceMetaData.tweakDBName` one of `Interactions.TandemRevive`, `TandemTrade`, `TandemVendor` | the game's prompt is built from the choices a layer holds as it activates; `InteractionComponent.SetSingleChoice(choice, n"GenericTalk")` never showed. Each record is the door's `Interactions.Open` (a press of `Choice1`) renamed, its caption a key of `Text.reds` (`LocKey#Tandem-Trade-Prompt`…): the prompt shows the record's caption |
| key         | `InteractionChoiceEvent` on the body: a wrap of `ScriptedPuppet.OnInteractionUsed` reads it and hands a `TandemPromptPress` to the delay system; `TandemPrompts.OnPress` on its call, the feature's `TakePress` on the next tick | the hook may run on a job thread: it reads and enqueues                                                                                                                                                                                                                                                                                       |

Rejected: a scripted `PuppetAction` in the record's `objectActions`
(vanilla's way for Talk; needs an action class, prereqs and a record per
action for no gain: the layer's rules are the same); a wrap of
`ScriptedPuppetPS.PushChoicesToInteractionComponent` to add ours to
vanilla's (a persistent state's method, run from script tasks: state read
across threads).

Vanilla resets the layer's choices when it activates
(`OnInteractionActivated` → `DetermineInteractionState`) and after any
press (`OnInteractionUsed`). The tick writes on the body what its
activation handler puts on the layer (`tandemPromptKind`,
`tandemPromptLayer`, fields of `ScriptedPuppet`); the handler (a wrap that
reads those and calls the body's own component, as vanilla's does) sets
ours after vanilla's push. A new kind on a body (Trade, then Revive) and a
press turn the layer off for a tick and on again, so that it activates anew
with the choice.

On a player's puppet the NPC layers are switched off (`Grapple`, the
takedown and finisher layers, `Loot`, `GenericTalk`, `ReturnTalk`): a
grafted component brings them all. Each puppet is met within a second of
its body existing, offered a prompt or not (`TandemPrompts.Sweep`), and
its layers are switched off again every 5 s (vanilla turns the takedown
layers back on when an NPC gets up, `ScriptedPuppet.OnResurrected`); not
with `native_prompts = off`, which touches nothing. Our layer is on only
while a prompt is offered.

A lead, not used: `PlayerPuppet.OnIncapacitated` turns on a layer named
`Revive` (the cut multiplayer's), so V's own templates may carry an
interaction component with that layer; `prompts layer Revive` tries our
choices on it.

## One body, two ways

Each body goes one way, said once in the log, and back to drawn prompts by
itself when the game's interaction does not prove to work on it.

| Line                                                                                                                                                          | When                                                                                                            |
| ------------------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------- |
| `prompts: the game's own interactions, layer ReturnTalk, choices …` / `prompts: drawn by us, none is the game's own interaction (WHY)`                        | a session's start: the switch, the three records and their key                                                  |
| `body: female body has an Interaction component of its own` / `given Character.TandemDonorWa's Interaction component` / `no Interaction component …`          | a puppet's body is built                                                                                        |
| `prompts: NAME (a player's puppet, entity X): the game's own interaction (…), not yet seen working` / `: drawn prompts (WHY)`                                 | the first prompt offered on a body                                                                              |
| `prompts: trade offered on NAME through the game's interaction`                                                                                               | an offer starts or changes kind                                                                                 |
| `prompts: NAME: its layer is active for our V (…)`                                                                                                            | the first activation: the game's scanner sees the body                                                          |
| `prompts: trade shown on NAME by the game (hub ID: 'LocKey#… Trade' key Choice1 hold false)`                                                                  | the game's own prompt holds our choice (read from `UIInteractions.InteractionChoiceHub`, which the game writes) |
| `prompts: trade pressed on NAME: the game's choice event (BUTTON_PRESSED, layer ReturnTalk)`, then once `prompts: NAME: the game's own interaction works (…)` | the key                                                                                                         |
| `prompts: NAME (entity X): back to drawn prompts: WHY`                                                                                                        | the fallback                                                                                                    |
| `prompts: NAME: our trade choice is set and the game shows …`                                                                                                 | another prompt comes first, or the body is not looked at: the game's call, no fallback                          |

The fallbacks (`TandemPrompts.Carry`, `Tick`):

- tandem.ini `native_prompts = off` (no graft either), `prompts off`, or a
  record of ours missing: every body drawn.
- No `Interaction` component on the body.
- The layer never activated with our V on foot within 1.3 m, its view
  within 20° of the body, for 2 s (the layer on for 2 s).
- Never yet shown on that body: it is the game's interaction look-at
  target (`InteractionManager.IsInteractionLookAtTarget`), its layer active
  for 1.5 s, and the game's prompt holds something else (not a prompt we
  draw).
- Never yet shown on that body: the layer is active, our choice set, and
  no prompt at all for 3 s with our V in front of the body.
- The key went down (our input listener) on a prompt of the game holding
  our choice and no choice event came within 0.5 s: the press is taken by
  hand, then drawn.
- Revive only: a choice event came and our listener never saw the key (a
  hold could not be followed to its release).

The three judgments of a layer (never activated, the look-at target, no
prompt) wait while a conversation holds our V (`TandemPrompts.Talking`: a
dialogue's choices on screen, or a scene at tier 2 and up), their clocks
starting again after it: no layer of a vendor's proxy ever activated then
(research `story.md` §13.153).

## Each prompt

- **Trade**: on every player here who is up, on by default (with
  `trade = off`, refused); `TakePress` asks (`TandemTradeTable.Ask`). The
  drawn one keeps its rules (2 m, 70° each side, on foot), and is never
  drawn on a downed body either: there it would cover the game's Revive
  and take its key.
- **Revive** comes before Trade on one body. On a downed player lying in
  the open; one **in a seat keeps the drawn prompt** and its rules (the
  door we face, the car stopped, `KeepFromCar`): the look-at would be the
  car's. The record's key is a hold (`action = "Choice1_Hold"`, the
  game's `inputContexts.xml`: `InteractionActions`, a 0.3 s hold of
  `Choice1`), so the prompt reads "[Hold F] Revive" with the game's own
  hold ring (2026-11-27, not yet run in game). Its choice event
  (`BUTTON_HOLD_COMPLETE`) starts the 10 s revive with the key still
  down; the release is the input listener's (`Revive.reds` `OnAction`,
  which tells `TandemPrompts.KeyIs`). A tap asks nothing: the "no choice
  event within 0.5 s" fallback takes a Revive press only while the key
  is still held.
- **Vendor**: on the proxy the scan found (`Nearest`: in reach, in front;
  `VendorPrompts`), offered every tick between scans; `TakePress` opens
  (`TandemVendors.Open`, which says why a shop stays shut). None, the
  game's or ours, while a conversation holds our V (`vendors::Prompts`,
  `vendors::Talks`): its choices own the key, and a vendor's own
  dialogue carries its shop (Viktor's on a guest, pair-listen-guest). A
  scene may hold our V at tier 2 and offer it nothing, for as long as it
  stays: beside the host Viktor's dialogue is the host's, and a quest's scene
  waits there with its options closed to a guest (`vendor-guest` and three
  two-game runs, 2026-12-27: no way into his shop). So the prompt is held
  back 10 s and no more where the shop's own talk was not started for our V
  (`ShopTalkWithheld`) and no choice came, else 55 s after the last choice or
  the scene's begin (the shops' own dialogues have up to 42 s of lines before
  the first choice, 52 between two): the drawn one then (not run in game).

## Tests

- `tools/game.sh cmd prompts`: every body, the game's prompt now and the
  dialogue hubs;
  `prompts off | on` (all drawn | the game's again, bodies adopted again);
  `prompts face [N]` (our V turned to player N's puppet, or put 1.2 m in
  front of it); `prompts layer NAME` (our choices on another layer, bodies
  adopted again); `prompts press` (a choice event queued on the body that
  carries a choice: the way from the event to the feature, no key).
- `cmd test query prompt [player N | npc N]` = `game|drawn STATE layer
on|off active B shown B choice KIND activations N shows N presses N`
  (STATE: unproven, activated, shown, pressed, drawn).
- Scenarios: `prompts-game` (active, shown, drawn after `prompts off`, the
  game's again, the event asks the trade), `prompts-revive` (Revive before
  Trade on a downed player, the event starts the hold), `prompts-drawn`
  (`native_prompts = off`); `vendor-guest` takes either prompt, or, with
  Viktor's own dialogue holding our V, none and his hub's shop choice (the
  key opens his screen). `trade-peer`,
  `phone-trade`, `revive-game` drive by command and do not ask which way.
- The thread probe is the first statement of `TandemPromptPress.Call`:
  `threads: hook Prompts.TandemPromptPress.Call ran beside the script tick`
  would say the delay system calls it beside our tick (it changes
  `TandemPrompts`).

## To see, in this order

1. A join with a real V body (not a stand-in; `prompts-drawn` covers `native_prompts=off`): the `body:` line (own,
   grafted or none), the layer said by `prompts: NAME (a player's puppet
…): the game's own interaction (…, layer L)`: whether V's own
   `player_*_tpp_cutscene.ent` component has `ReturnTalk` (§13.153).
2. By hand: the key on the prompt (`prompts: trade pressed … the game's
choice event`, and no `back to drawn prompts`); no prompt from behind a
   wall, facing away, from a seat; a door's or a container's prompt beside
   the player.
3. By hand on a body lying down: looking down at it shows "Revive";
   holding F fills the bar, letting go stops it (`revive: stopped reviving
NAME (released)`).
4. No grapple, takedown or loot prompt on a player's puppet (crouched
   behind it, on a downed one, with `trade = off` too); no "Talk" on one.
5. `vendor-guest` with the default: "Trade" on the proxy (vanilla's own
   `ReturnTalk` choice replaced in the same event), the shop opening on the
   key, where no conversation holds our V.
6. Revive's hold ("[Hold F]", its ring filling in 0.3 s, then the 10 s
   bar): `prompts: revive pressed … (BUTTON_HOLD_COMPLETE, …)`; a tap
   neither starts it nor falls back to drawn prompts.
