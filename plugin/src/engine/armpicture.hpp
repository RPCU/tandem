#pragma once
// A partner's styled plates as a picture in that partner's two colours
// (tandem/armpaint.hpp): made from the two pictures of the player's own files
// the plates' material names, and handed to the engine as a texture like those
// of its own files (a `CBitmapTexture` that is not compressed; research
// appearance.md §13.532).
//
// Off the game thread: the engine reads the two pictures' data again (it lets
// go of it once they are on the video card), and the plugin's file thread puts
// them together (some 30 ms). One picture for a pair of pictures and colours,
// kept while a partner here wears it.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include <RED4ext/Scripting/Natives/CResource.hpp>

#include <cstdint>
#include <set>
#include <string>

namespace tandem::plugin::engine {
// Part of the feature "arm tint" (CheckArmTint): the classes and the layouts.
bool CheckArmPictures();

struct PictureKey {
  std::uint64_t base{}, mask{}; // the two pictures' paths
  std::uint64_t colours{};      // Appearance.armColours
  auto operator<=>(const PictureKey &) const = default;
};
enum class PictureStep { Wait, Ready, Failed };
// Game thread. Asked again until Ready: `texture` then has it (the engine's
// ITexture). Failed: `why`, for good.
PictureStep PictureOf(const PictureKey &key, RED4ext::Handle<RED4ext::CResource> &texture,
                      std::string &why);
// Game thread: every picture in these colours is let go (0: all of them). What
// still shows one keeps it as long as it does.
void ForgetPictures(std::uint64_t colours);
std::size_t PicturesKept();
std::set<std::uint64_t> PairsOfPictures(); // the colours they are in
} // namespace tandem::plugin::engine
