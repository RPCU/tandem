#pragma once

// Story sync's queues between the net thread and the game thread
// (scripts/tandem/Story.reds through plugin/src/story_natives.cpp). Kept
// apart from Runtime: the story has its own messages and its own script.

#include "tandem/company.hpp"
#include "tandem/exceptions.hpp"
#include "tandem/guest_call.hpp"
#include "tandem/hostworld.hpp"
#include "tandem/interact.hpp"
#include "tandem/listen.hpp"
#include "tandem/locks.hpp"
#include "tandem/moments.hpp"
#include "tandem/openworld.hpp"
#include "tandem/prefabs.hpp"
#include "tandem/progress.hpp"
#include "tandem/protocol.hpp"
#include "tandem/scene.hpp"
#include "tandem/story.hpp"
#include "tandem/vrecord.hpp"

#include <array>
#include <atomic>
#include <cstdint>
#include <filesystem>
#include <map>
#include <mutex>
#include <optional>
#include <set>
#include <string>
#include <utility>
#include <vector>

namespace tandem::plugin {
// The moment list from the exception list's `moment` lines (exceptions.cpp:
// at plugin load, and again when an entry went stale).
void SetMoments(const exceptions::List &exceptions);

// What the net thread tells the story script.
struct StoryInbound {
  enum class Kind { InSession, Ended, Joined, Left, Message };
  Kind kind{};
  proto::PlayerId player{}; // InSession: us; Joined, Left: who
  proto::PlayerId host{};   // InSession
  proto::Message message;   // Message
};

class Story {
public:
  static Story &Get();

  // Net thread.
  void PushInbound(StoryInbound inbound);
  std::vector<std::pair<proto::Message, proto::PlayerId>> TakeOutbound();

  // Game thread.
  std::vector<StoryInbound> TakeInbound();
  void Send(proto::Message message, proto::PlayerId to = proto::kNoPlayer);

  // Game thread: the session as the story script sees it (from TakeInbound).
  void Note(const StoryInbound &inbound);
  // Game thread: our game loaded a save while the session ran on
  // (Runtime::Start). A guest's own part of the session was its old
  // world's: forgotten, nothing taken off or put back (the world that
  // plays has none of it); the host's sets stay. Our own stages and sets
  // go on: their next samples say what ended with the old world. Any
  // game: no private scene of ours, nobody's pose held (said anew).
  void WorldAnew();
  proto::PlayerId You() const { return m_you; }
  proto::PlayerId Host() const { return m_host; }
  const std::set<proto::PlayerId> &Others() const { return m_others; }

  // Game thread, host: taking part (core/story.hpp), with the guests' V
  // positions from their tracks.
  void QuestMoved(std::uint32_t quest, const proto::Vec3 &host);
  story::Participation::Award Reward(const proto::Vec3 &host);

  // Private scenes (design §2.12). Game thread: our V is in one. Net thread:
  // while it is, our V is sent standing where the scene began and its pose
  // is not sent (FilterLocal: false drops the message).
  void SetPrivate(bool on);
  bool Private() const { return m_private.load(); }
  void FilterLocal(proto::PlayerState &state);
  // Game thread writes, animation threads read: a busy player's puppet
  // shows its own idle, not that player's pose.
  void PausePose(proto::PlayerId player, bool paused);
  bool PosePaused(proto::PlayerId player) const;

  // Scene replay (docs/architecture/scene-replay.md), game thread. Host:
  // what its game samples becomes what its guests are told. Guest: what the
  // host says becomes cues for the script.
  scene::Stage &Stage() { return m_stage; }
  scene::Replay &Replay() { return m_replay; }
  // Listen in (scene-replay.md §14), game thread: our own minor
  // conversation as our game samples it (any game, host or guest), its
  // actors for the next sample, and the others' we hear (cues for the
  // script).
  listen::Stage &ListenStage() { return m_listenStage; }
  std::vector<scene::ActorSample> &ListenActors() { return m_listenActors; }
  listen::Board &Listen() { return m_listenBoard; }
  // The bodies around a scene, as the script lists them (actors, the host's
  // V, the other watchers), for WatchSpot and KeepOut.
  std::vector<proto::Vec3> &Bodies() { return m_bodies; }
  std::vector<scene::ActorSample> &Actors() { return m_actors; }
  // Host: what the scene's actors hold, as the script lists it for the next sample.
  std::vector<scene::PropSample> &Props() { return m_props; }
  // Host: what the scene set down that nobody holds, for the next sample.
  std::vector<scene::PlaceSample> &Placed() { return m_placed; }
  // Host, game thread: the scene system's section our scene entered last
  // (engine/scenelook.cpp), and when on the host clock (section 0: none heard).
  struct HeardSectionNow {
    std::uint64_t scene{}, section{}, atUs{};
  };
  HeardSectionNow &HeardSection() { return m_heardSection; }

