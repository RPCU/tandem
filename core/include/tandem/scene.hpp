#pragma once

// Scene replay, the parts that need no game (docs/architecture/scene-replay.md).
//
// The host's game runs every story scene. Its guests never play their own
// copy: they are told that a scene is on and where, which of the host's NPCs
// act in it, how each actor's body is posed, and which line is spoken since
// when. Here: what the host says from what its game samples (Stage), what a
// guest does with what it hears (Replay: cues for the game), and where a
// guest's own V may stand to watch (WatchSpot, KeepOut).

#include "tandem/consistency.hpp"
#include "tandem/protocol.hpp"

#include <array>
#include <cstdint>
#include <map>
#include <optional>
#include <span>
#include <vector>

namespace tandem::scene {
// ---- host ----

struct ActorSample {
  proto::NpcId npc{};
  proto::Vec3 position;
  std::uint8_t flags{}; // proto::kActor*
};

// Something an actor (or a V) holds in the scene, as the host's game sees it.
// `key` is the host's own name for it (the item's entity, or the holder and
// its hand): the same thing keeps its prop number while it changes hands.
struct PropSample {
  std::uint64_t key{};
  std::uint64_t record{};
  proto::NpcId holder{};
  proto::PlayerId holderPlayer{};
  bool leftHand{};
  // Its grip (GripOf): where it sits against the hand's slot, if measured.
  bool gripped{};
  proto::Vec3 grip;
  proto::Quat gripRotation;
};

// An item entity of the scene that nobody holds, where it is. `key` as a
// PropSample's.
struct PlaceSample {
  std::uint64_t key{};
  std::uint64_t entity{};     // its template's resource path hash
  std::uint64_t appearance{}; // CName hash
  proto::Vec3 position;
  proto::Quat orientation;
};

// A scene with no name: the host's V is in one, but no quest node of a
// scene ran lately (the hook is out, the scene is not a quest's, or its node
// ran longer ago than the plugin looks back).
inline constexpr std::uint64_t kUnnamedScene = 1;

// A fade the host's quest began (questSetFadeInOut_NodeType), as the quest
// hook saw it run.
struct FadeSample {
  bool in{};                           // back to the picture (else to `color`)
  std::array<std::uint8_t, 4> color{}; // RGBA
  float seconds{};
};

// What the host's game knows now (sampled a few times a second).
struct HostSample {
  std::uint64_t scene{}; // the scene resource playing (0: none; kUnnamedScene)
  bool isPrivate{};      // a private scene: never announced
  // Its class (private or not) is not known yet: not announced for up to
  // kClassWaitUs from its first sample (Stage::Update).
  bool classPending{};
  std::uint8_t tier{}; // the host V's GameplayTier
  float rate{1.f};     // the scene's time against the clock (fast-forward: > 1)
  bool held{};         // its time waits (a choice hub)
  proto::Vec3 host;    // the host's V
  float hostYaw{};
  std::vector<ActorSample> actors;
  std::vector<PropSample> props;
  std::vector<PlaceSample> placed;
  // The scene system's section the host's scene entered last (its CName
  // hash; 0: none heard) and when, host clock (0: now).
  std::uint64_t section{};
  std::uint64_t sectionUs{};
  std::vector<FadeSample> fades; // begun since the last sample, oldest first
};

// A scene whose class is not known yet (sample.classPending: the scene
// privacy classifier names the scene whose quest node ran last, and a
// conversation's first node may come a few seconds after it holds V:
// Viktor's, 2.4 s, staged to a guest as the host's story scene,
// pair-listen-host 2026-12-22) is held off this long at most, then
// announced as begun when it was first sampled: what the guest missed
// (its start, a line still running) is caught up, from that many seconds
// in. A scene classified before in the game's run is known at once (the
// classifier's cache): no wait.
inline constexpr std::uint64_t kClassWaitUs = 2'500'000;

// A staging area that moved less than this, and not longer ago than
// kStageEveryUs, is not said again.
inline constexpr float kStageMoveMetres = 0.75f;
inline constexpr std::uint64_t kStageEveryUs = 500'000;
// A prop set down is said again once it moved this far, at most this often.
inline constexpr float kPlaceMoveMetres = 0.03f;
inline constexpr float kPlaceTurnRadians = 0.05f;
inline constexpr std::uint64_t kPlaceEveryUs = 500'000;
// A line hidden this long before its end was cut; later, it just ended.
inline constexpr float kCutSeconds = 0.4f;
// A scene's line held for the next sample (Stage::Line) is said at most
// this long after it began (samples come 4 times a second; none for longer:
// a loading screen, and the line is past).
inline constexpr std::uint64_t kLineHoldUs = 1'000'000;
// A speaker's face is streamed this long after its line.
inline constexpr std::uint64_t kSpeakerTailUs = 500'000;
// A held prop's grip is said again once it moved this much in the hand.
inline constexpr float kGripMoveMetres = 0.01f;
inline constexpr float kGripTurnRadians = 0.05f;

class Stage {
public:
  // What to send for this sample (SceneState, SceneCast, SceneProp,
  // SceneGrip, ScenePlace, SceneSection, SceneLook), in order. A scene is announced at tier 2 and
  // up, or with an actor: at tier 1 (full gameplay) with nobody to show there is nothing to replay.
  // An unnamed sample keeps the play's name; a play with no name takes the first one seen; another
  // name is another play. A scene whose class is pending waits up to kClassWaitUs, its lines held
  // with it; once announced, its play begins when it was first sampled.
  // Then the lines held for it (Line), each said once: with the play
  // announced now, else outside a scene, a V's own line its bark
  // (kVoiceOverhead) when no scene holds the host's V (`sample.scene` 0);
  // none older than kLineHoldUs, none of a private scene.
  std::vector<proto::Message> Update(const HostSample &sample, std::uint64_t hostNowUs);
  // A voiced line begins. Nothing in a private scene (its lines are its
  // own); barks (kVoiceOverhead) and holocalls go at once, as does a line of
  // the scene announced now. A scene's line while none is announced waits
  // for the next sample (Update), which may announce the scene it opens: a
  // V's first line came before its scene's announcement (sampled 4 times a
  // second), was sent outside any scene, and its guest could not find its
  // lipsync clip (pair-same-spot 2026-12-21: `v lipsync`, "its scene is not
  // known here").
  std::optional<proto::SceneLine> Line(std::uint64_t line, proto::NpcId speaker,
                                       proto::PlayerId speakerPlayer, float duration,
                                       std::uint8_t flags, std::uint64_t hostNowUs);
  // Its subtitle went: a cut if that is before its end, else nothing to say
  // (a line still held is not said at all).
  std::optional<proto::SceneLine> Hide(std::uint64_t line, std::uint64_t hostNowUs);
  bool On() const { return m_state.scene != 0; }
  std::uint32_t Play() const { return m_play; }
  const proto::SceneState &State() const { return m_state; }
  // `npc` acts in the scene announced now (its cast as last sent).
  bool Casts(proto::NpcId npc) const;
  // The NPCs that speak a line of the scene now, or did until
  // kSpeakerTailUs ago (their faces are streamed that long).
  std::vector<proto::NpcId> Speakers(std::uint64_t hostNowUs) const;

private:
  bool Speaking(std::uint64_t hostNowUs) const;
  std::vector<proto::Message> Announce(const HostSample &sample, std::uint64_t hostNowUs);
  void SayHeld(const HostSample &sample, std::uint64_t hostNowUs, std::vector<proto::Message> &out);

