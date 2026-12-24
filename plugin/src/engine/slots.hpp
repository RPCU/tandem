#pragma once

// A slot added to an entity's slot component while its entity is built
// (docs/research/engine/stealth.md §13.46, game 2.50): vanilla mounts a
// grappled NPC on its holder's `grapple` slot, which neither V's templates
// nor an NPC's have. The ground for giving a puppet's body one; no script
// calls it yet (§13.46: where the mount attaches, and what is left).

#include <RED4ext/Api/v1/PluginHandle.hpp>
#include <RED4ext/Api/v1/Sdk.hpp>

#include <cstdint>
#include <string>

namespace RED4ext::ent {
struct IComponent;
}

namespace tandem::plugin::engine {
// A slot, as entSlot holds it: a name, the bone it follows and the
// transform relative to that bone.
struct BodySlot {
  std::uint64_t name = 0;
  std::uint64_t bone = 0;
  float x = 0.f, y = 0.f, z = 0.f;
  float i = 0.f, j = 0.f, k = 0.f, r = 1.f;
};

// The startup check (engine/access.cpp): entSlotComponent and entSlot laid
// out as measured; the feature "body slots" is on or off after it.
bool CheckBodySlots();

// Appends a slot to a slot component that is not attached yet (an entity
// being built: Codeware's Entity/Extract) and enters its name in the
// component's name index, which GetSlotTransform and the mounting facility
// look slots up by. "" when done (or the component has that slot already),
// else why not; nothing is changed then. The caller owns the component (its
// builder's thread).
std::string AddSlot(RED4ext::ent::IComponent *component, const BodySlot &slot);

// The startup check (engine/access.cpp) of a vehicle's seats:
// gameOccupantSlotComponent and gameOccupantSlotData laid out as measured,
// the passenger's role known; the feature "bike seat" is on or off after it.
bool CheckBikeSeat();

// Hooks the engine's lookup of a seat's data by its name (loader thread): a
// pass-through for every seat but one GiveSeat gave.
bool InstallBikeSeat(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle);
void RemoveBikeSeat(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle);

// Script tick. Gives the `OccupantSlots` of a bike in the world a passenger's
// seat (docs/architecture/vehicles.md, "On the back of a bike"): a slot on
// the bone of its seat `like`, `x` `y` `z` metres from that seat in its
// slot's own frame, answered with that seat's data (its workspot) and the
// passenger's role. "" when done (or it has that seat), else why not;
// nothing is changed then.
std::string GiveSeat(RED4ext::ent::IComponent *component, std::uint64_t name, std::uint64_t like,
                     float x, float y, float z);

// Script tick, nobody in that seat. Takes it back: the component's slots,
// names and bindings are as the game made them. "" when done (or it has
// none), else why not.
std::string TakeSeat(RED4ext::ent::IComponent *component, std::uint64_t name);

// Gives a slot component that is not attached yet a name and an id (a
// script's Clone of another, added to the entity being built as a component
// of its own). "" when done, else why not.
std::string Rename(RED4ext::ent::IComponent *component, std::uint64_t name, std::uint64_t id);
} // namespace tandem::plugin::engine