  // The watch camera (scene-replay.md, "The watch camera"). Host, game
  // thread: our game's view now, for the guests (the newest only; the net
  // thread takes it). Guest: the host's views as the net thread hears them,
  // and the one to show now (game thread).
  void SubmitCamera(const proto::SceneCamera &camera);
  std::optional<proto::SceneCamera> TakeCamera();
  void PushCamera(const proto::SceneCamera &camera, std::uint64_t hostNowUs);
  bool CameraAt(std::uint64_t hostNowUs, std::uint32_t play, scene::CameraView &out);
  // Guest, spectating: the host's view now, whatever play it is of (a scene
  // or a moment outside one).
  // `momentUs`: the moment the body it looks from is drawn at (0: the stream's
  // own delay).
  bool CameraNow(std::uint64_t hostNowUs, std::uint64_t momentUs, scene::CameraView &out);
  void ClearCamera();
  std::uint32_t CameraReceived();
  // Host, game thread: the last view sampled and when (cuts are told from it).
  scene::CameraView &LastView() { return m_lastView; }
  std::uint64_t &LastViewUs() { return m_lastViewUs; }

  // Story restrictions (docs/architecture/story.md, "Restrictions"), game
  // thread. Guest: the host's set, what our V holds of it (whether it is in
  // the host's moment: the posture's), the removals the script has to make.
  // Host: the set last sent.
  story::Restrictions &Restrictions() { return m_restrictions; }
  std::vector<std::uint64_t> &Removals() { return m_removals; }
  std::vector<std::uint64_t> &Sent() { return m_sent; }
  // Spectating (docs/architecture/story.md, "Spectating"), game thread.
  // Host: its V's scripted moment. Guest: whether it watches it; whether
  // the player turned it off for the session (cmd story spectate off).
  story::HostMoment &Moment() { return m_moment; }
  // Guest: its posture towards the host's story (free, in the moment,
  // watching) and the one offer on its key (story::Posture), and what the
  // script gathered for its next answer (PostureNear, PostureStage).
  story::Posture &Posture() { return m_posture; }
  story::PostureInput &PostureIn() { return m_postureIn; }
  // Guest: in the host's story (story::Company, Company.reds).
  story::Company &Company() { return m_company; }
  // Guest: its seat in the host's calls (Phone.reds), what keeps its V from
  // anything with no reason left (Restrictions.reds). Both stay over a load.
  story::GuestCall &GuestCall() { return m_guestCall; }
  story::Locks &Locks() { return m_locks; }
  // The join was not offered for a gate between (to be said once).
  bool &JoinGated() { return m_joinGated; }
  bool &SpectateOff() { return m_spectateOff; }
  // Host: cmd story spectate on: a test moment.
  bool &TestMoment() { return m_testMoment; }
  // Host: a guest watches through our eyes (its kStorySpectating), moment
  // or not (reason e is no moment of ours): our view goes out meanwhile.
  bool &ViewWanted() { return m_viewWanted; }
  // Host: the moment list (the exception file and tandem.ini, read at load), what
  // it says of our V now (MomentListed, four times a second), the entry that
  // said it, and cmd story moments test's override (None: the list's word).
  moments::List &Moments() { return m_moments; }
  moments::Verdict &Listed() { return m_listed; }
  std::string &ListedBy() { return m_listedBy; }
  std::optional<moments::Verdict> &ListedTest() { return m_listedTest; }
  // Host: the backstop on a guest's acts on the scene's actors.
  story::Backstop &Backstop() { return m_backstop; }