  proto::SceneState m_state;
  proto::SceneCast m_cast;
  std::vector<consistency::Timed<proto::SceneLine>> m_held; // waiting for the next sample
  std::uint32_t m_play{};
  std::uint64_t m_stagedUs{};
  bool m_private{};
  // A scene to show, not announced yet: since when (0: none), whether it
  // waits for its class now, and how much older than kLineHoldUs a line
  // held for it may be once it is announced.
  std::uint64_t m_firstUs{};
  bool m_waiting{};
  std::uint64_t m_heldGraceUs{};
  std::map<std::uint64_t, proto::SceneLine> m_lines; // spoken now
  std::map<std::uint64_t, proto::SceneProp> m_props; // by the sample's key, as last said
  struct Placed {
    proto::ScenePlace said;
    std::uint64_t saidUs{};
  };
  std::map<std::uint64_t, Placed> m_placed; // by the sample's key
  std::uint32_t m_propCount{};
  std::map<std::uint32_t, proto::SceneGrip> m_grips; // by prop number, as last said
  proto::SceneSection m_section;                     // as last said (section 0: none)
  proto::SceneLook m_look;                           // as last said (play 0: none)
};

// ---- guest ----

// A line that would begin with less than this left is not played; a line
// begun less than kSeekSeconds ago plays from its start (the network's delay
// is not worth a seek).
inline constexpr float kLateSeconds = 0.35f;
inline constexpr float kSeekSeconds = 0.25f;
// A line of unknown length is forgotten after this.
inline constexpr float kUnknownLineSeconds = 30.f;

struct Cue {
  enum class Kind : std::uint8_t {
    Begin,     // a scene is on (state; seconds: how long already)
    Change,    // its staging, rate, tier or flags changed (state)
    End,       // it is over (state.flags & kSceneInterrupted: before its end)
    Actor,     // an NPC acts in it, or its flags changed (actor)
    ActorGone, // it no longer does: the proxy is its own again (actor)
    Voice,     // play the line on its speaker from `seconds` in (line)
    VoiceStop, // stop it (line)
    Prop,      // someone holds a prop, or it changed hands (prop)
    PropGone,  // it is no longer there (prop)
    Place,     // a prop nobody holds is there, or moved (place)
    PlaceGone, // it is no longer there (place)
    Grip,      // a held prop's grip, said or moved (grip)
    Section,   // the scene entered a section (section; seconds: how long ago)
    Look,      // a fade began (look)
  };
  Kind kind{};
  proto::SceneState state;
  proto::SceneActor actor;
  proto::SceneLine line;
  proto::SceneProp prop;
  proto::ScenePlace place;
  proto::SceneGrip grip;
  proto::SceneSection section;
  proto::SceneLook look;
  float seconds{};
};

// A fade-out held at its colour longer than this after its end is let go
// (no fade-in came: the host's quest faded in some way we do not see).
inline constexpr float kFadeHoldSeconds = 10.f;
// What to draw over a watcher's view at a moment: the fade.
struct LookNow {
  float fade{}; // its opacity, 0 to 1
  std::array<std::uint8_t, 3> color{};
};
// The host's SceneLook at host clock `nowUs`: a fade-out goes from clear to
// its colour over its seconds and holds (at most kFadeHoldSeconds), a
// fade-in from its colour back.
LookNow LookAt(const proto::SceneLook &look, std::uint64_t nowUs);

class Replay {
public:
  // A scene message from the host, at this host-clock time.
  std::vector<Cue> Note(const proto::Message &message, std::uint64_t hostNowUs);
  // The session is over or the host is gone: everything stops, every proxy
  // is released.
  std::vector<Cue> Reset();
  // Lines whose time is over are forgotten (no cue: the voice ended itself).
  void Tick(std::uint64_t hostNowUs);

