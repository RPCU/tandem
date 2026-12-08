#pragma once

// An NPC's rarity is its body's, not its record's (docs/research/engine/
// combat.md §13.223, measured on 2.51 offline): gamePuppet keeps it at +0x588
// (gamedataNPCRarity, 9 none) and its NPCRarity record's id at +0x58C, set
// when the body attaches (only for what the population system spawned as
// an NPC: a crowd body keeps none) from its NPCRarity stat and its record,
// and later again by the puppet updater. The rarity's stat modifiers
// (health, HitShapeArmor, immunities…) go on the body once, by one engine
// function, which lists them at +0x578. A proxy is given its owner's NPC's
// rarity here (progression.md, "A proxy's rarity").

#include <cstdint>
#include <string>

namespace RED4ext::ent {
struct Entity;
}

namespace tandem::plugin::engine {
// The startup check (engine/access.cpp): gamePuppet's size and the code of
// the three functions as measured; the feature "npc rarity" is on or off
// after it.
bool CheckRarity();

// Game thread. Gives an NPC's body (a gamePuppet) the rarity `rarity`
// (gamedataNPCRarity: 0 Boss … 7 Weak, 9 none) and that rarity's record, as
// the engine sets them. When the body has no rarity modifiers on it (it
// had no rarity when it attached), the engine's own function puts the new
// rarity's on it; otherwise the body keeps those it has (a body's
// defences are fitted to its owner's by the scripts: Levels.reds).
// -1: not done (`why` says why), 0: it had that rarity, 1: set, 2: set and
// its modifiers put on.
int SetRarity(RED4ext::ent::Entity *entity, std::int32_t rarity, std::string &why);
} // namespace tandem::plugin::engine
