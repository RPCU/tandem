// What scripts/tandem/Story.reds can call: `TandemStory` static functions and
// the `TandemStoryEvent` struct. Declared on the script side in
// scripts/tandem/StoryNatives.reds: keep the two in sync (tools/check-natives.py
// reads both pairs). All of these run on the game thread.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "config.hpp"
#include "degradations.hpp"
#include "engine/access.hpp"
#include "engine/casts.hpp"
#include "engine/communities.hpp"
#include "engine/conversations.hpp"
#include "engine/journal.hpp"
#include "engine/lipsync.hpp"
#include "engine/mappins.hpp"
#include "engine/posestream.hpp"
#include "engine/prefabs.hpp"
#include "engine/quests.hpp"
#include "engine/scenelook.hpp"
#include "engine/scenes.hpp"
#include "engine/scenetest.hpp"
#include "engine/storychoices.hpp"
#include "exceptions.hpp"
#include "log.hpp"
#include "mods.hpp"
#include "runtime.hpp"
#include "story.hpp"

#include "tandem/carryover.hpp"
#include "tandem/conversations.hpp"
#include "tandem/interact.hpp"
#include "tandem/landing.hpp"
#include "tandem/lipsync.hpp"
#include "tandem/listen.hpp"
#include "tandem/moments.hpp"
#include "tandem/movement.hpp"
#include "tandem/owncontent.hpp"
#include "tandem/session.hpp"
#include "tandem/story.hpp"

#include <RED4ext/ResourcePath.hpp>
#include <RED4ext/Scripting/Natives/Generated/game/mappins/IMappin.hpp>
#include <RedLib.hpp>

#include <algorithm>
#include <atomic>
#include <cmath>
#include <filesystem>
#include <format>
#include <fstream>
#include <mutex>
#include <optional>
#include <set>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace Red {
RTTI_MAP_TYPE_NAME(CRUID, "CRUID");
}

namespace tandem::plugin {
void SetMoments(const exceptions::List &exceptions) {
  const auto hash = [](std::string_view path) -> std::uint64_t {
    return RED4ext::ResourcePath(std::string(path).c_str()).hash;
  };
  auto &list = Story::Get().Moments();
  list.Clear();
  for (const auto &line : exceptions.Entries()) {
    if (line.kind != exceptions::Kind::Moment)
      continue;
    std::string error;
    if (auto entry = moments::OfException(line, hash, error))
      list.Add(std::move(*entry));
    else
      log::Warn("moments: {}: {}", line.key, error);
  }
  engine::SetPhaseNotes(list.HasPhases());
  log::Info("moments: {} marked moment(s){}", list.Size(),
            list.HasPhases() ? "; quest phases noted as they run" : "");
}

// One thing the session told the story script (kinds in StoryNatives.reds).
// Plain fields only (the script VM aligns struct locals to 8).
struct TandemStoryEvent {
  std::int32_t kind{};
  std::uint32_t player{};
  std::uint32_t hash{};
  std::int32_t state{};
  std::int32_t flags{};
  std::int32_t index{};
  std::int32_t extra{};
  Red::CName contact;
  std::uint64_t line{};
  float duration{};
  std::uint32_t npc{};
  Red::TweakDBID reward;
  Red::CString name;
  Red::CString text;
  // Quest interactions (kinds 60, 61): the object, the choice, its detail,
  // the layer, where the asker's V stood.
  Red::EntityID entity;
  Red::CName choice;
  std::uint64_t detail{};
  Red::CName layer;
  float x{}, y{}, z{};
};
static_assert(alignof(TandemStoryEvent) <= 8, "the script VM aligns struct locals to 8");

// The host's view of its cutscene, for a guest to show (TandemStory.SceneView).
// Plain fields only (no Vector4 or Quaternion in a native struct).
// The host's vehicle this frame, and our camera in the last picture (SpectateCar,
// SpectateShown); game thread, for one call.
std::optional<std::pair<proto::Vec3, proto::Quat>> g_rideCar;
std::optional<proto::Vec3> g_rideShown;

struct TandemSceneView {
  bool on{};
  float x{}, y{}, z{};
  float i{}, j{}, k{}, r{1.f};
  float fov{};
};
static_assert(alignof(TandemSceneView) <= 8, "the script VM aligns struct locals to 8");

// A prop of the host's scene that nobody holds, for a guest to show
// (TandemStory.ScenePlaceOf; on false: not in the play now).
struct TandemScenePlace {
  bool on{};
  std::uint64_t entity{}; // its template's resource path hash (TandemStory.PathOf)
  Red::CName appearance;
  float x{}, y{}, z{};
  float i{}, j{}, k{}, r{1.f};
};
static_assert(alignof(TandemScenePlace) <= 8, "the script VM aligns struct locals to 8");

// Guest: where to set a held prop's root component so that it sits in its
// proxy's hand as the host's (TandemStory.SceneGripLocal; on false: no grip
// said), and how far it sits from that now, metres.
struct TandemSceneGrip {
  bool on{};
  float off{};
  float x{}, y{}, z{};
  float i{}, j{}, k{}, r{1.f};
};
static_assert(alignof(TandemSceneGrip) <= 8, "the script VM aligns struct locals to 8");

// Guest: what to draw over the watch camera's picture now (the host's fade;
// on false: nothing), its colour 0 to 1.
struct TandemSceneLook {
  bool on{};
  float fade{};
  float red{}, green{}, blue{};
};
static_assert(alignof(TandemSceneLook) <= 8, "the script VM aligns struct locals to 8");

// One activity pin to set: its marker (journal path hash) to `phase`
// (gamedataMappinPhase); `track`: the player's track given back after.
struct TandemActivityStep {
  std::uint32_t marker{};
  std::int32_t phase{};
  bool track{};
};

// The host's pin on an entity of its tracked objective, for a guest to show
// (TandemStory.HostPins; proto::QuestPin).
struct TandemQuestPin {
  std::uint32_t objective{};
  std::uint32_t phase{};
  std::uint32_t npc{};
  std::int32_t variant{};
  float x{}, y{}, z{};
};
static_assert(alignof(TandemQuestPin) <= 8, "the script VM aligns struct locals to 8");

// A story quest done in co-op (TandemStory.CarryDone; carry::DoneInCoop).
struct TandemCarryDone {
  std::uint32_t quest{}; // its journal hash
  std::uint32_t host{};  // carry::HostHash of the host's name
  bool completed{};
};

// A new V's opening watch after a tick (TandemStory.OpeningStep;
// story::OpeningStep): its verdict and the watch's state to keep.
struct TandemOpeningStep {
  std::int32_t verdict{};
  bool held{};
  float freeSince{};
  bool longPast{};
};
static_assert(alignof(TandemOpeningStep) <= 8, "the script VM aligns struct locals to 8");

// One running pin of the host's world (an airdrop): its marker (journal
// path hash) and where it stands.
struct TandemActivityAt {
  std::uint32_t marker{};
  float x{}, y{}, z{};
};
static_assert(alignof(TandemActivityAt) <= 8, "the script VM aligns struct locals to 8");

namespace {
// What the last arrival's spot was (ArrivalSpot; game thread).
std::int32_t g_arrivalKind{};
// Our last teleport's landing guard (Landing.reds; game thread).
landing::Guard g_landing;
// Objectives a guest can read (story-coop.md plan 5). Host: the counters
// whose change the journal's callback queued (CounterSeen, any thread;
// taken on the tick), the set being built and the last one sent (game
// thread). Guest: the host's set as it came (TakeEvents, game thread; read
// by the trackers' wraps, any thread: HostCounter).
std::mutex g_objectivesLock;
std::vector<std::uint32_t> g_countersSeen;
proto::QuestObjectives g_objectivesBuilt, g_objectivesSent;
bool g_objectivesSaid{};
proto::QuestObjectives g_hostObjectives;
// The join notes (quest-carryover.md stage A2): we passed our point of no
// return in this session (TellNoReturn); the host's story mark as it came
// (TakeEvents) and ours at our welcome (OwnProgress); the note told. Game
// thread.
bool g_pastNoReturn{};
proto::StoryProgress g_hostProgress;
bool g_hostProgressSaid{}, g_ownProgressSaid{}, g_noteTold{};
carry::StoryMark g_ownProgress;
// Our V is undressed by its quest (NoteUndressed, from the stash's event
// callbacks, any thread; read on the tick by PrivateUndressed).
std::atomic_bool g_undressed{false};
// The ending's credits began on our game (NoteCredits, the menu scenario's
// callback; taken on the tick by CreditsEndSession).
std::atomic_bool g_credits{false};
// The game showed its point-of-no-return prompt (NoteNoReturn, the popups
// manager's callback; taken on the tick by TellNoReturn).
std::atomic_bool g_noReturn{false};
// (test) As if our quest system had run its point-of-no-return checkpoint
// (NoteNoReturnCheckpoint; the real one: engine::TakeNoReturnCheckpoint).
std::atomic_bool g_noReturnCheckpoint{false};
// The fast-travel points a stranded V may go to (StrandPoint), game thread.
std::vector<gates::Spot> g_strandPoints;
// Kinds, as StoryNatives.reds lists them.
enum Kind : std::int32_t {
  kInSession = 1,
  kEnded = 2,
  kJoined = 3,
  kLeft = 4,
  kSnapshotBegin = 10,
  kJournalEntry = 11,
  kSnapshotEnd = 12,
  kTracked = 14,
  kCall = 20,
  kPhoneAction = 21,
  kReply = 22,
  kLine = 30,
  kHub = 31,
  kHubOption = 32,
  kCursor = 33,
  kState = 40,
  kReward = 41,
  kEffect = 42,
  kVehicle = 43,
  kRestrictions = 44,
  kPrefabs = 45,
  kGates = 46,
  kOpenWorld = 47,
  kNoReturn = 48,
  kObjectives = 49,
  kSceneBegin = 50,
  kSceneChange = 51,
  kSceneEnd = 52,
  kSceneActor = 53,
  kSceneActorGone = 54,
  kSceneVoice = 55,
  kSceneVoiceStop = 56,
  kSceneProp = 57,
  kScenePropGone = 58,
  kInteractAsked = 60,
  kInteractAnswer = 61,
  kScenePlace = 62,
  kScenePlaceGone = 63,
  kSceneGrip = 64,
  kSceneSection = 65,
  kSceneLook = 66,
  kListenBegin = 70,
  kListenChange = 71,
  kListenEnd = 72,
  kListenActor = 73,
  kListenActorGone = 74,
  kListenVoice = 75,
  kListenVoiceStop = 76,
};

// What our V earned in co-op (tandem/carryover.hpp): loaded from the save's
// words by the script, stored back after each change.
carry::Ledger &TheLedger() {
  static carry::Ledger ledger;
  return ledger;
}

// A guest's own content done apart (tandem/owncontent.hpp). The watch, the
// tally and the host's rewards are the game thread's (the story's tick);
// what the reward and journal hooks see, which may run beside it, is queued
// under the lock.
struct OwnContent {
  own::Watch watch;
  own::Tally tally;
  own::GigHold hold;
  // Rewards the host's game sent us, or a partner's race, about to be given
  // (their RewardEvent is not our own world's), with when.
  std::vector<std::pair<std::uint64_t, float>> hostGave;
  std::mutex lock;
  std::vector<std::uint64_t> rewards; // under the lock
  std::vector<std::uint32_t> journal; // under the lock
};
OwnContent &TheOwn() {
  static OwnContent own;
  return own;
}

// Scene replay: a guest's cue, as StoryNatives.reds lists it.
void Flatten(const scene::Cue &cue, Red::DynArray<TandemStoryEvent> &out) {
  using K = scene::Cue::Kind;
  switch (cue.kind) {
  case K::Begin:
  case K::Change:
  case K::End:
    out.EmplaceBack(TandemStoryEvent{.kind = cue.kind == K::Begin    ? kSceneBegin
                                             : cue.kind == K::Change ? kSceneChange
                                                                     : kSceneEnd,
                                     .hash = cue.state.play,
                                     .state = cue.state.tier,
                                     .flags = cue.state.flags,
                                     .line = cue.state.scene,
                                     .duration = cue.seconds});
    return;
  case K::Actor:
  case K::ActorGone:
    out.EmplaceBack(TandemStoryEvent{.kind = cue.kind == K::Actor ? kSceneActor : kSceneActorGone,
                                     .flags = cue.actor.flags,
                                     .npc = cue.actor.npc});
    return;
  case K::Voice:
  case K::VoiceStop:
    out.EmplaceBack(TandemStoryEvent{.kind = cue.kind == K::Voice ? kSceneVoice : kSceneVoiceStop,
                                     .player = cue.line.speakerPlayer,
                                     .hash = cue.line.play,
                                     .flags = cue.line.flags,
                                     .index = static_cast<std::int32_t>(cue.line.duration * 1000.f),
                                     .line = cue.line.line,
                                     .duration = cue.seconds,
                                     .npc = cue.line.speaker});
    return;
  case K::Prop:
  case K::PropGone: {
    // An item our game lacks (a mod's): nothing in the hand, never another.
    constexpr proto::PlayerId host = 1;
    out.EmplaceBack(TandemStoryEvent{.kind = cue.kind == K::Prop ? kSceneProp : kScenePropGone,
                                     .player = cue.prop.holderPlayer,
                                     .hash = cue.prop.prop,
                                     .flags = cue.prop.flags,
                                     .npc = cue.prop.holder,
                                     .reward = Red::TweakDBID(ModRecords::Get().Resolve(
                                         mods::Kind::Item, cue.prop.record, {}, host))});
    return;
  }
  case K::Place:
  case K::PlaceGone:
    out.EmplaceBack(TandemStoryEvent{.kind = cue.kind == K::Place ? kScenePlace : kScenePlaceGone,
                                     .hash = cue.place.prop});
    return;
  case K::Grip:
    out.EmplaceBack(TandemStoryEvent{.kind = kSceneGrip, .hash = cue.grip.prop});
    return;
  case K::Section:
    out.EmplaceBack(TandemStoryEvent{.kind = kSceneSection,
                                     .hash = cue.section.play,
                                     .line = cue.section.section,
                                     .duration = cue.seconds});
    return;
  case K::Look:
    out.EmplaceBack(TandemStoryEvent{.kind = kSceneLook,
                                     .hash = cue.look.play,
                                     .state = cue.look.fade,
                                     .duration = cue.look.fadeSeconds});
    return;
  }
}

// Listen in (scene-replay.md §14): another player's conversation, as
// StoryNatives.reds lists it (`player`: its owner).
void Flatten(const listen::Cue &cue, Red::DynArray<TandemStoryEvent> &out) {
  using K = scene::Cue::Kind;
  const auto &c = cue.cue;
  switch (c.kind) {
  case K::Begin:
  case K::Change:
  case K::End:
    out.EmplaceBack(TandemStoryEvent{.kind = c.kind == K::Begin    ? kListenBegin
                                             : c.kind == K::Change ? kListenChange
                                                                   : kListenEnd,
                                     .player = cue.owner,
                                     .hash = c.state.play,
                                     .flags = c.state.flags,
                                     .line = c.state.scene,
                                     .duration = c.seconds});
    return;
  case K::Actor:
  case K::ActorGone:
    out.EmplaceBack(TandemStoryEvent{.kind = c.kind == K::Actor ? kListenActor : kListenActorGone,
                                     .player = cue.owner,
                                     .flags = c.actor.flags,
                                     .npc = c.actor.npc});
    return;
  case K::Voice:
  case K::VoiceStop:
    out.EmplaceBack(TandemStoryEvent{.kind = c.kind == K::Voice ? kListenVoice : kListenVoiceStop,
                                     .player = cue.owner,
                                     .hash = c.line.play,
                                     .state = cue.type,
                                     // 8: the owner's own V speaks; 16: its silent pick (no voice).
                                     .flags = (c.line.speakerPlayer != proto::kNoPlayer ? 8 : 0) |
                                              (cue.picked ? 16 : 0),
                                     .index = static_cast<std::int32_t>(c.line.duration * 1000.f),
                                     .line = c.line.line,
                                     .duration = c.seconds,
                                     .npc = c.line.speaker,
                                     .name = Red::CString(cue.speakerName.c_str()),
                                     .text = Red::CString(cue.text.c_str())});
    return;
  default:
    return;
  }
}

bool IsScene(const proto::Message &message) {
  return std::holds_alternative<proto::SceneState>(message) ||
         std::holds_alternative<proto::SceneCast>(message) ||
         std::holds_alternative<proto::SceneLine>(message) ||
         std::holds_alternative<proto::SceneProp>(message) ||
         std::holds_alternative<proto::ScenePlace>(message) ||
         std::holds_alternative<proto::SceneGrip>(message) ||
         std::holds_alternative<proto::SceneSection>(message) ||
         std::holds_alternative<proto::SceneLook>(message);
}

void Flatten(const StoryInbound &in, Red::DynArray<TandemStoryEvent> &out) {
  using K = StoryInbound::Kind;
  switch (in.kind) {
  case K::InSession:
    out.EmplaceBack(TandemStoryEvent{.kind = kInSession, .player = in.player, .hash = in.host});
    return;
  case K::Ended:
    // The host is gone, or we left: its scene stops here first (voices cut,
    // every proxy its own again), then the session's end.
    for (const auto &cue : Story::Get().Replay().Reset())
      Flatten(cue, out);
    for (const auto &cue : Story::Get().Listen().Reset())
      Flatten(cue, out);
    Story::Get().ListenStage() = {};
    Runtime::Get().ForgetActorPoses();
    Story::Get().ClearCamera();
    {
      std::scoped_lock lock(g_objectivesLock);
      g_hostObjectives = {};
      g_objectivesSent = {};
      g_objectivesSaid = false;
      g_countersSeen.clear();
    }
    g_pastNoReturn = false;
    g_hostProgress = {};
    g_hostProgressSaid = g_ownProgressSaid = g_noteTold = false;
    out.EmplaceBack(TandemStoryEvent{.kind = kEnded});
    return;
  case K::Joined:
    out.EmplaceBack(TandemStoryEvent{.kind = kJoined, .player = in.player});
    return;
  case K::Left:
    // Its conversation, if we listened in, is over here first.
    for (const auto &cue : Story::Get().Listen().Leave(in.player))
      Flatten(cue, out);
    out.EmplaceBack(TandemStoryEvent{.kind = kLeft, .player = in.player});
    return;
  case K::Message:
    break;
  }
  const auto &m = in.message;
  if (const auto *listened = std::get_if<proto::ListenScene>(&m)) {
    for (const auto &cue : Story::Get().Listen().Note(*listened, Runtime::Get().HostNowUs()))
      Flatten(cue, out);
    return;
  }
  if (const auto *listened = std::get_if<proto::ListenLine>(&m)) {
    for (const auto &cue : Story::Get().Listen().Note(*listened, Runtime::Get().HostNowUs()))
      Flatten(cue, out);
    return;
  }
  if (IsScene(m)) {
    // Scene replay off: the host's scenes are not played here.
    if (!Runtime::Get().config.sceneReplay)
      return;
    for (const auto &cue : Story::Get().Replay().Note(m, Runtime::Get().HostNowUs()))
      Flatten(cue, out);
    return;
  }
  if (const auto *journal = std::get_if<proto::Journal>(&m)) {
    if (journal->snapshot)
      out.EmplaceBack(TandemStoryEvent{
          .kind = kSnapshotBegin, .index = static_cast<std::int32_t>(journal->entries.size())});
    for (const auto &entry : journal->entries)
      out.EmplaceBack(TandemStoryEvent{.kind = kJournalEntry,
                                       .hash = entry.hash,
                                       .state = entry.state,
                                       .flags = entry.notify,
                                       .extra = journal->snapshot ? 1 : 0});
    if (journal->snapshot)
      out.EmplaceBack(TandemStoryEvent{.kind = kSnapshotEnd});
  } else if (const auto *tracked = std::get_if<proto::Tracked>(&m)) {
    out.EmplaceBack(TandemStoryEvent{.kind = kTracked, .hash = tracked->hash});
  } else if (const auto *call = std::get_if<proto::PhoneCall>(&m)) {
    out.EmplaceBack(TandemStoryEvent{.kind = kCall,
                                     .player = call->answeredBy,
                                     .state = call->phase,
                                     .flags = call->flags,
                                     .index = call->mode,
                                     .extra = call->visuals,
                                     .contact = Red::CName(call->contact)});
  } else if (const auto *action = std::get_if<proto::PhoneAction>(&m)) {
    out.EmplaceBack(TandemStoryEvent{.kind = kPhoneAction,
                                     .player = action->player,
                                     .index = action->action,
                                     .contact = Red::CName(action->contact)});
  } else if (const auto *reply = std::get_if<proto::PhoneReply>(&m)) {
    out.EmplaceBack(
        TandemStoryEvent{.kind = kReply, .player = reply->player, .hash = reply->choiceEntry});
  } else if (const auto *line = std::get_if<proto::Subtitle>(&m)) {
    out.EmplaceBack(TandemStoryEvent{.kind = kLine,
                                     .player = line->speakerPlayer,
                                     .flags = line->flags,
                                     .index = line->type,
                                     .line = line->line,
                                     .duration = line->duration,
                                     .npc = line->speaker,
                                     .name = Red::CString(line->speakerName.c_str()),
                                     .text = Red::CString(line->text.c_str())});
  } else if (const auto *hub = std::get_if<proto::ChoiceHub>(&m)) {
    out.EmplaceBack(TandemStoryEvent{.kind = kHub,
                                     .flags = hub->flags,
                                     .index = static_cast<std::int32_t>(hub->options.size()),
                                     .extra = hub->hub,
                                     .duration = hub->timedSeconds,
                                     .name = Red::CString(hub->title.c_str()),
                                     .x = story::TimedProgress(hub->timedSeconds, hub->timedStartUs,
                                                               Runtime::Get().HostNowUs())});
    for (std::size_t i = 0; i < hub->options.size(); ++i)
      out.EmplaceBack(TandemStoryEvent{.kind = kHubOption,
                                       .flags = hub->options[i].types,
                                       .index = static_cast<std::int32_t>(i),
                                       .extra = hub->hub,
                                       .text = Red::CString(hub->options[i].text.c_str())});
  } else if (const auto *cursor = std::get_if<proto::ChoiceCursor>(&m)) {
    out.EmplaceBack(TandemStoryEvent{.kind = kCursor,
                                     .player = cursor->player,
                                     .state = cursor->kind,
                                     .index = cursor->index,
                                     .extra = cursor->hub});
  } else if (const auto *state = std::get_if<proto::StoryState>(&m)) {
    out.EmplaceBack(TandemStoryEvent{
        .kind = kState, .player = state->player, .state = state->tier, .flags = state->flags});
  } else if (const auto *effect = std::get_if<proto::StoryEffect>(&m)) {
    out.EmplaceBack(TandemStoryEvent{.kind = kEffect,
                                     .player = effect->player,
                                     .flags = effect->applied ? 1 : 0,
                                     .reward = Red::TweakDBID(effect->effect)});
  } else if (const auto *reward = std::get_if<proto::QuestReward>(&m)) {
    // A reward or a car our game lacks (a modded quest's): never given
    // (none; the script skips it), never replaced by another.
    constexpr proto::PlayerId host = 1; // the story's: the host's (always player 1)
    out.EmplaceBack(TandemStoryEvent{.kind = kReward,
                                     .hash = reward->quest,
                                     .reward = Red::TweakDBID(ModRecords::Get().Resolve(
                                         mods::Kind::Item, reward->reward, {}, host))});
  } else if (const auto *unlock = std::get_if<proto::VehicleUnlock>(&m)) {
    out.EmplaceBack(TandemStoryEvent{.kind = kVehicle,
                                     .hash = unlock->quest,
                                     .reward = Red::TweakDBID(ModRecords::Get().Resolve(
                                         mods::Kind::Item, unlock->vehicle, {}, 1))}); // the host's
  } else if (const auto *qi = std::get_if<proto::QuestInteract>(&m)) {
    auto &story = Story::Get();
    if (qi->verdict == proto::kInteractAsk) {
      // Host: a guest's question, kept for its answer (and the reach check).
      story.InteractAsks()[{qi->player, qi->seq}] = {*qi, Runtime::Get().HostNowUs()};
    } else {
      // Guest: the host's verdict, known for the session.
      story.InteractKnown().Note(interact::KeyOf(*qi), qi->verdict);
    }
    out.EmplaceBack(TandemStoryEvent{.kind = qi->verdict == proto::kInteractAsk ? kInteractAsked
                                                                                : kInteractAnswer,
                                     .player = qi->player,
                                     .hash = qi->seq,
                                     .state = qi->verdict,
                                     .flags = qi->flags,
                                     .entity = Red::EntityID(qi->target),
                                     .choice = Red::CName(qi->choice),
                                     .detail = qi->detail,
                                     .layer = Red::CName(qi->layer),
                                     .x = qi->position.x,
                                     .y = qi->position.y,
                                     .z = qi->position.z});
  } else if (const auto *prefabs = std::get_if<proto::WorldPrefabs>(&m)) {
    // The host's set, kept here for PrefabsTick; the script hears how many.
    Story::Get().Prefabs().Host(*prefabs);
    out.EmplaceBack(TandemStoryEvent{.kind = kPrefabs,
                                     .player = prefabs->player,
                                     .index = static_cast<std::int32_t>(prefabs->prefabs.size())});
  } else if (const auto *done = std::get_if<proto::OpenWorldDone>(&m)) {
    // The host's set, kept here for ActivitiesSteps; what it adds to the set
    // heard before is the ledger's (ActivitiesAdded). The script hears how many.
    auto &story = Story::Get();
    for (const auto marker : story.OpenWorld().Host(*done))
      story.OpenWorldAdded().push_back(marker);
    out.EmplaceBack(TandemStoryEvent{.kind = kOpenWorld,
                                     .player = done->player,
                                     .index = static_cast<std::int32_t>(done->markers.size())});
  } else if (const auto *objectives = std::get_if<proto::QuestObjectives>(&m)) {
    {
      std::scoped_lock lock(g_objectivesLock);
      g_hostObjectives = *objectives;
    }
    out.EmplaceBack(
        TandemStoryEvent{.kind = kObjectives,
                         .player = objectives->player,
                         .index = static_cast<std::int32_t>(objectives->counters.size()),
                         .extra = static_cast<std::int32_t>(objectives->pins.size())});
  } else if (const auto *progress = std::get_if<proto::StoryProgress>(&m)) {
    g_hostProgress = *progress;
    g_hostProgressSaid = true;
  } else if (std::holds_alternative<proto::NoReturn>(m)) {
    constexpr proto::PlayerId host = 1; // the story's: the host's (always player 1)
    out.EmplaceBack(TandemStoryEvent{.kind = kNoReturn, .player = host});
  } else if (const auto *world = std::get_if<proto::HostWorld>(&m)) {
    // The host's world, kept here for HostWorld.reds (TandemWorldOverlay).
    if (!Story::Get().HostOverlay().Host(*world))
      log::Info("host world: the host's catalogue is another build's: none of it applies");
  } else if (const auto *nodes = std::get_if<proto::HostWorldNodes>(&m)) {
    // The host's world nodes and variants, kept here for HostWorld.reds.
    if (!Story::Get().HostOverlay().HostNodes(*nodes))
      log::Info("host world: the host's catalogue is another build's: none of its world nodes "
                "apply");
  } else if (const auto *gates = std::get_if<proto::StoryGates>(&m)) {
    Story::Get().GatesOf()[gates->player] = gates->flags;
    out.EmplaceBack(
        TandemStoryEvent{.kind = kGates, .player = gates->player, .flags = gates->flags});
  } else if (const auto *gig = std::get_if<proto::OwnGig>(&m)) {
    // Read by GigNotes.reds (PartnerGig).
    Story::Get().OwnGigs()[gig->player] = *gig;
    log::Info("own gig: player {} quest {}{}", gig->player, gig->quest,
              gig->goesOn ? ", it goes on beside us" : "");
  } else if (const auto *restrictions = std::get_if<proto::StoryRestrictions>(&m)) {
    // The host's set, kept here for RestrictUpdate; the script hears how
    // many (and acts on its next check).
    Story::Get().Restrictions().Host(*restrictions);
    out.EmplaceBack(
        TandemStoryEvent{.kind = kRestrictions,
                         .player = restrictions->player,
                         .index = static_cast<std::int32_t>(restrictions->effects.size())});
  }
}

Red::DynArray<Red::TweakDBID> Ids(const std::vector<std::uint64_t> &effects) {
  Red::DynArray<Red::TweakDBID> out;
  for (const auto effect : effects)
    out.EmplaceBack(Red::TweakDBID(effect));
  return out;
}

std::uint8_t Byte(std::int32_t value) { return static_cast<std::uint8_t>(value); }

// Our own game's prefabs now, for the guest's mirror (unavailable: as if off
// and nobody's, which the mirror never turns on: the caller checked first).
prefabs::Mirror::Query PrefabsHere(const engine::QuestPrefabsNow &now) {
  return [&now](std::uint64_t prefab) {
    const auto here = now(prefab);
    return prefabs::Local{.on = here.on, .held = here.held};
  };
}

// The mirror's steps made in our world, logged; answers how many of ours
// are on now.
std::int32_t ApplyPrefabs(const std::vector<prefabs::Step> &steps, const char *why) {
  std::size_t on = 0, off = 0;
  for (const auto &step : steps)
    if (engine::SetQuestPrefab(step.prefab, step.on)) {
      ++(step.on ? on : off);
      log::Debug("prefabs: {:#x} {} ({})", step.prefab, step.on ? "on" : "off", why);
    }
  auto &mirror = Story::Get().Prefabs();
  if (on + off > 0)
    log::Info("prefabs: {} of the host's on, {} off ({}): {} of ours on, the host has {}", on, off,
              why, mirror.Ours().size(), mirror.HostSet().size());
  return static_cast<std::int32_t>(mirror.Ours().size());
}
} // namespace

struct TandemStory : Red::IScriptable {
  static bool StoryOn() {
    // The chosen session (tandem.ini's or the co-op menu's).
    return Runtime::Get().config.story && Runtime::Get().ChosenRole() != Config::Role::Off;
  }

