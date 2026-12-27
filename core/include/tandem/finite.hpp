#pragma once

#include "tandem/protocol.hpp"

namespace tandem::proto {
// What a message says in numbers, made safe to act on, before anything reads
// it or passes it on (session.md, "A number that is not one"). A place or a
// damage that is not a number (NaN, infinite) goes to the engine as it is: a
// body teleported there, a health pool lowered by it, and what is drawn from
// it stays so. False: the message is worth nothing, dropped whole. In a list
// of bodies the bad entry alone goes. A message whose handler mends its own
// numbers is left to it.
bool KeepFinite(Message &message);
bool Finite(const NpcEntry &entry);

// The game's own enums as messages carry them, by their last value (Invalid
// where they have one): held against the SDK's in plugin/src/enums_check.cpp,
// so a game update that adds one says so as the plugin is built.
inline constexpr std::uint8_t kLastAttackType = 16;  // gamedataAttackType
inline constexpr std::uint8_t kLastStim = 66;        // gamedataStimType
inline constexpr std::uint8_t kLastHighLevel = 10;   // gamedataNPCHighLevelState
inline constexpr std::uint8_t kLastUpperBody = 12;   // gamedataNPCUpperBodyState
inline constexpr std::uint8_t kLastStance = 8;       // gamedataNPCStanceState
inline constexpr std::uint8_t kLastFxAction = 19;    // gamedataFxAction
inline constexpr std::uint8_t kFirstOwnEffect = 200; // Shot::effect: tandem's own from there on
inline constexpr std::uint8_t kLastMappin = 150;     // gamedataMappinVariant
inline constexpr std::uint8_t kLastJournalState = 4; // gameJournalEntryState
inline constexpr std::uint8_t kLastCallPhase = 3;    // questPhoneCallPhase
inline constexpr std::uint8_t kLastCallVisuals = 1;  // questPhoneCallVisuals
inline constexpr std::uint8_t kLastLineType = 13;    // scnDialogLineType
// (EHitReactionZone, EHitShapeType, EAIDismembermentBodyPart: the scripts' own)
inline constexpr std::uint8_t kLastZone = 10;
inline constexpr std::int8_t kLastShape = 3, kLastPart = 5;
// The same for those: one no game has goes to the engine as it is, which
// looks tables up by it. False: dropped whole. In a list the bad entry alone
// goes; a hand-over loses its state of mind, never its NPC.
bool KeepKnown(Message &message);
} // namespace tandem::proto
