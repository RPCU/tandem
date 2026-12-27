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
// Any thread (the quest hook): a side character's conversation refused on
// our V (a quest's, or its options not closed): its shop's vendor record
// kept while the freeze lasts, for the notice at its vendor.
void NoteRefusedConversation(std::uint64_t scene);
// A shop's conversation not started for our V because the character is the
// host's where it stands (`hosts`), or started: its last word (any thread).
// Withheld: that, or refused as above, for the shop's vendor record.
void NoteHostsConversation(std::uint64_t scene, bool hosts);
bool ShopTalkWithheld(std::uint64_t record);
// Game thread: whether the shop of that vendor record (a TweakDBID) had its
// conversation refused on our V in this freeze.
bool ShopTalkRefused(std::uint64_t record);
// One line for the freeze's report.
std::string ConversationsReport();
} // namespace tandem::plugin::engine
