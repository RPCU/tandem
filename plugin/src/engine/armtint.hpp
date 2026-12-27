#pragma once
// A partner's styled arms in the partner's own colours, whatever our own V
// wears. The renderer has one pair of colours for the scene; but the material a
// brand's plates are made of has a pair of its own (`CWCustomizationDebug…`),
// which nothing in the game sets (research appearance.md §13.462). A loaded
// mesh gets one more appearance for each pair: the one it is shown in, its
// plates' material a copy that names the pair. Whoever wears another pair, or
// the game's, keeps the mesh's own appearances.
//
// How a mesh finds its materials by name is read in 2.51's `0x140DA4960`; that
// a loaded mesh may be given entries of ours is known from ArchiveXL (MIT,
// Pavel Siberx), which does so for its dynamic materials.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include <RED4ext/Scripting/Natives/entIComponent.hpp>

#include <cstdint>

namespace tandem::plugin::engine {
// At the first frame (access.hpp): the feature "arm tint".
void CheckArmTint();
// (test) As `second`: the plates in `first` alone.
constexpr std::uint32_t kOneColour = 0x1000000;
// The appearance of this mesh component's mesh that has its plates in these two
// colours (0xRRGGBB, linear), made the first time. None: no plate in it, or its
// mesh is not loaded yet, or the feature is off. Game thread only.
RED4ext::CName ArmTint(RED4ext::ent::IComponent *component, std::uint32_t first,
                       std::uint32_t second);
} // namespace tandem::plugin::engine