  // The quest freeze (engine/quests.cpp): there (tandem.ini quest_freeze =
  // on, layouts as measured), on or off, what it holds.
  static bool FreezeAvailable() { return engine::QuestFreezeAvailable(); }
  static bool Freeze(bool on) { return engine::SetQuestFreeze(on); }
  // The trip home: the freeze off, its held signals dropped (engine/quests.hpp).
  static std::int32_t FreezeDrop() { return engine::DropQuestFreeze(); }
  static bool Frozen() { return engine::QuestFrozen(); }
  static std::uint32_t FreezeHeld() { return engine::QuestFreezeHeld(); }
  static bool FreezeLost() { return engine::QuestFreezeOverflowed(); }
  // Ownership of gigs: grouped with the host (the default) or apart.
  static void Grouped(bool grouped) { engine::SetQuestGrouped(grouped); }
  static bool IsGrouped() { return engine::QuestGrouped(); }
  // Our open-world activities: the host's world leads where we stand
  // (they wait) or ours does (they run).
  static void ActivitiesGrouped(bool grouped) { engine::SetActivitiesGrouped(grouped); }
  // A side character's conversation with its quest options closed on a
  // frozen guest (engine/conversations.hpp): how many scenes are. The
  // story's scenes under way get their talk choices closed on the same tick
  // (engine/storychoices.hpp).
  static std::int32_t KeepConversations() {
    engine::KeepStoryChoices();
    return engine::KeepConversations();
  }
  // A vendor of our own world beside our V (its entity hash, 0 for none)
  // and its shop's record: whether to tell our V its conversation was
  // refused here (core conversations::TellRefusedShop, once per visit).
  // Game thread.
  static bool TellRefusedShop(std::uint64_t entity, Red::TweakDBID vendor) {
    static std::uint64_t told = 0;
    return tandem::conversations::TellRefusedShop(
        entity, entity != 0 && engine::ShopTalkRefused(vendor.value), told);
  }
  // A shop's record: its conversation did not start for our V here, the last
  // time it would have (the host's, or a quest's).
  static bool ShopTalkWithheld(Red::TweakDBID vendor) {
    return engine::ShopTalkWithheld(vendor.value);
  }
  // Spike C2: log phases and their journal nodes.
  static void QuestTrace(bool on) { engine::SetQuestTrace(on); }
  static Red::CString FreezeReport() { return Red::CString(engine::QuestFreezeReport().c_str()); }

  // (test) A scene started outside its quest, by the scene system's own
  // entry (engine/scenetest.cpp; story scene play …, SceneTest.reds). Each
  // answers the line to log.
  static Red::CString ScenePlay(const Red::CString &path, const Red::CString &entry, bool again) {
    return Red::CString(engine::ScenePlay(path.c_str(), entry.c_str(), again).c_str());
  }
  static Red::CString SceneStop() { return Red::CString(engine::SceneStop().c_str()); }
  static Red::CString SceneInfo(const Red::CString &path) {
    return Red::CString(engine::SceneInfo(path.c_str()).c_str());
  }
  static Red::CString SceneCast(bool on) { return Red::CString(engine::SceneCast(on).c_str()); }
  static Red::CString SceneHand(std::uint64_t entity) {
    return Red::CString(engine::SceneHand(entity).c_str());
  }
  static Red::DynArray<std::uint64_t> SceneCastEntities() {
    Red::DynArray<std::uint64_t> out;
    for (const auto entity : engine::SceneCastEntities())
      out.EmplaceBack(entity);
    return out;
  }

  // What the session said since the last call, oldest first.
  static Red::DynArray<TandemStoryEvent> TakeEvents() {
    Red::DynArray<TandemStoryEvent> out;
    auto &story = Story::Get();
    for (const auto &inbound : story.TakeInbound()) {
      story.Note(inbound);
      Flatten(inbound, out);
    }
    return out;
  }

  static std::uint32_t You() { return Story::Get().You(); }
  static std::uint32_t HostId() { return Story::Get().Host(); }

  // Host: journal states (a snapshot: every entry that is not Inactive).
  static void SendJournal(bool snapshot, Red::DynArray<std::uint32_t> hashes,
                          Red::DynArray<std::int32_t> states, Red::DynArray<bool> notify) {
    proto::Journal journal{.snapshot = snapshot};
    for (std::uint32_t i = 0; i < hashes.Size() && i < states.Size() &&
                              journal.entries.size() < proto::kMaxJournalEntries;
         ++i)
      journal.entries.push_back(
          {hashes[i], Byte(states[i]), static_cast<std::uint8_t>(i < notify.Size() && notify[i])});
    if (snapshot)
      log::Info("journal: snapshot of {} entries sent", journal.entries.size());
    Story::Get().Send(std::move(journal));
  }

  static void SendTracked(std::uint32_t hash) { Story::Get().Send(proto::Tracked{hash}); }

  // Host: its PhoneSystem's call (flags: proto::kCall*).
  static void SendCall(Red::CName contact, std::int32_t phase, std::int32_t mode,
                       std::int32_t visuals, std::int32_t flags, std::uint32_t answeredBy) {
    Story::Get().Send(proto::PhoneCall{.contact = contact.hash,
                                       .phase = Byte(phase),
                                       .mode = Byte(mode),
                                       .visuals = Byte(visuals),
                                       .flags = Byte(flags),
                                       .answeredBy = answeredBy});
  }

  // Guest: answer (1), reject (2) or dial (3).
  static void SendPhoneAction(std::int32_t action, Red::CName contact) {
    Story::Get().Send(proto::PhoneAction{.action = Byte(action), .contact = contact.hash});
  }

  // Guest: a text reply (the choice entry's journal hash).
  static void SendReply(std::uint32_t entry) {
    Story::Get().Send(proto::PhoneReply{.choiceEntry = entry});
  }

  // Host: a dialogue line shown (flags proto::kLine*; kLineHide: hidden).
  static void SendLine(std::uint64_t line, std::int32_t type, std::int32_t flags, float duration,
                       std::uint32_t speakerPlayer, Red::CString speakerName, Red::CString text) {
    Story::Get().Send(
        proto::Subtitle{.line = line,
                        .type = Byte(type),
                        .flags = Byte(flags),
                        .duration = duration,
                        .speakerPlayer = speakerPlayer,
                        .speakerName = proto::CutText(speakerName.c_str(), proto::kMaxSpeakerBytes),
                        .text = proto::CutText(text.c_str(), proto::kMaxSubtitleBytes)});
  }

  // Host: its active dialogue hub (no options: closed).
  static void SendHub(std::int32_t hub, std::int32_t flags, Red::CString title,
                      Red::DynArray<Red::CString> texts, Red::DynArray<std::int32_t> types,
                      float timed, float progress) {
    // A timed hub: when its timer began on the host clock (story::TimedStart).
    proto::ChoiceHub message{.hub = hub,
                             .flags = Byte(flags),
                             .title = proto::CutText(title.c_str(), proto::kMaxChoiceBytes),
                             .timedSeconds = timed > 0.f ? timed : 0.f,
                             .timedStartUs =
                                 story::TimedStart(timed, progress, Runtime::Get().HostNowUs())};
    for (std::uint32_t i = 0; i < texts.Size() && message.options.size() < proto::kMaxChoiceOptions;
         ++i)
      message.options.push_back({proto::CutText(texts[i].c_str(), proto::kMaxChoiceBytes),
                                 static_cast<std::uint16_t>(i < types.Size() ? types[i] : 0)});
    Story::Get().Send(std::move(message));
  }

  // Either: our cursor on the hub (kind proto::kCursor*).
  static void SendCursor(std::int32_t hub, std::int32_t index, std::int32_t kind) {
    Story::Get().Send(proto::ChoiceCursor{
        .hub = hub, .index = static_cast<std::int8_t>(index), .kind = Byte(kind)});
  }

  // Either: our scene tier and story flags (proto::kStory*).
  static void SendState(std::int32_t tier, std::int32_t flags) {
    Story::Get().Send(proto::StoryState{.tier = Byte(tier), .flags = Byte(flags)});
  }

  // Host: a quest's journal moved (the gameJournalQuest's hash), our V here.
  static void QuestMoved(std::uint32_t quest, float x, float y, float z) {
    Story::Get().QuestMoved(quest, {x, y, z});
  }

  // Host: our V got a quest reward: the guests that took part get it too.
  // Answers how many.
  static std::int32_t Reward(Red::TweakDBID reward, float x, float y, float z) {
    const auto award = Story::Get().Reward({x, y, z});
    for (const auto player : award.players)
      Story::Get().Send(proto::QuestReward{.reward = reward.value, .quest = award.quest}, player);
    log::Info("reward: {:#x} (quest {:#x}) to {} guest(s)", reward.value, award.quest,
              award.players.size());
    return static_cast<std::int32_t>(award.players.size());
  }

  // Host: a vehicle came into our garage (a quest's, a gig's, a fixer's):
  // the guests that took part are told, by the reward rule. Answers how many.
  static std::int32_t VehicleUnlocked(Red::TweakDBID vehicle, float x, float y, float z) {
    const auto award = Story::Get().Reward({x, y, z});
    for (const auto player : award.players)
      Story::Get().Send(proto::VehicleUnlock{.vehicle = vehicle.value, .quest = award.quest},
                        player);
    log::Info("garage: vehicle {:#x} (quest {:#x}) to {} guest(s)", vehicle.value, award.quest,
              award.players.size());
    return static_cast<std::int32_t>(award.players.size());
  }
  // tandem.ini vehicle_rewards = keep: a vehicle earned with a host is
  // unlocked in our own garage too (credit: only noted in the ledger).
  static bool VehicleRewardsKept() { return Runtime::Get().config.vehicleRewardsKept; }

  // The ledger of what our V earned in co-op (docs/architecture/
  // quest-carryover.md): the save's words in, the words to save out.
  static void CarryLoad(Red::DynArray<std::uint64_t> words) {
    auto &ledger = TheLedger();
    ledger = {};
    const std::vector<std::uint64_t> saved(words.begin(), words.end());
    ledger.Unpack(saved);
    log::Info("ledger: {} words from the save: {} quests, {} vehicles, {} own content",
              saved.size(), ledger.Entries().size(), ledger.Vehicles().size(),
              ledger.Owns().size());
  }
  static Red::DynArray<std::uint64_t> CarryWords() {
    Red::DynArray<std::uint64_t> out;
    for (const auto word : TheLedger().Pack())
      out.EmplaceBack(word);
    return out;
  }
  // A vehicle earned with a host (owned: our own garage had it already).
  // True the first time.
  static bool CarryVehicle(Red::TweakDBID vehicle, std::uint32_t quest, bool owned) {
    return TheLedger().NoteVehicle(vehicle.value, quest, owned);
  }
  // It was unlocked in our own garage.
  static void CarryVehicleKept(Red::TweakDBID vehicle) { TheLedger().KeepVehicle(vehicle.value); }
  // Every vehicle credited; whether one was kept.
  static Red::DynArray<Red::TweakDBID> CarryVehicles() {
    Red::DynArray<Red::TweakDBID> out;
    for (const auto &vehicle : TheLedger().Vehicles())
      out.EmplaceBack(Red::TweakDBID(vehicle.record));
    return out;
  }
  static bool CarryVehicleIsKept(Red::TweakDBID vehicle) {
    const auto *found = TheLedger().FindVehicle(vehicle.value);
    return found && found->kept;
  }

