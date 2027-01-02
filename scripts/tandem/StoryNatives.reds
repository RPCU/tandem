// The story's natives (plugin/src/story_natives.cpp). Keep the two in sync:
// tools/check-natives.py checks them with Natives.reds.

// The host's view of its cutscene, for a guest to show (on false: none).
public native struct TandemSceneView {
  native let on: Bool;
  native let x: Float;
  native let y: Float;
  native let z: Float;
  native let i: Float;
  native let j: Float;
  native let k: Float;
  native let r: Float;
  native let fov: Float;
}

// Guest: where to set a held prop's root component for the host's grip (on
// false: no grip said) and how far it sits from it now, metres (-1: not at
// the hand).
public native struct TandemSceneGrip {
  native let on: Bool;
  native let off: Float;
  native let x: Float;
  native let y: Float;
  native let z: Float;
  native let i: Float;
  native let j: Float;
  native let k: Float;
  native let r: Float;
}

// Guest: the host's scene's fade to draw over the picture now (on false:
// none), its colour 0 to 1.
public native struct TandemSceneLook {
  native let on: Bool;
  native let fade: Float;
  native let red: Float;
  native let green: Float;
  native let blue: Float;
}

// A prop the host's scene set down that nobody holds (on false: none now):
// its template (TandemStory.PathOf), appearance and transform.
public native struct TandemScenePlace {
  native let on: Bool;
  native let entity: Uint64;
  native let appearance: CName;
  native let x: Float;
  native let y: Float;
  native let z: Float;
  native let i: Float;
  native let j: Float;
  native let k: Float;
  native let r: Float;
}

// One activity pin to set (docs/architecture/story.md, "Open-world
// activities"): its marker (journal path hash) to `phase`
// (gamedataMappinPhase); `track`: the player's track given back after.
public native struct TandemActivityStep {
  native let marker: Uint32;
  native let phase: Int32;
  native let track: Bool;
}

// The host's pin on an entity of its tracked objective (HostPins): the
// objective's and its phase's path hashes, the NPC it is on (0: another
// entity), the pin's gamedataMappinVariant, where it is on the host's game.
public native struct TandemQuestPin {
  native let objective: Uint32;
  native let phase: Uint32;
  native let npc: Uint32;
  native let variant: Int32;
  native let x: Float;
  native let y: Float;
  native let z: Float;
}

// One running pin of the host's world (Dogtown's airdrop, a car
// delivery): its marker (journal path hash) and where it stands.
public native struct TandemActivityAt {
  native let marker: Uint32;
  native let x: Float;
  native let y: Float;
  native let z: Float;
}

// A story quest done in co-op (CarryDone): its journal hash, its host's
// name as the ledger keeps it (CarryHostName), seen to its end.
public native struct TandemCarryDone {
  native let quest: Uint32;
  native let host: Uint32;
  native let completed: Bool;
}

// A new V's opening watch after a tick (OpeningStep): its verdict (0 it
// goes on, 1 it let our V go, 2 no sign of it in 30 s, 3 past 10 min: the
// arrival given up) and the watch's state to keep.
public native struct TandemOpeningStep {
  native let verdict: Int32;
  native let held: Bool;
  native let freeSince: Float;
  native let longPast: Bool;
}

public native struct TandemStoryEvent {
  // 1 in the session (player: us, hash: the host), 2 session ended,
  // 3 player joined, 4 player left;
  // 10 journal snapshot begins (index: entries), 11 journal entry (hash,
  // state, flags 1: notify, extra 1: part of a snapshot), 12 snapshot ends;
  // 14 tracked (hash; 0 none);
  // 20 the host's call (contact, state: phase, index: mode, extra: visuals,
  // flags: 1 rejectable 2 avatar 4 player calling 8 player triggered
  // 16 rejected, player: who answered);
  // 21 (host) a guest's phone action (player, index: 1 answer 2 reject
  // 3 dial, contact), 22 (host) a guest's text reply (player, hash);
  // 30 a dialogue line (line, index: type, flags: 1 hide 2 persistent,
  // duration, player: a V speaking, npc, name, text);
  // 31 the host's choice hub (extra: hub id, flags: 1 phone lock, index:
  // options, duration: timed seconds, x: the share of them run, name:
  // title; no options: closed),
  // 32 one option (extra: hub, index, flags: type bits, text);
  // 33 a cursor (player, extra: hub, index, state: 0 hover 1 suggest 2 picked);
  // 40 a player's story state (player, state: tier, flags: 1 braindance
  // 2 replacer 4 in a call);
  // 41 a quest reward for our V (reward, hash: its quest);
  // 43 a vehicle the host's quest gave while we took part (reward: the
  // vehicle record, hash: its quest);
  // 42 a story effect on the host's V (reward: the status effect, flags 1:
  // on, 0: gone);
  // 44 the host's story restrictions changed (player: the host, index: how
  // many; the set itself: TandemStory.RestrictHostSet);
  // 45 the host's world prefabs changed (player: the host, index: how many;
  // made true in our world by TandemStory.PrefabsTick);
  // 46 a player's story gates (player, flags: 1 the Watson lockdown lifted,
  // 2 Dogtown open, 4 its V in Watson, 8 in Dogtown);
  // 47 the host's open-world activities done changed (player: the host,
  // index: how many; shown on our pins by TandemStory.ActivitiesSteps);
  // 48 the host passed a point of no return (player: the host; told once);
  // 49 the host's objectives changed (player: the host, index: counters,
  // extra: pins; read by HostCounter and HostPins);
  // scene replay (a guest; docs/architecture/scene-replay.md):
  // 50 the host's scene begins (line: the scene, hash: its play, state: the
  // host's tier, flags: 1 skipping 2 held 8 staged, duration: seconds it has
  // played), 51 it changed (the same), 52 it is over (flags 4: interrupted);
  // 53 an NPC acts in it (npc, flags: 1 a ghost, Johnny; 2 not shown now;
  // 4 its body is streamed), 54 it no longer does (npc);
  // 55 a voiced line begins (line, npc or player: the speaker, duration:
  // seconds into it, index: its length in ms, flags: 2 holocall 4 a bark,
  // hash: its play), 56 it stops (line, npc, player);
  // 57 an actor holds a prop (hash: the prop's number, reward: the item,
  // npc or player: who holds it, flags: 2 in its left hand), 58 the prop is
  // gone (hash); 62 a prop nobody holds is set down, or moved (hash: its
  // number; where: TandemStory.ScenePlaceOf), 63 it is gone (hash);
  // 64 a held prop's grip was said (hash: the prop's number; where:
  // TandemStory.SceneGripLocal); 65 the scene entered a section (line: its
  // name, duration: seconds since), 66 a fade began (state: 1 out, 2 in,
  // duration: its seconds; what to draw: TandemStory.SceneLookNow);
  // listen in (any game; docs/architecture/scene-replay.md §14), player:
  // the conversation's owner: 70 its conversation begins (line: the scene,
  // hash: its play, flags: 2 held 8 staged), 71 it changed, 72 it is over;
  // 73 an NPC of it (npc, flags: 4 its body is streamed), 74 no longer;
  // 75 a line (line, npc: its speaker, flags 8: the owner's V speaks, 16:
  // its silent pick of its hub, read, never voiced,
  // state: its scnDialogLineType, duration: seconds into it, index: its
  // length in ms, name, text: its subtitle), 76 it stops (line, npc);
  // quest interactions (docs/architecture/story.md, "Quest interactions"):
  // 60 (host) a guest's question (player, hash: its number, entity: the
  // object (placed: the same id in every game), choice, detail, layer, flags: 1 its checks passed
  // 2 it casts there 4 loot, x y z: where its V stood), 61 (guest) the
  // host's verdict on ours (hash: its number, state: 1 performed 2 host
  // only 3 local 4 taken 5 too far 6 missing 7 busy, entity, choice, detail)
  native let kind: Int32;
  native let player: Uint32;
  native let hash: Uint32;
  native let state: Int32;
  native let flags: Int32;
  native let index: Int32;
  native let extra: Int32;
  native let contact: CName;
  native let line: Uint64;
  native let duration: Float;
  native let npc: Uint32;
  native let reward: TweakDBID;
  native let name: String;
  native let text: String;
  native let entity: EntityID;
  native let choice: CName;
  native let detail: Uint64;
  native let layer: CName;
  native let x: Float;
  native let y: Float;
  native let z: Float;
}

