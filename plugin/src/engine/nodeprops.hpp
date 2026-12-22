#pragma once
// World node props (docs/architecture/props.md, "World nodes"; research
// devices.md §13.212, §13.312 for 2.51): the street's physics clutter is
// mostly bodies of instanced destructible mesh nodes, which have no entity.
// A node instance holds one physics proxy for all its bodies (+0x160), actor
// i for instance i; an entPhysicalBodyInterface made on that proxy and actor
// is that body's for every native the scripts use on an entity's. A node is
// named in every game by its setup's pose (props::NodeId).
//
// The instances are noted as they stream (hooks on each prop class's own
// attach and detach); the bodies are read and moved
// on the game thread only, through the body natives.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include <RED4ext/Api/v1/PluginHandle.hpp>
#include <RED4ext/Api/v1/Sdk.hpp>
#include <RedLib.hpp>

#include <cstdint>
#include <string>
#include <vector>

namespace tandem::plugin::engine {
// At plugin load: every code check (2.51's code), then the hooks on each
// prop class's own attach and detach (vtable slots 0x168, 0x170) and on the
// instanced node's hit listener. For the startup line.
std::string InstallNodePropHooks(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle);
void RemoveNodePropHooks(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle);
// The first frame (CheckAccess): the hooks, the RTTI sizes and offsets, the
// body natives.
// Off: no node prop is found or held (`node props`).
void CheckNodeProps();

// Game thread. The body of instance `instance` of the node `node` in our
// world: an entPhysicalBodyInterface (null: not streamed in, no such
// instance, broken, the feature off). A dynamic mesh node has one body, a
// physical destruction node one per piece (its proxy's actors).
Red::Handle<Red::IScriptable> NodeBody(std::uint64_t node, std::uint32_t instance);

// Game thread. Piece `piece` of an entity's entPhysicalDestructionComponent
// (`component`): its proxy's actor, the whole before its fracture, each
// piece the fracture made after (a lamp post's pole: research §13.222); an
// entPhysicalBodyInterface (null: no such piece, not that class, the
// feature off).
Red::Handle<Red::IScriptable> PieceBody(RED4ext::IScriptable *component, std::uint32_t piece);
// Game thread. How many pieces it has now (its proxy's actors: 1, the
// whole, before its fracture; 0: none, not that class, the feature off).
std::uint32_t Pieces(RED4ext::IScriptable *component);

// Game thread. How an instance of a node stands here.
enum class NodeState : std::int32_t {
  Absent = 0,    // not in our world (not streamed in, no such instance, off)
  Whole = 1,     // there, and never breaks (no destruction)
  Breakable = 2, // there, whole, destructible
  Broken = 3,
};
NodeState NodeStateOf(std::uint64_t node, std::uint32_t instance);
// Game thread: a node body held to another game's word touches nothing
// (its simulation filter zero), so that held kinematic and put in place it
// shoves and breaks nothing, itself included (props-guest 2026-12-05: a
// held bag broke the box beside it, then itself at its rest); let go, it
// has the filter it had before again (read from its shapes, feature
// `prop filters`, research devices.md §13.421; else its node's own). Held:
// call it once the body is kinematic; let go: while it still is (research
// vehicles.md §13.234). False: no such node body, or no filter known to
// put back (left as it is). A body whose shapes have filters of their own
// gets each back on its shape (§13.425).
bool NodeHold(std::uint64_t node, std::uint32_t instance, bool held);
// Game thread: why the latest NodeHold that returned false did (the step:
// no such node or part, its shapes' read and its node's filter, too many
// held, the write).
std::string NodeHoldWhy();
// Game thread: a body NodeHold held with no shape (touching nothing),
// read again once a second at most while it is held: 1 its shapes came and
// are zeroed now, -1 they came and their filters were not read (left
// colliding, the step in NodeHoldWhy), 0 nothing done (still no shape, not
// such a body, not yet a second since).
int NodeRecheck(std::uint64_t node, std::uint32_t instance);
// Game thread: a node body given back dynamic sleeps where it was put (no
// shove from what it lies on). Never on a kinematic body: PhysX sleeps and
// wakes dynamic bodies only, and its release build does not check
// (§13.234). False: no such node body.
bool NodeSleep(std::uint64_t node, std::uint32_t instance);
// Game thread: that instance takes no damage from its hits while `held`
// (held to another game's word, or being put somewhere by us), nor
// props::kShieldUs after it is let go (`held` false): its hits reach its
// listener as a wake alone (the hit listener is hooked). A break is the
// owner's (NodeBreak passes by), never our placing's (props::ShieldUntil;
// props-guest 2026-12-06). False: no such instance, or no destruction.
bool NodeShield(std::uint64_t node, std::uint32_t instance, bool held);
// Game thread: a body's velocity (an entity's or a node's
// entPhysicalBodyInterface), set by its own native SetLinearVelocity, which
// no game script declares (research devices.md §13.220). False: no such
// native here.
bool SetBodyVelocity(RED4ext::IScriptable *body, Red::Vector4 velocity);
// Game thread: a body (an entity's or a node's) asleep where it lies, by its
// own native SetIsSleeping (§13.220). Never on a kinematic body (PhysX
// sleeps dynamic bodies only, §13.234). False: no such native here.
bool SetBodySleeping(RED4ext::IScriptable *body);
// Game thread: break that instance the engine's way (its own hit listener,
// with an impulse past its threshold and health: its fracture effect at
// `at`, its body let go, nothing pushed). True: it broke now.
bool NodeBreak(std::uint64_t node, std::uint32_t instance, const Red::Vector4 &at);
// Game thread: wake that instance the engine's way, as a touch's first hit
// does (its hit listener handed no impulse: its woke bit, its idle effect
// stopped, dynamic if it turns so on an impulse; nothing pushed, no damage),
// before anything of ours moves it. `touch`: as our V's touch, which the
// scan then finds (NodeTouches); else for another game's word, not a touch
// of ours. False: no such instance (or no listener: another node class).
bool NodeWake(std::uint64_t node, std::uint32_t instance, bool touch);
// Game thread: whether the engine's fracture notice at `at`
// (gameDestructibleSpotsSystem.OnNotifyAboutFracture) is an instanced
// node's: within props::kNoticeReach of its node's place (or an instance's,
// as its sector puts them), and sent by it (props::NodesNotice: the bit gone
// from its instance's notify flags). Such a notice comes once, when an
// instance wakes or breaks (research §13.242), not a break of the world's
// geometry: a node's break is told by its name.
bool NodeNoticeAt(const Red::Vector4 &at);

// A node body as the game thread read it.
struct NodeBodyRead {
  std::uint64_t node{};
  std::uint8_t instance{};
  Red::Vector4 position{};
  float speed{};
  bool simulated{}, kinematic{};
  bool broke{}; // NodeTouches: it broke here since the last read (position: its node's)
};
// Game thread, each call a share of the streamed nodes (all within a few
// tenths of a second): the bodies physics moves near `at` (props::NodeTouched),
// and the instances that broke since the last read.
std::vector<NodeBodyRead> NodeTouches(const Red::Vector4 &at, float radius);
// (test: props nodes) every body of the nodes within `radius` of `at`, the
// nearest `most`.
std::vector<NodeBodyRead> NodeBodiesAround(const Red::Vector4 &at, float radius, std::size_t most);
// One line: on or why not, nodes and bodies streamed in, touches found.
std::string NodePropsReport();
} // namespace tandem::plugin::engine