  // Guest: we took part in a step of the host's quest (kind: its
  // gameJournalQuestType; own: our own journal's state of it before the
  // mirror, gameJournalEntryState: 1 not started, 2 active, 3 done, 4 failed).
  // The first note stands.
  static void CarryQuest(std::uint32_t quest, std::int32_t kind, std::int32_t own,
                         Red::CString host) {
    const auto state =
        own >= 1 && own <= 4 ? static_cast<carry::OwnState>(own) : carry::OwnState::Unknown;
    const auto type =
        kind >= 0 && kind <= 9 ? static_cast<carry::QuestKind>(kind) : carry::QuestKind::Unknown;
    TheLedger().NoteQuest(quest, type, state, carry::HostHash(host.c_str()));
    TheLedger().NoteHostName(host.c_str());
  }
  // The host's quest reached its end with us.
  static void CarryCompleted(std::uint32_t quest) { TheLedger().NoteCompleted(quest); }
  // Guest: the host's reward for our V. 0 pay it (recorded now), 1 paid
  // already in co-op, 2 we finished that quest alone before: its XP and eddies
  // (recorded now), never its items.
  static std::int32_t CarryPay(std::uint32_t quest, Red::TweakDBID reward) {
    return static_cast<std::int32_t>(TheLedger().PayReward(quest, reward.value));
  }
  // Our own story pays `reward` for `quest`: false when co-op paid it.
  static bool CarryOwnPays(std::uint32_t quest, Red::TweakDBID reward) {
    return TheLedger().PayInOwnStory(quest, reward.value);
  }
  // The co-op menu's "done in co-op" list (carry::DoneInCoop), its size,
  // and a name as the ledger keeps it (carry::HostHash).
  static Red::DynArray<TandemCarryDone> CarryDone() {
    Red::DynArray<TandemCarryDone> out;
    for (const auto &entry : carry::DoneInCoop(TheLedger()))
      out.PushBack({entry.quest, entry.host, entry.completed});
    return out;
  }
  static std::int32_t CarryDoneCount() {
    return static_cast<std::int32_t>(carry::DoneInCoop(TheLedger()).size());
  }
  static Red::CString CarryHostName(std::uint32_t host) {
    return Red::CString(TheLedger().HostName(host).c_str());
  }
  // "done with NAME": the quest was played with a host of that name.
  static bool CarryWith(std::uint32_t quest, Red::CString host) {
    const auto *entry = TheLedger().Find(quest);
    return entry && entry->host == carry::HostHash(host.c_str());
  }
  // One line for tools/game.sh cmd carry.
  static Red::CString CarryReport() {
    const auto &ledger = TheLedger();
    std::size_t completed = 0, rewards = 0;
    for (const auto &entry : ledger.Entries()) {
      completed += entry.completed ? 1 : 0;
      rewards += entry.rewards;
    }
    const auto line = std::format(
        "ledger: {} quests taken part in ({} completed, {} rewards paid), {} pending for our "
        "world, {} vehicles",
        ledger.Entries().size(), completed, rewards, ledger.Pending().size(),
        ledger.Vehicles().size());
    return Red::CString(line.c_str());
  }

  // ---- our own content done apart (docs/architecture/quest-carryover.md,
  // "A guest's own content at home"; tandem/owncontent.hpp) ----

  // Guest, at each open-world check: the activity pins our own game just
  // completed (`ours`: our world leads here), never one the mirror set.
  static Red::DynArray<std::uint32_t> OwnWatch(bool ours, Red::DynArray<std::uint32_t> markers,
                                               Red::DynArray<std::int32_t> phases) {
    Red::DynArray<std::uint32_t> out;
    for (const auto marker :
         TheOwn().watch.Check(ours, Pins(markers, phases), Story::Get().OpenWorld().Ours()))
      out.EmplaceBack(marker);
    return out;
  }
  // A change of our journal is our own gig done (gameJournalQuestType,
  // gameJournalEntryState of the quest entry, apart from the host).
  static bool OwnGigDone(std::int32_t kind, std::int32_t state, bool apart) {
    return own::GigDone(kind, state, apart);
  }
  // A gig of ours under way where our V stands (own::GigHold): an objective
  // of it done; its quest's hash (0: none); whether our game holds the region.
  static bool OwnGigMoved(std::int32_t kind, std::int32_t state, bool apart) {
    return own::GigMoved(kind, state, apart);
  }
  static void OwnGigAt(std::uint32_t quest, float x, float y, float z, float now) {
    TheOwn().hold.Moved(quest, {x, y, z}, now);
  }
  static std::uint32_t OwnGigUnderWay() { return TheOwn().hold.Quest(); }
  static bool OwnGigHolds(float x, float y, float z, bool active, bool hostScene, float now) {
    return TheOwn().hold.Update({x, y, z}, active, hostScene, now);
  }
  // Guest: said to the host as it changes. Host: a guest's, its quest (0:
  // none) and whether it goes on beside us. Whether to tell it now
  // (own::GigNear: 0 nothing, 1 say it, 2 the approach is over).
  static void SendOwnGig(std::uint32_t quest, bool goesOn) {
    Story::Get().Send(proto::OwnGig{
        .quest = quest, .goesOn = static_cast<std::uint8_t>(quest != 0 && goesOn ? 1 : 0)});
  }
  static std::uint32_t PartnerGig(std::uint32_t player) {
    const auto &gigs = Story::Get().OwnGigs();
    const auto it = gigs.find(player);
    return it == gigs.end() ? 0 : it->second.quest;
  }
  static bool PartnerGigGoesOn(std::uint32_t player) {
    const auto &gigs = Story::Get().OwnGigs();
    const auto it = gigs.find(player);
    return it != gigs.end() && it->second.goesOn != 0;
  }
  static std::int32_t OwnGigNear(bool said, float metres) {
    return static_cast<std::int32_t>(own::GigNearOf(said, metres));
  }
  // Any thread (the reward and journal hooks): queued for the tick.
  static void OwnRewardSeen(Red::TweakDBID reward) {
    auto &own = TheOwn();
    const std::lock_guard guard(own.lock);
    if (own.rewards.size() < 256)
      own.rewards.push_back(reward.value);
  }
  static void OwnJournalSeen(std::uint32_t hash) {
    auto &own = TheOwn();
    const std::lock_guard guard(own.lock);
    if (own.journal.size() < 256)
      own.journal.push_back(hash);
  }
  // Game thread: the journal changes queued since the last call.
  static Red::DynArray<std::uint32_t> OwnJournalTake() {
    auto &own = TheOwn();
    std::vector<std::uint32_t> taken;
    {
      const std::lock_guard guard(own.lock);
      taken.swap(own.journal);
    }
    Red::DynArray<std::uint32_t> out;
    for (const auto hash : taken)
      out.EmplaceBack(hash);
    return out;
  }
  // Game thread: a reward the host's game sent us (or a partner's race) is
  // about to be given: its RewardEvent is not our own world's.
  static void OwnHostGave(Red::TweakDBID reward, float now) {
    TheOwn().hostGave.emplace_back(reward.value, now);
  }
  // Guest in a session: our own content done (an activity by its pin's
  // journal path hash, a gig by its quest's hash; `questDone`: its journal
  // quest Succeeded), noted in the ledger and for its rewards.
  static void OwnDone(std::uint32_t key, bool gig, bool questDone, float now) {
    TheLedger().NoteOwn(key, gig, questDone);
    TheOwn().tally.Done(key, now);
  }
  // Guest in a session, each tick: the rewards our own world paid matched to
  // our own content (the ledger's, never paid again at home); answers how
  // many were noted.
  static std::int32_t OwnTick(float now) {
    auto &own = TheOwn();
    std::vector<std::uint64_t> seen;
    {
      const std::lock_guard guard(own.lock);
      seen.swap(own.rewards);
    }
    std::erase_if(own.hostGave, [now](const auto &gave) {
      return now - gave.second > story::kRewardWindow || now < gave.second;
    });
    for (const auto reward : seen) {
      const auto host = std::ranges::find_if(
          own.hostGave, [reward](const auto &gave) { return gave.first == reward; });
      if (host != own.hostGave.end()) {
        own.hostGave.erase(host);
        continue;
      }
      own.tally.Reward(reward, now);
    }
    std::int32_t noted = 0;
    for (const auto &[key, reward] : own.tally.Settle(now)) {
      TheLedger().NoteOwnReward(key, reward);
      log::Info("own: reward {} of our own content {} noted (never paid again at home)", reward,
                key);
      ++noted;
    }
    return noted;
  }
  // The session is over: nothing of it is matched any more.
  static void OwnClear() {
    TheOwn().hold.Clear();
    auto &own = TheOwn();
    own.watch.Reset();
    own.tally.Clear();
    own.hostGave.clear();
    const std::lock_guard guard(own.lock);
    own.rewards.clear();
    own.journal.clear();
  }
  // The ledger's own content: every key; one's state (bits: 1 noted, 2 a
  // gig, 4 its quest done, 8 made to stand at home); it stands now.
  static Red::DynArray<std::uint32_t> OwnKeys() {
    Red::DynArray<std::uint32_t> out;
    for (const auto &own : TheLedger().Owns())
      out.EmplaceBack(own.key);
    return out;
  }
  static std::int32_t OwnStateOf(std::uint32_t key) {
    const auto *own = TheLedger().FindOwn(key);
    if (!own)
      return 0;
    return 1 | (own->gig ? 2 : 0) | (own->questDone ? 4 : 0) | (own->applied ? 8 : 0);
  }
  static void OwnApplied(std::uint32_t key) { TheLedger().OwnApplied(key); }
  // At home: the own content this reward was paid for in a session.
  static Red::DynArray<std::uint32_t> OwnPaidFor(Red::TweakDBID reward) {
    Red::DynArray<std::uint32_t> out;
    for (const auto key : TheLedger().OwnPaidFor(reward.value))
      out.EmplaceBack(key);
    return out;
  }
  // At home, one noted piece at a pass (own::StepAtHome): 0 wait for its
  // pin, 1 it stands, 2 make it stand now.
  static std::int32_t OwnHomeStep(bool applied, bool pinFound, std::int32_t tries) {
    return static_cast<std::int32_t>(own::StepAtHome(applied, pinFound, tries));
  }
  // At home: whether that reward is held back (own::HomeHolds).
  static bool OwnHomeHolds(float sinceApplied, float distance) {
    return own::HomeHolds(sinceApplied, distance);
  }
  // The catalogue, by a pin's journal id (JournalEntry.GetId): known, its
  // facts, its pin's and its journal quest's paths ("" none).
  static bool OwnKnown(Red::CString id) { return own::Find(id.c_str()) != nullptr; }
  static Red::DynArray<Red::CString> OwnFacts(Red::CString id) {
    Red::DynArray<Red::CString> out;
    if (const auto *content = own::Find(id.c_str()))
      for (const auto fact : own::FactsOf(*content))
        out.EmplaceBack(Red::CString(std::string(fact).c_str()));
    return out;
  }
  static Red::DynArray<Red::CString> OwnPeople(Red::CString id) {
    Red::DynArray<Red::CString> out;
    for (const auto ref : own::PeopleOf(id.c_str()))
      out.EmplaceBack(Red::CString(std::string(ref).c_str()));
    return out;
  }
  // Whether they are switched off now (own::PeopleGo).
  static bool OwnPeopleGo(std::int32_t bodies, float nearest, bool seen) {
    return own::PeopleGo(bodies, nearest, seen);
  }
  // A community (its one `entry`, or all) or a spawner switched as the
  // game's quest nodes do (engine/communities.hpp). False: nothing asked.
  // `phase` (switched on): the one that entry is to play. A spawner goes on
  // in a test game alone (its slot has no hash to be checked by).
  static bool SwitchPeople(std::uint64_t node, Red::CName entry, bool spawner, bool on,
                           Red::CName phase) {
    if (spawner)
      return (!on || Runtime::Get().config.test) && engine::SwitchSpawner(node, on);
    return engine::SwitchCommunity(node, entry.hash, on, phase.hash);
  }
  static Red::CString OwnPinPath(Red::CString id) {
    const auto *content = own::Find(id.c_str());
    return Red::CString(content ? std::string(content->pin).c_str() : "");
  }
  static Red::CString OwnQuestPath(Red::CString id) {
    const auto *content = own::Find(id.c_str());
    return Red::CString(content ? std::string(content->quest).c_str() : "");
  }
  // The gigs done apart that stand in this world (the ledger's, by
  // catalogue id): the quest node hook refuses their own phases from now on
  // (engine::SetApartGigs; progression.md, "The graph position"). Answers
  // how many have phases refused (-1: the hook cannot). A gig with no phase
  // known, or the hook unable, is left as it is: a fallback, its scene may
  // play again at its spot.
  static std::int32_t OwnGigsApart(Red::DynArray<Red::CString> ids) {
    std::vector<std::string> list;
    for (const auto &id : ids)
      list.emplace_back(id.c_str());
    const auto set = engine::SetApartGigs(list);
    if (!set.on && !list.empty())
      Degradations::Get().Fallback(
          "own content partly done",
          std::format("{} gig(s) done apart: the quest node hook is not in, their phases run "
                      "(their scene may play again)",
                      list.size()));
    for (const auto &unknown : set.unknown)
      Degradations::Get().Fallback(
          "own content partly done",
          std::format("gig {}: no quest phase of its own in the catalogue, it runs (its scene "
                      "may play again)",
                      unknown));
    return set.on ? static_cast<std::int32_t>(set.gigs) : -1;
  }
  // The gigs a save's ledger (its durable words) has made to stand in its
  // world: their journal quest hashes (own::StandingGigs), read at the
  // attach whatever the session.
  static Red::DynArray<std::uint32_t> OwnStandingGigs(Red::DynArray<std::uint64_t> words) {
    const std::vector<std::uint64_t> saved(words.begin(), words.end());
    Red::DynArray<std::uint32_t> out;
    for (const auto key : own::StandingGigs(saved))
      out.EmplaceBack(key);
    return out;
  }
  // (test) Every gig with a phase in the catalogue; the hook's line.
  static Red::DynArray<Red::CString> OwnGigIds() {
    Red::DynArray<Red::CString> out;
    std::string last;
    for (const auto &gig : own::GigPhases())
      if (gig.id != last) {
        last = gig.id;
        out.EmplaceBack(Red::CString(last.c_str()));
      }
    return out;
  }
  static Red::CString OwnGigsReport() { return Red::CString(engine::ApartGigsReport().c_str()); }

  // Host: a story status effect came onto our V (applied) or went.
  static void SendEffect(Red::TweakDBID effect, bool applied) {
    Story::Get().Send(proto::StoryEffect{.effect = effect.value, .applied = applied});
  }

  // ---- story restrictions (docs/architecture/story.md, "Restrictions") ----

  // Host: the gameplay restrictions our story has on our V now (any order).
  // Sent when the set changed; true then.
  static bool SendRestrictions(Red::DynArray<Red::TweakDBID> effects) {
    std::vector<std::uint64_t> set;
    for (const auto &effect : effects)
      set.push_back(effect.value);
    std::ranges::sort(set);
    set.erase(std::unique(set.begin(), set.end()), set.end());
    if (set.size() > proto::kMaxStoryRestrictions)
      set.resize(proto::kMaxStoryRestrictions);
    auto &story = Story::Get();
    if (set == story.Sent())
      return false;
    story.Sent() = set;
    Story::Get().Send(proto::StoryRestrictions{.effects = std::move(set)});
    return true;
  }

  // ---- quest prefabs (docs/architecture/story.md, "Quest prefabs") ----

  // Once a second. Host: our quests' prefabs now, sent when they changed;
  // answers how many are on. Guest: the host's set made true in our world
  // while `shown` (the host's world is here, or we are grouped with the host;
  // tandem.ini quest_prefabs), what we changed put back when not, and our own
  // story's that the host's world lacks turned off once `beside` the host;
  // answers how many of ours are on. -1: unavailable (the layout check
  // failed: said once in the log), nothing done.
  static std::int32_t PrefabsTick(bool host, bool shown, bool beside) {
    auto &story = Story::Get();
    if (host) {
      std::vector<std::uint64_t> on;
      if (!engine::QuestPrefabsOn(on))
        return -1;
      const auto count = on.size();
      if (count > proto::kMaxWorldPrefabs)
        on.resize(proto::kMaxWorldPrefabs);
      if (!story.PrefabsSaid() || on != story.PrefabsSent()) {
        log::Info("prefabs: our quests have {} prefab(s) on, said to the guests", on.size());
        if (count > on.size())
          Degradations::Get().Fallback(
              "host prefabs cut",
              std::format("our quests have {} on, {} are said", count, on.size()));
        story.PrefabsSent() = on;
        story.PrefabsSaid() = true;
        story.Send(proto::WorldPrefabs{.prefabs = on});
      }
      return static_cast<std::int32_t>(on.size());
    }
    if (!engine::QuestPrefabsAvailable())
      return -1;
    const bool wanted = shown && Runtime::Get().config.questPrefabs;
    auto &mirror = story.Prefabs();
    const auto before = mirror.Ours().size();
    const auto reapplied = mirror.Reapplied();
    const auto put = mirror.Put().size();
    const engine::QuestPrefabsNow now;
    const auto steps =
        mirror.Update(wanted, PrefabsHere(now),
                      beside ? story.WorldKeys().StoryOf(now.On()) : std::vector<std::uint64_t>{});
    if (mirror.Put().size() > put)
      log::Info("prefabs: {} of our own story's off: the host's world does not have them",
                mirror.Put().size() - put);
    // Ours that went with no step: our own quests asked for them (held), the
    // engine's to release now. Said, or a leave that finds none is a riddle.
    const auto ons = static_cast<std::size_t>(std::ranges::count_if(steps, &prefabs::Step::on));
    const auto added = ons - (mirror.Reapplied() - reapplied);
    if (const auto expected = before + added - (steps.size() - ons);
        mirror.Ours().size() < expected)
      log::Info("prefabs: {} of the host's left to our own quests (their phases asked for them)",
                expected - mirror.Ours().size());
    return ApplyPrefabs(steps, wanted ? "grouped" : "apart");
  }

  // Guest: the session is over (we leave, or the host vanished): what we
  // turned on, off again (one our own quest asked for meanwhile stays).
  // Answers how many went off; -1: unavailable.
  static std::int32_t PrefabsLift() {
    if (!engine::QuestPrefabsAvailable()) {
      if (const auto ours = Story::Get().Prefabs().Ours().size(); ours > 0)
        log::Warn("prefabs: the leave cannot reach the quest prefabs ({}): {} of the host's left "
                  "as they are",
                  engine::QuestPrefabsReport(), ours);
      Story::Get().Prefabs().Lift([](std::uint64_t) { return prefabs::Local{}; });
      return -1;
    }
    auto &mirror = Story::Get().Prefabs();
    const auto ours = mirror.Ours().size();
    const auto host = mirror.HostSet().size();
    const auto steps = mirror.Lift(PrefabsHere(engine::QuestPrefabsNow{}));
    ApplyPrefabs(steps, "leave");
    const auto off =
        std::ranges::count_if(steps, [](const prefabs::Step &step) { return !step.on; });
    // Nothing off while the host had some: why, in the log (prefabs-guest's
    // leave said nothing, 2026-12-01).
    if (off == 0 && host > 0)
      log::Info("prefabs: the leave turns none of the host's {} off: {} of them ours (held by "
                "our own quests)",
                host, ours);
    return static_cast<std::int32_t>(off);
  }

  // Guest: the trip home's leave (story-coop.md, decision 7): our own save
  // loads next, so nothing is turned off in place; what we turned on is
  // forgotten (a mirror that kept it would turn our own world's off at the
  // next session's leave). Answers how many of ours were on.
  static std::int32_t PrefabsForget() {
    auto &mirror = Story::Get().Prefabs();
    const auto ours = mirror.Ours().size();
    mirror.Lift([](std::uint64_t) { return prefabs::Local{}; });
    return static_cast<std::int32_t>(ours);
  }

  // `cmd story prefabs`: the handler's counts, the host's set, ours.
  static Red::CString PrefabsReport() {
    auto &mirror = Story::Get().Prefabs();
    const auto line = std::format("{}; the host's set {}, {} of them ours, {} put on again, "
                                  "{} of our own story's off",
                                  engine::QuestPrefabsReport(), mirror.HostSet().size(),
                                  mirror.Ours().size(), mirror.Reapplied(), mirror.Put().size());
    return Red::CString(line.c_str());
  }

  // ---- open-world activities (docs/architecture/story.md, "Open-world
  // activities") ----

  // Our activity pins as the script read them: each marker (its journal path
  // hash) with its phase now (gamedataMappinPhase) and whether the player
  // tracks it (none given: not tracked).
  static std::vector<openworld::Seen> Pins(const Red::DynArray<std::uint32_t> &markers,
                                           const Red::DynArray<std::int32_t> &phases,
                                           const Red::DynArray<bool> *tracked = nullptr) {
    std::vector<openworld::Seen> out;
    const auto n = std::min(markers.Size(), phases.Size());
    out.reserve(n);
    for (std::uint32_t i = 0; i < n; ++i)
      if (markers[i] != 0 && phases[i] >= 0 && phases[i] < openworld::kPhases)
        out.push_back({markers[i], static_cast<std::uint8_t>(phases[i]),
                       tracked && i < tracked->Size() && (*tracked)[i]});
    return out;
  }

  static Red::DynArray<TandemActivityStep> Steps(const std::vector<openworld::Step> &steps) {
    Red::DynArray<TandemActivityStep> out;
    for (const auto &step : steps)
      out.EmplaceBack(
          TandemActivityStep{.marker = step.marker, .phase = step.phase, .track = step.track});
    return out;
  }

  // Host, every few seconds: our world's done activities, sent when they
  // changed (and once a session at the first check); answers how many.
  static std::int32_t ActivitiesSend(Red::DynArray<std::uint32_t> markers,
                                     Red::DynArray<std::int32_t> phases) {
    auto &story = Story::Get();
    const auto done = openworld::DoneOf(Pins(markers, phases));
    const auto &running = story.OpenWorldRunning();
    if (!story.OpenWorldSaid() || done != story.OpenWorldSent() ||
        running != story.OpenWorldRunningSent()) {
      log::Info("openworld: our world has {} NCPD activit{} done and {} airdrop(s) running, said "
                "to the guests",
                done.size(), done.size() == 1 ? "y" : "ies", running.size());
      story.OpenWorldSent() = done;
      story.OpenWorldRunningSent() = running;
      story.OpenWorldSaid() = true;
      story.Send(proto::OpenWorldDone{.markers = done, .active = running});
    }
    return static_cast<std::int32_t>(done.size());
  }

