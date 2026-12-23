#pragma once

// The system's clipboard, for join codes alone (docs/architecture/
// coop-menu.md, "The join code copied"): the host's code put there, and one
// a friend sent found there. Never logged, never sent.

#include <string>
#include <string_view>

namespace tandem::plugin::clipboard {
// Puts `text` (ASCII) there. False when another program holds it.
bool Copy(std::string_view text);
// Its text, the first 256 characters, those outside ASCII as spaces; "" for
// none, or for something else than text.
std::string Text();
} // namespace tandem::plugin::clipboard
