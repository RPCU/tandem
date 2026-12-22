#pragma once

// One journal entry set alone (docs/research/engine/story.md §13.99, read
// on 2.50 and 2.51 offline). JournalManager.ChangeEntryState moves more
// than its entry: Active climbs every ancestor, Succeeded and Failed end
// the Active descendants reached through Active children. Its one-entry
// setter, which each of those calls entry by entry (and the Inactive path
// alone), sets one entry and calls the journal's listeners: what a guest's
// leave needs to put back a journal the game left in a shape its calls
// cannot make again (an Active objective directly under a done quest).

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include <RED4ext/Handle.hpp>
#include <RED4ext/Scripting/IScriptable.hpp>

#include <cstdint>
#include <string>

namespace tandem::plugin::engine {
// The startup check (engine/access.cpp): the setter's code as measured on
// 2.51; the feature "journal set alone" is on or off after it.
bool CheckJournal();

// Game thread. `entry` (a gameJournalEntry of `manager`, the
// gameJournalManager) set to `state` (gameJournalEntryState 0..4) alone,
// its listeners told with `notify` (JournalNotifyOption). 1 set, 0 the
// engine refused (the same state, or Failed on an Inactive entry), -1 not
// done (`why` says why).
int SetEntryAlone(RED4ext::IScriptable *manager, RED4ext::Handle<RED4ext::IScriptable> &entry,
                  std::int32_t state, std::int32_t notify, std::string &why);
} // namespace tandem::plugin::engine
