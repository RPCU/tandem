// The guest's quest freeze: a hook on QuestPhaseInstance::ExecuteNode
// (docs/research/engine-knowledge.md §13.15, read offline on the 2.50 exe;
// re-read offline on the 2.51 exe, §13.256: the same but for the addresses,
// 2.51's here, 2.50's in brackets).
//
//   ExecuteNode(phase, node, context, inputSocket, outputSockets) -> u8
//     hash 3227858325 (0x142c75160, the body, no jump stub [0x1402b3aa0]).
//     Its only direct caller (0x142c753e0, hash 630663353 [0x1402b393c])
//     runs one queued node of the graph pass's work list (0x142c74f50, hash
//     855850164 [0x140352984]); ExecuteGraph (779107884 on 2.50: push the
//     phase on the context's stack, run the list, pop) is gone from 2.51's
//     list, inlined into its callers:
//       0  the node finished; an output node (questOutputNodeDefinition)
//          ends the graph pass with its socket, other nodes queue their
//          output sockets;
//       2  the node finished: its output sockets are queued;
//       1, 3  nothing is queued: the signal stops at this node and the pass
//          goes on with the other queued nodes. ExecuteNode itself returns
//          1 for a node its phase has disabled (questDisableableNode in the
//          phase's sorted u16 set at +0xC8, size +0xD4) and when the node's
//          pre-check vfunc +0x150 says so: the engine's own "do nothing
//          here".
//   So refusing a node = returning 1 without running it. The signal is not
//   kept anywhere by the engine: tandem keeps it (phase node path, node id,
//   input socket) and gives it back at the end of the freeze through the
//   root phase's ExecutePath (vfunc +0x120, Codeware's
//   QuestPhaseExecutor::ExecutePath and OpenWorldSystem, MIT), which runs
//   that node of that phase as if the signal had just arrived.
//
// Layouts (measured on 2.51, the same as 2.50's; RTTI sizes checked before
// the first use; Codeware src/Red/QuestsSystem.hpp for the offsets):
//   questPhaseInstance (0x110): +0x30 Handle<questQuestPhaseResource>,
//     +0x70 NodePath (DynArray<u16>), +0x80 NodePathHash (u32)
//   CResource (0x40): +0x30 ResourcePath (u64; 2.51 dropped the property's
//     description, its GetPath, vtable slot 24, still reads +0x30)
//   questNodeDefinition (0x48): +0x40 id (u16)
//   QuestContext (0x340): +0xF8 phaseStack (DynArray<questPhaseInstance*>)
//   QuestNodeSocket: +0x00 name (CName)
//   questQuestsSystem (0x300): +0x60 SharedSpinLock, +0x68 Handle<root phase>
//
// Which phases freeze: every phase but the root and the open-world ones
// (Codeware's list, src/App/Quest/QuestPhaseRegistry.cpp:12-20, Dogtown's
// twins of it, V's homes' interactions: the exception file's `phase … world`
// lines, dist/exceptions.txt), and any phase under an
// open-world one
// (by node path prefix, as Codeware's IsRelatedQuestNodePath). A phase is
// recognised as open-world from its own resource or from an ancestor in
// the context's phase stack (ExecuteGraph pushes each phase it runs). The
// fixers' gigs (the street stories: its `phase … gig` lines) run apart from
// the host. A router (a story
// phase whose graph, read as it is met, only gates the open world: core's
// story::Router) runs its own nodes; each phase it starts is classed by
// itself. The side
// characters' phase (kCharacters) runs too, but for its nodes that write the
// story and the conversations with our V that are a quest's
// (story::RunsFrozen; core tandem/conversations.hpp): its spawn sets put a
// guest's own Viktor at his clinic (research story.md §13.245), whose
// repeatable talk (his ripperdoc's shop) starts for our V where our world
// leads, his quest options closed (engine/conversations.cpp, §13.249).
//
// The hook may run on a job thread: it only reads engine memory (guarded)
// and touches its own state under a mutex, and logs after releasing it.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../degradations.hpp"
#include "../log.hpp"
#include "../observer.hpp"
#include "../regions.hpp"
#include "access.hpp"
#include "conversations.hpp"
#include "quests.hpp"
#include "scenelook.hpp"
#include "scenes.hpp"
#include "storychoices.hpp"
#include "tandem/conversations.hpp"
#include "tandem/elsewhere.hpp"
#include "tandem/openworld.hpp"
#include "tandem/owncontent.hpp"
#include "tandem/story.hpp"

#include <RED4ext/DynArray.hpp>
#include <RED4ext/GameEngine.hpp>
#include <RED4ext/RTTISystem.hpp>
#include <RED4ext/ResourcePath.hpp>
#include <RED4ext/SharedSpinLock.hpp>

#include <windows.h>

#include <algorithm>
#include <array>
#include <atomic>
#include <chrono>
#include <cstring>
#include <format>
#include <map>
#include <mutex>
#include <optional>
#include <set>
#include <string>
#include <string_view>
#include <tuple>
#include <utility>
#include <vector>

