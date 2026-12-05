#pragma once
// World node props (docs/architecture/props.md, "World nodes"; research
// devices.md §13.212, read on the 2.50 exe): the street's physics clutter is
// mostly bodies of instanced destructible mesh nodes, which have no entity.
// A node instance holds one physics proxy for all its bodies (+0x160), actor
// i for instance i; an entPhysicalBodyInterface made on that proxy and actor
// is that body's for every native the scripts use on an entity's. A node is
// named in every game by its setup's pose (props::NodeId).
//
// The instances are noted as they stream (hooks on every node's attach and
// detach, a pass-through for any other node); the bodies are read and moved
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
// At plugin load: the hooks on WorldNodeInstance_Attach and _Detach,
// checked against 2.50's code first. For the startup line.
std::string InstallNodePropHooks(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle);
void RemoveNodePropHooks(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle);
// The first frame (CheckAccess): the hooks, the RTTI sizes and offsets, the
// code that reads the proxy and the instances, the body natives' fields.
// Off: no node prop is found or held (`node props`).
void CheckNodeProps();

// Game thread. The body of instance `instance` of the node `node` in our
// world: an entPhysicalBodyInterface (null: not streamed in, no such
// instance, broken, the feature off). A dynamic mesh node has one body, a
// physical destruction node one per piece (its proxy's actors).
Red::Handle<Red::IScriptable> NodeBody(std::uint64_t node, std::uint32_t instance);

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
// has its node's own filter again and sleeps. False: no such node body.
bool NodeHold(std::uint64_t node, std::uint32_t instance, bool held);
// Game thread: break that instance the engine's way (its own hit listener,
// with an impulse past its threshold and health: its fracture effect at
// `at`, its body let go, nothing pushed). True: it broke now.
bool NodeBreak(std::uint64_t node, std::uint32_t instance, const Red::Vector4 &at);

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
