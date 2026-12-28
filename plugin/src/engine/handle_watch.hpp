#pragma once

// A test probe (tandem.ini `handle_watch = on`): a reference released once too
// often, named as it happens. The crashes of 2026-12-24 05:34 and 2026-12-27
// 21:43 were in the engine's allocator, long after the fact: a handle's counter
// (strong, weak: 8 bytes) lowered by two after it was given back (research re.md
// §13.472, §13.640). Every counter whose last strong reference goes is kept
// from the allocator for a while, with its object's class and who let it go; a
// release that then finds no reference left is logged with its stack, and left
// out. What releases in code of its own (the SDK's handles, ours and other
// plugins') is seen as the counters are looked through, a second or two later.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include <string>

namespace tandem::plugin::engine {
std::string InstallHandleWatch(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle,
                               bool asked);
void RemoveHandleWatch(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle);
// Game thread, every engine frame: looks through a part of what is kept, and says
// how much there is every ten seconds.
void RunHandleWatch();
} // namespace tandem::plugin::engine