  // Guest, every few seconds: the pins to set now, the host's state while
  // `grouped`, our own put back when not (`tracked`: the player tracks it).
  static Red::DynArray<TandemActivityStep> ActivitiesSteps(bool grouped,
                                                           Red::DynArray<std::uint32_t> markers,
                                                           Red::DynArray<std::int32_t> phases,
                                                           Red::DynArray<bool> tracked) {
    return Steps(Story::Get().OpenWorld().Update(grouped, Pins(markers, phases, &tracked)));
  }

  // Guest: the session is over (we leave, or the host vanished): every pin
  // we set, back to its own phase.
  static Red::DynArray<TandemActivityStep> ActivitiesLift() {
    return Steps(Story::Get().OpenWorld().Lift());
  }

  // Guest: what the host's set added since the last call (to credit).
  static Red::DynArray<std::uint32_t> ActivitiesAdded() {
    Red::DynArray<std::uint32_t> out;
    for (const auto marker : std::exchange(Story::Get().OpenWorldAdded(), {}))
      out.EmplaceBack(marker);
    return out;
  }

  // Guest: our own phase of a pin we set (-1: not one of ours: the pin
  // shows our own).
  static std::int32_t ActivityOwnPhase(std::uint32_t marker) {
    const auto &ours = Story::Get().OpenWorld().Ours();
    const auto it = ours.find(marker);
    return it == ours.end() ? -1 : it->second;
  }

  // Guest: whose world leads where we stand (openworld::LeadOf): 0 ours, 1
  // another's (our activities wait), 2 the host's (our pins show its state).
  static std::int32_t ActivitiesLead(bool grouped, std::uint32_t leader, std::uint32_t you,
                                     std::uint32_t host) {
    return static_cast<std::int32_t>(openworld::LeadOf(grouped, leader, you, host));
  }

  // Guest: an activity the host's world finished is credited to us
  // (openworld::Credited: mirrored, within the reward rule's reach).
  static bool ActivityCredited(bool mirrored, float distance) {
    return openworld::Credited(mirrored, distance);
  }

  // Guest: our own state of an activity for the ledger (openworld::OwnState:
  // 3 done in our world, else 1); `phase`: its pin's now (-1: not on our map).
  static std::int32_t ActivityOwnState(std::uint32_t marker, std::int32_t phase) {
    return openworld::OwnState(ActivityOwnPhase(marker), phase);
  }

  // Whether a point-of-interest pin is an open-world activity's, the NCPD
  // scanner's or Dogtown's (openworld::IsActivityPin): its variant, the id
  // of the journal folder its entry is in ("" none).
  static bool ActivityPin(std::int32_t variant, Red::CString folder) {
    return openworld::IsActivityPin(variant, folder.c_str());
  }

  // Whether a point-of-interest pin is one that shows only while its
  // activity runs (Dogtown's airdrops: openworld::IsRunningPin).
  static bool RunningPin(std::int32_t variant, Red::CString folder) {
    return openworld::IsRunningPin(variant, folder.c_str());
  }

  // Host, before ActivitiesSend: our running pins now, where each stands.
  static void ActivitiesRunning(Red::DynArray<std::uint32_t> markers, Red::DynArray<float> x,
                                Red::DynArray<float> y, Red::DynArray<float> z) {
    std::vector<proto::OpenWorldActive> pins;
    const auto n = std::min({markers.Size(), x.Size(), y.Size(), z.Size()});
    for (std::uint32_t i = 0; i < n; ++i)
      pins.push_back({.marker = markers[i], .position = {x[i], y[i], z[i]}});
    Story::Get().OpenWorldRunning() = openworld::ActiveOf(std::move(pins));
  }

  // Guest: the host's running pins to show on our map (none unless the
  // host's world leads where we stand: `mirrored`).
  static Red::DynArray<TandemActivityAt> ActivitiesHostRunning(bool mirrored) {
    Red::DynArray<TandemActivityAt> out;
    for (const auto &pin : Story::Get().OpenWorld().Active(mirrored))
      out.EmplaceBack(TandemActivityAt{
          .marker = pin.marker, .x = pin.position.x, .y = pin.position.y, .z = pin.position.z});
    return out;
  }

  // A pin's phase, the engine's way (engine/mappins.hpp): false when the
  // feature is off or the pin is not a point of interest.
  static bool SetPoiPhase(Red::Handle<Red::game::mappins::IMappin> mappin, std::int32_t phase) {
    if (phase < 0 || phase >= openworld::kPhases)
      return false;
    return engine::SetPoiPhase(mappin.instance, static_cast<std::uint8_t>(phase));
  }

  // A pin tracked again the engine's way (engine/mappins.hpp): `system` is
  // the game's MappinSystem, `id` the pin's NewMappinID value; false when
  // the feature is off or the engine faulted.
  static bool TrackPin(Red::Handle<Red::IScriptable> system, std::uint64_t id) {
    return engine::TrackPin(system.instance, id);
  }

  // `cmd openworld`: the host's set, ours set, put back by our game.
  static Red::CString ActivitiesReport() {
    auto &story = Story::Get();
    const auto &mirror = story.OpenWorld();
    const auto line =
        std::format("the host's set {}, {} of our pins set to it ({} set again, {} to track "
                    "again), we said {} done; activity marks {}, our activities {}",
                    mirror.HostSet().size(), mirror.Ours().size(), mirror.Reapplied(),
                    mirror.Untracked().size(),
                    story.OpenWorldSaid() ? std::to_string(story.OpenWorldSent().size()) : "none",
                    engine::FeatureIsOn(engine::feature::kActivityMarks) ? "on" : "off",
                    engine::ActivitiesGrouped() ? "wait" : "run");
    return Red::CString(line.c_str());
  }

  // ---- story gates (docs/architecture/story.md, "Story gates") ----

  // Our story gates (proto::kGate* bits) as our game has them now: sent
  // when they changed; true then.
  static bool SendGates(std::int32_t flags) {
    auto &story = Story::Get();
    const auto mine = static_cast<std::int32_t>(flags & proto::kGateFlags);
    if (mine == story.GatesSent())
      return false;
    story.GatesSent() = mine;
    story.Send(proto::StoryGates{.flags = static_cast<std::uint8_t>(mine)});
    return true;
  }
  // A player's story gates as last heard (-1: never).
  static std::int32_t GatesOf(std::uint32_t player) {
    const auto &gates = Story::Get().GatesOf();
    const auto it = gates.find(player);
    return it == gates.end() ? -1 : it->second;
  }
  // The gates the host's story has open and the guest's keeps closed (bits:
  // 1 the Watson lockdown, 2 Dogtown's gate).
  static std::int32_t GatesBehind(std::int32_t host, std::int32_t guest) {
    std::int32_t out = 0;
    for (const auto gate : gates::Behind(Byte(host), Byte(guest)))
      out |= 1 << static_cast<int>(gate);
    return out;
  }
  // Guest, each check: the gate whose closed side we stand at with the host
  // past it, once per crossing (1 Watson, 2 Dogtown; 0: none). `distance`:
  // to the host's V (-1: not drawn).
  static std::int32_t GateMet(std::int32_t host, std::int32_t ours, float distance) {
    const auto met =
        Story::Get().GateWatcher().Update(Byte(host), Byte(ours), distance >= 0.f, distance);
    return met ? 1 << static_cast<int>(*met) : 0;
  }

  // ---- quest interactions (docs/architecture/story.md, "Quest interactions") ----

  // tandem.ini quest_interact (story on).
  static bool InteractOn() { return StoryOn() && Runtime::Get().config.questInteract; }
  // A CName as the number the session names it by.
  static std::uint64_t NameKey(Red::CName name) { return name.hash; }
  // Guest: our V chose `choice` on the host's object `entity` (placed in
  // the world: its id is the same in every game), standing at x, y, z. The question's number (its
  // answer names it, TakeEvents kind 61).
  static std::uint32_t SendInteract(Red::EntityID entity, Red::CName choice, std::uint64_t detail,
                                    Red::CName layer, std::int32_t flags, float x, float y,
                                    float z) {
    auto &story = Story::Get();
    const auto seq = story.NextInteractSeq();
    story.Send(
        proto::QuestInteract{.target = entity.hash,
                             .choice = choice.hash,
                             .detail = detail,
                             .layer = layer.hash,
                             .seq = seq,
                             .position = {x, y, z},
                             .timeUs = Runtime::Get().StampUs(),
                             .verdict = proto::kInteractAsk,
                             .flags = static_cast<std::uint8_t>(flags & proto::kInteractFlags)});
    return seq;
  }
  // Guest: what the host answered of this choice on this object this
  // session (proto::kInteract*), -1 never asked.
  static std::int32_t InteractKnown(Red::EntityID entity, Red::CName choice, std::uint64_t detail) {
    const auto known = Story::Get().InteractKnown().Get({entity.hash, choice.hash, detail});
    return known ? static_cast<std::int32_t>(*known) : -1;
  }
  // Host: our game's verdict on guest `player`'s question `seq`.
  static void AnswerInteract(std::uint32_t player, std::uint32_t seq, std::int32_t verdict) {
    auto &asks = Story::Get().InteractAsks();
    const auto it = asks.find({player, seq});
    if (it == asks.end() || verdict <= proto::kInteractAsk || verdict > proto::kInteractVerdictMax)
      return;
    auto answer = it->second.ask;
    asks.erase(it);
    answer.verdict = static_cast<std::uint8_t>(verdict);
    log::Info("interact: player {}'s {:#x} on {:#x}: {}", player, answer.choice, answer.target,
              interact::VerdictName(answer.verdict));
    Story::Get().Send(answer, player);
  }
  // Host: could guest `player`'s V reach our object at x, y, z when it
  // asked question `seq`? (Lag compensated: tandem/interact.hpp.)
  static bool InteractInReach(std::uint32_t player, std::uint32_t seq, float x, float y, float z) {
    const auto &asks = Story::Get().InteractAsks();
    const auto it = asks.find({player, seq});
    if (it == asks.end())
      return false;
    const auto &ask = it->second.ask;
    const auto reach = Runtime::Get().ReachOfObject(player, ask.position, {x, y, z}, ask.timeUs,
                                                    it->second.arrivalUs);
    log::Info("interact: player {} {:.1f} m from the object ({:.1f} m off its track): {}", player,
              reach.distance, reach.claimOff, reach.ok ? "in reach" : "too far");
    return reach.ok;
  }
  // The safety valve (the exception file's `interact` lines): 1 the record
  // is one only the host's V may use (host), 2 one a guest's use is always
  // asked for (allow), 0 neither (the default for everything).
  static std::int32_t InteractOverride(Red::TweakDBID record) {
    const auto list = Exceptions();
    bool allow = false;
    for (const auto &entry : list->Entries()) {
      if (entry.kind != exceptions::Kind::Interact || Red::TweakDBID(entry.key) != record)
        continue;
      if (entry.verdict == "host")
        return 1;
      allow = true;
    }
    return allow ? 2 : 0;
  }
  // A phone contact whose calls and texts are the host's alone (the
  // exception file's `contact` lines: the romance partners).
  static bool HostOnlyContact(Red::CString contact) {
    return exceptions::HostOnlyContact(*Exceptions(), contact.c_str());
  }
  // Would the action of class `action`, on an entity of class `entity` with
  // state `state`, cast its doer in a workspot (engine/casts.hpp)? 1 yes,
  // 0 no, -1 unknown.
  static std::int32_t ActionCasts(Red::CName entity, Red::CName state, Red::CName action) {
    std::string why;
    return static_cast<std::int32_t>(
        engine::ActionCastsDoer(entity.hash, state.hash, action.hash, why));
  }

  // Host: `npc` acts in the scene we announce (scene replay's cast).
  static bool SceneCasts(std::uint32_t npc) { return Story::Get().Stage().Casts(npc); }

  // Host: the backstop's word on a guest's act on an NPC (story::GuestAct: 0
  // a strike, 1 a takedown, 2 a quickhack), with `moment` whether our V is
  // in a restricted moment and what the NPC is (story::SceneActor): 0 let
  // through, 1 refused, 2 refused and to be said in the log (once a second
  // for each kind of act).
  static std::int32_t BackstopRefuses(bool moment, bool cast, bool questNpc, bool kept,
                                      bool inScene, std::int32_t act) {
    const auto verdict = Story::Get().Backstop().Judge(
        moment, {.cast = cast, .quest = questNpc, .kept = kept, .inScene = inScene},
        static_cast<story::GuestAct>(std::clamp(act, 0, 2)), Runtime::Get().HostNowUs());
    return verdict.refuse ? (verdict.log ? 2 : 1) : 0;
  }

  // Guest, a few times a second: what to put on our V now: the host's set
  // while it is in the host's story moment (the posture's word, PostureUpdate),
  // plus `holds`. What to take off: RestrictRemovals.
  static Red::DynArray<Red::TweakDBID> RestrictUpdate(Red::DynArray<Red::TweakDBID> holds) {
    auto &kept = Story::Get();
    std::vector<std::uint64_t> wanted;
    for (const auto &hold : holds)
      wanted.push_back(hold.value);
    auto change =
        kept.Restrictions().Update(kept.Posture().InMoment(), wanted,
                                   kept.Posture().Answer().beside, Runtime::Get().HostNowUs());
    kept.Removals().insert(kept.Removals().end(), change.remove.begin(), change.remove.end());
    return Ids(change.apply);
  }
  // Guest: what to take off our V now (ours, no longer wanted), once.
  static Red::DynArray<Red::TweakDBID> RestrictRemovals() {
    return Ids(std::exchange(Story::Get().Removals(), {}));
  }
  // Guest: the session is over or the host gone: all of ours to take off
  // (RestrictRemovals), the host's set forgotten.
  static void RestrictLift() {
    auto &story = Story::Get();
    const auto change = story.Restrictions().Lift();
    story.Removals().insert(story.Removals().end(), change.remove.begin(), change.remove.end());
    story.Posture().LeaveMoment();
  }
  // Guest: our V had it already, or its own game put it on again: theirs.
  static void RestrictTheirs(Red::TweakDBID effect) {
    Story::Get().Restrictions().Theirs(effect.value);
  }
  // Guest: our V lost it, not through us.
  static void RestrictGone(Red::TweakDBID effect) {
    Story::Get().Restrictions().Gone(effect.value);
  }
  static bool RestrictHolds(Red::TweakDBID effect) {
    return Story::Get().Restrictions().Holds(effect.value);
  }
  static bool RestrictOurs(Red::TweakDBID effect) {
    return Story::Get().Restrictions().Ours(effect.value);
  }
  // Guest, once a second: the restrictions its V wears (and `travel`, a quest's
  // own lock on fast travel, by its reason) against the reasons there are for
  // one (story::Locks; facts: 1 our own story waits, 2 apart, 4 our V is not
  // free, 8 a call is on, 16 a contest). Those to lift, as indices of `on`; its
  // size for `travel`.
  static Red::DynArray<std::int32_t> LocksStray(Red::DynArray<Red::TweakDBID> on, Red::CName travel,
                                                std::int32_t facts, float now) {
    auto &kept = Story::Get();
    std::vector<story::LockOn> locks;
    for (const auto &id : on)
      locks.push_back({.id = id.value, .held = kept.Restrictions().Holds(id.value)});
    if (travel.hash != 0)
      locks.push_back({.id = travel.hash});
    Red::DynArray<std::int32_t> out;
    for (const auto index : kept.Locks().Update(locks,
                                                {.frozen = (facts & 1) != 0,
                                                 .apart = (facts & 2) != 0,
                                                 .busy = (facts & 4) != 0,
                                                 .call = (facts & 8) != 0,
                                                 .contest = (facts & 16) != 0},
                                                now))
      out.PushBack(index);
    return out;
  }
  // Guest: its seat in the host's calls (story::GuestCall, Phone.reds).
  static void CallTold(Red::CName contact, std::int32_t phase) {
    Story::Get().GuestCall().Told(contact.hash, phase);
  }
  static void CallListen(bool on) { Story::Get().GuestCall().Listen(on); }
  static void CallTake(bool inIt) {
    auto &call = Story::Get().GuestCall();
    inIt ? call.Take() : call.HangUp();
  }
  static void CallClear(bool all) { Story::Get().GuestCall().Clear(all); }
  // 0 none, 1 rings, 2 on.
  static std::int32_t CallShown(bool busy, float now) {
    return static_cast<std::int32_t>(Story::Get().GuestCall().Shown(busy, now));
  }
  // 1 the host has one, 2 we listen to them all, 4 we are in this one, 8 we
  // hung up on it.
  static std::int32_t CallSeat() {
    const auto &call = Story::Get().GuestCall();
    return (call.Live() ? 1 : 0) | (call.Listens() ? 2 : 0) | (call.In() ? 4 : 0) |
           (call.Left() ? 8 : 0);
  }
  static bool RestrictInMoment() { return Story::Get().Posture().InMoment(); }
  static Red::DynArray<Red::TweakDBID> RestrictHostSet() {
    return Ids(Story::Get().Restrictions().HostSet());
  }

  // ---- spectating (docs/architecture/story.md, "Spectating") ----