  bool On() const { return m_state.scene != 0; }
  const proto::SceneState &State() const { return m_state; }
  const std::vector<proto::SceneActor> &Cast() const { return m_cast; }
  bool Acts(proto::NpcId npc) const;
  std::size_t Speaking() const { return m_lines.size(); }
  // Seconds since the scene's time 0.
  float Seconds(std::uint64_t hostNowUs) const;
  std::uint32_t Stale() const { return m_stale; } // lines too late to play
  std::size_t Props() const { return m_props.size(); }
  std::size_t Placed() const { return m_placed.size(); }
  // A prop set down in the play now, by its number (null: none).
  const proto::ScenePlace *PlaceOf(std::uint32_t prop) const;
  // An actor (or a V, with npc 0) holds a prop now.
  bool Holds(proto::NpcId npc, proto::PlayerId player) const;
  // A held prop's grip (null: none said).
  const proto::SceneGrip *GripOf(std::uint32_t prop) const;
  // The section the scene is in (section 0: none said) and how long since.
  const proto::SceneSection &Section() const { return m_section; }
  float SectionSeconds(std::uint64_t hostNowUs) const;
  // What to draw over a watcher's view now (nothing while no scene is on).
  LookNow Look(std::uint64_t hostNowUs) const;

private:
  void StopVoices(std::vector<Cue> &out, bool sceneOnly);
  void Leave(std::vector<Cue> &out, std::uint8_t flags);

