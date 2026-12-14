#pragma once

// The sentences the plugin builds in English, known again for the player's
// language (docs/architecture/strings.md, "The plugin's sentences").
//
// core/ says why a join was refused, how two installations differ, why
// co-op is off, why a session could not start: sentences made with
// std::format, logged as they are and shown by the scripts. A script
// cannot translate a sentence it does not know: Of() names the one a text
// is (its key in Text.reds, "Tandem-" + key) and the parts of it the
// translation shows (two at most: TandemText.F's). A text it does not know
// is shown as it is.
//
// The table is kept true by tests/wording_test.cpp, which passes what the
// real producers say (compat::RefusalForHost, compat::Differences,
// compat::Check, a port already taken) through Of(): a sentence reworded
// without its row fails there.

#include <string>
#include <string_view>

namespace tandem::wording {
struct Said {
  std::string key; // "": not a sentence of ours
  std::string a, b;
  bool operator==(const Said &) const = default;
};

Said Of(std::string_view sentence);
} // namespace tandem::wording