  // tandem.ini spectate, and not turned off for this session.
  static bool SpectateOn() { return Runtime::Get().config.spectate && !Story::Get().SpectateOff(); }
  // Guest: cmd story spectate off|on: no watching for the rest of the session, or again.
  static void SpectateAllow(bool allow) { Story::Get().SpectateOff() = !allow; }
  // Host: cmd story spectate on|off: a test moment, as if our V were in one.
  static void SpectateTest(bool on) { Story::Get().TestMoment() = on; }
  static bool SpectateTestOn() { return Story::Get().TestMoment(); }
  // Host, four times a second: what our V is in now (story::MomentSignals),
  // the reasons (story::kMoment*) in `reasons` of the last call, and whether
  // the moment is on (held 1.5 s after its reasons go).
  static bool SpectateMoment(std::int32_t tier, bool isPrivate, bool restricted, bool questMount,
                             bool mode, bool camera, bool elsewhere) {
    auto &kept = Story::Get();
    const auto reasons = static_cast<std::uint16_t>(
        SpectateReasons(tier, isPrivate, restricted, questMount, mode, camera, elsewhere));
    if (isPrivate || !SpectateOn()) {
      kept.Moment().Clear();
      return false;
    }
    return kept.Moment().Update(reasons, Runtime::Get().HostNowUs());
  }
  static std::int32_t SpectateReasons(std::int32_t tier, bool isPrivate, bool restricted,
                                      bool questMount, bool mode, bool camera, bool elsewhere) {
    return story::MomentReasons({.tier = Byte(tier),
                                 .isPrivate = isPrivate,
                                 .restricted = restricted,
                                 .questMount = questMount,
                                 .mode = mode,
                                 .camera = camera,
                                 .elsewhere = elsewhere,
                                 .test = Story::Get().TestMoment(),
                                 .listed = Story::Get().Listed()});
  }
  // Host, four times a second before SpectateMoment: what the moment list
  // (the exception file's `moment` lines, tandem.ini's too) says of our V now,
  // from the scene it plays, the quest phases that ran lately and `quest`,
  // its tracked journal entry's path (0 none, 1 watch, 2 play). Kept for
  // SpectateReasons; a change is logged with the entry that decided.
  static std::int32_t MomentListed(Red::CString quest) {
    auto &kept = Story::Get();
    const moments::Entry *entry = nullptr;
    auto verdict = moments::Verdict::None;
    std::string by;
    if (kept.ListedTest()) {
      verdict = *kept.ListedTest();
      by = "the test command";
    } else if (kept.Moments().Size() > 0) {
      verdict = kept.Moments().Of({.scene = engine::ScenePlaying(3000),
                                   .phases = engine::RecentPhases(3000),
                                   .quest = quest.c_str()},
                                  &entry);
      if (entry)
        by = std::format("{}:{}{}{}",
                         entry->kind == moments::Kind::Scene   ? "scene"
                         : entry->kind == moments::Kind::Phase ? "phase"
                                                               : "quest",
                         entry->text, entry->note.empty() ? "" : " # ", entry->note);
    }
    if (verdict != kept.Listed() || by != kept.ListedBy()) {
      if (verdict == moments::Verdict::None)
        log::Info("moments: our V is in no listed moment now");
      else
        log::Info("moments: our V's moment is marked {} by {}", moments::NameOf(verdict), by);
    }
    kept.Listed() = verdict;
    kept.ListedBy() = by;
    return static_cast<std::int32_t>(verdict);
  }
  // cmd story moments test watch|play|off: as if the list said so (off: the
  // list's own word again).
  static void MomentsTest(std::int32_t verdict) {
    auto &test = Story::Get().ListedTest();
    if (verdict == 1 || verdict == 2)
      test = static_cast<moments::Verdict>(verdict);
    else
      test.reset();
  }
  // cmd story moments: what the list is read against now, to mark a moment.
  static Red::CString MomentsReport(Red::CString quest) {
    auto &kept = Story::Get();
    std::string phases;
    for (const auto phase : engine::RecentPhases(3000))
      phases += std::format(" {:#x}", phase);
    const auto text = std::format(
        "{} entries; now: scene {:#x}, phases{}, quest {}; verdict {}{}{}", kept.Moments().Size(),
        engine::ScenePlaying(3000), phases.empty() ? " none" : phases,
        quest.Length() > 0 ? quest.c_str() : "none", moments::NameOf(kept.Listed()),
        kept.ListedBy().empty() ? "" : " by ", kept.ListedBy());
    return Red::CString(text.c_str());
  }
  // Host: our moment is one only our view shows (kStoryWatch).
  static bool SpectateHostWatch() {
    return Story::Get().Moment().On() && Story::Get().Moment().Watch();
  }
  // ---- Guest: the posture (story::Posture; docs/architecture/story-coop.md,
  // "The model"): free, in the host's moment or watching it, the holds, and
  // the one offer on the key. The script gathers (PostureNear, PostureStage),
  // asks once (PostureUpdate, four times a second, Spectate.reds) and reads
  // the answer's parts where it acts on them.
  // What Story.reds knows: the distance to the host's V (below 0: not
  // drawn), the host's tier as a guest lives it and as heard, whether a V is
  // away from its body, whether a gate our story keeps closed lies between.
  static void PostureNear(float distance, std::int32_t guestTier, std::int32_t hostTierRaw,
                          bool away, bool gate) {
    auto &in = Story::Get().PostureIn();
    in.distance = distance;
    in.guestTier = guestTier;
    in.tier = Byte(hostTierRaw);
    in.away = away;
    in.gate = gate;
  }
  // What Scenes.reds and Spectate.reds know: the host's scene replayed here,
  // its tier, which play it is, whether we look through its camera, whether
  // our own eyes are coming back behind the curtain.
  static void PostureStage(bool sceneOn, std::int32_t sceneTier, std::int32_t scenePlay,
                           bool sceneCamera, bool finishing) {
    auto &in = Story::Get().PostureIn();
    in.sceneOn = sceneOn;
    in.sceneTier = sceneTier;
    in.scenePlay = static_cast<std::uint32_t>(scenePlay);
    in.sceneCamera = sceneCamera;
    in.finishing = finishing;
  }
  // The answer: 0 not watching, 1 watching, 2 starts watching now, 3 stops
  // now; why: SpectateWhy; the rest: PostureStance, PostureHolds,
  // PostureOffer, PostureJoinGated, RestrictInMoment, SpectateShared.
  static std::int32_t PostureUpdate(bool hostMoment, bool hostWatch, bool hostPrivate, bool grouped,
                                    bool ourAway, bool hostElsewhere, std::int32_t hostTier,
                                    bool hostRiding, bool hostFree, bool inVehicle, bool cannotLoad,
                                    bool hostPose, bool hostKnown, float hostX, float hostY,
                                    float hostZ, float x, float y, float z) {
    auto &kept = Story::Get();
    auto &in = kept.PostureIn();
    in.watch = story::SpectateInput{.on = SpectateOn(),
                                    .hostMoment = hostMoment,
                                    .hostWatch = hostWatch,
                                    .hostPrivate = hostPrivate,
                                    .grouped = grouped,
                                    .ourAway = ourAway,
                                    .hostElsewhere = hostElsewhere,
                                    .hostTier = Byte(hostTier),
                                    .hostRiding = hostRiding,
                                    .hostFree = hostFree,
                                    .inVehicle = inVehicle,
                                    .cannotLoad = cannotLoad,
                                    .hostPose = hostPose,
                                    .hostKnown = hostKnown,
                                    .host = {hostX, hostY, hostZ},
                                    .guest = {x, y, z}};
    // The moment's area: the host's set, and the staged scene when scene
    // replay says where it is.
    const auto &scene = kept.Replay().State();
    in.restricted = !kept.Restrictions().HostSet().empty();
    in.staged = scene.scene != 0 && (scene.flags & proto::kSceneStaged);
    in.anchor = scene.anchor;
    in.radius = in.staged ? scene.radius : -1.f;
    in.nowUs = Runtime::Get().HostNowUs();
    const auto &answer = kept.Posture().Update(in);
    if (answer.joinGated)
      kept.JoinGated() = true;
    if (answer.joinLapsed)
      log::Info("story: join offer let pass ({} s): what waits on the key comes up",
                story::kJoinOfferForUs / 1'000'000);
    if (answer.inMomentChanged)
      log::Info("story: {} the host's story moment (tier {}, {} restriction(s))",
                answer.inMoment ? "in" : "out of", static_cast<int>(in.tier),
                kept.Restrictions().HostSet().size());
    if (answer.change == story::Spectator::Change::Start)
      return 2;
    if (answer.change == story::Spectator::Change::Stop)
      return 3;
    return kept.Posture().Watch().Watching() ? 1 : 0;
  }
  // 0 free, 1 in the host's moment from our own V, 2 watching it.
  static std::int32_t PostureStance() {
    return static_cast<std::int32_t>(Story::Get().Posture().Answer().stance);
  }
  // The records held: indices of the script's list (0 NoCombat, 1
  // Invulnerable, 2 NoMovement, 3 NoCameraControl).
  // `asked`: our V was only offered the host's eyes, it does not look.
  static Red::DynArray<std::int32_t> PostureHolds(bool asked) {
    Red::DynArray<std::int32_t> out;
    for (const auto hold : Story::Get().Posture().Holds(asked))
      out.PushBack(hold);
    return out;
  }
  // The one offer on the key now (story::Offer: 0 none, 1 join the host, 2 a
  // place to watch from, 3 the host's eyes, 4 stop watching, 5 leave the
  // scene's camera).
  static std::int32_t PostureOffer() {
    return static_cast<std::int32_t>(Story::Get().Posture().Answer().offer);
  }
  // The join was not offered for a gate between: true once, for the log.
  static bool PostureJoinGated() { return std::exchange(Story::Get().JoinGated(), false); }
  // The key was pressed on `offer` (1 join, 2 place, 3 eyes) and it was done.
  static void PostureTaken(std::int32_t offer) {
    Story::Get().Posture().Taken(static_cast<story::Offer>(std::clamp(offer, 0, 5)));
  }
  // Guest: why we watch (story::Spectator::Why: 0 we do not, 1 a cutscene,
  // 2 another world, 3 the host's V beyond our reach, 4 only the host's view
  // shows it (the quest's camera, a moment the list marks watch, a test),
  // 5 quest interiors our game does not load, 6 the host's V in a pose only
  // its first-person body has, 7 the player chose to).
  static std::int32_t SpectateWhy() {
    return static_cast<std::int32_t>(Story::Get().Posture().Watch().Reason());
  }
  // Guest: we stood in the host's moment once (played or watched).
  static bool SpectateShared() { return Story::Get().Posture().Watch().Shared(); }
  // Guest: the player pressed "Stop watching" (true: we were watching).
  static bool SpectateLeave() {
    return Story::Get().Posture().Leave() == story::Spectator::Change::Stop;
  }
  // Guest: the session is over or the host vanished (true: we were watching).
  static bool SpectateLift() {
    return Story::Get().Posture().Lift() == story::Spectator::Change::Stop;
  }
  static bool SpectateWatching() { return Story::Get().Posture().Watch().Watching(); }
  // Host, every frame of our moment: our game's active camera (as
  // SceneCameraSample), numbered as the scene we announce, else as the last
  // one (1 before any), so a guest's track takes it in order. Nothing in a
  // private scene, nor while no moment is on.
  static void MomentCameraSample(float x, float y, float z, float i, float j, float k, float r,
                                 float fov) {
    auto &story = Story::Get();
    // A guest watching through our eyes (its kStorySpectating) gets them
    // whatever our own spectate switch says: it parks by its own tandem.ini
    // (reason e, no moment of ours), and with ours off it sat on its own
    // picture, held still, until it pressed "Stop watching" (read offline,
    // 2026-12-15).
    if (story.Private() || !((SpectateOn() && story.Moment().On()) || story.ViewWanted()))
      return;
    const auto now = Runtime::Get().HostNowUs();
    scene::CameraView view{{x, y, z}, {i, j, k, r}, fov};
    if (const auto car = std::exchange(g_rideCar, std::nullopt))
      scene::RideIn(view, car->first, car->second);
    const bool first =
        story.LastViewUs() == 0 || now < story.LastViewUs() || now - story.LastViewUs() > 1'000'000;
    const bool cut = first || scene::IsCut(story.LastView(), view,
                                           static_cast<float>(now - story.LastViewUs()) / 1e6f);
    story.LastView() = view;
    story.LastViewUs() = now;
    // (Stamped with its frame, as our V's state is: sent a few ms later by turns,
    // the picture shook.)
    auto camera = scene::PackCamera(std::max<std::uint32_t>(1, story.Stage().Play()), view, cut);
    camera.timeUs = Runtime::Get().FrameStampUs();
    story.SubmitCamera(camera);
  }
  // Host: some guest watches through our eyes now (its story flags).
  static void SpectateViewWanted(bool wanted) { Story::Get().ViewWanted() = wanted; }
  // Either, just before MomentCameraSample or SpectateView: the vehicle the host's
  // V sits in, as our world has it this frame (for that one call).
  static void SpectateCar(float x, float y, float z, float i, float j, float k, float r) {
    g_rideCar = {{x, y, z}, {i, j, k, r}};
  }
  // Guest, before SpectateView: where our camera was drawn in the last picture.
  static void SpectateShown(float x, float y, float z) { g_rideShown = {x, y, z}; }
  // Guest, every frame while watching: the host's view to show now.
  static TandemSceneView SpectateView(std::uint32_t inHead) {
    TandemSceneView out;
    scene::CameraView view;
    auto &runtime = Runtime::Get();
    const auto momentUs = inHead != 0 ? runtime.DrawnMomentUs(inHead) : 0;
    auto car = std::exchange(g_rideCar, std::nullopt);
    // (No body of it here: where its stream is drawn.)
    if (!car)
      car = runtime.DrawnCar(Story::Get().Host());
    const auto shown = std::exchange(g_rideShown, std::nullopt);
    static scene::RideLens lens; // game thread
    static scene::RideFit fit;   // how well it sat, said now and then
    if (!car)
      lens.Clear();
    if (Story::Get().CameraNow(runtime.HostNowUs(), momentUs, view)) {
      if (view.rides && !car)
        return out; // nowhere to put it: the last picture stays
      if (view.rides) {
        if (car && shown)
          fit.Seen(car->first, car->second, *shown);
        const auto inCar = view.position;
        // The very place the copy is put at this frame, when its stream says it: no
        // guess from its last step, which the frames' lengths made tremble.
        if (const auto exact = runtime.CarNow(Story::Get().Host())) {
          lens.Clear();
          lens.Put(exact->first, exact->second, nullptr, view);
        } else {
          lens.Put(car->first, car->second, shown ? &*shown : nullptr, view);
        }
        fit.Set(inCar);
        if (const auto said = fit.Take())
          log::Info("spectate: in the host's car the picture sat {:.2f} m from its eyes (most "
                    "{:.2f} m, {} frames)",
                    said->mean, said->most, said->frames);
      }
      out.on = true;
      out.x = view.position.x;
      out.y = view.position.y;
      out.z = view.position.z;
      out.i = view.orientation.i;
      out.j = view.orientation.j;
      out.k = view.orientation.k;
      out.r = view.orientation.r;
      out.fov = view.fov;
    }
    return out;
  }

  // The scene our game plays now (its node ran in the last 3 s): 0 none or
  // not known yet, 1 important, 2 private (minor), 3 private (romance).
  // `tier`: our V's now (listen::ClassHold).
  static std::int32_t SceneClass(std::int32_t tier, float now) {
    static listen::ClassHold hold; // game thread
    std::string why;
    return hold.Of(tier, static_cast<std::int32_t>(engine::ClassifyRecentScene(3000, why)), now);
  }

  // Our V is in a private scene: held where it began for the others, its
  // pose not sent.
  static void SetPrivate(bool on) {
    Story::Get().SetPrivate(on);
    log::Info("story: our private scene {}", on ? "begins: held for the others" : "is over");
  }

  // Another player is in a private scene: its puppet idles on its own.
  static void PausePose(std::uint32_t player, bool paused) {
    Story::Get().PausePose(player, paused);
  }

  // ---- scene replay (docs/architecture/scene-replay.md) ----

  // 0: off (tandem.ini scene_replay), 1: on, 2: with the actors' bodies
  // (the pose hooks are in).
  static std::int32_t SceneReplay() {
    const auto &config = Runtime::Get().config;
    if (!config.sceneReplay)
      return 0;
    return config.scenePoses && config.pose ? 2 : 1;
  }

  // Host: one actor of the scene our game plays, for the next SceneSample
  // (flags proto::kActor*).
  static void SceneActor(std::uint32_t npc, float x, float y, float z, std::int32_t flags) {
    auto &actors = Story::Get().Actors();
    if (actors.size() < proto::kMaxSceneActors)
      actors.push_back({npc, {x, y, z}, Byte(flags)});
  }

  // Host: something an actor of our scene holds, for the next SceneSample.
  // `key`: our own name for it (the same while it changes hands); holder:
  // the actor's NpcId, or a player with npc 0.
  static void SceneProp(std::uint64_t key, Red::TweakDBID record, std::uint32_t holderNpc,
                        std::uint32_t holderPlayer, bool leftHand) {
    auto &props = Story::Get().Props();
    if (props.size() < proto::kMaxSceneProps)
      props.push_back({key, record.value, holderNpc, holderPlayer, leftHand});
  }
  // Host: where the prop `key` (said by SceneProp just before) sits against
  // the hand's slot holding it, both in the world (scene::GripOf). False:
  // no such prop, or too far from the hand to be a grip.
  static bool ScenePropGrip(std::uint64_t key, Red::Vector4 hand, Red::Quaternion handTurn,
                            Red::Vector4 item, Red::Quaternion itemTurn) {
    const auto grip =
        scene::GripOf({{hand.X, hand.Y, hand.Z}, {handTurn.i, handTurn.j, handTurn.k, handTurn.r}},
                      {{item.X, item.Y, item.Z}, {itemTurn.i, itemTurn.j, itemTurn.k, itemTurn.r}});
    if (!grip)
      return false;
    for (auto &prop : Story::Get().Props())
      if (prop.key == key) {
        prop.gripped = true;
        prop.grip = grip->position;
        prop.gripRotation = grip->orientation;
        return true;
      }
    return false;
  }
  // Guest: the host's grip of `prop`, as the local transform to give the
  // item's root component (now at `local` against its parent, the item at
  // `item` in the world, the hand's slot at `hand`): scene::GripLocal.
  static TandemSceneGrip SceneGripLocal(std::uint32_t prop, Red::Vector4 hand,
                                        Red::Quaternion handTurn, Red::Vector4 item,
                                        Red::Quaternion itemTurn, Red::Vector4 local,
                                        Red::Quaternion localTurn) {
    const auto *wanted = Story::Get().Replay().GripOf(prop);
    if (!wanted)
      return {};
    const auto now =
        scene::GripOf({{hand.X, hand.Y, hand.Z}, {handTurn.i, handTurn.j, handTurn.k, handTurn.r}},
                      {{item.X, item.Y, item.Z}, {itemTurn.i, itemTurn.j, itemTurn.k, itemTurn.r}});
    if (!now)
      return {.on = true, .off = -1.f}; // no slot, or the item is not at the hand at all
    const scene::Placement goal{wanted->offset, wanted->rotation};
    const auto set = scene::GripLocal(
        {{local.X, local.Y, local.Z}, {localTurn.i, localTurn.j, localTurn.k, localTurn.r}}, *now,
        goal);
    const float dx = now->position.x - goal.position.x, dy = now->position.y - goal.position.y,
                dz = now->position.z - goal.position.z;
    return {.on = true,
            .off = std::sqrt(dx * dx + dy * dy + dz * dz),
            .x = set.position.x,
            .y = set.position.y,
            .z = set.position.z,
            .i = set.orientation.i,
            .j = set.orientation.j,
            .k = set.orientation.k,
            .r = set.orientation.r};
  }
  // Guest: a grip set (at `set` against its parent), checked with the item
  // now `off` metres from the host's grip, its root component at `local`
  // (scene::GripCheck, GripKept): 0 sits, 1 set again, 2 read again, 3 fails.
  static std::int32_t SceneGripCheck(float off, bool sameItem, Red::Vector4 set,
                                     Red::Quaternion setTurn, Red::Vector4 local,
                                     Red::Quaternion localTurn, std::int32_t setsLeft,
                                     std::int32_t checksLeft) {
    const bool kept = scene::GripKept(
        {{set.X, set.Y, set.Z}, {setTurn.i, setTurn.j, setTurn.k, setTurn.r}},
        {{local.X, local.Y, local.Z}, {localTurn.i, localTurn.j, localTurn.k, localTurn.r}});
    return static_cast<std::int32_t>(scene::GripCheck(off, sameItem, kept, setsLeft, checksLeft));
  }
  // Guest: the host's scene's fade to draw now (scene::Replay::Look).
  static TandemSceneLook SceneLookNow() {
    const auto look = Story::Get().Replay().Look(Runtime::Get().HostNowUs());
    if (!(look.fade > 0.f))
      return {};
    return {.on = true,
            .fade = look.fade,
            .red = static_cast<float>(look.color[0]) / 255.f,
            .green = static_cast<float>(look.color[1]) / 255.f,
            .blue = static_cast<float>(look.color[2]) / 255.f};
  }
  // Guest: the host's scene's section now (0: none said) and how long it has
  // played; host: ours, as last said.
  static std::uint64_t SceneSection() {
    auto &story = Story::Get();
    return story.Stage().On() ? story.HeardSection().section : story.Replay().Section().section;
  }
  static float SceneSectionSeconds() {
    auto &story = Story::Get();
    const auto now = Runtime::Get().HostNowUs();
    if (!story.Stage().On())
      return story.Replay().SectionSeconds(now);
    const auto since = story.HeardSection().atUs;
    return since != 0 && now > since ? static_cast<float>(static_cast<double>(now - since) / 1e6)
                                     : 0.f;
  }
  // The engine's side of it: the section listener and the fades heard.
  static Red::CString SceneLookReport() { return Red::CString(engine::SceneLookReport().c_str()); }
  // Host: an item entity of our scene that nobody holds, where it is, for
  // the next SceneSample. `entity`: its template (PathHash).
  static void ScenePlaced(std::uint64_t key, std::uint64_t entity, Red::CName appearance, float x,
                          float y, float z, float i, float j, float k, float r) {
    auto &placed = Story::Get().Placed();
    if (placed.size() < proto::kMaxSceneProps)
      placed.push_back({key, entity, appearance.hash, {x, y, z}, {i, j, k, r}});
  }
  // Guest: a prop the host's scene set down, as last said.
  static TandemScenePlace ScenePlaceOf(std::uint32_t prop) {
    const auto *place = Story::Get().Replay().PlaceOf(prop);
    if (!place)
      return {};
    return {.on = true,
            .entity = place->entity,
            .appearance = Red::CName(place->appearance),
            .x = place->position.x,
            .y = place->position.y,
            .z = place->position.z,
            .i = place->orientation.i,
            .j = place->orientation.j,
            .k = place->orientation.k,
            .r = place->orientation.r};
  }
  // A resource path as a number and back (the same in every copy of the game).
  static std::uint64_t PathHash(Red::ResourcePath path) { return path.hash; }
  static Red::ResourcePath PathOf(std::uint64_t hash) { return Red::ResourcePath(hash); }
  // Guest: the host's scene has a prop in this actor's (or, npc 0, this
  // player's) hands.
  static bool SceneHolds(std::uint32_t npc, std::uint32_t player) {
    return Story::Get().Replay().Holds(npc, player);
  }

