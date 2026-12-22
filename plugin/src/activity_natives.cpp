// What scripts/tandem/Activities.reds can call: `TandemActivity` static
// functions and the `TandemBusyState`, `TandemSkipEvent` structs. Declared
// on the script side in scripts/tandem/ActivityNatives.reds: keep the two in
// sync (tools/check-natives.py reads both). All of these run on the game
// thread; they only touch the queues of activity.hpp (and combat.hpp's
// outbound one for a race's word). QueueRaceUi and QueueRaceReward may run on
// a job thread (script hooks): they only queue.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "activity.hpp"
#include "combat.hpp"
#include "engine/access.hpp"
#include "engine/scenes.hpp"
#include "engine/workspots.hpp"
#include "runtime.hpp"

#include "tandem/activity.hpp"
#include "tandem/interpolation.hpp"
#include "tandem/races.hpp"

#include <RedLib.hpp>

#include <RED4ext/ResourcePath.hpp>
#include <RED4ext/Scripting/Natives/Generated/Vector4.hpp>
#include <RED4ext/Scripting/Natives/Generated/ent/EntityID.hpp>

#include <algorithm>
#include <array>
#include <cmath>
#include <mutex>
#include <string>
#include <utility>
#include <vector>

namespace tandem::plugin {
namespace {
// The scenes V's homes run their interactions in (shower, bed, coffee, the
// cat, the guitar...): docs/architecture/activities.md, "Apartments". No
// signal of a scene tells them (research apartments.md §13.392): the
// exception file's `scene … home` lines (exceptions.cpp, SetHomeScenes),
// by their path's hash.
std::mutex g_homeLock;
std::vector<std::uint64_t> g_homeScenes;
} // namespace

void SetHomeScenes(const std::vector<std::string> &paths) {
  std::vector<std::uint64_t> hashes;
  hashes.reserve(paths.size());
  for (const auto &path : paths)
    hashes.push_back(RED4ext::ResourcePath(path.c_str()).hash);
  std::lock_guard _(g_homeLock);
  g_homeScenes = std::move(hashes);
}

// A player's activity (proto::Activity; plain fields: the script VM aligns
// struct locals to 8).
struct TandemBusyState {
  std::uint32_t player{};
  std::int32_t kind{};  // proto::ActivityKind
  std::int32_t flags{}; // proto::kActivity*
  std::uint64_t device{};
  std::uint64_t workspot{};
  std::int32_t entry{};
  Red::CName anim{};
  float x{}, y{}, z{}; // kActivityAnchored: where the body is held
  float yaw{};
  float viewX{}, viewY{}, viewZ{}; // a remote view (kind 9): where it is
  std::uint32_t traffic{};         // ... the shared vehicle it drives (0: none)
};
static_assert(alignof(TandemBusyState) <= 8, "the script VM aligns struct locals to 8");

// A time skip, for the scripts (SkipEvent).
struct TandemSkipEvent {
  std::int32_t kind{};   // 1 asked of us, 2 a vote on ours, 3 ended
  std::uint32_t asker{}; // whose request
  std::uint32_t request{};
  std::int32_t reason{};  // proto::SkipReason
  std::int32_t outcome{}; // proto::SkipOutcome (ended)
  std::uint32_t by{};     // the voter (voted), who ended it (ended)
  std::int32_t why{};     // proto::kSkip*
  bool accepted{};        // voted
  std::int32_t fromSeconds{};
  std::int32_t toSeconds{};
};
static_assert(alignof(TandemSkipEvent) <= 8, "the script VM aligns struct locals to 8");

// The workspot an actor plays in (engine::WorkspotRead).
struct TandemWorkspot {
  std::int32_t state{}; // 0 none, 1 found, 2 an instance with no resource, 3 refused
  std::uint64_t path{}; // the workspot resource's depot path hash
  std::int32_t entry{}; // its tree entry
  Red::CName anim{};    // the animation playing
  Red::CName idle{};    // the idle animation
};
static_assert(alignof(TandemWorkspot) <= 8, "the script VM aligns struct locals to 8");

// A street race's note, for the scripts (RaceNote; Races.reds). A heard
// Race comes as a head (part 0) followed by one event per point (part 1:
// x, y, z) and one per standings entry (part 2: who, checkpoint, place,
// flags, ago). Times are `ago`: seconds before now on the host clock (-1:
// none), so no absolute time reaches a script float.
struct TandemRaceEvent {
  std::int32_t kind{}; // 1 heard, 2 our race HUD (arg: vehicleRaceUI), 3 our reward
  std::int32_t part{};
  std::uint32_t player{};
  std::uint32_t starter{};
  std::uint32_t to{};
  std::uint32_t race{};
  std::int32_t raceKind{}; // proto::RaceKind
  std::int32_t arg{};
  std::int32_t checkpoint{};  // our HUD: its maxPosition
  std::int32_t checkpoints{}; // our HUD: its maxCheckpoints
  float metres{};
  float heading{};
  float ago{};
  Red::TweakDBID record;
  std::uint32_t questHash{};
  float x{}, y{}, z{};
  std::uint32_t who{};
  std::int32_t place{};
  std::int32_t flags{};
};
static_assert(alignof(TandemRaceEvent) <= 8, "the script VM aligns struct locals to 8");

namespace {
float AgoOf(std::uint64_t timeUs, std::uint64_t nowUs) {
  if (timeUs == 0)
    return -1.f;
  return timeUs >= nowUs ? 0.f : static_cast<float>(static_cast<double>(nowUs - timeUs) / 1e6);
}

std::uint64_t TimeOf(float ago, std::uint64_t nowUs) {
  if (!(ago >= 0.f))
    return 0;
  const auto back = static_cast<std::uint64_t>(static_cast<double>(ago) * 1e6);
  return back >= nowUs ? 1 : nowUs - back;
}

// A race's lists, staged by the scripts right before SendRace (game thread).
struct StagedRace {
  std::vector<proto::Vec3> points;
  std::vector<proto::RaceEntry> entries;
};
StagedRace &Staged() {
  static StagedRace staged;
  return staged;
}

void AddRace(Red::DynArray<TandemRaceEvent> &out, const RaceNote &note, std::uint64_t nowUs) {
  TandemRaceEvent head;
  head.kind = static_cast<std::int32_t>(note.kind);
  if (note.kind == RaceNote::Kind::Ui) {
    head.arg = note.mode;
    head.checkpoint = note.maxPosition;
    head.checkpoints = note.maxCheckpoints;
    out.EmplaceBack(head);
    return;
  }
  if (note.kind == RaceNote::Kind::Reward) {
    head.record = Red::TweakDBID(note.reward);
    out.EmplaceBack(head);
    return;
  }
  const auto &race = note.race;
  head.player = race.player;
  head.starter = race.starter;
  head.to = race.to;
  head.race = race.race;
  head.raceKind = static_cast<std::int32_t>(race.kind);
  head.arg = race.arg;
  head.checkpoint = race.checkpoint;
  head.checkpoints = race.checkpoints;
  head.metres = race.metres;
  head.heading = race.heading;
  head.ago = AgoOf(race.timeUs, nowUs);
  head.record = Red::TweakDBID(race.record);
  head.questHash = race.quest;
  head.x = race.at.x;
  head.y = race.at.y;
  head.z = race.at.z;
  out.EmplaceBack(head);
  for (const auto &point : race.points) {
    TandemRaceEvent item;
    item.kind = head.kind;
    item.part = 1;
    item.x = point.x;
    item.y = point.y;
    item.z = point.z;
    out.EmplaceBack(item);
  }
  for (const auto &entry : race.entries) {
    TandemRaceEvent item;
    item.kind = head.kind;
    item.part = 2;
    item.who = entry.who;
    item.checkpoint = entry.checkpoint;
    item.place = entry.place;
    item.flags = entry.flags;
    item.ago = AgoOf(entry.timeUs, nowUs);
    out.EmplaceBack(item);
  }
}

TandemBusyState ToScript(const proto::Activity &state) {
  TandemBusyState out;
  out.player = state.player;
  out.kind = static_cast<std::int32_t>(state.kind);
  out.flags = state.flags;
  out.device = state.device;
  out.workspot = state.workspot;
  out.entry = static_cast<std::int32_t>(state.entry);
  out.anim = Red::CName(state.anim);
  out.x = state.anchor.x;
  out.y = state.anchor.y;
  out.z = state.anchor.z;
  out.yaw = state.yaw;
  if (state.kind == proto::ActivityKind::Remote) {
    out.viewX = state.anchor.x;
    out.viewY = state.anchor.y;
    out.viewZ = state.anchor.z;
  }
  out.traffic = state.traffic;
  return out;
}

TandemSkipEvent ToScript(const SkipEvent &event) {
  TandemSkipEvent out;
  out.kind = static_cast<std::int32_t>(event.kind);
  switch (event.kind) {
  case SkipEvent::Kind::Asked:
    out.asker = event.skip.from;
    out.request = event.skip.request;
    out.reason = static_cast<std::int32_t>(event.skip.reason);
    out.fromSeconds = event.skip.fromSeconds;
    out.toSeconds = event.skip.toSeconds;
    break;
  case SkipEvent::Kind::Voted:
    out.asker = event.vote.asker;
    out.request = event.vote.request;
    out.by = event.vote.from;
    out.why = event.vote.why;
    out.accepted = event.vote.accepted;
    break;
  case SkipEvent::Kind::Ended:
    out.asker = event.result.asker;
    out.request = event.result.request;
    out.reason = static_cast<std::int32_t>(event.result.reason);
    out.outcome = static_cast<std::int32_t>(event.result.outcome);
    out.by = event.result.by;
    out.why = event.result.why;
    out.fromSeconds = event.result.fromSeconds;
    out.toSeconds = event.result.toSeconds;
    break;
  }
  return out;
}
} // namespace

struct TandemActivity : Red::IScriptable {
  // What our V is busy with (kind 0: nothing). Sent when it changes; kept
  // for the next session.
  static void SetOurs(std::int32_t kind, std::int32_t flags, std::uint64_t device,
                      std::uint64_t workspot, std::int32_t entry, Red::CName anim,
                      Red::Vector4 position, Red::Quaternion orientation) {
    proto::Activity state{
        .kind = static_cast<proto::ActivityKind>(std::clamp(kind, 0, 255)),
        .flags = static_cast<std::uint8_t>(std::clamp(flags, 0, 255)),
        .device = device,
        .workspot = workspot,
        .entry = static_cast<std::uint32_t>(std::max(entry, 0)),
        .anim = anim.hash,
        .anchor = {position.X, position.Y, position.Z},
        .yaw = sync::YawOf({orientation.i, orientation.j, orientation.k, orientation.r})};
    Activities::Get().SetLocal(state);
  }
  // Our V's remote view (proto::ActivityKind::Remote): `sort` its
  // proto::RemoteSort, `device` the object's EntityID hash, `view` where it
  // is, `traffic` the shared vehicle it drives (0: none).
  static void SetOursRemote(std::int32_t sort, std::uint64_t device, Red::Vector4 view,
                            std::uint32_t traffic) {
    const proto::Activity state{.kind = proto::ActivityKind::Remote,
                                .device = device,
                                .entry = static_cast<std::uint32_t>(std::clamp(sort, 0, 255)),
                                .anchor = {view.X, view.Y, view.Z},
                                .traffic = traffic};
    Activities::Get().SetLocal(state);
  }

