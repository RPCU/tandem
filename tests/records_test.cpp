// Records as the scripts' decisions read them, by id and by tags, never by
// a name (docs/architecture/mod-compat.md, "Record names").

#include "tandem/records.hpp"

#include <doctest/doctest.h>

#include <array>
#include <cstdint>
#include <span>

using namespace tandem;
using records::Id;
using records::KindsOf;
using records::Tag;

namespace {
std::uint32_t Kinds(std::string_view name) { return KindsOf(Id(name), {}); }
std::uint32_t Tagged(std::string_view tag) {
  const std::array tags{Tag("GameplayRestriction"), Tag(tag)};
  return KindsOf(Id("GameplayRestriction.SomeQuestsOwn"), tags);
}
} // namespace

TEST_CASE("records: an id is its name's CRC-32 and length, the TweakDB's offset aside") {
  CHECK(Id("Items.Preset_Yukimura_Default") == 0x1d'4d62'e81dull);
  CHECK(records::Key(Id("Royce.Phase1") | (std::uint64_t{0xABC} << 40)) == Id("Royce.Phase1"));
}

TEST_CASE("records: a restriction holding the V's body or camera is a mode") {
  CHECK(Kinds("GameplayRestriction.NoMovement") == records::kMode);
  CHECK(Kinds("GameplayRestriction.NoCameraControl") == records::kMode);
  CHECK(Kinds("GameplayRestriction.ForceCrouch") == records::kMode);
  CHECK(Tagged("NoMovement") == records::kMode);
  // The story's rule on a place: none.
  CHECK(Kinds("GameplayRestriction.NoJump") == 0);
  CHECK(Kinds("GameplayRestriction.Tier2Locomotion") == 0);
  CHECK(Tagged("NoJump") == 0);
}

TEST_CASE("records: the V's own activities, by id or by tag") {
  for (const auto name :
       {"GameplayRestriction.BodyCarryingGeneric", "GameplayRestriction.Braindance",
        "GameplayRestriction.FastForwardHintActive", "GameplayRestriction.PhoneCallRestriction",
        "GameplayRestriction.DriverCombatFirearms",
        "GameplayRestriction.VehicleCombatNoInterruptions", "GameplayRestriction.SecurityLocker",
        "GameplayRestriction.FistFight", "GameplayRestriction.BlockAllHubMenu",
        "GameplayRestriction.BlockAllMenu", "GameplayRestriction.BlockFastTravel",
        "GameplayRestriction.InfiniteAmmo", "GameplayRestriction.FocusModeLocomotion"}) {
    CAPTURE(name);
    CHECK(Kinds(name) == records::kActivity);
  }
  CHECK(Tagged("ShootingRangeCompetition") == records::kActivity);
  CHECK(Tagged("BodyCarryingForceDrop") == records::kActivity);
  CHECK(Tagged("VehicleCombatBlockExit") == records::kActivity);
}

TEST_CASE("records: a quest ride's hold on the V's seat is the host's own, by its tag") {
  // The quests pass these records' ids (no script names them): the tags say.
  for (const auto tag : {"NoDriving", "VehicleBlockExit", "VehicleNoInteraction",
                         "VehicleOnlyForward", "VehicleScene", "VehicleFPP", "MetroRide"}) {
    CAPTURE(tag);
    CHECK(Tagged(tag) == records::kRide);
  }
  // (No summons: a hold for hours too.)
  CHECK(Tagged("VehicleNoSummoning") == (records::kRide | records::kLoose));
  CHECK(Tagged("NoTimeSkip") == records::kLoose);
  CHECK(Tagged("PhoneNoCalling") == records::kLoose);
  // A record with two of them (GameplayRestriction.VehicleScene's twin with
  // VehicleFPP, 0x23c016ea8a in 2.50's TweakDB) is still only that.
  const std::uint64_t both[] = {records::Tag("VehicleScene"), records::Tag("VehicleFPP"),
                                records::Tag("NoWeaponWheel")};
  CHECK(KindsOf(Id("GameplayRestriction.SomeQuestsOwn"), both) == records::kRide);
  // Driving in combat stays the V's own activity; the story's rules on a
  // place stay none.
  CHECK(Tagged("VehicleCombatBlockExit") == records::kActivity);
  CHECK(Tagged("VehicleCombat") == records::kActivity);
  CHECK(Tagged("NoJump") == 0);
  CHECK(Tagged("NoWorldInteractions") == 0);
}

