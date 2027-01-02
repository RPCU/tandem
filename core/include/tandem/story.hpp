#pragma once

// Story sync, the parts that need no game (docs/research/coop-quests-design.md):
// what the host keeps for late joiners, who took part in a quest (for its
// rewards), and who answered a call first.

#include "tandem/moments.hpp"
#include "tandem/protocol.hpp"

#include <array>
#include <cstddef>
#include <cstdint>
#include <functional>
#include <map>
#include <optional>
#include <set>
#include <span>
#include <string_view>
#include <vector>

namespace tandem::story {
// The host's story as a player joining now needs it: the journal (its
// snapshot plus every change since), the tracked entry, the call that is up,
// the open choice hub, every player's StoryState, and the scene that plays
// (tandem/scene.hpp: its state, its cast, the lines being spoken).
class Record {
public:
  // A story message the host sent (or relayed); a guest notes what it
  // receives the same way. False when it changed nothing (a repeat).
  bool Note(const proto::Message &message);
  // The story domain's hash for digests (tandem/consistency.hpp): the
  // journal and the tracked entry, what lasts and what a resync (ForJoiner)
  // sends whole, the scene that plays with its cast (a lost end would hold
  // a guest's proxies for good), the host's story restrictions (a lost
  // lift would keep a guest's weapons away for good), its world prefabs
  // (a lost change would keep an interior loaded, or missing, for good) and
  // its open-world activities done (a lost one would show a done hustle
  // open on a guest's map for good). Calls, hubs, effects and
  // lines are short-lived and sent again on every change; StoryStates and StoryGates are left out
  // (a guest is never sent its own). `shown`: the NPCs the digest's viewer is
  // told of (the host's digest for one guest: its cast and props name only
  // those, as Endpoint::SceneFor sends them); empty: every one.
  std::uint32_t Digest(const std::function<bool(proto::NpcId)> &shown = {}) const;
  // A player left: its StoryState and StoryGates go; a call it answered is
  // the host's (`host`) from now on, for a newcomer never heard of it.
  void Forget(proto::PlayerId player, proto::PlayerId host);
  // What to send a newcomer, in order: the journal snapshot first. With the
  // host's clock, not the lines that are over (a bark of minutes ago names
  // an NPC the newcomer may never be told of).
  std::vector<proto::Message> ForJoiner(std::uint64_t hostNowUs = 0) const;
  std::size_t JournalSize() const { return m_journal.size(); }
  // A scene plays (scene replay).
  bool SceneOn() const { return m_scene.has_value(); }
  // Its cast as last said (none: no scene, or no cast said yet).
  const std::optional<proto::SceneCast> &Cast() const { return m_cast; }
  // What of the scene playing names its NPCs: its cast, then its props
  // (and their grips).
  std::vector<proto::Message> SceneCastNow() const;
  // The host's V has story restrictions on now.
  bool RestrictionsOn() const { return !m_restrictions.effects.empty(); }
  // The host's quests have prefabs loaded now (WorldPrefabs).
  bool PrefabsOn() const { return !m_prefabs.prefabs.empty(); }
  const proto::WorldPrefabs &Prefabs() const { return m_prefabs; }
  // The host's world has open-world activities done (OpenWorldDone);
  // its set was said at all (an empty one too: a joiner is told none).
  bool OpenWorldOn() const { return !m_openWorld.markers.empty(); }
  bool OpenWorldSaid() const { return m_openWorldSaid; }
  const proto::OpenWorldDone &OpenWorld() const { return m_openWorld; }
  // The host's world (HostWorld) as last said; said at all (a joiner is
  // told the host's, its empty one too).
  bool HostWorldSaid() const { return m_hostWorldSaid; }
  const proto::HostWorld &HostWorld() const { return m_hostWorld; }
  // Its world nodes and variants (HostWorldNodes), the same way.
  bool HostNodesSaid() const { return m_hostNodesSaid; }
  const proto::HostWorldNodes &HostNodes() const { return m_hostNodes; }
  // A player's story gates as last said (none: never said).
  std::optional<proto::StoryGates> GatesOf(proto::PlayerId player) const;

private:
  std::map<std::uint32_t, proto::JournalChange> m_journal;
  bool m_haveJournal{};
  std::optional<proto::Tracked> m_tracked;
  std::optional<proto::PhoneCall> m_call;
  std::optional<proto::ChoiceHub> m_hub;
  std::map<proto::PlayerId, proto::StoryState> m_states;
  std::map<std::uint64_t, proto::StoryEffect> m_effects; // on now
  std::optional<proto::SceneState> m_scene;              // playing now
  std::optional<proto::SceneCast> m_cast;
  std::map<std::uint32_t, proto::SceneProp> m_props;   // held in the play, by prop number
  std::map<std::uint32_t, proto::ScenePlace> m_placed; // set down in the play, by prop number
  std::map<std::uint32_t, proto::SceneGrip> m_grips;   // its held props' grips, by prop number
  std::optional<proto::SceneSection> m_section;        // its section now
  std::optional<proto::SceneLook> m_look;              // its picture's bars and fade, the latest
  std::vector<proto::SceneLine> m_lines;               // begun and not cut, newest last
  proto::StoryRestrictions m_restrictions;             // on the host's V now (empty: none)
  proto::WorldPrefabs m_prefabs;                       // the host's quests' now (empty: none)
  proto::QuestObjectives m_objectives; // the host's objective counters and pin (QuestObjectives)
  bool m_objectivesSaid{};             // the host's game said them (an empty set too)
  proto::StoryProgress m_progress;     // the host's story mark (StoryProgress)
  bool m_progressSaid{};               // ...said at all this session
  proto::OpenWorldDone m_openWorld;    // the host's activities done (empty: none)
  bool m_openWorldSaid{};              // ...said at all this session
  proto::HostWorld m_hostWorld;        // the host's world (story.md)
  bool m_hostWorldSaid{};              // ...said at all this session
  proto::HostWorldNodes m_hostNodes;   // its world nodes and variants
  bool m_hostNodesSaid{};              // ...said at all this session
  std::map<proto::PlayerId, proto::StoryGates> m_gates; // every player's, as said
};
// How many begun lines the record keeps (ForJoiner leaves out the ones that
// are over, and a joiner drops those it gets too late: scene::Replay).
inline constexpr std::size_t kKeptLines = 8;

// "Taking part" (design §4.3): a guest takes part in a quest when it is
// within kNearMetres of the host's V as one of the quest's objectives
// changes, or as the quest completes. A reward is the quest's whose journal
// changed last within kRewardWindowUs before it; with none, the guests near
// the host now get it.
inline constexpr float kNearMetres = 150.f;
inline constexpr std::uint64_t kRewardWindowUs = 10'000'000;

class Participation {
public:
  // The quest (journal hash of its gameJournalQuest) changed, with these
  // guests near the host's V.
  void Note(std::uint32_t quest, const std::vector<proto::PlayerId> &near, std::uint64_t nowUs);
  struct Award {
    std::uint32_t quest{}; // 0: no quest changed lately
    std::vector<proto::PlayerId> players;
  };
  // A reward event on the host now: who gets it.
  Award Attribute(std::uint64_t nowUs, const std::vector<proto::PlayerId> &nearNow) const;
  std::set<proto::PlayerId> Of(std::uint32_t quest) const;
  void Forget(proto::PlayerId player);

private:
  std::map<std::uint32_t, std::set<proto::PlayerId>> m_players;
  std::uint32_t m_lastQuest{};
  std::uint64_t m_lastUs{};
};

// Calls: anyone may answer for the crew, the first answer wins (design §3.2).
// The host feeds it its PhoneSystem's call and the answers it gets.
class CallArbiter {
public:
  // The host's call changed phase (a new call resets who answered).
  void Update(const proto::PhoneCall &call);
  // Someone answers or rejects (kPhoneAnswer / kPhoneReject) the call from
  // `contact`. True when this is the answer that counts: the call is
  // ringing, from that contact, and nobody answered yet.
  bool TryAnswer(proto::PlayerId player, std::uint8_t action, std::uint64_t contact);
  const std::optional<proto::PhoneCall> &Call() const { return m_call; }
  // The player who answered left: the call is the host's (`host`) from now
  // on (a joiner never heard of that player; nobody else may answer it).
  void Forget(proto::PlayerId player, proto::PlayerId host);

private:
  std::optional<proto::PhoneCall> m_call;
};
// ---- Story restrictions (docs/architecture/story.md, "Restrictions") ----
//
// Who shares the host's story moment. The moment is on while the host's V
// is in a scene (tier 2 and up, private scenes included: a guest inside
// one's area could break it as well) or has story restrictions on. A guest
// is in it when it is grouped with the host (the same world, not apart),
// neither V is in another world, and it stands inside the moment's area:
// within kMomentNear of the host's V (the earshot of the host's scene
// voices, scene-replay.md §5; 10 m more to leave it, so walking along the
// edge does not flicker), or inside the staged scene when scene replay
// says where it is (its actors' spread, at most kMomentStageCap, plus
// kMomentStageMargin; 8 m more to leave).
inline constexpr float kMomentNear = 40.f;
inline constexpr float kMomentNearLeave = 50.f;
inline constexpr float kMomentStageCap = 30.f;
inline constexpr float kMomentStageMargin = 12.f;
inline constexpr float kMomentStageLeave = 20.f;

struct MomentInput {
  bool grouped{};      // the host's world is ours (TandemStorySystem.Grouped)
  bool away{};         // our V or the host's is in another world (cyberspace...)
  bool hostKnown{};    // the host's V's position is known
  proto::Vec3 host;    // the host's V
  proto::Vec3 guest;   // our V
  std::uint8_t tier{}; // the host's scene tier
  bool restricted{};   // the host has story restrictions on
  bool staged{};       // scene replay knows where the scene is staged
  proto::Vec3 anchor;  // the staging area's middle
  float radius{};      // its actors' farthest distance from it
};
// `was`: our V was in the moment at the last check (hysteresis). A part of
// the posture (Posture, below), which keeps `was`.
bool InMoment(const MomentInput &in, bool was);

// ---- Spectating (docs/architecture/story.md, "Spectating") ----
//
// A scripted moment of the host's V, read from its own game, no quest list:
// what it is in now (MomentReasons). Spectating is the last resort: a guest
// that shared the moment plays it from its own V (scene replay, the
// restrictions, the ride along) and watches through the host's camera, its
// own V parked, only while it cannot take part from its own body
// (Spectator's reasons).
struct MomentSignals {
  std::uint8_t tier{}; // the host's scene tier (GameplayTier 1..5)
  bool isPrivate{};    // in a private scene: never watched
  bool restricted{};   // quest restrictions on how it moves (not only weapons away)
  bool questMount{};   // mounted by its scene or quest (transit kind Scene)
  bool mode{};         // a scripted body or camera mode (NoMovement, ForceCrouch...)
  bool camera{};       // the quest's camera animation holds the host's view
  bool elsewhere{};    // cyberspace, a braindance, playing as Johnny
  bool test{};         // cmd story spectate on (the host's test moment)
  // The moment list (tandem/moments.hpp): what its scene, quest phase or
  // tracked entry is marked, if anything.
  moments::Verdict listed{};
};
inline constexpr std::uint16_t kMomentScene = 1, kMomentRestricted = 2, kMomentMounted = 4,
                               kMomentMode = 8, kMomentElsewhere = 16, kMomentTest = 32,
                               kMomentCutscene = 64, kMomentCamera = 128, kMomentListed = 256;
// The reasons only the host's view shows (kStoryWatch): a cutscene (tier 5),
// another world, the quest's camera, a moment the list marks watch, the test
// moment. The others (a scene of tier 2 to 4, restrictions, a quest ride, a
// body mode) are played.
inline constexpr std::uint16_t kMomentWatch =
    kMomentCutscene | kMomentElsewhere | kMomentCamera | kMomentListed | kMomentTest;
// The reasons the host's V is in a moment now (0: none; always 0 in a
// private scene). A fight or the player's own driving is none of them. A
// moment the list marks watch is one (kMomentListed) whatever else holds;
// one it marks play has no cutscene nor camera to watch: a tier 5 scene is
// a scene, the quest's camera a body mode, both played.
std::uint16_t MomentReasons(const MomentSignals &signals);

// The host's moment, held kMomentHoldUs after its reasons go, so that a
// scene's sections, a loading screen or a mount between two rides do not
// end it and start another; its watch reasons (kMomentWatch) held alike.
inline constexpr std::uint64_t kMomentHoldUs = 1'500'000;
class HostMoment {
public:
  // True while the moment is on.
  bool Update(std::uint16_t reasons, std::uint64_t nowUs);
  bool On() const { return m_on; }
  // A watch reason is on (kStoryWatch).
  bool Watch() const { return m_watch; }
  // A private scene, or the session's end: off at once.
  void Clear();

private:
  bool m_on{}, m_watch{};
  std::uint64_t m_lastUs{}, m_watchLastUs{};
};

// How far the host's V may be taken from ours before we cannot follow it
// from our own body (the NPC links' reach, regions.md); back in reach at
// kSpectateReachBack. A moment's ride that leaves without us (no seat, or we
// did not get in) has taken it once it is kSpectateLeftBehind away: we watch
// the ride, carried in its copy, rather than stand where it left us.
inline constexpr float kSpectateReach = 150.f;
inline constexpr float kSpectateReachBack = 120.f;
inline constexpr float kSpectateLeftBehind = 30.f;
// The host's quests have interiors on that our game does not load (quest
// prefabs: the layout check failed, or quest_prefabs = off): we watch while
// the host is within kSpectateReach (kSpectateMissingLeave to stop), as its
// V walks where our world has nothing.
inline constexpr float kSpectateMissingLeave = 170.f;

struct SpectateInput {
  bool on{};            // tandem.ini spectate, and not turned off for the session
  bool hostMoment{};    // the host says its V is in a moment (kStoryMoment)
  bool hostWatch{};     // ... one only its view shows (kStoryWatch)
  bool hostPrivate{};   // the host is in a private scene (kStoryPrivate)
  bool grouped{};       // the host's world is ours
  bool ourAway{};       // our own V is in another world
  bool hostElsewhere{}; // the host's V is in another world (Elsewhere)
  std::uint8_t hostTier{};
  bool hostRiding{}; // the host's V is in a vehicle (its copy here)
  // The host's moment is restrictions alone: no scene (tier under 2) and no
  // ride its scene or quest drives. Its V walking or driving off then is
  // its own free roam: never (c).
  bool hostFree{};
  bool inVehicle{};  // our V rides (along with the host, or a car of its own)
  bool cannotLoad{}; // the host's quests have prefabs on that our game does not load
  // The host's V is in a pose only its first-person body has (no animation of
  // it for its puppet: tandem/poses.hpp), held as poses::PoseRule holds it.
  bool hostPose{};
  // The player chose to watch the host's conversation through its eyes
  // (the hint, Spectate.reds): until it presses again or the moment ends.
  bool chosen{};
  bool hostKnown{};
  proto::Vec3 host; // the host's V
  proto::Vec3 guest;
};
// A guest's rule. It shares the host's moment when it stands in it once
// (InMoment's: grouped, in this world, within kMomentNear), and from then
// on, until the moment ends, watches only while one of these holds:
// (a) a cutscene, (b) the host's V in another world, (d) the quest's camera
// (the host's kStoryWatch: tier 5, Elsewhere, else d), or (c) the host's V
// taken beyond our reach (more than kSpectateReach away while we ride
// nothing; in reach again at kSpectateReachBack; watching while it rides,
// carried in its copy, it stays (c) until its ride ends; a ride of the
// moment that leaves without us takes it at kSpectateLeftBehind). Apart from
// any moment: (e) the host's V among quest interiors our game does not load,
// within kSpectateReach. (f) the host's V in a pose only its first-person
// body has (a wheelchair, a ripperdoc's chair, a first-person cinematic: no
// third-person animation of it exists for its puppet, tandem/poses.hpp),
// in the moment we share; (g) the player chose to, in the moment we share.
// The reason gone, it plays again at once. "Stop watching" declines until
// the reason ends.
class Spectator {
public:
  enum class Change : std::uint8_t { None = 0, Start = 1, Stop = 2 };
  enum class Why : std::uint8_t {
    None = 0,
    Cutscene = 1,
    Elsewhere = 2,
    Taken = 3,
    View = 4,
    Missing = 5,
    Pose = 6,
    Chosen = 7
  };
  Change Update(const SpectateInput &in);
  // The player pressed "Stop watching".
  Change Leave();
  // The session is over or the host vanished.
  Change Lift();
  // Our game loaded a save inside the session: the V that plays is not
  // parked and looks through its own eyes. Not watching; what the player
  // declined and what the moment was to us stay. The next Update starts
  // the watch again where it holds.
  void Reload() { m_watching = false; }
  bool Watching() const { return m_watching; }
  bool Declined() const { return m_declined; }
  bool Shared() const { return m_shared; }
  // Why we watch (None: we do not).
  Why Reason() const { return m_why; }

private:
  bool m_watching{};
  bool m_declined{}; // left: until the reason ends
  bool m_shared{};   // stood in this moment once
  Why m_why{};
};

// Where a watching guest's V rides in the copy of the host's vehicle (the
// carry: story.md, "What watching does"; scripted-moments.md, "A second V
// in a full quest vehicle"; research §13.410). The copy's `trunk_body`
// occupant slot is the engine's own place for a body in a vehicle (the
// trunk disposal mounts one there, not a seat): mounted to it, position
// kept, when the copy has the slot and nothing is in it. About a quarter of
// the cars have it; no AV, no bike, not the Basilisk (2.51's files). Else,
// or when our mount did not hold: placed four times a second at the first
// of the copy's own seat slots CarryPlaceSlot names (its cabin, an AV's or
// the tank's, by the vehicle's own geometry), or 0.45 m behind its middle
// when it has none of them.
enum class Carry : std::uint8_t { Trunk = 0, PlaceAtSlot = 1, PlaceInCabin = 2 };
// trunkSlot: the copy's occupant slots hold `trunk_body`; trunkTaken:
// something is mounted in it; mountFailed: our mount on it did not hold;
// placeSlot: the index of the first CarryPlaceSlot the copy has (-1: none).
Carry CarryWay(bool trunkSlot, bool trunkTaken, bool mountFailed, int placeSlot);
// The seat slots a carried V is placed at, rear first, in order
// (`seat_back_left`, `seat_back_right`, `gunner_back_left`,
// `seat_front_right`, `seat_front_left`); empty past the last.
std::string_view CarryPlaceSlot(int index);

// A guest's restrictions: what its own V has from the host's moment and the
// session's scene holds, so that only what tandem put on comes off. An
// effect our V already had (its own game's: a zone of its own world, its
// own quest) is "theirs": never applied, never removed by us.
class Restrictions {
public:
  // The host's set, as heard (sorted, as the protocol has it).
  void Host(const proto::StoryRestrictions &message) { m_host = message.effects; }
  const std::vector<std::uint64_t> &HostSet() const { return m_host; }

