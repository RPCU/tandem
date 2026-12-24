// A V's line on its puppet's face (lipsync.hpp; core tandem/lipsync.hpp;
// research docs/research/engine/story.md §13.331, read on the 2.51 exe).
//
// By RTTI name (2.51's dump): scnSceneResource.screenplayStore
// .lines (scnscreenplayDialogLine: locstringId, speaker, the two clip
// names), .sceneGraph (scnSectionNode.events: scnDialogLineEvent's
// screenplayLineId, visualStyle, voParams.voExpression), .playerActors (scnPlayerActorDef: actorId,
// voicetagId); animLipsyncMapping (scenePaths, sceneEntries: actorVoiceTags, animSets); animAnimSet
// (animations, rig); animAnimSetEntry.animation; animAnimation (name,
// duration); entAnimatedComponent.rig. Read in the cooked scenes: a line's
// clips are `m_`/`f_<its locstring id, 16 hex digits>`. (The set the scene
// names for its player actor, `lipsync\en\<scene>\v.anims`, is in no
// archive: §13.496.)
//
// Raw (none reflected), measured on 2.51 and checked at startup by the
// code that reads them: an animMixerSlotParams (0x70) holds its entries in
// a DynArray at +0x38, 0x58 each (SlotEntry); the facial mixer slot's sort
// (2154443964) sends an entry whose +0x40 is not 0 to its lipsync slot, and
// its fill (3272485395) takes the clip by the names at +0x00 then +0x08,
// its time from +0x14, its weight from +0x24; the controller's handler of
// entAnimGraphCustomDataEvent (0x50; 2286886888) hands on the params handle
// at +0x40; entSceneAnimSetEvent's (0x58; 3789299141) adds the sets of the
// DynArray at +0x40 (0x18 each: a set handle and a byte) when +0x50 is set,
// with no target: every animated component of the entity takes them
// (0x14183bde0), and removes them when it is not.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../degradations.hpp"
#include "../log.hpp"
#include "access.hpp"
#include "lipsync.hpp"

#include "tandem/lipsync.hpp"
#include "tandem/session.hpp"

#include <RED4ext/CName.hpp>
#include <RED4ext/DynArray.hpp>
#include <RED4ext/Handle.hpp>
#include <RED4ext/RTTISystem.hpp>
#include <RED4ext/ResourceLoader.hpp>
#include <RED4ext/ResourcePath.hpp>
#include <RED4ext/Scripting/Natives/CResource.hpp>
#include <RedLib.hpp>

#include <algorithm>
#include <array>
#include <cstring>
#include <format>
#include <string>
#include <utility>
#include <vector>