  // The other players busy with something, and how many times that changed.
  static Red::DynArray<TandemBusyState> Others() {
    std::uint32_t changes = 0;
    Red::DynArray<TandemBusyState> out;
    for (const auto &[player, state] : Activities::Get().Remote(changes))
      out.EmplaceBack(ToScript(state));
    return out;
  }
  static std::uint32_t Changes() {
    std::uint32_t changes = 0;
    Activities::Get().Remote(changes);
    return changes;
  }

  // Time skips (docs/architecture/activities.md). Ask the others to move
  // the clock from `fromSeconds` (ours) to `toSeconds` (GameTime seconds);
  // reason 0 the wheel, 1 a bed, 2 the host's story (said, not asked). How
  // it ends comes as an event.
  static void AskSkip(std::int32_t reason, std::int32_t fromSeconds, std::int32_t toSeconds) {
    Activities::Get().Send(
        SkipAsk{.reason = static_cast<proto::SkipReason>(std::clamp(reason, 0, 2)),
                .fromSeconds = fromSeconds,
                .toSeconds = toSeconds});
  }
  static void AnswerSkip(std::uint32_t asker, std::uint32_t request, bool accepted,
                         std::int32_t why) {
    Activities::Get().Send(
        SkipAnswer{.asker = asker,
                   .request = request,
                   .accepted = accepted,
                   .why = static_cast<std::uint8_t>(std::clamp(why, 0, int{proto::kSkipWhyMax}))});
  }
  static void WithdrawSkip() { Activities::Get().Send(SkipWithdraw{}); }
  static Red::DynArray<TandemSkipEvent> TakeSkips() {
    Red::DynArray<TandemSkipEvent> out;
    for (const auto &event : Activities::Get().TakeEvents())
      out.EmplaceBack(ToScript(event));
    return out;
  }

