#pragma once

// A test probe (tandem.ini `test = on`): the reference counts of a few
// TweakDB records, logged once a second. Read where TweakDB keeps each
// record's handle (recordsByID, under its records lock), never by copying
// it: a copy of a handle whose object is already gone would destroy it again.
// TweakDB holds each record for the whole game, so a strong count that sinks
// means some code releases a reference it never took. The crash of
// 2026-12-23 20:52:56 (instance a, rc-041b) was such a record,
// Items.Preset_Pulsar_Neon, destroyed while TweakDB still held it, then read
// by an NPC's behaviour on a job thread (research re.md §13.406's symptom,
// another path).

#include <cstdint>

namespace tandem::plugin::engine {
// Game thread, every engine frame; does nothing unless `test` is on, and
// logs at most once a second.
void WatchRecordCounts(bool test);
// Game thread (a test command, `record watch ID`): one more record to log,
// eight at most. 1 added, 0 watched already (or none), -1 the list full.
int WatchRecord(std::uint64_t id);
} // namespace tandem::plugin::engine