  proto::SceneState m_state;
  std::vector<proto::SceneActor> m_cast;
  struct Spoken {
    proto::SceneLine line;
    std::uint64_t endUs{};
  };
  std::map<std::uint64_t, Spoken> m_lines;
  std::map<std::uint32_t, proto::SceneProp> m_props;   // held now, by prop number
  std::map<std::uint32_t, proto::ScenePlace> m_placed; // set down now, by prop number
  std::map<std::uint32_t, proto::SceneGrip> m_grips;   // held props' grips, by prop number
  proto::SceneSection m_section;
  proto::SceneLook m_look;
  std::uint32_t m_stale{};
};

// ---- a held prop's grip ----

// A place and an orientation: a slot's or an item's in the world, or one
// against another.
struct Placement {
  proto::Vec3 position;
  proto::Quat orientation;
};
// Host: where `item` sits against the hand's `slot` (both in the world).
// None: farther than proto::kGripMaxMetres (it is no grip), or a slot with
// no orientation.
std::optional<Placement> GripOf(const Placement &slot, const Placement &item);
// Guest: the local transform to give the item's root component so that it
// sits at `wanted` against the slot (the host's grip) when it sits at `now`
// against it with `local` (the component's local transform now): local ·
// now⁻¹ · wanted. The component's parent binding stays as it is.
Placement GripLocal(const Placement &local, const Placement &now, const Placement &wanted);
// Guest: the root component's local transform is still the one set (within
// kGripKeptMetres and kGripKeptRadians): nothing put the item's own back.
inline constexpr float kGripKeptMetres = 0.001f, kGripKeptRadians = 0.002f;
bool GripKept(const Placement &set, const Placement &now);
// Guest: a grip set, checked on the ticks after it (Scenes.reds ApplyGrip).
// Within kGripSitsMetres of the host's: it sits. The item in the hand not
// the one set (another of the same record: the holder's own came back), or
// its local transform not the one set (put back since): set again while
// `setsLeft`. Ours still in place but the item read elsewhere (its world
// transform a frame behind the hand's on a moving holder, or not updated
// yet): read again while `checksLeft`, never set on top of it (a grip set
// from a stale reading is off by it). Then the item's own grip stays: a
// fallback. `off` below 0: the item is not at the hand at all.
inline constexpr float kGripSitsMetres = 0.02f;
inline constexpr int kGripSets = 3, kGripChecks = 4;
enum class GripStep : std::uint8_t { Sits, SetAgain, Again, Fails };
GripStep GripCheck(float off, bool sameItem, bool kept, int setsLeft, int checksLeft);

// ---- the scene's streams share one budget (host) ----

// What the scene's streams (each actor's body, a speaker's face, a body on
// another rig, the camera) may put on a guest's link together, bytes a
// second, each message's own header included (they ride in the datagrams
// the host's V already sends): 80 kbit/s of the 256 a link has
// (docs/architecture/netcode.md, Budget). tandem.ini scene_kbps changes it.
inline constexpr std::uint32_t kSceneBytesPerSecond = 10000;
inline constexpr std::size_t kStreamOverhead = 12;
// No stream goes faster than this, and one that would go slower than
// kSlowestUs is not sent at all (its actor keeps its own animation, as an
// actor nobody streams does): the others get its share.
inline constexpr std::uint64_t kFastestUs = 33'000, kSlowestUs = 500'000;
// A stream nobody offered a frame of for this long has ended.
inline constexpr std::uint64_t kStreamIdleUs = 1'500'000;

// A stream's name: the NPC and which of its rigs (proto::kRig*), or the
// camera.
constexpr std::uint64_t StreamOf(proto::NpcId npc, std::uint8_t part) {
  return std::uint64_t{npc} << 8 | part;
}
// The stream of a rig's float tracks, apart from its bones'.
constexpr std::uint64_t TracksOf(proto::NpcId npc, std::uint8_t part) {
  return std::uint64_t{npc} << 8 | 0x80 | part;
}
inline constexpr std::uint64_t kCameraStream = ~std::uint64_t{0};
// The camera is the picture: it matters more than any one body.
inline constexpr float kCameraWeight = 6.f;
// A speaker's face is where one looks: before a body.
inline constexpr float kFaceWeight = 2.f;
// Its float tracks (wrinkles, blinks): half of it.
inline constexpr float kTracksWeight = 1.f;

// Splits the budget between the streams that are alive: each is served at
// least every kSlowestUs (the heaviest-weighted first, while the budget
// lasts), and what is left over goes by weight. Whatever the number of
// streams and the size of their frames, what Due() lets through stays
// within the budget.
class Pacer {
public:
  explicit Pacer(std::uint32_t bytesPerSecond = kSceneBytesPerSecond) : m_budget(bytesPerSecond) {}
  // A frame of `stream` is there to send at `nowUs`: may it go? `weight`:
  // how much the stream matters (1: an actor near a watcher; less far away,
  // more for a speaker's face and the camera).
  bool Due(std::uint64_t stream, float weight, std::uint64_t nowUs);
  // It went, `bytes` long (the message as encoded).
  void Sent(std::uint64_t stream, std::size_t bytes, std::uint64_t nowUs);
  // The stream's share now, bytes a second (0: not served).
  float Share(std::uint64_t stream) const;
  std::size_t Streams() const { return m_streams.size(); }
  std::size_t Served() const;
  void Clear() { m_streams.clear(); }

private:
  struct Stream {
    float weight{1.f};
    float bytes{160.f}; // a frame of it, smoothed
    float share{};      // bytes a second (0: not served)
    std::uint64_t nextUs{};
    std::uint64_t offeredUs{};
  };
  void Split(std::uint64_t nowUs);

