#pragma once

// The exception file in the plugin (docs/architecture/story-coop.md, "The
// exception rule"; tandem/exceptions.hpp): exceptions.txt beside the DLL and
// tandem.ini's lines, read at plugin load and handed to what uses them (the
// quest freeze's phase classes, scene privacy, the moment list); the quest
// objects' and the phone contacts' lines are asked here.
//
// An entry this game cannot resolve (a path that is no resource of its
// depot, a record its TweakDB lacks) is taken out at the first frame and
// registered: the fallback `story exception stale`, with its key.

#include "config.hpp"

#include "tandem/exceptions.hpp"

#include <filesystem>
#include <memory>

namespace tandem::plugin {
// Plugin load: `file` (exceptions.txt next to the DLL) and tandem.ini's
// lines; every entry applied. A missing file is said in words: the lists it
// holds are then empty (the whole open world waits on a frozen guest).
void LoadExceptions(const std::filesystem::path &file, const Config &config);
// The first frame (game thread, with the access checks): each path asked of
// the resource depot, each record of TweakDB; what does not resolve is
// taken out, registered, and the rest applied again.
void ResolveExceptions();
// The entries in force (any thread; a snapshot).
std::shared_ptr<const exceptions::List> Exceptions();
} // namespace tandem::plugin