  // Quest prefabs (docs/architecture/story.md, "Quest prefabs"), game
  // thread. Host: the set last sent. Guest: the host's set and what we
  // turned on of it.
  std::vector<std::uint64_t> &PrefabsSent() { return m_prefabsSent; }
  bool &PrefabsSaid() { return m_prefabsSaid; }
  prefabs::Mirror &Prefabs() { return m_prefabs; }
  // Open-world activities (docs/architecture/story.md, "Open-world
  // activities"), game thread. Host: the set last sent. Guest: the host's
  // set, the pins we set, and what the host's set added since (to credit).
  std::vector<std::uint32_t> &OpenWorldSent() { return m_openWorldSent; }
  bool &OpenWorldSaid() { return m_openWorldSaid; }
  openworld::Mirror &OpenWorld() { return m_openWorld; }
  std::vector<std::uint32_t> &OpenWorldAdded() { return m_openWorldAdded; }
  // Host: our running pins (Dogtown's airdrops) as last read, and as last
  // sent (OpenWorldDone.active).
  std::vector<proto::OpenWorldActive> &OpenWorldRunning() { return m_openWorldRunning; }
  std::vector<proto::OpenWorldActive> &OpenWorldRunningSent() { return m_openWorldRunningSent; }
  // The host's world (docs/architecture/story.md, "The host's world"), game
  // thread. Host: what our game read of it. Guest: the host's, and what we
  // noted of our own. Both ends of the trip home and the V's record
  // (progression.md, "The trip home"), kept across loads (one process).
  hostworld::Reader &HostReader() { return m_hostReader; }
  hostworld::Overlay &HostOverlay() { return m_hostOverlay; }
  // Its world nodes and prefab variants (HostWorldNodes): the catalogue's
  // refs as our game resolves them, our world's state as last read (by
  // catalogue index), and the host's word last said (none: not yet).
  hostworld::Keys &WorldKeys() { return m_worldKeys; }
  std::vector<hostworld::Shown> &NodesNow() { return m_nodesNow; }
  std::vector<hostworld::Shown> &VariantsNow() { return m_variantsNow; }
  std::optional<proto::HostWorldNodes> &NodesSent() { return m_nodesSent; }
  progress::Home &Home() { return m_home; }
  // The record in hand: this session's, or the one a loaded V is given
  // (owing until a save holds its gains); its file beside tandem.ini ("":
  // none yet).
  vrecord::Hand &VHand() { return m_vhand; }
  vrecord::Record &VRecord() { return m_vhand.record; }
  std::string &VRecordFile() { return m_vhand.file; }
  // What the loaded save says of the records (the script's persistent
  // fields, told at each load and as they change).
  vrecord::Stamps &VStamps() { return m_vstamps; }
  // The loaded save's own (RecordLoad), and whether they were told since the
  // load.
  vrecord::Stamps &VSaveStamps() { return m_vsaveStamps; }
  bool &VSaveTold() { return m_vsaveTold; }
  // The save this world was loaded from (campaign_natives.cpp WorldLoaded).
  vrecord::SaveSeen &VSave() { return m_vsave; }
  // The stamp the join's save was written with (0: none): the session's
  // record takes it (vrecord::Begin).
  std::uint64_t &VJoinStamp() { return m_vjoinStamp; }
  // The session's record file in force as the last load began ("" none):
  // the bags our V dropped before it are real only if that record is given
  // at this load (progress::OwnBagsReal).
  std::string &VBagsRecord() { return m_vbagsRecord; }
  // What the loaded save says of the trades our V agreed to in sessions
  // before (trade::Lines): the next session's record begins with them.
  trade::Lines &VTradesCarried() { return m_vtradesCarried; }
  // The lockers' items owed by the record given at this load (it goes on in
  // the session: the script's lockers were forgotten at the load, these are
  // kept in every write of it; vrecord::LockerKept).
  std::vector<vrecord::LockerKept> &VLockersCarried() { return m_vlockersCarried; }
  // The held record last said to the player (once a game run each).
  std::string &VHeldSaid() { return m_vheldSaid; }
  // The records not applied on disk, each its own file (read at a load,
  // and as this session's is written): vrecord::Pick, Waiting.
  std::vector<vrecord::Shelved> &VShelf() { return m_vshelf; }
  // The V as loaded (its snapshot, to match the record's baseline).
  vrecord::Snapshot &VLoaded() { return m_vloaded; }
  // The V as it stands on the trip home (read each round of the items'
  // restore) and what is left to set of the record's items.
  vrecord::Snapshot &VActual() { return m_vactual; }
  vrecord::Fix &VFix() { return m_vfix; }
  vrecord::Giving &VGiving() { return m_vgiving; }
  // The host's world applied this session: the leave is the trip home.
  // (Written by the game thread; the net thread reads it as a line is lost.)
  std::atomic<bool> &HostWorldUsed() { return m_hostWorldUsed; }
  // Story gates (docs/architecture/story.md, "Story gates"), game thread:
  // ours as last sent (-1: never), every other player's as heard, and the
  // guest's watch on the host's barriers.
  std::int32_t &GatesSent() { return m_gatesSent; }
  std::map<proto::PlayerId, std::uint8_t> &GatesOf() { return m_gates; }
  gates::Watcher &GateWatcher() { return m_gateWatcher; }
  // Host, game thread: each guest's own gig under way (proto::OwnGig).
  std::map<proto::PlayerId, proto::OwnGig> &OwnGigs() { return m_ownGigs; }

