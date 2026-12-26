#pragma once
// A remote V's look: a character customization state (face, body, hair...)
// resolved into appearance keys and scheduled on a puppet by the engine's
// appearance changer, the way the game dresses a player template. V's
// third-person templates carry no meshes of their own: without a look the
// puppet is invisible. Facts: docs/research/engine-knowledge.md §5.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include <RED4ext/Scripting/Natives/Generated/game/ui/ICharacterCustomizationState.hpp>
#include <RED4ext/Scripting/Natives/entEntity.hpp>

#include "tandem/protocol.hpp"

#include <cstdint>
#include <string_view>
#include <vector>

namespace tandem::plugin::engine {
// At the first frame (access.hpp): "looks" is the appearance changer's
// schedule function (off: nothing is dressed, ScheduleLook and ApplyLook
// answer -1); "look keys" is the customization state's four virtual slots
// (off: our own look is not read, CollectLook is empty and ApplyLook -1;
// looks received from others are still scheduled).
bool CheckLooks();

// The appearance keys of `state` for a whole third-person V (head, body,
// arms), to send to the others; `arms` the arms group (puppets::ArmsGroup).
// Empty when the state is unusable (logged).
std::vector<proto::AppearanceKey>
CollectLook(const RED4ext::Handle<RED4ext::game::ui::ICharacterCustomizationState> &state,
            bool male, std::string_view arms);

// "look shape": the state's morph targets (off: CollectShape is empty, the
// others see the default face).
bool CheckLookShape();

// The shape of `state`'s V beside its keys: its face's regions, breast size
// and long nails, each region that is not the default's. Empty when the
// state is unusable (logged).
std::vector<proto::ShapePart>
CollectShape(const RED4ext::Handle<RED4ext::game::ui::ICharacterCustomizationState> &state,
             bool male, std::string_view arms);

// The keys `state`'s own V puts on as the arm cyberware of `group`
// (puppets::DrawnGroup) is drawn. Empty when it has none or is unusable.
std::vector<proto::AppearanceKey>
CollectDrawn(const RED4ext::Handle<RED4ext::game::ui::ICharacterCustomizationState> &state,
             bool male, std::string_view group);

// "drawn arms": the game's own controller of a body's arm cyberware (research
// appearance.md §13.517). Off: it goes on putting our V's arms on a puppet of
// our V's sex, and QuietArms answers false.
bool CheckDrawnArms();

// A puppet's arms controller made to do nothing, as it does by itself on a
// body of the other sex than our V's. True: whatever arms are drawn there are
// ours to put on (ScheduleArms). Game thread; asked again at each draw.
bool QuietArms(const RED4ext::Handle<RED4ext::ent::Entity> &entity);

// What `entity`'s morph target manager is still to be asked for `shape`
// (puppets::ShapeSteps), taken as worn from now on.
std::vector<proto::ShapePart> TakeShapeSteps(std::uint64_t entity,
                                             const std::vector<proto::ShapePart> &shape);

// Schedules keys received from another player on `entity`. An entity that
// already wears exactly these keys is left alone (re-applying an identical
// look many times crashed NCO's observers). One that wears other keys is not
// given these on top (the engine's change only adds: both looks would show):
// puppets::kLookWearsAnother (-2), its body is to be built again. Answers the
// number scheduled, 0 when skipped, -1 on failure (logged).
std::int32_t ScheduleLook(const RED4ext::Handle<RED4ext::ent::Entity> &entity,
                          const std::vector<proto::AppearanceKey> &keys);

// The arms of the cyberware drawn in the hand of a puppet
// (puppets::DrawnArmsToWear; empty: put away): the ones there before taken off
// and these put on in one change, as the engine's own arms controller does.
// The number of keys put on; 0 when it wears just these; -1 on failure
// (logged); kArmsBusy while its last change is not done: ask again.
inline constexpr std::int32_t kArmsBusy = -2;
std::int32_t ScheduleArms(const RED4ext::Handle<RED4ext::ent::Entity> &entity,
                          const std::vector<proto::AppearanceKey> &keys);

// Schedules `state`'s look on `entity` (asynchronous). Answers the number of
// appearance keys scheduled, 0 or puppets::kLookWearsAnother as ScheduleLook
// for an entity that wears a look already, or -1 when nothing was (logged).
std::int32_t
ApplyLook(const RED4ext::Handle<RED4ext::ent::Entity> &entity,
          const RED4ext::Handle<RED4ext::game::ui::ICharacterCustomizationState> &state, bool male);

// A body of ours was just asked for under this entity id: whatever an
// earlier entity of that id wore is not this one's. A puppet's id is a
// transient one (Codeware's GetNextTransientID: the loaded game's counter);
// if that counter starts over at a load (not measured), a new puppet gets
// the id a puppet had before it: remembered as dressed, it would never be
// dressed (the same look: skipped).
void ForgetLook(std::uint64_t entity);
} // namespace tandem::plugin::engine