  // Host, a few times a second: what our game plays now. `playing`: our V
  // is in a scene (its tier, an actor in a scene); the scene is the one
  // whose quest node ran last (engine/scenes.cpp). Says what changed to the
  // guests and answers the play's number (0: no scene announced).
  // `classPending`: its class not known yet (held off, scene::kClassWaitUs).
  static std::int32_t SceneSample(bool playing, bool isPrivate, bool classPending,
                                  std::int32_t tier, float rate, bool held, float x, float y,
                                  float z, float yaw) {
    auto &story = Story::Get();
    scene::HostSample sample{.isPrivate = isPrivate,
                             .classPending = classPending,
                             .tier = Byte(tier),
                             .rate = rate,
                             .held = held,
                             .host = {x, y, z},
                             .hostYaw = yaw,
                             .actors = std::move(story.Actors()),
                             .props = std::move(story.Props()),
                             .placed = std::move(story.Placed())};
    story.Actors().clear();
    story.Props().clear();
    story.Placed().clear();
    if (playing && Runtime::Get().config.sceneReplay) {
      // No node seen (the hook is out, or the scene is not a quest's): a
      // scene all the same, with no name.
      sample.scene = engine::ScenePlaying(3000);
      if (sample.scene == 0)
        sample.scene = scene::kUnnamedScene;
    }
    // The scene system's sections of the scene playing, the fades our
    // quests began (engine/scenelook.cpp): heard on other threads, taken here.
    const auto hostNow = Runtime::Get().HostNowUs();
    const auto steadyNow = net::NowUs();
    const auto hostAt = [&](std::uint64_t atUs) {
      const auto ago = steadyNow > atUs ? steadyNow - atUs : 0;
      return hostNow > ago ? hostNow - ago : hostNow;
    };
    const auto path = sample.scene != scene::kUnnamedScene ? sample.scene : 0;
    engine::FollowSceneSections(path);
    auto &section = story.HeardSection();
    if (section.scene != path)
      section = {.scene = path}; // another scene: its sections are its own
    for (const auto &heard : engine::TakeSceneSections()) {
      log::Info("scene: section {:#x} {} ({:#x})", heard.section,
                heard.entered ? "entered" : "left", heard.path);
      if (heard.entered && heard.path == path && path != 0) {
        section.section = heard.section;
        section.atUs = hostAt(heard.atUs);
      }
    }
    sample.section = section.section;
    sample.sectionUs = section.atUs;
    for (const auto &fade : engine::TakeFades()) {
      log::Info("scene: a fade {} over {:.1f} s begins (#{:02x}{:02x}{:02x}{:02x})",
                fade.in ? "in" : "out", fade.seconds, fade.color[0], fade.color[1], fade.color[2],
                fade.color[3]);
      // A fade heard long before this sample (no scene was sampled): over.
      if (steadyNow - fade.atUs < 2'000'000)
        sample.fades.push_back({.in = fade.in, .color = fade.color, .seconds = fade.seconds});
    }
    const auto before = story.Stage().On() ? story.Stage().Play() : 0u;
    const auto named = story.Stage().On() ? story.Stage().State().scene : 0u;
    for (auto &message : story.Stage().Update(sample, hostNow)) {
      if (const auto *state = std::get_if<proto::SceneState>(&message)) {
        if (state->scene == 0)
          log::Info("scene: play {} is over{}", state->play,
                    state->flags & proto::kSceneInterrupted ? " (interrupted)" : "");
        else if (state->play != before)
          log::Info("scene: {:#x} plays (play {}, tier {})", state->scene, state->play,
                    state->tier);
        else if (state->scene != named)
          log::Info("scene: play {} is {:#x}", state->play, state->scene);
      } else if (const auto *cast = std::get_if<proto::SceneCast>(&message))
        log::Info("scene: play {} has {} actor(s)", cast->play, cast->actors.size());
      else if (const auto *prop = std::get_if<proto::SceneProp>(&message))
        log::Info("scene: prop {} ({:#x}) {} (npc {}, player {}{})", prop->prop, prop->record,
                  prop->flags & proto::kPropGone ? "gone" : "held", prop->holder,
                  prop->holderPlayer, prop->flags & proto::kPropLeftHand ? ", left hand" : "");
      else if (const auto *place = std::get_if<proto::ScenePlace>(&message))
        log::Debug("scene: prop {} ({:#x}) {} at ({:.2f}, {:.2f}, {:.2f})", place->prop,
                   place->entity, place->flags & proto::kPropGone ? "gone" : "set down",
                   place->position.x, place->position.y, place->position.z);
      else if (const auto *grip = std::get_if<proto::SceneGrip>(&message))
        log::Info("scene: prop {} sits at ({:.3f}, {:.3f}, {:.3f}) in its hand", grip->prop,
                  grip->offset.x, grip->offset.y, grip->offset.z);
      else if (const auto *section = std::get_if<proto::SceneSection>(&message))
        log::Info("scene: play {} is in section {:#x} (said)", section->play, section->section);
      else if (const auto *look = std::get_if<proto::SceneLook>(&message))
        log::Info("scene: play {} fades {} (said)", look->play,
                  look->fade == proto::kFadeIn ? "in" : "out");
      else if (const auto *line = std::get_if<proto::SceneLine>(&message))
        log::Info("scene: line voiced for the guests (npc {}, player {}, held for this sample: {})",
                  line->speaker, line->speakerPlayer,
                  line->play != 0                       ? std::format("play {}", line->play)
                  : line->flags & proto::kVoiceOverhead ? std::string("our V's own bark")
                                                        : std::string("no scene announced"));
      story.Send(std::move(message));
    }
    return story.Stage().On() ? static_cast<std::int32_t>(story.Stage().Play()) : 0;
  }

  // ---- listen in (scene-replay.md §14), any game ----

  // What the scene that holds our V is to the others (listen::ShareOf: 0
  // open, 1 listened in, 2 private), `before` as last answered.
  static std::int32_t ListenShare(bool forced, std::int32_t tier, std::int32_t kind,
                                  std::int32_t before) {
    auto share =
        listen::ShareOf(forced, tier, kind, static_cast<listen::Share>(std::clamp(before, 0, 2)));
    // scene_replay = off: nobody listens in (a minor scene is nobody's to tell).
    if (share == listen::Share::Listen && !Runtime::Get().config.sceneReplay)
      share = listen::Share::Open;
    return static_cast<std::int32_t>(share);
  }
  // A line `metres` from its speaker: 1 its voice is heard, 2 its subtitle
  // shown (listen::Hears).
  static std::int32_t ListenHears(float metres) {
    const auto heard = listen::Hears(metres);
    return (heard.voice ? 1 : 0) | (heard.subtitle ? 2 : 0);
  }
  // One actor of our conversation, for the next ListenSample (flags proto::kActor*).
  static void ListenActor(std::uint32_t npc, float x, float y, float z, std::int32_t flags) {
    auto &actors = Story::Get().ListenActors();
    if (actors.size() < proto::kMaxSceneActors)
      actors.push_back({npc, {x, y, z}, Byte(flags)});
  }
  // A few times a second: our V is in a conversation the others listen in
  // to (`on`), held by its choice hub, at x y z. Answers its play (0: none).
  static std::int32_t ListenSample(bool on, bool held, float x, float y, float z) {
    auto &story = Story::Get();
    listen::Sample sample{
        .held = held, .own = {x, y, z}, .actors = std::move(story.ListenActors())};
    story.ListenActors().clear();
    if (on && Runtime::Get().config.sceneReplay) {
      sample.scene = engine::ScenePlaying(3000);
      if (sample.scene == 0)
        sample.scene = scene::kUnnamedScene;
    }
    const auto before = story.ListenStage().On() ? story.ListenStage().Play() : 0u;
    for (auto &said : story.ListenStage().Update(sample, Runtime::Get().HostNowUs())) {
      if (said.scene == 0)
        log::Info("listen: our conversation (play {}) is over for the players near", said.play);
      else if (said.play != before)
        log::Info("listen: our conversation {:#x} plays for the players near (play {}, {} "
                  "actor(s))",
                  said.scene, said.play, said.actors.size());
      story.Send(std::move(said));
    }
    // A silent pick of our hub: its text, as our V's line.
    if (auto pick = story.ListenStage().Due(Runtime::Get().HostNowUs())) {
      log::Info("listen: our pick \"{}\" said for the players near (a silent option)", pick->text);
      story.Send(std::move(*pick));
    }
    return story.ListenStage().On() ? static_cast<std::int32_t>(story.ListenStage().Play()) : 0;
  }
  // A line shows on our game while our conversation is on: for the players
  // near (its speaker an actor of it, or our V). True when it was said.
  static bool ListenLine(std::uint64_t line, std::uint32_t speakerNpc, std::uint32_t speakerPlayer,
                         float duration, std::int32_t type, const Red::CString &name,
                         const Red::CString &text) {
    auto &stage = Story::Get().ListenStage();
    auto spoken = stage.Line(line, speakerNpc, speakerPlayer, duration, Byte(type), name.c_str(),
                             text.c_str(), Runtime::Get().HostNowUs());
    if (stage.TakePickSpoken())
      log::Info("listen: our pick was spoken: it goes as our V's line");
    // A speaker that joined the cast: the scene first (the host passes on
    // only the lines of a cast it was told).
    if (auto recast = stage.TakeRecast()) {
      log::Info("listen: npc {} speaks: of our conversation ({} actor(s))", speakerNpc,
                recast->actors.size());
      Story::Get().Send(std::move(*recast));
    }
    if (spoken) {
      Story::Get().Send(*spoken);
    } else if (stage.On()) {
      // Once a play and speaker: why a line of ours went to nobody.
      static std::uint32_t s_play = 0;
      static std::set<std::pair<std::uint32_t, std::uint32_t>> s_told;
      if (s_play != stage.Play()) {
        s_play = stage.Play();
        s_told.clear();
      }
      if (s_told.insert({speakerNpc, speakerPlayer}).second)
        log::Info("listen: a line (type {}) of {} not said for the players near: {}", type,
                  speakerNpc != 0 ? std::format("npc {}", speakerNpc)
                                  : std::format("player {}", speakerPlayer),
                  speakerNpc == 0 && speakerPlayer == proto::kNoPlayer
                      ? "its speaker is no NPC we share and not our V"
                      : "its speaker is in no scene within reach of our V");
    }
    return spoken.has_value();
  }
  // Our V picked option `index` of our hub `hub` (`text`: the option as
  // our hub shows it, `name`: our V's for the listeners): said as our V's
  // line unless its own line follows (listen::Stage::Pick).
  static bool ListenPick(std::int32_t hub, std::int32_t index, const Red::CString &text,
                         const Red::CString &name) {
    const bool noted = Story::Get().ListenStage().Pick(
        hub, index, text.c_str(), name.c_str(), Story::Get().You(), Runtime::Get().HostNowUs());
    if (noted)
      log::Info("listen: our pick {} of hub {} noted", index, hub);
    return noted;
  }
  static bool ListenHide(std::uint64_t line) {
    auto cut = Story::Get().ListenStage().Hide(line, Runtime::Get().HostNowUs());
    if (cut)
      Story::Get().Send(*cut);
    return cut.has_value();
  }
  // Our conversation is on (lines of it go to the players near).
  static bool ListenOwns() { return Story::Get().ListenStage().On(); }
  // A line our game shows is our conversation's (listen::Stage::Takes): not
  // also the story's subtitle.
  static bool ListenTakes(std::uint32_t speakerNpc, std::uint32_t speakerPlayer, bool inScene,
                          float metres) {
    return Story::Get().ListenStage().Takes(speakerNpc, speakerPlayer, inScene, metres);
  }
  // Our conversation is sampled now (listen::SampleDue).
  static bool ListenSampleDue(float now, float last, bool on, bool wasOn) {
    return listen::SampleDue(now, last, on, wasOn);
  }
  // `npc` is of our conversation (its body is read for the players near).
  static bool ListenCasts(std::uint32_t npc) { return Story::Get().ListenStage().Casts(npc); }
  // (tests) What we say and hear, and what the pose stream writes.
  static Red::CString ListenReport() {
    const auto &stage = Story::Get().ListenStage();
    const auto &board = Story::Get().Listen();
    return Red::CString(std::format("listen: our play {} ({}, {} actor(s)); hearing {} "
                                    "conversation(s), {} line(s) spoken; {}",
                                    stage.Play(), stage.On() ? "on" : "off",
                                    stage.State().actors.size(), board.Scenes(), board.Speaking(),
                                    engine::PoseActorsReport())
                            .c_str());
  }
  // (tests) A scene started by story scene play is over for the classifier.
  static void SceneTestOver() { engine::NoteTestScene(0); }

  // Host: a voiced line begins on our game (flags proto::kVoice*), or its
  // subtitle went. True when the guests were told.
  static bool SceneVoice(std::uint64_t line, std::uint32_t speakerNpc, std::uint32_t speakerPlayer,
                         float duration, std::int32_t flags) {
    if (!Runtime::Get().config.sceneReplay)
      return false;
    auto spoken = Story::Get().Stage().Line(line, speakerNpc, speakerPlayer, duration, Byte(flags),
                                            Runtime::Get().HostNowUs());
    if (spoken)
      Story::Get().Send(*spoken);
    return spoken.has_value();
  }
  static bool SceneVoiceHide(std::uint64_t line) {
    auto cut = Story::Get().Stage().Hide(line, Runtime::Get().HostNowUs());
    if (cut)
      Story::Get().Send(*cut);
    return cut.has_value();
  }

  // ---- the watch camera ----

  // The watch camera may be used (tandem.ini scene_camera, with scene replay).
  static bool SceneCameraOn() {
    return Runtime::Get().config.sceneReplay && Runtime::Get().config.sceneCamera;
  }
  // Host, every frame of a cutscene we announce: our game's active camera
  // (position, orientation, field of view in degrees). A view far from the
  // last one is a cut. Nothing while no scene is announced (a private one
  // never is).
  static void SceneCameraSample(float x, float y, float z, float i, float j, float k, float r,
                                float fov) {
    auto &story = Story::Get();
    if (!SceneCameraOn() || !story.Stage().On())
      return;
    const auto now = Runtime::Get().HostNowUs();
    const scene::CameraView view{{x, y, z}, {i, j, k, r}, fov};
    const bool first =
        story.LastViewUs() == 0 || now < story.LastViewUs() || now - story.LastViewUs() > 1'000'000;
    const bool cut = first || scene::IsCut(story.LastView(), view,
                                           static_cast<float>(now - story.LastViewUs()) / 1e6f);
    story.LastView() = view;
    story.LastViewUs() = now;
    auto camera = scene::PackCamera(story.Stage().Play(), view, cut);
    camera.timeUs = Runtime::Get().FrameStampUs();
    story.SubmitCamera(camera);
  }
  // Guest, every frame: the host's view to show now (on false: none, the
  // stream stopped, or it is another scene's).
  static TandemSceneView SceneView() {
    TandemSceneView out;
    scene::CameraView view;
    auto &story = Story::Get();
    if (SceneCameraOn() &&
        story.CameraAt(Runtime::Get().HostNowUs(), story.Replay().State().play, view)) {
      out.on = true;
      out.x = view.position.x;
      out.y = view.position.y;
      out.z = view.position.z;
      out.i = view.orientation.i;
      out.j = view.orientation.j;
      out.k = view.orientation.k;
      out.r = view.orientation.r;
      out.fov = view.fov;
    }
    return out;
  }
  // How many views of the host's camera we heard so far.
  static std::int32_t SceneViews() {
    return static_cast<std::int32_t>(Story::Get().CameraReceived());
  }

  // Guest: the scene the host plays, as heard (0: none); where it is staged
  // (W: how far from the middle its actors stand; W < 0: not staged) and the
  // way the host's V faces it; how long it has played.
  static std::uint64_t ScenePlaying() { return Story::Get().Replay().State().scene; }
  static Red::Vector4 SceneAnchor() {
    const auto &state = Story::Get().Replay().State();
    if (state.scene == 0 || !(state.flags & proto::kSceneStaged))
      return {0.f, 0.f, 0.f, -1.f};
    return {state.anchor.x, state.anchor.y, state.anchor.z, state.radius};
  }
  static float SceneYaw() { return Story::Get().Replay().State().yaw; }
  static float SceneSeconds() { return Story::Get().Replay().Seconds(Runtime::Get().HostNowUs()); }
  static bool SceneActs(std::uint32_t npc) { return Story::Get().Replay().Acts(npc); }

  // Guest: the bodies around the scene (actors, the host's V, the other
  // watchers), listed again before each question below.
  static void SceneBodies() { Story::Get().Bodies().clear(); }
  static void SceneBody(float x, float y, float z) {
    auto &bodies = Story::Get().Bodies();
    if (bodies.size() < 64)
      bodies.push_back({x, y, z});
  }
  // A place to watch the scene from (core/scene.hpp): X Y Z and, in W, the
  // yaw that faces the scene; W > 100: none.
  static Red::Vector4 WatchSpot(float hostX, float hostY, float hostZ, float x, float y, float z) {
    const auto spot = scene::WatchSpot(Story::Get().Replay().State(), Story::Get().Bodies(),
                                       {hostX, hostY, hostZ}, {x, y, z});
    if (!spot.found)
      return {0.f, 0.f, 0.f, 1000.f};
    return {spot.position.x, spot.position.y, spot.position.z, spot.yaw};
  }
  // Arriving in a moment (story::Arrival): where our V lands beside the
  // host behind the loading screen, X Y Z and the yaw in W; ArrivalKind:
  // what the last answer was (1 at the staged scene's edge, 2 watching from
  // the loading screen's end). Game thread.
  static Red::Vector4 ArrivalSpot(float hostX, float hostY, float hostZ, float hostYaw,
                                  std::int32_t hostTier, bool hostMoment, bool hostWatch) {
    const auto answer = story::Arrival({hostX, hostY, hostZ}, hostYaw, Byte(hostTier), hostMoment,
                                       hostWatch, SpectateOn(), Story::Get().Replay().State());
    g_arrivalKind = (answer.edge ? 1 : 0) | (answer.watch ? 2 : 0);
    return {answer.spot.x, answer.spot.y, answer.spot.z, answer.yaw};
  }
  static std::int32_t ArrivalKind() { return g_arrivalKind; }
  // A teleport of ours held until its ground is there (landing::Guard):
  // our V sent to X Y Z; `hold`: that spot stands on something; beside a
  // partner then at PX PY PZ (`partner`). Each tick: the act
  // (landing::Act), our V at X Y Z, the partner now (its placement,
  // movement::Placement), our V's own PlayerState flags (TandemMovement.Flags:
  // carried, standing or falling), the trace under the spot when
  // LandingWantsGround (`below`, landing::kNoGround, landing::kNotTraced;
  // `water` on the way); where to put it back (LandingTarget), how many
  // times so far, where a Return put it (LandingReturned). Our V before the
  // teleport at FX FY FZ, its flags `fromFlags`: on the ground there
  // (landing::StoodOnGround), the first Return's place. Game thread.
  static void LandingStart(float x, float y, float z, bool hold, bool partner, float px, float py,
                           float pz, float now, float fx, float fy, float fz,
                           std::int32_t fromFlags) {
    const proto::Vec3 at{px, py, pz}, from{fx, fy, fz};
    const bool stood = landing::StoodOnGround(static_cast<std::uint16_t>(fromFlags & 0xffff));
    g_landing.Start({x, y, z}, hold, partner ? &at : nullptr, now, stood ? &from : nullptr);
  }
  static std::int32_t LandingStep(float x, float y, float z, bool partner, float px, float py,
                                  float pz, std::int32_t placement, float now,
                                  std::int32_t ourFlags, float below, bool water) {
    const proto::Vec3 at{px, py, pz};
    const bool stands = LandingStands(placement);
    return static_cast<std::int32_t>(g_landing.Step({x, y, z}, partner ? &at : nullptr, stands, now,
                                                    static_cast<std::uint16_t>(ourFlags & 0xffff),
                                                    below, water));
  }
  static bool LandingWantsGround() { return g_landing.WantsGround(); }
  static Red::Vector4 LandingTarget() {
    const auto to = g_landing.Target();
    return {to.x, to.y, to.z, 1.f};
  }
  static std::int32_t LandingHolds() { return g_landing.Holds(); }
  static std::int32_t LandingBacks() { return g_landing.Backs(); }
  static std::int32_t LandingReturned() {
    return static_cast<std::int32_t>(g_landing.ReturnedTo());
  }
  static bool LandingStands(std::int32_t placement) {
    return landing::StandsOn(static_cast<movement::Placement>(std::clamp(placement, 0, 6)));
  }
  // Before a teleport beside a partner: to its feet rather than behind it
  // (landing::ToFeet).
  static bool LandingSetDown(std::int32_t flags, bool seated, float below) {
    return landing::SetDown(static_cast<std::uint16_t>(flags), seated, below);
  }
  static bool LandingToFeet(float metres, bool groundBehind, bool partnerStands) {
    return landing::ToFeet(metres, groundBehind, partnerStands);
  }
  // The step that takes our V out of an actor it stands in (W: its length;
  // 0: clear).
  static Red::Vector4 KeepOut(float x, float y, float z, float radius, float maxStep) {
    const auto step = scene::KeepOut({x, y, z}, Story::Get().Bodies(), radius, maxStep);
    return {step.x, step.y, 0.f, std::hypot(step.x, step.y)};
  }