  // Quest interactions (docs/architecture/story.md, "Quest interactions"),
  // game thread. Guest: what the host answered of each object's choices
  // (a known host-only prompt is greyed before it is pressed), our count of
  // questions. Host: each guest's question as it came, and when (the reach
  // check rewinds to it), until our game answers it.
  struct HeldAsk {
    proto::QuestInteract ask;
    std::uint64_t arrivalUs{};
  };
  interact::Known &InteractKnown() { return m_interactKnown; }
  std::uint32_t NextInteractSeq() { return ++m_interactSeq; }
  std::map<std::pair<proto::PlayerId, std::uint32_t>, HeldAsk> &InteractAsks() {
    return m_interactAsks;
  }

private:
  std::vector<proto::PlayerId> GuestsNear(const proto::Vec3 &host) const;

  interact::Known m_interactKnown;
  std::uint32_t m_interactSeq{};
  std::map<std::pair<proto::PlayerId, std::uint32_t>, HeldAsk> m_interactAsks;

  scene::Stage m_stage;
  scene::Replay m_replay;
  listen::Stage m_listenStage;
  std::vector<scene::ActorSample> m_listenActors;
  listen::Board m_listenBoard;
  std::vector<proto::Vec3> m_bodies;
  std::vector<scene::ActorSample> m_actors;
  std::vector<scene::PropSample> m_props;
  std::vector<scene::PlaceSample> m_placed;
  HeardSectionNow m_heardSection; // game thread
  story::Restrictions m_restrictions;
  std::vector<std::uint64_t> m_removals;
  std::vector<std::uint64_t> m_sent;
  story::Backstop m_backstop;
  std::vector<std::uint64_t> m_prefabsSent;
  bool m_prefabsSaid{};
  prefabs::Mirror m_prefabs;
  std::vector<std::uint32_t> m_openWorldSent;
  bool m_openWorldSaid{};
  openworld::Mirror m_openWorld;
  std::vector<std::uint32_t> m_openWorldAdded;
  std::vector<proto::OpenWorldActive> m_openWorldRunning;
  std::vector<proto::OpenWorldActive> m_openWorldRunningSent;
  hostworld::Reader m_hostReader;
  hostworld::Overlay m_hostOverlay;
  hostworld::Keys m_worldKeys;
  std::vector<hostworld::Shown> m_nodesNow, m_variantsNow;
  std::optional<proto::HostWorldNodes> m_nodesSent;
  progress::Home m_home;
  vrecord::Hand m_vhand;
  vrecord::Stamps m_vstamps;
  vrecord::Stamps m_vsaveStamps;
  bool m_vsaveTold{};
  vrecord::SaveSeen m_vsave;
  std::uint64_t m_vjoinStamp{};
  std::string m_vbagsRecord;
  trade::Lines m_vtradesCarried;
  std::vector<vrecord::LockerKept> m_vlockersCarried;
  std::string m_vheldSaid;
  std::vector<vrecord::Shelved> m_vshelf;
  vrecord::Snapshot m_vloaded;
  vrecord::Snapshot m_vactual;
  vrecord::Fix m_vfix;
  vrecord::Giving m_vgiving; // the giving under way: what it may still give
  std::atomic<bool> m_hostWorldUsed{};
  std::int32_t m_gatesSent{-1};
  std::map<proto::PlayerId, std::uint8_t> m_gates;
  std::map<proto::PlayerId, proto::OwnGig> m_ownGigs;
  gates::Watcher m_gateWatcher;
  story::HostMoment m_moment;
  story::Posture m_posture;
  story::Company m_company;
  story::GuestCall m_guestCall;
  story::Locks m_locks;
  story::PostureInput m_postureIn;
  bool m_joinGated{};
  bool m_spectateOff{};
  bool m_testMoment{};
  bool m_viewWanted{};
  moments::List m_moments;
  moments::Verdict m_listed{};
  std::string m_listedBy;
  std::optional<moments::Verdict> m_listedTest;

  std::atomic_bool m_private{false};
  std::optional<proto::PlayerState> m_held; // net thread
  std::atomic_bool m_releaseHeld{false};
  std::array<std::atomic<proto::PlayerId>, 8> m_posePaused{};

  std::mutex m_cameraLock; // the three below
  std::optional<proto::SceneCamera> m_cameraOut;
  scene::CameraTrack m_cameraTrack;
  bool m_cameraCutOwed{};
  scene::CameraView m_lastView; // game thread
  std::uint64_t m_lastViewUs{};

  std::mutex m_lock; // the two queues
  std::vector<StoryInbound> m_inbound;
  std::vector<std::pair<proto::Message, proto::PlayerId>> m_outbound;

  // Game thread only.
  proto::PlayerId m_you{}, m_host{};
  std::set<proto::PlayerId> m_others;
  story::Participation m_participation;
};
} // namespace tandem::plugin
