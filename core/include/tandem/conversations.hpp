#pragma once

// A side character's conversation with a frozen guest's V
// (docs/architecture/story.md, "A guest's own story waits"; research
// docs/research/engine/story.md §13.249, §13.250). The story and the quests
// are the host's; what is repeatable is anyone's (the user, 2026-12-06): a
// character's greeting, small talk, its shop, a repeatable hub choice run for
// a guest's V; a conversation that would start or move a quest, write a
// quest's facts, a journal entry, a call or a map pin, or give a reward or an
// item, is refused. Each scene is classed when the game first starts it for
// a frozen guest, from its own graph as the engine loaded it (plugin
// engine/conversations.cpp) and the game's journal, by what its quest nodes
// write: a quest's (a write of the story outside its talk choices: refused
// whole), mixed (only some of its talk choices write the story: it runs with
// those options closed, their conditions set to never) or repeatable. No
// scene, fact or journal entry is named here: a new one is classed the same
// way.

#include <cstdint>
#include <map>
#include <set>
#include <string>
#include <string_view>
#include <vector>

namespace tandem::conversations {
enum class Kind : std::uint8_t { Quest = 0, Repeatable = 1, Mixed = 2 };

// A talk choice option: its choice node's id in the scene, its index there.
struct Option {
  std::uint32_t node{};
  std::uint16_t index{};
  friend bool operator==(const Option &, const Option &) = default;
  friend auto operator<=>(const Option &, const Option &) = default;
};

// A scene's graph as the plugin reads it (scnSceneResource.sceneGraph):
// each node's id, whether it is a choice node (scnChoiceNode, its option
// count) or a quest node that writes the story (scnQuestNode, Writes), and
// its output sockets (stamp name and ordinal; a choice's option k leaves by
// name 0, ordinal k, its other exits by another name), each to node ids.
struct Socket {
  std::uint16_t name{};
  std::uint16_t ordinal{};
  std::vector<std::uint32_t> to;
};
struct Node {
  std::uint32_t id{};
  bool choice{};
  std::uint16_t options{};
  bool writes{};
  std::vector<Socket> outputs;
};
struct Graph {
  std::vector<std::uint32_t> entries; // its entry points' nodes
  std::vector<Node> nodes;
};

// A scene's verdict: what it writes from its entry points up to its first
// choice node and from each choice's other exits up to the next (a write
// there: a quest's), and each option's writes up to the next choice node (an
// option that writes is closed, and so is one leading only to choice nodes
// whose every option is closed: no hub is left empty). Mixed when some
// options are closed, else repeatable.
struct Verdict {
  Kind kind{Kind::Quest};
  std::vector<Option> closed; // sorted
};
Verdict Classify(const Graph &graph);

// What a scene's quest node (scnQuestNode.questNode) is, by its class and
// its type's: a fact set (questFactsDBManagerNodeDefinition), a journal
// change (questJournalNodeDefinition), a call or phone status, a contact
// added (questPhoneManagerNodeDefinition, questAddRemoveContact_NodeType), an
// item given or taken (questItemManagerNodeDefinition,
// questAddRemoveItem_NodeType) or another item node, a map pin, a reward.
enum class QuestNode : std::uint8_t {
  Other = 0,
  Fact = 1,
  Journal = 2,
  Call = 3,
  Contact = 4,
  ItemChange = 5,
  Item = 6,
  Mappin = 7,
  Reward = 8,
};
// Whether it writes the story: a fact a story quest owns (`storyFact`:
// Journal::StoryFact), a journal entry that belongs to a quest
// (`questEntry`) or any other but a point of interest's pin (`pin`), a call,
// a map pin, a reward, an item given or taken. A contact added is not (a V
// that talks to someone gets their number); a checkpoint is not (a guest in
// a session never saves).
bool Writes(QuestNode node, bool storyFact, bool questEntry, bool pin);

// gameJournalQuestType: MainQuest 0, SideQuest 1 and MinorQuest 2 are the
// story's (final.reds (2.50):7102).
bool StoryType(std::int32_t type);

// The game's journal quests, read from its own entries at run time (each
// gameJournalQuest's path, its ids from the journal's root, and its type).
class Journal {
public:
  void Add(std::string_view path, std::int32_t type);
  std::size_t Quests() const { return m_quests.size(); }
  // The type of the quest a journal path belongs to (the quest itself or an
  // entry under it); -1 none.
  std::int32_t QuestTypeOf(std::string_view path) const;
  // Whether a fact is a story quest's: its first word (up to the first `_`)
  // is the first word of a main, side or minor quest's id (`q001_intro`,
  // `sq025_delamain`, `mq033_tarot`: q001_*, sq025_*, mq033_* are theirs).
  bool StoryFact(std::string_view fact) const;
  // A scene's fact set (questSetVar_NodeType) that writes the story: a
  // story quest's fact, but a flag cleared (set to exactly 0: a scene's own
  // switch put back, `mq033_vic_dialogue_off` at Viktor's goodbye).
  bool StoryFactSet(std::string_view fact, bool exact, std::int32_t value) const {
    return StoryFact(fact) && !(exact && value == 0);
  }

private:
  std::map<std::string, std::int32_t, std::less<>> m_quests; // lower-case path -> type
  std::set<std::string, std::less<>> m_storyWords;
};

// Whether it may start for a frozen guest's V: a repeatable one; a mixed one
// once its options are closed on this game (`closedHere`); a quest's never.
bool MayRun(Kind kind, bool closedHere);
// What it is to the freeze's report and logs ("repeatable", "mixed", "a quest's").
std::string_view Name(Kind kind);
} // namespace tandem::conversations
