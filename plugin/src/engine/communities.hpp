#pragma once
// A community or a population spawner switched on or off the way the game's
// own quest nodes do (docs/research/engine/story.md §13.191): the request
// goes into the community system's queue, under its lock, and the system's
// own pass takes it out. Codeware's calls run that pass at once from the
// script's thread, beside the system's, and with people out the game died
// (2026-11-29); this never does.
//
// Game thread, and only after the layout check (the RTTI size, the system's
// vtable and the slots it calls, by address-library hash); otherwise nothing
// is asked and the feature is off.

#include <cstdint>
#include <string>

namespace tandem::plugin::engine {
// At the first frame (access.hpp): the RTTI size and the hashes. The
// system's own vtable is checked at the first call.
bool CheckCommunities();
// `node`: its global node id; `entry`: one entry of a community (a CName's
// hash, 0: all). False: nothing asked (the feature is off, no system yet).
// True says no more than asked: a node the system does not know is dropped
// there, and the people go with its next passes.
// `phase`: the one the entry is to play (a CName's hash, 0: as it is).
bool SwitchCommunity(std::uint64_t node, std::uint64_t entry, bool on, std::uint64_t phase = 0);
// On: for a test alone (own-switch-soak; the caller asks): that slot's
// function has no hash to check it by.
bool SwitchSpawner(std::uint64_t node, bool on);
} // namespace tandem::plugin::engine