  // Street races (docs/architecture/activities.md, "Races"). Our word on
  // one, in our name, to every other game. `ago`: how long before now its
  // time was (-1: none). The lists go first, staged for the next SendRace:
  // the checkpoints known (Info), the standings as parallel lists
  // (Standings).
  static void StageRacePoints(Red::DynArray<Red::Vector4> points) {
    auto &staged = Staged();
    staged.points.clear();
    for (std::uint32_t n = 0; n < points.Size() && staged.points.size() < proto::kMaxRacePoints;
         ++n)
      staged.points.push_back({points[n].X, points[n].Y, points[n].Z});
  }
  static void StageRaceStandings(Red::DynArray<std::uint32_t> who,
                                 Red::DynArray<std::int32_t> passed,
                                 Red::DynArray<std::int32_t> places,
                                 Red::DynArray<std::int32_t> flags, Red::DynArray<float> agos) {
    auto &staged = Staged();
    staged.entries.clear();
    // On our own clock: the net thread puts each on the session's (HostOf).
    const auto now = net::NowUs();
    for (std::uint32_t n = 0;
         n < who.Size() && n < passed.Size() && n < places.Size() && n < flags.Size() &&
         n < agos.Size() && staged.entries.size() < proto::kMaxRacers;
         ++n)
      staged.entries.push_back(
          {.who = who[n],
           .checkpoint = static_cast<std::uint16_t>(std::clamp(passed[n], 0, 65535)),
           .place = static_cast<std::uint8_t>(std::clamp(places[n], 0, 255)),
           .flags =
               static_cast<std::uint8_t>(flags[n] & (proto::kRacerFinished | proto::kRacerOut)),
           .timeUs = TimeOf(agos[n], now)});
  }
  static void SendRace(std::int32_t kind, std::uint32_t starter, std::uint32_t to,
                       std::uint32_t race, std::int32_t arg, std::int32_t checkpoint,
                       std::int32_t checkpoints, float metres, float heading, float ago,
                       Red::TweakDBID record, std::uint32_t questHash, Red::Vector4 at) {
    auto &staged = Staged();
    auto points = std::exchange(staged.points, {});
    auto entries = std::exchange(staged.entries, {});
    if (kind < static_cast<std::int32_t>(proto::RaceKind::Info) ||
        kind > static_cast<std::int32_t>(proto::RaceKind::Route))
      return;
    const auto now = net::NowUs(); // as the standings' (StageRaceStandings)
    proto::Race message{.starter = starter,
                        .to = to,
                        .race = race,
                        .kind = static_cast<proto::RaceKind>(kind),
                        .arg = static_cast<std::uint8_t>(std::clamp(arg, 0, 255)),
                        .checkpoint = static_cast<std::uint16_t>(std::clamp(checkpoint, 0, 65535)),
                        .checkpoints =
                            static_cast<std::uint16_t>(std::clamp(checkpoints, 0, 65535)),
                        .metres = std::isfinite(metres) ? std::max(metres, 0.f) : 0.f,
                        .heading = std::isfinite(heading) ? heading : 0.f,
                        .timeUs = TimeOf(ago, now),
                        .record = record.value,
                        .quest = questHash,
                        .at = {at.X, at.Y, at.Z},
                        .points = std::move(points),
                        .entries = std::move(entries)};
    Combat::Get().Send(std::move(message));
  }
  // What the session said of races, our race HUD's modes and our rewards
  // since the last call (TandemRaceEvent).
  static Red::DynArray<TandemRaceEvent> TakeRaces() {
    Red::DynArray<TandemRaceEvent> out;
    const auto now = Runtime::Get().HostNowUs();
    for (const auto &note : Activities::Get().TakeRaces())
      AddRace(out, note, now);
    return out;
  }
  // Our race HUD was told a mode (hudCarRaceController's event), or the
  // phone key went down or up while a race is offered (101, 102): queued.
  static void QueueRaceUi(std::int32_t mode, std::int32_t maxPosition,
                          std::int32_t maxCheckpoints) {
    Activities::Get().PushRace({.kind = RaceNote::Kind::Ui,
                                .mode = mode,
                                .maxPosition = maxPosition,
                                .maxCheckpoints = maxCheckpoints});
  }
  // Our V got a reward (PlayerPuppet.OnRewardEvent): queued.
  static void QueueRaceReward(Red::TweakDBID reward) {
    Activities::Get().PushRace({.kind = RaceNote::Kind::Reward, .reward = reward.value});
  }

