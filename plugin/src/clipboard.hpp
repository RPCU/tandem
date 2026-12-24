#pragma once

// The system's clipboard, for join codes alone (docs/architecture/
// coop-menu.md, "The join code copied"): the host's code put there, and one
// a friend sent found there. Nothing of it is logged here; a line elsewhere that
// names a code keeps its first two characters (log.hpp). Never sent.

#include <string>
#include <string_view>

namespace tandem::plugin::clipboard {
// All of it on a thread of its own: the system may ask another program's
// window for the text, or tell it that it lost it, and wait for its answer
// (seconds, when it hangs), our own window's too. No call here waits.

// Puts `text` (ASCII) there; Copied reads back whether it is: 1 it is, 0
// another program holds the clipboard, -1 not known yet.
void Copy(std::string_view text);
int Copied();
// The join code it holds ("K7Q-2M9"), "" for anything else or none, as last
// read; each call asks for another look (the menu does twice a second while
// its Join list is open), made only once its content changed. Nothing of
// another text is kept.
std::string JoinCode();
} // namespace tandem::plugin::clipboard
