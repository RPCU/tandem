// A side character's conversation with a frozen guest's V, classed from its
// own scene and the journal (conversations.hpp; core tandem/conversations.hpp;
// research docs/research/engine/story.md §13.249, §13.250).
//
// Layouts by RTTI name (2.50's dump): scnSceneResource.sceneGraph
// (Handle<scnSceneGraph>), .entryPoints (DynArray<scnEntryPoint>, its
// nodeId); scnSceneGraph.graph (DynArray<Handle<scnSceneGraphNode>>);
// scnSceneGraphNode.nodeId (scnNodeId, its u32 id first), .outputSockets
// (DynArray<scnOutputSocket>: stamp {name, ordinal: u16}, destinations
// DynArray<scnInputSocketId> with their nodeId); scnChoiceNode.options
// (DynArray<scnChoiceNodeOption>, 0xA8 each), scnChoiceNodeOption
// .questCondition (Handle<questIBaseCondition>, +0x28); scnQuestNode
// .questNode (Handle<questNodeDefinition>); the quest nodes' `type`
// (questSetVar_NodeType factName, value, setExactValue; questIJournal_NodeType
// path -> gameJournalPath realPath, className); the journal's entries
// (gameJournalEntry.id, gameJournalContainerEntry.entries,
// gameJournalQuest.type). The scene is loaded by path as scenes.cpp does
// (ResourceLoader IssueLoadingRequestByPath, 1250309504); a mixed one's token
// is held until the freeze ends, so the options closed stay closed in the
// resource the scene system plays. Game thread for every read and write; the
// quest hook only asks ConversationOf.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../log.hpp"
#include "access.hpp"
#include "conversations.hpp"
#include "quests.hpp"

#include <RED4ext/CString.hpp>
#include <RED4ext/Handle.hpp>
#include <RED4ext/RTTISystem.hpp>
#include <RED4ext/ResourceLoader.hpp>
#include <RED4ext/ResourcePath.hpp>
#include <RED4ext/Scripting/Natives/CResource.hpp>

#include <algorithm>
#include <cstring>
#include <format>
#include <iterator>
#include <map>
#include <mutex>
#include <set>
#include <string>
#include <vector>