namespace tandem::plugin::engine {
namespace {
constexpr auto kFeature = feature::kLipsync;

// As conversations.cpp: the loader's request by path (2.51).
constexpr std::uint32_t kLoad = 2365013187;           // ResourceLoader_IssueLoadingRequest
constexpr std::uint32_t kLoaderInstance = 2017202228; // the SDK's ResourceLoader
using Token = RED4ext::SharedPtr<RED4ext::ResourceToken<>>;
using LoadFn = std::uintptr_t (*)(RED4ext::ResourceLoader *, Token &,
                                  const RED4ext::ResourceRequest &);
using AnyHandle = RED4ext::Handle<RED4ext::ISerializable>;

// The code that reads the hand-built fields (2.51, 3.0.88.65183).
constexpr std::uint32_t kSlotSort = 2154443964;   // animAnimNode_FacialMixerSlot's entry sort
constexpr std::uint32_t kSlotFill = 3272485395;   // its slot fill
constexpr std::uint32_t kCustomData = 2286886888; // entAnimGraphCustomDataEvent's handler
constexpr std::uint32_t kSetEvent = 3789299141;   // entSceneAnimSetEvent's handler
// cmp qword [rbx+0x40], 0 ; je ; mov ecx, [rsi+0x198]: a line id sends the
// entry to the lipsync slot.
constexpr std::size_t kSlotSortAt = 0x33;
constexpr std::array<std::uint8_t, 13> kSlotSortCode = {0x48, 0x83, 0x7B, 0x40, 0x00, 0x74, 0x19,
                                                        0x8B, 0x8E, 0x98, 0x01, 0x00, 0x00};
// The slot takes +0x14 (time), +0x10, +0x1C, +0x20, and +0x24 (weight)
// unless +0x48 is set.
constexpr std::size_t kSlotFillAt = 0xA7;
constexpr std::array<std::uint8_t, 51> kSlotFillCode = {
    0x41, 0x8B, 0x46, 0x14, 0x89, 0x46, 0x1C, 0x41, 0x8B, 0x46, 0x10, 0x89, 0x46,
    0x18, 0x41, 0x8B, 0x46, 0x1C, 0x89, 0x46, 0x20, 0x41, 0x8B, 0x46, 0x20, 0x89,
    0x46, 0x24, 0x41, 0x80, 0x7E, 0x48, 0x00, 0x74, 0x05, 0x0F, 0x57, 0xC0, 0xEB,
    0x06, 0xF3, 0x41, 0x0F, 0x10, 0x46, 0x24, 0xF3, 0x0F, 0x11, 0x46, 0x28};
// mov rax, [rdx+0x40] ; mov [rsp+0x20], rax ; mov rax, [rdx+0x48]: the
// event's params handle.
constexpr std::size_t kCustomDataAt = 0x04;
constexpr std::array<std::uint8_t, 13> kCustomDataCode = {0x48, 0x8B, 0x42, 0x40, 0x48, 0x89, 0x44,
                                                          0x24, 0x20, 0x48, 0x8B, 0x42, 0x48};
// cmp byte [rdx+0x50], 0 ; je ; xor r8d, r8d (no target) ; add rdx, 0x40.
constexpr std::size_t kSetEventAt = 0x00;
constexpr std::array<std::uint8_t, 13> kSetEventCode = {0x80, 0x7A, 0x50, 0x00, 0x74, 0x0C, 0x45,
                                                        0x33, 0xC0, 0x48, 0x83, 0xC2, 0x40};

constexpr std::uint32_t kParamsSize = 0x70, kParamsEntries = 0x38;
constexpr std::uint32_t kCustomDataSize = 0x50, kCustomDataParams = 0x40;
constexpr std::uint32_t kSetEventSize = 0x58, kSetEventSets = 0x40, kSetEventAdd = 0x50;

// One entry of animMixerSlotParams (what the scene's 0x142f208d0 writes
// for a line; the values ours as the scene's but the time).
struct SlotEntry {
  RED4ext::CName first;                     // +0x00 the clip tried first
  RED4ext::CName second;                    // +0x08 then this one
  float from{};                             // +0x10 events from (none: weight +0x20 is 0)
  float time{};                             // +0x14 the clip's time
  float zero{};                             // +0x18
  float one{1.f};                           // +0x1C
  float events{};                           // +0x20 the clip's events' weight (0: none)
  float weight{1.f};                        // +0x24
  std::array<std::uint8_t, 3> set{1, 1, 1}; // +0x28
  std::array<std::uint8_t, 0x0D> pad0{};
  bool facial{true}; // +0x38 a face's entry
  std::array<std::uint8_t, 7> pad1{};
  std::uint64_t line{}; // +0x40 not 0: the lipsync slot's
  bool reference{};     // +0x48
  std::array<std::uint8_t, 7> pad2{};
  bool dynamic{}; // +0x50
  std::array<std::uint8_t, 7> pad3{};
};
static_assert(sizeof(SlotEntry) == 0x58);
static_assert(__builtin_offsetof(SlotEntry, time) == 0x14);
static_assert(__builtin_offsetof(SlotEntry, weight) == 0x24);
static_assert(__builtin_offsetof(SlotEntry, facial) == 0x38);
static_assert(__builtin_offsetof(SlotEntry, line) == 0x40);
static_assert(__builtin_offsetof(SlotEntry, reference) == 0x48);
static_assert(__builtin_offsetof(SlotEntry, dynamic) == 0x50);

// One of entSceneAnimSetEvent's sets.
struct SetEntry {
  AnyHandle set;
  std::uint8_t flag{};
  std::array<std::uint8_t, 7> pad{};
};
static_assert(sizeof(SetEntry) == 0x18);

// A DynArray whose element is known only by its size.
struct ArrayHead {
  std::uint8_t *entries;
  std::uint32_t capacity;
  std::uint32_t size;
};

struct Layout {
  RED4ext::CClass *scene{}, *lipmap{}, *set{}, *animated{};
  RED4ext::CClass *params{}, *customData{}, *setEvent{};
  // scnSceneResource
  std::uint32_t screenplay{}, lines{}, lineSize{}, lineId{}, lineSpeaker{}, lineMale{},
      lineFemale{};
  std::uint32_t players{}, playerSize{}, playerId{}, playerVoicetag{};
  // its graph's sections' dialog line events (how a line is said)
  RED4ext::CClass *section{}, *rewindable{}, *dialogEvent{};
  std::uint32_t sceneGraph{}, graphNodes{}, sectionEvents{}, rewindableEvents{}, eventLine{},
      eventStyle{}, eventParams{}, paramsExpression{};
  // animLipsyncMapping
  std::uint32_t scenePaths{}, sceneEntries{}, entrySize{}, entryTags{}, entrySets{};
  // animAnimSet, animAnimSetEntry, animAnimation, entAnimatedComponent
  std::uint32_t setAnimations{}, setRig{}, entryAnimation{}, animName{}, animDuration{},
      componentRig{};
};
Layout g;
LoadFn g_load = nullptr;
bool g_ok = false;

std::uint32_t OffsetOf(RED4ext::CClass *type, const char *name) {
  const auto *property = type ? type->GetProperty(name) : nullptr;
  return property ? property->valueOffset : 0;
}
RED4ext::CClass *TypeOf(RED4ext::CClass *type, const char *name) {
  const auto *property = type ? type->GetProperty(name) : nullptr;
  return property && property->type && property->type->GetType() == RED4ext::rtti::ERTTIType::Class
             ? static_cast<RED4ext::CClass *>(property->type)
             : nullptr;
}
// The element class of an array property.
RED4ext::CClass *ElementOf(RED4ext::CClass *type, const char *name) {
  const auto *property = type ? type->GetProperty(name) : nullptr;
  if (!property || !property->type || property->type->GetType() != RED4ext::rtti::ERTTIType::Array)
    return nullptr;
  auto *inner = static_cast<RED4ext::CRTTIBaseArrayType *>(property->type)->GetInnerType();
  return inner && inner->GetType() == RED4ext::rtti::ERTTIType::Class
             ? static_cast<RED4ext::CClass *>(inner)
             : nullptr;
}

bool CodeIs(std::uintptr_t at, const std::uint8_t *expected, std::size_t size) {
  __try {
    return std::memcmp(reinterpret_cast<const void *>(at), expected, size) == 0;
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return false;
  }
}

template <class T> const T &At(const void *object, std::uint32_t offset) {
  return *reinterpret_cast<const T *>(static_cast<const std::uint8_t *>(object) + offset);
}

// A resource by path, its token held.
struct Load {
  std::uint64_t path{};
  Token token;
  bool Start(std::uint64_t wanted) {
    path = wanted;
    token = {};
    auto *loader = RED4ext::ResourceLoader::Get();
    if (!loader || !wanted)
      return false;
    RED4ext::ResourceRequest request;
    request.path = RED4ext::ResourcePath(wanted);
    g_load(loader, token, request);
    return static_cast<bool>(token);
  }
  bool Failed() const { return !token || token->IsFailed(); }
  bool Loaded() const { return token && token->IsLoaded(); }
  RED4ext::CResource *Resource() const { return Loaded() ? token->resource.GetPtr() : nullptr; }
};

// Plain, Move: a line without its own clip (lipsync::PlainClipTime): the
// stand-in clip looked for, then played.
enum class Step : std::uint8_t { Scene, Lipmap, Set, Play, Plain, Move };
struct Speaking {
  RED4ext::WeakHandle<RED4ext::ent::Entity> entity;
  std::uint64_t id{}; // its EntityID
  std::uint64_t line{};
  std::uint64_t scene{};
  bool femaleFirst{};
  std::uint64_t startUs{}; // net::NowUs at the line's time 0
  float length{};          // the line's, seconds (0: not known)
  std::string language;
  Step step{Step::Scene};
  std::string plain; // why its own clip does not play (Step::Plain, Move)
  // From the scene.
  Load sceneLoad;
  RED4ext::CName male, female;
  std::uint64_t voicetag{};
  bool aloud{true}; // lipsync::SaidAloud
  Load set;
  float duration{};
  bool attached{};
  AnyHandle setHandle;
};
std::vector<Speaking> g_speaking;
Load g_scene;  // the last scene read (its lines follow)
Load g_lipmap; // the voice language's
std::string g_lipmapLanguage;

void Fail(Speaking &speaking, std::string_view why) {
  Degradations::Get().Fallback(
      "v lipsync",
      std::format("line {:016X}: its puppet's mouth does not follow it ({})", speaking.line, why));
}

// The line's own clip does not play: the plain movement, from the next frame.
bool GoPlain(Speaking &speaking, lipsync::Miss miss, std::string_view why) {
  if (lipsync::SaysPlain(miss))
    Fail(speaking, why);
  speaking.plain = why;
  speaking.step = Step::Plain;
  return true;
}

// Queue an event on the entity (Entity.QueueEvent).
bool Queue(RED4ext::ent::Entity *entity, RED4ext::IScriptable *event) {
  RED4ext::Handle<RED4ext::IScriptable> handle(event);
  return Red::CallVirtual(entity, "QueueEvent", handle);
}

// entSceneAnimSetEvent with the line's set: add or remove.
bool QueueSet(RED4ext::ent::Entity *entity, const AnyHandle &set, bool add) {
  auto *event = static_cast<RED4ext::IScriptable *>(g.setEvent->CreateInstance(true));
  if (!event)
    return false;
  auto *base = reinterpret_cast<std::uint8_t *>(event);
  auto &sets = *reinterpret_cast<RED4ext::DynArray<SetEntry> *>(base + kSetEventSets);
  SetEntry entry;
  entry.set = set;
  sets.PushBack(entry);
  *reinterpret_cast<bool *>(base + kSetEventAdd) = add;
  return Queue(entity, event);
}

// entAnimGraphCustomDataEvent with the clip at this time.
bool QueueClip(RED4ext::ent::Entity *entity, const Speaking &speaking, float time) {
  auto *params = static_cast<RED4ext::ISerializable *>(g.params->CreateInstance(true));
  auto *event = static_cast<RED4ext::IScriptable *>(g.customData->CreateInstance(true));
  if (!params || !event)
    return false;
  AnyHandle handle(params);
  SlotEntry entry;
  entry.first = speaking.femaleFirst ? speaking.female : speaking.male;
  entry.second = speaking.femaleFirst ? speaking.male : speaking.female;
  entry.from = time;
  entry.time = time;
  entry.line = speaking.line;
  reinterpret_cast<RED4ext::DynArray<SlotEntry> *>(reinterpret_cast<std::uint8_t *>(params) +
                                                   kParamsEntries)
      ->PushBack(entry);
  *reinterpret_cast<AnyHandle *>(reinterpret_cast<std::uint8_t *>(event) + kCustomDataParams) =
      handle;
  return Queue(entity, event);
}

// Whether the scene has the screenplay's item said aloud: true unless every
// dialog event that says it is one only heard (lipsync::SaidAloud).
bool SaidAloudIn(RED4ext::CResource *scene, std::uint32_t item) {
  const auto *graph = At<AnyHandle>(scene, g.sceneGraph).GetPtr();
  if (!graph)
    return true;
  bool only = false;
  for (const auto &node : At<RED4ext::DynArray<AnyHandle>>(graph, g.graphNodes)) {
    if (!node)
      continue;
    auto *type = node->GetType();
    const auto offset = type->IsA(g.section)      ? g.sectionEvents
                        : type->IsA(g.rewindable) ? g.rewindableEvents
                                                  : 0;
    if (offset == 0)
      continue;
    for (const auto &event : At<RED4ext::DynArray<AnyHandle>>(node.GetPtr(), offset)) {
      if (!event || !event->GetType()->IsA(g.dialogEvent) ||
          At<std::uint32_t>(event.GetPtr(), g.eventLine) != item)
        continue;
      if (lipsync::SaidAloud(At<std::uint8_t>(event.GetPtr(), g.eventStyle),
                             At<std::uint8_t>(event.GetPtr(), g.eventParams + g.paramsExpression)))
        return true;
      only = true;
    }
  }
  return !only;
}

// The line in the scene: its clips, its player actor's voicetag.
bool ReadScene(Speaking &speaking, RED4ext::CResource *resource, std::string &why,
               lipsync::Miss &miss) {
  miss = lipsync::Miss::Fault;
  if (!resource || !resource->GetType()->IsA(g.scene)) {
    why = "its scene is not a scene";
    return false;
  }
  const auto &lines = At<ArrayHead>(resource, g.screenplay + g.lines);
  std::uint32_t speaker = 0;
  bool found = false;
  for (std::uint32_t i = 0; i < lines.size && !found; ++i) {
    const auto *line = lines.entries + i * g.lineSize;
    if (At<std::uint64_t>(line, g.lineId) != speaking.line)
      continue;
    found = true;
    speaking.aloud = SaidAloudIn(resource, At<std::uint32_t>(line, 0)); // itemId, its first
    speaker = At<std::uint32_t>(line, g.lineSpeaker);
    speaking.male = At<RED4ext::CName>(line, g.lineMale);
    speaking.female = At<RED4ext::CName>(line, g.lineFemale);
  }
  if (!found) {
    why = "the line is not in its scene's screenplay";
    return false;
  }
  if (!speaking.male && !speaking.female) {
    why = "its screenplay names no lipsync clip";
    miss = lipsync::Miss::NoneMade;
    return false;
  }
  const auto &players = At<ArrayHead>(resource, g.players);
  const std::uint8_t *actor = nullptr;
  for (std::uint32_t i = 0; i < players.size && !actor; ++i)
    if (At<std::uint32_t>(players.entries + i * g.playerSize, g.playerId) == speaker)
      actor = players.entries + i * g.playerSize;
  if (!actor) {
    why = "its speaker is not one of the scene's player actors";
    return false;
  }
  speaking.voicetag = At<std::uint64_t>(actor, g.playerVoicetag);
  return true;
}

// The lipmap's set for (scene, voicetag), 0 when it has none.
std::uint64_t LipmapSet(RED4ext::CResource *lipmap, std::uint64_t scene, std::uint64_t voicetag) {
  if (!lipmap || !lipmap->GetType()->IsA(g.lipmap))
    return 0;
  const auto &paths = At<ArrayHead>(lipmap, g.scenePaths);
  const auto &entries = At<ArrayHead>(lipmap, g.sceneEntries);
  const auto *first = reinterpret_cast<const std::uint64_t *>(paths.entries);
  const auto *last = first + paths.size;
  const auto *it = std::lower_bound(first, last, scene);
  if (it == last || *it != scene)
    return 0;
  const auto index = static_cast<std::uint32_t>(it - first);
  if (index >= entries.size)
    return 0;
  const auto *entry = entries.entries + index * g.entrySize;
  const auto &tags = At<ArrayHead>(entry, g.entryTags);
  const auto &sets = At<ArrayHead>(entry, g.entrySets);
  for (std::uint32_t i = 0; i < tags.size && i < sets.size; ++i)
    if (reinterpret_cast<const std::uint64_t *>(tags.entries)[i] == voicetag)
      return reinterpret_cast<const std::uint64_t *>(sets.entries)[i];
  return 0;
}

// The clip in the set (either name, the voice's first): its name and
// length; false when neither is.
bool ClipIn(RED4ext::CResource *set, const Speaking &speaking, RED4ext::CName &clip,
            float &duration) {
  const auto &animations = At<ArrayHead>(set, g.setAnimations);
  const auto *handles = reinterpret_cast<const AnyHandle *>(animations.entries);
  for (const auto &name : {speaking.femaleFirst ? speaking.female : speaking.male,
                           speaking.femaleFirst ? speaking.male : speaking.female}) {
    if (!name)
      continue;
    for (std::uint32_t i = 0; i < animations.size; ++i) {
      const auto *entry = handles[i].GetPtr();
      const auto *animation = entry ? At<AnyHandle>(entry, g.entryAnimation).GetPtr() : nullptr;
      if (animation && At<RED4ext::CName>(animation, g.animName) == name) {
        duration = At<float>(animation, g.animDuration);
        clip = name;
        return true;
      }
    }
  }
  return false;
}

// Whether the entity has a face for the set: an animated component on the
// set's rig, else its "face_rig" (the head's own face rig). The engine's
// own scenes find the face by its rig's first track, faceEnvelope, never
// the set's rig (research story.md §13.331), and they play V's sets, on
// h0_001_ma_c__player_skeleton.rig, on this very body,
// player_{wa,ma}_tpp_cutscene.ent wearing V's look, whose face_rig is on
// another rig (lipsync-host-line, 2026-12-21: 09794359893873af, the set's
// f817c036ace2a1a2; the rig-equal check refused every puppet). `seen`
// names the set's rig and each animated component's (name, rig path hash):
// the reason when false, the debug line's note when on the head's own.
bool FaceOn(RED4ext::ent::Entity *entity, RED4ext::CResource *set, std::string &seen,
            bool &sameRig) {
  const auto rig = At<std::uint64_t>(set, g.setRig);
  seen = std::format("the set's rig {:016x}; animated:", rig);
  sameRig = false;
  if (!rig)
    return false;
  bool face = false;
  for (const auto &component : entity->components) {
    if (!component || !component->GetType()->IsA(g.animated))
      continue;
    const auto own = At<std::uint64_t>(component.GetPtr(), g.componentRig);
    if (own == rig) {
      sameRig = true;
      return true;
    }
    face = face || (own != 0 && component->name == RED4ext::CName("face_rig"));
    seen += std::format(" {} {:016x}", component->name.ToString(), own);
  }
  return face;
}

// The stand-in for a line without its own clip: a clip of V's, any line's,
// from the first of the lipmap's sets of V's that has one long enough (the
// voice language's lipmap, else the English one: it says no words).
struct StandIn {
  std::string language;
  int map{}; // the lipmaps gone through: the voice language's, the English one
  Load lipmap;
  std::vector<std::uint64_t> paths;
  std::size_t at{};
  Load set;
  RED4ext::CName clip;
  float duration{};
};
StandIn g_standIn;

// The first `most` sets a lipmap lists for a voicetag.
std::vector<std::uint64_t> SetsOf(RED4ext::CResource *lipmap, std::uint64_t voicetag,
                                  std::size_t most) {
  std::vector<std::uint64_t> out;
  if (!lipmap || !lipmap->GetType()->IsA(g.lipmap))
    return out;
  const auto &entries = At<ArrayHead>(lipmap, g.sceneEntries);
  for (std::uint32_t e = 0; e < entries.size && out.size() < most; ++e) {
    const auto *entry = entries.entries + e * g.entrySize;
    const auto &tags = At<ArrayHead>(entry, g.entryTags);
    const auto &sets = At<ArrayHead>(entry, g.entrySets);
    for (std::uint32_t i = 0; i < tags.size && i < sets.size; ++i)
      if (reinterpret_cast<const std::uint64_t *>(tags.entries)[i] == voicetag) {
        if (const auto path = reinterpret_cast<const std::uint64_t *>(sets.entries)[i])
          out.push_back(path);
        break;
      }
  }
  return out;
}

// A set's longest clip, when it is long enough.
bool LongestClip(RED4ext::CResource *set, RED4ext::CName &clip, float &duration) {
  if (!set || !set->GetType()->IsA(g.set))
    return false;
  const auto &animations = At<ArrayHead>(set, g.setAnimations);
  const auto *handles = reinterpret_cast<const AnyHandle *>(animations.entries);
  duration = 0.f;
  for (std::uint32_t i = 0; i < animations.size; ++i) {
    const auto *entry = handles[i].GetPtr();
    const auto *animation = entry ? At<AnyHandle>(entry, g.entryAnimation).GetPtr() : nullptr;
    if (animation && At<float>(animation, g.animDuration) > duration) {
      duration = At<float>(animation, g.animDuration);
      clip = At<RED4ext::CName>(animation, g.animName);
    }
  }
  return clip && lipsync::PlainClipFits(duration);
}

enum class Found : std::uint8_t { NotYet, Yes, No };
Found FindStandIn(const std::string &language) {
  auto &s = g_standIn;
  if (s.clip)
    return Found::Yes;
  if (s.language != language) {
    s = {};
    s.language = language;
  }
  for (;;) {
    if (s.at < s.paths.size()) {
      if (s.set.path != s.paths[s.at])
        s.set.Start(s.paths[s.at]);
      if (!s.set.Failed() && !s.set.Loaded())
        return Found::NotYet;
      RED4ext::CName clip;
      if (LongestClip(s.set.Resource(), clip, s.duration)) {
        s.clip = clip;
        s.lipmap = {};
        return Found::Yes;
      }
      ++s.at;
      continue;
    }
    if (s.map > 1 || (s.map == 1 && language == "en-us"))
      return Found::No;
    const auto path = lipsync::LipmapPath(s.map == 0 ? language : "en-us");
    const auto hash = path.empty() ? 0 : RED4ext::ResourcePath(path.c_str()).hash;
    if (hash != 0) {
      if (s.lipmap.path != hash)
        s.lipmap.Start(hash);
      if (!s.lipmap.Failed() && !s.lipmap.Loaded())
        return Found::NotYet;
      s.paths = SetsOf(s.lipmap.Resource(), lipsync::kVoicetagV, lipsync::kPlainTries);
      s.at = 0;
    }
    ++s.map;
  }
}

void Detach(Speaking &speaking) {
  if (!speaking.attached)
    return;
  speaking.attached = false;
  if (auto entity = speaking.entity.Lock())
    QueueSet(entity.GetPtr(), speaking.setHandle, false);
}

// The loaded set put on the puppet, which must have a face for it.
bool Attach(Speaking &speaking, RED4ext::ent::Entity *entity, const Load &set, std::string &seen,
            bool &sameRig) {
  if (!FaceOn(entity, set.Resource(), seen, sameRig)) {
    Fail(speaking, std::format("the puppet has no face (none on its lipsync set's rig, no "
                               "face_rig: {})",
                               seen));
    return false;
  }
  speaking.setHandle = static_cast<const AnyHandle &>(std::as_const(set.token->resource));
  if (!QueueSet(entity, speaking.setHandle, true)) {
    Fail(speaking, "its lipsync set could not be attached");
    return false;
  }
  speaking.attached = true;
  return true;
}

// One line's frame: false when it is over (or failed).
bool Advance(Speaking &speaking) {
  auto entity = speaking.entity.Lock();
  if (!entity)
    return false;
  std::string why;
  switch (speaking.step) {
  case Step::Scene: {
    // Each line its own request: two V's lines of two scenes at once would
    // take one shared request from each other, every frame.
    if (g_scene.path == speaking.scene && g_scene.Loaded()) {
      speaking.sceneLoad = g_scene;
    } else if (speaking.sceneLoad.path != speaking.scene &&
               !speaking.sceneLoad.Start(speaking.scene)) {
      return GoPlain(speaking, lipsync::Miss::Fault, "its scene could not be asked for");
    }
    if (speaking.sceneLoad.Failed())
      return GoPlain(speaking, lipsync::Miss::Fault, "its scene did not load");
    if (!speaking.sceneLoad.Loaded())
      return true;
    g_scene = std::exchange(speaking.sceneLoad, {});
    auto miss = lipsync::Miss::Fault;
    if (!ReadScene(speaking, g_scene.Resource(), why, miss))
      return GoPlain(speaking, miss, why);
    if (!speaking.aloud) {
      log::Debug("lipsync: line {:016X} is only heard, not said: the mouth of {} rests",
                 speaking.line, speaking.id);
      return false;
    }
    speaking.step = Step::Lipmap;
    [[fallthrough]];
  }
  case Step::Lipmap: {
    if (g_lipmapLanguage != speaking.language) {
      g_lipmapLanguage = speaking.language;
      const auto path = lipsync::LipmapPath(speaking.language);
      g_lipmap = {};
      if (!path.empty())
        g_lipmap.Start(RED4ext::ResourcePath(path.c_str()).hash);
    }
    if (g_lipmap.token && !g_lipmap.Failed() && !g_lipmap.Loaded())
      return true;
    const auto path = LipmapSet(g_lipmap.Resource(), speaking.scene, speaking.voicetag);
    if (!path) {
      const bool read = g_lipmap.Resource() != nullptr;
      return GoPlain(speaking, lipsync::NoSet(read),
                     read ? std::format("the {} voice has no lipsync set of V's for its scene",
                                        speaking.language)
                          : std::format("the {} voice's lipmap did not load", speaking.language));
    }
    if (!speaking.set.Start(path))
      return GoPlain(speaking, lipsync::Miss::Fault, "its lipsync set could not be asked for");
    speaking.step = Step::Set;
    [[fallthrough]];
  }
  case Step::Set: {
    if (speaking.set.Failed())
      return GoPlain(speaking, lipsync::Miss::Fault,
                     std::format("its lipsync set {:#x} did not load", speaking.set.path));
    if (!speaking.set.Loaded())
      return true;
    auto *set = speaking.set.Resource();
    if (!set || !set->GetType()->IsA(g.set))
      return GoPlain(speaking, lipsync::Miss::Fault, "its lipsync set is not an animation set");
    RED4ext::CName clip;
    if (!ClipIn(set, speaking, clip, speaking.duration))
      return GoPlain(
          speaking, lipsync::Miss::NoneMade,
          std::format("its clip {} is not in its lipsync set {:#x}",
                      (speaking.femaleFirst ? speaking.female : speaking.male).ToString(),
                      speaking.set.path));
    std::string seen;
    bool sameRig = false;
    if (!Attach(speaking, entity.GetPtr(), speaking.set, seen, sameRig))
      return false;
    speaking.step = Step::Play;
    // The clip named is the one found (the voice's own, else the other's).
    log::Debug("lipsync: line {:016X} plays on {} ({}, {:.2f} s, set {:#x}){}", speaking.line,
               speaking.id, clip.ToString(), speaking.duration, speaking.set.path,
               sameRig ? "" : std::format(", on the head's own face rig ({})", seen));
    // The set is the face's from the controller's next update: the clip
    // from the next frame.
    return true;
  }
  case Step::Play: {
    const float time = lipsync::ClipTime(net::NowUs(), speaking.startUs);
    if (!lipsync::Plays(time, speaking.duration))
      return false;
    if (!QueueClip(entity.GetPtr(), speaking, std::min(time, speaking.duration))) {
      Fail(speaking, "its clip could not be handed to the face");
      return false;
    }
    return true;
  }
  case Step::Plain: {
    if (!lipsync::PlainPlays(lipsync::ClipTime(net::NowUs(), speaking.startUs), speaking.length))
      return false; // said before a stand-in was loaded
    const auto found = FindStandIn(speaking.language);
    if (found == Found::NotYet)
      return true;
    if (found == Found::No) {
      Fail(speaking, std::format("{}, and no clip of V's stands in", speaking.plain));
      return false;
    }
    std::string seen;
    bool sameRig = false;
    if (!Attach(speaking, entity.GetPtr(), g_standIn.set, seen, sameRig))
      return false;
    speaking.male = speaking.female = g_standIn.clip;
    speaking.duration = g_standIn.duration;
    speaking.step = Step::Move;
    log::Debug("lipsync: line {:016X} moves the mouth of {} plainly for {:.2f} s ({}; {}, {:.2f} "
               "s, set {:#x})",
               speaking.line, speaking.id, speaking.length, speaking.plain,
               g_standIn.clip.ToString(), g_standIn.duration, g_standIn.set.path);
    return true;
  }
  case Step::Move: {
    const float time = lipsync::ClipTime(net::NowUs(), speaking.startUs);
    if (!lipsync::PlainPlays(time, speaking.length)) {
      log::Debug("lipsync: line {:016X} is said: its mouth rests", speaking.line);
      return false;
    }
    const float at = time + lipsync::PlainStart(speaking.line);
    if (!QueueClip(entity.GetPtr(), speaking, lipsync::PlainClipTime(at, speaking.duration))) {
      Fail(speaking, "the stand-in clip could not be handed to the face");
      return false;
    }
    return true;
  }
  }
  return false;
}
} // namespace

bool CheckLipsync() {
  auto *rtti = RED4ext::CRTTISystem::Get();
  Layout l;
  l.scene = rtti->GetClass("scnSceneResource");
  l.lipmap = rtti->GetClass("animLipsyncMapping");
  l.set = rtti->GetClass("animAnimSet");
  l.animated = rtti->GetClass("entAnimatedComponent");
  l.params = rtti->GetClass("animMixerSlotParams");
  l.customData = rtti->GetClass("entAnimGraphCustomDataEvent");
  l.setEvent = rtti->GetClass("entSceneAnimSetEvent");
  auto *store = TypeOf(l.scene, "screenplayStore");
  auto *line = ElementOf(store, "lines");
  auto *player = ElementOf(l.scene, "playerActors");
  auto *entry = ElementOf(l.lipmap, "sceneEntries");
  auto *setEntry = rtti->GetClass("animAnimSetEntry");
  auto *animation = rtti->GetClass("animAnimation");
  l.screenplay = OffsetOf(l.scene, "screenplayStore");
  l.lines = OffsetOf(store, "lines");
  l.lineSize = line ? line->GetSize() : 0;
  l.lineId = OffsetOf(line, "locstringId");  // scnlocLocstringId: its CRUID first
  l.lineSpeaker = OffsetOf(line, "speaker"); // scnActorId: its id first
  l.lineMale = OffsetOf(line, "maleLipsyncAnimationName");
  l.lineFemale = OffsetOf(line, "femaleLipsyncAnimationName");
  l.players = OffsetOf(l.scene, "playerActors");
  l.playerSize = player ? player->GetSize() : 0;
  l.playerId = OffsetOf(player, "actorId");
  l.playerVoicetag = OffsetOf(player, "voicetagId");
  l.section = rtti->GetClass("scnSectionNode");
  l.rewindable = rtti->GetClass("scnRewindableSectionNode");
  l.dialogEvent = rtti->GetClass("scnDialogLineEvent");
  l.sceneGraph = OffsetOf(l.scene, "sceneGraph");
  l.graphNodes = OffsetOf(rtti->GetClass("scnSceneGraph"), "graph");
  l.sectionEvents = OffsetOf(l.section, "events");
  l.rewindableEvents = OffsetOf(l.rewindable, "events");
  l.eventLine = OffsetOf(l.dialogEvent, "screenplayLineId"); // its id first
  l.eventStyle = OffsetOf(l.dialogEvent, "visualStyle");
  l.eventParams = OffsetOf(l.dialogEvent, "voParams");
  l.paramsExpression = OffsetOf(TypeOf(l.dialogEvent, "voParams"), "voExpression");
  l.scenePaths = OffsetOf(l.lipmap, "scenePaths");
  l.sceneEntries = OffsetOf(l.lipmap, "sceneEntries");
  l.entrySize = entry ? entry->GetSize() : 0;
  l.entryTags = OffsetOf(entry, "actorVoiceTags");
  l.entrySets = OffsetOf(entry, "animSets");
  l.setAnimations = OffsetOf(l.set, "animations");
  l.setRig = OffsetOf(l.set, "rig");
  l.entryAnimation = OffsetOf(setEntry, "animation");
  l.animName = OffsetOf(animation, "name");
  l.animDuration = OffsetOf(animation, "duration");
  l.componentRig = OffsetOf(l.animated, "rig");
  // Each offset found (actorId and actorVoiceTags lie at +0: their class
  // found stands for them), each element as large as what is read in it.
  const bool layout =
      l.scene && l.lipmap && l.set && l.animated && store && line && player && entry && setEntry &&
      animation && l.screenplay && l.lineId && l.lineSpeaker && l.lineMale && l.lineFemale &&
      l.lineSize >= l.lineFemale + 8 && l.players && l.section && l.rewindable && l.dialogEvent &&
      l.sceneGraph && l.graphNodes && l.sectionEvents && l.rewindableEvents && l.eventLine &&
      l.eventStyle && l.eventParams && l.paramsExpression && l.playerVoicetag &&
      l.playerSize >= l.playerVoicetag + 8 && l.scenePaths && l.sceneEntries && l.entrySets &&
      l.entrySize >= l.entrySets + 16 && l.setAnimations && l.setRig && l.entryAnimation &&
      l.animName && l.animDuration && l.componentRig;
  const bool sizes = ClassSizeIs(kFeature, "animMixerSlotParams", kParamsSize) &&
                     ClassSizeIs(kFeature, "entAnimGraphCustomDataEvent", kCustomDataSize) &&
                     ClassSizeIs(kFeature, "entSceneAnimSetEvent", kSetEventSize);
  const auto sort = FindAddress(kFeature, "the facial mixer slot's entry sort", kSlotSort);
  const auto fill = FindAddress(kFeature, "the facial mixer slot's fill", kSlotFill);
  const auto custom = FindAddress(kFeature, "the custom data event's handler", kCustomData);
  const auto sets = FindAddress(kFeature, "the scene anim set event's handler", kSetEvent);
  g_load = Find<LoadFn>(kFeature, "the resource loader's load request", kLoad);
  const bool loader = FindAddress(kFeature, "the resource loader (SDK)", kLoaderInstance) != 0;
  if (!sort || !fill || !custom || !sets || !g_load || !loader)
    return false;
  const bool code =
      CodeIs(sort + kSlotSortAt, kSlotSortCode.data(), kSlotSortCode.size()) &&
      CodeIs(fill + kSlotFillAt, kSlotFillCode.data(), kSlotFillCode.size()) &&
      CodeIs(custom + kCustomDataAt, kCustomDataCode.data(), kCustomDataCode.size()) &&
      CodeIs(sets + kSetEventAt, kSetEventCode.data(), kSetEventCode.size());
  if (!layout || !sizes || !code) {
    FeatureOff(kFeature, !code ? "the face graph's lipsync slot or the animation events are not "
                                 "the code measured on 2.51: a V's line on its puppet leaves its "
                                 "mouth still"
                               : "a scene's screenplay, a lipmap, an animation set or the "
                                 "animation events differ from 2.51: a V's line on its puppet "
                                 "leaves its mouth still");
    return false;
  }
  g = l;
  g_ok = true;
  FeatureOn(kFeature);
  return true;
}

void LipsyncSpeak(const RED4ext::Handle<RED4ext::ent::Entity> &speaker, std::uint64_t line,
                  std::uint64_t scene, bool ownClip, bool femaleFirst, float seekSeconds,
                  float length, const std::string &voiceLanguage) {
  if (!speaker)
    return;
  const auto id = speaker->entityID.hash;
  LipsyncStop(id, 0);
  Speaking speaking;
  speaking.id = id;
  speaking.line = line;
  speaking.scene = scene;
  speaking.femaleFirst = femaleFirst;
  speaking.language = voiceLanguage;
  speaking.length = length;
  const auto seekUs = seekSeconds > 0.f ? static_cast<std::uint64_t>(seekSeconds * 1e6f) : 0;
  speaking.startUs = net::NowUs() - seekUs;
  if (!g_ok) {
    Fail(speaking, FeatureIsOff(kFeature) ? "the lipsync feature is off"
                                          : "the lipsync feature is not checked yet");
    return;
  }
  speaking.entity = speaker;
  if (!ownClip)
    GoPlain(speaking, lipsync::Miss::NoneMade, "a bark");
  else if (!scene)
    GoPlain(speaking, lipsync::Miss::Fault, "its scene is not known here");
  g_speaking.push_back(std::move(speaking));
}

void LipsyncStop(std::uint64_t entity, std::uint64_t line) {
  for (auto it = g_speaking.begin(); it != g_speaking.end();)
    if (it->id == entity && (line == 0 || it->line == line)) {
      if (it->step == Step::Move)
        log::Debug("lipsync: line {:016X} is stopped: its mouth rests", it->line);
      Detach(*it);
      it = g_speaking.erase(it);
    } else {
      ++it;
    }
}

void RunLipsync() {
  if (g_speaking.empty())
    return;
  for (auto it = g_speaking.begin(); it != g_speaking.end();)
    if (Advance(*it)) {
      ++it;
    } else {
      Detach(*it);
      it = g_speaking.erase(it);
    }
}

} // namespace tandem::plugin::engine