  // The actors' bodies (engine/posestream.cpp). Host: the NPC read as actor
  // `npc` (null: no longer). Guest: the proxy drawn in its pose (null: its
  // own animation again). Nothing without SceneReplay() == 2.
  static void ActorSource(std::uint32_t npc, Red::Handle<Red::ent::Entity> entity) {
    if (SceneReplay() == 2 || !entity)
      engine::SetPoseActorSource(npc, entity);
    // A body that is not the humanoid one is read by its own rig.
    if (SceneRigs() || !entity)
      engine::BindPoseRig(npc, proto::kRigBody, true, entity);
  }
  static void ActorBind(std::uint32_t npc, Red::Handle<Red::ent::Entity> entity) {
    if (SceneReplay() == 2 || !entity)
      engine::BindPoseActor(npc, entity);
    if (SceneRigs() || !entity)
      engine::BindPoseRig(npc, proto::kRigBody, false, entity);
  }
  // Faces and bodies on other rigs are streamed (tandem.ini scene_rigs,
  // with the actors' bodies).
  static bool SceneRigs() { return SceneReplay() == 2 && Runtime::Get().config.sceneRigs; }
  // Host: the NPCs that speak a line of our scene now (and for half a
  // second after it).
  static Red::DynArray<std::uint32_t> SceneSpeakers() {
    Red::DynArray<std::uint32_t> out;
    for (const auto npc : Story::Get().Stage().Speakers(Runtime::Get().HostNowUs()))
      out.EmplaceBack(npc);
    return out;
  }
  // An actor's face (its "face_rig" animated component). Host: read while
  // it speaks (null: no longer). Guest: the proxy's, written while the
  // host's stream lasts (null: its own again).
  static void FaceSource(std::uint32_t npc, Red::Handle<Red::ent::Entity> entity) {
    if (SceneRigs() || !entity)
      engine::BindPoseRig(npc, proto::kRigFace, true, entity);
  }
  // A V's line on its puppet: its own lipsync clip on the puppet's face
  // (engine/lipsync.hpp). `listen`: a line of `player`'s listen-in scene,
  // else of the host's scene; `ownClip` false: a bark (LipsyncHasClip);
  // `voice` 1 female, 2 male: the speaker's voice tone
  // (TandemNative.RemoteVoice, as VoiceGender is given it); `length` the
  // line's seconds, 0 not known.
  static void LipsyncSpeak(Red::Handle<Red::ent::Entity> speaker, std::uint64_t line,
                           std::uint32_t player, bool listen, bool ownClip, std::int32_t voice,
                           float seek, float length, Red::CString voiceLanguage) {
    auto &story = Story::Get();
    const auto scene = listen ? story.Listen().SceneOf(static_cast<proto::PlayerId>(player))
                              : story.Replay().State().scene;
    engine::LipsyncSpeak(speaker, line, scene, ownClip,
                         lipsync::FemaleFirst(voice, Runtime::Get().config.sceneVoiceGender), seek,
                         length, voiceLanguage.c_str());
  }
  static void LipsyncStop(Red::EntityID speaker, std::uint64_t line) {
    engine::LipsyncStop(speaker.hash, line);
  }
  static bool LipsyncHasClip(std::int32_t flags) {
    return lipsync::HasClip(static_cast<std::uint8_t>(flags));
  }
  static void FaceBind(std::uint32_t npc, Red::Handle<Red::ent::Entity> entity) {
    if (SceneRigs() || !entity)
      engine::BindPoseRig(npc, proto::kRigFace, false, entity);
  }
  static void ActorsClear() {
    engine::ClearPoseActors();
    Runtime::Get().ForgetActorPoses();
  }
  static Red::CString SceneReport() {
    const auto &replay = Story::Get().Replay();
    const auto &stage = Story::Get().Stage();
    return Red::CString(
        std::format("scene: host play {} ({}), heard {:#x} play {} with {} actor(s), {} line(s) "
                    "spoken, {} too late, {} prop(s); {}",
                    stage.Play(), stage.On() ? "on" : "off", replay.State().scene,
                    replay.State().play, replay.Cast().size(), replay.Speaking(), replay.Stale(),
                    replay.Props(), engine::PoseActorsReport())
            .c_str());
  }

  // A dialogue line's id as a number and back (the script cannot build one).
  static Red::CRUID LineId(std::uint64_t line) {
    Red::CRUID id{};
    id.unk00 = static_cast<std::int64_t>(line);
    return id;
  }
  static std::uint64_t LineValue(Red::CRUID id) { return static_cast<std::uint64_t>(id.unk00); }
  // Which recording a V's line plays: the speaking V's body (1 female, 2
  // male) written into the event's `data.gender`, the Int32 Codeware adds
  // to the RTTI of audioDialogLineEventData (not in its script import), by
  // name and type. False: not written (scene_voice_gender = off, no such
  // field, an unknown body): the game picks.
  static bool VoiceGender(Red::Handle<Red::IScriptable> event, std::int32_t body) {
    const auto mode = Runtime::Get().config.sceneVoiceGender;
    if (!event || mode == 0 || (body != 1 && body != 2))
      return false;
    static bool warned = false;
    auto *data = event->GetType()->GetProperty("data");
    auto *dataType = data && data->type && data->type->GetType() == Red::rtti::ERTTIType::Class
                         ? static_cast<Red::CClass *>(data->type)
                         : nullptr;
    const auto *field = dataType ? dataType->GetProperty("gender") : nullptr;
    if (!field || !field->type || field->type->GetName() != Red::CName("Int32") ||
        field->valueOffset + sizeof(std::int32_t) > dataType->GetSize()) {
      if (!std::exchange(warned, true)) {
        log::Warn("scene: {} has no Int32 data.gender (Codeware's): V's voice is the game's pick",
                  event->GetType()->GetName().ToString());
        Degradations::Get().Start("scene voice",
                                  "the scene event has no Int32 data.gender (Codeware's): V's "
                                  "voice in a replayed scene is the game's pick");
      }
      return false;
    }
    // locVoiceTagGender: Male 1, Female 2 [inferred]; swapped: the other way.
    const bool male = body == 2;
    const std::int32_t value = (mode == 1) == male ? 1 : 2;
    *reinterpret_cast<std::int32_t *>(reinterpret_cast<std::uint8_t *>(event.GetPtr()) +
                                      data->valueOffset + field->valueOffset) = value;
    return true;
  }
  // The id a guest shows the host's line under (never 0, never the line's
  // own: the game may show that one itself, Dialogue.reds).
  static std::uint64_t StandInLine(std::uint64_t line) {
    const auto standIn = line ^ 0x7A6E64656D4C696Eull;
    return standIn == 0 ? 1 : standIn;
  }

  // ---- the story system's rules (story.hpp, "The story system's own
  // rules"): pure, they only convert and call core ----
  // The carry of a watching guest's V in the host's vehicle: 0 its trunk
  // body slot, 1 placed at a seat slot, 2 placed in its cabin.
  static std::int32_t CarryWay(bool trunkSlot, bool trunkTaken, bool mountFailed,
                               std::int32_t placeSlot) {
    return static_cast<std::int32_t>(
        story::CarryWay(trunkSlot, trunkTaken, mountFailed, placeSlot));
  }
  static Red::CName CarryPlaceSlot(std::int32_t index) {
    const auto slot = story::CarryPlaceSlot(index);
    return slot.empty() ? Red::CName() : Red::CName(std::string(slot).c_str());
  }
  static bool FlagsDue(float now, float last) {
    return story::Every(now, last, story::kFlagsEvery);
  }
  static bool PrivateDue(float now, float last, std::int32_t tier, std::int32_t lookedTier,
                         float tierAt, bool known) {
    return story::PrivateDue(now, last, tier, lookedTier, tierAt, known);
  }
  static bool CompanionsDue(float now, float last) {
    return story::Every(now, last, story::kCompanionsEvery);
  }
  static bool AutosaveDue(float now, float last) { return story::AutosaveDue(now, last); }
  static bool Playing(bool playing, float now, float attachedAt) {
    return story::Playing(playing, now, attachedAt);
  }
  static bool Solo(std::uint32_t you, bool playing) { return story::Solo(you, playing); }
  static bool Live(std::uint32_t you, bool playing) { return story::Live(you, playing); }
  static bool HoldsEarly(std::uint32_t you, std::int32_t role, bool arriving) {
    return story::HoldsEarly(you, role, arriving);
  }
  static bool JoinGoesOn(std::int32_t role, std::int32_t state) {
    return story::JoinGoesOn(role, state);
  }
  // A new V's opening watched (story::OpeningHolds, story::OpeningStep).
  static bool OpeningHolds(std::int32_t tier, bool player, bool seated, bool mounted,
                           bool covered) {
    return story::OpeningHolds(tier, player, seated, mounted, covered);
  }
  static TandemOpeningStep OpeningStep(bool wasHeld, float freeSince, bool longPast, bool held,
                                       float now, float since) {
    story::OpeningWatch watch{.held = wasHeld, .freeSince = freeSince, .longPast = longPast};
    const auto verdict = story::OpeningStep(watch, held, now, since);
    return {.verdict = verdict,
            .held = watch.held,
            .freeSince = watch.freeSince,
            .longPast = watch.longPast};
  }
  // A leave without the trip home (gates::Stranded): 0 where our story has
  // it, 1 past one of its gates, 2 in a host's prefab our world dropped.
  // `traced`: ground found under our V; `flags`: its movement's
  // (TandemMovement.Flags; gates::Grounded).
  static std::int32_t Stranded(std::int32_t ours, bool lifted, bool traced, std::int32_t flags,
                               bool joined, bool jWatson, bool jDogtown) {
    std::optional<gates::Spot> join;
    if (joined)
      join = gates::Spot{.x = 0, .y = 0, .z = 0, .inWatson = jWatson, .inDogtown = jDogtown};
    return static_cast<std::int32_t>(
        gates::Stranded(static_cast<std::uint8_t>(ours), lifted,
                        gates::Grounded(traced, static_cast<std::uint16_t>(flags)), join));
  }
  // Where it goes (gates::Back): the fast-travel points first (StrandPoint,
  // in their order), then -1 the join spot, -2 nowhere, else a point's index.
  static void StrandPointsClear() { g_strandPoints.clear(); }
  static void StrandPoint(float x, float y, float z, bool inWatson, bool inDogtown) {
    g_strandPoints.push_back(
        {.x = x, .y = y, .z = z, .inWatson = inWatson, .inDogtown = inDogtown});
  }
  static std::int32_t StrandBack(std::int32_t ours, bool joined, float jx, float jy, float jz,
                                 bool jWatson, bool jDogtown, float x, float y, float z) {
    std::optional<gates::Spot> join;
    if (joined)
      join = gates::Spot{.x = jx, .y = jy, .z = jz, .inWatson = jWatson, .inDogtown = jDogtown};
    const auto &points = g_strandPoints;
    const auto back = gates::Back(static_cast<std::uint8_t>(ours), join, points,
                                  {.x = x, .y = y, .z = z, .inWatson = false, .inDogtown = false});
    if (!back)
      return -2;
    if (join && *back == *join)
      return -1;
    const auto it = std::ranges::find(points, *back);
    return it == points.end() ? -2 : static_cast<std::int32_t>(it - points.begin());
  }
  static std::int32_t GuestTier(std::int32_t hostFlags, std::int32_t hostTier, bool hostAway,
                                bool ourAway) {
    return story::GuestTier(hostFlags, hostTier, hostAway, ourAway);
  }
  static bool NearHost(float distance) { return story::NearHost(distance); }
  // The story's shut doors by us, for the next CompanyUpdate (game thread).
  static std::vector<proto::Vec3> &CompanyDoors() {
    static std::vector<proto::Vec3> doors;
    return doors;
  }
  static void CompanyDoor(float x, float y, float z) { CompanyDoors().push_back({x, y, z}); }
  static bool InQuest(std::int32_t flags, std::int32_t tier, bool ride, bool kept, bool holds,
                      float place) {
    return story::InQuest({.flags = static_cast<std::uint8_t>(flags),
                           .tier = tier,
                           .ride = ride,
                           .kept = kept,
                           .holds = holds,
                           .place = place});
  }
  static std::int32_t CompanyUpdate(bool quest, bool fights, std::int32_t tier, bool known,
                                    float hx, float hy, float hz, float x, float y, float z,
                                    bool sees, bool rides, std::int32_t placement, bool busy,
                                    bool weFight, float now) {
    auto &doors = CompanyDoors();
    const bool carried = placement == static_cast<std::int32_t>(movement::Placement::Platform);
    const auto answer = Story::Get().Company().Update({.quest = quest,
                                                       .fights = fights,
                                                       .tier = tier,
                                                       .known = known,
                                                       .host = {hx, hy, hz},
                                                       .ours = {x, y, z},
                                                       .doors = std::exchange(doors, {}),
                                                       .sees = sees,
                                                       .moving = rides,
                                                       .carried = carried,
                                                       .busy = busy,
                                                       .weFight = weFight},
                                                      now);
    return (answer.with ? 1 : 0) | (answer.unseen ? 2 : 0) | (answer.fetch ? 4 : 0);
  }
  static bool DoorBetween(Red::Vector4 host, Red::Vector4 ours, Red::Vector4 door) {
    return story::DoorBetween({host.X, host.Y, host.Z}, {ours.X, ours.Y, ours.Z},
                              {door.X, door.Y, door.Z});
  }
  static void CompanyClear() { Story::Get().Company().Clear(); }
  static bool PeaceRefuses(bool quest, bool fights, std::int32_t tier, bool duel, bool hostile,
                           bool quests) {
    return story::PeaceRefuses({.quest = quest,
                                .fights = fights,
                                .tier = tier,
                                .duel = duel,
                                .hostile = hostile,
                                .quests = quests});
  }
  static bool StoryWheel(std::int32_t ride, bool quest, bool drove) {
    return story::StoryWheel(ride, quest, drove);
  }
  static bool HoldsCombat(float distance, std::int32_t tier) {
    return story::HoldsCombat(distance, tier);
  }
  static bool HoldsGod(float distance, std::int32_t tier) {
    return story::HoldsGod(distance, tier);
  }
  static bool TakesPart(float distance) { return story::TakesPart(distance); }
  static std::int32_t OurFlags(bool braindance, bool johnny, bool inPrivate, bool host, bool moment,
                               bool watch, bool watching, bool travelLocked) {
    return story::OurFlags(braindance, johnny, inPrivate, host, moment, watch, watching,
                           travelLocked);
  }
  // What is said of the host's flags' change, in order.
  static Red::DynArray<std::int32_t> HostFlagNews(std::int32_t before, std::int32_t flags) {
    Red::DynArray<std::int32_t> out;
    for (const auto news : story::HostFlagNews(before, flags))
      out.PushBack(news);
    return out;
  }
  static bool PrivateScene(bool forced, std::int32_t tier, std::int32_t kind, bool inPrivate) {
    return story::PrivateScene(forced, tier, kind, inPrivate);
  }
  // From any thread (the stash's event callbacks): our V was undressed by
  // its quest, or dressed again. One flag, no queue.
  static void NoteUndressed(bool undressed) {
    g_undressed.store(undressed, std::memory_order_relaxed);
  }
  // From any thread (the final boards' menu scenario): the credits roll.
  static void NoteCredits() { g_credits.store(true, std::memory_order_relaxed); }

  // ---- objectives a guest can read (story-coop.md plan 5) ----

  // Host, any thread (the journal's Counter callback): that objective's
  // counter changed; read on the tick.
  static void CounterSeen(std::uint32_t objective) {
    std::scoped_lock lock(g_objectivesLock);
    if (g_countersSeen.size() < proto::kMaxObjectiveCounters * 4)
      g_countersSeen.push_back(objective);
  }

  // Host, the tick: the objectives whose counter changed since (each once).
  static Red::DynArray<std::uint32_t> CountersSeen() {
    std::vector<std::uint32_t> seen;
    {
      std::scoped_lock lock(g_objectivesLock);
      seen.swap(g_countersSeen);
    }
    std::ranges::sort(seen);
    seen.erase(std::unique(seen.begin(), seen.end()), seen.end());
    Red::DynArray<std::uint32_t> out;
    for (const auto objective : seen)
      out.PushBack(objective);
    return out;
  }

  // Host, the tick: the set being built, then each counter and pin of it.
  static void ObjectivesBegin() { g_objectivesBuilt = {}; }
  static void ObjectiveCounter(std::uint32_t objective, std::int32_t value) {
    if (g_objectivesBuilt.counters.size() < proto::kMaxObjectiveCounters)
      g_objectivesBuilt.counters.push_back({objective, value});
  }
  static void ObjectivePin(std::uint32_t objective, std::uint32_t phase, std::uint32_t npc,
                           std::int32_t variant, float x, float y, float z) {
    if (g_objectivesBuilt.pins.size() < proto::kMaxQuestPins)
      g_objectivesBuilt.pins.push_back({objective, phase, npc,
                                        static_cast<std::uint8_t>(std::clamp(variant, 0, 255)),
                                        proto::Vec3{x, y, z}});
  }
  // The set built goes to the guests if it is news (story::ObjectivesNews),
  // or the first of the session; true: sent.
  static bool ObjectivesSend() {
    auto set = g_objectivesBuilt;
    std::ranges::stable_sort(set.counters, {}, &proto::ObjectiveCounter::objective);
    std::ranges::stable_sort(set.pins, {}, &proto::QuestPin::objective);
    if (g_objectivesSaid && !story::ObjectivesNews(g_objectivesSent, set))
      return false;
    g_objectivesSaid = true;
    g_objectivesSent = set;
    Story::Get().Send(std::move(set));
    return true;
  }

  // Guest, any thread: the host's counter of that objective (-1: none said).
  static std::int32_t HostCounter(std::uint32_t objective) {
    std::scoped_lock lock(g_objectivesLock);
    for (const auto &counter : g_hostObjectives.counters)
      if (counter.objective == objective)
        return counter.value;
    return -1;
  }

  // Guest, the tick: the host's pins.
  static Red::DynArray<TandemQuestPin> HostPins() {
    std::scoped_lock lock(g_objectivesLock);
    Red::DynArray<TandemQuestPin> out;
    for (const auto &pin : g_hostObjectives.pins)
      out.PushBack({pin.objective, pin.phase, pin.npc, pin.variant, pin.position.x, pin.position.y,
                    pin.position.z});
    return out;
  }

  // Guest, the tick: what to do for the host's pin (story::PinFor).
  static std::int32_t PinFor(bool proxyHere, float ownDistance) {
    return story::PinFor(proxyHere, ownDistance);
  }
  // Whether the game lost a pin of ours (story::PinLost).
  static bool PinLost(bool found, float since, std::int32_t again) {
    return story::PinLost(found, since, again);
  }

  // Game thread, each tick: the credits began since the last call and we
  // are in a session: it ends now (story::CreditsEndSession).
  // The choice widget left our hub or its marks undrawn `waited` seconds for
  // `why`: a failure to register (story::ChoiceDrawFailed).
  static bool ChoiceDrawFailed(std::int32_t why, float waited) {
    return story::ChoiceDrawFailed(why, waited);
  }

  static bool CreditsEndSession(bool inSession) {
    return story::CreditsEndSession(g_credits.exchange(false, std::memory_order_relaxed),
                                    inSession);
  }
  // From any thread (the popups manager's callback): our game showed the
  // prompt of a point of no return.
  static void NoteNoReturn() { g_noReturn.store(true, std::memory_order_relaxed); }
  // (test) As if our quest system had run a checkpoint flagged
  // pointOfNoReturn (story-noreturn-host).
  static void NoteNoReturnCheckpoint() {
    g_noReturnCheckpoint.store(true, std::memory_order_relaxed);
  }
  // (test) The scene node hook (engine/quests.cpp, story-noreturn-pl): the
  // scenes' quest nodes it saw, and whether it reads their checkpoints.
  static Red::CString NoReturnScenes() {
    const auto line =
        std::format("story: scene quest nodes seen {} (scene node hook {})",
                    engine::SceneQuestNodesSeen(), engine::SceneNoReturnOn() ? "on" : "off");
    return Red::CString(line.c_str());
  }
  // Game thread, each tick: our quest system ran its point-of-no-return
  // checkpoint (engine/quests.cpp, research story.md §13.389), or the prompt
  // was shown, since the last call; the host in a session tells its guests
  // (story::TellNoReturn), once per pass.
  static bool TellNoReturn(bool host, bool inSession) {
    // Both taken every tick, whichever is set. Where it ran: a phase's node
    // (the base game's) or a scene's (Phantom Liberty's, research §13.405).
    const char *seen = engine::TakeNoReturnCheckpoint();
    const bool tested = g_noReturnCheckpoint.exchange(false, std::memory_order_relaxed);
    const bool checkpoint = seen || tested;
    const bool prompted = g_noReturn.exchange(false, std::memory_order_relaxed);
    if (checkpoint || prompted)
      g_pastNoReturn = true; // our story mark says it (SendProgress)
    const auto how = story::TellNoReturn(checkpoint, prompted, host, inSession);
    if (how == 0)
      return false;
    log::Info("story: our point of no return, by {}",
              how != proto::kNoReturnCheckpoint
                  ? std::string("the rewards prompt")
                  : std::format("its checkpoint ({})", seen ? seen : "a test's"));
    Story::Get().Send(proto::NoReturn{.how = how});
    return true;
  }
  // ---- the join notes (quest-carryover.md stage A2) ----

  // Host, every few seconds: our story mark (the endpoint says it when it
  // changed). Past our point of no return: this session's (TellNoReturn).
  static bool PastNoReturn() { return g_pastNoReturn; }
  static void SendProgress(std::int32_t mainDone, bool ep1, bool ending) {
    Story::Get().Send(proto::StoryProgress{
        .mainDone = static_cast<std::uint16_t>(std::clamp(mainDone, 0, 0xffff)),
        .flags = static_cast<std::uint8_t>((ending ? proto::kProgressEnding : 0) |
                                           (ep1 ? proto::kProgressEp1 : 0))});
  }
  // Guest, at our welcome (before the host's journal replaces ours).
  static void OwnProgress(std::int32_t mainDone, bool ep1) {
    g_ownProgress = {.mainDone = static_cast<std::uint16_t>(std::clamp(mainDone, 0, 0xffff)),
                     .ep1Started = ep1};
    g_ownProgressSaid = true;
  }
  // Guest, the tick: once both marks are known, the note (carry::NoteFor:
  // 0 none, 1 the host ahead, 2 playing the ending, 3 behind), once a
  // session; 0 after.
  static std::int32_t JoinNote() {
    if (g_noteTold || !g_hostProgressSaid || !g_ownProgressSaid)
      return 0;
    g_noteTold = true;
    const carry::StoryMark host{.mainDone = g_hostProgress.mainDone,
                                .pointOfNoReturn =
                                    (g_hostProgress.flags & proto::kProgressEnding) != 0,
                                .ep1Started = (g_hostProgress.flags & proto::kProgressEp1) != 0};
    switch (carry::NoteFor(host, g_ownProgress)) {
    case carry::JoinNote::HostAhead:
      return 1;
    case carry::JoinNote::HostEnding:
      return 2;
    case carry::JoinNote::HostBehind:
      return 3;
    case carry::JoinNote::None:
      break;
    }
    return 0;
  }