  // The scene our game plays now (its quest node ran in the last 3 s; 0:
  // none, or the scene hook is out): its resource path hash.
  static std::uint64_t OurScene() { return engine::ScenePlaying(3000); }
  // The workspot `actor` plays in, from the game's workspot system (an NPC
  // of the world, our V).
  static TandemWorkspot Workspot(Red::EntityID actor) {
    const auto read = engine::WorkspotOf(actor.hash);
    return TandemWorkspot{.state = static_cast<std::int32_t>(read.state),
                          .path = read.path,
                          .entry = static_cast<std::int32_t>(read.entry),
                          .anim = Red::CName(read.anim),
                          .idle = Red::CName(read.idle)};
  }
  // That scene is one of V's homes' interactions.
  static bool ApartmentScene(std::uint64_t scene) {
    if (scene == 0)
      return false;
    std::lock_guard _(g_homeLock);
    return std::ranges::find(g_homeScenes, scene) != g_homeScenes.end();
  }

  // A busy player's puppet, the workspot it plays: core
  // activity::ShownWorkspotOf, with the pose stream's state here (off or
  // switched off: no poses show what that V does).
  static std::uint64_t ShownWorkspot(std::int32_t kind, std::int32_t flags,
                                     std::uint64_t workspot) {
    proto::Activity state{.kind = static_cast<proto::ActivityKind>(std::clamp(kind, 0, 255)),
                          .flags = static_cast<std::uint8_t>(std::clamp(flags, 0, 255)),
                          .workspot = workspot};
    return activity::ShownWorkspotOf(state, engine::FeatureIsOn(engine::feature::kPoseStream));
  }

