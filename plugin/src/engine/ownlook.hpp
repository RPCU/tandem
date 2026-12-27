#pragma once
// A partner's body wears its player's look alone. V's cutscene template, the
// puppets', carries the game's customization controllers: as a body starts,
// each puts on what our own V chose (hair, face, beard, nails, feet, breasts,
// drawn arms, and a body controller the whole of it), when the body is of our
// V's sex; on the other sex they find nothing. A partner of our sex then wore
// our V under their own look (research appearance.md §13.520).
//
// Two hooks, on what every one of them starts by: a puppet of ours is given
// no customization, as a body of the other sex is. A third on what
// puts the look of an arm cyberware in a body's hand on that body: our V's
// drawn arms, in our skin. Told by the entity's id,
// registered as the body is asked for (TandemNative.RegisterPuppet): our own
// V, its doubles (photo mode, a mirror, a menu's doll) and a scene's V are
// never one.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include <cstdint>
#include <string>

namespace tandem::plugin::engine {
// At load: the hooks, behind a check of the code they stand in. What came of
// it, for the log.
std::string InstallOwnLook(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle);
void RemoveOwnLook(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle);
// At the first frame (access.hpp): the two classes read. Feature "own
// look"; off: a partner of our V's sex wears ours under theirs, and its drawn
// arms are ours.
void CheckOwnLook();

// Whether this body was started without our V's customization: all it wears
// is what we put on it, its drawn arms too.
bool HasOwnLook(std::uint64_t entity);
// A body of ours was just asked for under this id: what an earlier entity of
// that id started with is not this one's word.
void ForgetOwnLook(std::uint64_t entity);
} // namespace tandem::plugin::engine
