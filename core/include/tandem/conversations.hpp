#pragma once

// A side character's conversation with a frozen guest's V
// (docs/architecture/story.md, "A guest's own story waits"; research
// docs/research/engine/story.md §13.249). The story and the quests are the
// host's; what is repeatable is anyone's (the user, 2026-12-06): a
// character's greeting, small talk, its shop, a repeatable hub choice run for
// a guest's V; a conversation that would start or move a quest, write a
// quest's or a romance's facts, a journal entry, a call or a map pin, or give
// a reward or an item, is refused. Each scene
// base\quest\default_dialogs.questphase starts is classed by what it writes
// (tools/archive/conversations.py, from 2.50's files): a quest's (a write of
// the story outside its talk choices: refused whole), mixed (only some of its
// talk choices write the story: it runs with those options closed, their
// conditions set to never, plugin engine/conversations.cpp) or repeatable.
// A scene whose own story writes all wait behind its pauses for a quest's
// fact is mixed too: those pauses closed, never ending (kGate; the melee
// trainer's mq025 tease, wat_lch_melee_01: his shop runs).

#include <cstdint>
#include <span>
#include <string_view>

namespace tandem::conversations {
enum class Kind : std::uint8_t { Quest = 0, Repeatable = 1, Mixed = 2 };

// A talk choice option: its choice node's id in the scene, its index there;
// or (index kGate) a pause node of the scene, waiting for a quest's fact,
// whose condition is closed (never true: its branch never runs).
inline constexpr std::uint16_t kGate = 0xFFFF;
struct Option {
  std::uint32_t node{};
  std::uint16_t index{};
};

struct Scene {
  std::uint64_t path{}; // the .scene's resource path hash (FNV-1a 64)
  Kind kind{};
  std::string_view name; // its file name, for the logs
  std::span<const Option> closed;
};

// Every scene of the table (61 in 2.50's file).
std::span<const Scene> Scenes();
// A scene by its path hash (null: not one of default_dialogs').
const Scene *Find(std::uint64_t path);
// Its kind: a scene the table lacks is a quest's (never the story's by mistake).
Kind KindOf(std::uint64_t path);
// The options a mixed scene closes on a guest (empty for the others).
std::span<const Option> ClosedOptions(std::uint64_t path);
// Whether it may start for a frozen guest's V: a repeatable one; a mixed one
// once its options are closed on this game (`closedHere`); a quest's never.
bool MayRun(Kind kind, bool closedHere);
// What it is to the freeze's report and logs ("repeatable", "mixed", "a quest's").
std::string_view Name(Kind kind);

// The talk choices a frozen guest's V is offered by a choice node already
// running (plugin engine/storychoices.cpp; research story.md §13.252): its
// options' set `options` (bit k: option k, the node's own copy), none of them
// in a scene of the story (`storyScene`: a quest's or a holocall by its own
// category); in a side character's scene, all but the options its table
// closes on that node (`node`, ClosedOptions of its path); unchanged when
// not frozen.
std::uint32_t OfferedChoices(std::uint32_t options, bool frozen, bool storyScene,
                             std::uint64_t path, std::uint32_t node);
} // namespace tandem::conversations
