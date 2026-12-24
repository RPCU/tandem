#pragma once

// Join codes kept out of the logs (core/src/relay.cpp; tests/relay_test.cpp).
// Apart from relay.hpp: every plugin source includes log.hpp.

#include <string>

namespace tandem::net {
// `line` with every join code in it, as shown to players ("K7Q-2M9", in lower
// case only with a digit in it), cut to its first two characters ("K7…"): for
// a log its player may send with a bug report. Longer words with dashes
// (dates, IDs) stay.
std::string HideJoinCodes(std::string line);
} // namespace tandem::net
