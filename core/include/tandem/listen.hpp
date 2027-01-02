#pragma once

// Listen in when near (docs/architecture/scene-replay.md §14): the parts
// that need no game.
//
// A minor conversation (a vendor, a fixer's chat, a passer-by, a side
// character) is the game's that plays it, host or guest: the scene's owner.
// Players near it listen in: the NPC's and the owner's V's lines from the
// speakers' bodies in each listener's language, the subtitles once, both
// bodies talking. Romance and intimate scenes, and those the player's
// tandem.ini lists private, are never announced. Here: which scenes are
// which (ShareOf), what the owner says from what its game samples (Stage),
// who hears it (Audience, on the host) and what a listener does with what
// it hears (Board: cues for the game, one scene::Replay per owner).

#include "tandem/protocol.hpp"
#include "tandem/scene.hpp"

#include <cstdint>
#include <functional>
#include <map>
#include <optional>
#include <set>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace tandem::listen {
// The scene classes of engine/scenes.hpp (SceneClass), as the script reads them.
inline constexpr std::int32_t kClassNone = 0, // no scene node seen lately, or not loaded yet
    kClassImportant = 1,                      // the story's: the host's scene stage
    kClassMinor = 2,                          // a minor conversation: listened in
    kClassRomance = 3,                        // a romance partner alone, a joytoy: private
    kClassMarked = 4;                         // a `scene … private` exception: private

// The class of the scene that holds our V (tier 2 and up), held until it lets go.
// A conversation of ours says its class as it begins (kClassWait): a minor one
// first met later, or once the scene was the story's, is a street's driven past.
// In the cab to Konpeki one was taken for ours (3 rides of 3, 2027-01-02; the ride
// itself said no class): the moment was over, and the guest stood on the road.
class ClassHold {
public:
  static constexpr float kClassWait = 5.f; // seconds
  std::int32_t Of(std::int32_t tier, std::int32_t kind, float now) {
    if (tier < 2) {
      *this = {};
      return kind;
    }
    if (m_since < 0.f || now < m_since)
      m_since = now;
    if (kind == kClassImportant || (kind == kClassMinor && !m_minor && now - m_since > kClassWait))
      m_story = true;
    m_minor = m_minor || (kind == kClassMinor && !m_story);
    return m_story && kind == kClassMinor ? kClassImportant : kind;
  }

private:
  float m_since{-1.f};
  bool m_story{}, m_minor{};
};

// Whether a scene actor's name names a private actor (tandem.ini
// private_actors; both in any case): as one of its words (runs of letters
// and digits), never inside one. "Judy_holocall" and "FPP_Panam" name judy
// and panam; "driver_01" does not name river (a minor quest's and a gig's
// scenes with two drivers were private: story-audit.md, finding 3).
bool NamesActor(std::string_view actor, std::string_view wanted);

// Who hears what of a listen-in scene, from the speaker's body.
inline constexpr float kSubtitleMetres = 20.f;
inline constexpr float kVoiceMetres = 40.f;
// The host passes an owner's scene to the games whose V is within this of
// its staging (its middle, plus how far its actors stand), until beyond
// kLeaveMetres (so the edge does not flicker).
inline constexpr float kReachMetres = 40.f;
inline constexpr float kLeaveMetres = 50.f;
// The owner says its scene again this often (a game that came near, a lost
// word), and its actors' bodies only while another V is within kLeaveMetres.
inline constexpr std::uint64_t kResayUs = 2'000'000;
// What the actors' bodies of a listen-in scene may take of the owner's link,
// bytes a second (32 kbit/s of the 256 a link has; netcode.md, Budget).
inline constexpr std::uint32_t kPoseBytesPerSecond = 4000;
// An actor further than this from the owner's V is not of the conversation,
// unless it speaks: an NPC in a scene within kSpeakerMetres whose line our
// board shows joins the cast (a vendor behind a counter, a shopkeeper who
// calls V over from her door) and stays in it while within that.
inline constexpr float kActorMetres = 12.f;
inline constexpr float kSpeakerMetres = kVoiceMetres;
// A pick of the owner's hub waits this long for its V's line: a spoken
// option is said as that line, a silent one (no line came) as its text.
inline constexpr std::uint64_t kPickWaitUs = 1'500'000;
// The id of a pick's line: never a string id (their high bit is clear).
constexpr std::uint64_t PickLine(std::uint32_t play, std::int32_t hub, std::int32_t index) {
  return 0x8000'0000'0000'0000ULL | std::uint64_t{play & 0x7fff'ffffu} << 32 |
         (static_cast<std::uint64_t>(static_cast<std::uint32_t>(hub)) & 0xff'ffffu) << 8 |
         (static_cast<std::uint64_t>(static_cast<std::uint32_t>(index)) & 0xffu);
}