  std::uint32_t m_budget;
  std::map<std::uint64_t, Stream> m_streams;
  std::uint64_t m_splitUs{};
  std::size_t m_splitCount{};
};

// ---- the camera of a cutscene ----

struct CameraView {
  proto::Vec3 position;
  proto::Quat orientation;
  float fov{60.f}; // degrees
  // In the axes of the vehicle it rides in (kCameraRides), not the world's.
  bool rides{};
};
// Host: a view of the world's in the axes of the vehicle at `car`, turned `turn`.
void RideIn(CameraView &view, const proto::Vec3 &car, const proto::Quat &turn);

// Guest: a view that rides, put in our copy of that vehicle. The world and the
// copy are drawn at moments of their own (half a metre apart at 30 m/s for one
// frame, a picture from inside the seat, The Heist 2027-01-02): the camera is set
// ahead by the frames it was seen to trail by, read back from the last picture.
class RideLens {
public:
  // One frame: where our copy is, and where our camera was drawn (both as read
  // now). The view is the world's after it.
  void Put(const proto::Vec3 &car, const proto::Quat &turn, const proto::Vec3 *shown,
           CameraView &view);
  void Clear() { *this = {}; }
  float Lead() const { return m_lead; } // frames

private:
  bool m_have{};
  proto::Vec3 m_car, m_inCar;
  float m_lead{};
};

// How far from its seat our camera was drawn in the copy (for the log: a picture
// from behind the host's back says nothing by itself).
class RideFit {
public:
  // One frame: the copy and our camera as the last picture had them.
  void Seen(const proto::Vec3 &car, const proto::Quat &turn, const proto::Vec3 &shown);
  // Where in the vehicle it is asked to sit now.
  void Set(const proto::Vec3 &inCar) {
    m_inCar = inCar;
    m_have = true;
  }
  struct Said {
    std::uint32_t frames{};
    float mean{}, most{}; // metres
  };
  // Every kFrames frames, once.
  static constexpr std::uint32_t kFrames = 300;
  std::optional<Said> Take();

private:
  bool m_have{};
  proto::Vec3 m_inCar;
  std::uint32_t m_frames{};
  float m_sum{}, m_most{};
};

// Host: is going from `from` to `to` in `seconds` a cut (another shot), not
// a camera that moves?
bool IsCut(const CameraView &from, const CameraView &to, float seconds);
proto::SceneCamera PackCamera(std::uint32_t play, const CameraView &view, bool cut);
CameraView UnpackCamera(const proto::SceneCamera &camera);

// Guest: the host's recent views, drawn a little in the past between the two
// around that moment (a cut is not blended: the view jumps when its time
// comes). The stream stopped: nothing after kStaleUs, the guest's own camera
// comes back.
class CameraTrack {
public:
  static constexpr std::size_t kMaxSamples = 24;
  static constexpr std::uint64_t kStaleUs = 1'000'000;