namespace tandem::plugin::engine {
namespace {
constexpr auto kFeature = feature::kConversationOptions;
constexpr std::uint32_t kLoadByPath = 1250309504; // ResourceLoader_IssueLoadingRequestByPath
constexpr std::size_t kMaxNodes = 20000, kMaxDepth = 32;
using Token = RED4ext::SharedPtr<RED4ext::ResourceToken<>>;
using LoadFn = std::uintptr_t (*)(RED4ext::ResourceLoader *, Token &, RED4ext::ResourcePath);
using AnyHandle = RED4ext::Handle<RED4ext::ISerializable>;
using RED4ext::CClass;

struct Layout {
  CClass *scene = nullptr, *graph = nullptr, *node = nullptr, *choice = nullptr, *quest = nullptr;
  CClass *factsCondition = nullptr, *comparison = nullptr;
  CClass *factsNode = nullptr, *setVar = nullptr, *journalNode = nullptr, *journalType = nullptr;
  CClass *journalPath = nullptr, *phoneNode = nullptr, *contact = nullptr, *itemNode = nullptr;
  CClass *itemChange = nullptr, *mappinNode = nullptr, *rewardNode = nullptr;
  CClass *entry = nullptr, *container = nullptr, *journalQuest = nullptr;
  std::uint32_t sceneGraph = 0, entryPoints = 0, entrySize = 0, entryNode = 0;
  std::uint32_t graphNodes = 0, nodeId = 0, outputs = 0, outputSize = 0, stamp = 0;
  std::uint32_t destinations = 0, destinationSize = 0, destinationNode = 0;
  std::uint32_t options = 0, optionSize = 0, optionCondition = 0, conditionType = 0;
  std::uint32_t questNode = 0, factsType = 0, factName = 0, factValue = 0, factExact = 0;
  std::uint32_t journalTypeOf = 0, journalPathOf = 0, realPath = 0, className = 0;
  std::uint32_t phoneType = 0, itemType = 0;
  std::uint32_t entryId = 0, entries = 0, questType = 0, questTypeSize = 0;
};
Layout g_layout;
LoadFn g_load = nullptr;
bool g_ok = false;
std::uint64_t g_pinClass = 0; // CName gameJournalPointOfInterestMappin

// The raw head of a DynArray whose element type is known only by its size.
struct ArrayHead {
  std::uint8_t *entries;
  std::uint32_t capacity;
  std::uint32_t size;
};
const ArrayHead &ArrayAt(const void *object, std::uint32_t offset) {
  return *reinterpret_cast<const ArrayHead *>(static_cast<const std::uint8_t *>(object) + offset);
}
AnyHandle &HandleAt(void *object, std::uint32_t offset) {
  return *reinterpret_cast<AnyHandle *>(static_cast<std::uint8_t *>(object) + offset);
}
RED4ext::ISerializable *PtrAt(void *object, std::uint32_t offset) {
  return object ? HandleAt(object, offset).GetPtr() : nullptr;
}
template <class T> T ValueAt(const void *object, std::uint32_t offset) {
  T value{};
  std::memcpy(&value, static_cast<const std::uint8_t *>(object) + offset, sizeof value);
  return value;
}
std::string StringAt(const void *object, std::uint32_t offset) {
  const auto *text =
      reinterpret_cast<const RED4ext::CString *>(static_cast<const std::uint8_t *>(object) + offset)
          ->c_str();
  return text ? text : "";
}
bool Is(RED4ext::ISerializable *object, CClass *type) {
  return object && type && object->GetType()->IsA(type);
}

// One option closed: where its condition is, and what it was.
struct Closed {
  AnyHandle *slot = nullptr;
  AnyHandle original;
};
// A scene being read or held.
struct Held {
  std::uint64_t path = 0;
  Token token;
  std::vector<Closed> options;
};
std::vector<Held> g_held; // game thread
AnyHandle g_never;        // our "never" condition, made once
conversations::Journal g_journal;
std::set<void *> g_roots; // game thread

std::mutex g_lock; // the quest hook asks from any thread
struct Known {
  conversations::Kind kind{};
  bool closed{};
};
std::map<std::uint64_t, Known> g_known; // verdicts, kept for the game's life
std::map<std::uint64_t, bool> g_wanted; // asked by the hook (true: a load failed)
std::map<std::uint64_t, std::vector<conversations::Option>> g_closedOf; // mixed: closed options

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

// What a scene's quest node writes of the story (core conversations::Writes).
bool QuestWrites(RED4ext::ISerializable *node) {
  const auto &l = g_layout;
  using Q = conversations::QuestNode;
  if (Is(node, l.factsNode)) {
    auto *type = PtrAt(node, l.factsType);
    if (!Is(type, l.setVar))
      return false;
    return conversations::Writes(Q::Fact,
                                 g_journal.StoryFactSet(StringAt(type, l.factName),
                                                        ValueAt<bool>(type, l.factExact),
                                                        ValueAt<std::int32_t>(type, l.factValue)),
                                 false, false);
  }
  if (Is(node, l.journalNode)) {
    auto *type = PtrAt(node, l.journalTypeOf);
    auto *path = Is(type, l.journalType) ? PtrAt(type, l.journalPathOf) : nullptr;
    if (!Is(path, l.journalPath))
      return true; // unread: the story's
    return conversations::Writes(Q::Journal, false,
                                 g_journal.QuestTypeOf(StringAt(path, l.realPath)) >= 0,
                                 ValueAt<std::uint64_t>(path, l.className) == g_pinClass);
  }
  if (Is(node, l.phoneNode))
    return conversations::Writes(Is(PtrAt(node, l.phoneType), l.contact) ? Q::Contact : Q::Call,
                                 false, false, false);
  if (Is(node, l.itemNode))
    return conversations::Writes(
        Is(PtrAt(node, l.itemType), l.itemChange) ? Q::ItemChange : Q::Item, false, false, false);
  if (Is(node, l.mappinNode))
    return conversations::Writes(Q::Mappin, false, false, false);
  if (Is(node, l.rewardNode))
    return conversations::Writes(Q::Reward, false, false, false);
  return false;
}

// The scene's graph as core reads it (false: not a scene, or unreadable).
bool ReadGraph(RED4ext::CResource *resource, conversations::Graph &out) {
  const auto &l = g_layout;
  if (!resource || resource->GetType() != l.scene)
    return false;
  auto *graph = PtrAt(resource, l.sceneGraph);
  if (!Is(graph, l.graph))
    return false;
  const auto &entries = ArrayAt(resource, l.entryPoints);
  for (std::uint32_t i = 0; i < entries.size; ++i)
    out.entries.push_back(ValueAt<std::uint32_t>(entries.entries + i * l.entrySize, l.entryNode));
  const auto &nodes = ArrayAt(graph, l.graphNodes);
  if (nodes.size > kMaxNodes)
    return false;
  for (std::uint32_t i = 0; i < nodes.size; ++i) {
    auto *node = reinterpret_cast<AnyHandle *>(nodes.entries)[i].GetPtr();
    if (!Is(node, l.node))
      continue;
    conversations::Node read{.id = ValueAt<std::uint32_t>(node, l.nodeId)};
    if (Is(node, l.choice)) {
      read.choice = true;
      read.options = static_cast<std::uint16_t>(ArrayAt(node, l.options).size);
    } else if (Is(node, l.quest)) {
      read.writes = QuestWrites(PtrAt(node, l.questNode));
    }
    const auto &sockets = ArrayAt(node, l.outputs);
    for (std::uint32_t s = 0; s < sockets.size; ++s) {
      const auto *socket = sockets.entries + s * l.outputSize;
      conversations::Socket out_{.name = ValueAt<std::uint16_t>(socket, l.stamp),
                                 .ordinal = ValueAt<std::uint16_t>(socket, l.stamp + 2)};
      const auto &to = ArrayAt(socket, l.destinations);
      for (std::uint32_t d = 0; d < to.size; ++d)
        out_.to.push_back(
            ValueAt<std::uint32_t>(to.entries + d * l.destinationSize, l.destinationNode));
      read.outputs.push_back(std::move(out_));
    }
    out.nodes.push_back(std::move(read));
  }
  return true;
}

// The scene's closed options set to never, all or none. Game thread.
bool Close(Held &held, RED4ext::CResource *resource,
           const std::vector<conversations::Option> &wanted) {
  auto *graph = PtrAt(resource, g_layout.sceneGraph);
  if (!Is(graph, g_layout.graph))
    return false;
  const auto &nodes = ArrayAt(graph, g_layout.graphNodes);
  std::vector<AnyHandle *> slots;
  for (const auto &option : wanted) {
    AnyHandle *slot = nullptr;
    for (std::uint32_t i = 0; i < nodes.size && !slot; ++i) {
      auto *node = reinterpret_cast<AnyHandle *>(nodes.entries)[i].GetPtr();
      if (!Is(node, g_layout.choice) ||
          ValueAt<std::uint32_t>(node, g_layout.nodeId) != option.node)
        continue;
      const auto &options = ArrayAt(node, g_layout.options);
      if (option.index < options.size)
        slot = reinterpret_cast<AnyHandle *>(options.entries + option.index * g_layout.optionSize +
                                             g_layout.optionCondition);
    }
    if (!slot)
      return false;
    slots.push_back(slot);
  }
  for (auto *slot : slots) {
    held.options.push_back({slot, *slot});
    *slot = g_never;
  }
  return true;
}

// Every quest under a journal entry, by its path (its ids from the root).
void Walk(RED4ext::ISerializable *entry, const std::string &prefix, std::size_t depth, int &added) {
  const auto &l = g_layout;
  if (!Is(entry, l.entry) || depth > kMaxDepth)
    return;
  const auto id = StringAt(entry, l.entryId);
  const auto path = prefix.empty() ? id : id.empty() ? prefix : prefix + "/" + id;
  if (Is(entry, l.journalQuest)) {
    std::int32_t type = 0;
    std::memcpy(&type, reinterpret_cast<const std::uint8_t *>(entry) + l.questType,
                l.questTypeSize);
    g_journal.Add(path, type);
    ++added;
  }
  if (!Is(entry, l.container))
    return;
  const auto &children = ArrayAt(entry, l.entries);
  for (std::uint32_t i = 0; i < children.size; ++i)
    Walk(reinterpret_cast<AnyHandle *>(children.entries)[i].GetPtr(), path, depth + 1, added);
}

void Release(Held &held) {
  for (auto &option : held.options)
    *option.slot = option.original;
  held.options.clear();
  held.token = {};
}
} // namespace

bool CheckConversations() {
  auto *rtti = RED4ext::CRTTISystem::Get();
  const auto offset = [](CClass *type, const char *name) -> std::uint32_t {
    const auto *property = type ? type->GetProperty(name) : nullptr;
    return property ? property->valueOffset : 0;
  };
  const auto has = [](CClass *type, const char *name) {
    return type && type->GetProperty(name) != nullptr;
  };
  const auto size = [&](const char *name) -> std::uint32_t {
    auto *type = rtti->GetClass(name);
    return type ? type->GetSize() : 0;
  };
  Layout l;
  l.scene = rtti->GetClass("scnSceneResource");
  l.graph = rtti->GetClass("scnSceneGraph");
  l.node = rtti->GetClass("scnSceneGraphNode");
  l.choice = rtti->GetClass("scnChoiceNode");
  l.quest = rtti->GetClass("scnQuestNode");
  l.factsCondition = rtti->GetClass("questFactsDBCondition");
  l.comparison = rtti->GetClass("questVarComparison_ConditionType");
  l.factsNode = rtti->GetClass("questFactsDBManagerNodeDefinition");
  l.setVar = rtti->GetClass("questSetVar_NodeType");
  l.journalNode = rtti->GetClass("questJournalNodeDefinition");
  l.journalType = rtti->GetClass("questIJournal_NodeType");
  l.journalPath = rtti->GetClass("gameJournalPath");
  l.phoneNode = rtti->GetClass("questPhoneManagerNodeDefinition");
  l.contact = rtti->GetClass("questAddRemoveContact_NodeType");
  l.itemNode = rtti->GetClass("questItemManagerNodeDefinition");
  l.itemChange = rtti->GetClass("questAddRemoveItem_NodeType");
  l.mappinNode = rtti->GetClass("questMappinManagerNodeDefinition");
  l.rewardNode = rtti->GetClass("questRewardManagerNodeDefinition");
  l.entry = rtti->GetClass("gameJournalEntry");
  l.container = rtti->GetClass("gameJournalContainerEntry");
  l.journalQuest = rtti->GetClass("gameJournalQuest");
  auto *entryPoint = rtti->GetClass("scnEntryPoint");
  auto *output = rtti->GetClass("scnOutputSocket");
  auto *input = rtti->GetClass("scnInputSocketId");
  auto *option = rtti->GetClass("scnChoiceNodeOption");
  l.sceneGraph = offset(l.scene, "sceneGraph");
  l.entryPoints = offset(l.scene, "entryPoints");
  l.entrySize = size("scnEntryPoint");
  l.entryNode = offset(entryPoint, "nodeId");
  l.graphNodes = offset(l.graph, "graph");
  l.nodeId = offset(l.node, "nodeId");
  l.outputs = offset(l.node, "outputSockets");
  l.outputSize = size("scnOutputSocket");
  l.stamp = offset(output, "stamp");
  l.destinations = offset(output, "destinations");
  l.destinationSize = size("scnInputSocketId");
  l.destinationNode = offset(input, "nodeId");
  l.options = offset(l.choice, "options");
  l.optionSize = option ? option->GetSize() : 0;
  l.optionCondition = offset(option, "questCondition");
  l.conditionType = offset(l.factsCondition, "type");
  l.questNode = offset(l.quest, "questNode");
  l.factsType = offset(l.factsNode, "type");
  l.factName = offset(l.setVar, "factName");
  l.factValue = offset(l.setVar, "value");
  l.factExact = offset(l.setVar, "setExactValue");
  l.journalTypeOf = offset(l.journalNode, "type");
  l.journalPathOf = offset(l.journalType, "path");
  l.realPath = offset(l.journalPath, "realPath");
  l.className = offset(l.journalPath, "className");
  l.phoneType = offset(l.phoneNode, "type");
  l.itemType = offset(l.itemNode, "type");
  l.entryId = offset(l.entry, "id");
  l.entries = offset(l.container, "entries");
  const auto *questType = l.journalQuest ? l.journalQuest->GetProperty("type") : nullptr;
  l.questType = questType ? questType->valueOffset : 0;
  l.questTypeSize = questType && questType->type ? questType->type->GetSize() : 0;
  // Every class and offset (0 only where 0 is the field's place: the
  // stamp first in its socket, an id first in its struct).
  const bool classes = l.scene && l.graph && l.node && l.choice && l.quest && l.factsCondition &&
                       l.comparison && l.factsNode && l.setVar && l.journalNode && l.journalType &&
                       l.journalPath && l.phoneNode && l.contact && l.itemNode && l.itemChange &&
                       l.mappinNode && l.rewardNode && l.entry && l.container && l.journalQuest &&
                       entryPoint && output && input && option;
  const bool layout = classes && l.sceneGraph && l.entryPoints && l.entrySize && l.graphNodes &&
                      l.nodeId && l.outputs && l.outputSize >= 4 && l.destinations &&
                      l.destinationSize && l.options && l.optionCondition &&
                      l.optionSize >= l.optionCondition + 16 && l.conditionType && l.questNode &&
                      l.factsType && l.factName && l.factValue && l.factExact && l.journalTypeOf &&
                      l.journalPathOf && l.realPath && l.className && l.phoneType && l.itemType &&
                      l.entryId && l.entries && l.questType && l.questTypeSize >= 1 &&
                      l.questTypeSize <= 4 && offset(l.comparison, "factName") &&
                      // The fields that may sit at 0: there, and the stamp
                      // two u16 (name, ordinal).
                      has(entryPoint, "nodeId") && has(input, "nodeId") && has(output, "stamp") &&
                      offset(rtti->GetClass("scnOutputSocketStamp"), "ordinal") == 2 &&
                      has(rtti->GetClass("scnOutputSocketStamp"), "name") &&
                      offset(rtti->GetClass("scnOutputSocketStamp"), "name") == 0 &&
                      offset(rtti->GetClass("scnNodeId"), "id") == 0;
  g_load = Find<LoadFn>(kFeature, "the resource loader's load by path", kLoadByPath);
  if (!layout) {
    FeatureOff(kFeature, "the scene graph, quest node or journal classes differ from 2.50: a side "
                         "character's conversation is refused whole on a guest");
    return false;
  }
  if (!g_load)
    return false;
  g_layout = l;
  g_pinClass = RED4ext::CName("gameJournalPointOfInterestMappin").hash;
  g_ok = true;
  FeatureOn(kFeature);
  log::Info("conversations: scenes classed from their graphs (options +{:#x}, {:#x} each, "
            "condition +{:#x})",
            l.options, l.optionSize, l.optionCondition);
  return true;
}

int AddJournalRoot(void *root) {
  if (!g_ok || !root)
    return -1;
  if (!g_roots.insert(root).second)
    return static_cast<int>(g_journal.Quests());
  int added = 0;
  Walk(static_cast<RED4ext::ISerializable *>(root), "", 0, added);
  log::Info("conversations: {} journal quests read from a journal root ({} in all)", added,
            g_journal.Quests());
  return static_cast<int>(g_journal.Quests());
}

int KeepConversations() {
  if (!g_ok)
    return -1;
  if (!QuestFrozen()) {
    ReopenConversations();
    return 0;
  }
  if (!g_never) {
    g_never = MakeNever();
    if (!g_never) {
      FeatureOff(kFeature, "the never condition could not be made");
      g_ok = false;
      return -1;
    }
  }
  // The journal first: a scene is classed by it.
  if (g_journal.Quests() == 0)
    return -2; // the scripts hand over the journal's roots (JournalRoot)
  std::vector<std::uint64_t> wanted;
  {
    std::lock_guard _(g_lock);
    for (const auto &[path, failed] : g_wanted)
      if (!failed)
        wanted.push_back(path);
    for (const auto &[path, known] : g_known)
      if (known.kind == conversations::Kind::Mixed && !known.closed)
        wanted.push_back(path); // a later freeze: closed again
  }
  auto *loader = RED4ext::ResourceLoader::Get();
  if (!loader)
    return 0;
  for (const auto path : wanted) {
    auto it = std::ranges::find(g_held, path, &Held::path);
    if (it == g_held.end()) {
      g_held.push_back({.path = path});
      it = std::prev(g_held.end());
      g_load(loader, it->token, RED4ext::ResourcePath(path));
    }
    if (!it->token || it->token->IsFailed()) {
      log::Warn("conversations: scene {:#x} did not load: refused on our V, as a quest's", path);
      std::lock_guard _(g_lock);
      g_wanted[path] = true;
      g_held.erase(it);
      continue;
    }
    if (!it->token->IsLoaded())
      continue; // asked again next time
    auto *resource = it->token->resource.GetPtr();
    conversations::Verdict verdict;
    bool known = false;
    {
      std::lock_guard _(g_lock);
      if (const auto found = g_known.find(path); found != g_known.end()) {
        known = true;
        verdict.kind = found->second.kind;
        verdict.closed = g_closedOf[path];
      }
    }
    if (!known) {
      conversations::Graph graph;
      if (!ReadGraph(resource, graph)) {
        log::Warn("conversations: scene {:#x} is not a scene as 2.50's: refused on our V", path);
        std::lock_guard _(g_lock);
        g_wanted[path] = true;
        g_held.erase(it);
        continue;
      }
      verdict = conversations::Classify(graph);
      log::Info("conversations: scene {:#x} is {} ({} nodes{})", path,
                conversations::Name(verdict.kind), graph.nodes.size(),
                verdict.kind == conversations::Kind::Mixed
                    ? std::format(", {} quest option(s) to close", verdict.closed.size())
                    : "");
    }
    bool closed = false;
    if (verdict.kind == conversations::Kind::Mixed) {
      closed = Close(*it, resource, verdict.closed);
      if (closed)
        log::Info("conversations: {:#x} (mixed): {} quest option(s) closed to our V, the rest "
                  "runs",
                  path, it->options.size());
      else
        log::Warn("conversations: {:#x}: an option to close is not in its scene: it stays "
                  "refused on our V, as a quest's",
                  path);
    }
    {
      std::lock_guard _(g_lock);
      g_known[path] = {verdict.kind, closed};
      g_closedOf[path] = verdict.closed;
      g_wanted.erase(path);
    }
    if (!closed)
      g_held.erase(it); // nothing to keep: the verdict is
  }
  std::lock_guard _(g_lock);
  return static_cast<int>(g_known.size());
}

void ReopenConversations() {
  std::size_t given = 0;
  for (auto &held : g_held) {
    given += held.options.size();
    Release(held);
  }
  const bool any = !g_held.empty();
  g_held.clear();
  {
    std::lock_guard _(g_lock);
    for (auto &[path, known] : g_known)
      known.closed = false;
    g_wanted.clear();
  }
  if (any)
    log::Info("conversations: {} quest option(s) given back, the scenes let go", given);
}

ConversationVerdict ConversationOf(std::uint64_t scene) {
  std::lock_guard _(g_lock);
  if (const auto it = g_known.find(scene); it != g_known.end())
    return {true, it->second.kind, it->second.closed};
  if (g_ok && scene)
    g_wanted.emplace(scene, false);
  return {};
}

std::string ConversationsReport() {
  std::lock_guard _(g_lock);
  std::size_t mixed = 0, closed = 0, quest = 0;
  for (const auto &[path, known] : g_known) {
    mixed += known.kind == conversations::Kind::Mixed;
    closed += known.closed;
    quest += known.kind == conversations::Kind::Quest;
  }
  return std::format("conversations: {} scene(s) classed ({} a quest's, {} mixed, {} with their "
                     "quest options closed), {} waiting, {} journal quests{}",
                     g_known.size(), quest, mixed, closed, g_wanted.size(), g_journal.Quests(),
                     g_ok ? "" : " (feature off)");
}
} // namespace tandem::plugin::engine