enum class Share : std::uint8_t {
  Open,    // not a scene of ours to tell, or the story's (the host's stage)
  Listen,  // a minor conversation: the players near listen in
  Private, // romance, intimate, listed private, or forced: never announced
};

// What the scene that holds our V (tier: its GameplayTier) is to the
// others. `kind`: its class (kClass*); `forced`: cmd story private on;
// `before`: what it was at the last check (a class not known yet, while
// the scene still holds our V, keeps it).
Share ShareOf(bool forced, std::int32_t tier, std::int32_t kind, Share before);

// What a listener does with a line, by its distance to the speaker's body
// (negative: not known). A holocall has no place: neither.
struct Heard {
  bool voice{};
  bool subtitle{};
};
Heard Hears(float metres);

// ---- the owner ----

// The owner samples its conversation every kSampleEvery seconds, and at
// once when its V's scene starts or stops being listened in (`on`, `wasOn`
// at the last sample): the stage is on before the scene's first line.
inline constexpr float kSampleEvery = 0.25f;
bool SampleDue(float now, float last, bool on, bool wasOn);

struct Sample {
  std::uint64_t scene{}; // its resource path hash (0: no listen-in scene now)
  bool held{};           // a choice hub holds it
  proto::Vec3 own;       // our V
  std::vector<scene::ActorSample> actors;
};

class Stage {
public:
  // What to send for this sample (ListenScene): a begin, a change, a resay
  // every kResayUs, the end. Another scene is another play.
  std::vector<proto::ListenScene> Update(const Sample &sample, std::uint64_t hostNowUs);
  // A voiced line of ours shows: its ListenLine, while a scene is on and
  // its speaker is our V (speakerPlayer), an actor of the cast, or an NPC
  // of the last sample within kSpeakerMetres (it joins the cast: TakeRecast).
  std::optional<proto::ListenLine> Line(std::uint64_t line, proto::NpcId speaker,
                                        proto::PlayerId speakerPlayer, float duration,
                                        std::uint8_t type, std::string speakerName,
                                        std::string text, std::uint64_t hostNowUs);
  // Its subtitle went: a cut if that is before its end.
  std::optional<proto::ListenLine> Hide(std::uint64_t line, std::uint64_t hostNowUs);
  // Our V picked option `index` of hub `hub` (its text as our hub showed
  // it): said by Due once kPickWaitUs passed with no line of our V's (a
  // silent option); a line of our V's in that time is the pick, spoken.
  // `speakerName`: our V's name for the listeners. False: no scene.
  bool Pick(std::int32_t hub, std::int32_t index, std::string text, std::string speakerName,
            proto::PlayerId speakerPlayer, std::uint64_t hostNowUs);
  // A silent pick whose wait is over, as our V's line (kListenPicked).
  std::optional<proto::ListenLine> Due(std::uint64_t hostNowUs);
  // A pick was spoken since the last call (our V's line came in its wait).
  bool TakePickSpoken() { return std::exchange(m_pickSpoken, false); }
  // A speaker joined the cast since the last call: the scene to say before
  // its line (the host passes on only the lines of a cast it was told).
  std::optional<proto::ListenScene> TakeRecast() { return std::exchange(m_recast, std::nullopt); }
  bool On() const { return m_state.scene != 0; }
  std::uint32_t Play() const { return m_play; }
  const proto::ListenScene &State() const { return m_state; }
  bool Casts(proto::NpcId npc) const;
  // A line our game shows while a scene is on is the conversation's (said
  // the listen way, never also as the story's subtitle): its speaker is our
  // V, an actor of the cast or one Line would cast (an NPC of the last
  // sample within kSpeakerMetres, room in the cast); or an NPC we do not
  // share (speaker 0, no player) held by a scene (`inScene`) within
  // kSpeakerMetres of our V (`metres`, negative: not known): the
  // conversation's own, voiced by nobody else. Any other NPC's line (a
  // bark, a passer-by's) keeps its own sharing.
  bool Takes(proto::NpcId speaker, proto::PlayerId speakerPlayer, bool inScene, float metres) const;

private:
  // The scene this sample stages for play `play` (its cast, anchor, radius),
  // `speaking` counted as one who spoke (0: none more).
  proto::ListenScene Staged(const Sample &sample, std::uint32_t play,
                            proto::NpcId speaking = 0) const;

