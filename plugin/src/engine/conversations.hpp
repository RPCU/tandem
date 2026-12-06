#pragma once
// A side character's conversation with a frozen guest's V whose talk choices
// mix the repeatable and a quest's (core tandem/conversations.hpp, research
// docs/research/engine/story.md §13.249): on a guest, its quest options are
// closed the game's own way, their condition (scnChoiceNodeOption
// .questCondition) set to one that is never true, as CDPR closes an option
// (a fact `FAKE_FACT_DONT_TOUCH_THIS` compared to 999); the rest of the
// conversation plays. Done on the scene's resource, loaded by path and held
// while the freeze lasts, so the scene system's own load of it (the loader
// keeps one resource per path while a token holds it) is the closed one;
// given back as the freeze ends. Feature `conversation options` (RTTI
// layouts and the loader's load by path); off, such a conversation is
// refused whole, as a quest's is.

#include <cstdint>
#include <string>

namespace tandem::plugin::engine {
// The first frame (CheckAccess, game thread).
bool CheckConversations();
// Game thread, every few seconds on a guest: while our quests are frozen,
// the mixed scenes are loaded and their quest options closed (each once);
// not frozen, given back. How many scenes are closed now (-1: the feature
// is off).
int KeepConversations();
// Game thread (the freeze's end): every closed option given back, the
// scenes let go.
void ReopenConversations();
// Any thread (the quest hook): a mixed scene's quest options are closed on
// this game.
bool ConversationClosed(std::uint64_t scene);
// One line for the freeze's report.
std::string ConversationsReport();
} // namespace tandem::plugin::engine
