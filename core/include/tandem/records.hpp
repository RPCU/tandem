#pragma once

// TweakDB records as the scripts' decisions read them
// (docs/architecture/mod-compat.md, "Record names"): by id and by the
// record's own data, never by name. A record's name is not in the game's
// TweakDB (only its hash is); `TDBID.ToStringDEBUG` returns one only when
// another mod supplies the names (Cyber Engine Tweaks' tweakdbstr.kark), an
// empty string on the install tandem asks for. The scripts ask these
// through `TandemRecords` (plugin/src/record_natives.cpp,
// scripts/tandem/RecordNatives.reds).

#include <cstdint>
#include <span>
#include <string_view>

namespace tandem::records {
// A record's id from its name, as the game hashes it: CRC-32, its length
// above it (mods::RecordId, without the protocol it comes with).
constexpr std::uint64_t Id(std::string_view name) {
  std::uint32_t crc = 0xFFFFFFFF;
  for (const char raw : name) {
    crc ^= static_cast<unsigned char>(raw);
    for (int bit = 0; bit < 8; ++bit)
      crc = (crc >> 1) ^ (0xEDB88320 & (0u - (crc & 1)));
  }
  return static_cast<std::uint64_t>(~crc) | (static_cast<std::uint64_t>(name.size()) << 32);
}
// The part of an id its name decides (the TweakDB's offset above it dropped).
constexpr std::uint64_t Key(std::uint64_t id) { return id & 0xFF'FFFF'FFFFull; }
// A gameplay tag's (a CName's) hash: FNV-1a 64.
constexpr std::uint64_t Tag(std::string_view name) {
  std::uint64_t hash = 0xCBF29CE484222325;
  for (const char raw : name) {
    hash ^= static_cast<unsigned char>(raw);
    hash *= 0x100000001B3;
  }
  return hash;
}

// What a status effect or character record is to the scripts' rules, a
// mask. Each is read from the record's id among the records the game's own
// scripts name (final.reds 2.50) and from its gameplay tags among the tags
// those scripts test: a record or a tag holding the part's word (the rule
// the names gave before, kept for what the game names).
enum Kind : std::uint32_t {
  // A scripted hold on the V's body or camera (NoMovement, NoCameraControl,
  // ForceCrouch): the host's moment, never shared onto a guest's V.
  kMode = 1,
  // The V's own activity, not the story's rule on a place: a body carried,
  // a call, a braindance, a time skip, focus mode, driving in combat, a
  // locker, a fist fight or a shooting range, a menu or fast travel
  // blocked, infinite ammo.
  kActivity = 2,
  // The phone kept away (NoPhone, PhoneInterrupted).
  kPhone = 4,
  // Weapons away (NoCombat, NoWeapons; fists or melee only by their tags).
  kWeaponsAway = 8,
  // The story's look on the V, not its rules: Johnny's relic glitches
  // (JohnnySickness), Songbird's (SoMi) Blackwall effects.
  kStoryLook = 16,
  // A crippled or dismembered limb (BaseStatusEffect.Crippled*,
  // Dismembered*).
  kLimb = 32,
  // Johnny as an NPC (Character.Silverhand).
  kCompanion = 64,
};

// Its kinds: `id` a record's (Key is taken), `tags` its gameplay tags'
// hashes (none for a character).
std::uint32_t KindsOf(std::uint64_t id, std::span<const std::uint64_t> tags);

// A boss's phase effect (AdamSmasher.Phase1, Chimera.Phase3, Royce.Phase2,
// Sasquatch.Phase1...): 1 to 3, 0 for any other record.
std::int32_t PhaseOf(std::uint64_t id);
} // namespace tandem::records
