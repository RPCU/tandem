#pragma once

// The system's clipboard, for join codes alone (docs/architecture/
// coop-menu.md, "The join code copied"): the host's code put there, and one
// a friend sent found there. Never logged, never sent.

#include <string>
#include <string_view>

namespace tandem::plugin::clipboard {
// Puts `text` (ASCII) there. False when another program holds it.
bool Copy(std::string_view text);
// The join code it holds ("K7Q-2M9"), "" for anything else, for none, or
// when it cannot be read. Read again only once its content changed (the menu
// asks twice a second while its Join list is open), and nothing of another
// text is kept.
std::string JoinCode();
} // namespace tandem::plugin::clipboard
