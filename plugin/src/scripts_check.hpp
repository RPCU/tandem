#pragma once
// The installed scripts' natives against this DLL's, once at the first frame
// (tandem/natives_contract.hpp; degradations.md, `scripts natives`).

#include <filesystem>

namespace tandem::plugin {
// Reads the *Natives.reds of `game` (compat::ScriptsFolder), compares them with the
// RTTI this DLL registered, logs each difference and registers `scripts
// natives` when there is one.
void CheckInstalledNatives(const std::filesystem::path &game);
} // namespace tandem::plugin