  // False: older than the newest, or of an earlier play. `arrivalUs`: when it
  // came, on the host clock (0: not known), for what the line takes.
  bool Push(const proto::SceneCamera &camera, std::uint64_t arrivalUs = 0);
  // The view to show at host clock `nowUs`. False: none, or the stream
  // stopped.
  bool At(std::uint64_t nowUs, CameraView &out) const;
  // The view of host clock `momentUs`, whatever the stream's own delay: eyes
  // drawn at the moment the body they look from is drawn at (its transit and
  // jitter are in that body's delay, not in DelayUs). False as At. Past the
  // newest view (a view lost or late) the place goes on as it went, for
  // `carryUs` at most, where it looks held: a body and a car are drawn on
  // so too (sync::Track), and eyes that stood still fell behind their head.
  // A jump is never carried on, its cut told or lost.
  bool AtMoment(std::uint64_t momentUs, CameraView &out, std::uint64_t carryUs = 0) const;
  // The newest view's moment (0: none).
  std::uint64_t NewestUs() const { return m_samples.empty() ? 0 : m_samples.back().timeUs; }
  // How far in the past it is drawn: a frame and a half of the stream, and no
  // less than what keeps the next view on hand (its way here, twice that way's
  // jitter, one interval): short of it the picture held each view, then stepped.
  std::uint64_t DelayUs() const;
  std::uint32_t Play() const { return m_play; }
  std::uint32_t Received() const { return m_received; }
  void Clear();

private:
  struct Sample {
    std::uint64_t timeUs{};
    CameraView view;
    bool cut{};
  };
  std::vector<Sample> m_samples; // oldest first
  std::uint32_t m_play{};
  std::uint32_t m_lastSeq{};
  std::uint32_t m_received{};
  double m_intervalUs{66'000};
  double m_transitUs{}, m_jitterUs{}; // EWMA, alpha 1/16
  bool m_haveTransit{};
};

// ---- where a guest's own V stands ----

// How close a watcher's spot may be to anyone, and the ring's bounds.
inline constexpr float kSpotClearMetres = 1.1f;
inline constexpr float kSpotMinRing = 2.2f, kSpotMaxRing = 7.f, kSpotBeyondActors = 1.6f;

struct Spot {
  bool found{};
  proto::Vec3 position;
  float yaw{}; // facing the scene's middle
};

// A place to watch a staged scene from: on a ring around its middle, on the
// host's side of it but out of the host's line of sight to the actors, clear
// of every body (actors, the host, the other watchers), the nearest such
// place to where our V stands. Not found: the scene has no staging, or no
// place is clear.
Spot WatchSpot(const proto::SceneState &state, std::span<const proto::Vec3> bodies,
               const proto::Vec3 &host, const proto::Vec3 &own);

// Our V stands inside an actor (the scene walked it there): the step, at
// most maxStep long, that takes it out of every body's radius. Zero when
// clear.
proto::Vec3 KeepOut(const proto::Vec3 &own, std::span<const proto::Vec3> bodies, float radius,
                    float maxStep);
} // namespace tandem::scene
