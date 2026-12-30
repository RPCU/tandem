#pragma once
// A partner's styled arms in the partner's own colours, whatever our own V
// wears and however many partners there are (research appearance.md §13.532).
// The renderer has one pair of colours for the scene. So a loaded mesh gets one
// more appearance for each partner's pair: the one it is shown in, its plates'
// material a copy that has a picture in that pair (armpicture.hpp) and nothing
// for the scene's to colour. Whoever wears another pair, or the game's, keeps
// the mesh's own appearances.
//
// How a mesh finds its materials by name is read in 2.51's `0x140DA4960`; that
// a loaded mesh may be given entries of ours is known from ArchiveXL (MIT,
// Pavel Siberx), which does so for its dynamic materials.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include <RED4ext/Scripting/Natives/entIComponent.hpp>

#include <cstdint>
#include <span>

namespace tandem::plugin::engine {
// At the first frame (access.hpp): the feature "arm tint". Off, or once a
// picture could not be made: a partner's plates are in the scene's pair.
void CheckArmTint();
bool ArmTintOn();
// (tests) Off: no plate is touched from now on, and none told as degraded.
void TestArmTint(bool on);

// The appearance this mesh component is to be changed to for its plates to be
// in `colours` (Appearance.armColours; 0: none), or kArmTintWaits while its
// pictures are made: ask again. None: nothing to change (no plate in it, or in
// them already). Game thread only.
RED4ext::CName ArmTint(RED4ext::ent::IComponent *component, std::uint64_t colours);
// (const: the bench builds with GCC, where the SDK's constructor is no constant.)
inline const RED4ext::CName kArmTintWaits("tandem_tint_waits");
// The pairs worn by the partners here now: any other's pictures are
// let go once unused for ten seconds, all at once when none is worn (the
// session or the world ends); a look stays in its mesh as long as that is
// loaded. Game thread, about once a second.
void KeepArmTints(std::span<const std::uint64_t> colours);
} // namespace tandem::plugin::engine
