#pragma once
// Whether the resources another player's look names are appearances
// (puppets::PieceStep). The engine's change (look.cpp, 386815609) loads each
// key's resource and looks the key's appearance up in it, on a job thread: for
// a resource of another class it does so on a null, and the game dies
// (research appearance.md §13.528). The name is only a path's hash: loaded
// here first, by the engine's own loader, and its class read. Game thread only.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "tandem/puppet_rules.hpp"

#include <RED4ext/Scripting/Natives/CResource.hpp>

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
// What the engine has loaded under this path (a body's own mesh, say): asked
// of its loader, which has it at once; null: not there, or still loading.
RED4ext::Handle<RED4ext::CResource> LoadedResource(std::uint64_t path);
} // namespace tandem::plugin::engine