TEST_CASE("records: the phone kept away, weapons away") {
  CHECK(Kinds("GameplayRestriction.NoPhone") == records::kPhone);
  CHECK(Tagged("PhoneInterrupted") == records::kPhone);
  CHECK(Kinds("GameplayRestriction.NoWeapons") == records::kWeaponsAway);
  CHECK(Tagged("NoCombat") == records::kWeaponsAway);
  CHECK(Tagged("Fists") == records::kWeaponsAway);
  CHECK(Tagged("Melee") == records::kWeaponsAway);
  CHECK(Kinds("GameplayRestriction.Firearms") == 0);
}

TEST_CASE("records: the story's look, limbs, Johnny") {
  CHECK(Kinds("BaseStatusEffect.JohnnySicknessLow") == records::kStoryLook);
  CHECK(Kinds("BaseStatusEffect.SoMi_Q306_BlackwallMark") == records::kStoryLook);
  CHECK(Tagged("JohnnySickness") == records::kStoryLook);
  // A perk's glitch is not the story's (the names' rule held "Glitch").
  CHECK(Kinds("BaseStatusEffect.WeaponGlitchLvl4Buff") == 0);
  CHECK(Kinds("BaseStatusEffect.CrippledLegLeft") == records::kLimb);
  CHECK(Kinds("BaseStatusEffect.DismemberedHandRight") == records::kLimb);
  CHECK(Kinds("Character.Silverhand") == records::kCompanion);
  CHECK(Kinds("Character.Judy") == 0);
}

TEST_CASE("records: a log's name from our own table, else the id") {
  CHECK(records::NameOf(Id("Attacks.FragGrenade")) == "Attacks.FragGrenade");
  CHECK(records::NameOf(Id("Character.TandemPuppetWa") | (std::uint64_t{0x42} << 40)) ==
        "Character.TandemPuppetWa");
  CHECK(records::NameOf(Id("Items.NoneOfOurs_Nowhere")).empty());
  CHECK(records::HashOf(0x1d'4d62'e81dull) == "<TDBID:4D62E81D:1D>");
}

TEST_CASE("records: a record's text read back, its hash form or its name") {
  // A log's hash form is the id (vendor-guest passed "<TDBID:717263B6:17>"
  // to the mock host, which hashed the text as a name: no vendor's record).
  CHECK(records::FromText("<TDBID:4D62E81D:1D>") == 0x1d'4d62'e81dull);
  CHECK(records::FromText("<TDBID:717263b6:17>") == 0x17'7172'63b6ull);
  CHECK(records::FromText(records::HashOf(Id("Character.Viktor"))) == Id("Character.Viktor"));
  // Anything else is a name.
  CHECK(records::FromText("Character.TandemPuppetWa") == Id("Character.TandemPuppetWa"));
  CHECK(records::FromText("<TDBID:4D62E81D:1>") == Id("<TDBID:4D62E81D:1>"));
  CHECK(records::FromText("<TDBID:4D62E81G:1D>") == Id("<TDBID:4D62E81G:1D>"));
  CHECK(records::FromText("") == Id(""));
}

TEST_CASE("records: a boss's phase effect") {
  CHECK(records::PhaseOf(Id("AdamSmasher.Phase3")) == 3);
  CHECK(records::PhaseOf(Id("Sasquatch.Phase1")) == 1);
  CHECK(records::PhaseOf(Id("Chimera.InvulnerablePhase3")) == 0);
  CHECK(records::PhaseOf(0) == 0);
}
