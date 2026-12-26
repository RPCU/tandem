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
} // namespace tandem::proto
