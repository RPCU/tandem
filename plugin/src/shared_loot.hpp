#pragma once

#include "tandem/protocol.hpp"

namespace tandem::plugin {
// One loot for every player (shared_loot_natives.cpp): the host's word of a
// thing's list or a take, taken off the loot queue by TakeLootEvents. Game
// thread. A list with flags is no word of the session: a guest's question to
// our own game (the net thread's).
void HearSharedLoot(const proto::Message &message);
} // namespace tandem::plugin
