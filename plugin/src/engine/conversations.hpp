#pragma once
// A side character's conversation with a frozen guest's V (core
// tandem/conversations.hpp, research docs/research/engine/story.md §13.249,
// §13.250): each scene the quest hook meets is classed once, on the game
// thread, from its own graph as the engine loads it and the game's journal
// (the quests under each journal root the scripts hand over: JournalRoot),
// cached by its resource path hash. A mixed one's quest options are closed
// the game's own way, their condition (scnChoiceNodeOption.questCondition)
// set to one that is never true, as CDPR closes an option; the rest of the
// conversation plays. Done on the scene's resource, held while the freeze
// lasts, so the scene system's own load of it (the loader keeps one resource
// per path while a token holds it) is the closed one; given back as the
// freeze ends. Feature `conversation options` (RTTI layouts and the loader's
// load by path); off, every conversation is refused whole, as a quest's is.

#include "tandem/conversations.hpp"

#include <cstdint>
#include <string>

namespace tandem::plugin::engine {
// The first frame (CheckAccess, game thread).
bool CheckConversations();
// Game thread, every few seconds on a guest: while our quests are frozen,
// the scenes the hook asked about are loaded and classed, the mixed ones'
// quest options closed (each once); not frozen, given back. How many scenes
// are classed now (-1: the feature is off; -2: frozen, the journal not read
// yet: the scripts hand over its roots, JournalRoot).
int KeepConversations();
// Game thread (the freeze's end): every closed option given back, the
// scenes let go (their verdicts kept).
void ReopenConversations();
// Any thread (the quest hook): what a scene is to a frozen guest. Not read
// yet: asked for (read on the game thread's next KeepConversations) and
// refused this time, as a quest's (the engine starts it again).
struct ConversationVerdict {
  bool known{};
  conversations::Kind kind{conversations::Kind::Quest};
  bool closed{}; // a mixed one's quest options are closed on this game
};
ConversationVerdict ConversationOf(std::uint64_t scene);
// Game thread (the scripts, TandemStory.JournalRoot): every quest under a
// journal root entry (gameJournalRootFolderEntry, read through RTTI), its
// path and type. How many quests the journal holds now (-1: unreadable).
int AddJournalRoot(void *root);
// One line for the freeze's report.
std::string ConversationsReport();
} // namespace tandem::plugin::engine