  struct Change {
    std::vector<std::uint64_t> apply;  // put on our V (ours from now on)
    std::vector<std::uint64_t> remove; // take off (ours, no longer wanted)
    bool Empty() const { return apply.empty() && remove.empty(); }
  };
  // Each check: in the moment or not, plus the holds the host's scene tier
  // asks for (Story.reds: weapons lowered, invulnerable). Applies what is
  // wanted and not held yet; removes what is ours and no longer wanted.
  // `beside`: our V still stands where the host's moment is, whether or not
  // one is on. What only the moment asked for stays kLockLinger more there: a
  // quest's tier goes down and up between two sections, its weapons would too.
  // Walked off, taken away, in the host's eyes: off at once.
  Change Update(bool inMoment, const std::vector<std::uint64_t> &holds = {}, bool beside = false,
                std::uint64_t nowUs = 0);
  // Our V had `effect` already when we came to apply it, or its own game
  // put it on again while ours was on: it is theirs from now on.
  void Theirs(std::uint64_t effect);
  // Our V lost `effect`, not through us (its own quest, a cleanse): we hold
  // nothing of it; the next Update puts it on again if still wanted.
  void Gone(std::uint64_t effect);
  // The session is over, the host gone, or our game loads: every one of
  // ours off, the host's set forgotten.
  Change Lift();
  // Our game loaded a save inside the session: the V that plays wears none
  // of what we put on the one before. Nothing is held (nothing to take
  // off), the host's set stays: the next Update applies what is wanted
  // again.
  void Reload() { m_held.clear(); }