  // Our clock jumped with no wheel: a bed's sleep (asked of the others) or
  // the story's (said): core activity::JumpIsSleep.
  static bool JumpIsSleep(bool inWorkspot, bool apartmentScene, bool otherScene) {
    return activity::JumpIsSleep(inWorkspot, apartmentScene, otherScene);
  }

  // Our V plays its half of a pair with an NPC (Activity flag 8): core
  // activity::Paired.
  static bool Paired(bool inSpot, bool playingSync, std::int32_t tier, bool wasPaired,
                     bool sameSpot) {
    return activity::Paired(inSpot, playingSync, tier, wasPaired, sameSpot);
  }

  // A seat is no workspot activity, said or shown: core
  // activity::WorkspotActivity, PlacedByActivity.
  static bool WorkspotActivity(bool inWorkspot, bool inVehicle) {
    return activity::WorkspotActivity(inWorkspot, inVehicle);
  }
  static bool PlacedByActivity(bool inVehicle) { return activity::PlacedByActivity(inVehicle); }

  RTTI_IMPL_TYPEINFO(TandemActivity);
  RTTI_IMPL_ALLOCATOR();
};
// A racer's crossing of its checkpoints (races::Track). Plain fields only.
struct TandemRaceTrack {
  std::int32_t checkpoint{};
  float at{};
  std::int32_t from{};
  std::int32_t scanned{};
  std::int32_t known{};
  bool finished{};
};
static_assert(alignof(TandemRaceTrack) <= 8, "the script VM aligns struct locals to 8");

namespace {
std::vector<races::Point> Points(const Red::DynArray<Red::Vector4> &values) {
  std::vector<races::Point> out;
  out.reserve(values.size());
  for (const auto &v : values)
    out.push_back({v.X, v.Y, v.Z});
  return out;
}
} // namespace

// Street races' rules (tandem/races.hpp, tests/races_test.cpp; Races.reds):
// `TandemRaceRules`. Pure: they only convert and call core, any thread may
// call them.
struct TandemRaceRules : Red::IScriptable {
  // The standings: indices of the racers in order.
  static Red::DynArray<std::int32_t>
  OrderRacers(Red::DynArray<std::uint32_t> who, Red::DynArray<std::int32_t> checkpoints,
              Red::DynArray<float> ats, Red::DynArray<bool> finished, Red::DynArray<bool> gone) {
    std::vector<races::Racer> racers;
    for (std::uint32_t i = 0; i < who.size() && i < checkpoints.size() && i < ats.size() &&
                              i < finished.size() && i < gone.size();
         ++i)
      racers.push_back({.who = who[i],
                        .checkpoint = checkpoints[i],
                        .at = ats[i],
                        .finished = finished[i],
                        .out = gone[i]});
    Red::DynArray<std::int32_t> out;
    for (const auto index : races::Order(racers))
      out.EmplaceBack(index);
    return out;
  }
  static std::int32_t FirstNpc(Red::DynArray<std::uint32_t> who,
                               Red::DynArray<std::int32_t> places) {
    const std::vector<std::uint32_t> w(who.begin(), who.end());
    const std::vector<std::int32_t> p(places.begin(), places.end());
    return races::FirstNpc(w, p);
  }
  // A racer's checkpoints on its track.
  static TandemRaceTrack CreditTrack(std::int32_t checkpoint, float at, std::int32_t from,
                                     std::int32_t scanned, std::int32_t known, bool finished,
                                     Red::DynArray<Red::Vector4> trail, Red::DynArray<float> times,
                                     Red::DynArray<Red::Vector4> points, std::int32_t count) {
    const auto t = Points(trail);
    const std::vector<float> s(times.begin(), times.end());
    const auto p = Points(points);
    const auto track = races::Credit({.checkpoint = checkpoint,
                                      .at = at,
                                      .from = from,
                                      .scanned = scanned,
                                      .known = known,
                                      .finished = finished},
                                     t, s, p, count);
    return {.checkpoint = track.checkpoint,
            .at = track.at,
            .from = track.from,
            .scanned = track.scanned,
            .known = track.known,
            .finished = track.finished};
  }
  static bool Finishes(std::int32_t count, std::int32_t passed) {
    return races::Finishes(count, passed);
  }
  // The route: indices of the pins (by their distances to the start line).
  static Red::DynArray<std::int32_t> FitRoute(Red::DynArray<float> distances, std::int32_t count) {
    const std::vector<float> d(distances.begin(), distances.end());
    Red::DynArray<std::int32_t> out;
    for (const auto index : races::FitRoute(d, count))
      out.EmplaceBack(index);
    return out;
  }
  // What is said.
  static float AtAgo(float now, float ago, float otherwise) {
    return races::AtAgo(now, ago, otherwise);
  }
  static bool ProgressChanged(std::int32_t checkpoint, bool finished, std::int32_t heardCheckpoint,
                              bool heardFinished) {
    return races::ProgressChanged(checkpoint, finished, heardCheckpoint, heardFinished);
  }
  static bool StandingsWanted(bool force, std::int32_t joiners) {
    return races::StandingsWanted(force, joiners);
  }
  static bool BoardSay(bool force, bool same, float lastBoard, float now) {
    return races::BoardSay(force, same, lastBoard, now);
  }
  static std::int32_t MaxStandings() { return races::kMaxStandings; }
  static std::int32_t RacerFlags(bool finished, bool gone) {
    return races::RacerFlags(finished, gone);
  }
  static float RacerAgo(float at, float now) { return races::RacerAgo(at, now); }
  static bool TheirsKind(std::int32_t kind) { return races::TheirsKind(kind); }
  // Ours.
  static bool RaceOpen(std::int32_t phase) { return races::Open(phase); }
  static bool BegunUnheard(bool racing, bool wasRacing, std::int32_t phase) {
    return races::BegunUnheard(racing, wasRacing, phase);
  }
  static bool RaceGone(bool racing, std::int32_t phase, float seenRunning, float goAt,
                       float endedAt, float now) {
    return races::RaceGone(racing, phase, seenRunning, goAt, endedAt, now);
  }
  // (GoneStep: 0 keep, 1 our finish, 2 we left.)
  static float SeenRunning(bool racing, float seenRunning, float now) {
    return races::SeenRunning(racing, seenRunning, now);
  }
  static std::int32_t GoneStep(bool gone, bool finished, std::int32_t count, std::int32_t points) {
    return static_cast<std::int32_t>(races::GoneStep(gone, finished, count, points));
  }
  static bool KeepsPoint(std::int32_t points) { return races::KeepsPoint(points); }
  static bool CheckpointPassed(std::int32_t fact, std::int32_t was, std::int32_t phase) {
    return races::CheckpointPassed(fact, was, phase);
  }
  static bool RouteLook(std::int32_t route, std::int32_t points, float routeAt, float now) {
    return races::RouteLook(route, points, routeAt, now);
  }
  static bool GoneQuiet(std::int32_t phase, std::uint32_t who, std::uint32_t you, bool gone,
                        bool finished, float heardAt, float now) {
    return races::GoneQuiet(phase, who, you, gone, finished, heardAt, now);
  }
  static bool InfoDue(float lastInfo, float now) { return races::InfoDue(lastInfo, now); }
  static bool RaceOver(float endedAt, bool allDone, float now) {
    return races::RaceOver(endedAt, allDone, now);
  }
  static bool RewardFresh(std::int32_t phase, float endedAt, float now) {
    return races::RewardFresh(phase, endedAt, now);
  }
  static bool RewardsChanged(std::int32_t which, std::int32_t current) {
    return races::RewardsChanged(which, current);
  }
  static bool PaysJoiner(std::uint32_t who, std::uint32_t you, bool finished, std::int32_t place,
                         std::int32_t firstNpc) {
    return races::PaysJoiner(who, you, finished, place, firstNpc);
  }
  // Theirs (GoFor: 1 we race, 2 too late, 0 we watch).
  static bool OtherStarter(std::uint32_t starter, std::uint32_t heard) {
    return races::OtherStarter(starter, heard);
  }
  static bool GoHeard(std::int32_t phase, std::int32_t before) {
    return races::GoHeard(phase, before);
  }
  static std::int32_t GoFor(std::int32_t joined) { return races::GoFor(joined); }
  static bool OwnPayDue(bool paid, std::int32_t joined) { return races::OwnPayDue(paid, joined); }
  static bool OwnWon(bool finished, std::int32_t place, std::int32_t npcFirst) {
    return races::OwnWon(finished, place, npcFirst);
  }
  // A starter's word (InfoStep: 0 ignored, 1 new to us, 2 the one we
  // follow), racing it (CarOutStep: 0 in our car, 1 out from now, 2 out, 3
  // we left).
  static std::int32_t InfoStep(std::uint32_t starter, std::uint32_t player, std::uint32_t following,
                               std::uint32_t race, std::uint32_t followingRace,
                               std::int32_t phase) {
    return static_cast<std::int32_t>(
        races::InfoStep(starter, player, following, race, followingRace, phase));
  }
  static bool CountdownHeard(std::int32_t checkpoint, bool countdown) {
    return races::CountdownHeard(checkpoint, countdown);
  }
  static bool InfoEnded(std::int32_t phase) { return races::InfoEnded(phase); }
  static std::int32_t CarOutStep(bool inCar, std::int32_t phase, bool finished, float carOutSince,
                                 float now) {
    return static_cast<std::int32_t>(races::CarOutStep(inCar, phase, finished, carOutSince, now));
  }
  static bool ProgressDue(std::int32_t checkpoint, std::int32_t before, bool finished, bool wasDone,
                          float lastProgress, float now) {
    return races::ProgressDue(checkpoint, before, finished, wasDone, lastProgress, now);
  }
  // The HUD's list (RacerState: 0 out, 1 its time, 2 its checkpoints).
  static bool StandingsShown(std::int32_t racers, float standingsAt, float now) {
    return races::StandingsShown(racers, standingsAt, now);
  }
  static bool MayJoin(bool down, std::int32_t tier, bool seated) {
    return races::MayJoin(down, tier, seated);
  }
  static bool OursShown(std::int32_t phase, float standingsAt, float lastBoard) {
    return races::OursShown(phase, standingsAt, lastBoard);
  }
  static std::int32_t RacerState(bool gone, bool finished, float goAt) {
    return races::RacerState(gone, finished, goAt);
  }

