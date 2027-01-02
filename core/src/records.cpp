#include "tandem/records.hpp"

#include <algorithm>
#include <array>
#include <format>
#include <iterator>
#include <vector>

namespace tandem::records {
namespace {
// The records the rules know by id: every one the game's own scripts name
// (final.reds 2.50, `t"…"`) whose name holds a part below. Others of the
// same kind exist only in TweakDB (a quest passes their ids): their tags
// say what they are.
constexpr std::array kRecords = {
    // Gameplay restrictions (docs/research/coop-scenes.md §7.2).
    std::string_view{"GameplayRestriction.BlockAllHubMenu"},
    std::string_view{"GameplayRestriction.BlockAllMenu"},
    std::string_view{"GameplayRestriction.BlockFastTravel"},
    std::string_view{"GameplayRestriction.BodyCarryingActionRestriction"},
    std::string_view{"GameplayRestriction.BodyCarryingBodyMasterPerk5"},
    std::string_view{"GameplayRestriction.BodyCarryingCanSprint"},
    std::string_view{"GameplayRestriction.BodyCarryingFriendly"},
    std::string_view{"GameplayRestriction.BodyCarryingGeneric"},
    std::string_view{"GameplayRestriction.BodyCarryingNoDrop"},
    std::string_view{"GameplayRestriction.BodyCarryingWoundedSoldier"},
    std::string_view{"GameplayRestriction.Braindance"},
    std::string_view{"GameplayRestriction.DriverCombatBikeWeapons"},
    std::string_view{"GameplayRestriction.DriverCombatFirearms"},
    std::string_view{"GameplayRestriction.FastForward"},
    std::string_view{"GameplayRestriction.FastForwardCrouchLock"},
    std::string_view{"GameplayRestriction.FastForwardHintActive"},
    std::string_view{"GameplayRestriction.FistFight"},
    std::string_view{"GameplayRestriction.FocusModeLocomotion"},
    std::string_view{"GameplayRestriction.ForceCrouch"},
    std::string_view{"GameplayRestriction.InfiniteAmmo"},
    std::string_view{"GameplayRestriction.NoCameraControl"},
    std::string_view{"GameplayRestriction.NoMovement"},
    std::string_view{"GameplayRestriction.NoPhone"},
    std::string_view{"GameplayRestriction.NoWeapons"},
    std::string_view{"GameplayRestriction.PhoneCallDeviceActionRestrictions"},
    std::string_view{"GameplayRestriction.PhoneCallRestriction"},
    std::string_view{"GameplayRestriction.SecurityLocker"},
    std::string_view{"GameplayRestriction.VehicleCombatNoInterruptions"},
    // Driving in combat's own effects.
    std::string_view{"BaseStatusEffect.DriverCombat"},
    std::string_view{"BaseStatusEffect.DriverCombatHandgunFPPVFXScale"},
    std::string_view{"BaseStatusEffect.DriverCombatHandgunVFXScale"},
    std::string_view{"BaseStatusEffect.DriverCombatMountedWeaponVFXScale"},
    std::string_view{"BaseStatusEffect.DriverCombatPistol"},
    std::string_view{"BaseStatusEffect.DriverCombatRevolverFPPVFXScale"},
    std::string_view{"BaseStatusEffect.DriverCombatRevolverVFXScale"},
    std::string_view{"BaseStatusEffect.DriverCombatSMGFPPVFXScale"},
    std::string_view{"BaseStatusEffect.DriverCombatSMGVFXScale"},
    std::string_view{"BaseStatusEffect.DriverCombatSwayPause"},
    std::string_view{"BaseStatusEffect.DriverCombatSwayRemoval"},
    std::string_view{"BaseStatusEffect.DriverCombatVehicleManeuvers"},
    // The story's look: Johnny's relic, Songbird's Blackwall.
    std::string_view{"BaseStatusEffect.JohnnySicknessHeavy"},
    std::string_view{"BaseStatusEffect.JohnnySicknessLow"},
    std::string_view{"BaseStatusEffect.JohnnySicknessMedium"},
    std::string_view{"BaseStatusEffect.JohnnySicknessMediumQuest"},
    std::string_view{"BaseStatusEffect.SoMi_Q306_BlackwallHackUpload"},
    std::string_view{"BaseStatusEffect.SoMi_Q306_BlackwallMark"},
    // Limbs (HitReactionComponent).
    std::string_view{"BaseStatusEffect.CrippledArmLeft"},
    std::string_view{"BaseStatusEffect.CrippledArmRight"},
    std::string_view{"BaseStatusEffect.CrippledHandLeft"},
    std::string_view{"BaseStatusEffect.CrippledHandRight"},
    std::string_view{"BaseStatusEffect.CrippledLegLeft"},
    std::string_view{"BaseStatusEffect.CrippledLegRight"},
    std::string_view{"BaseStatusEffect.DismemberedArmLeft"},
    std::string_view{"BaseStatusEffect.DismemberedArmRight"},
    std::string_view{"BaseStatusEffect.DismemberedHandLeft"},
    std::string_view{"BaseStatusEffect.DismemberedHandRight"},
    std::string_view{"BaseStatusEffect.DismemberedLegLeft"},
    std::string_view{"BaseStatusEffect.DismemberedLegRight"},
    // Characters.
    std::string_view{"Character.Silverhand"},
};

// The gameplay tags the game's scripts test (ObjectHasStatusEffectWithTag,
// GameplayTagsContains; coop-scenes.md §7.3) that hold a part below.
constexpr std::array kTags = {
    std::string_view{"NoMovement"},
    std::string_view{"ForceCrouch"},
    std::string_view{"BlockAllHubMenu"},
    std::string_view{"BlockAllMenu"},
    std::string_view{"BlockFastTravel"},
    std::string_view{"BodyCarryingGeneric"},
    std::string_view{"BodyCarryingNoDrop"},
    std::string_view{"BodyCarryingForceDrop"},
    std::string_view{"PhoneCall"},
    std::string_view{"Braindance"},
    std::string_view{"FastForward"},
    std::string_view{"FastForwardHintActive"},
    std::string_view{"FastForwardCrouchLock"},
    std::string_view{"FocusModeLocomotion"},
    std::string_view{"DriverCombatFirearms"},
    std::string_view{"DriverCombatBikeWeapons"},
    std::string_view{"VehicleCombat"},
    std::string_view{"VehicleCombatBlockExit"},
    std::string_view{"VehicleCombatNoInterruptions"},
    std::string_view{"InfiniteAmmo"},
    std::string_view{"FistFight"},
    std::string_view{"ShootingRangeCompetition"},
    std::string_view{"NoPhone"},
    std::string_view{"PhoneInterrupted"},
    std::string_view{"NoCombat"},
    std::string_view{"NoWeapons"},
    std::string_view{"Fists"},
    std::string_view{"Melee"},
    std::string_view{"JohnnySickness"},
    // A quest ride's hold on the V's seat (no record of theirs is named by
    // the scripts but by its tag: the quests pass the ids).
    std::string_view{"NoDriving"},
    std::string_view{"VehicleBlockExit"},
    std::string_view{"VehicleNoInteraction"},
    std::string_view{"VehicleOnlyForward"},
    std::string_view{"VehicleScene"},
    std::string_view{"VehicleFPP"},
    std::string_view{"VehicleNoSummoning"},
    std::string_view{"MetroRide"},
    // Kept for hours.
    std::string_view{"NoTimeSkip"},
    std::string_view{"NoTimeDisplay"},
    std::string_view{"NoCrafting"},
    std::string_view{"NoPhotoMode"},
    std::string_view{"NoZooming"},
    std::string_view{"PhoneNoCalling"},
};

struct Part {
  std::string_view word;
  Kind kind;
};

// Each kind's words, as the record names held them.
constexpr std::array kParts = {
    Part{"NoMovement", kMode},
    Part{"NoCameraControl", kMode},
    Part{"ForceCrouch", kMode},
    Part{"BodyCarrying", kActivity},
    Part{"PhoneCall", kActivity},
    Part{"Braindance", kActivity},
    Part{"FastForward", kActivity},
    Part{"FocusModeLocomotion", kActivity},
    Part{"DriverCombat", kActivity},
    Part{"VehicleCombat", kActivity},
    Part{"SecurityLocker", kActivity},
    Part{"FistFight", kActivity},
    Part{"ShootingRange", kActivity},
    Part{"BlockAllHubMenu", kActivity},
    Part{"BlockAllMenu", kActivity},
    Part{"BlockFastTravel", kActivity},
    Part{"InfiniteAmmo", kActivity},
    Part{"NoPhone", kPhone},
    Part{"PhoneInterrupted", kPhone},
    Part{"NoCombat", kWeaponsAway},
    Part{"NoWeapons", kWeaponsAway},
    Part{"Fists", kWeaponsAway},
    Part{"Melee", kWeaponsAway},
    Part{"Johnny", kStoryLook},
    Part{"SoMi", kStoryLook},
    Part{"Songbird", kStoryLook},
    Part{"BaseStatusEffect.Crippled", kLimb},
    Part{"BaseStatusEffect.Dismembered", kLimb},
    Part{"Silverhand", kCompanion},
    Part{"NoDriving", kRide},
    Part{"VehicleBlockExit", kRide},
    Part{"VehicleNoInteraction", kRide},
    Part{"VehicleOnlyForward", kRide},
    Part{"VehicleScene", kRide},
    Part{"VehicleFPP", kRide},
    Part{"VehicleNoSummoning", kRide},
    Part{"MetroRide", kRide},
    Part{"NoTimeSkip", kLoose},
    Part{"NoTimeDisplay", kLoose},
    Part{"NoCrafting", kLoose},
    Part{"NoPhotoMode", kLoose},
    Part{"NoZooming", kLoose},
    Part{"PhoneNoCalling", kLoose},
    Part{"VehicleNoSummoning", kLoose},
};

std::uint32_t KindsOfName(std::string_view name) {
  std::uint32_t kinds = 0;
  for (const auto &part : kParts)
    if (name.find(part.word) != std::string_view::npos)
      kinds |= part.kind;
  return kinds;
}

struct Known {
  std::uint64_t hash;
  std::uint32_t kinds;
};

template <std::size_t N>
std::vector<Known> Build(const std::array<std::string_view, N> &names, bool tags) {
  std::vector<Known> out;
  out.reserve(N);
  for (const auto name : names)
    out.push_back({tags ? Tag(name) : Id(name), KindsOfName(name)});
  return out;
}

constexpr std::array kPhases = {
    std::string_view{"AdamSmasher.Phase1"}, std::string_view{"AdamSmasher.Phase2"},
    std::string_view{"AdamSmasher.Phase3"}, std::string_view{"Chimera.Phase1"},
    std::string_view{"Chimera.Phase2"},     std::string_view{"Chimera.Phase3"},
    std::string_view{"Royce.Phase1"},       std::string_view{"Royce.Phase2"},
    std::string_view{"Sasquatch.Phase1"},
};
} // namespace

std::uint32_t KindsOf(std::uint64_t id, std::span<const std::uint64_t> tags) {
  static const auto records = Build(kRecords, false);
  static const auto known = Build(kTags, true);
  std::uint32_t kinds = 0;
  const auto key = Key(id);
  for (const auto &record : records)
    if (record.hash == key)
      kinds |= record.kinds;
  for (const auto tag : tags)
    for (const auto &entry : known)
      if (entry.hash == tag)
        kinds |= entry.kinds;
  return kinds;
}

namespace {
struct Named {
  std::uint64_t id;
  std::string_view name;
};

constexpr Named kNames[] = {
#include "record_names.inc"
};
} // namespace

std::string_view NameOf(std::uint64_t id) {
  const auto key = Key(id);
  const auto *end = std::end(kNames);
  const auto *at = std::lower_bound(std::begin(kNames), end, key,
                                    [](const Named &a, std::uint64_t b) { return a.id < b; });
  return at != end && at->id == key ? at->name : std::string_view{};
}

std::string HashOf(std::uint64_t id) {
  return std::format("<TDBID:{:08X}:{:02X}>", id & 0xFFFF'FFFFu, (id >> 32) & 0xFFu);
}

std::uint64_t FromText(std::string_view text) {
  // "<TDBID:" 8 hex ":" 2 hex ">": HashOf's form, read back.
  constexpr std::string_view open = "<TDBID:";
  const auto hex = [](std::string_view digits, std::uint64_t &out) {
    out = 0;
    for (const char c : digits) {
      const int v = c >= '0' && c <= '9'   ? c - '0'
                    : c >= 'A' && c <= 'F' ? c - 'A' + 10
                    : c >= 'a' && c <= 'f' ? c - 'a' + 10
                                           : -1;
      if (v < 0)
        return false;
      out = out << 4 | static_cast<std::uint64_t>(v);
    }
    return true;
  };
  std::uint64_t crc = 0, length = 0;
  if (text.size() == open.size() + 12 && text.starts_with(open) && text[open.size() + 8] == ':' &&
      text.back() == '>' && hex(text.substr(open.size(), 8), crc) &&
      hex(text.substr(open.size() + 9, 2), length))
    return crc | length << 32;
  return Id(text);
}

std::int32_t PhaseOf(std::uint64_t id) {
  const auto key = Key(id);
  for (const auto name : kPhases)
    if (Id(name) == key)
      return name.back() - '0';
  return 0;
}
} // namespace tandem::records
