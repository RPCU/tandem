#pragma once
// The world nodes shown and the prefab variants of questWorldStateSystem
// (docs/architecture/story.md, "The host's world"; engine-knowledge §13.193,
// read offline on the 2.50 exe, again on 2.51): what the quests' questShowWorldNode and
// questTogglePrefabVariant nodes leave behind. The host reads its own; a
// guest reads its own too, to switch only what differs (Codeware's
// ToggleNode and ToggleVariant, from HostWorld.reds).
//
// Game thread only, and only after the layout check (the RTTI size, the
// system's vtable and its two setters' slots, by address-library hash);
// otherwise every read answers "unavailable" and the feature is off.

#include "tandem/hostworld.hpp"

#include <string>

namespace tandem::plugin::engine {
// At the first frame (access.hpp): the RTTI size and the hashes. The
// system's own vtable is checked at the first read.
bool CheckWorldState();
// Our world's state now, copied. False: unavailable (the feature is off) or
// the arrays changed under the read twice (none of it is used then); ten
// failed reads in a row turn the feature off (a layout not 2.51's).
bool ReadWorldState(hostworld::WorldState &out);
// One line for `cmd story world nodes`: available or why not, the sizes.
std::string WorldStateReport();
} // namespace tandem::plugin::engine