  RTTI_IMPL_TYPEINFO(TandemRaceRules);
  RTTI_IMPL_ALLOCATOR();
};
} // namespace tandem::plugin

RTTI_DEFINE_CLASS(tandem::plugin::TandemWorkspot, "TandemWorkspot", {
  RTTI_PROPERTY(state);
  RTTI_PROPERTY(path);
  RTTI_PROPERTY(entry);
  RTTI_PROPERTY(anim);
  RTTI_PROPERTY(idle);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemBusyState, "TandemBusyState", {
  RTTI_PROPERTY(player);
  RTTI_PROPERTY(kind);
  RTTI_PROPERTY(flags);
  RTTI_PROPERTY(device);
  RTTI_PROPERTY(workspot);
  RTTI_PROPERTY(entry);
  RTTI_PROPERTY(anim);
  RTTI_PROPERTY(x);
  RTTI_PROPERTY(y);
  RTTI_PROPERTY(z);
  RTTI_PROPERTY(yaw);
  RTTI_PROPERTY(viewX);
  RTTI_PROPERTY(viewY);
  RTTI_PROPERTY(viewZ);
  RTTI_PROPERTY(traffic);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemSkipEvent, "TandemSkipEvent", {
  RTTI_PROPERTY(kind);
  RTTI_PROPERTY(asker);
  RTTI_PROPERTY(request);
  RTTI_PROPERTY(reason);
  RTTI_PROPERTY(outcome);
  RTTI_PROPERTY(by);
  RTTI_PROPERTY(why);
  RTTI_PROPERTY(accepted);
  RTTI_PROPERTY(fromSeconds);
  RTTI_PROPERTY(toSeconds);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemRaceEvent, "TandemRaceEvent", {
  RTTI_PROPERTY(kind);
  RTTI_PROPERTY(part);
  RTTI_PROPERTY(player);
  RTTI_PROPERTY(starter);
  RTTI_PROPERTY(to);
  RTTI_PROPERTY(race);
  RTTI_PROPERTY(raceKind);
  RTTI_PROPERTY(arg);
  RTTI_PROPERTY(checkpoint);
  RTTI_PROPERTY(checkpoints);
  RTTI_PROPERTY(metres);
  RTTI_PROPERTY(heading);
  RTTI_PROPERTY(ago);
  RTTI_PROPERTY(record);
  RTTI_PROPERTY(questHash);
  RTTI_PROPERTY(x);
  RTTI_PROPERTY(y);
  RTTI_PROPERTY(z);
  RTTI_PROPERTY(who);
  RTTI_PROPERTY(place);
  RTTI_PROPERTY(flags);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemActivity, "TandemActivity", {
  RTTI_METHOD(SetOurs);
  RTTI_METHOD(SetOursRemote);
  RTTI_METHOD(Others);
  RTTI_METHOD(Changes);
  RTTI_METHOD(AskSkip);
  RTTI_METHOD(AnswerSkip);
  RTTI_METHOD(WithdrawSkip);
  RTTI_METHOD(TakeSkips);
  RTTI_METHOD(StageRacePoints);
  RTTI_METHOD(StageRaceStandings);
  RTTI_METHOD(SendRace);
  RTTI_METHOD(TakeRaces);
  RTTI_METHOD(QueueRaceUi);
  RTTI_METHOD(QueueRaceReward);
  RTTI_METHOD(OurScene);
  RTTI_METHOD(Workspot);
  RTTI_METHOD(ApartmentScene);
  RTTI_METHOD(JumpIsSleep);
  RTTI_METHOD(ShownWorkspot);
  RTTI_METHOD(Paired);
  RTTI_METHOD(WorkspotActivity);
  RTTI_METHOD(PlacedByActivity);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemRaceTrack, "TandemRaceTrack", {
  RTTI_PROPERTY(checkpoint);
  RTTI_PROPERTY(at);
  RTTI_PROPERTY(from);
  RTTI_PROPERTY(scanned);
  RTTI_PROPERTY(known);
  RTTI_PROPERTY(finished);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemRaceRules, "TandemRaceRules", {
  RTTI_METHOD(OrderRacers);
  RTTI_METHOD(FirstNpc);
  RTTI_METHOD(CreditTrack);
  RTTI_METHOD(Finishes);
  RTTI_METHOD(FitRoute);
  RTTI_METHOD(AtAgo);
  RTTI_METHOD(ProgressChanged);
  RTTI_METHOD(StandingsWanted);
  RTTI_METHOD(BoardSay);
  RTTI_METHOD(MaxStandings);
  RTTI_METHOD(RacerFlags);
  RTTI_METHOD(RacerAgo);
  RTTI_METHOD(TheirsKind);
  RTTI_METHOD(RaceOpen);
  RTTI_METHOD(BegunUnheard);
  RTTI_METHOD(RaceGone);
  RTTI_METHOD(SeenRunning);
  RTTI_METHOD(GoneStep);
  RTTI_METHOD(KeepsPoint);
  RTTI_METHOD(CheckpointPassed);
  RTTI_METHOD(RouteLook);
  RTTI_METHOD(GoneQuiet);
  RTTI_METHOD(InfoDue);
  RTTI_METHOD(RaceOver);
  RTTI_METHOD(RewardFresh);
  RTTI_METHOD(RewardsChanged);
  RTTI_METHOD(PaysJoiner);
  RTTI_METHOD(OtherStarter);
  RTTI_METHOD(GoHeard);
  RTTI_METHOD(GoFor);
  RTTI_METHOD(OwnPayDue);
  RTTI_METHOD(OwnWon);
  RTTI_METHOD(InfoStep);
  RTTI_METHOD(CountdownHeard);
  RTTI_METHOD(InfoEnded);
  RTTI_METHOD(CarOutStep);
  RTTI_METHOD(ProgressDue);
  RTTI_METHOD(StandingsShown);
  RTTI_METHOD(MayJoin);
  RTTI_METHOD(OursShown);
  RTTI_METHOD(RacerState);
});