public native class TandemStory extends IScriptable {
  public static native func StoryOn() -> Bool;
  public static native func FreezeAvailable() -> Bool;
  public static native func Freeze(on: Bool) -> Bool;
  // The trip home: the freeze off, its held signals dropped, never given
  // back (our own save loads next). How many.
  public static native func FreezeDrop() -> Int32;
  public static native func Frozen() -> Bool;
  public static native func FreezeHeld() -> Uint32;
  public static native func FreezeLost() -> Bool;
  public static native func FreezeReport() -> String;
  // (test) A scene started outside its quest (story scene play …,
  // SceneTest.reds; tandem.ini scene_test = on). Each answers a log line.
  public static native func ScenePlay(path: String, entry: String, again: Bool) -> String;
  public static native func SceneStop() -> String;
  public static native func SceneInfo(path: String) -> String;
  public static native func SceneCast(on: Bool) -> String;
  public static native func SceneHand(entity: Uint64) -> String;
  // The entities bound to scene actors since the last play (EntityID hashes).
  public static native func SceneCastEntities() -> array<Uint64>;
  public static native func Grouped(grouped: Bool) -> Void;
  public static native func IsGrouped() -> Bool;
  public static native func QuestTrace(on: Bool) -> Void;
  public static native func TakeEvents() -> array<TandemStoryEvent>;
  public static native func You() -> Uint32;
  public static native func HostId() -> Uint32;
  public static native func SendJournal(snapshot: Bool, hashes: array<Uint32>, states: array<Int32>, notify: array<Bool>) -> Void;
  public static native func SendTracked(hash: Uint32) -> Void;
  public static native func SendCall(contact: CName, phase: Int32, mode: Int32, visuals: Int32, flags: Int32, answeredBy: Uint32) -> Void;
  public static native func SendPhoneAction(action: Int32, contact: CName) -> Void;
  public static native func SendReply(entry: Uint32) -> Void;
  public static native func SendLine(line: Uint64, type: Int32, flags: Int32, duration: Float, speakerPlayer: Uint32, speakerName: String, text: String) -> Void;
  public static native func SendHub(hub: Int32, flags: Int32, title: String, texts: array<String>, types: array<Int32>, timed: Float, progress: Float) -> Void;
  public static native func SendCursor(hub: Int32, index: Int32, kind: Int32) -> Void;
  public static native func SendState(tier: Int32, flags: Int32) -> Void;
  public static native func QuestMoved(questHash: Uint32, x: Float, y: Float, z: Float) -> Void;
  public static native func Reward(reward: TweakDBID, x: Float, y: Float, z: Float) -> Int32;
  // Host: a vehicle came into our garage: the guests that took part are told
  // (event 43 there: reward: the vehicle record, hash: its quest).
  public static native func VehicleUnlocked(vehicle: TweakDBID, x: Float, y: Float, z: Float) -> Int32;
  // tandem.ini vehicle_rewards = keep.
  public static native func VehicleRewardsKept() -> Bool;
  // The ledger of what our V earned in co-op: the save's words in, the
  // words to save out; a vehicle earned (true the first time), kept.
  public static native func CarryLoad(words: array<Uint64>);
  public static native func CarryWords() -> array<Uint64>;
  public static native func CarryVehicle(vehicle: TweakDBID, questHash: Uint32, owned: Bool) -> Bool;
  public static native func CarryVehicleKept(vehicle: TweakDBID);
  public static native func CarryVehicles() -> array<TweakDBID>;
  public static native func CarryVehicleIsKept(vehicle: TweakDBID) -> Bool;
  // Guest: a step of the host's quest with us (kind: gameJournalQuestType;
  // own: our own state of it, gameJournalEntryState), its end, a reward (0
  // pay, 1 paid already, 2 we did that quest alone), our own story's reward
  // (false: co-op paid it), "done with NAME", a line for the logs.
  public static native func CarryQuest(questHash: Uint32, kind: Int32, own: Int32, host: String);
  public static native func CarryCompleted(questHash: Uint32);
  public static native func CarryPay(questHash: Uint32, reward: TweakDBID) -> Int32;
  public static native func CarryOwnPays(questHash: Uint32, reward: TweakDBID) -> Bool;
  // The co-op menu's "done in co-op" list (carry::DoneInCoop: the story
  // quests, finished first), its size, a host's name the ledger keeps (""
  // not known).
  public static native func CarryDone() -> array<TandemCarryDone>;
  public static native func CarryDoneCount() -> Int32;
  public static native func CarryHostName(host: Uint32) -> String;
  public static native func CarryWith(questHash: Uint32, host: String) -> Bool;
  public static native func CarryReport() -> String;
  // Our own content done apart in a session, and made to stand at home
  // (OwnContent.reds; core/owncontent.hpp): the activity pins our own game
  // just completed; a journal change that is our own gig done; the reward
  // and journal hooks' queue (any thread); the journal changes queued; a
  // reward the host's game sent us (not our world's); our content done; its
  // rewards matched (how many noted); the session over; the ledger's own
  // content (state bits: 1 noted, 2 gig, 4 quest done, 8 stands at home),
  // it stands now, the content a reward was paid for, one piece's step at
  // home (0 wait, 1 stands, 2 make it stand), whether a reward is held back
  // at home; the catalogue by a pin's journal id.
  public static native func OwnWatch(ours: Bool, markers: array<Uint32>, phases: array<Int32>) -> array<Uint32>;
  public static native func OwnGigDone(kind: Int32, state: Int32, apart: Bool) -> Bool;
  // A gig of ours under way where our V stands: an objective of it done (its
  // quest's kind, the objective's state); the quest noted there; which one it
  // is (0: none); whether our game holds the region for it.
  public static native func OwnGigMoved(kind: Int32, state: Int32, apart: Bool) -> Bool;
  public static native func OwnGigAt(questHash: Uint32, x: Float, y: Float, z: Float, now: Float) -> Void;
  public static native func OwnGigUnderWay() -> Uint32;
  public static native func OwnGigHolds(x: Float, y: Float, z: Float, active: Bool, hostScene: Bool, now: Float) -> Bool;
  // That gig said to the host (0: none; `goesOn`: beside the host too); a
  // guest's, as it said; whether to tell it now (0 nothing, 1 say it, 2 the
  // two are apart again).
  public static native func SendOwnGig(questHash: Uint32, goesOn: Bool) -> Void;
  public static native func PartnerGig(player: Uint32) -> Uint32;
  public static native func PartnerGigGoesOn(player: Uint32) -> Bool;
  public static native func OwnGigNear(said: Bool, metres: Float) -> Int32;
  public static native func OwnRewardSeen(reward: TweakDBID) -> Void;
  public static native func OwnJournalSeen(hash: Uint32) -> Void;
  public static native func OwnJournalTake() -> array<Uint32>;
  public static native func OwnHostGave(reward: TweakDBID, now: Float) -> Void;
  public static native func OwnDone(key: Uint32, gig: Bool, questDone: Bool, now: Float) -> Void;
  public static native func OwnTick(now: Float) -> Int32;
  public static native func OwnClear() -> Void;
  public static native func OwnKeys() -> array<Uint32>;
  public static native func OwnStateOf(key: Uint32) -> Int32;
  public static native func OwnApplied(key: Uint32) -> Void;
  public static native func OwnPaidFor(reward: TweakDBID) -> array<Uint32>;
  public static native func OwnHomeStep(applied: Bool, pinFound: Bool, tries: Int32) -> Int32;
  public static native func OwnHomeHolds(sinceApplied: Float, distance: Float) -> Bool;
  public static native func OwnKnown(id: String) -> Bool;
  public static native func OwnFacts(id: String) -> array<String>;
  // An activity's communities ("c REF") and spawners ("s REF").
  public static native func OwnPeople(id: String) -> array<String>;
  // Whether they are switched off now: none stands as a body, or none in
  // our V's picture nor near it (own::PeopleGo).
  public static native func OwnPeopleGo(bodies: Int32, nearest: Float, seen: Bool) -> Bool;
  // A community (its one `entry`, n"None": all) or a spawner switched the
  // quest nodes' way: asked of the engine, done by its own next pass.
  // `phase` (on): the one that entry is to play, n"None" as it is. A spawner
  // goes on in a test game alone.
  public static native func SwitchPeople(node: Uint64, entry: CName, spawner: Bool, on: Bool, phase: CName) -> Bool;
  public static native func OwnPinPath(id: String) -> String;
  public static native func OwnQuestPath(id: String) -> String;
  // The gigs done apart that stand in this world (catalogue ids): their own
  // quest phases refused from now on (how many; -1 the hook cannot: a
  // fallback, as a gig with no phase known).
  public static native func OwnGigsApart(ids: array<String>) -> Int32;
  // The gigs a save's ledger words have made to stand in its world (their
  // journal quest hashes).
  public static native func OwnStandingGigs(words: array<Uint64>) -> array<Uint32>;
  // (test) Every gig with a phase in the catalogue; the hook's line.
  public static native func OwnGigIds() -> array<String>;
  public static native func OwnGigsReport() -> String;
  public static native func SendEffect(effect: TweakDBID, applied: Bool) -> Void;
  public static native func SendRestrictions(effects: array<TweakDBID>) -> Bool;
  // Quest prefabs (docs/architecture/story.md, "Quest prefabs"), once a
  // second: (host) ours sent when they changed, how many are on; (guest)
  // the host's on in our world while `shown`, our own story's that it lacks
  // off once `beside` the host, how many of ours are on (-1 unavailable). The leave: ours off (how many); the trip home's leave:
  // ours forgotten, none turned off (how many were on). A line for the logs.
  public static native func PrefabsTick(host: Bool, shown: Bool, beside: Bool) -> Int32;
  public static native func PrefabsLift() -> Int32;
  public static native func PrefabsForget() -> Int32;
  public static native func PrefabsReport() -> String;
  // Open-world activities (docs/architecture/story.md, "Open-world
  // activities"): our activity phases wait (grouped) or run; (host) our
  // done pins sent when they changed, how many; (guest) the pins to set now,
  // the leave's, what the host's set added since (to credit), our own phase
  // of a pin we set (-1 none); a pin's phase the engine's way; a pin
  // tracked again the engine's way (the MappinSystem, the pin's
  // NewMappinID value); a line for the logs.
  public static native func ActivitiesGrouped(grouped: Bool) -> Void;
  // A side character's conversation whose talk choices mix the repeatable
  // and a quest's (core conversations.hpp): while our quests are frozen,
  // its quest options closed on our game (engine/conversations.cpp), every
  // few seconds until each is; how many scenes are (-1: unavailable).
  public static native func KeepConversations() -> Int32;
  // A vendor of our own world beside our V (its entity hash, 0 for none) and
  // its shop's record: whether to tell our V that its conversation was
  // refused here, a quest's (core conversations::TellRefusedShop: once per
  // visit).
  public static native func TellRefusedShop(entity: Uint64, vendor: TweakDBID) -> Bool;
  // A shop's record: its conversation did not start for our V the last time it
  // would have (the host's where our V stands, or a quest's).
  public static native func ShopTalkWithheld(vendor: TweakDBID) -> Bool;
  public static native func ActivitiesSend(markers: array<Uint32>, phases: array<Int32>) -> Int32;
  public static native func ActivitiesSteps(grouped: Bool, markers: array<Uint32>, phases: array<Int32>, tracked: array<Bool>) -> array<TandemActivityStep>;
  public static native func ActivitiesLift() -> array<TandemActivityStep>;
  public static native func ActivitiesAdded() -> array<Uint32>;
  public static native func ActivityOwnPhase(marker: Uint32) -> Int32;
  // The rules (core/openworld.hpp): whose world leads where we stand (0
  // ours, 1 another's: ours wait, 2 the host's: our pins show it); whether
  // the host's finished activity is credited to us; our own state of it for
  // the ledger (3 done here, else 1; `phase`: its pin's now, -1 none).
  public static native func ActivitiesLead(grouped: Bool, leader: Uint32, you: Uint32, host: Uint32) -> Int32;
  public static native func ActivityCredited(mirrored: Bool, distance: Float) -> Bool;
  public static native func ActivityOwnState(marker: Uint32, phase: Int32) -> Int32;
  // Whether a point-of-interest pin is an open-world activity's (the NCPD
  // scanner's, Dogtown's): its variant (gamedataMappinVariant), the id of
  // its journal entry's folder ("" none).
  public static native func ActivityPin(variant: Int32, folder: String) -> Bool;
  // Dogtown's airdrops and car deliveries (pins with no phase, shown while
  // they run: openworld::IsRunningPin). Host, before ActivitiesSend: ours
  // now. Guest: the host's to show (none unless `mirrored`).
  public static native func RunningPin(variant: Int32, folder: String) -> Bool;
  public static native func ActivitiesRunning(markers: array<Uint32>, x: array<Float>, y: array<Float>, z: array<Float>) -> Void;
  public static native func ActivitiesHostRunning(mirrored: Bool) -> array<TandemActivityAt>;
  public static native func SetPoiPhase(mappin: ref<IMappin>, phase: Int32) -> Bool;
  public static native func TrackPin(system: ref<MappinSystem>, id: Uint64) -> Bool;
  public static native func ActivitiesReport() -> String;
  // Story gates (docs/architecture/story.md, "Story gates"): ours sent when
  // they changed; a player's as heard (-1 never); the gates the host's story
  // has open and the guest's closed (1 Watson, 2 Dogtown); (guest) the gate
  // whose closed side we stand at with the host past it, once per crossing.
  public static native func SendGates(flags: Int32) -> Bool;
  public static native func GatesOf(player: Uint32) -> Int32;
  public static native func GatesBehind(host: Int32, guest: Int32) -> Int32;
  public static native func GateMet(host: Int32, ours: Int32, distance: Float) -> Int32;
  // Quest interactions: tandem.ini quest_interact; a CName as a number;
  // (guest) ask the host about our V's choice on its object (the question's
  // number), what it answered this session (-1 never asked); (host) answer
  // a guest's question, whether its V could reach our object then (lag
  // compensated), the tandem.ini override for a record (1 host only,
  // 2 allow, 0 none), whether an action casts its doer (1, 0, -1 unknown).
  public static native func InteractOn() -> Bool;
  public static native func NameKey(name: CName) -> Uint64;
  public static native func SendInteract(entity: EntityID, choice: CName, detail: Uint64, layer: CName, flags: Int32, x: Float, y: Float, z: Float) -> Uint32;
  public static native func InteractKnown(entity: EntityID, choice: CName, detail: Uint64) -> Int32;
  public static native func AnswerInteract(player: Uint32, seq: Uint32, verdict: Int32) -> Void;
  public static native func InteractInReach(player: Uint32, seq: Uint32, x: Float, y: Float, z: Float) -> Bool;
  public static native func InteractOverride(record: TweakDBID) -> Int32;
  public static native func HostOnlyContact(contact: String) -> Bool;
  public static native func ActionCasts(entity: CName, state: CName, action: CName) -> Int32;
  public static native func SceneCasts(npc: Uint32) -> Bool;
  // Host: 0 let through, 1 refused, 2 refused and to say so (act: 0 strike,
  // 1 takedown, 2 quickhack).
  public static native func BackstopRefuses(moment: Bool, cast: Bool, questNpc: Bool, kept: Bool, inScene: Bool, act: Int32) -> Int32;
  public static native func RestrictUpdate(holds: array<TweakDBID>) -> array<TweakDBID>;
  public static native func RestrictRemovals() -> array<TweakDBID>;
  public static native func RestrictLift() -> Void;
  public static native func RestrictTheirs(effect: TweakDBID) -> Void;
  public static native func RestrictGone(effect: TweakDBID) -> Void;
  public static native func RestrictHolds(effect: TweakDBID) -> Bool;
  public static native func RestrictOurs(effect: TweakDBID) -> Bool;
  public static native func RestrictInMoment() -> Bool;
  // A guest's locks with no reason left (core story::Locks): what its V wears
  // now, a quest's own lock on its fast travel (`travel`, None: none), what it
  // is about (1 our own story waits, 2 apart, 4 our V is not free, 8 a call is
  // on, 16 a contest). Those to lift, as indices of `on` (its size: `travel`).
  public static native func LocksStray(on: array<TweakDBID>, travel: CName, facts: Int32, now: Float) -> array<Int32>;
  // A guest's seat in the host's calls (core story::GuestCall): the host's call
  // as told (1 rings, 2 on, else none), all of them or those taken, this one
  // taken or hung up, what our phone shows now (0 none, 1 rings, 2 on; `busy`:
  // our own call, or down), and the seat: 1 the host has a call, 2 we listen to
  // them all, 4 we are in it, 8 we hung up on it.
  public static native func CallTold(contact: CName, phase: Int32) -> Void;
  public static native func CallListen(on: Bool) -> Void;
  public static native func CallTake(inIt: Bool) -> Void;
  public static native func CallClear(all: Bool) -> Void;
  public static native func CallShown(busy: Bool, now: Float) -> Int32;
  public static native func CallSeat() -> Int32;
  public static native func RestrictHostSet() -> array<TweakDBID>;
  public static native func SceneClass(tier: Int32, now: Float) -> Int32;
  public static native func SetPrivate(on: Bool) -> Void;
  public static native func PausePose(player: Uint32, paused: Bool) -> Void;
  public static native func SceneReplay() -> Int32;
  public static native func SceneActor(npc: Uint32, x: Float, y: Float, z: Float, flags: Int32) -> Void;
  public static native func SpectateOn() -> Bool;
  public static native func SpectateAllow(allow: Bool) -> Void;
  public static native func SpectateTest(on: Bool) -> Void;
  public static native func SpectateTestOn() -> Bool;
  public static native func SpectateMoment(tier: Int32, isPrivate: Bool, restricted: Bool, questMount: Bool, mode: Bool, camera: Bool, elsewhere: Bool) -> Bool;
  public static native func SpectateReasons(tier: Int32, isPrivate: Bool, restricted: Bool, questMount: Bool, mode: Bool, camera: Bool, elsewhere: Bool) -> Int32;
  public static native func MomentListed(tracked: String) -> Int32;
  public static native func MomentsTest(verdict: Int32) -> Void;
  public static native func MomentsReport(tracked: String) -> String;
  // A guest's posture towards the host's story (core story::Posture): free,
  // in its moment or watching it, the holds, and the one offer on Choice1.
  // Gathered in parts (PostureNear, PostureStage), asked once a check
  // (PostureUpdate: 0 not watching, 1 watching, 2 starts now, 3 stops now),
  // read where the scripts act: PostureStance (0 free, 1 in the moment, 2
  // watching), PostureHolds (0 NoCombat, 1 Invulnerable, 2 NoMovement, 3
  // NoCameraControl), PostureOffer (0 none, 1 join the host, 2 a place to
  // watch from, 3 the host's eyes, 4 stop watching, 5 leave the scene's
  // camera), PostureJoinGated (the join not offered: a gate between, said
  // once), PostureTaken (the key pressed on an offer, and done).
  public static native func PostureNear(distance: Float, guestTier: Int32, hostTierRaw: Int32, away: Bool, gate: Bool) -> Void;
  public static native func PostureStage(sceneOn: Bool, sceneTier: Int32, scenePlay: Int32, sceneCamera: Bool, finishing: Bool) -> Void;
  public static native func PostureUpdate(hostMoment: Bool, hostWatch: Bool, hostPrivate: Bool, grouped: Bool, ourAway: Bool, hostElsewhere: Bool, hostTier: Int32, hostRiding: Bool, hostFree: Bool, inVehicle: Bool, cannotLoad: Bool, hostPose: Bool, hostKnown: Bool, hostX: Float, hostY: Float, hostZ: Float, x: Float, y: Float, z: Float) -> Int32;
  public static native func PostureStance() -> Int32;
  public static native func PostureHolds(asked: Bool) -> array<Int32>;
  public static native func PostureOffer() -> Int32;
  public static native func PostureJoinGated() -> Bool;
  public static native func PostureTaken(offer: Int32) -> Void;
  public static native func SpectateHostWatch() -> Bool;
  public static native func SpectateWhy() -> Int32;
  public static native func SpectateShared() -> Bool;
  public static native func SpectateLeave() -> Bool;
  public static native func SpectateLift() -> Bool;
  public static native func SpectateWatching() -> Bool;
  public static native func SpectateViewWanted(wanted: Bool) -> Void;
  // The host's vehicle this frame (before MomentCameraSample or SpectateView),
  // and our camera in the last picture (before SpectateView).
  public static native func SpectateCar(x: Float, y: Float, z: Float, i: Float, j: Float, k: Float, r: Float) -> Void;
  public static native func SpectateShown(x: Float, y: Float, z: Float) -> Void;
  public static native func MomentCameraSample(x: Float, y: Float, z: Float, i: Float, j: Float, k: Float, r: Float, fov: Float) -> Void;
  // `inHead`: the player in whose head the view sits (0: none), drawn as its
  // body is.
  public static native func SpectateView(inHead: Uint32) -> TandemSceneView;
  public static native func SceneCameraOn() -> Bool;
  public static native func SceneCameraSample(x: Float, y: Float, z: Float, i: Float, j: Float, k: Float, r: Float, fov: Float) -> Void;
  public static native func SceneView() -> TandemSceneView;
  public static native func SceneViews() -> Int32;
  public static native func SceneProp(key: Uint64, record: TweakDBID, holderNpc: Uint32, holderPlayer: Uint32, leftHand: Bool) -> Void;
  public static native func ScenePlaced(key: Uint64, entity: Uint64, appearance: CName, x: Float, y: Float, z: Float, i: Float, j: Float, k: Float, r: Float) -> Void;
  public static native func ScenePlaceOf(prop: Uint32) -> TandemScenePlace;
  public static native func ScenePropGrip(key: Uint64, hand: Vector4, handTurn: Quaternion, item: Vector4, itemTurn: Quaternion) -> Bool;
  public static native func SceneGripLocal(prop: Uint32, hand: Vector4, handTurn: Quaternion, item: Vector4, itemTurn: Quaternion, local: Vector4, localTurn: Quaternion) -> TandemSceneGrip;
  // Guest: a grip set, checked (core scene::GripCheck): 0 it sits, 1 set it
  // again (undone: another item, or its local transform put back), 2 read
  // again next tick, 3 the item's own grip stays.
  public static native func SceneGripCheck(off: Float, sameItem: Bool, set: Vector4, setTurn: Quaternion, local: Vector4, localTurn: Quaternion, setsLeft: Int32, checksLeft: Int32) -> Int32;
  public static native func SceneLookNow() -> TandemSceneLook;
  public static native func SceneSection() -> Uint64;
  public static native func SceneSectionSeconds() -> Float;
  public static native func SceneLookReport() -> String;
  public static native func PathHash(path: ResRef) -> Uint64;
  public static native func PathOf(hash: Uint64) -> ResRef;
  public static native func SceneHolds(npc: Uint32, player: Uint32) -> Bool;
  public static native func SceneSample(playing: Bool, isPrivate: Bool, classPending: Bool, tier: Int32, rate: Float, held: Bool, x: Float, y: Float, z: Float, yaw: Float) -> Int32;
  public static native func SceneVoice(line: Uint64, speakerNpc: Uint32, speakerPlayer: Uint32, duration: Float, flags: Int32) -> Bool;
  public static native func SceneVoiceHide(line: Uint64) -> Bool;
  // Listen in (docs/architecture/scene-replay.md §14), any game: what our
  // V's scene is to the others (0 open, 1 listened in, 2 private), what a
  // listener does with a line so far from its speaker (1 voice, 2 subtitle),
  // our conversation's actors and sample (its play, 0: none), its lines.
  public static native func ListenShare(forced: Bool, tier: Int32, kind: Int32, before: Int32) -> Int32;
  public static native func ListenHears(metres: Float) -> Int32;
  public static native func ListenActor(npc: Uint32, x: Float, y: Float, z: Float, flags: Int32) -> Void;
  public static native func ListenSample(on: Bool, held: Bool, x: Float, y: Float, z: Float) -> Int32;
  public static native func ListenLine(line: Uint64, speakerNpc: Uint32, speakerPlayer: Uint32, duration: Float, type: Int32, name: String, text: String) -> Bool;
  public static native func ListenHide(line: Uint64) -> Bool;
  public static native func ListenPick(hub: Int32, index: Int32, text: String, name: String) -> Bool;
  public static native func ListenOwns() -> Bool;
  public static native func ListenTakes(speakerNpc: Uint32, speakerPlayer: Uint32, inScene: Bool, metres: Float) -> Bool;
  public static native func ListenSampleDue(now: Float, last: Float, on: Bool, wasOn: Bool) -> Bool;
  public static native func ListenCasts(npc: Uint32) -> Bool;
  public static native func ListenReport() -> String;
  // (tests) The scene story scene play started is over for the classifier.
  public static native func SceneTestOver() -> Void;
  public static native func ScenePlaying() -> Uint64;
  public static native func SceneAnchor() -> Vector4;
  public static native func SceneYaw() -> Float;
  public static native func SceneSeconds() -> Float;
  public static native func SceneActs(npc: Uint32) -> Bool;
  public static native func SceneBodies() -> Void;
  public static native func SceneBody(x: Float, y: Float, z: Float) -> Void;
  public static native func WatchSpot(hostX: Float, hostY: Float, hostZ: Float, x: Float, y: Float, z: Float) -> Vector4;
  // Arriving in a moment (story::Arrival, story-coop.md decision 6): where
  // our V lands beside the host (W: its yaw); ArrivalKind of that answer:
  // 1 at the staged scene's edge, 2 watching from the loading screen's end.
  public static native func ArrivalSpot(hostX: Float, hostY: Float, hostZ: Float, hostYaw: Float, hostTier: Int32, hostMoment: Bool, hostWatch: Bool) -> Vector4;
  public static native func ArrivalKind() -> Int32;
  // A teleport of ours held until its ground is there (landing::Guard,
  // Landing.reds): started with our V's spot, `hold` (it stands on
  // something) and the partner beside which (`partner`: PX PY PZ); each
  // tick the act (0 none, 1 hold: put back, 2 fallen through before its
  // ground came: put back, 3 lost, 4 over after a put-back, 5 put on the
  // partner's feet, 6 no ground in 60 s: put on known ground, where
  // LandingReturned says: 1 where our V stood before the teleport, at FX FY
  // FZ with flags `fromFlags`, 2 the partner's place), our V and the
  // partner now (its placement), our V's own
  // PlayerState flags (TandemMovement.Flags), the trace under the spot when
  // LandingWantsGround (`below`: metres down to the static collision, -1
  // none, -2 not traced; `water` on the way); where to put back, how many
  // holds and put-backs so far.
  public static native func LandingStart(x: Float, y: Float, z: Float, hold: Bool, partner: Bool, px: Float, py: Float, pz: Float, now: Float, fx: Float, fy: Float, fz: Float, fromFlags: Int32) -> Void;
  public static native func LandingStep(x: Float, y: Float, z: Float, partner: Bool, px: Float, py: Float, pz: Float, placement: Int32, now: Float, flags: Int32, below: Float, water: Bool) -> Int32;
  public static native func LandingWantsGround() -> Bool;
  public static native func LandingTarget() -> Vector4;
  public static native func LandingHolds() -> Int32;
  public static native func LandingBacks() -> Int32;
  public static native func LandingReturned() -> Int32;
  // A partner placed so (movement::Placement) stands on something.
  public static native func LandingStands(placement: Int32) -> Bool;
  // Before a teleport beside a partner: to its feet, nothing traced under
  // the spot behind it `metres` from our V (landing::ToFeet).
  // Our V falls while a lost line is waited for: set on the ground under it.
  public static native func LandingSetDown(flags: Int32, seated: Bool, below: Float) -> Bool;
  public static native func LandingToFeet(metres: Float, groundBehind: Bool, partnerStands: Bool) -> Bool;
  public static native func KeepOut(x: Float, y: Float, z: Float, radius: Float, maxStep: Float) -> Vector4;
  public static native func ActorSource(npc: Uint32, entity: ref<Entity>) -> Void;
  public static native func SceneRigs() -> Bool;
  public static native func SceneSpeakers() -> array<Uint32>;
  public static native func FaceSource(npc: Uint32, entity: ref<Entity>) -> Void;
  public static native func FaceBind(npc: Uint32, entity: ref<Entity>) -> Void;
  // A V's line on its puppet: the line's own lipsync clip on its face
  // (listen: a line of the player's listen-in scene, else the host's
  // scene; ownClip false: a bark, LipsyncHasClip; voice 1 female, 2 male:
  // the speaker's voice tone, TandemNative.RemoteVoice; seek: seconds into
  // the line, length: its seconds, 0 not known; the voice language, as
  // /language VoiceOver says it). Without its own clip the mouth moves
  // plainly; off, or a clip that could not be had: v lipsync.
  public static native func LipsyncSpeak(speaker: ref<Entity>, line: Uint64, player: Uint32, listen: Bool, ownClip: Bool, voice: Int32, seek: Float, length: Float, voiceLanguage: String) -> Void;
  public static native func LipsyncStop(speaker: EntityID, line: Uint64) -> Void;
  // A V's line of the host's scene replay has a clip to look for (its
  // SceneLine flags: lipsync::HasClip; a bark has none).
  public static native func LipsyncHasClip(flags: Int32) -> Bool;
  public static native func ActorBind(npc: Uint32, entity: ref<Entity>) -> Void;
  public static native func ActorsClear() -> Void;
  public static native func SceneReport() -> String;
  public static native func LineId(line: Uint64) -> CRUID;
  public static native func LineValue(id: CRUID) -> Uint64;
  public static native func VoiceGender(event: ref<IScriptable>, body: Int32) -> Bool;
  public static native func StandInLine(line: Uint64) -> Uint64;
  // ---- the story system's rules (core/story.hpp, its doctests): pure ----
  // Where a watching guest's V rides in the host's vehicle (story::CarryWay):
  // 0 mounted to its trunk body slot, 1 placed at the seat slot
  // CarryPlaceSlot(placeSlot) names, 2 placed in its cabin.
  public static native func CarryWay(trunkSlot: Bool, trunkTaken: Bool, mountFailed: Bool, placeSlot: Int32) -> Int32;
  // The seat slots a carried V is placed at, rear first (n"None" past the last).
  public static native func CarryPlaceSlot(index: Int32) -> CName;
  // Our flags (0.5 s), our private scene (0.5 s), Johnny and Songbird (2 s)
  // looked at; a queued autosave dropped (past 5 s).
  public static native func FlagsDue(now: Float, last: Float) -> Bool;
  public static native func PrivateDue(now: Float, last: Float, tier: Int32, lookedTier: Int32, tierAt: Float, known: Bool) -> Bool;
  public static native func CompanionsDue(now: Float, last: Float) -> Bool;
  public static native func AutosaveDue(now: Float, last: Float) -> Bool;
  // The world plays 2 s after the load; out of a session or in one then.
  public static native func Playing(playing: Bool, now: Float, attachedAt: Float) -> Bool;
  public static native func Solo(you: Uint32, playing: Bool) -> Bool;
  public static native func Live(you: Uint32, playing: Bool) -> Bool;
  // A join the co-op menu chose holds our story from the load; a session
  // ended before the welcome while that join goes on.
  public static native func HoldsEarly(you: Uint32, role: Int32, arriving: Bool) -> Bool;
  public static native func JoinGoesOn(role: Int32, state: Int32) -> Bool;
  // A new V's opening watched (Story.reds OpeningTick): it holds our V (a
  // scene at tier 3 up, no player, a workspot, a car, the game's cover);
  // a tick's step (`wasHeld`, `freeSince`, `longPast`: the watch so far).
  public static native func OpeningHolds(tier: Int32, player: Bool, seated: Bool, mounted: Bool, covered: Bool) -> Bool;
  public static native func OpeningStep(wasHeld: Bool, freeSince: Float, longPast: Bool, held: Bool, now: Float, since: Float) -> TandemOpeningStep;
  // A leave without the trip home (gates::Stranded): 0 where our story has
  // our V, 1 past one of its gates, 2 in a host's prefab our world dropped.
  public static native func Stranded(ours: Int32, lifted: Bool, traced: Bool, flags: Int32, joined: Bool, jWatson: Bool, jDogtown: Bool) -> Int32;
  // Where it goes (gates::Back): the fast-travel points first, then -1 the
  // join spot, -2 nowhere, else a point's index.
  public static native func StrandPointsClear() -> Void;
  public static native func StrandPoint(x: Float, y: Float, z: Float, inWatson: Bool, inDogtown: Bool) -> Void;
  public static native func StrandBack(ours: Int32, joined: Bool, jx: Float, jy: Float, jz: Float, jWatson: Bool, jDogtown: Bool, x: Float, y: Float, z: Float) -> Int32;
  // The host's scene tier as a guest lives it.
  public static native func GuestTier(hostFlags: Int32, hostTier: Int32, hostAway: Bool, ourAway: Bool) -> Int32;
  // Near the host's V (30 m): its scene holds ours, its effects are worn.
  public static native func NearHost(distance: Float) -> Bool;
  // Guest: in the host's story (story::Company): 1 with it, 2 not there for
  // anybody, 4 bring our V beside it now. `placement`: RemotePlacement.
  // `sees`: nothing stands between the two Vs. The story's shut doors by us go
  // in by CompanyDoor just before.
  public static native func CompanyDoor(x: Float, y: Float, z: Float) -> Void;
  public static native func CompanyUpdate(inQuest: Bool, fights: Bool, tier: Int32, known: Bool, hx: Float, hy: Float, hz: Float, x: Float, y: Float, z: Float, sees: Bool, rides: Bool, placement: Int32, busy: Bool, weFight: Bool, now: Float) -> Int32;
  public static native func CompanyClear() -> Void;
  // A door at `door` lies between the two (story::DoorBetween).
  public static native func DoorBetween(host: Vector4, ours: Vector4, door: Vector4) -> Bool;
  // The host is in its quest here and now (story::InQuest): its StoryState, a
  // ride its scene drives, what its story keeps from its V (`holds`: more than
  // what it keeps for hours), and metres to its quest's objective (-1: unknown).
  public static native func InQuest(flags: Int32, tier: Int32, ride: Bool, kept: Bool, holds: Bool, place: Float) -> Bool;
  // Host: a guest's act on one who is not our enemy, while we are at peace in
  // our quest, on its quest's people, or in its duel (story::PeaceRefuses).
  public static native func PeaceRefuses(inQuest: Bool, fights: Bool, tier: Int32, duel: Bool, hostile: Bool, quests: Bool) -> Bool;
  // The wheel of a partner's car is nobody's here (story::StoryWheel).
  public static native func StoryWheel(ride: Int32, inQuest: Bool, drove: Bool) -> Bool;
  public static native func HoldsCombat(distance: Float, tier: Int32) -> Bool;
  public static native func HoldsGod(distance: Float, tier: Int32) -> Bool;
  // A change of the host's journal is one we take part in (150 m).
  public static native func TakesPart(distance: Float) -> Bool;
  public static native func OurFlags(braindance: Bool, johnny: Bool, inPrivate: Bool, host: Bool, moment: Bool, watch: Bool, watching: Bool, travelLocked: Bool) -> Int32;
  // The host's flags changed: what is said (0 Johnny, 1 V again, 2 a
  // braindance, 3 no fast travel, 4 free again).
  public static native func HostFlagNews(before: Int32, flags: Int32) -> array<Int32>;
  public static native func PrivateScene(forced: Bool, tier: Int32, kind: Int32, inPrivate: Bool) -> Bool;
  // Our V undressed by its quest (from any thread: one flag); forced
  // private: `forced` (the test command), or undressed in a scene of this
  // tier (story::PrivateUndressed).
  public static native func NoteUndressed(undressed: Bool) -> Void;
  public static native func PrivateForced(forced: Bool, tier: Int32) -> Bool;
  // The ending's credits roll on our game (from any thread: one flag);
  // each tick: they began and we are in a session, which ends now
  // (story::CreditsEndSession).
  public static native func NoteCredits() -> Void;
  public static native func CreditsEndSession(inSession: Bool) -> Bool;
  // The choice widget left our hub or its marks undrawn `waited` seconds
  // for `why` (TandemWhy's codes, -1 no widget): a failure to register
  // (story::ChoiceDrawFailed).
  public static native func ChoiceDrawFailed(why: Int32, waited: Float) -> Bool;
  // Objectives a guest can read (story-coop.md plan 5). Host: an objective's
  // counter changed (the journal's callback, any thread: queued), taken on
  // the tick; the set built, sent when it is news (story::ObjectivesNews).
  public static native func CounterSeen(objective: Uint32) -> Void;
  public static native func CountersSeen() -> array<Uint32>;
  public static native func ObjectivesBegin() -> Void;
  public static native func ObjectiveCounter(objective: Uint32, value: Int32) -> Void;
  public static native func ObjectivePin(objective: Uint32, phase: Uint32, npc: Uint32, variant: Int32, x: Float, y: Float, z: Float) -> Void;
  public static native func ObjectivesSend() -> Bool;
  // Guest: the host's counter of an objective (-1: none said; any thread),
  // its pins, and what to do for one (story::PinFor: 0 the game's own pin,
  // 1 ours on the NPC's proxy, 2 ours where the host's is).
  public static native func HostCounter(objective: Uint32) -> Int32;
  public static native func HostPins() -> array<TandemQuestPin>;
  public static native func PinFor(proxyHere: Bool, ownDistance: Float) -> Int32;
  // A pin of ours the game dropped, to ask for again (story::PinLost).
  public static native func PinLost(found: Bool, since: Float, again: Int32) -> Bool;
  // The join notes (quest-carryover.md stage A2). Host: past our point of
  // no return this session; our story mark said (when it changed). Guest:
  // our own mark at our welcome; the note once both are known (0 none, 1 the
  // host further in the story, 2 playing the ending, 3 behind us; once).
  public static native func PastNoReturn() -> Bool;
  public static native func SendProgress(mainDone: Int32, ep1: Bool, ending: Bool) -> Void;
  public static native func OwnProgress(mainDone: Int32, ep1: Bool) -> Void;
  public static native func JoinNote() -> Int32;
  // A lock on our own fast travel (its reason) holds a join of another
  // player: a moment's always, a quest's unless our story is frozen
  // (story::JoinHeldBy).
  public static native func JoinHeldBy(reason: String, storyFrozen: Bool) -> Bool;
  // A move of our V with a screen over our world: 0 go, 1 wait, 2 close
  // the screen first, 3 give back a shop's stop left and go, 4 go over a
  // screen that refused its close (story::MoveOverScreen; Screens.reds).
  public static native func MoveOverScreen(menu: Bool, stopLeft: Bool, urgent: Bool, closing: Float) -> Int32;
  // The game's point-of-no-return prompt was shown (from any thread: one
  // flag); (test) as if our quest system had run its point-of-no-return
  // checkpoint (the real one is seen by the plugin's quest node hook, a
  // scene's by its scene node hook); each tick: the host in a session tells
  // its guests, once (story::TellNoReturn; true: told now). (test) The scene
  // node hook's count of scenes' quest nodes, and whether it is on.
  public static native func NoteNoReturn() -> Void;
  public static native func NoteNoReturnCheckpoint() -> Void;
  public static native func TellNoReturn(host: Bool, inSession: Bool) -> Bool;
  public static native func NoReturnScenes() -> String;
  // The journal's put-back (-1: not in our game).
  public static native func SameState(now: Int32, before: Int32) -> Bool;
  public static native func AnotherPass(changed: Int32, passes: Int32) -> Bool;
  // The put-back's phases (1 Active, 2 Inactive, 3 Succeeded or Failed,
  // deepest first): the state to set in one (-1: none); what else a change
  // moves (1 ancestors, 2 Active descendants, 4 a choice group's choices, 8
  // a choice's siblings; choice: 1 a phone choice group, 2 a phone choice).
  public static native func PutBackStep(phase: Int32, now: Int32, before: Int32) -> Int32;
  public static native func PutBackPhases() -> Int32;
  // One journal entry set alone, no climb, no end (engine/journal.cpp; 1
  // set, 0 refused, -1 not done), and whether the engine allows it here.
  public static native func SetEntryAlone(journal: ref<JournalManager>, entry: ref<JournalEntry>, state: Int32, notify: Int32) -> Int32;
  public static native func SetsAlone() -> Bool;
  public static native func MovesOnSet(want: Int32, now: Int32, choice: Int32) -> Int32;
  // What of the host's story is left over: 1, 16 (core/progress.hpp).
  public static native func LeftOver(saveLocked: Bool, frozen: Bool, touched: Int32, ownTracked: Bool, items: Int32, holdCombat: Bool, holdGod: Bool, effects: Int32) -> Int32;
  // A reward a moment ago (10 s); our own story's checked against the ledger.
  public static native func Recent(now: Float, at: Float) -> Bool;
  public static native func OwnRewardKnown(storyOn: Bool, inSession: Bool, lastQuest: Uint32, now: Float, at: Float) -> Bool;
}