  // A lock on our own fast travel holds a join of another player
  // (story::JoinHeldBy; Travel.reds, FastTravelSystem.TandemJoinLock).
  static bool JoinHeldBy(const Red::CString &reason, bool storyFrozen) {
    return story::JoinHeldBy(reason.c_str(), storyFrozen);
  }
  // A move of our V with a screen over our world (story::MoveOverScreen;
  // Screens.reds).
  static std::int32_t MoveOverScreen(bool menu, bool stopLeft, bool urgent, float closing) {
    return story::MoveOverScreen(menu, stopLeft, urgent, closing);
  }
  // Forced private: by the test command, or by our V undressed in a scene.
  static bool PrivateForced(bool forced, std::int32_t tier) {
    return forced || story::PrivateUndressed(g_undressed.load(std::memory_order_relaxed), tier);
  }
  static bool SameState(std::int32_t now, std::int32_t before) {
    return story::SameState(now, before);
  }
  static bool AnotherPass(std::int32_t changed, std::int32_t passes) {
    return story::AnotherPass(changed, passes);
  }
  static std::int32_t PutBackStep(std::int32_t phase, std::int32_t now, std::int32_t before) {
    return story::PutBackStep(phase, now, before);
  }
  static std::int32_t PutBackPhases() { return story::kPutBackPhases; }
  // One journal entry set alone, no climb, no end (engine/journal.cpp):
  // 1 set, 0 the engine refused, -1 not done; whether it can be.
  static std::int32_t SetEntryAlone(Red::Handle<Red::IScriptable> journal,
                                    Red::Handle<Red::IScriptable> entry, std::int32_t state,
                                    std::int32_t notify) {
    std::string why;
    const auto done = engine::SetEntryAlone(journal.GetPtr(), entry, state, notify, why);
    if (done < 0 && engine::FeatureIsOn(engine::feature::kJournalSetAlone))
      log::Debug("journal: an entry not set alone to {}: {}", state, why);
    return done;
  }
  static bool SetsAlone() { return engine::FeatureIsOn(engine::feature::kJournalSetAlone); }
  static std::int32_t MovesOnSet(std::int32_t want, std::int32_t now, std::int32_t choice) {
    return story::MovesOnSet(want, now, choice);
  }
  static std::int32_t LeftOver(bool saveLocked, bool frozen, std::int32_t touched, bool ownTracked,
                               std::int32_t items, bool holdCombat, bool holdGod,
                               std::int32_t effects) {
    return story::LeftOver(saveLocked, frozen, touched, ownTracked, items, holdCombat, holdGod,
                           effects);
  }
  static bool Recent(float now, float at) { return story::Recent(now, at); }
  static bool OwnRewardKnown(bool storyOn, bool inSession, std::uint32_t lastQuest, float now,
                             float at) {
    return story::OwnRewardKnown(storyOn, inSession, lastQuest, now, at);
  }

  RTTI_IMPL_TYPEINFO(TandemStory);
  RTTI_IMPL_ALLOCATOR();
};
} // namespace tandem::plugin

RTTI_DEFINE_CLASS(tandem::plugin::TandemStoryEvent, "TandemStoryEvent", {
  RTTI_PROPERTY(kind);
  RTTI_PROPERTY(player);
  RTTI_PROPERTY(hash);
  RTTI_PROPERTY(state);
  RTTI_PROPERTY(flags);
  RTTI_PROPERTY(index);
  RTTI_PROPERTY(extra);
  RTTI_PROPERTY(contact);
  RTTI_PROPERTY(line);
  RTTI_PROPERTY(duration);
  RTTI_PROPERTY(npc);
  RTTI_PROPERTY(reward);
  RTTI_PROPERTY(name);
  RTTI_PROPERTY(text);
  RTTI_PROPERTY(entity);
  RTTI_PROPERTY(choice);
  RTTI_PROPERTY(detail);
  RTTI_PROPERTY(layer);
  RTTI_PROPERTY(x);
  RTTI_PROPERTY(y);
  RTTI_PROPERTY(z);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemSceneView, "TandemSceneView", {
  RTTI_PROPERTY(on);
  RTTI_PROPERTY(x);
  RTTI_PROPERTY(y);
  RTTI_PROPERTY(z);
  RTTI_PROPERTY(i);
  RTTI_PROPERTY(j);
  RTTI_PROPERTY(k);
  RTTI_PROPERTY(r);
  RTTI_PROPERTY(fov);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemScenePlace, "TandemScenePlace", {
  RTTI_PROPERTY(on);
  RTTI_PROPERTY(entity);
  RTTI_PROPERTY(appearance);
  RTTI_PROPERTY(x);
  RTTI_PROPERTY(y);
  RTTI_PROPERTY(z);
  RTTI_PROPERTY(i);
  RTTI_PROPERTY(j);
  RTTI_PROPERTY(k);
  RTTI_PROPERTY(r);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemSceneGrip, "TandemSceneGrip", {
  RTTI_PROPERTY(on);
  RTTI_PROPERTY(off);
  RTTI_PROPERTY(x);
  RTTI_PROPERTY(y);
  RTTI_PROPERTY(z);
  RTTI_PROPERTY(i);
  RTTI_PROPERTY(j);
  RTTI_PROPERTY(k);
  RTTI_PROPERTY(r);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemSceneLook, "TandemSceneLook", {
  RTTI_PROPERTY(on);
  RTTI_PROPERTY(fade);
  RTTI_PROPERTY(red);
  RTTI_PROPERTY(green);
  RTTI_PROPERTY(blue);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemActivityStep, "TandemActivityStep", {
  RTTI_PROPERTY(marker);
  RTTI_PROPERTY(phase);
  RTTI_PROPERTY(track);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemQuestPin, "TandemQuestPin", {
  RTTI_PROPERTY(objective);
  RTTI_PROPERTY(phase);
  RTTI_PROPERTY(npc);
  RTTI_PROPERTY(variant);
  RTTI_PROPERTY(x);
  RTTI_PROPERTY(y);
  RTTI_PROPERTY(z);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemActivityAt, "TandemActivityAt", {
  RTTI_PROPERTY(marker);
  RTTI_PROPERTY(x);
  RTTI_PROPERTY(y);
  RTTI_PROPERTY(z);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemOpeningStep, "TandemOpeningStep", {
  RTTI_PROPERTY(verdict);
  RTTI_PROPERTY(held);
  RTTI_PROPERTY(freeSince);
  RTTI_PROPERTY(longPast);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemCarryDone, "TandemCarryDone", {
  RTTI_PROPERTY(quest);
  RTTI_PROPERTY(host);
  RTTI_PROPERTY(completed);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemStory, "TandemStory", {
  RTTI_METHOD(StoryOn);
  RTTI_METHOD(FreezeAvailable);
  RTTI_METHOD(Freeze);
  RTTI_METHOD(FreezeDrop);
  RTTI_METHOD(Frozen);
  RTTI_METHOD(FreezeHeld);
  RTTI_METHOD(FreezeLost);
  RTTI_METHOD(FreezeReport);
  RTTI_METHOD(ScenePlay);
  RTTI_METHOD(SceneStop);
  RTTI_METHOD(SceneInfo);
  RTTI_METHOD(SceneCast);
  RTTI_METHOD(SceneHand);
  RTTI_METHOD(SceneCastEntities);
  RTTI_METHOD(Grouped);
  RTTI_METHOD(IsGrouped);
  RTTI_METHOD(QuestTrace);
  RTTI_METHOD(TakeEvents);
  RTTI_METHOD(You);
  RTTI_METHOD(HostId);
  RTTI_METHOD(SendJournal);
  RTTI_METHOD(SendTracked);
  RTTI_METHOD(SendCall);
  RTTI_METHOD(SendPhoneAction);
  RTTI_METHOD(SendReply);
  RTTI_METHOD(SendLine);
  RTTI_METHOD(SendHub);
  RTTI_METHOD(SendCursor);
  RTTI_METHOD(SendState);
  RTTI_METHOD(QuestMoved);
  RTTI_METHOD(Reward);
  RTTI_METHOD(VehicleUnlocked);
  RTTI_METHOD(VehicleRewardsKept);
  RTTI_METHOD(CarryLoad);
  RTTI_METHOD(CarryWords);
  RTTI_METHOD(CarryVehicle);
  RTTI_METHOD(CarryVehicleKept);
  RTTI_METHOD(CarryVehicles);
  RTTI_METHOD(CarryVehicleIsKept);
  RTTI_METHOD(CarryQuest);
  RTTI_METHOD(CarryCompleted);
  RTTI_METHOD(CarryPay);
  RTTI_METHOD(CarryOwnPays);
  RTTI_METHOD(CarryDone);
  RTTI_METHOD(CarryDoneCount);
  RTTI_METHOD(CarryHostName);
  RTTI_METHOD(CarryWith);
  RTTI_METHOD(CarryReport);
  RTTI_METHOD(OwnWatch);
  RTTI_METHOD(OwnGigDone);
  RTTI_METHOD(OwnGigMoved);
  RTTI_METHOD(OwnGigAt);
  RTTI_METHOD(OwnGigUnderWay);
  RTTI_METHOD(OwnGigHolds);
  RTTI_METHOD(SendOwnGig);
  RTTI_METHOD(PartnerGig);
  RTTI_METHOD(PartnerGigGoesOn);
  RTTI_METHOD(OwnGigNear);
  RTTI_METHOD(OwnRewardSeen);
  RTTI_METHOD(OwnJournalSeen);
  RTTI_METHOD(OwnJournalTake);
  RTTI_METHOD(OwnHostGave);
  RTTI_METHOD(OwnDone);
  RTTI_METHOD(OwnTick);
  RTTI_METHOD(OwnClear);
  RTTI_METHOD(OwnKeys);
  RTTI_METHOD(OwnStateOf);
  RTTI_METHOD(OwnApplied);
  RTTI_METHOD(OwnPaidFor);
  RTTI_METHOD(OwnHomeStep);
  RTTI_METHOD(OwnHomeHolds);
  RTTI_METHOD(OwnKnown);
  RTTI_METHOD(OwnGigsApart);
  RTTI_METHOD(OwnStandingGigs);
  RTTI_METHOD(OwnGigIds);
  RTTI_METHOD(OwnGigsReport);
  RTTI_METHOD(OwnFacts);
  RTTI_METHOD(OwnPeople);
  RTTI_METHOD(OwnPeopleGo);
  RTTI_METHOD(SwitchPeople);
  RTTI_METHOD(OwnPinPath);
  RTTI_METHOD(OwnQuestPath);
  RTTI_METHOD(SendEffect);
  RTTI_METHOD(SendRestrictions);
  RTTI_METHOD(PrefabsTick);
  RTTI_METHOD(PrefabsLift);
  RTTI_METHOD(PrefabsForget);
  RTTI_METHOD(PrefabsReport);
  RTTI_METHOD(ActivitiesGrouped);
  RTTI_METHOD(KeepConversations);
  RTTI_METHOD(TellRefusedShop);
  RTTI_METHOD(ShopTalkWithheld);
  RTTI_METHOD(ActivitiesSend);
  RTTI_METHOD(ActivitiesSteps);
  RTTI_METHOD(ActivitiesLift);
  RTTI_METHOD(ActivitiesAdded);
  RTTI_METHOD(ActivityOwnPhase);
  RTTI_METHOD(ActivitiesLead);
  RTTI_METHOD(ActivityCredited);
  RTTI_METHOD(ActivityOwnState);
  RTTI_METHOD(ActivityPin);
  RTTI_METHOD(RunningPin);
  RTTI_METHOD(ActivitiesRunning);
  RTTI_METHOD(ActivitiesHostRunning);
  RTTI_METHOD(SetPoiPhase);
  RTTI_METHOD(TrackPin);
  RTTI_METHOD(ActivitiesReport);
  RTTI_METHOD(SendGates);
  RTTI_METHOD(GatesOf);
  RTTI_METHOD(GatesBehind);
  RTTI_METHOD(GateMet);
  RTTI_METHOD(InteractOn);
  RTTI_METHOD(NameKey);
  RTTI_METHOD(SendInteract);
  RTTI_METHOD(InteractKnown);
  RTTI_METHOD(AnswerInteract);
  RTTI_METHOD(InteractInReach);
  RTTI_METHOD(InteractOverride);
  RTTI_METHOD(HostOnlyContact);
  RTTI_METHOD(ActionCasts);
  RTTI_METHOD(SceneCasts);
  RTTI_METHOD(BackstopRefuses);
  RTTI_METHOD(RestrictUpdate);
  RTTI_METHOD(RestrictRemovals);
  RTTI_METHOD(RestrictLift);
  RTTI_METHOD(RestrictTheirs);
  RTTI_METHOD(RestrictGone);
  RTTI_METHOD(RestrictHolds);
  RTTI_METHOD(RestrictOurs);
  RTTI_METHOD(RestrictInMoment);
  RTTI_METHOD(LocksStray);
  RTTI_METHOD(CallTold);
  RTTI_METHOD(CallListen);
  RTTI_METHOD(CallTake);
  RTTI_METHOD(CallClear);
  RTTI_METHOD(CallShown);
  RTTI_METHOD(CallSeat);
  RTTI_METHOD(RestrictHostSet);
  RTTI_METHOD(SceneClass);
  RTTI_METHOD(SetPrivate);
  RTTI_METHOD(PausePose);
  RTTI_METHOD(SceneReplay);
  RTTI_METHOD(SceneActor);
  RTTI_METHOD(SceneProp);
  RTTI_METHOD(ScenePlaced);
  RTTI_METHOD(ScenePlaceOf);
  RTTI_METHOD(ScenePropGrip);
  RTTI_METHOD(SceneGripLocal);
  RTTI_METHOD(SceneGripCheck);
  RTTI_METHOD(SceneLookNow);
  RTTI_METHOD(SceneSection);
  RTTI_METHOD(SceneSectionSeconds);
  RTTI_METHOD(SceneLookReport);
  RTTI_METHOD(PathHash);
  RTTI_METHOD(PathOf);
  RTTI_METHOD(SceneHolds);
  RTTI_METHOD(SceneSample);
  RTTI_METHOD(ListenShare);
  RTTI_METHOD(ListenHears);
  RTTI_METHOD(ListenActor);
  RTTI_METHOD(ListenSample);
  RTTI_METHOD(ListenLine);
  RTTI_METHOD(ListenHide);
  RTTI_METHOD(ListenOwns);
  RTTI_METHOD(ListenTakes);
  RTTI_METHOD(ListenSampleDue);
  RTTI_METHOD(ListenCasts);
  RTTI_METHOD(ListenPick);
  RTTI_METHOD(ListenReport);
  RTTI_METHOD(SceneTestOver);
  RTTI_METHOD(SceneVoice);
  RTTI_METHOD(SceneVoiceHide);
  RTTI_METHOD(SpectateOn);
  RTTI_METHOD(SpectateAllow);
  RTTI_METHOD(SpectateTest);
  RTTI_METHOD(SpectateTestOn);
  RTTI_METHOD(SpectateMoment);
  RTTI_METHOD(SpectateReasons);
  RTTI_METHOD(MomentListed);
  RTTI_METHOD(MomentsTest);
  RTTI_METHOD(MomentsReport);
  RTTI_METHOD(PostureNear);
  RTTI_METHOD(PostureStage);
  RTTI_METHOD(PostureUpdate);
  RTTI_METHOD(PostureStance);
  RTTI_METHOD(PostureHolds);
  RTTI_METHOD(PostureOffer);
  RTTI_METHOD(PostureJoinGated);
  RTTI_METHOD(PostureTaken);
  RTTI_METHOD(SpectateHostWatch);
  RTTI_METHOD(SpectateWhy);
  RTTI_METHOD(SpectateShared);
  RTTI_METHOD(SpectateLeave);
  RTTI_METHOD(SpectateLift);
  RTTI_METHOD(SpectateWatching);
  RTTI_METHOD(MomentCameraSample);
  RTTI_METHOD(SpectateViewWanted);
  RTTI_METHOD(SpectateView);
  RTTI_METHOD(SpectateCar);
  RTTI_METHOD(SpectateShown);
  RTTI_METHOD(SceneCameraOn);
  RTTI_METHOD(SceneCameraSample);
  RTTI_METHOD(SceneView);
  RTTI_METHOD(SceneViews);
  RTTI_METHOD(ScenePlaying);
  RTTI_METHOD(SceneAnchor);
  RTTI_METHOD(SceneYaw);
  RTTI_METHOD(SceneSeconds);
  RTTI_METHOD(SceneActs);
  RTTI_METHOD(SceneBodies);
  RTTI_METHOD(SceneBody);
  RTTI_METHOD(WatchSpot);
  RTTI_METHOD(ArrivalSpot);
  RTTI_METHOD(ArrivalKind);
  RTTI_METHOD(LandingStart);
  RTTI_METHOD(LandingStep);
  RTTI_METHOD(LandingWantsGround);
  RTTI_METHOD(LandingTarget);
  RTTI_METHOD(LandingHolds);
  RTTI_METHOD(LandingBacks);
  RTTI_METHOD(LandingReturned);
  RTTI_METHOD(LandingStands);
  RTTI_METHOD(LandingSetDown);
  RTTI_METHOD(LandingToFeet);
  RTTI_METHOD(KeepOut);
  RTTI_METHOD(ActorSource);
  RTTI_METHOD(ActorBind);
  RTTI_METHOD(SceneRigs);
  RTTI_METHOD(SceneSpeakers);
  RTTI_METHOD(FaceSource);
  RTTI_METHOD(FaceBind);
  RTTI_METHOD(LipsyncSpeak);
  RTTI_METHOD(LipsyncStop);
  RTTI_METHOD(LipsyncHasClip);
  RTTI_METHOD(ActorsClear);
  RTTI_METHOD(SceneReport);
  RTTI_METHOD(LineId);
  RTTI_METHOD(LineValue);
  RTTI_METHOD(VoiceGender);
  RTTI_METHOD(StandInLine);
  RTTI_METHOD(CarryWay);
  RTTI_METHOD(CarryPlaceSlot);
  RTTI_METHOD(FlagsDue);
  RTTI_METHOD(PrivateDue);
  RTTI_METHOD(CompanionsDue);
  RTTI_METHOD(AutosaveDue);
  RTTI_METHOD(Playing);
  RTTI_METHOD(Solo);
  RTTI_METHOD(Live);
  RTTI_METHOD(HoldsEarly);
  RTTI_METHOD(JoinGoesOn);
  RTTI_METHOD(OpeningHolds);
  RTTI_METHOD(OpeningStep);
  RTTI_METHOD(Stranded);
  RTTI_METHOD(StrandPointsClear);
  RTTI_METHOD(StrandPoint);
  RTTI_METHOD(StrandBack);
  RTTI_METHOD(GuestTier);
  RTTI_METHOD(NearHost);
  RTTI_METHOD(HoldsCombat);
  RTTI_METHOD(HoldsGod);
  RTTI_METHOD(CompanyDoor);
  RTTI_METHOD(InQuest);
  RTTI_METHOD(CompanyUpdate);
  RTTI_METHOD(CompanyClear);
  RTTI_METHOD(DoorBetween);
  RTTI_METHOD(PeaceRefuses);
  RTTI_METHOD(StoryWheel);
  RTTI_METHOD(TakesPart);
  RTTI_METHOD(OurFlags);
  RTTI_METHOD(HostFlagNews);
  RTTI_METHOD(PrivateScene);
  RTTI_METHOD(NoteUndressed);
  RTTI_METHOD(PrivateForced);
  RTTI_METHOD(NoteCredits);
  RTTI_METHOD(CreditsEndSession);
  RTTI_METHOD(ChoiceDrawFailed);
  RTTI_METHOD(CounterSeen);
  RTTI_METHOD(CountersSeen);
  RTTI_METHOD(ObjectivesBegin);
  RTTI_METHOD(ObjectiveCounter);
  RTTI_METHOD(ObjectivePin);
  RTTI_METHOD(ObjectivesSend);
  RTTI_METHOD(HostCounter);
  RTTI_METHOD(HostPins);
  RTTI_METHOD(PinFor);
  RTTI_METHOD(PinLost);
  RTTI_METHOD(PastNoReturn);
  RTTI_METHOD(SendProgress);
  RTTI_METHOD(OwnProgress);
  RTTI_METHOD(JoinNote);
  RTTI_METHOD(JoinHeldBy);
  RTTI_METHOD(MoveOverScreen);
  RTTI_METHOD(NoteNoReturn);
  RTTI_METHOD(NoteNoReturnCheckpoint);
  RTTI_METHOD(TellNoReturn);
  RTTI_METHOD(NoReturnScenes);
  RTTI_METHOD(SameState);
  RTTI_METHOD(AnotherPass);
  RTTI_METHOD(PutBackStep);
  RTTI_METHOD(PutBackPhases);
  RTTI_METHOD(SetEntryAlone);
  RTTI_METHOD(SetsAlone);
  RTTI_METHOD(MovesOnSet);
  RTTI_METHOD(LeftOver);
  RTTI_METHOD(Recent);
  RTTI_METHOD(OwnRewardKnown);
});
