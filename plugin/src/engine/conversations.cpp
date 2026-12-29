// A side character's conversation with its quest options closed on a guest
// (conversations.hpp; core tandem/conversations.hpp; research
// docs/research/engine/story.md §13.249, read from 2.50's files and RTTI).
//
// Layouts by RTTI name (2.50's dump): scnSceneResource.sceneGraph
// (Handle<scnSceneGraph>), scnSceneGraph.graph
// (DynArray<Handle<scnSceneGraphNode>>), scnSceneGraphNode.nodeId
// (scnNodeId, its u32 id first), scnChoiceNode.options
// (DynArray<scnChoiceNodeOption>, 0xA8 each), scnChoiceNodeOption
// .questCondition (Handle<questIBaseCondition>, +0x28),
// questFactsDBCondition.type (Handle<questIFactsDBConditionType>),
// questVarComparison_ConditionType.factName (String; value 0 and
// comparisonType Greater, EComparisonType 0, by default: a fact nobody sets
// is never greater than 0); the same on 2.51 (RTTI dump). A gate
// (conversations::kGate): scnQuestNode.questNode
// (Handle<questNodeDefinition>), a questPauseConditionNodeDefinition whose
// .condition (Handle<questIBaseCondition>) is set to never as an option's
// is (its pause never ends; offsets by RTTI name, not measured), or a
// questConditionNodeDefinition whose .condition is (its false branch runs).
// A muted write (conversations::kMute): the scnQuestNode's
// questFactsDBManagerNodeDefinition, whose .type
// (Handle<questIFactsDBManagerNodeType>) is set to a questSetVar_NodeType of
// ours (factName "tandem_guest_unwritten"): the node runs, the scene goes on,
// the story's fact is not written (research story.md §13.436). The scene is
// loaded by path as scenes.cpp does (ResourceLoader IssueLoadingRequest,
// 2365013187, with the by-path wrapper's request; the wrapper, 1250309504 on
// 2.50, is inlined in 2.51) and its token held
// until the freeze ends, so the options closed stay closed in the resource
// the scene system plays (it asks the loader by path, which answers the
// resource a token holds). Game thread for every write; the quest hook only
// asks ConversationClosed.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../log.hpp"
#include "access.hpp"
#include "conversations.hpp"
#include "quests.hpp"

#include "tandem/conversations.hpp"

#include <RED4ext/CString.hpp>
#include <RED4ext/Handle.hpp>
#include <RED4ext/RTTISystem.hpp>
#include <RED4ext/ResourceLoader.hpp>
#include <RED4ext/ResourcePath.hpp>
#include <RED4ext/Scripting/Natives/CResource.hpp>

#include <cstring>
#include <format>
#include <mutex>
#include <set>
#include <string>
#include <utility>
#include <vector>