  bool Holds(std::uint64_t effect) const { return m_held.contains(effect); }
  bool Ours(std::uint64_t effect) const;
  std::size_t OursCount() const;

private:
  struct Held {
    bool ours{true};
    std::uint64_t inMomentUs{}; // last wanted in the moment, from our own V (0: never)
  };
  std::vector<std::uint64_t> m_host;
  std::map<std::uint64_t, Held> m_held;
};
inline constexpr std::uint64_t kLockLinger = 1'500'000;

// The host's backstop to the guests' own restrictions: while the host's V is
// in a restricted moment (a scene, tier 2 and up, or story restrictions on),
// a guest's act on one of the scene's actors is refused: a strike, a
// takedown, a quickhack (its upload and the effects it lands). An actor is
// one of scene replay's cast, or an NPC in a scene that the quest marks
// (IsQuest) or keeps alive (god mode). Each refusal is said in the log at
// most once a second per kind of act, so a burst of quickhack damage ticks
// does not hide the upload's line, nor fill the log.
enum class GuestAct : std::uint8_t { Strike = 0, Takedown = 1, Quickhack = 2 };
inline constexpr std::uint64_t kBackstopLogGapUs = 1'000'000;

struct SceneActor {
  bool cast{};    // scene replay casts it in the scene the host announces
  bool quest{};   // the quest marks it (GameObject.IsQuest)
  bool kept{};    // god mode keeps it alive (Immortal or Invulnerable)
  bool inScene{}; // it is in a scene now (IsEntityInScene)
};
bool IsSceneActor(const SceneActor &npc);

class Backstop {
public:
  struct Verdict {
    bool refuse{};
    bool log{}; // say so now (the first in a second for this act)
    friend bool operator==(const Verdict &, const Verdict &) = default;
  };
  // `moment`: our V (the host's) is in a restricted moment now.
  Verdict Judge(bool moment, const SceneActor &npc, GuestAct act, std::uint64_t nowUs);
  std::uint32_t Refused(GuestAct act) const { return m_refused[Index(act)]; }

private:
  static std::size_t Index(GuestAct act) { return static_cast<std::size_t>(act) % 3; }
  std::array<std::optional<std::uint64_t>, 3> m_loggedUs{};
  std::array<std::uint32_t, 3> m_refused{};
};

// ---- The story system's own rules (Story.reds, TandemStory's natives) ----
//
// Times are the script's seconds (Float), distances metres; floats `float`
// as the script's. Flags are StoryState's (1 braindance, 2 plays as Johnny,
// 8 a private scene, 16 a moment, 32 spectating, 64 to watch, 128 no fast
// travel).

// Every `every` seconds since `last`: our flags and our private scene
// looked at, Johnny and Songbird looked for.
inline constexpr float kFlagsEvery = 0.5f;
inline constexpr float kPrivateEvery = 0.5f;
inline constexpr float kCompanionsEvery = 2.0f;
bool Every(float now, float last, float every);
// Our private scene and listen-in share are looked at every kPrivateEvery,
// and at once when our V's scene tier is not the one last looked at with
// (a scene took or let go of our V: its first line goes the right way, as
// a listen-in line or the story's), and at each look for kClassWait after
// that while a scene holds our V (tier 2 and up) whose class is not known
// yet (`known`; its resource still loading). `tierAt`: when the tier last
// looked at changed.
inline constexpr float kClassWait = 2.0f;
bool PrivateDue(float now, float last, std::int32_t tier, std::int32_t lookedTier, float tierAt,
                bool known);
// A guest drops an autosave queued meanwhile, strictly past this.
inline constexpr float kAutosaveDropEvery = 5.0f;
bool AutosaveDue(float now, float last);

// The world plays this long after the load: the story's ticks act.
inline constexpr float kPlayAfter = 2.0f;
bool Playing(bool playing, float now, float attachedAt);
// Out of a session (`you` 0) or in one, once the world plays.
bool Solo(std::uint32_t you, bool playing);
bool Live(std::uint32_t you, bool playing);
// A join the co-op menu chose (role 2) holds our own story from the load.
bool HoldsEarly(std::uint32_t you, std::int32_t role, bool arriving);
// A session ended before the welcome while that join goes on (its
// SessionStatus states 1 to 4).
bool JoinGoesOn(std::int32_t role, std::int32_t state);

// A new V's opening watched while it joins (Story.reds OpeningTick,
// coop-menu.md, "A new V"): its lifepath's opening runs untouched until it
// lets our V go. Our V is held by it at scene tier 3 or more, with no
// player yet, in a workspot, in a car (the nomad's drive) or under the
// game's own cover (the screen not back: TandemPartyHud.GameCovers).
bool OpeningHolds(std::int32_t tier, bool player, bool seated, bool mounted, bool covered);
// It lets our V go once our V is free this long after it held our V; with
// no sign of it (never held) in kOpeningUnseen s, it is over all the same;
// past kOpeningLong s with our V still held, the arrival is given up once
// (the watch goes on). Seconds since the watch began, rounded.
inline constexpr float kOpeningFreeFor = 2.0f;
inline constexpr std::int32_t kOpeningUnseen = 30;
inline constexpr std::int32_t kOpeningLong = 600;
struct OpeningWatch {
  bool held{};       // it held our V at least once
  float freeSince{}; // since when our V is free (0: held now)
  bool longPast{};   // the arrival given up
};
// A tick's verdict: 0 it goes on; 1 it let our V go; 2 no sign of it in
// kOpeningUnseen s (both over: our quests held, the story joined); 3 it goes
// on past kOpeningLong s (the arrival given up, said once).
inline constexpr std::int32_t kOpeningGoesOn = 0, kOpeningLetGo = 1, kOpeningNoSign = 2,
                              kOpeningGoesLong = 3;
std::int32_t OpeningStep(OpeningWatch &watch, bool held, float now, float since);

// The host's scene tier as a guest lives it: a private scene, the host away
// from its body or our V in another world: 1 (no scene here); playing as
// Johnny or in a braindance: a cinematic (4) at least.
std::int32_t GuestTier(std::int32_t hostFlags, std::int32_t hostTier, bool hostAway, bool ourAway);
// Near the host's V (kHoldNear) its scene holds ours: weapons lowered from
// tier 3, invulnerable from tier 4; its story effects are worn too.
// (kept kHoldLeave further: our V on that line had them on and off).
inline constexpr float kHoldNear = 30.0f;
inline constexpr float kHoldLeave = 5.0f;
bool NearHost(float distance);
bool HoldsCombat(float distance, std::int32_t tier);
bool HoldsGod(float distance, std::int32_t tier);
// The records held, as indices of the script's list (0 NoCombat, 1
// Invulnerable, 2 NoMovement, 3 NoCameraControl), in its order; watching
// the host's moment, our V is parked, still and safe.
std::vector<std::int32_t> HoldsFor(float distance, std::int32_t tier, bool watching);
// Far (kOfferFar, or not drawn) from the host's cinematic: offered to join.
// 0 as it is, 1 offered, 2 closed (no cinematic, or watching it).
inline constexpr float kOfferFar = 100.0f;
std::int32_t JoinOffer(std::int32_t tier, bool watching, float distance);

// ---- The posture (docs/architecture/story-coop.md, "The model") ----
//
// A guest's posture towards the host's story, and the one offer on its key:
// the single rule the scripts ask (TandemStory.PostureUpdate, four times a
// second, Spectate.reds). InMoment, Spectator, HoldsFor and JoinOffer above
// are its parts: nothing else asks them.
//   Free:      its own V, anywhere; no moment of the host's near it.
//   InMoment:  its own V and eyes, wearing the host's restraints (InMoment).
//   Watching:  its V parked, the host's camera (Spectator's reasons).
enum class Stance : std::uint8_t { Free = 0, InMoment = 1, Watching = 2 };
// What the key (Choice1) offers now; one at a time, the first that holds:
// StopWatching while we watch, LeaveCamera while we look through a scene's
// camera (Scenes.reds), then Join (JoinOffer: far from the host's
// cinematic, once a scene, never across a gate our story keeps closed),
// Place (a place to watch a staged scene from, once a scene) and Eyes (the
// host's eyes in a conversation we share). One that waits behind another is
// not counted as shown: it comes up when the key is free.
enum class Offer : std::uint8_t {
  None = 0,
  Join = 1,
  Place = 2,
  Eyes = 3,
  StopWatching = 4,
  LeaveCamera = 5
};
// A place to watch from is offered beyond the staged scene's actors by
// kPlaceBeyond, within kPlaceWithin of its middle (on the ground plane), to
// a V on foot (taking it is a teleport, which a vehicle's seat holds against).
inline constexpr float kPlaceBeyond = 4.0f;
inline constexpr float kPlaceWithin = 60.0f;
// A join offer the player lets pass this long (host clock) is spent for its
// scene: what waited behind it on the key (a place to watch from, the
// host's eyes) comes up. Before 2026-12-14 an ignored join stayed up the
// whole cinematic and the place was never offered (pass 3, read offline).
inline constexpr std::uint64_t kJoinOfferForUs = 20'000'000;

struct PostureInput {
  // Spectator's (its `chosen` is the posture's own: what is given is not read).
  SpectateInput watch;
  // The moment's area (InMoment), beyond what `watch` says.
  bool away{};         // our V or the host's is away from its body
  std::uint8_t tier{}; // the host's scene tier as heard, private scenes included
  bool restricted{};   // the host has story restrictions on
  bool staged{};       // scene replay knows where the scene is staged
  proto::Vec3 anchor;  // the staging area's middle
  float radius{};      // its actors' farthest distance from it
  // The holds and the join offer (the script's values).
  float distance{-1.0f};    // from our V to the host's (below 0: not drawn)
  std::int32_t guestTier{}; // the host's tier as a guest lives it (GuestTier)
  bool gate{};              // a gate our own story keeps closed lies between
  // The place to watch from (scene replay, Scenes.reds).
  bool sceneOn{};            // the host's scene is replayed here
  std::int32_t sceneTier{};  // its tier
  std::uint32_t scenePlay{}; // which play of a scene (a new one is offered anew)
  bool sceneCamera{};        // we look through the scene's camera
  bool finishing{};          // our own eyes are coming back behind the curtain
  std::uint64_t nowUs{};     // the host clock (the join offer's time up)
};

struct PostureAnswer {
  Stance stance{};
  Spectator::Change change{};      // watching starts or stops now
  Spectator::Why why{};            // why we watch
  bool inMoment{};                 // in the host's moment, from our own V
  bool inMomentChanged{};          // ... since the last answer
  bool beside{};                   // where its moment is, whether or not one is on
  std::vector<std::int32_t> holds; // HoldsFor's
  Offer offer{};
  bool joinGated{};  // the join was not offered for a gate between (said once)
  bool joinLapsed{}; // the join offer was let pass (kJoinOfferForUs), now (said once)
};

class Posture {
public:
  const PostureAnswer &Update(const PostureInput &in);
  const PostureAnswer &Answer() const { return m_answer; }
  // What holds our V that was only offered the host's eyes (`asked`: the
  // script's, it does not look yet): it is no spectator. Its weapons down by
  // the host's scene, its hands free anywhere else.
  std::vector<std::int32_t> Holds(bool asked) const;
  // The key was pressed on `offer` and it was done (a join under way, the
  // place taken, the host's eyes chosen): it is closed; Eyes makes the
  // choice Spectator's reason (g) until "Stop watching" or the moment's end.
  // Not the offer on the key now: nothing.
  void Taken(Offer offer);
  // The player pressed "Stop watching".
  Spectator::Change Leave();
  // The session is over or the host vanished: not watching, no offer.
  Spectator::Change Lift();
  // Our restrictions were lifted (the session's end, a load): out of the
  // moment until the next answer.
  void LeaveMoment();
  // Our game loaded a save inside the session (Spectator::Reload,
  // Restrictions::Reload): free until the next answer, which says in the
  // moment or the watch's start again; the offers shown stay shown.
  void Reload();
  const Spectator &Watch() const { return m_spectator; }
  bool InMoment() const { return m_inMoment; }
  bool Chosen() const { return m_chosen; }

private:
  Spectator m_spectator;
  PostureAnswer m_answer;
  bool m_inMoment{};
  bool m_held{};                        // the scene's holds were on
  std::vector<std::int32_t> m_standing; // the holds of one that does not look
  bool m_moment{};                      // the host's moment was on at the last answer
  bool m_chosen{};                      // the player chose the host's eyes
  bool m_joinShown{};                   // offered (or gated) for this scene
  bool m_joinOpen{};
  std::uint64_t m_joinSinceUs{}; // when the join offer came up
  bool m_placeShown{};           // offered for this play
  bool m_placeOpen{};
  std::uint32_t m_scenePlay{};
};
// A change of the host's journal near it is one we take part in
// (kNearMetres, the reward rule's reach).
bool TakesPart(float distance);

// Our story flags. The moment, its watch and the travel lock are the
// host's; spectating a guest's.
std::int32_t OurFlags(bool braindance, bool johnny, bool inPrivate, bool host, bool moment,
                      bool watch, bool watching, bool travelLocked);
// The host's flags changed: what is said, in order (0 plays as Johnny, 1 V
// again, 2 in a braindance, 3 its quest blocks fast travel, 4 free again).
std::vector<std::int32_t> HostFlagNews(std::int32_t before, std::int32_t flags);
// Our V's scene is private: forced (test), or it holds our V (tier 2 and
// up) and is a romance (3) or listed private in tandem.ini (4); its class
// unknown (0), it stays as it was. A minor one (2) is listened in
// (listen::ShareOf, scene-replay.md §14), not private.
bool PrivateScene(bool forced, std::int32_t tier, std::int32_t kind, bool inPrivate);
// Our V undressed by its quest (the game's UndressPlayer event, until its
// DressPlayer: InvisibleSceneStash, final.reds 2.51:511356) in a scene that
// holds it (tier 2 and up) is private while it lasts, whatever the scene's
// class or cast: a romance's night inside a crowded scene (Panam's, River's,
// Meredith's in a main quest's), a home's shower. No scene is named
// (story-audit.md, finding 4). Out of a scene it is nothing: a quest that
// never dresses V again does not close its every moment.
bool PrivateUndressed(bool undressed, std::int32_t tier);
// The credits roll on our game (the ending's final boards, the base
// game's or the expansion's): a game in a session leaves it, the host's
// ending it for all, so that its guests go home by the trip home as at any
// leave (story-coop.md, decision 5). After them the game goes to the main
// menu, which detaches no player (a host kept hosting from it), or loads
// the save before the point of no return under the session.
bool CreditsEndSession(bool credits, bool inSession);
// Arriving in a moment (story-coop.md decision 6, plan 6): where a guest
// the co-op menu's join brings to the host lands behind the fast travel's
// loading screen, decided before it goes. Into the host's moment of tier 2
// and up whose scene is staged here: at the scene's edge (scene::WatchSpot
// from the spot behind the host: beside it, out of its line of sight to the
// actors, facing them), within kArriveEdgeMetres of the host, in the moment
// from its own V; else kArriveBehindMetres behind the host, its way. Into a
// moment only the host's view shows (tier 5 and up, or kStoryWatch), with
// watching on (`spectate`: tandem.ini spectate): watching from the loading
// screen's end (`watch`: the curtain over it until the watch begins,
// Travel.reds).
inline constexpr float kArriveBehindMetres = 2.f, kArriveEdgeMetres = 20.f;
struct ArrivalAnswer {
  proto::Vec3 spot;
  float yaw{}; // the way it faces (forward is +Y turned by the yaw)
  bool edge{}; // at the staged scene's edge
  bool watch{};
};
ArrivalAnswer Arrival(const proto::Vec3 &host, float hostYaw, std::uint8_t hostTier,
                      bool hostMoment, bool hostWatch, bool spectate,
                      const proto::SceneState &scene);
// A timed dialogue hub (the game's own timer, ListChoiceHubData.timeProvider):
// the host sends when its timer began on the host clock, `progress` (0 to 1)
// of `seconds` run at `nowUs` (proto::ChoiceHub::timedStartUs); a guest
// shows the same timer at the share of it run by `nowUs` (0 to 1; 0 when
// not timed or not begun, 1 once it ran out).
std::uint64_t TimedStart(float seconds, float progress, std::uint64_t nowUs);
float TimedProgress(float seconds, std::uint64_t startUs, std::uint64_t nowUs);
// The game's choice widget has not drawn our hub, or the others' marks on
// it, for `waited` seconds, for the reason `why`
// (dialogWidgetGameController.TandemMarks: -1 no choice widget, 1 no hub of
// that id, 2 its options never spawned, 3 the hub's own widget hidden, 4 the
// widget hidden): a failure to register (fallback `choice widget`) once
// kChoiceDrawGrace has passed. The widget hidden (a menu, the HUD off) or
// the hub hidden by it (another hub's turn) is the game's choice, never one;
// options spawn asynchronously, a frame or two.
inline constexpr float kChoiceDrawGrace = 3.f;
bool ChoiceDrawFailed(std::int32_t why, float waited);
// Objectives a guest can read (story-coop.md plan 5, proto::QuestObjectives).
// The host's set is news to send: a counter or a pin added, gone or another
// (its phase, NPC, variant), a pin on no NPC moved kPinMoveMetres, one on an
// NPC kPinNpcMoveMetres (a guest that has the proxy follows it itself).
inline constexpr float kPinMoveMetres = 5.f, kPinNpcMoveMetres = 25.f;
bool ObjectivesNews(const proto::QuestObjectives &sent, const proto::QuestObjectives &now);
// A guest and the host's pin: the game's own pin of that objective resolves
// within kPinSameMetres of the host's (`ownDistance`, -1: none or nowhere):
// nothing of ours (kPinOwn); else ours, on the NPC's proxy when we have it
// (kPinOnProxy), else where the host's is (kPinAtPlace). Ours takes the
// game's own pin's tracking (MappinSystem.SetMappinTrackingAlternative).
inline constexpr float kPinSameMetres = 10.f;
inline constexpr std::int32_t kPinOwn = 0, kPinOnProxy = 1, kPinAtPlace = 2;
std::int32_t PinFor(bool proxyHere, float ownDistance);
// A pin of ours the game lost: MappinSystem's requests wait in a queue of
// 4096, and one made while it is full (a save loading with many map markers)
// is dropped although it has an id (research ui.md §13.461). Lost when the
// game has no such mappin (`found`) kPinLostSeconds after we asked; asked
// again kPinAgain times in all for one pin (`again`: those made so far), each
// wait twice the one before (1, 2, 4, 8, 16 s: a queue full for long).
inline constexpr float kPinLostSeconds = 1.f;
inline constexpr std::int32_t kPinAgain = 5;
bool PinLost(bool found, float since, std::int32_t again);
// Our game passed a point of no return: its quest system ran a checkpoint
// flagged pointOfNoReturn (`checkpoint`: questCheckpointNodeDefinition, the
// save the game loads after an ending; research story.md §13.389), or it
// showed the prompt of the ending's rewards (`prompted`,
// ShowPointOfNoReturnPromptEvent; story-audit.md, finding 6). A host in a
// session tells its guests, once (proto::NoReturn), that the ending follows
// and its credits send them home: the `how` to send, the checkpoint's before
// the prompt's (it is the passing itself); 0, nothing to tell. A guest's
// game never runs the ending; solo, nothing of ours.
std::uint8_t TellNoReturn(bool checkpoint, bool prompted, bool host, bool inSession);
// Whether a lock on our own fast travel (FastTravelSystem's list, by its
// reason) holds a join of another player: a regroup's offer, being taken
// along, a player's map marker. A moment that passes always does (InCombat,
// InVehicle, PreventionSystem, the phone's PhoneCall_Restriction: the game's
// own, final.reds 2.51:232261, :62349, :141864). Any other reason is a
// quest's: it holds unless our own story waits in the session (a frozen
// guest's), where the quest that put it never runs to lift it: a far guest
// saved inside a mission could never join the host a quest teleported away
// (story-audit.md, finding 7). The arrival ignores it the same way.
bool JoinHeldBy(std::string_view reason, bool storyFrozen);
// A move of our V with a full screen over our world (docs/architecture/
// travel.md, "Screens"): a shop, a ripperdoc, a stash, the hub menu or any
// other menu (`menu`: UI_System.IsInMenu), or a shop's stop of our world's
// time left with no screen up (`stopLeft`: VendorStash). A far move hides
// the screen behind its loading screen without its close, and the shop's
// stop stays (pair-listen-guest, 2026-12-22; research time.md §13.442).
//   kMoveGo    nothing over our world: go;
//   kMoveClear only the stop left: given back first, then go;
//   kMoveWait  a screen up and the move can wait (a join, being taken along,
//              the strand's way back, a race's grid, a watch's step), or a
//              close asked `closing` seconds ago (-1: none) and not yet
//              kScreenCloseSeconds: not now, asked again next tick;
//   kMoveClose a screen up and the move cannot wait (a respawn, a scripted
//              kill, a landing's put-back): the screen's own close asked;
//   kMoveForce the close asked kScreenCloseSeconds ago and the screen still
//              up (a breach, an arcade and the pause menu refuse it): the
//              move goes over it, a fallback.
inline constexpr float kScreenCloseSeconds = 3.f;
inline constexpr std::int32_t kMoveGo = 0, kMoveWait = 1, kMoveClose = 2, kMoveClear = 3,
                              kMoveForce = 4;
std::int32_t MoveOverScreen(bool menu, bool stopLeft, bool urgent, float closing);

// The journal (gameJournalEntryState: 0 Undefined, 1 Inactive, 2 Active, 3
// Succeeded, 4 Failed; -1 not in our game). Undefined, Inactive and not in
// our game are the same to the game.
bool SameState(std::int32_t now, std::int32_t before);
// Another pass of the put-back: the last changed something, kPasses at most.
inline constexpr std::int32_t kPasses = 4;
bool AnotherPass(std::int32_t changed, std::int32_t passes);
// The put-back in three phases a pass (research story.md §13.99, the
// engine's rules): 1 every entry that was Active set Active (and one that
// was Failed and is Inactive now, Active first: Failed is refused there),
// each climbing its ancestors; 2 every entry that was Inactive or Undefined
// set Inactive, which moves nothing else; 3 every entry that was Succeeded
// or Failed set so, deepest first, which ends only the Active descendants
// it reaches through Active children. So a finished quest keeps an Active
// entry below an Inactive one, as the game leaves them (a phase never
// reached with a pin or an objective still Active under it): set parents
// first, that entry's Active climbed through the Inactive one and undid the
// quest's end, which the next pass ended again (mq014_zen's 01_hook on
// every leave, 2026-12-22). The state to set in `phase` (-1: none then).
inline constexpr std::int32_t kPutBackPhases = 3;
std::int32_t PutBackStep(std::int32_t phase, std::int32_t now, std::int32_t before);
// What else one change of an entry now `now` to `want` moves (its states
// before are kept too, so they go back): kMovesAncestors (Active climbs
// every ancestor below the root folder), kMovesActiveBelow (Succeeded and
// Failed end the Active descendants reached through Active children),
// kMovesChoices (a phone choice group made Active makes its choices
// Active), kMovesSiblings (a phone choice taken, Succeeded, fails the
// others of its group). `choice`: 0 neither, kChoiceGroup, kChoiceEntry.
// Nothing when the state is already `want` (the engine changes nothing).
inline constexpr std::int32_t kMovesAncestors = 1, kMovesActiveBelow = 2, kMovesChoices = 4,
                              kMovesSiblings = 8;
inline constexpr std::int32_t kChoiceGroup = 1, kChoiceEntry = 2;
std::int32_t MovesOnSet(std::int32_t want, std::int32_t now, std::int32_t choice);

// What of the host's story is still in our game (core/progress.hpp's bits):
// 1 its journal, our story on hold, our lock or its quest props; 16 what we
// hold for its scenes.
std::int32_t LeftOver(bool saveLocked, bool frozen, std::int32_t touched, bool ownTracked,
                      std::int32_t items, bool holdCombat, bool holdGod, std::int32_t effects);

// A reward a moment ago (kRewardWindow; a clock gone back: not).
inline constexpr float kRewardWindow = 10.0f;
bool Recent(float now, float at);
// Our own story's reward is checked against the ledger: a session chosen
// (solo is vanilla), not in it, the quest that moved last known and recent.
bool OwnRewardKnown(bool storyOn, bool inSession, std::uint32_t lastQuest, float now, float at);

// The guest's quest freeze (plugin engine/quests.cpp, story.md "A guest's
// own story waits"): what a phase is to it. The story and the quests are the
// host's; what is repeatable or open-world is anyone's (the user,
// 2026-12-06). World: the open world, V's homes; Gig: the street stories
// (the fixers' gigs, Night City's and Dogtown's): each by the exception
// file's `phase` lines (tandem/exceptions.hpp, openworld::ClassOf);
// Activity: the NCPD scanner's activities, the combat and dynamic events;
// Characters: the side characters' presence and default dialogues
// (base\quest\default_dialogs.questphase: their spawn sets, their
// conversations with our V); Story: the rest.
enum class FreezePhase : std::uint8_t {
  World = 0,
  Gig = 1,
  Activity = 2,
  Characters = 3,
  Story = 4
};
// What a node is to the freeze, by its engine class (read only in the
// side characters' phase). WritesStory: what the host's story keeps for a
// guest (a journal entry, a phone contact or call, a map pin);
// Conversation: a scene the character would play with our V that is a
// quest's (conversations::MayRun false: tandem/conversations.hpp);
// OwnConversation: one our V may have (repeatable, or its quest options
// closed on our game).
enum class FrozenNode : std::uint8_t {
  Plain = 0,
  WritesStory = 1,
  Conversation = 2,
  OwnConversation = 3
};
// What a journal node of the side characters' phase is, by the journal path
// it names: a named vendor's service point (`points_of_interest/
// service_points/<shop>`, its shop's map icon, set active as V comes near,
// often just before his conversation: the Japantown junk shop's node 6) is
// none of the story's, Plain, as tools/archive/conversations.py counts it;
// any other WritesStory. Every one of the 43 in 2.51's file is a service
// point's (research story.md §13.245).
FrozenNode CharacterJournal(std::string_view journalPath);
// Whether a node of such a phase runs on a frozen guest. `grouped`: the
// host's world leads our gigs (SetApart: grouped with it); `activitiesGrouped`:
// the world that leads where we stand is another's (openworld::LeadOf). A
// guest's characters stand as its own surroundings do (their spawn sets:
// Viktor at his clinic, research story.md §13.245); their story writes wait
// as the story's; a conversation of theirs that is ours to have starts where
// our world leads (apart from the host, or leading: near it, the character is
// the host's, a proxy, and a vendor's shop opens through its Trade prompt);
// a quest's never (the user, 2026-12-06).
bool RunsFrozen(FreezePhase phase, FrozenNode node, bool grouped, bool activitiesGrouped);
// Whether a refused node's signal is held, to be given back as the freeze
// ends (false: dropped). A character's conversation is not given back: run
// after the session, it would start where its character may be gone; the
// game starts it again as our V comes back (its distance conditions).
bool HeldFrozen(FreezePhase phase, FrozenNode node);
// Whether a held signal is still given back: `heldOn`, its node's instance
// in its phase when it was held, `now`, at its give-back (0: none; the
// phase's node map, research story.md §13.438). A latent node (a spawn,
// scene, game or UI manager's, a pause condition, a vehicle's, a deletion
// marker...) keeps an instance while it waits. The engine wakes such a node
// again and again, one wake held; once the freeze ends, its own wake may
// come first and finish it (or start it again): the held one is then run
// already. Given back only to the instance it was held on, none included.
// `finish`: a signal that finishes its node's instance and reads it
// unchecked (a spawn manager's `Nothing`: given back with none, it read the
// instance gone, story-dial-guest 2026-12-22, a crash): never given back
// without one, whatever was read as it was held.
bool GiveBackStill(std::uint64_t heldOn, std::uint64_t now, bool finish);
// What a phase node (questPhaseNodeDefinition: it starts a phase) is to the
// freeze: `own`, its phase's class, unless that is the story's; then
// `started`, the class of the phase it starts (Story when that one is in no
// list). Phantom Liberty's ep1_open_world is in no list and starts Dogtown's
// community and gate behind Dogtown's unfreezing trigger: refused as the
// story's, they never ran on a guest (openworld-dogtown, 2026-12-06).
FreezePhase StartedPhase(FreezePhase own, FreezePhase started);
// What a phase is by the listed phases at or above it, each by the length
// of its node path (-1: none above): the open world's first, then an
// activity's, a gig's, the side characters'; none, the story's. `quest`: a
// quest's phase the open world starts (the exception file's `phase …
// story`): it and everything under it is the story's again, but for a
// listed phase deeper still. The open-world fixes phase starts the whole
// of mq059 and, through Glen's fixes, mq044's main phase: a frozen guest
// ran its own copy of both beside the host's (story-audit.md, finding 5).
FreezePhase OwnerBelow(std::int32_t world, std::int32_t activity, std::int32_t gig,
                       std::int32_t characters, std::int32_t quest);
// A router: a phase otherwise the story's whose graph only gates the open
// world, read from the game's data as it runs (no phase named, so an
// expansion's are found as Phantom Liberty's ep1_open_world is): its own
// nodes run on a frozen guest, each phase it starts is classed by itself.
// The node classes (RTTI names) a router's graph may hold: flow (input,
// output, pauses and conditions on facts or triggers, hubs, logic gates,
// deletion markers), phase starts, and the world nodes and prefab variants
// the open world sets from facts. None that writes the story, acts on a V
// or switches a community (journal, phone, pins, facts, scenes, rewards,
// items, events, the game's managers, spawners). Mirrored by
// tools/archive/worldstate.py GATING_NODES (the host's world's router gates).
inline constexpr std::array<std::string_view, 10> kGatingNodes{
    "questInputNodeDefinition",          "questOutputNodeDefinition",
    "questPhaseNodeDefinition",          "questPauseConditionNodeDefinition",
    "questConditionNodeDefinition",      "questLogicalHubNodeDefinition",
    "questLogicalAndNodeDefinition",     "questLogicalXorNodeDefinition",
    "questDeletionMarkerNodeDefinition", "questWorldDataManagerNodeDefinition",
};
// One node of a phase's graph, as the plugin reads it: of a kGatingNodes
// class; a phase node starting a phase resource, and that phase's class.
struct GraphNode {
  bool gating{};
  bool startsResource{};
  FreezePhase started{FreezePhase::Story};
};
// Whether a phase is a router by its graph's nodes: every one of a gating
// class, and (a resource's phase) one starting a phase that is not the
// story's; an inline phase a router's node starts needs only the first
// (it is the router's own). Empty or unreadable: not one.
bool Router(std::span<const GraphNode> nodes, bool inlinePhase);
// What a node of a router is to the freeze: a phase node starting a phase
// resource (`startsResource`) is the class of that phase (`started`; Story
// when it is in no list: it waits); any other node of a gating class (a
// condition on a world fact, a hub, a world toggle, a phase node with an
// inline graph that is a router) is the open world's and runs; one of
// another class (`gating` false: a phase misread as a router) the story's.
// ep1_open_world's pauses on `ep1_active` and
// `ep1_side_content`, refused as the story's, kept Dogtown's vendors,
// encounters, sandbox activities and Mr. Hands' gigs from ever starting on
// a guest whose own Dogtown was shut, grouped with a host whose was open
// (2026-12-06).
FreezePhase RouterNode(bool gating, bool startsResource, FreezePhase started);

// A scene's category as the game files it (scnSceneCategoryTag, the scene
// resource's `sceneCategoryTag`; 2.50 RTTI values): voiceset 0, mainQuests
// 1, sideQuests 2, minorQuests 3, otherQuests 4, dialoguesQuests 5, the
// open world's 6 to 11 (street stories, vendors, dancefloors, city, chats,
// other), holocalls 12, other 13.
inline constexpr std::int8_t kMainQuestScene = 1;
inline constexpr std::int8_t kOtherQuestScene = 4;
inline constexpr std::int8_t kHolocallScene = 12;
// Whether a scene of that category is the story's to a frozen guest: a
// main, side, minor or other quest's, or a holocall. Its talk choices are
// closed on the guest while the freeze lasts, wherever it was started
// (plugin engine/storychoices.cpp): a quest's scene waits in the world from
// the guest's own save (Fool on the Hill's talk with Viktor, loaded with the
// save, offered at his clinic: pair-listen-vendor, 2026-12-06), before any
// freeze could refuse its start. A side character's default dialogue
// (dialoguesQuests: tandem/conversations.hpp), the open world's, a gig's
// (the street stories') and the rest are not the story's.
bool StoryScene(std::int8_t category);

// Text replies need no arbiter here: the host applies them in the order
// they arrive, on its game thread, and a reply whose choice entry is no
// longer Active (another reply won) is dropped there (Story.reds).
} // namespace tandem::story