namespace tandem::plugin::engine {
namespace {
constexpr std::uint32_t kExecuteNode = 3227858325;
constexpr std::uint32_t kCreateContext = 3144298192;
// Its teardown (0x142c42cc0 on 2.51): every one of the engine's 15 callers of
// CreateContext calls it on that context when done (the same 15 functions,
// the same count each). It frees the phase stack CreateContext itself grows
// to 16 (+0xF8, red::DynamicBuffer::ResizeBuffer at 0x142c47604) and the
// arrays and maps the run filled (+0xE0, +0xC0, +0x80, +0x30). Without it each
// signal given back leaked them (research story.md §13.390).
constexpr std::uint32_t kDestroyContext = 3669494853;
// A phase's node instance by node id (0x142c74790 on 2.51: its map at
// +0x98, null when none), the lookup a latent node's finish makes on the
// context's top phase (0x142d30ef0, its vfunc +0x68 from the context's
// +0x110, reads the instance's +0x28 unchecked). The context's back pointer
// (+0x330, to itself) holds that phase stack (research story.md §13.438).
constexpr std::uint32_t kNodeInstance = 607920519;
constexpr std::size_t kContextBack = 0x330;
// The node whose finish signal reads its instance unchecked: a spawn
// manager's input (0x142bd1780) on socket `Nothing` (FNV-1a 64 of the name)
// finishes it without looking first; every other latent node finishing
// through 0x142b7f060 looks its instance up first (its context's +0x80):
// read on 2.51 (research story.md §13.438).
constexpr const char *kFinishUnchecked = "questSpawnManagerNodeDefinition";
constexpr std::uint64_t kNothingSocket = 0x41d0639ac24cbb6aull;

constexpr std::size_t kPhaseSize = 0x110, kPhaseResource = 0x30, kPhasePath = 0x70;
// A phase's children (DynArray<Handle<questPhaseInstance>>, 16 bytes an
// entry, its size at +0x94): the phases it started, each node path its own
// and one node id more. Measured on 2.51: 0x142c42bc1 walks the root's
// (+0x88, +0x94, entries shifted by 4); the constructor 0x142c6eb30 clears
// the DynArray at +0x88 (Codeware's children). Checked at startup (those
// two instructions' bytes, CheckPhaseTree: feature `quest phase tree`) and
// as read: a child whose path is not its parent's and one id turns the
// feature off (research story.md §13.422).
constexpr std::size_t kPhaseChildren = 0x88, kHandleSize = 16;
constexpr std::size_t kMaxRunning = 8192;
// 0x142c42ae0 (its +0xEA: `mov r14, [r13+0x68]; mov rbx, [r14+0x88];
// mov ebp, [r14+0x94]; mov edi, ebp; shl rdi, 4`) and the phase's
// constructor 0x142c6eb30 (its +0x64: `mov [rcx+0x90], rdx;
// mov [rcx+0x88], rax`), by address-library hash, measured on 2.51.
constexpr std::uint32_t kRootChildrenWalk = 2945717782;
constexpr std::size_t kRootChildrenAt = 0xEA;
constexpr std::array<std::uint8_t, 24> kRootChildren{
    0x4D, 0x8B, 0x75, 0x68, 0x49, 0x8B, 0x9E, 0x88, 0x00, 0x00, 0x00, 0x41,
    0x8B, 0xAE, 0x94, 0x00, 0x00, 0x00, 0x8B, 0xFD, 0x48, 0xC1, 0xE7, 0x04};
constexpr std::uint32_t kPhaseConstructor = 2942765777;
constexpr std::size_t kPhaseChildrenAt = 0x64;
constexpr std::array<std::uint8_t, 14> kPhaseChildrenInit{0x48, 0x89, 0x91, 0x90, 0x00, 0x00, 0x00,
                                                          0x48, 0x89, 0x81, 0x88, 0x00, 0x00, 0x00};
constexpr std::size_t kResourceSize = 0x40, kResourcePath = 0x30;
constexpr std::size_t kNodeSize = 0x48, kNodeId = 0x40;
constexpr std::size_t kContextSize = 0x340, kContextStack = 0xF8;
constexpr std::size_t kSystemSize = 0x300, kSystemLock = 0x60, kSystemRoot = 0x68;
constexpr std::size_t kExecutePathSlot = 0x120 / 8;
// The function in that slot, by address-library hash, measured on 2.51: the
// root phase is a questRootInstance (its vtable 0x1448d9de8 holds 0x142c36a40
// there), a plain questPhaseInstance (0x1448e1018) holds 0x142c70eb0 (2.50:
// 0x143699f88 holding 0x140bea3d0, 0x14308a948 holding 0x140bea4c4). The
// hashes name the bodies (no jump stub) and the slots hold the same
// addresses. A root whose slot holds neither is not called.
constexpr std::uint32_t kRootExecutePath = 2987275044;
constexpr std::uint32_t kPhaseExecutePath = 3749393265;
// The context is not an RTTI class: its 0x340 bytes (Codeware's
// QuestContext; 2.51's CreateContext, 0x142c474b0, builds it inline where
// 2.50's called its constructor, the same fields, its last store the back
// pointer at +0x330) are followed by this many of ours, which the engine's
// CreateContext must leave untouched. A larger context is caught there
// instead of overrunning the stack, and turns the freeze off.
constexpr std::size_t kContextGuard = 0x200;
constexpr std::byte kGuardByte{0xA5};
constexpr std::uint32_t kMaxPath = 64, kMaxStack = 32;
constexpr std::size_t kMaxHeld = 4096;
constexpr std::uint8_t kRefused = 1; // the engine's own "nothing here" (see above)

// The open world's phases (they always run), the open-world activities'
// (whose world plays them where we stand is the group's leader's: ours
// apart or leading, the host's while grouped with it, when ours wait as our
// gigs do, and their held signals are given back when we are apart) and V's
// homes, Night City's and Dogtown's alike: core's lists
// (the exception file's `phase` lines; docs/architecture/story.md,
// "Open-world activities").

// The side characters where they live (Viktor, Misty, Judy, Kerry, the
// named vendors…): one subphase each, which activates the character's spawn
// set as V comes near and starts its default dialogue nearer still
// (research story.md §13.240, §13.245). A frozen guest runs them as its own
// surroundings, but for the nodes that write the story (kStoryWriters) and
// the conversations with its V that are a quest's (kConversations, by the
// scene they play: core conversations::KindOf).
constexpr const char *kCharacters[] = {
    R"(base\quest\default_dialogs.questphase)",
};
// Those nodes (by RTTI class): a journal entry, a phone contact or call, a
// map pin. Held as the story's are.
constexpr const char *kStoryWriters[] = {
    "questJournalNodeDefinition",
    "questPhoneManagerNodeDefinition",
    "questMappinManagerNodeDefinition",
};
// And the scenes they play with V (61, started by 71 scene nodes, in
// 2.50's file: each character's
// default dialogue with its greeting and talk choices, its holocall, a
// romance's interactions, a named vendor's; research story.md §13.247,
// §13.249): one that is a quest's (or mixed, its quest options not closed
// here) is refused and dropped, never given back (story::HeldFrozen); a
// repeatable one starts where our world leads. A talk choice is the scene's
// own node, out of the hook's reach (§13.240): the scene's start, and its
// options' conditions (engine/conversations.cpp), are the places to stop it.
constexpr const char *kConversations[] = {
    "questSceneNodeDefinition",
};
// Their gates: what starts a character's spawn and conversation as V comes
// near (a distance, time or fact condition, research story.md §13.245,
// §13.247). One already waiting, woken while our V is on its way, waits on
// (elsewhere::Gates): the engine wakes it again each frame, and starts the
// conversation itself once our V has landed.
constexpr const char *kCharacterGate = "questPauseConditionNodeDefinition";
// A phase node: of a story phase, it is the phase it starts when that one is
// listed (story::StartedPhase). ep1_open_world, in no list, starts Dogtown's
// community and gate behind Dogtown's unfreezing trigger
// (`unfreezingTriggerNodeRef`; research story.md §13.168): entering Dogtown,
// the freeze refused about 3 of its nodes a frame (13,635 repeats in 72 s,
// openworld-dogtown 2026-12-06) and neither started on a guest. Of a router
// (story::Router by its graph: ep1_open_world), every gating node runs but
// its phase nodes starting a phase resource, each that phase's (RouterNode):
// its pauses on ep1_active and ep1_side_content, refused, kept the rest of
// Dogtown's open world from starting on a guest whose own was shut.
constexpr const char *kPhaseNode = "questPhaseNodeDefinition";

using ExecuteNodeFn = std::uint8_t (*)(void *phase, void *node, void *context, const void *socket,
                                       void *outputs);
using CreateContextFn = void *(*)(void *system, void *context, std::int32_t, std::int8_t,
                                  std::int32_t, std::int32_t);
using DestroyContextFn = void (*)(void *context);
using NodeInstanceFn = void *(*)(void *phase, std::uint32_t node);
using ExecutePathFn = std::uint8_t (*)(void *phase, void *context,
                                       const RED4ext::DynArray<std::uint16_t> *path,
                                       std::uint16_t node, std::uint64_t socket, void *outputs);

ExecuteNodeFn g_original = nullptr;
void *g_target = nullptr;
// CheckQuests: the context's constructor and the two functions the root
// phase's slot may hold (0: not in this game).
CreateContextFn g_createContext = nullptr;
DestroyContextFn g_destroyContext = nullptr;
NodeInstanceFn g_nodeInstance = nullptr;
RED4ext::CClass *g_finishUnchecked = nullptr; // kFinishUnchecked, by RTTI
RED4ext::CClass *g_characterGate = nullptr;   // kCharacterGate, by RTTI
// Wakes of the side characters' gates refused while our V was on its way:
// since the last line (the game thread logs it) and in all.
std::atomic<std::uint64_t> g_gateWaits{0}, g_gateWaitsAll{0};
std::uintptr_t g_rootExecutePath = 0, g_phaseExecutePath = 0;
std::atomic_bool g_replayOk{false};
std::atomic_bool g_active{false};
bool g_freezeAllowed = false; // tandem.ini quest_freeze = on (set at load)
std::atomic_bool g_layoutChecked{false}, g_layoutOk{false};
thread_local bool t_replaying = false;
// The held signal being given back on this thread (Replay): its node, met
// first in the run, is given back only to the instance it was held on
// (story::GiveBackStill).
struct Held;
thread_local const Held *t_giving = nullptr;
// Held signals not given back: their node ran meanwhile, by the engine's
// own signal after the freeze's end (game thread).
std::uint64_t g_ranMeanwhile = 0;
// A node's instance not read, as held or as given back (GiveBack turns the
// freeze off: its signals are given back unchecked).
bool g_instanceUnread = false;
// Held signals given back, by what was read as each was held (debug: the
// read's top phase is the node's own when some have an instance).
std::uint64_t g_heldOnInstance = 0, g_heldOnNone = 0, g_heldUnread = 0;
// The host's world nodes and variants being set (PassWorldToggles), on this
// thread: the two node types, by RTTI, and how many ran.
thread_local bool t_worldToggles = false;
struct WorldToggleTypes {
  RED4ext::CClass *manager = nullptr, *show = nullptr, *variant = nullptr;
  std::uint32_t type = 0; // the manager node's `type` (Handle<questIWorldDataManagerNodeType>)
};
WorldToggleTypes g_toggleTypes; // set once, on the game thread, before the first pass
std::atomic<std::uint64_t> g_togglesPassed{0};
// kStoryWriters by RTTI, set once on the game thread (CheckQuests) before
// the freeze can start; all of them or the freeze is off.
std::array<RED4ext::CClass *, std::size(kStoryWriters)> g_storyWriters{};
std::array<RED4ext::CClass *, std::size(kConversations)> g_conversations{};
// kPhaseNode and its `phaseResource` (raRef: a ResourcePath, u64), the same.
RED4ext::CClass *g_phaseNode = nullptr;
std::uint32_t g_phaseNodeResource = 0;
// For the routers (story::Router), the same: story::kGatingNodes by RTTI,
// graphGraphResource.graph, graphGraphDefinition.nodes and
// questPhaseNodeDefinition.phaseGraph (handles: their instance first).
std::array<RED4ext::CClass *, story::kGatingNodes.size()> g_gating{};
std::uint32_t g_resourceGraph = 0, g_graphNodes = 0, g_phaseGraph = 0;
// All of them found (CheckQuests; feature `quest routers`): until then, and
// when one is missing, no phase is read as a router.
std::atomic_bool g_routers{false};
constexpr std::uint32_t kMaxGraphNodes = 4096;
// Ownership (docs/architecture/quest-carryover.md, "Whose gig is it"): a
// phase this game does not own waits. Story phases are the host's for the
// whole session; a gig's phase is ours while we are apart from the host and
// waits while we are grouped with it. Grouped until the regions work says
// otherwise: then gigs wait like the story, as before.
std::atomic_bool g_grouped{true};
// The same for the open-world activities: the host's world leads where we
// stand (the story script says so from the regions every 3 s). A side
// character's conversation asks the regions again as it starts
// (Regions::OwnLeadsNow): the script's word lags a move.
std::atomic_bool g_activitiesGrouped{true};
std::atomic_bool g_trace{false};

using Path = std::vector<std::uint16_t>;
struct Held {
  Path phase;
  std::uint16_t node{};
  std::uint64_t socket{};
  bool gig{};
  bool activity{};
  // Its node's instance in its phase when held (0: none); `read`: looked up.
  std::uint64_t instance{};
  bool read{};
  auto Key() const { return std::tie(phase, node, socket); }
};

// What a phase is to the freeze (story::RunsFrozen says what of it runs).
using Owner = story::FreezePhase;

std::mutex g_lock;                         // everything below
std::set<std::uint64_t> g_allowed;         // open-world resource path hashes
std::set<std::uint64_t> g_gigs;            // gig resource path hashes
std::set<std::uint64_t> g_activityPhases;  // open-world activity resource path hashes
std::set<std::uint64_t> g_characterPhases; // the side characters' resource path hashes
std::set<std::uint64_t> g_questPhases;     // quests' phases under the open world (`phase … story`)
std::vector<Path> g_openPrefixes;          // node paths of open-world phases met
std::vector<Path> g_gigPrefixes;           // and of gig phases
std::vector<Path> g_activityPrefixes;      // and of open-world activity phases
std::vector<Path> g_characterPrefixes;     // and of the side characters' phases
std::vector<Path> g_questPrefixes;         // and of the quests' phases listed `story`
std::map<std::uint32_t, Owner> g_byPhase;  // NodePathHash -> what it is (cache)
// NodePathHash of a story phase met -> a router (story::Router, by its
// graph; an inline phase by the graph its router's node holds): its own
// gating nodes run (cache).
std::map<std::uint32_t, bool> g_routerPaths;
std::set<std::uint32_t> g_tracedPhases; // spike C2: lines already logged
std::set<std::pair<std::uint32_t, std::uint16_t>> g_tracedNodes;
std::vector<Held> g_held;
std::set<std::tuple<Path, std::uint16_t, std::uint64_t>> g_heldKeys;
bool g_overflow = false;
// Held signals a give-back could not run (no quests system, a layout that
// changed, a context larger than measured): lost as an overflow's are, so
// the guest's save stays locked (QuestFreezeOverflowed). Kept past the
// freeze's end, for the leave that reads it after; cleared as a freeze
// begins and when one is dropped (our own save loads next).
std::atomic_bool g_lostSignals{false};
std::uint64_t g_refused = 0, g_passed = 0, g_repeats = 0, g_dropped = 0;
std::set<std::uint32_t> g_frozenPhases;
// Dropped, each logged once per reason: a node refused at the join (its
// options not closed yet) is refused again near the host for another
// (pair-listen-vendor, 2026-12-06 20:37).
std::set<std::tuple<std::uint32_t, std::uint16_t, std::uint8_t>> g_quietScenes;
std::set<std::pair<std::uint32_t, std::uint16_t>> g_ownScenes; // started, each logged once
// A side character's conversation refused only because our V was on its way
// (reason 4 below): tried again once it is back (RetryPostponed), by its
// node; the ones being given back now, which the engine may not start too.
struct Waiting {
  Held signal;
  std::uint64_t scene{};
  std::uint32_t hash{};
};
using WaitKey = std::pair<Path, std::uint16_t>;
elsewhere::Postponed<WaitKey, Waiting> g_postponed;
std::set<WaitKey> g_retrying;
std::uint64_t g_retried = 0;
// A story phase's phase nodes classed by the phase they start, each logged once.
std::set<std::pair<std::uint32_t, std::uint16_t>> g_startNodes;

// ---- guarded reads (no C++ objects with destructors in __try functions) ----

bool CopyOut(const void *from, void *to, std::size_t size) {
  __try {
    std::memcpy(to, from, size);
    return true;
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return false;
  }
}

template <class T> bool ReadAt(std::uintptr_t address, T &value) {
  if (address < 0x10000 || address > 0x00007FFFFFFFFFF0)
    return false;
  return CopyOut(reinterpret_cast<const void *>(address), &value, sizeof(T));
}

struct ArrayHead {
  std::uintptr_t entries;
  std::uint32_t capacity;
  std::uint32_t size;
};

// Guarded: the engine's lookup of a node's instance in a phase.
bool CallNodeInstance(void *phase, std::uint32_t node, void *&out) {
  __try {
    out = g_nodeInstance(phase, node);
    return true;
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return false;
  }
}

// A node's instance (0: none) where its finish looks for it: the top phase
// of the context's phase stack (kContextBack). False: not read.
bool NodeInstanceOf(std::uintptr_t context, std::uint16_t node, std::uint64_t &out) {
  std::uintptr_t back = 0;
  ArrayHead stack{};
  std::uintptr_t top = 0;
  void *instance = nullptr;
  if (!g_nodeInstance || !ReadAt(context + kContextBack, back) ||
      !ReadAt(back + kContextStack, stack) || stack.size == 0 || stack.size > kMaxStack ||
      !ReadAt(stack.entries + (stack.size - 1) * sizeof(void *), top) || !top ||
      !CallNodeInstance(reinterpret_cast<void *>(top), node, instance))
    return false;
  out = reinterpret_cast<std::uint64_t>(instance);
  return true;
}

bool ReadPath(std::uintptr_t phase, Path &out) {
  ArrayHead head{};
  if (!ReadAt(phase + kPhasePath, head) || head.size > kMaxPath)
    return false;
  out.resize(head.size);
  return head.size == 0 || CopyOut(reinterpret_cast<const void *>(head.entries), out.data(),
                                   head.size * sizeof(std::uint16_t));
}

std::uint64_t ResourceOf(std::uintptr_t phase) {
  std::uintptr_t resource = 0;
  std::uint64_t path = 0;
  if (!ReadAt(phase + kPhaseResource, resource) || !resource ||
      !ReadAt(resource + kResourcePath, path))
    return 0;
  return path;
}

bool IsPrefix(const Path &prefix, const Path &path) {
  return path.size() >= prefix.size() && std::equal(prefix.begin(), prefix.end(), path.begin());
}

std::uint32_t HashOf(const Path &path) {
  std::uint32_t hash = 0x811C9DC5; // FNV-1a over the ids, as Codeware's
  for (const auto id : path)
    for (const auto byte : {static_cast<std::uint8_t>(id), static_cast<std::uint8_t>(id >> 8)}) {
      hash ^= byte;
      hash *= 0x01000193;
    }
  return hash;
}

// Under g_lock. What the phase is: by its own resource, an ancestor's on
// the context's phase stack, or a known phase's node path it extends. The
// open world wins over a gig list entry; a quest's phase (`phase … story`)
// and what is under it is the story's again (story::OwnerBelow). A phase met for the first time
// adds its line to `lines`, logged by the caller once g_lock is released.
Owner OwnerOf(std::uintptr_t phase, const Path &path, std::uintptr_t context,
              std::vector<std::string> &lines) {
  if (path.empty())
    return Owner::World; // the root graph: it only starts phases
  const auto hash = HashOf(path);
  if (const auto it = g_byPhase.find(hash); it != g_byPhase.end())
    return it->second;

  // The deepest phase of each class at or above this one, by its node
  // path's length (-1: none); `quest`: the deepest `phase … story` line's
  // (a quest's phase: the story's with all under it, even under the open
  // world). story::OwnerBelow says what that makes this phase.
  std::int32_t open = -1, gig = -1, activity = -1, characters = -1, quest = -1;
  const auto deeper = [](std::int32_t &depth, const Path &at) {
    depth = std::max(depth, static_cast<std::int32_t>(at.size()));
  };
  const auto learn = [&](std::uintptr_t candidate, const Path &candidatePath) {
    const auto resource = ResourceOf(candidate);
    const bool isQuest = g_questPhases.contains(resource);
    const bool isOpen = !isQuest && g_allowed.contains(resource);
    const bool isActivity = !isQuest && !isOpen && g_activityPhases.contains(resource);
    const bool isGig = !isQuest && !isOpen && !isActivity && g_gigs.contains(resource);
    const bool isCharacters =
        !isQuest && !isOpen && !isActivity && !isGig && g_characterPhases.contains(resource);
    if (!isQuest && !isOpen && !isActivity && !isGig && !isCharacters)
      return;
    auto &prefixes = isQuest      ? g_questPrefixes
                     : isOpen     ? g_openPrefixes
                     : isActivity ? g_activityPrefixes
                     : isGig      ? g_gigPrefixes
                                  : g_characterPrefixes;
    if (std::ranges::find(prefixes, candidatePath) == prefixes.end()) {
      prefixes.push_back(candidatePath);
      g_byPhase.clear(); // earlier verdicts may have been its children
      lines.push_back(std::format("quest: {} phase {:#x} (resource {:#x})",
                                  isQuest      ? "a quest's phase, the story's wherever it is "
                                                 "started (it waits):"
                                  : isOpen     ? "open-world phase keeps running:"
                                  : isActivity ? "open-world activity"
                                  : isGig      ? "gig"
                                               : "side characters' phase runs but its story "
                                                 "and its conversations with our V:",
                                  HashOf(candidatePath), resource));
    }
    deeper(isQuest      ? quest
           : isOpen     ? open
           : isActivity ? activity
           : isGig      ? gig
                        : characters,
           candidatePath);
  };
  learn(phase, path);
  ArrayHead stack{};
  if (ReadAt(context + kContextStack, stack) && stack.size <= kMaxStack)
    for (std::uint32_t i = 0; i < stack.size; ++i) {
      std::uintptr_t ancestor = 0;
      Path ancestorPath;
      if (ReadAt(stack.entries + i * sizeof(void *), ancestor) && ancestor &&
          ReadPath(ancestor, ancestorPath))
        learn(ancestor, ancestorPath);
    }
  const auto under = [&](const std::vector<Path> &prefixes, std::int32_t &depth) {
    for (const auto &prefix : prefixes)
      if (IsPrefix(prefix, path))
        deeper(depth, prefix);
  };
  under(g_openPrefixes, open);
  under(g_activityPrefixes, activity);
  under(g_gigPrefixes, gig);
  under(g_characterPrefixes, characters);
  under(g_questPrefixes, quest);
  const auto owner = story::OwnerBelow(open, activity, gig, characters, quest);
  g_byPhase[hash] = owner;
  return owner;
}

// ---- gigs done apart (own::ApartGigs; progression.md, "The graph position") ----
// A gig the guest finished in its own world apart from the host, made to
// stand at home (OwnContent.reds), has its own phases refused here, in or
// out of a session: its scene is never set again at its spot. Any thread
// (the hook's): guarded reads, its own lock, logs after it.

std::atomic_bool g_apartOn{false};
std::mutex g_apartLock; // the three below
own::ApartGigs g_apart;
// NodePathHash -> what own::ApartGigs answered (Wait is asked again).
std::map<std::uint32_t, own::ApartGigs::Verdict> g_apartSeen;
std::uint64_t g_apartRefused = 0;

std::string Dotted(const Path &path) {
  std::string out;
  for (const auto id : path)
    out += std::format("{}{}", out.empty() ? "" : ".", id);
  return out;
}

// The hook's lines for what own::ApartGigs learnt (after g_apartLock).
void SayRoot(std::uint64_t resource, const Path &path) {
  log::Info("quest: gigs done apart: their root phase (resource {:#x}) is at path {}", resource,
            Dotted(path));
}
void SayConfirmed(const own::ApartGigs::Answer &answer, const std::string &where) {
  using Verdict = own::ApartGigs::Verdict;
  if (answer.verdict == Verdict::Refuse)
    log::Info("quest: gig {} done apart stands here: its phase (resource {:#x}, {}) is refused "
              "from path {} on (its scene is not set again)",
              answer.gig->id, answer.gig->resource, answer.gig->resourcePath, where);
  if (answer.verdict != Verdict::Mismatch)
    return;
  log::Warn("quest: gig {} done apart: the phase at its path ({} on) is resource {:#x}, not "
            "{:#x} ({}): left running",
            answer.gig->id, where, answer.seen, answer.gig->resource, answer.gig->resourcePath);
  Degradations::Get().Fallback(
      "own content partly done",
      std::format("gig {}: its quest phase is not where the game's files have it (resource "
                  "{:#x}): left running, its scene may play again",
                  answer.gig->id, answer.seen));
}

// Whether the node of this phase is a done gig's: refused then.
bool ApartRefuses(std::uintptr_t phase, std::uintptr_t context) {
  using Verdict = own::ApartGigs::Verdict;
  Path path;
  if (!ReadPath(phase, path) || path.empty())
    return false;
  const auto hash = HashOf(path);
  {
    std::lock_guard _(g_apartLock);
    if (const auto it = g_apartSeen.find(hash); it != g_apartSeen.end()) {
      if (it->second == Verdict::Refuse)
        ++g_apartRefused;
      return it->second == Verdict::Refuse;
    }
  }
  // The phase and its ancestors on the context's stack (outside the lock).
  std::vector<Path> paths{path};
  std::vector<std::uint64_t> resources{ResourceOf(phase)};
  ArrayHead stack{};
  if (ReadAt(context + kContextStack, stack) && stack.size <= kMaxStack)
    for (std::uint32_t i = 0; i < stack.size; ++i) {
      std::uintptr_t ancestor = 0;
      Path ancestorPath;
      if (ReadAt(stack.entries + i * sizeof(void *), ancestor) && ancestor &&
          ReadPath(ancestor, ancestorPath)) {
        paths.push_back(std::move(ancestorPath));
        resources.push_back(ResourceOf(ancestor));
      }
    }
  std::vector<own::ApartGigs::Met> chain;
  for (std::size_t i = 0; i < paths.size(); ++i)
    chain.push_back({paths[i], resources[i]});
  own::ApartGigs::Answer answer;
  {
    std::lock_guard _(g_apartLock);
    answer = g_apart.Check(chain);
    if (answer.learnt)
      g_apartSeen.clear(); // earlier verdicts did not know that root
    if (answer.verdict != Verdict::Wait)
      g_apartSeen[hash] = answer.verdict;
    if (answer.verdict == Verdict::Refuse)
      ++g_apartRefused;
  }
  if (answer.learnt)
    for (std::size_t i = 0; i < chain.size(); ++i)
      if (resources[i] == answer.learnt)
        SayRoot(answer.learnt, paths[i]);
  if (answer.first)
    SayConfirmed(answer, Dotted(path));
  return answer.verdict == Verdict::Refuse;
}

// ---- spike C2: what a phase is made of (quest trace on) ----
// One line per phase (its chain of resources, root first) and one per
// journal node met in it (the journal entry it names): enough to tell, from
// one solo run past a few gigs, how a gig's phase can be recognised.

// A journal node's kind names its journal path in a field of its own
// class, not of their base (questIJournal_NodeType has none: research
// story.md §13.429): each kind's `path` (handle:gameJournalPath) by RTTI.
constexpr const char *kJournalKinds[] = {
    "questJournalEntry_NodeType",
    "questJournalQuestEntry_NodeType",
    "questJournalBulkUpdate_NodeType",
    "questJournalChangeMappinPhase_NodeType",
    "questJournalContact_NodeType",
    "questJournalPushPopQuestObjective_NodeType",
    "questJournalQuestObjectiveCounter_NodeType",
    "questJournalQuestSetObjectiveOptional_NodeType",
    "questJournalSetLockQuestObjective_NodeType",
    "questJournalTrackQuest_NodeType",
};
struct JournalKind {
  RED4ext::CClass *type = nullptr;
  std::uint32_t path = 0;
};
struct JournalOffsets {
  RED4ext::CClass *node = nullptr;
  std::uint32_t type = 0, realPath = 0, className = 0;
  std::array<JournalKind, std::size(kJournalKinds)> kinds{};
};
JournalOffsets g_journal; // set once at the startup checks (CheckJournalTrace)

// Where a journal kind's path is: its class's, or the nearest ancestor's
// among kJournalKinds (0: none, a kind that names no journal path).
std::uint32_t JournalPathField(const RED4ext::CClass *type) {
  for (; type; type = type->parent)
    for (const auto &kind : g_journal.kinds)
      if (kind.type && kind.type == type)
        return kind.path;
  return 0;
}

// The journal path a journal node names, into `out` (guarded).
bool JournalPathOf(void *node, char *out, std::size_t size, std::uint64_t &className) {
  __try {
    auto *type = static_cast<RED4ext::ISerializable *>(node)->GetType();
    if (!type || !type->IsA(g_journal.node))
      return false;
    const auto *bytes = static_cast<const std::uint8_t *>(node);
    const auto *kind = *reinterpret_cast<const std::uint8_t *const *>(bytes + g_journal.type);
    if (!kind)
      return false;
    const auto field = JournalPathField(
        reinterpret_cast<RED4ext::ISerializable *>(const_cast<std::uint8_t *>(kind))->GetType());
    if (!field)
      return false;
    const auto *path = *reinterpret_cast<const std::uint8_t *const *>(kind + field);
    if (!path)
      return false;
    const auto *text =
        reinterpret_cast<const RED4ext::CString *>(path + g_journal.realPath)->c_str();
    className = *reinterpret_cast<const std::uint64_t *>(path + g_journal.className);
    std::size_t i = 0;
    for (; text && i + 1 < size && text[i]; ++i)
      out[i] = text[i];
    out[i] = 0;
    return i > 0;
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return false;
  }
}

// A questWorldDataManagerNodeDefinition whose type shows a world node or
// toggles a prefab variant (guarded).
bool IsWorldToggle(void *node) {
  __try {
    auto *type = static_cast<RED4ext::ISerializable *>(node)->GetType();
    if (!type || !type->IsA(g_toggleTypes.manager))
      return false;
    auto *inner = *reinterpret_cast<RED4ext::ISerializable *const *>(
        static_cast<const std::uint8_t *>(node) + g_toggleTypes.type);
    if (!inner)
      return false;
    auto *innerType = inner->GetType();
    return innerType == g_toggleTypes.show || innerType == g_toggleTypes.variant;
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return false;
  }
}

// Whether a node is a phase node, and the phase it starts by its resource
// path in `resource` (0: an inline phase, its graph in the node). Guarded;
// unreadable: not one.
bool PhaseNodeOf(void *node, std::uint64_t &resource) {
  resource = 0;
  if (!g_phaseNode || !g_phaseNodeResource)
    return false;
  __try {
    auto *type = static_cast<RED4ext::ISerializable *>(node)->GetType();
    if (!type || !type->IsA(g_phaseNode))
      return false;
    resource = *reinterpret_cast<const std::uint64_t *>(static_cast<const std::uint8_t *>(node) +
                                                        g_phaseNodeResource);
    return true;
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    resource = 0;
    return false;
  }
}

// Whether a node is of a gating class (story::kGatingNodes; guarded).
bool IsGating(void *node) {
  __try {
    const auto *type = static_cast<RED4ext::ISerializable *>(node)->GetType();
    for (const auto *gating : g_gating)
      if (type && type == gating)
        return true;
    return false;
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return false;
  }
}

// A graph's nodes as story::Router reads them, but for the class of the
// phases they start (their resource paths, classed under g_lock), into
// `out` (guarded; false: unreadable, or more than `max` nodes).
struct RawNode {
  bool gating;
  std::uint64_t starts; // a phase node's phaseResource (0: none, or inline)
};
bool ReadGraph(std::uintptr_t graph, RawNode *out, std::uint32_t max, std::uint32_t &count) {
  count = 0;
  ArrayHead nodes{};
  if (!graph || !g_graphNodes || !ReadAt(graph + g_graphNodes, nodes) || nodes.size > max)
    return false;
  for (std::uint32_t i = 0; i < nodes.size; ++i) {
    std::uintptr_t node = 0; // a Handle: its instance first
    if (!ReadAt(nodes.entries + i * 16, node) || !node)
      return false;
    out[i].gating = IsGating(reinterpret_cast<void *>(node));
    std::uint64_t resource = 0;
    PhaseNodeOf(reinterpret_cast<void *>(node), resource);
    out[i].starts = resource;
  }
  count = nodes.size;
  return true;
}

// The graph a phase instance runs, by its resource (0: unreadable), and the
// inline graph of a phase node (0: none).
std::uintptr_t GraphOfPhase(std::uintptr_t phase) {
  std::uintptr_t resource = 0, graph = 0;
  if (!g_resourceGraph || !ReadAt(phase + kPhaseResource, resource) || !resource ||
      !ReadAt(resource + g_resourceGraph, graph))
    return 0;
  return graph;
}
std::uintptr_t InlineGraphOf(void *node) {
  std::uintptr_t graph = 0;
  if (!g_phaseGraph || !ReadAt(reinterpret_cast<std::uintptr_t>(node) + g_phaseGraph, graph))
    return 0;
  return graph;
}

// A graph read for story::Router (outside g_lock: engine reads); `read`
// false: none was needed or it was unreadable (then not a router).
struct GraphRead {
  bool read{};
  std::vector<RawNode> nodes;
};
GraphRead ReadRouterGraph(std::uintptr_t graph) {
  GraphRead out;
  out.nodes.resize(kMaxGraphNodes);
  std::uint32_t count = 0;
  out.read = ReadGraph(graph, out.nodes.data(), kMaxGraphNodes, count);
  out.nodes.resize(out.read ? count : 0);
  return out;
}

Owner ListedOwner(std::uint64_t resource);

// Under g_lock. Whether a graph read is a router's (story::Router).
bool RouterOf(const GraphRead &graph, bool inlinePhase) {
  std::vector<story::GraphNode> nodes;
  nodes.reserve(graph.nodes.size());
  for (const auto &node : graph.nodes)
    nodes.push_back({.gating = node.gating,
                     .startsResource = node.starts != 0,
                     .started = node.starts ? ListedOwner(node.starts) : Owner::Story});
  return graph.read && story::Router(nodes, inlinePhase);
}

Path ChildPath(const Path &path, std::uint16_t node) {
  Path child = path;
  child.push_back(node);
  return child;
}

// Under g_lock. What a phase of that resource is by the lists alone
// (Story: in none).
Owner ListedOwner(std::uint64_t resource) {
  return g_questPhases.contains(resource)       ? Owner::Story
         : g_allowed.contains(resource)         ? Owner::World
         : g_activityPhases.contains(resource)  ? Owner::Activity
         : g_gigs.contains(resource)            ? Owner::Gig
         : g_characterPhases.contains(resource) ? Owner::Characters
                                                : Owner::Story;
}

// A side characters' node by its class: kStoryWriters, kConversations or
// neither (guarded; unreadable: said to write, so held). A conversation's
// scene path in `scene` (0: unreadable, a quest's then).
story::FrozenNode CharacterClassOf(void *node) {
  __try {
    auto *type = static_cast<RED4ext::ISerializable *>(node)->GetType();
    if (!type)
      return story::FrozenNode::WritesStory;
    for (auto *writer : g_storyWriters)
      if (!writer || type->IsA(writer))
        return story::FrozenNode::WritesStory;
    for (auto *scene : g_conversations)
      if (!scene || type->IsA(scene))
        return story::FrozenNode::Conversation;
    return story::FrozenNode::Plain;
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return story::FrozenNode::WritesStory;
  }
}
// A conversation's scene by its file name, for the logs.
std::string_view SceneName(std::uint64_t scene) {
  const auto *known = conversations::Find(scene);
  return known ? known->name : std::string_view("(not one of the side characters')");
}
story::FrozenNode CharacterNodeOf(void *node, std::uint64_t &scene) {
  const auto kind = CharacterClassOf(node);
  if (kind != story::FrozenNode::Conversation)
    return kind;
  // Ours to have: repeatable, or its quest options closed here.
  scene = SceneFileOf(node);
  return conversations::MayRun(conversations::KindOf(scene), ConversationClosed(scene))
             ? story::FrozenNode::OwnConversation
             : story::FrozenNode::Conversation;
}

void Trace(std::uintptr_t phase, const Path &path, void *node, std::uint16_t nodeId,
           std::uintptr_t context) {
  const auto hash = HashOf(path);
  std::string chain;
  bool firstOfPhase = false;
  {
    std::lock_guard _(g_lock);
    if (g_tracedPhases.size() + g_tracedNodes.size() > 20000)
      return;
    firstOfPhase = g_tracedPhases.insert(hash).second;
  }
  if (firstOfPhase) {
    ArrayHead stack{};
    if (ReadAt(context + kContextStack, stack) && stack.size <= kMaxStack)
      for (std::uint32_t i = 0; i < stack.size; ++i) {
        std::uintptr_t ancestor = 0;
        Path ancestorPath;
        if (ReadAt(stack.entries + i * sizeof(void *), ancestor) && ancestor &&
            ReadPath(ancestor, ancestorPath))
          chain += std::format(" {:#x}@{}", ResourceOf(ancestor), ancestorPath.size());
      }
    std::string ids;
    for (const auto id : path)
      ids += std::format("{}{}", ids.empty() ? "" : ".", id);
    log::Info("quest trace: phase {:#x} path {} resource {:#x} chain{}", hash, ids,
              ResourceOf(phase), chain);
  }
  char journal[200];
  std::uint64_t className = 0;
  if (g_journal.node && JournalPathOf(node, journal, sizeof(journal), className)) {
    {
      std::lock_guard _(g_lock);
      if (!g_tracedNodes.insert({hash, nodeId}).second)
        return;
    }
    log::Info("quest trace: phase {:#x} node {} journal {} ({})", hash, nodeId, journal,
              RED4ext::CName(className).ToString());
  }
}

// ---- the moment list's phases (SetPhaseNotes) ----

std::atomic_bool g_phaseNotes{false};
std::mutex g_phaseLock;                             // g_phaseSeen
std::map<std::uint64_t, std::uint64_t> g_phaseSeen; // resource path hash -> ms

std::uint64_t NowMs() {
  return static_cast<std::uint64_t>(std::chrono::duration_cast<std::chrono::milliseconds>(
                                        std::chrono::steady_clock::now().time_since_epoch())
                                        .count());
}

// The phase's own resource and its ancestors' (guarded reads), noted as
// running now. A few reads and one short lock per node, only while the list
// has a phase.
void NotePhase(std::uintptr_t phase, std::uintptr_t context) {
  std::array<std::uint64_t, 17> resources{};
  std::size_t count = 0;
  if (const auto own = ResourceOf(phase))
    resources[count++] = own;
  ArrayHead stack{};
  if (ReadAt(context + kContextStack, stack) && stack.size <= kMaxStack)
    for (std::uint32_t i = 0; i < stack.size && count < resources.size(); ++i) {
      std::uintptr_t ancestor = 0;
      if (ReadAt(stack.entries + i * sizeof(void *), ancestor) && ancestor)
        if (const auto resource = ResourceOf(ancestor))
          resources[count++] = resource;
    }
  if (count == 0)
    return;
  const auto now = NowMs();
  std::lock_guard _(g_phaseLock);
  for (std::size_t i = 0; i < count; ++i)
    g_phaseSeen[resources[i]] = now;
  if (g_phaseSeen.size() > 512)
    std::erase_if(g_phaseSeen, [&](const auto &seen) { return now - seen.second > 30'000; });
}

// The observer's story trail (observer.hpp): a phase resource the first
// time it runs. The phase last told, per thread: one guarded read and the
// observer's lock only when a thread moves to another phase.
thread_local std::uintptr_t t_toldPhase = 0;
void TellObserver(std::uintptr_t phase) {
  if (phase == t_toldPhase)
    return;
  t_toldPhase = phase;
  Observer::Get().Phase(ResourceOf(phase));
}

// The point of no return (research story.md §13.389): the checkpoint node
// class and the offset of its pointOfNoReturn flag, by RTTI at the first
// frame (CheckQuests; null or 0: not looked for, or not in this game). The
// node last seen passing it, and when: a checkpoint waits for its save, so
// its phase runs it again a few times; another pass of the same node within
// kNoReturnRepeatMs is that one (a reload before it and a walk back to it
// take longer).
std::atomic<RED4ext::CClass *> g_checkpointClass{nullptr};
std::atomic_uint32_t g_noReturnFlag{0};
std::atomic<void *> g_noReturnNode{nullptr};
std::atomic_uint64_t g_noReturnAt{0};
std::atomic_bool g_noReturnPassed{false};
// Where the last pass was seen (a static string): a phase's node, or a
// scene's (SceneNodeDetour).
std::atomic<const char *> g_noReturnWhere{nullptr};
constexpr std::uint64_t kNoReturnRepeatMs = 30'000;
constexpr const char *kInPhase = "a quest phase's";
constexpr const char *kInScene = "a scene's";

// Guarded: whether a node is a checkpoint with its pointOfNoReturn flag set.
bool FlagsNoReturn(void *node, const RED4ext::CClass *checkpoint, std::uint32_t flag) {
  __try {
    auto *type = static_cast<RED4ext::ISerializable *>(node)->GetType();
    if (!type || !type->IsA(checkpoint))
      return false;
    return *reinterpret_cast<const bool *>(static_cast<const std::byte *>(node) + flag);
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return false;
  }
}

// Any thread, every node let through (a phase's, or a scene's own: `where`):
// our quest system passing a point of no return is noted for the tick
// (TakeNoReturnCheckpoint). Only the node's class and one flag are read;
// atomics are written.
void ObserveNoReturn(void *node, const char *where) {
  auto *checkpoint = g_checkpointClass.load(std::memory_order_relaxed);
  const auto flag = g_noReturnFlag.load(std::memory_order_relaxed);
  if (!checkpoint || !flag || !node || !FlagsNoReturn(node, checkpoint, flag))
    return;
  const auto now = NowMs();
  const auto before = g_noReturnNode.exchange(node, std::memory_order_relaxed);
  const auto at = g_noReturnAt.exchange(now, std::memory_order_relaxed);
  if (before != node || now - at > kNoReturnRepeatMs) {
    g_noReturnWhere.store(where, std::memory_order_relaxed);
    g_noReturnPassed.store(true, std::memory_order_relaxed);
  }
}

// A node let through: run. Scene privacy and listening in (scenes.cpp) hear
// of a scene node only here, as it runs: a refused one (a guest's side
// character's conversation near the host) took the scene playing for one
// its V was not in, and its V's conversation was said to be that one
// (pair-listen-guest and pair-listen-host, 2026-12-06: "our conversation
// 0xdc84f496178163ff plays … 0 actor(s)" on a guest no dialogue of Viktor's
// had started for).
std::uint8_t Run(void *phase, void *node, void *context, const void *socket, void *outputs) {
  ObserveSceneNode(node);
  ObserveNoReturn(node, kInPhase);
  ObserveFade(node);
  return g_original(phase, node, context, socket, outputs);
}

// Phantom Liberty's point of no return (research story.md §13.405): a scene
// runs its own quest nodes through scnQuestNode's vtable slot +0x148
// (0x142e24ba0 on 2.51; 2.50's 0x1402b3ccc, §13.240), which calls the
// embedded node's vfunc +0x168 itself and never reaches ExecuteNode. q307's
// checkpoint flagged pointOfNoReturn is one (q307_01_pickup.scene node 617,
// §13.389). Hooked passive, whatever the role: the embedded node read by RTTI,
// the same flag as a phase's, the original always called. The one address
// story-coop.md's principle 6 lets in without retiring one (the user,
// 2026-12-20).
//
//   (scnQuestNode *self, work list *work (0x1F0-byte entries, count u32 at
//    +0xC), a3, a4 (unread), u32 a5, a6, a7, a8, a9) -> void; nine integer
//   arguments, none read past the ninth, no float. self+0x48: the RTTI
//   field questNode (Handle<questNodeDefinition>), its instance called at
//   +0x168 untested: never null.
constexpr std::uint32_t kSceneQuestNode = 3646963829;
constexpr std::size_t kSceneQuestNodeSlot = 0x148 / 8;
constexpr std::uint32_t kSceneQuestNodeField = 0x48;
// Its first 0x63 bytes on 2.51, to that call: the arguments as above, the
// handle's read at +0x48. Compared before the hook goes in.
constexpr std::uint8_t kSceneQuestNodeStart[] = {
    0x48, 0x89, 0x54, 0x24, 0x10,             // mov [rsp+0x10], rdx
    0x55, 0x53, 0x57, 0x41, 0x55,             // push rbp; push rbx; push rdi; push r13
    0x48, 0x8D, 0xAC, 0x24, 0x08, 0xFF, 0xFF, // lea rbp, [rsp-0xF8]
    0xFF,                                     //
    0x48, 0x81, 0xEC, 0xF8, 0x01, 0x00, 0x00, // sub rsp, 0x1F8
    0x44, 0x8B, 0x6A, 0x0C,                   // mov r13d, [rdx+0xC]: the work list's count
    0x48, 0x8B, 0xF9,                         // mov rdi, rcx
    0x48, 0x8B, 0x49, 0x48,                   // mov rcx, [rcx+0x48]: the quest node
    0x48, 0x8B, 0xDA,                         // mov rbx, rdx
    0x44, 0x8B, 0x8D, 0x40, 0x01, 0x00, 0x00, // mov r9d, [rbp+0x140]: the fifth argument
    0x44, 0x89, 0xAD, 0x20, 0x01, 0x00, 0x00, // mov [rbp+0x120], r13d
    0x8B, 0x47, 0x40,                         // mov eax, [rdi+0x40]
    0x89, 0x45, 0xF8,                         // mov [rbp-8], eax
    0x33, 0xC0,                               // xor eax, eax
    0x89, 0x45, 0xFC,                         // mov [rbp-4], eax
    0x48, 0x89, 0x45, 0x00,                   // mov [rbp], rax
    0x48, 0x8D, 0x45, 0xF8,                   // lea rax, [rbp-8]
    0x4C, 0x8B, 0x11,                         // mov r10, [rcx]
    0x48, 0x89, 0x44, 0x24, 0x28,             // mov [rsp+0x28], rax
    0x48, 0x8B, 0x85, 0x60, 0x01, 0x00, 0x00, // mov rax, [rbp+0x160]: the ninth argument
    0x48, 0x89, 0x44, 0x24, 0x20,             // mov [rsp+0x20], rax
    0x41, 0xFF, 0x92, 0x68, 0x01, 0x00, 0x00, // call [r10+0x168]: the node's own run
};

using SceneNodeFn = std::uint64_t (*)(void *self, void *work, std::uintptr_t, std::uintptr_t,
                                      std::uintptr_t, std::uintptr_t, std::uintptr_t,
                                      std::uintptr_t, std::uintptr_t);
SceneNodeFn g_sceneOriginal = nullptr;
void *g_sceneTarget = nullptr;
// scnQuestNode, set at the first frame once its field is checked (CheckNoReturn):
// until then, and when off, the hook only calls the original.
std::atomic<RED4ext::CClass *> g_sceneNodeClass{nullptr};
std::atomic_uint64_t g_sceneNodes{0}; // scenes' quest nodes seen (story-noreturn-pl)

// Guarded: the quest node a scnQuestNode runs (null: not one).
void *EmbeddedNode(void *self, const RED4ext::CClass *scene) {
  __try {
    auto *type = static_cast<RED4ext::ISerializable *>(self)->GetType();
    if (!type || !type->IsA(scene))
      return nullptr;
    return *reinterpret_cast<void *const *>(static_cast<const std::byte *>(self) +
                                            kSceneQuestNodeField);
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return nullptr;
  }
}

// Any thread (the scene system's): two RTTI reads, atomics, the original.
std::uint64_t SceneNodeDetour(void *self, void *work, std::uintptr_t a3, std::uintptr_t a4,
                              std::uintptr_t a5, std::uintptr_t a6, std::uintptr_t a7,
                              std::uintptr_t a8, std::uintptr_t a9) {
  if (auto *scene = g_sceneNodeClass.load(std::memory_order_relaxed)) {
    g_sceneNodes.fetch_add(1, std::memory_order_relaxed);
    ObserveNoReturn(EmbeddedNode(self, scene), kInScene);
  }
  return g_sceneOriginal(self, work, a3, a4, a5, a6, a7, a8, a9);
}

// Guarded: whether a node is of exactly this class.
bool NodeOfClass(void *node, const RED4ext::CClass *type) {
  __try {
    return type && static_cast<RED4ext::ISerializable *>(node)->GetType() == type;
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return false;
  }
}

// The held signal given back on this thread (t_giving): whether its node,
// met here first, still runs. Any other node of the run: true. Its node now
// on another instance than it was held on, or none where it had one: false,
// the engine ran it since (a latent node's finish would read an instance
// gone: story-dial-guest, 2026-12-22). A lookup that failed, either time:
// given back as before, the freeze turned off (its rule cannot hold).
bool GivenBackHere(void *phase, void *node, void *context, const void *socket) {
  const auto *held = t_giving;
  Path path;
  std::uint16_t nodeId = 0;
  std::uint64_t socketName = 0;
  if (!ReadAt(reinterpret_cast<std::uintptr_t>(node) + kNodeId, nodeId) || nodeId != held->node ||
      !ReadAt(reinterpret_cast<std::uintptr_t>(socket), socketName) || socketName != held->socket ||
      !ReadPath(reinterpret_cast<std::uintptr_t>(phase), path) || path != held->phase)
    return true;
  t_giving = nullptr;
  std::uint64_t now = 0;
  if (!held->read || !NodeInstanceOf(reinterpret_cast<std::uintptr_t>(context), nodeId, now)) {
    g_instanceUnread = true;
    return true;
  }
  const bool finish = held->socket == kNothingSocket && NodeOfClass(node, g_finishUnchecked);
  if (story::GiveBackStill(held->instance, now, finish))
    return true;
  ++g_ranMeanwhile;
  return false;
}

std::uint8_t Detour(void *phase, void *node, void *context, const void *socket, void *outputs) {
  if (Observer::On())
    TellObserver(reinterpret_cast<std::uintptr_t>(phase));
  if (g_phaseNotes.load(std::memory_order_relaxed))
    NotePhase(reinterpret_cast<std::uintptr_t>(phase), reinterpret_cast<std::uintptr_t>(context));
  // A done gig's phase never runs, whatever the freeze (a give-back of its
  // held signal included: it is done in this world).
  if (g_apartOn.load(std::memory_order_relaxed) &&
      ApartRefuses(reinterpret_cast<std::uintptr_t>(phase),
                   reinterpret_cast<std::uintptr_t>(context)))
    return kRefused;
  // A held signal given back: its node, as its run reaches it, only on the
  // instance it was held on (the engine's own signal may have run it since).
  if (t_giving && !GivenBackHere(phase, node, context, socket))
    return kRefused;
  const bool tracing = g_trace.load(std::memory_order_relaxed);
  if ((!g_active.load(std::memory_order_relaxed) && !tracing) || t_replaying)
    return Run(phase, node, context, socket, outputs);
  // The host's world nodes and variants, set by us on this thread: those two
  // node types run; anything else they lead to is frozen as before.
  if (t_worldToggles && IsWorldToggle(node)) {
    g_togglesPassed.fetch_add(1, std::memory_order_relaxed);
    return Run(phase, node, context, socket, outputs);
  }

  const auto phaseAddress = reinterpret_cast<std::uintptr_t>(phase);
  Path path;
  std::uint16_t nodeId = 0;
  std::uint64_t socketName = 0;
  if (!ReadPath(phaseAddress, path) ||
      !ReadAt(reinterpret_cast<std::uintptr_t>(node) + kNodeId, nodeId) ||
      !ReadAt(reinterpret_cast<std::uintptr_t>(socket), socketName))
    return Run(phase, node, context, socket, outputs); // unreadable: never guess
  if (tracing)
    Trace(phaseAddress, path, node, nodeId, reinterpret_cast<std::uintptr_t>(context));
  if (!g_active.load(std::memory_order_relaxed))
    return Run(phase, node, context, socket, outputs);

  // Decided under the lock, run outside it: nodes run nested graphs, which
  // come back here on the same thread. Nothing is logged under the lock
  // either: every quest node of every thread waits on it, and a log line
  // is a file write (and the logger's own lock).
  Owner owner = Owner::Story;
  std::vector<std::string> lines;
  // A story phase's phase node: the class of the phase it starts; a
  // router's own node: the open world's (story::Router, RouterNode).
  std::uint64_t started = 0;
  const bool phaseNode = PhaseNodeOf(node, started);
  const bool inlineStart = phaseNode && !started;
  bool byStart = false;
  // A story phase's graph read once, a router's inline phase's once (its
  // node path: the router's and that node's id); the reads outside the lock.
  const auto pathHash = HashOf(path);
  const auto inlineHash = inlineStart ? HashOf(ChildPath(path, nodeId)) : 0;
  std::optional<bool> rootKnown, inlineKnown;
  {
    std::lock_guard _(g_lock);
    owner = OwnerOf(phaseAddress, path, reinterpret_cast<std::uintptr_t>(context), lines);
    if (owner == Owner::Story) {
      if (const auto it = g_routerPaths.find(pathHash); it != g_routerPaths.end())
        rootKnown = it->second;
      if (const auto it = g_routerPaths.find(inlineHash); inlineStart && it != g_routerPaths.end())
        inlineKnown = it->second;
    }
  }
  GraphRead rootGraph, inlineGraph;
  bool gating = false;
  const bool routers = g_routers.load(std::memory_order_relaxed);
  if (owner == Owner::Story && routers) {
    if (!rootKnown)
      rootGraph = ReadRouterGraph(GraphOfPhase(phaseAddress));
    if (inlineStart && !inlineKnown)
      inlineGraph = ReadRouterGraph(InlineGraphOf(node));
    gating = IsGating(node);
  }
  {
    std::lock_guard _(g_lock);
    bool router = false;
    if (owner == Owner::Story && routers) {
      router = rootKnown ? *rootKnown : RouterOf(rootGraph, false);
      if (!rootKnown && g_routerPaths.emplace(pathHash, router).second && router)
        lines.push_back(std::format("quest: open-world router phase {:#x} (resource {:#x}) runs "
                                    "its own nodes ({} of them, all gating); each phase it "
                                    "starts is its own",
                                    pathHash, ResourceOf(phaseAddress), rootGraph.nodes.size()));
    }
    if (router) {
      owner =
          story::RouterNode(gating, started != 0, started ? ListedOwner(started) : Owner::Story);
      byStart = true;
      if (inlineStart) {
        // Its inline phase: the router's own when its graph only gates too.
        const bool own = inlineKnown ? *inlineKnown : RouterOf(inlineGraph, true);
        if (!inlineKnown)
          g_routerPaths.emplace(inlineHash, own);
        if (!own)
          owner = Owner::Story;
      }
      if (phaseNode && g_startNodes.insert({pathHash, nodeId}).second)
        lines.push_back(std::format(
            "quest: open-world router phase {:#x} (resource {:#x}) node {} starts {} (resource "
            "{:#x})",
            pathHash, ResourceOf(phaseAddress), nodeId,
            inlineStart && owner == Owner::Story ? "an inline phase that does more than gate, "
                                                   "which waits"
            : inlineStart                        ? "an inline phase of its own"
            : owner == Owner::World              ? "an open-world phase"
            : owner == Owner::Activity           ? "an open-world activity phase"
            : owner == Owner::Gig                ? "a gig phase"
            : owner == Owner::Characters         ? "the side characters' phase"
                                                 : "a story phase, which waits",
            started));
    } else if (started) {
      const auto own = owner;
      owner = story::StartedPhase(own, ListedOwner(started));
      byStart = owner != own;
      if (byStart && g_startNodes.insert({HashOf(path), nodeId}).second)
        lines.push_back(std::format("quest: story phase {:#x} (resource {:#x}) node {} starts "
                                    "{} phase (resource {:#x}): it is that phase's",
                                    HashOf(path), ResourceOf(phaseAddress), nodeId,
                                    owner == Owner::World      ? "an open-world"
                                    : owner == Owner::Activity ? "an open-world activity"
                                    : owner == Owner::Gig      ? "a gig"
                                                               : "the side characters'",
                                    started));
    }
  }
  for (const auto &line : lines)
    log::Debug("{}", line);
  const bool gig = owner == Owner::Gig;
  const bool activity = owner == Owner::Activity;
  // Ours to run: the open world, our gigs while we are apart, our open-world
  // activities while our world leads where we stand, and the side
  // characters but for their story and the conversations with our V that
  // are a quest's (read only for theirs: a class test, a scene's path).
  std::uint64_t scene = 0;
  const auto kind =
      owner == Owner::Characters ? CharacterNodeOf(node, scene) : story::FrozenNode::Plain;
  // A gate of theirs already waiting, woken while our V is on its way or
  // just landed, or while the script's word on whose world leads lags the
  // regions': waits on, not run, not held (elsewhere::Gates). Run there, it
  // opened Viktor's subphase as a teleport to his stool landed, and his
  // start, met on its way, was held and given back: his scene played and
  // never reached its talk choices (pair-listen-vendor, 2026-12-22); the
  // Kabuki bar's barman, met 1.4 s before the script said ours, was refused
  // as the host's for good (pair-vendors-apart, 2026-12-22). Waiting, it runs
  // once both say the same and the engine starts the conversation in its
  // own run, where our world leads, or refuses it where the host's does.
  // Its instance unread: it runs.
  if (owner == Owner::Characters && kind == story::FrozenNode::Plain &&
      NodeOfClass(node, g_characterGate) &&
      Regions::Get().GateWaits(true, !g_activitiesGrouped.load(std::memory_order_relaxed))) {
    std::uint64_t instance = 0;
    if (NodeInstanceOf(reinterpret_cast<std::uintptr_t>(context), nodeId, instance) && instance) {
      g_gateWaits.fetch_add(1, std::memory_order_relaxed);
      g_gateWaitsAll.fetch_add(1, std::memory_order_relaxed);
      return kRefused;
    }
  }
  // A conversation of ours starts only where our world leads at this moment:
  // the script's lead (each 3 s) still said ours seconds after our V came
  // beside the host's, and Viktor's timed start began his dialogue for it
  // there (pair-listen-host, 2026-12-06).
  const bool scriptLeads = !g_activitiesGrouped.load(std::memory_order_relaxed);
  const bool lagged =
      scriptLeads && kind == story::FrozenNode::OwnConversation && !Regions::Get().OwnLeadsNow();
  const bool leads = scriptLeads && !lagged;
  const bool allowed =
      story::RunsFrozen(owner, kind, g_grouped.load(std::memory_order_relaxed), !leads);
  if (allowed) {
    bool firstOwn = false, retrying = false;
    {
      std::lock_guard _(g_lock);
      if (kind == story::FrozenNode::OwnConversation) {
        WaitKey key{path, nodeId};
        // Being given back on the game thread this moment: started once.
        retrying = g_retrying.contains(key);
        if (!retrying) {
          // Run now: the one refused on its way is not tried again.
          g_postponed.Started(key);
          firstOwn = g_ownScenes.insert({HashOf(path), nodeId}).second;
        }
      }
      if (!retrying)
        ++g_passed;
    }
    if (retrying)
      return kRefused;
    if (firstOwn) {
      const auto conversation = conversations::KindOf(scene);
      log::Info("quest: a side character's conversation starts for our V (scene {:#x} {}, {}{})",
                scene, SceneName(scene), conversations::Name(conversation),
                conversation == conversations::Kind::Mixed ? ", its quest options closed" : "");
    }
    return Run(phase, node, context, socket, outputs);
  }
  const auto hash = HashOf(path);
  const auto depth = path.size();
  const bool held = story::HeldFrozen(owner, kind);
  // Why a conversation (dropped, not held) is refused: the host's world
  // leads (3: as the regions have it now, the script's word not caught up
  // with a move; 4: our V just jumped, its body held where it was), a
  // quest's, its options not closed (yet: they load as the freeze starts).
  const std::uint8_t reason = lagged && Regions::Get().Held()                              ? 4
                              : lagged                                                     ? 3
                              : held || kind == story::FrozenNode::OwnConversation         ? 0
                              : conversations::KindOf(scene) == conversations::Kind::Quest ? 1
                                                                                           : 2;
  bool firstOfPhase = false, overflowed = false, firstQuiet = false, ended = false;
  bool postponed = false;
  // Its node's instance now, kept with the signal (story::GiveBackStill).
  std::uint64_t instance = 0;
  const bool instanceRead =
      NodeInstanceOf(reinterpret_cast<std::uintptr_t>(context), nodeId, instance);
  {
    std::lock_guard _(g_lock);
    // The freeze ended since the check above (SetQuestFreeze, DropQuestFreeze
    // on the game thread, this node on a job thread): its held list is
    // emptied already, and a signal kept now outlived it into the next
    // freeze, given back at that one's end (another world's, another
    // session's: the node ran twice). Their flip comes before their lock, so
    // under it the flag is theirs: the node runs.
    ended = !g_active.load(std::memory_order_relaxed);
    if (!ended)
      ++g_refused;
    // (A node classed by the phase it starts said so as it was met.)
    firstOfPhase = !ended && held && !byStart && g_frozenPhases.insert(hash).second;
    // Kept once per signal: the engine wakes some nodes (scenes, phones)
    // again and again while they wait.
    auto key = std::make_tuple(path, nodeId, socketName);
    if (ended) {
      // (Run below, outside the lock.)
    } else if (!held && reason == 4) {
      // On its way: waits for our V to be back (RetryPostponed).
      postponed = g_postponed.Refused(
          {path, nodeId},
          {{path, nodeId, socketName, gig, activity, instance, instanceRead}, scene, hash});
      if (!postponed)
        ++g_repeats;
    } else if (!held) {
      ++g_dropped;
      firstQuiet = g_quietScenes.insert({hash, nodeId, reason}).second;
    } else if (g_heldKeys.contains(key)) {
      ++g_repeats;
    } else if (g_held.size() >= kMaxHeld) {
      overflowed = !std::exchange(g_overflow, true);
    } else {
      g_heldKeys.insert(key);
      g_held.push_back(
          {std::move(path), nodeId, socketName, gig, activity, instance, instanceRead});
    }
  }
  if (ended)
    return Run(phase, node, context, socket, outputs);
  if (reason == 1 || reason == 2)
    NoteRefusedConversation(scene); // a shop's: our V told at its vendor (Vendors.reds)
  if (firstOfPhase)
    log::Debug("quest: freezing {} phase {:#x} (resource {:#x}, depth {}, node {})",
               gig                          ? "gig"
               : activity                   ? "open-world activity"
               : owner == Owner::Characters ? "side characters' story in a"
                                            : "story",
               hash, ResourceOf(phaseAddress), depth, nodeId);
  if (postponed)
    log::Info("quest: a side character's conversation waits for our V (phase {:#x} node {}, "
              "scene {:#x} {}): our V is on its way (a move of ours or a teleport, its body held "
              "where it was): tried again once it is back, if its world leads where it landed",
              hash, nodeId, scene, SceneName(scene));
  if (firstQuiet)
    log::Info("quest: a side character's conversation is not started for our V (phase {:#x} "
              "node {}, scene {:#x} {}): {}",
              hash, nodeId, scene, SceneName(scene),
              reason == 0 ? "the host's world leads here (the character is the host's)"
              : reason == 3
                  ? "the host's world leads here (the character is the host's: our V came "
                    "beside the host's, the regions say so before our open world's tick)"
              : reason == 1 ? "a quest's"
                            : "its quest options are not closed here");
  if (overflowed) {
    log::Error("quest: more than {} signals held: the guest's own story lost some, its leave "
               "must reload its last save",
               kMaxHeld);
    Degradations::Get().Fallback("quest signals dropped",
                                 "more signals held than there is room for: the guest's own "
                                 "story lost some");
  }
  return kRefused;
}

bool LayoutOk() {
  if (!g_layoutChecked.exchange(true)) {
    // Every check, so the log names each mismatch at once (sizes from RTTI,
    // measured on 2.51).
    const auto f = feature::kQuestNodes;
    bool ok = ClassSizeIs(f, "questPhaseInstance", kPhaseSize);
    ok = ClassSizeIs(f, "CResource", kResourceSize) && ok;
    ok = ClassSizeIs(f, "questNodeDefinition", kNodeSize) && ok;
    ok = ClassSizeIs(f, "questQuestsSystem", kSystemSize) && ok;
    g_layoutOk = ok;
    if (!ok)
      log::Error("quest: questPhaseInstance, CResource, questNodeDefinition or questQuestsSystem "
                 "differ from 2.51: the quest freeze is off (no story sync for a guest)");
  }
  return g_layoutOk;
}

// The game's quests system (RTTI: questQuestsSystem).
void *QuestsSystem() {
  auto *engine = RED4ext::CGameEngine::Get();
  auto *type = RED4ext::CRTTISystem::Get()->GetClass("questIQuestsSystem");
  if (!engine || !engine->framework || !engine->framework->gameInstance || !type)
    return nullptr;
  return engine->framework->gameInstance->GetSystem(type);
}

// The root phase's ExecutePath, when its vtable holds one of the two
// functions measured on 2.51 in that slot; null (and the freeze off) when not.
ExecutePathFn ExecutePathOf(void *root) {
  std::uintptr_t vtable = 0, target = 0;
  if (ReadAt(reinterpret_cast<std::uintptr_t>(root), vtable) && InGameImage(vtable) &&
      ReadAt(vtable + kExecutePathSlot * sizeof(void *), target) && target &&
      (target == g_rootExecutePath || target == g_phaseExecutePath))
    return reinterpret_cast<ExecutePathFn>(target);
  g_replayOk = false;
  FeatureOff(feature::kQuestFreeze,
             std::format("the root phase's vtable slot +0x{:X} holds {:#x}, not the function "
                         "measured on 2.51",
                         kExecutePathSlot * sizeof(void *), target));
  return nullptr;
}

// Gives one held signal back to its phase. Game thread, under the quests
// system's lock. 0 when given; when the engine's context is not the one
// measured, the offset it wrote at past its end (nothing given then).
std::size_t Replay(void *system, void *root, ExecutePathFn executePath, const Held &held) {
  alignas(16) std::array<std::byte, kContextSize + kContextGuard> context{};
  std::memset(context.data() + kContextSize, static_cast<int>(kGuardByte), kContextGuard);
  g_createContext(system, context.data(), 1, 0, -1, -1);
  for (std::size_t i = kContextSize; i < context.size(); ++i)
    if (context[i] != kGuardByte)
      return i;
  RED4ext::DynArray<std::uint16_t> path;
  for (const auto id : held.phase)
    path.PushBack(id);
  RED4ext::DynArray<std::array<std::byte, 16>> outputs; // QuestNodeSocket[]
  t_giving = &held;
  executePath(root, context.data(), &path, held.node, held.socket, &outputs);
  t_giving = nullptr;
  // The engine's own teardown of what CreateContext and the run allocated.
  // (A context found larger than measured, above, is left as it is: the
  // freeze turns off.)
  g_destroyContext(context.data());
  return 0;
}
// Gives held signals back to their phases, in the order they came. Game
// thread. Answers how many (-1: no quests system).
int GiveBack(const std::vector<Held> &held) {
  auto *system = QuestsSystem();
  void *root = nullptr;
  if (system)
    ReadAt(reinterpret_cast<std::uintptr_t>(system) + kSystemRoot, root);
  if (!root) {
    log::Error("quest: no quests system: {} held signals dropped", held.size());
    Degradations::Get().Fallback("quest signals dropped", "no quests system to give them back to");
    g_lostSignals = !held.empty() || g_lostSignals;
    return -1;
  }
  const auto executePath = g_replayOk.load() ? ExecutePathOf(root) : nullptr;
  if (!executePath) {
    log::Error("quest: this game's quest phases are not laid out as on 2.51: {} held signals "
               "dropped, the guest's own story must reload its last save",
               held.size());
    Degradations::Get().Fallback("quest signals dropped",
                                 "the quest phases are not laid out as on 2.51");
    g_lostSignals = !held.empty() || g_lostSignals;
    return -1;
  }
  auto *lock = reinterpret_cast<RED4ext::SharedSpinLock *>(
      reinterpret_cast<std::uintptr_t>(system) + kSystemLock);
  int given = 0;
  const auto ranBefore = g_ranMeanwhile;
  std::uint64_t onInstance = 0, onNone = 0, unread = 0;
  for (const auto &signal : held)
    ++(!signal.read ? unread : signal.instance ? onInstance : onNone);
  g_heldOnInstance += onInstance;
  g_heldOnNone += onNone;
  g_heldUnread += unread;
  log::Debug("quest: {} held signal(s) to give back: {} held on a node instance, {} on none, {} "
             "not read (so far {}, {}, {})",
             held.size(), onInstance, onNone, unread, g_heldOnInstance, g_heldOnNone, g_heldUnread);
  t_replaying = true;
  // (The engine's own lock, as its callers hold it; none of ours.)
  lock->Lock();
  std::size_t overrun = 0;
  for (const auto &signal : held) {
    overrun = Replay(system, root, executePath, signal);
    if (overrun)
      break;
    ++given;
  }
  lock->Unlock();
  t_replaying = false;
  if (const auto ran = g_ranMeanwhile - ranBefore)
    log::Info("quest: {} held signal(s) not given back: their node ran since, by the engine's own "
              "signal (its instance not the one it was held on)",
              ran);
  if (std::exchange(g_instanceUnread, false)) {
    g_replayOk = false;
    FeatureOff(feature::kQuestFreeze,
               "a held signal's node instance was not read (the quest context's phase stack, "
               "+0x330 and +0xF8): given back unchecked, the freeze is off");
  }
  if (overrun) {
    g_lostSignals = true;
    g_replayOk = false;
    FeatureOff(feature::kQuestFreeze,
               std::format("the quest context is larger than the 0x{:X} bytes measured on 2.51 "
                           "(written at +0x{:X})",
                           kContextSize, overrun));
    log::Error("quest: {} of {} held signals not given back: the guest's own story must reload "
               "its last save",
               held.size() - given, held.size());
  }
  return given;
}
} // namespace

void SetFreezePhases(const std::vector<std::string> &world, const std::vector<std::string> &gigs,
                     const std::vector<std::string> &activities,
                     const std::vector<std::string> &quests) {
  const auto hashes = [](const std::vector<std::string> &paths) {
    std::set<std::uint64_t> out;
    for (const auto &path : paths)
      out.insert(RED4ext::ResourcePath(path.c_str()).hash);
    return out;
  };
  auto allowed = hashes(world), gig = hashes(gigs), activity = hashes(activities),
       quest = hashes(quests);
  std::set<std::uint64_t> characters;
  for (const auto *path : kCharacters)
    characters.insert(RED4ext::ResourcePath(path).hash);
  std::lock_guard _(g_lock);
  g_allowed = std::move(allowed);
  g_gigs = std::move(gig);
  g_activityPhases = std::move(activity);
  g_characterPhases = std::move(characters);
  g_questPhases = std::move(quest);
}

bool InstallQuestFreeze(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle,
                        bool freeze) {
  g_freezeAllowed = freeze;
  g_target = Find<void *>(feature::kQuestNodes, "the quest phase's ExecuteNode", kExecuteNode);
  if (!g_target) {
    FeatureOff(feature::kQuestFreeze, "no quest node hook");
    return false;
  }
  if (!sdk->hooking->Attach(handle, g_target, reinterpret_cast<void *>(&Detour),
                            reinterpret_cast<void **>(&g_original))) {
    FeatureOff(feature::kQuestNodes, "could not hook ExecuteNode");
    FeatureOff(feature::kQuestFreeze, "no quest node hook");
    g_target = nullptr;
    return false;
  }
  log::Info(
      "quest: node hook in ({})",
      freeze ? std::format("freeze available, {} open-world phases keep running", g_allowed.size())
             : "observing scenes only: tandem.ini quest_freeze = on for the freeze");
  return true;
}

void RemoveQuestFreeze(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle) {
  g_active = false;
  if (g_target)
    sdk->hooking->Detach(handle, g_target);
  g_target = nullptr;
}

bool InstallSceneNoReturn(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle) {
  const auto f = feature::kStoryNoReturn;
  // A missing hash turns the feature off by itself, saying which.
  const auto at = FindAddress(f, "scnQuestNode's run of its quest node", kSceneQuestNode);
  if (!at)
    return false;
  if (std::memcmp(reinterpret_cast<const void *>(at), kSceneQuestNodeStart,
                  sizeof(kSceneQuestNodeStart)) != 0) {
    std::string seen;
    for (std::size_t i = 0; i < sizeof(kSceneQuestNodeStart); ++i)
      seen += std::format("{:02x}", reinterpret_cast<const std::uint8_t *>(at)[i]);
    log::Error("quest: scnQuestNode's slot +0x{:X} differs from 2.51 (exe+0x{:X}: {})",
               kSceneQuestNodeSlot * 8,
               at - reinterpret_cast<std::uintptr_t>(GetModuleHandleW(nullptr)), seen);
    FeatureOff(f, "a scene's own quest nodes run by code that differs from 2.51: Phantom "
                  "Liberty's point of no return (a scene's checkpoint) is not told to the guests");
    return false;
  }
  g_sceneTarget = reinterpret_cast<void *>(at);
  if (!sdk->hooking->Attach(handle, g_sceneTarget, reinterpret_cast<void *>(&SceneNodeDetour),
                            reinterpret_cast<void **>(&g_sceneOriginal))) {
    FeatureOff(f, "could not hook a scene's quest nodes: Phantom Liberty's point of no return "
                  "(a scene's checkpoint) is not told to the guests");
    g_sceneTarget = nullptr;
    return false;
  }
  log::Info("quest: scene node hook in (a scene's checkpoint flagged pointOfNoReturn is seen)");
  return true;
}

void RemoveSceneNoReturn(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle) {
  g_sceneNodeClass = nullptr;
  if (g_sceneTarget)
    sdk->hooking->Detach(handle, g_sceneTarget);
  g_sceneTarget = nullptr;
}

std::uint64_t SceneQuestNodesSeen() { return g_sceneNodes.load(std::memory_order_relaxed); }

bool SceneNoReturnOn() {
  return g_sceneNodeClass.load(std::memory_order_relaxed) && FeatureIsOn(feature::kStoryNoReturn);
}

namespace {
// The checkpoint's class and flag by RTTI (ObserveNoReturn), whatever the
// role: the host's game tells its guests, a guest's is never asked.
void CheckNoReturn(bool nodes) {
  const auto f = feature::kStoryNoReturn;
  if (!nodes) {
    FeatureOff(f, "the quest node hook's layouts differ from 2.51: no checkpoint is seen");
    return;
  }
  auto *type = RED4ext::CRTTISystem::Get()->GetClass("questCheckpointNodeDefinition");
  const auto *flag = type ? type->GetProperty("pointOfNoReturn") : nullptr;
  if (!flag || !flag->type || flag->type->GetName() != RED4ext::CName("Bool") ||
      flag->valueOffset == 0) {
    FeatureOff(f, "no RTTI field questCheckpointNodeDefinition.pointOfNoReturn (Bool): the host's "
                  "point of no return is told to its guests only by the rewards prompt after an "
                  "ending");
    return;
  }
  g_noReturnFlag = flag->valueOffset;
  g_checkpointClass = type;
  // A scene's own checkpoint (Phantom Liberty's), through the scene node hook
  // (not in: its install said why, or tandem.ini left the story's hooks out).
  // Off (its field elsewhere): turned off, the phase's checkpoint still seen.
  if (g_sceneTarget && PropertyAt(f, "scnQuestNode", "questNode", kSceneQuestNodeField))
    g_sceneNodeClass = RED4ext::CRTTISystem::Get()->GetClass("scnQuestNode");
  FeatureOn(f);
}
} // namespace

const char *TakeNoReturnCheckpoint() {
  if (!g_noReturnPassed.exchange(false, std::memory_order_relaxed))
    return nullptr;
  const char *where = g_noReturnWhere.load(std::memory_order_relaxed);
  return where ? where : kInPhase;
}

namespace {
std::uintptr_t Follow(std::uintptr_t entry) { return CodeOf(entry); }
bool CodeIs(std::uintptr_t at, const std::uint8_t *expected, std::size_t size) {
  std::array<std::uint8_t, 32> code{};
  return at && size <= code.size() &&
         CopyOut(reinterpret_cast<const void *>(at), code.data(), size) &&
         std::equal(expected, expected + size, code.begin());
}
// The running phases' tree (RunningPhases, the gigs done apart): the root's
// children and a phase's where 2.51 keeps them, by the two instructions
// measured.
void CheckPhaseTree(bool nodes) {
  const auto f = feature::kQuestPhaseTree;
  if (!nodes) {
    FeatureOff(f, "the quest node hook's layouts differ from 2.51: the gigs done apart are "
                  "learnt as their nodes run");
    return;
  }
  const auto walk =
      Follow(FindAddress(f, "the quests system's walk of the root's phases", kRootChildrenWalk));
  const auto constructor =
      Follow(FindAddress(f, "the quest phase's constructor", kPhaseConstructor));
  if (!walk || !constructor)
    return; // turned off by FindAddress
  if (!CodeIs(walk + kRootChildrenAt, kRootChildren.data(), kRootChildren.size()) ||
      !CodeIs(constructor + kPhaseChildrenAt, kPhaseChildrenInit.data(),
              kPhaseChildrenInit.size())) {
    FeatureOff(f, "a quest phase's children are not where 2.51 keeps them: the gigs done apart "
                  "are learnt as their nodes run");
    return;
  }
  FeatureOn(f);
}
} // namespace

namespace {
// The quest trace's journal lines (RTTI): the journal node's kind, each
// kind's journal path field, the path's text and class. Logged when not
// all are there: the trace then names phases only (a developer's tool;
// nothing of the game's or the session's changes).
void CheckJournalTrace() {
  auto *rtti = RED4ext::CRTTISystem::Get();
  const auto property = [&](const char *type, const char *name) -> const RED4ext::CProperty * {
    auto *found = rtti->GetClass(type);
    return found ? found->GetProperty(name) : nullptr;
  };
  const auto *type = property("questJournalNodeDefinition", "type");
  const auto *realPath = property("gameJournalPath", "realPath");
  const auto *className = property("gameJournalPath", "className");
  JournalOffsets journal{};
  journal.node = rtti->GetClass("questJournalNodeDefinition");
  std::string missing;
  const RED4ext::CName pathType("handle:gameJournalPath");
  std::size_t kinds = 0;
  for (std::size_t i = 0; i < std::size(kJournalKinds); ++i) {
    auto *kind = rtti->GetClass(kJournalKinds[i]);
    const auto *path = kind ? kind->GetProperty("path") : nullptr;
    if (!path || !path->type || path->type->GetName() != pathType) {
      missing += std::format("{}{}.path", missing.empty() ? "" : ", ", kJournalKinds[i]);
      continue;
    }
    journal.kinds[i] = {kind, path->valueOffset};
    ++kinds;
  }
  if (!journal.node || !type || !realPath || !className || kinds == 0) {
    log::Error("quest trace: the journal nodes' layout is not the one measured (RTTI: "
               "questJournalNodeDefinition.type, gameJournalPath.realPath and className, a "
               "journal kind's path): the trace names phases only");
    return;
  }
  journal.type = type->valueOffset;
  journal.realPath = realPath->valueOffset;
  journal.className = className->valueOffset;
  g_journal = journal;
  if (!missing.empty())
    log::Warn("quest trace: journal kinds without their path field, not named: {}", missing);
}
} // namespace

bool CheckQuests() {
  // Not installed (tandem.ini): said by the plugin's startup, nothing to check.
  if (!g_target)
    return false;
  const bool nodes = LayoutOk();
  CheckJournalTrace();
  if (nodes)
    FeatureOn(feature::kQuestNodes);
  CheckPhaseTree(nodes);
  CheckNoReturn(nodes);
  if (!g_freezeAllowed) {
    FeatureSwitchedOff(feature::kQuestFreeze, "tandem.ini quest_freeze = off");
    return nodes;
  }
  // The freeze gives its held signals back through these: without them it
  // must not start.
  const auto f = feature::kQuestFreeze;
  g_createContext = Find<CreateContextFn>(f, "QuestsSystem::CreateContext", kCreateContext);
  g_destroyContext = Find<DestroyContextFn>(f, "the quest context's teardown", kDestroyContext);
  g_nodeInstance = Find<NodeInstanceFn>(f, "a quest phase's node instance lookup", kNodeInstance);
  g_rootExecutePath = FindAddress(f, "the root phase's ExecutePath", kRootExecutePath);
  g_phaseExecutePath = FindAddress(f, "the quest phase's ExecutePath", kPhaseExecutePath);
  const bool replay = g_createContext && g_destroyContext && g_nodeInstance && g_rootExecutePath &&
                      g_phaseExecutePath;
  // The side characters' nodes that write the story and their scenes, told
  // by class: without them their journal, phone and map pins would run on
  // a frozen guest, and their dialogues start for its V.
  auto *rtti = RED4ext::CRTTISystem::Get();
  std::string missing;
  for (std::size_t i = 0; i < std::size(kStoryWriters); ++i) {
    g_storyWriters[i] = rtti->GetClass(kStoryWriters[i]);
    if (!g_storyWriters[i])
      missing += std::format("{}{}", missing.empty() ? "" : ", ", kStoryWriters[i]);
  }
  for (std::size_t i = 0; i < std::size(kConversations); ++i) {
    g_conversations[i] = rtti->GetClass(kConversations[i]);
    if (!g_conversations[i])
      missing += std::format("{}{}", missing.empty() ? "" : ", ", kConversations[i]);
  }
  g_finishUnchecked = rtti->GetClass(kFinishUnchecked);
  if (!g_finishUnchecked)
    missing += std::format("{}{}", missing.empty() ? "" : ", ", kFinishUnchecked);
  g_characterGate = rtti->GetClass(kCharacterGate);
  if (!g_characterGate)
    missing += std::format("{}{}", missing.empty() ? "" : ", ", kCharacterGate);
  g_phaseNode = rtti->GetClass(kPhaseNode);
  const auto *started = g_phaseNode ? g_phaseNode->GetProperty("phaseResource") : nullptr;
  g_phaseNodeResource = started ? started->valueOffset : 0;
  if (!g_phaseNodeResource)
    missing += std::format("{}{}.phaseResource", missing.empty() ? "" : ", ", kPhaseNode);
  // The routers' (story::Router): the gating classes and the graphs' fields,
  // each looked up by name. One missing: the router rule is off by its own
  // id (`quest routers`), the freeze stays: what a router starts then waits
  // as the story's (Dogtown's open world on a guest).
  std::string noRouter;
  for (std::size_t i = 0; i < story::kGatingNodes.size(); ++i) {
    g_gating[i] = rtti->GetClass(story::kGatingNodes[i].data());
    if (!g_gating[i])
      noRouter += std::format("{}{}", noRouter.empty() ? "" : ", ", story::kGatingNodes[i]);
  }
  const auto offsetOf = [&](const char *cls, const char *prop) -> std::uint32_t {
    auto *type = rtti->GetClass(cls);
    const auto *field = type ? type->GetProperty(prop) : nullptr;
    if (!field)
      noRouter += std::format("{}{}.{}", noRouter.empty() ? "" : ", ", cls, prop);
    return field ? field->valueOffset : 0;
  };
  g_resourceGraph = offsetOf("graphGraphResource", "graph");
  g_graphNodes = offsetOf("graphGraphDefinition", "nodes");
  g_phaseGraph = offsetOf(kPhaseNode, "phaseGraph");
  if (noRouter.empty()) {
    g_routers = true;
    FeatureOn(feature::kQuestRouters);
  } else {
    FeatureOff(feature::kQuestRouters,
               std::format("no RTTI class or field {}: no phase is read as a router, Dogtown's "
                           "open world waits on a frozen guest",
                           noRouter));
  }
  if (!nodes)
    FeatureOff(f, "the quest node hook's layouts differ from 2.51");
  else if (!missing.empty())
    FeatureOff(f, std::format("no RTTI class {}: a frozen guest's side characters would write "
                              "its story or talk to its V, a held finish be given back to no "
                              "node instance, or their gates run as its V is on its way",
                              missing));
  else if (replay)
    FeatureOn(f);
  g_replayOk = nodes && replay && missing.empty();
  return g_replayOk;
}

bool QuestFreezeAvailable() {
  return g_target && g_freezeAllowed && LayoutOk() && g_replayOk.load();
}

bool QuestFrozen() { return g_active.load(); }

bool SetQuestFreeze(bool on) {
  if (on) {
    if (!QuestFreezeAvailable())
      return false;
    if (!g_active.exchange(true)) {
      g_lostSignals = false;
      log::Info("quest: own quests frozen");
    }
    return true;
  }
  if (!g_active.exchange(false))
    return false;

  std::vector<Held> held;
  bool overflow = false;
  {
    std::lock_guard _(g_lock);
    held = std::exchange(g_held, {});
    g_heldKeys.clear();
    overflow = std::exchange(g_overflow, false);
    g_frozenPhases.clear();
    g_quietScenes.clear();
    g_ownScenes.clear();
    g_postponed.Clear(); // conversations are never held past a freeze
    g_startNodes.clear();
  }
  ReopenConversations();
  ReopenStoryChoices();
  const int given = GiveBack(held);
  if (given < 0)
    return false;
  log::Info("quest: own quests resumed ({} held signals given back{})", given,
            overflow ? ", some were lost" : "");
  return true;
}

int DropQuestFreeze() {
  if (!g_active.exchange(false))
    return 0;
  std::size_t dropped = 0;
  {
    std::lock_guard _(g_lock);
    dropped = std::exchange(g_held, {}).size();
    g_heldKeys.clear();
    g_overflow = false;
    g_frozenPhases.clear();
    g_quietScenes.clear();
    g_ownScenes.clear();
    g_postponed.Clear();
    g_startNodes.clear();
  }
  ReopenConversations();
  ReopenStoryChoices();
  g_lostSignals = false;
  log::Info("quest: own quests' freeze ends, {} held signals dropped (our own save loads next)",
            dropped);
  return static_cast<int>(dropped);
}

void SetQuestGrouped(bool grouped) {
  if (g_grouped.exchange(grouped) == grouped)
    return;
  log::Info("quest: {} the host: our gigs {}", grouped ? "grouped with" : "apart from",
            grouped ? "wait" : "run");
  if (grouped || !g_active.load())
    return;
  // Apart again: the gig signals held while grouped go back to their phases.
  std::vector<Held> gigs;
  {
    std::lock_guard _(g_lock);
    std::vector<Held> kept;
    for (auto &held : g_held) {
      if (held.gig)
        g_heldKeys.erase(std::make_tuple(held.phase, held.node, held.socket));
      (held.gig ? gigs : kept).push_back(std::move(held));
    }
    g_held = std::move(kept);
  }
  if (!gigs.empty())
    log::Info("quest: {} held gig signals given back", GiveBack(gigs));
}

bool QuestGrouped() { return g_grouped.load(); }

void SetActivitiesGrouped(bool grouped) {
  if (g_activitiesGrouped.exchange(grouped) == grouped)
    return;
  log::Info("quest: our open-world activities {}",
            grouped ? "wait (the host's world leads where we stand)" : "run (ours lead here)");
  if (grouped || !g_active.load())
    return;
  // Ours lead again: the activity signals held meanwhile go back.
  std::vector<Held> activities;
  {
    std::lock_guard _(g_lock);
    std::vector<Held> kept;
    for (auto &held : g_held) {
      if (held.activity)
        g_heldKeys.erase(std::make_tuple(held.phase, held.node, held.socket));
      (held.activity ? activities : kept).push_back(std::move(held));
    }
    g_held = std::move(kept);
  }
  if (!activities.empty())
    log::Info("quest: {} held open-world activity signals given back", GiveBack(activities));
}

bool ActivitiesGrouped() { return g_activitiesGrouped.load(); }

void RetryPostponed(std::uint64_t nowUs) {
  if (!g_active.load())
    return;
  auto &regions = Regions::Get();
  // Landed, the leads agreed: the side characters' gates that waited run.
  if (g_gateWaits.load() && !regions.GateWaits(true, !g_activitiesGrouped.load()))
    log::Info("quest: the side characters' gates waited while our V was on its way or whose "
              "world leads was changing ({} wake(s) refused): they run now",
              g_gateWaits.exchange(0));
  {
    std::lock_guard _(g_lock);
    if (!g_postponed.Size())
      return;
  }
  // (Read outside our lock: the regions take their own.)
  const bool onItsWay = regions.Held();
  const bool ownLeads = !g_activitiesGrouped.load() && regions.OwnLeadsNow();
  const float apart = regions.HostApart();
  elsewhere::Postponed<WaitKey, Waiting>::Due due;
  std::vector<Held> signals;
  {
    std::lock_guard _(g_lock);
    due = g_postponed.Take(onItsWay, nowUs, ownLeads, apart);
    g_dropped += due.drop.size();
    for (const auto &waiting : due.start) {
      g_retrying.insert({waiting.signal.phase, waiting.signal.node});
      g_ownScenes.insert({waiting.hash, waiting.signal.node});
      signals.push_back(waiting.signal);
    }
    g_retried += due.start.size();
  }
  for (const auto &waiting : due.drop)
    log::Info("quest: a side character's conversation is not started for our V (phase {:#x} "
              "node {}, scene {:#x} {}): the host's world leads here (where our V landed: it "
              "waited while our V was on its way)",
              waiting.hash, waiting.signal.node, waiting.scene, SceneName(waiting.scene));
  for (const auto &waiting : due.start) {
    const auto conversation = conversations::KindOf(waiting.scene);
    log::Info("quest: a side character's conversation starts for our V (scene {:#x} {}, {}{}): "
              "tried again, our V back with its body (phase {:#x} node {})",
              waiting.scene, SceneName(waiting.scene), conversations::Name(conversation),
              conversation == conversations::Kind::Mixed ? ", its quest options closed" : "",
              waiting.hash, waiting.signal.node);
  }
  if (signals.empty())
    return;
  GiveBack(signals); // (says itself what it could not give back)
  std::lock_guard _(g_lock);
  g_retrying.clear();
}

void SetPhaseNotes(bool on) {
  // (The notes read the phase by offset: only on the measured layout.)
  on = on && LayoutOk();
  g_phaseNotes = on;
  if (!on) {
    std::lock_guard _(g_phaseLock);
    g_phaseSeen.clear();
  }
}

std::vector<std::uint64_t> RecentPhases(std::uint32_t maxAgeMs) {
  std::vector<std::uint64_t> out;
  const auto now = NowMs();
  std::lock_guard _(g_phaseLock);
  for (const auto &[resource, at] : g_phaseSeen)
    if (now - at <= maxAgeMs)
      out.push_back(resource);
  return out;
}

void SetQuestTrace(bool on) {
  if (on && !g_journal.node)
    log::Warn("quest trace: journal node layout not found by RTTI at startup: phases only");
  {
    std::lock_guard _(g_lock);
    g_tracedPhases.clear();
    g_tracedNodes.clear();
  }
  g_trace = on && g_target != nullptr && LayoutOk();
  log::Info("quest trace: {}", g_trace ? "on" : g_target ? "off" : "no hook (scene_privacy off?)");
}

namespace {
// The phases running now, from the quests system's root down through each
// phase's children (their node paths and resources). Mismatch, nothing
// kept, when the tree is not as measured: a child whose path is not its
// parent's and one id, a size past the bounds, an unreadable entry.
// Guarded reads, no lock: a tree changing under the read fails the same
// check, and what is read only ever confirms a gig phase whose resource is
// the files' one.
enum class TreeRead : std::uint8_t { Read, NoSystem, Mismatch };
TreeRead RunningPhases(std::vector<std::pair<Path, std::uint64_t>> &out, std::string &why) {
  auto *system = QuestsSystem();
  std::uintptr_t root = 0, vtable = 0;
  if (!system || !ReadAt(reinterpret_cast<std::uintptr_t>(system) + kSystemRoot, root) || !root)
    return TreeRead::NoSystem;
  if (!ReadAt(root, vtable) || !InGameImage(vtable)) {
    why = "its root phase is not an engine object";
    return TreeRead::Mismatch;
  }
  std::vector<std::pair<std::uintptr_t, Path>> todo{{root, {}}};
  while (!todo.empty()) {
    auto [phase, path] = std::move(todo.back());
    todo.pop_back();
    if (!path.empty())
      out.emplace_back(path, ResourceOf(phase));
    ArrayHead children{};
    if (!ReadAt(phase + kPhaseChildren, children) || children.size > kMaxRunning ||
        children.size > children.capacity) {
      why = std::format("phase {} has no children array where measured", Dotted(path));
      return TreeRead::Mismatch;
    }
    for (std::uint32_t i = 0; i < children.size; ++i) {
      std::uintptr_t child = 0;
      Path childPath;
      if (!ReadAt(children.entries + i * kHandleSize, child) || !child ||
          !ReadPath(child, childPath) || childPath.size() != path.size() + 1 ||
          !IsPrefix(path, childPath)) {
        why = std::format("a child of phase {} is not a phase under it", Dotted(path));
        return TreeRead::Mismatch;
      }
      if (out.size() + todo.size() >= kMaxRunning) {
        why = std::format("more than {} phases", kMaxRunning);
        return TreeRead::Mismatch;
      }
      todo.emplace_back(child, std::move(childPath));
    }
  }
  return TreeRead::Read;
}

// The running phases given to own::ApartGigs once the set is told: the gig
// roots learnt and the gig phases running now confirmed without waiting for
// one of their nodes to run. Game thread.
void LearnRunning() {
  if (!FeatureIsOn(feature::kQuestPhaseTree))
    return; // said by the feature: learnt as their nodes run
  std::vector<std::pair<Path, std::uint64_t>> running;
  std::string why;
  const auto read = RunningPhases(running, why);
  if (read == TreeRead::NoSystem) {
    log::Info("quest: gigs done apart: no quests system yet: their roots and phases are learnt "
              "as their nodes run");
    return;
  }
  if (read == TreeRead::Mismatch) {
    FeatureOff(feature::kQuestPhaseTree,
               std::format("the running quest phases are not laid out as on 2.51 ({}): the gigs "
                           "done apart are learnt as their nodes run",
                           why));
    return;
  }
  std::vector<own::ApartGigs::Met> met;
  met.reserve(running.size());
  for (const auto &[path, resource] : running)
    met.push_back({path, resource});
  own::ApartGigs::Learnt learnt;
  std::size_t roots = 0;
  {
    std::lock_guard _(g_apartLock);
    learnt = g_apart.Learn(met);
    if (!learnt.roots.empty() || !learnt.confirmed.empty())
      g_apartSeen.clear(); // earlier verdicts did not know them
    roots = g_apart.RootsMet();
  }
  for (const auto &root : learnt.roots)
    SayRoot(root.resource, Path(root.path.begin(), root.path.end()));
  for (const auto &answer : learnt.confirmed) {
    Path at;
    for (const auto &[path, resource] : running)
      if (resource == answer.seen && path.size() > at.size())
        at = path;
    SayConfirmed(answer, at.empty() ? std::string("its path") : Dotted(at));
  }
  log::Info("quest: gigs done apart: {} running phase(s) read, {} gig root(s) known, {} gig "
            "phase(s) found running",
            running.size(), roots, learnt.confirmed.size());
}
} // namespace

ApartGigsSet SetApartGigs(const std::vector<std::string> &ids) {
  ApartGigsSet out;
  out.on = g_target && LayoutOk();
  std::vector<std::string_view> views(ids.begin(), ids.end());
  {
    std::lock_guard _(g_apartLock);
    for (const auto unknown : g_apart.Set(out.on ? views : std::vector<std::string_view>{}))
      out.unknown.emplace_back(unknown);
    g_apartSeen.clear();
    out.gigs = g_apart.Gigs();
    g_apartOn = !g_apart.Empty();
  }
  if (!out.on)
    out.unknown.clear();
  else if (g_apartOn)
    LearnRunning();
  return out;
}

std::string ApartGigsReport() {
  std::lock_guard _(g_apartLock);
  return std::format("gigs done apart: {} standing here, {} root(s) met, {} phase(s) refused, {} "
                     "node(s) refused",
                     g_apart.Gigs(), g_apart.RootsMet(), g_apart.Confirmed(), g_apartRefused);
}

bool PassWorldToggles(bool on) {
  if (on && !g_toggleTypes.manager) {
    auto *rtti = RED4ext::CRTTISystem::Get();
    WorldToggleTypes types{.manager = rtti->GetClass("questWorldDataManagerNodeDefinition"),
                           .show = rtti->GetClass("questShowWorldNode_NodeType"),
                           .variant = rtti->GetClass("questTogglePrefabVariant_NodeType")};
    const auto *property = types.manager ? types.manager->GetProperty("type") : nullptr;
    types.type = property ? property->valueOffset : 0;
    if (!types.manager || !types.show || !types.variant || !types.type) {
      log::Warn("quest: the world data node types are not found by RTTI: the host's world nodes "
                "are not let through the freeze");
      return false;
    }
    g_toggleTypes = types;
  }
  t_worldToggles = on && g_toggleTypes.manager;
  return t_worldToggles || !on;
}

std::uint64_t WorldTogglesPassed() { return g_togglesPassed.load(); }

std::uint32_t QuestFreezeHeld() {
  std::lock_guard _(g_lock);
  return static_cast<std::uint32_t>(g_held.size());
}

bool QuestFreezeOverflowed() {
  std::lock_guard _(g_lock);
  return g_overflow || g_lostSignals;
}

std::string QuestFreezeReport() {
  std::lock_guard _(g_lock);
  return std::format(
      "quest freeze {} ({}): {} nodes refused ({} repeats, {} of characters' conversations, "
      "dropped), {} "
      "passed ({} characters' conversations started, {} of them tried again after our V's move, "
      "{} waiting for it; {} wakes of their gates waited), {} signals held, {} phases "
      "frozen, {} "
      "open-world phases met, {} gig phases, {} open-world "
      "activity phases ({}), {} side characters' phases{}; {}",
      g_active ? "on" : "off", g_grouped ? "grouped" : "apart", g_refused, g_repeats, g_dropped,
      g_passed, g_ownScenes.size(), g_retried, g_postponed.Size(), g_gateWaitsAll.load(),
      g_held.size(), g_frozenPhases.size(), g_openPrefixes.size(), g_gigPrefixes.size(),
      g_activityPrefixes.size(), g_activitiesGrouped ? "waiting" : "running",
      g_characterPrefixes.size(), g_overflow ? ", OVERFLOW" : "",
      ConversationsReport() + "; " + StoryChoicesReport());
}
} // namespace tandem::plugin::engine
