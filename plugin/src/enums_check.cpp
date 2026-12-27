// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "tandem/finite.hpp"

#include <RED4ext/Scripting/Natives/Generated/game/JournalEntryState.hpp>
#include <RED4ext/Scripting/Natives/Generated/game/data/AttackType.hpp>
#include <RED4ext/Scripting/Natives/Generated/game/data/FxAction.hpp>
#include <RED4ext/Scripting/Natives/Generated/game/data/MappinVariant.hpp>
#include <RED4ext/Scripting/Natives/Generated/game/data/NPCHighLevelState.hpp>
#include <RED4ext/Scripting/Natives/Generated/game/data/NPCStanceState.hpp>
#include <RED4ext/Scripting/Natives/Generated/game/data/NPCUpperBodyState.hpp>
#include <RED4ext/Scripting/Natives/Generated/game/data/StimType.hpp>
#include <RED4ext/Scripting/Natives/Generated/quest/PhoneCallPhase.hpp>
#include <RED4ext/Scripting/Natives/Generated/quest/PhoneCallVisuals.hpp>
#include <RED4ext/Scripting/Natives/Generated/scn/DialogLineType.hpp>

// Core's last value of each of the game's enums a message carries
// (proto::KeepKnown) is the game's, as the SDK read it. One that differs: the
// game gained a value; a game that says it would be dropped by the others.
namespace tandem::plugin {
namespace {
template <class Last> constexpr bool Is(std::uint8_t ours, Last last) {
  return ours == static_cast<int>(last);
}
} // namespace
static_assert(Is(proto::kLastAttackType, RED4ext::game::data::AttackType::Invalid));
static_assert(Is(proto::kLastStim, RED4ext::game::data::StimType::Invalid));
static_assert(Is(proto::kLastHighLevel, RED4ext::game::data::NPCHighLevelState::Invalid));
static_assert(Is(proto::kLastUpperBody, RED4ext::game::data::NPCUpperBodyState::Invalid));
static_assert(Is(proto::kLastStance, RED4ext::game::data::NPCStanceState::Invalid));
static_assert(Is(proto::kLastFxAction, RED4ext::game::data::FxAction::Invalid));
static_assert(Is(proto::kLastMappin, RED4ext::game::data::MappinVariant::Invalid));
static_assert(Is(proto::kLastJournalState, RED4ext::game::JournalEntryState::Failed));
static_assert(Is(proto::kLastCallPhase, RED4ext::quest::PhoneCallPhase::EndCall));
static_assert(Is(proto::kLastCallVisuals, RED4ext::quest::PhoneCallVisuals::Somi));
static_assert(Is(proto::kLastLineType, RED4ext::scn::DialogLineType::Narrator));
} // namespace tandem::plugin