namespace tandem::plugin::engine {
namespace {
constexpr auto kFeature = feature::kConversationOptions;
// Measured on 2.51 (2.50: IssueLoadingRequestByPath, 1250309504): the
// request the by-path wrapper built, the SDK's ResourceRequest as it defaults.
constexpr std::uint32_t kLoad = 2365013187; // ResourceLoader_IssueLoadingRequest
// The SDK's ResourceLoader::Get resolves its hash through UniversalReloc,
// which ends the process on a missing one: found through Find first.
constexpr std::uint32_t kLoaderInstance = 2017202228; // the SDK's ResourceLoader
using Token = RED4ext::SharedPtr<RED4ext::ResourceToken<>>;
using LoadFn = std::uintptr_t (*)(RED4ext::ResourceLoader *, Token &,
                                  const RED4ext::ResourceRequest &);
using AnyHandle = RED4ext::Handle<RED4ext::ISerializable>;

struct Layout {
  RED4ext::CClass *scene = nullptr, *graph = nullptr, *choice = nullptr;
  RED4ext::CClass *factsCondition = nullptr, *comparison = nullptr;
  std::uint32_t sceneGraph = 0, graphNodes = 0, nodeId = 0, options = 0, optionSize = 0;
  std::uint32_t optionCondition = 0, conditionType = 0;
  // A gate's (0 when not found: a scene with one stays refused).
  RED4ext::CClass *questNode = nullptr, *pause = nullptr, *condition = nullptr;
  std::uint32_t embedded = 0, pauseCondition = 0, conditionCondition = 0;
  // A muted write's (the same).
  RED4ext::CClass *factsNode = nullptr, *setVar = nullptr;
  std::uint32_t factsType = 0;
};
Layout g_layout;
LoadFn g_load = nullptr;
bool g_ok = false;

// The raw head of a DynArray whose element type is known only by its size.
struct ArrayHead {
  std::uint8_t *entries;
  std::uint32_t capacity;
  std::uint32_t size;
};

// One option closed: where its condition is, and what it was.
struct Closed {
  AnyHandle *slot = nullptr;
  AnyHandle original;
};
struct Held {
  std::uint64_t path = 0;
  Token token;
  bool closed = false;
  bool failed = false;
  std::vector<Closed> options;
};
std::vector<Held> g_held; // game thread
AnyHandle g_never;        // our "never" condition, made once
AnyHandle g_unwritten;    // our muted write, made once
std::mutex g_lock;        // g_closed: the quest hook asks from any thread
std::set<std::uint64_t> g_closed;
std::set<std::uint64_t> g_refusedShops; // vendor records whose conversation was refused
std::set<std::uint64_t> g_hostsShops;   // ...was last the host's to have (NoteHostsConversation)

AnyHandle &HandleAt(void *object, std::uint32_t offset) {
  return *reinterpret_cast<AnyHandle *>(static_cast<std::uint8_t *>(object) + offset);
}

// questFactsDBCondition { type = questVarComparison_ConditionType {
// factName "tandem_guest_never" } }: never true (a fact nobody sets, > 0).
AnyHandle MakeNever() {
  auto *condition =
      static_cast<RED4ext::ISerializable *>(g_layout.factsCondition->CreateInstance(true));
  auto *comparison =
      static_cast<RED4ext::ISerializable *>(g_layout.comparison->CreateInstance(true));
  if (!condition || !comparison)
    return {};
  AnyHandle out(condition);
  g_layout.comparison->GetProperty("factName")
      ->SetValue<RED4ext::CString>(comparison, RED4ext::CString("tandem_guest_never"));
  HandleAt(condition, g_layout.conditionType) = AnyHandle(comparison);
  return out;
}

// questSetVar_NodeType { factName "tandem_guest_unwritten", value 1,
// setExactValue }: a fact nobody reads, written in place of the story's.
AnyHandle MakeUnwritten() {
  if (!g_layout.setVar)
    return {};
  auto *type = static_cast<RED4ext::ISerializable *>(g_layout.setVar->CreateInstance(true));
  if (!type)
    return {};
  AnyHandle out(type);
  auto *fact = g_layout.setVar->GetProperty("factName");
  auto *value = g_layout.setVar->GetProperty("value");
  auto *exact = g_layout.setVar->GetProperty("setExactValue");
  if (!fact || !value || !exact)
    return {};
  fact->SetValue<RED4ext::CString>(type, RED4ext::CString("tandem_guest_unwritten"));
  value->SetValue<std::int32_t>(type, 1);
  exact->SetValue<bool>(type, true);
  return out;
}

// The scene's closed options set to never, all or none. Game thread.
bool Close(Held &held, RED4ext::CResource *resource) {
  const auto wanted = conversations::ClosedOptions(held.path);
  if (!resource || resource->GetType() != g_layout.scene)
    return false;
  auto *graph = HandleAt(resource, g_layout.sceneGraph).GetPtr();
  if (!graph || !graph->GetType()->IsA(g_layout.graph))
    return false;
  const auto &nodes = *reinterpret_cast<const ArrayHead *>(reinterpret_cast<std::uint8_t *>(graph) +
                                                           g_layout.graphNodes);
  std::vector<std::pair<AnyHandle *, AnyHandle *>> slots; // where, what goes there
  for (const auto &option : wanted) {
    const bool gate = option.index == conversations::kGate;
    const bool mute = option.index == conversations::kMute;
    auto *kind = gate || mute ? g_layout.questNode : g_layout.choice;
    auto *value = mute ? &g_unwritten : &g_never;
    AnyHandle *slot = nullptr;
    for (std::uint32_t i = 0; kind && i < nodes.size && !slot; ++i) {
      auto *node = reinterpret_cast<AnyHandle *>(nodes.entries)[i].GetPtr();
      if (!node || !node->GetType()->IsA(kind))
        continue;
      std::uint32_t id = 0;
      std::memcpy(&id, reinterpret_cast<std::uint8_t *>(node) + g_layout.nodeId, sizeof id);
      if (id != option.node)
        continue;
      if (gate || mute) {
        // Its quest node: a pause's or a condition's condition is the slot,
        // a fact node's type a muted write's.
        auto *embedded = HandleAt(node, g_layout.embedded).GetPtr();
        auto *type = embedded ? embedded->GetType() : nullptr;
        if (!type)
          break;
        if (gate && g_layout.pause && type->IsA(g_layout.pause))
          slot = &HandleAt(embedded, g_layout.pauseCondition);
        else if (gate && g_layout.condition && type->IsA(g_layout.condition))
          slot = &HandleAt(embedded, g_layout.conditionCondition);
        else if (mute && *value && g_layout.factsNode && type->IsA(g_layout.factsNode))
          slot = &HandleAt(embedded, g_layout.factsType);
        break;
      }
      const auto &options = *reinterpret_cast<const ArrayHead *>(
          reinterpret_cast<std::uint8_t *>(node) + g_layout.options);
      if (option.index < options.size)
        slot = reinterpret_cast<AnyHandle *>(options.entries + option.index * g_layout.optionSize +
                                             g_layout.optionCondition);
    }
    if (!slot) {
      if (gate)
        log::Warn("conversations: {:#x}: node {} is no pause or condition node here{}: not "
                  "closed (it stays refused on our V, as a quest's)",
                  held.path, option.node,
                  g_layout.questNode && (g_layout.pause || g_layout.condition)
                      ? ""
                      : " (its classes not found)");
      else if (mute)
        log::Warn("conversations: {:#x}: node {} is no fact node here{}: not muted (it stays "
                  "refused on our V, as a quest's)",
                  held.path, option.node,
                  g_layout.questNode && g_layout.factsNode && g_unwritten
                      ? ""
                      : " (its classes not found)");
      else
        log::Warn("conversations: {:#x}: choice node {} has no option {}: not closed (it stays "
                  "refused on our V, as a quest's)",
                  held.path, option.node, option.index);
      return false;
    }
    slots.emplace_back(slot, value);
  }
  for (auto [slot, value] : slots) {
    held.options.push_back({slot, *slot});
    *slot = *value;
  }
  return true;
}

const char *NameOf(std::uint64_t path) {
  const auto *scene = conversations::Find(path);
  return scene ? scene->name.data() : "?";
}
} // namespace

bool CheckConversations() {
  auto *rtti = RED4ext::CRTTISystem::Get();
  const auto offset = [](RED4ext::CClass *type, const char *name) -> std::uint32_t {
    const auto *property = type ? type->GetProperty(name) : nullptr;
    return property ? property->valueOffset : 0;
  };
  Layout l;
  l.scene = rtti->GetClass("scnSceneResource");
  l.graph = rtti->GetClass("scnSceneGraph");
  l.choice = rtti->GetClass("scnChoiceNode");
  l.factsCondition = rtti->GetClass("questFactsDBCondition");
  l.comparison = rtti->GetClass("questVarComparison_ConditionType");
  auto *node = rtti->GetClass("scnSceneGraphNode");
  auto *option = rtti->GetClass("scnChoiceNodeOption");
  l.sceneGraph = offset(l.scene, "sceneGraph");
  l.graphNodes = offset(l.graph, "graph");
  l.nodeId = offset(node, "nodeId");
  l.options = offset(l.choice, "options");
  l.optionSize = option ? option->GetSize() : 0;
  l.optionCondition = offset(option, "questCondition");
  l.conditionType = offset(l.factsCondition, "type");
  l.questNode = rtti->GetClass("scnQuestNode");
  l.pause = rtti->GetClass("questPauseConditionNodeDefinition");
  l.condition = rtti->GetClass("questConditionNodeDefinition");
  l.factsNode = rtti->GetClass("questFactsDBManagerNodeDefinition");
  l.setVar = rtti->GetClass("questSetVar_NodeType");
  l.embedded = offset(l.questNode, "questNode");
  l.pauseCondition = offset(l.pause, "condition");
  l.conditionCondition = offset(l.condition, "condition");
  l.factsType = offset(l.factsNode, "type");
  if (!l.pauseCondition)
    l.pause = nullptr;
  if (!l.conditionCondition)
    l.condition = nullptr;
  if (!l.factsType || !l.setVar)
    l.factsNode = nullptr;
  if (!l.embedded)
    l.questNode = nullptr; // no gate closed, no write muted: those scenes stay refused
  const bool layout = l.scene && l.graph && l.choice && l.factsCondition && l.comparison &&
                      l.sceneGraph && l.graphNodes && l.nodeId && l.options && l.optionCondition &&
                      l.optionSize >= l.optionCondition + 16 && l.conditionType &&
                      offset(l.comparison, "factName");
  g_load = Find<LoadFn>(kFeature, "the resource loader's load request", kLoad);
  const bool loader = FindAddress(kFeature, "the resource loader (SDK)", kLoaderInstance) != 0;
  if (!layout) {
    FeatureOff(kFeature, "scnSceneResource, scnSceneGraph, scnChoiceNode(Option), "
                         "questFactsDBCondition or questVarComparison_ConditionType differ from "
                         "2.50: a side character's conversation with a quest option is refused "
                         "whole on a guest");
    return false;
  }
  if (!g_load || !loader)
    return false;
  g_layout = l;
  g_ok = true;
  FeatureOn(kFeature);
  log::Info("conversations: options +{:#x} ({:#x} each, condition +{:#x}); {} mixed scenes",
            l.options, l.optionSize, l.optionCondition, [] {
              int mixed = 0;
              for (const auto &scene : conversations::Scenes())
                mixed += scene.kind == conversations::Kind::Mixed;
              return mixed;
            }());
  return true;
}

int KeepConversations() {
  if (!QuestFrozen()) {
    std::lock_guard _(g_lock);
    g_refusedShops.clear();
    g_hostsShops.clear();
  }
  if (!g_ok)
    return -1;
  if (!QuestFrozen()) {
    ReopenConversations();
    return 0;
  }
  if (!g_unwritten)
    g_unwritten = MakeUnwritten(); // none: a scene with a muted write stays refused
  if (!g_never) {
    g_never = MakeNever();
    if (!g_never) {
      FeatureOff(kFeature, "the never condition could not be made");
      g_ok = false;
      return -1;
    }
  }
  if (g_held.empty())
    for (const auto &scene : conversations::Scenes())
      if (scene.kind == conversations::Kind::Mixed)
        g_held.push_back({.path = scene.path});
  auto *loader = RED4ext::ResourceLoader::Get();
  if (!loader)
    return 0;
  int closed = 0;
  for (auto &held : g_held) {
    if (held.closed || held.failed) {
      closed += held.closed;
      continue;
    }
    if (!held.token) {
      RED4ext::ResourceRequest request;
      request.path = RED4ext::ResourcePath(held.path);
      g_load(loader, held.token, request);
    }
    if (!held.token || held.token->IsFailed()) {
      held.failed = true;
      log::Warn("conversations: {:#x} ({}) did not load: it stays refused on our V", held.path,
                NameOf(held.path));
      continue;
    }
    if (!held.token->IsLoaded())
      continue; // asked again next time
    if (!Close(held, held.token->resource.GetPtr())) {
      held.failed = true;
      held.token = {};
      log::Warn("conversations: {:#x} ({}) is not laid out as read offline: it stays refused on "
                "our V",
                held.path, NameOf(held.path));
      continue;
    }
    held.closed = true;
    ++closed;
    {
      std::lock_guard _(g_lock);
      g_closed.insert(held.path);
    }
    log::Info("conversations: {:#x} ({}): {} quest option(s) closed to our V, the rest runs",
              held.path, NameOf(held.path), held.options.size());
  }
  return closed;
}

void ReopenConversations() {
  if (g_held.empty())
    return;
  {
    std::lock_guard _(g_lock);
    g_closed.clear();
  }
  std::size_t given = 0;
  for (auto &held : g_held) {
    for (auto &option : held.options) {
      *option.slot = option.original;
      ++given;
    }
    held.options.clear();
    held.token = {};
  }
  g_held.clear();
  log::Info("conversations: {} quest option(s) given back, the scenes let go", given);
}

void NoteRefusedConversation(std::uint64_t scene) {
  if (const auto vendor = conversations::VendorOf(scene)) {
    std::lock_guard _(g_lock);
    g_refusedShops.insert(vendor);
  }
}

void NoteHostsConversation(std::uint64_t scene, bool hosts) {
  if (const auto vendor = conversations::VendorOf(scene)) {
    std::lock_guard _(g_lock);
    if (hosts)
      g_hostsShops.insert(vendor);
    else
      g_hostsShops.erase(vendor);
  }
}

bool ShopTalkWithheld(std::uint64_t record) {
  std::lock_guard _(g_lock);
  const auto vendor = conversations::RecordOf(record);
  return g_refusedShops.contains(vendor) || g_hostsShops.contains(vendor);
}

bool ShopTalkRefused(std::uint64_t record) {
  std::lock_guard _(g_lock);
  return g_refusedShops.contains(conversations::RecordOf(record));
}

bool ConversationClosed(std::uint64_t scene) {
  std::lock_guard _(g_lock);
  return g_closed.contains(scene);
}

std::string ConversationsReport() {
  std::size_t closed = 0, failed = 0, waiting = 0;
  for (const auto &held : g_held)
    (held.closed ? closed : held.failed ? failed : waiting) += 1;
  return std::format("conversations: {} mixed scene(s) with their quest options closed, {} "
                     "refused whole, {} loading{}",
                     closed, failed, waiting, g_ok ? "" : " (feature off)");
}
} // namespace tandem::plugin::engine
