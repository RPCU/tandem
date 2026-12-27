#pragma once

// A mock V's look: the body keys of a real V, kept on disk, and random
// clothes. Shared by tandem-peer's modes and the simulated game (sim.md).

#include "tandem/protocol.hpp"

#include <filesystem>
#include <optional>
#include <span>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace tandem::sim {
// The body keys of a real V (face, body, arms: the game's appearance keys,
// a resource path hash and a name hash each), one file per body type:
// "RESOURCE DEFINITION" in hex, one key a line. Saved from every look heard
// with keys (a game's own V: 15 of them), so a random look wears a real
// body; a file may also be written by hand.
//
// The directory: `option`, else $XDG_CACHE_HOME/tandem/looks, else
// ~/.cache/tandem/looks.
std::filesystem::path LookKeysDir(const std::string &option);
std::filesystem::path LookKeysFile(const std::filesystem::path &dir, proto::Body body);
// Empty when the file is missing or unreadable.
std::vector<proto::AppearanceKey> LoadLookKeys(const std::filesystem::path &file);

// A part of a V's look by name: its appearance resource and the appearance
// in it, as the character creator's options name them.
struct LookPart {
  std::string_view resource;
  std::string_view appearance;
};
// A V of each body as the game's own character creator starts one (its corpo
// preset, on Phantom Liberty): the parts tandem sends of a V, in the names
// ArchiveXL, which every tandem game has, gives the eyes, lashes and brows.
// (How they were read: research appearance.md.) The two share no part.
std::span<const LookPart> StockLook(proto::Body body);
proto::AppearanceKey KeyOf(const LookPart &part);
// The body keys a mock V of `body` wears: a real V's of that body when one
// was heard, else the stock look's. With a directory of the caller's own
// (`option`) that has none: none (a stand-in body, asked for on purpose).
// Never the other body's. (`option` "creator": the stock look's, asked for.)
std::vector<proto::AppearanceKey> LookKeysOf(const std::string &option, proto::Body body);

// The body to wear when none is asked for: male when male.keys holds a real
// V's keys, else female when female.keys does, else none (the caller's own
// default).
std::optional<proto::Body> SavedBody(const std::filesystem::path &dir);

// A look of our own: a real V body of ours when its keys are known (else
// none: the game puts a stand-in body on the puppet) and one random piece
// per slot from clothing records the game's own scripts name (their
// crafting specs end in _Crafting; the item is the same name without it),
// then `extra` (pieces a mod would add, with their hint). `picked`: the
// pieces' names, for a log line.
proto::Appearance
RandomLook(proto::Body body, unsigned seed, std::vector<proto::AppearanceKey> keys,
           const std::vector<std::pair<std::string, proto::RecordHint>> &extra = {},
           std::string *picked = nullptr);

// A shape for a V of `body` as the creator's sliders say it:
// "eyes=14,nose=16,mouth=6,jaw=16,ear=11,breast=2,nails=1" (each region by
// its slider's position, 0 the default's but for the breast size: 0 small, 1,
// 2 big; one not said is the default's), or "creator", its corpo preset's.
// None and `error` set when it is not one of that body's.
std::optional<std::vector<proto::ShapePart>> ShapeOf(proto::Body body, std::string_view spec,
                                                     std::string &error);

// A V's body keys in another skin of the creator's ("05_bl_espresso"): its
// head, torso and plain arms. How many keys changed: 0, no such skin or none
// of the creator's on it.
std::size_t Reskin(std::vector<proto::AppearanceKey> &keys, std::string_view skin);
// The number of an arm cyberware by the mock's names ("mantis", "gorilla",
// "monowire", "launcher"; else 0: puppets::DrawnArms).
std::uint8_t ArmsOf(std::string_view name);
// `look`'s drawn arms (its drawnArms) as a glamdoc's brand has them, in its
// own skin: what a real V's game reads of its customization (Arasaka's
// blades and wire, the Mox's fists, Darra Polytechnic's launcher).
std::vector<proto::AppearanceKey> BrandArms(const proto::Appearance &look);
// `look` with the Mox's gorilla arms in the place of its plain ones, put away
// (its body keys: what a glamdoc's style changes in a look).
proto::Appearance StyledFists(proto::Appearance look);
// The two colours of that style (proto::Appearance.armColours): no brand's own,
// two nobody takes for another (green, then magenta).
inline constexpr std::uint64_t kBrandColours = proto::kArmColoursOn | 0x00FF00'FF00FFULL;

// That look with another jacket or coat, or (`whole`) with every piece of
// RandomLook's another of its slot. A mod's pieces stay.
proto::Appearance OtherClothes(proto::Appearance look, bool whole);
// That look with its shoes off.
proto::Appearance Barefoot(proto::Appearance look);
// Its clothes' record names (an id where none is known), sorted, a space
// between: what a scenario compares with a puppet's slots.
std::string ClothesNames(const proto::Appearance &look);
} // namespace tandem::sim