  proto::ListenScene m_state;
  Sample m_sample;                   // the last one
  std::set<proto::NpcId> m_speakers; // of this play: kept in its cast
  std::optional<proto::ListenScene> m_recast;
  std::uint32_t m_play{};
  std::uint64_t m_saidUs{};
  std::map<std::uint64_t, proto::ListenLine> m_lines; // spoken now
  std::optional<proto::ListenLine> m_pick;            // waiting for its V's line
  bool m_pickSpoken{};
};

// ---- the host: who hears whose scene ----

struct Where {
  // The session's players (the host's own too).
  std::vector<proto::PlayerId> players;
  // A player's V, if its place is known.
  std::function<std::optional<proto::Vec3>(proto::PlayerId)> position;
  // `viewer`'s game shows `owner`'s world (regions' links).
  std::function<bool(proto::PlayerId viewer, proto::PlayerId owner)> linked;
};

struct Delivery {
  proto::PlayerId to{};
  proto::ListenScene scene; // scene 0: its end, for a player that left the audience
};

class Audience {
public:
  // The owner said its scene (stamped): to whom it goes now, and the end to
  // those it no longer reaches. Its end goes to its whole audience.
  std::vector<Delivery> Said(const proto::ListenScene &scene, const Where &where);
  // Players moved, linked or left: newcomers hear the scene, leavers its end.
  std::vector<Delivery> Moved(const Where &where);
  // The owner left the session: its scene ends for its audience. A player
  // that left is no one's listener.
  std::vector<Delivery> Forget(proto::PlayerId player);
  // Who hears `owner`'s scene now (its lines and its bodies go there).
  std::set<proto::PlayerId> Of(proto::PlayerId owner) const;
  // The owner's scene now casts `npc`.
  bool Casts(proto::PlayerId owner, proto::NpcId npc) const;
  const proto::ListenScene *SceneOf(proto::PlayerId owner) const;

private:
  bool Reaches(const proto::ListenScene &scene, proto::PlayerId viewer, bool already,
               const Where &where) const;
  void Update(proto::PlayerId owner, const Where &where, std::vector<Delivery> &out);

  struct Heard {
    proto::ListenScene scene;
    std::set<proto::PlayerId> listeners;
  };
  std::map<proto::PlayerId, Heard> m_scenes;
};

// ---- a listener ----

struct Cue {
  proto::PlayerId owner{};
  scene::Cue cue; // Begin, Change, End, Actor, ActorGone, Voice, VoiceStop
  // A Voice cue that is the owner's silent pick (kListenPicked): its
  // subtitle only, no voice.
  bool picked{};
  // A Voice cue's subtitle, as the owner's game shows it.
  std::uint8_t type{};
  std::string speakerName;
  std::string text;
};

class Board {
public:
  // An owner's ListenScene or ListenLine, at this host-clock time.
  std::vector<Cue> Note(const proto::ListenScene &scene, std::uint64_t hostNowUs);
  std::vector<Cue> Note(const proto::ListenLine &line, std::uint64_t hostNowUs);
  // The owner left (or its scene is no longer ours to hear).
  std::vector<Cue> Leave(proto::PlayerId owner);
  // The session is over: every scene ends.
  std::vector<Cue> Reset();
  void Tick(std::uint64_t hostNowUs);
  // `owner`'s scene casts `npc` now (its ListenPose is drawn).
  bool Casts(proto::PlayerId owner, proto::NpcId npc) const;
  // `owner`'s scene being listened in: its path hash (0: none).
  std::uint64_t SceneOf(proto::PlayerId owner) const;
  std::size_t Scenes() const;
  std::size_t Speaking() const;

private:
  struct Owned {
    scene::Replay replay;
    std::uint64_t startUs{};
    std::uint32_t play{};
    std::vector<std::uint64_t> picks; // the picks of this play shown
  };
  static void Wrap(proto::PlayerId owner, std::vector<scene::Cue> cues, std::vector<Cue> &out);
  std::map<proto::PlayerId, Owned> m_owners;
};
} // namespace tandem::listen
