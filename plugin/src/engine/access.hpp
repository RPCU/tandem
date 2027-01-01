#pragma once

// Engine access that fails soft (docs/ARCHITECTURE.md, "Talking to the
// engine safely"): every address-library hash goes through Find, every
// hand-measured layout through a check, and what does not match this game
// turns one feature off, with one log line, instead of ending the process.
// Never silently: a feature that goes off is registered with what the game
// runs without (../degradations.hpp), so the player and the other players
// are told, and a core one (tandem/degraded.hpp) means no session.
//
// A feature is a named piece of engine access. Its state is decided at the
// first frame (CheckAccess, game thread), listed in one log line
// (`engine: N features on, M off: …`) and by `cmd engine`, and asked by the
// code that uses it (FeatureIsOn) and by scripts (TandemNative.EngineOn).
//
// A new hook or call by hash:
//   static const auto move = engine::Find<MoveToFn>(feature, "MoveTo", kMoveTo);
//   if (!move) return false;        // logged, the feature is off
// and, for the startup line to list it, its check called from CheckAccess.

#include <cstdint>
#include <string>
#include <string_view>

namespace tandem::plugin::engine {
namespace feature {
inline constexpr std::string_view kMovement = "puppet movement";
inline constexpr std::string_view kClipLengths = "clip lengths";
inline constexpr std::string_view kLooks = "looks";
inline constexpr std::string_view kLookKeys = "look keys";
inline constexpr std::string_view kLookShape = "look shape";
inline constexpr std::string_view kOwnLook = "own look";
inline constexpr std::string_view kLookVariants = "look variants";
inline constexpr std::string_view kArmTint = "arm tint";
inline constexpr std::string_view kThirdPerson = "third-person mark";
inline constexpr std::string_view kPoseStream = "pose stream";
inline constexpr std::string_view kQuestNodes = "quest nodes";
inline constexpr std::string_view kQuestFreeze = "quest freeze";
inline constexpr std::string_view kQuestRouters = "quest routers";
inline constexpr std::string_view kQuestPhaseTree = "quest phase tree";
inline constexpr std::string_view kVendorPins = "vendor pins";
inline constexpr std::string_view kStoryNoReturn = "story no return";
inline constexpr std::string_view kPrefabs = "quest prefabs";
inline constexpr std::string_view kWorldNodes = "world nodes";
inline constexpr std::string_view kCommunitySwitch = "community switch";
inline constexpr std::string_view kWorkspots = "workspots";
inline constexpr std::string_view kPhysics = "physics watch";
inline constexpr std::string_view kTransformGuard = "transform guard";
inline constexpr std::string_view kDismembermentGuard = "dismemberment guard";
inline constexpr std::string_view kSlideGuard = "slide guard";
inline constexpr std::string_view kDisposeGate = "dispose gate";
inline constexpr std::string_view kTrace = "anim trace";
inline constexpr std::string_view kVehicleMove = "vehicle move";
inline constexpr std::string_view kBodySlots = "body slots";
inline constexpr std::string_view kBikeSeat = "bike seat";
inline constexpr std::string_view kCrowdSpawners = "crowd spawners";
inline constexpr std::string_view kCrowdAgents = "crowd agents";
inline constexpr std::string_view kNodeProps = "node props";
inline constexpr std::string_view kRagdoll = "ragdoll state";
inline constexpr std::string_view kActivityMarks = "activity marks";
inline constexpr std::string_view kPoseData = "pose data";
inline constexpr std::string_view kSceneTest = "scene test";
inline constexpr std::string_view kScenePrivacy = "scene privacy";
inline constexpr std::string_view kConversationOptions = "conversation options";
inline constexpr std::string_view kStoryChoices = "story choices";
inline constexpr std::string_view kSceneSections = "scene sections";
inline constexpr std::string_view kSceneFades = "scene fades";
inline constexpr std::string_view kVehicleTeleportGuard = "vehicle teleport guard";
inline constexpr std::string_view kVehicleCameraGuard = "vehicle camera guard";
inline constexpr std::string_view kRootOwnerGuard = "root owner guard";
inline constexpr std::string_view kPartsGuard = "parts guard";
inline constexpr std::string_view kPartnerRiders = "partner riders";
inline constexpr std::string_view kNpcRarity = "npc rarity";
inline constexpr std::string_view kKinematicForceGuard = "kinematic force guard";
inline constexpr std::string_view kTargetingGuard = "targeting guard";
inline constexpr std::string_view kHunterCount = "hunter count";
inline constexpr std::string_view kPartnerHits = "partner hits";
inline constexpr std::string_view kRainWetness = "rain wetness";
inline constexpr std::string_view kWeatherChange = "weather change";
inline constexpr std::string_view kVehicleLamps = "vehicle lamps";
inline constexpr std::string_view kLipsync = "lipsync";
inline constexpr std::string_view kDissolve = "dissolve";
inline constexpr std::string_view kVehicleTurretAim = "vehicle turret aim";
inline constexpr std::string_view kRadioSongPosition = "radio song position";
inline constexpr std::string_view kPropFilters = "prop filters";
inline constexpr std::string_view kJournalSetAlone = "journal set alone";
inline constexpr std::string_view kRideFrame = "ride frame";
inline constexpr std::string_view kEngineTime = "engine time";
} // namespace feature

// The address of an address-library hash in this game, 0 when its library
// does not have it. RED4ext's own resolver (the export the SDK calls):
// RED4ext::UniversalRelocBase::Resolve and UniversalRelocFunc end the
// process on a missing hash, so nothing of ours uses them.
std::uintptr_t Resolve(std::uint32_t hash);

// Resolve for a feature: a missing hash turns the feature off and logs
// `what` and the hash, once. Any thread.
std::uintptr_t FindAddress(std::string_view feature, const char *what, std::uint32_t hash);
template <class Fn> Fn Find(std::string_view feature, const char *what, std::uint32_t hash) {
  return reinterpret_cast<Fn>(FindAddress(feature, what, hash));
}

// A feature's state. Off stays off (the first reason is kept and logged, as
// an error); NotAsked is for what tandem.ini or the platform leaves out; On
// only takes a feature that is neither. Any thread; no engine call inside.
void FeatureOn(std::string_view feature);
void FeatureOff(std::string_view feature, std::string_view reason);
void FeatureNotAsked(std::string_view feature, std::string_view why);
// Not asked for because tandem.ini switched a path of the sync off (pose,
// quest_freeze…): the lesser path is the player's choice, and still listed
// with what the game runs without (degradations.hpp), as chosen.
void FeatureSwitchedOff(std::string_view feature, std::string_view why);
bool FeatureIsOff(std::string_view feature);
// False for a feature that is off, not asked for, or not checked yet.
bool FeatureIsOn(std::string_view feature);

// Layout checks against the running game's RTTI, each mismatch logged and
// the feature turned off: a class's size, a property's offset in its class.
bool ClassSizeIs(std::string_view feature, const char *type, std::uint32_t expected);
bool PropertyAt(std::string_view feature, const char *type, const char *property,
                std::uint32_t expected);

// Whether an address lies in the game's executable image (a vtable, a
// function): what a pointer of unknown origin is checked against before use.
bool InGameImage(std::uintptr_t address);

// The code of an address-library entry: through the jump stubs 2.51's list
// puts some hashes on (`jmp rel32` to a body in the game's image, at most
// `most` of them), never into a hook (a jump out of the image: another
// mod's, or ours once placed). A hook overwrites only the function's first
// instructions (5 bytes for Detours, which RED4ext's hooking uses); the code
// past them is still the engine's, so a check that reads it (bytes at an
// offset) still passes under another mod's hook (RedHotTools hooks
// WorldNodeInstance_Initialize, research re.md §13.419).
std::uintptr_t CodeOf(std::uintptr_t entry, int most = 4);
// The module the jump `at` starts with leads to when it leaves the game's
// image ("RedHotTools.dll"; "unknown code" when no module holds it), through
// the relays hooking libraries put near a function (Detours: `jmp rel32` to
// `jmp [rip+0]`); "" when `at` starts with no such jump. For a reason: a
// check that reads a function's first bytes (a digest) names who patched it.
std::string HookedBy(std::uintptr_t at);

// Game thread, every frame until it has run: once the game's classes are
// registered, every feature's startup check, then the summary line.
void CheckAccess();
bool AccessChecked();
// `engine: N features on, M off: name on, name off (why), …`.
std::string AccessSummary();
// The features that are off, comma-separated ("" when none): for the
// player's notice.
std::string FeaturesOff();
} // namespace tandem::plugin::engine
