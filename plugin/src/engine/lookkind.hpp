#pragma once
// Whether the resources another player's look names are appearances
// (puppets::PieceStep). The engine's change (look.cpp, 386815609) loads each
// key's resource and looks the key's appearance up in it, on a job thread: for
// a resource of another class it does so on a null, and the game dies
// (research appearance.md §13.528). The name is only a path's hash: loaded
// here first, by the engine's own loader, and its class read. Game thread only.

#include "tandem/puppet_rules.hpp"

#include <cstdint>

namespace tandem::plugin::engine {
// Part of the feature "looks" (CheckLooks): the loader, the class.
bool CheckLookPieces();
// Wait: it loads (asked for at the first call): ask again on a later tick.
puppets::Piece PieceOf(std::uint64_t resource);
// Known, and never given to the engine.
bool LeftOff(std::uint64_t resource);
// The engine has asked for it itself: ours is let go.
void ReleasePiece(std::uint64_t resource);
} // namespace tandem::plugin::engine
