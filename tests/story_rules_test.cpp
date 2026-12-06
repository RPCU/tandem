// The guest's and the host's story rules as Story.reds asks them, without
// the game (docs/architecture/story.md): when the story plays, the host's
// scene tier as a guest lives it, the holds near the host's scene and the
// offer to join from afar, our story flags, a private scene, the journal's
// put-back, what is left over, the reward windows.

#include "tandem/conversations.hpp"
#include "tandem/story.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <cstdint>
#include <fstream>
#include <initializer_list>
#include <sstream>
#include <string>
#include <string_view>
#include <vector>

using namespace tandem;

TEST_CASE("story rules: the story plays 2 s after the load") {
  CHECK_FALSE(story::Playing(false, 12.0f, 10.0f));
  CHECK(story::Playing(false, 12.1f, 10.0f));
  CHECK(story::Playing(true, 0.0f, 10.0f));
  CHECK(story::Solo(0, true));
  CHECK_FALSE(story::Solo(0, false));
  CHECK_FALSE(story::Solo(2, true));
  CHECK(story::Live(2, true));
  CHECK_FALSE(story::Live(0, true));
  CHECK_FALSE(story::Live(2, false));
  // A join the co-op menu chose holds our story from the load.
  CHECK(story::HoldsEarly(0, 2, true));
  CHECK_FALSE(story::HoldsEarly(1, 2, true));
  CHECK_FALSE(story::HoldsEarly(0, 1, true));
  CHECK_FALSE(story::HoldsEarly(0, 2, false));
  // A session that ended before the welcome while the join goes on.
  CHECK(story::JoinGoesOn(2, 1));
  CHECK(story::JoinGoesOn(2, 4));
  CHECK_FALSE(story::JoinGoesOn(2, 0));
  CHECK_FALSE(story::JoinGoesOn(2, 5));
  CHECK_FALSE(story::JoinGoesOn(1, 2));
}

TEST_CASE("story rules: clocks") {
  CHECK(story::Every(10.5f, 10.0f, story::kFlagsEvery));
  CHECK_FALSE(story::Every(10.4f, 10.0f, story::kFlagsEvery));
  CHECK(story::kPrivateEvery == 0.5f);
  // Our private scene: every 0.5 s; at once when a scene takes or lets go
  // of our V; each look for 2 s after while its class is not known yet.
  CHECK_FALSE(story::PrivateDue(10.1f, 10.0f, 0, 0, 0.0f, false));
  CHECK(story::PrivateDue(10.5f, 10.0f, 0, 0, 0.0f, false));
  CHECK(story::PrivateDue(10.1f, 10.0f, 2, 0, 0.0f, false));
  CHECK(story::PrivateDue(10.1f, 10.0f, 0, 2, 5.0f, true));
  CHECK(story::PrivateDue(10.2f, 10.1f, 2, 2, 10.1f, false));
  CHECK(story::PrivateDue(12.0f, 11.9f, 2, 2, 10.1f, false));
  CHECK_FALSE(story::PrivateDue(12.2f, 12.1f, 2, 2, 10.1f, false));
  CHECK_FALSE(story::PrivateDue(10.2f, 10.1f, 2, 2, 10.1f, true));
  CHECK_FALSE(story::PrivateDue(10.2f, 10.1f, 1, 1, 10.1f, false));
  CHECK(story::Every(12.0f, 10.0f, story::kCompanionsEvery));
  CHECK_FALSE(story::Every(11.9f, 10.0f, story::kCompanionsEvery));
  // An autosave queued meanwhile is dropped every 5 s (strictly past).
  CHECK_FALSE(story::AutosaveDue(15.0f, 10.0f));
  CHECK(story::AutosaveDue(15.1f, 10.0f));
}

TEST_CASE("story rules: the host's scene tier as a guest lives it") {
  CHECK(story::GuestTier(0, 3, false, false) == 3);
  // A private scene, the host away from its body, our V in another world:
  // no scene here.
  CHECK(story::GuestTier(8, 5, false, false) == 1);
  CHECK(story::GuestTier(0, 5, true, false) == 1);
  CHECK(story::GuestTier(0, 5, false, true) == 1);
  // A braindance or Johnny: a cinematic at least.
  CHECK(story::GuestTier(1, 1, false, false) == 4);
  CHECK(story::GuestTier(2, 3, false, false) == 4);
  CHECK(story::GuestTier(2, 5, false, false) == 5);
  CHECK(story::GuestTier(16, 2, false, false) == 2);
}

TEST_CASE("story rules: holds near the host's scene, the offer to join from afar") {
  using V = std::vector<std::int32_t>;
  CHECK(story::HoldsFor(30.0f, 3, false) == V{0});
  CHECK(story::HoldsFor(10.0f, 4, false) == V{0, 1});
  CHECK(story::HoldsFor(30.1f, 5, false).empty());
  CHECK(story::HoldsFor(-1.0f, 5, false).empty());
  CHECK(story::HoldsFor(0.0f, 2, false).empty());
  // Watching: parked, still and safe, each record once, in the script's order.
  CHECK(story::HoldsFor(-1.0f, 5, true) == V{2, 3, 0, 1});
  CHECK(story::HoldsFor(5.0f, 3, true) == V{0, 2, 3, 1});
  CHECK(story::HoldsFor(5.0f, 4, true) == V{0, 1, 2, 3});
  CHECK(story::HoldsCombat(30.0f, 3));
  CHECK_FALSE(story::HoldsCombat(30.0f, 2));
  CHECK(story::HoldsGod(0.0f, 4));
  CHECK_FALSE(story::HoldsGod(0.0f, 3));
  CHECK_FALSE(story::HoldsGod(-1.0f, 5));
  // Offered when far (or not drawn) from a cinematic; closed below one or
  // while watching; as is in between.
  CHECK(story::JoinOffer(4, false, 100.1f) == 1);
  CHECK(story::JoinOffer(5, false, -1.0f) == 1);
  CHECK(story::JoinOffer(4, false, 100.0f) == 0);
  CHECK(story::JoinOffer(4, false, 50.0f) == 0);
  CHECK(story::JoinOffer(3, false, 500.0f) == 2);
  CHECK(story::JoinOffer(5, true, 500.0f) == 2);
  CHECK(story::NearHost(30.0f));
  CHECK(story::NearHost(0.0f));
  CHECK_FALSE(story::NearHost(30.1f));
  CHECK_FALSE(story::NearHost(-1.0f));
  CHECK(story::TakesPart(150.0f));
  CHECK_FALSE(story::TakesPart(150.1f));
  CHECK_FALSE(story::TakesPart(-1.0f));
}

TEST_CASE("story rules: our story flags, and the host's changes said") {
  CHECK(story::OurFlags(false, false, false, false, false, false, false, false) == 0);
  CHECK(story::OurFlags(true, true, true, false, false, false, false, false) == 11);
  // The moment and its watch are the host's; spectating a guest's.
  CHECK(story::OurFlags(false, false, false, true, true, true, true, false) == 80);
  CHECK(story::OurFlags(false, false, false, true, false, true, false, false) == 0);
  CHECK(story::OurFlags(false, false, false, false, true, true, true, false) == 32);
  CHECK(story::OurFlags(false, false, false, true, true, false, false, true) == 144);
  // A guest's own travel lock is not said.
  CHECK(story::OurFlags(false, false, false, false, false, false, false, true) == 0);
  using V = std::vector<std::int32_t>;
  CHECK(story::HostFlagNews(0, 0).empty());
  CHECK(story::HostFlagNews(0, 2) == V{0});
  CHECK(story::HostFlagNews(2, 0) == V{1});
  CHECK(story::HostFlagNews(0, 1) == V{2});
  CHECK(story::HostFlagNews(1, 0).empty());
  CHECK(story::HostFlagNews(0, 128) == V{3});
  CHECK(story::HostFlagNews(128, 0) == V{4});
  CHECK(story::HostFlagNews(0, 131) == V{0, 2, 3});
  CHECK(story::HostFlagNews(131, 131).empty());
  CHECK(story::HostFlagNews(130, 1) == V{1, 2, 4});
}

TEST_CASE("story rules: a private scene") {
  CHECK(story::PrivateScene(true, 0, 0, false));
  // A minor conversation is listened in now (scene-replay.md §14).
  CHECK_FALSE(story::PrivateScene(false, 2, 2, false));
  CHECK(story::PrivateScene(false, 3, 3, false));
  CHECK(story::PrivateScene(false, 2, 4, false));
  CHECK_FALSE(story::PrivateScene(false, 2, 1, false));
  CHECK_FALSE(story::PrivateScene(false, 1, 3, false));
  // Its class unknown a moment: kept while it lasts, never begun.
  CHECK(story::PrivateScene(false, 2, 0, true));
  CHECK_FALSE(story::PrivateScene(false, 2, 0, false));
  CHECK_FALSE(story::PrivateScene(false, 2, 1, true));
}

TEST_CASE("story rules: what runs on a frozen guest") {
  using P = story::FreezePhase;
  using N = story::FrozenNode;
  // The open world always; the story never, whatever the node.
  CHECK(story::RunsFrozen(P::World, N::Plain, true, true));
  CHECK(story::RunsFrozen(P::World, N::WritesStory, true, true));
  CHECK(story::RunsFrozen(P::World, N::Conversation, true, true));
  CHECK_FALSE(story::RunsFrozen(P::Story, N::Plain, false, false));
  CHECK_FALSE(story::RunsFrozen(P::Story, N::WritesStory, false, false));
  CHECK_FALSE(story::RunsFrozen(P::Story, N::Conversation, false, false));
  // A gig apart from the host; an activity where our world leads.
  CHECK_FALSE(story::RunsFrozen(P::Gig, N::Plain, true, false));
  CHECK(story::RunsFrozen(P::Gig, N::Plain, false, true));
  CHECK(story::RunsFrozen(P::Gig, N::Conversation, false, true));
  CHECK_FALSE(story::RunsFrozen(P::Activity, N::Plain, false, true));
  CHECK(story::RunsFrozen(P::Activity, N::Plain, true, false));
  // The side characters (pair-listen-vendor, 2026-12-06): their spawn sets
  // run, grouped or not, so a guest's own Viktor stands at his clinic; a
  // journal entry, a contact or call, a map pin of theirs waits as the
  // story's; a conversation of theirs that is a quest's never starts, one
  // that is ours to have (repeatable, its quest options closed) starts where
  // our world leads (the user, 2026-12-06): near the host the character is
  // the host's.
  CHECK(story::RunsFrozen(P::Characters, N::Plain, true, true));
  CHECK(story::RunsFrozen(P::Characters, N::Plain, false, false));
  CHECK_FALSE(story::RunsFrozen(P::Characters, N::WritesStory, true, true));
  CHECK_FALSE(story::RunsFrozen(P::Characters, N::WritesStory, false, false));
  CHECK_FALSE(story::RunsFrozen(P::Characters, N::Conversation, true, true));
  CHECK_FALSE(story::RunsFrozen(P::Characters, N::Conversation, false, false));
  CHECK(story::RunsFrozen(P::Characters, N::OwnConversation, true, false));
  CHECK(story::RunsFrozen(P::Characters, N::OwnConversation, false, false));
  CHECK_FALSE(story::RunsFrozen(P::Characters, N::OwnConversation, false, true));
  CHECK_FALSE(story::RunsFrozen(P::Characters, N::OwnConversation, true, true));
  // Elsewhere a conversation is the phase's (the story's waits).
  CHECK_FALSE(story::RunsFrozen(P::Story, N::OwnConversation, false, false));
}

TEST_CASE("story rules: what a frozen guest gives back") {
  using P = story::FreezePhase;
  using N = story::FrozenNode;
  // The story's, a gig's, an activity's signals wait for the freeze's end.
  CHECK(story::HeldFrozen(P::Story, N::Plain));
  CHECK(story::HeldFrozen(P::Story, N::Conversation));
  CHECK(story::HeldFrozen(P::Gig, N::Conversation));
  CHECK(story::HeldFrozen(P::Activity, N::Plain));
  // A character's journal, phone or map pin too; its conversation is
  // dropped: the game starts it again as our V comes back.
  CHECK(story::HeldFrozen(P::Characters, N::WritesStory));
  CHECK_FALSE(story::HeldFrozen(P::Characters, N::Conversation));
  CHECK_FALSE(story::HeldFrozen(P::Characters, N::OwnConversation));
}

TEST_CASE("story rules: a phase node is the phase it starts, under the story") {
  using P = story::FreezePhase;
  // ep1_open_world (in no list) starting Dogtown's community, its sandbox
  // activities, Mr. Hands' gigs: each the class of what it starts.
  CHECK(story::StartedPhase(P::Story, P::World) == P::World);
  CHECK(story::StartedPhase(P::Story, P::Activity) == P::Activity);
  CHECK(story::StartedPhase(P::Story, P::Gig) == P::Gig);
  CHECK(story::StartedPhase(P::Story, P::Characters) == P::Characters);
  // Starting a phase in no list (Dogtown's dynamic events): the story's.
  CHECK(story::StartedPhase(P::Story, P::Story) == P::Story);
  // A listed phase's own nodes keep its class, whatever they start: the
  // open world's children run, an activity's wait with it.
  CHECK(story::StartedPhase(P::World, P::Story) == P::World);
  CHECK(story::StartedPhase(P::World, P::Activity) == P::World);
  CHECK(story::StartedPhase(P::Activity, P::World) == P::Activity);
  CHECK(story::StartedPhase(P::Gig, P::Story) == P::Gig);
}

TEST_CASE("story rules: a router, by its graph") {
  using P = story::FreezePhase;
  using N = story::GraphNode;
  const N flow{.gating = true};
  const auto starts = [](P started) {
    return N{.gating = true, .startsResource = true, .started = started};
  };
  const N inlinePhase{.gating = true}; // a phase node with its graph inside
  // ep1_open_world's root graph (2.50, research story.md §13.168): input,
  // hubs, pauses on ep1_active and ep1_side_content, deletion markers, a
  // world toggle, inline phases, and phase nodes starting Dogtown's
  // community (the open world), sandbox (an activity), street stories (a
  // gig), dynamic events (the story's).
  const std::vector<N> openWorld{
      flow,       flow, starts(P::World), starts(P::Activity), starts(P::Gig), starts(P::Story),
      inlinePhase};
  CHECK(story::Router(openWorld, false));
  // One node that writes or acts (a journal entry, a scene, a fact, a
  // spawner): the story's, whatever else it holds.
  auto writes = openWorld;
  writes.push_back(N{.gating = false});
  CHECK_FALSE(story::Router(writes, false));
  // Gating only but starting nothing of the open world (a quest's own
  // structure: its phases are the story's): not one.
  CHECK_FALSE(story::Router(std::vector<N>{flow, starts(P::Story), inlinePhase}, false));
  CHECK_FALSE(story::Router(std::vector<N>{flow, flow}, false));
  // A router's inline phase is the router's own: gating only is enough (the
  // boundaries' variant toggles); one with a fast-travel event waits.
  CHECK(story::Router(std::vector<N>{flow, flow}, true));
  CHECK_FALSE(story::Router(std::vector<N>{flow, N{.gating = false}}, true));
  // Empty or unread: not one.
  CHECK_FALSE(story::Router({}, false));
  CHECK_FALSE(story::Router({}, true));
  // The classes it may hold: flow, phase starts and world toggles; none
  // that writes (the side characters' story writers, a scene, a spawner).
  for (const auto *name : {"questPauseConditionNodeDefinition", "questPhaseNodeDefinition",
                           "questLogicalHubNodeDefinition", "questWorldDataManagerNodeDefinition"})
    CHECK(std::ranges::find(story::kGatingNodes, std::string_view{name}) !=
          story::kGatingNodes.end());
  for (const auto *name : {"questJournalNodeDefinition", "questPhoneManagerNodeDefinition",
                           "questMappinManagerNodeDefinition", "questSceneNodeDefinition",
                           "questFactsDBManagerNodeDefinition", "questSpawnManagerNodeDefinition",
                           "questEventManagerNodeDefinition", "questGameManagerNodeDefinition"})
    CHECK(std::ranges::find(story::kGatingNodes, std::string_view{name}) ==
          story::kGatingNodes.end());
}

TEST_CASE("story rules: a router's own nodes run, each phase it starts is its own") {
  using P = story::FreezePhase;
  // ep1_open_world's pauses on ep1_active and ep1_side_content, its hubs,
  // deletion markers, world toggles and inline phases (the stadium's
  // crowds, the data terminals, the boundaries): the open world's.
  CHECK(story::RouterNode(true, false, P::Story) == P::World);
  // What it starts behind them: the vendors run, the sandbox activities and
  // world encounters follow the leader, Mr. Hands' gigs (the street
  // stories) are a gig's, the dynamic events, convoys and drones (in no
  // list) wait as the story's.
  CHECK(story::RouterNode(true, true, P::World) == P::World);
  CHECK(story::RouterNode(true, true, P::Activity) == P::Activity);
  CHECK(story::RouterNode(true, true, P::Gig) == P::Gig);
  CHECK(story::RouterNode(true, true, P::Story) == P::Story);
  // So, on a guest grouped with the host (its gigs and activities the
  // host's): the gate's node runs, the street stories and sandbox wait for
  // the guest's world to lead; apart they run as its own.
  const auto runs = [](P phase, bool grouped) {
    return story::RunsFrozen(phase, story::FrozenNode::Plain, grouped, grouped);
  };
  CHECK(runs(story::RouterNode(true, false, P::Story), true));
  CHECK(runs(story::RouterNode(true, true, P::World), true));
  CHECK_FALSE(runs(story::RouterNode(true, true, P::Gig), true));
  CHECK_FALSE(runs(story::RouterNode(true, true, P::Activity), true));
  CHECK(runs(story::RouterNode(true, true, P::Gig), false));
  CHECK(runs(story::RouterNode(true, true, P::Activity), false));
  CHECK_FALSE(runs(story::RouterNode(true, true, P::Story), false));
  // A node of another class in a phase taken for a router (an inline
  // phase read through its parent's graph): the story's, whatever it is.
  CHECK(story::RouterNode(false, false, P::World) == P::Story);
  CHECK(story::RouterNode(false, true, P::World) == P::Story);
}

TEST_CASE("story rules: the scenes whose talk choices a frozen guest never gets") {
  // A quest's scene, by the game's own category: main, side, minor, other,
  // and the holocalls (Fool on the Hill's talk with Viktor is minorQuests:
  // pair-listen-vendor, 2026-12-06).
  for (const auto category : std::initializer_list<std::int8_t>{1, 2, 3, 4, 12})
    CHECK(story::StoryScene(category));
  // Not the story's: voicesets, the side characters' default dialogues
  // (dialoguesQuests: their own rules), the open world's (street stories,
  // vendors, dancefloors, city, chats, other), `other`, and no category.
  for (const auto category :
       std::initializer_list<std::int8_t>{0, 5, 6, 7, 8, 9, 10, 11, 13, -1, 14})
    CHECK_FALSE(story::StoryScene(category));
}

TEST_CASE("conversations: a scene's verdict from its own graph") {
  using conversations::Kind;
  using N = conversations::Node;
  using S = conversations::Socket;
  // Entry 1 -> hub 2: option 0 -> 3 (writes) -> hub 2; option 1 -> 4 (a
  // shop: nothing) -> hub 2; its exit (name 1) -> 5 (end).
  conversations::Graph graph{
      .entries = {1},
      .nodes = {N{.id = 1, .outputs = {S{.to = {2}}}},
                N{.id = 2,
                  .choice = true,
                  .options = 2,
                  .outputs = {S{.name = 0, .ordinal = 0, .to = {3}},
                              S{.name = 0, .ordinal = 1, .to = {4}},
                              S{.name = 1, .ordinal = 0, .to = {5}}}},
                N{.id = 3, .writes = true, .outputs = {S{.to = {2}}}},
                N{.id = 4, .outputs = {S{.to = {2}}}}, N{.id = 5}},
  };
  auto verdict = conversations::Classify(graph);
  CHECK(verdict.kind == Kind::Mixed);
  REQUIRE(verdict.closed.size() == 1);
  CHECK(verdict.closed[0] == conversations::Option{2, 0});
  // Nothing writes: repeatable.
  graph.nodes[2].writes = false;
  verdict = conversations::Classify(graph);
  CHECK(verdict.kind == Kind::Repeatable);
  CHECK(verdict.closed.empty());
  // A write before the first hub, or after its exit: a quest's.
  graph.nodes[4].writes = true;
  CHECK(conversations::Classify(graph).kind == Kind::Quest);
  graph.nodes[4].writes = false;
  graph.nodes[0].writes = true;
  CHECK(conversations::Classify(graph).kind == Kind::Quest);
  graph.nodes[0].writes = false;
  // An option leading only to a hub whose every option is closed is closed.
  graph.nodes.push_back(
      N{.id = 6, .choice = true, .options = 1, .outputs = {S{.name = 0, .ordinal = 0, .to = {7}}}});
  graph.nodes.push_back(N{.id = 7, .writes = true});
  graph.nodes[3].outputs = {S{.to = {6}}}; // option 1 (the shop) leads to hub 6
  verdict = conversations::Classify(graph);
  CHECK(verdict.kind == Kind::Mixed);
  CHECK(verdict.closed == std::vector<conversations::Option>{conversations::Option{2, 1},
                                                             conversations::Option{6, 0}});
}

TEST_CASE("conversations: what a scene's quest node writes, by the journal") {
  using Q = conversations::QuestNode;
  conversations::Journal journal;
  journal.Add("quests/minor_quest/mq033_tarot", 2);
  journal.Add("quests/side_quest/sq025_delamain", 1);
  journal.Add("quests/street_stories/watson/kabuki/sts_wat_kab_02", 3);
  journal.Add("ep1/quests/main_quest/q301_finding_myers", 0);
  CHECK(journal.Quests() == 4);
  // A path under a quest: its type; anything else: none.
  CHECK(journal.QuestTypeOf("quests/minor_quest/mq033_tarot/mq033_tarot/01_talk_to_misty") == 2);
  CHECK(journal.QuestTypeOf("EP1/Quests/Main_Quest/q301_finding_myers") == 0);
  CHECK(journal.QuestTypeOf("points_of_interest/service_points/wat_lch_medicstore_01") == -1);
  CHECK(journal.QuestTypeOf("contacts/victor_vector") == -1);
  // A fact is a story quest's by its first word (a gig's is not).
  CHECK(journal.StoryFact("mq033_vic_talked"));
  CHECK(journal.StoryFact("SQ025_delamain_done"));
  CHECK(journal.StoryFact("q301_done"));
  CHECK_FALSE(journal.StoryFact("sts_wat_kab_02_done"));
  CHECK_FALSE(journal.StoryFact("victor_default_pose_active"));
  CHECK(journal.StoryFact("mq033"));
  CHECK_FALSE(journal.StoryFact(""));
  // A story quest's flag cleared is no write.
  CHECK(journal.StoryFactSet("mq033_vic_dialogue_off", true, 1));
  CHECK(journal.StoryFactSet("mq033_vic_dialogue_off", false, 0));
  CHECK_FALSE(journal.StoryFactSet("mq033_vic_dialogue_off", true, 0));
  // The node classes.
  CHECK(conversations::Writes(Q::Fact, true, false, false));
  CHECK_FALSE(conversations::Writes(Q::Fact, false, false, false));
  CHECK(conversations::Writes(Q::Journal, false, true, true));        // a quest's pin
  CHECK_FALSE(conversations::Writes(Q::Journal, false, false, true)); // a shop's pin
  CHECK(conversations::Writes(Q::Journal, false, false, false));      // a message, a codex entry
  CHECK(conversations::Writes(Q::Call, false, false, false));
  CHECK_FALSE(conversations::Writes(Q::Contact, false, false, false));
  CHECK(conversations::Writes(Q::ItemChange, false, false, false));
  CHECK_FALSE(conversations::Writes(Q::Item, false, false, false));
  CHECK(conversations::Writes(Q::Mappin, false, false, false));
  CHECK(conversations::Writes(Q::Reward, false, false, false));
  CHECK_FALSE(conversations::Writes(Q::Other, true, true, false));
}

namespace {
// tests/data/conversations-2.50.txt (tools/archive/ownership.py fixture):
// each scene as the plugin reads it, and its verdict.
struct GoldenScene {
  std::uint64_t path{};
  conversations::Kind kind{};
  std::vector<conversations::Option> closed;
  std::string name;
  conversations::Graph graph;
};
std::vector<GoldenScene> GoldenScenes(conversations::Journal &journal) {
  std::ifstream in(std::string(TANDEM_TEST_DATA) + "/conversations-2.50.txt");
  std::vector<GoldenScene> out;
  struct Pending {
    std::uint32_t id;
    int code;
    std::string arg;
  };
  std::vector<std::vector<Pending>> quests;
  std::string line;
  while (std::getline(in, line)) {
    std::istringstream row(line);
    std::string tag;
    row >> tag;
    if (tag == "J") {
      int type = 0;
      std::string path;
      row >> type >> path;
      journal.Add(path, type);
    } else if (tag == "S") {
      GoldenScene scene;
      std::string hash, kind, closed;
      row >> hash >> kind >> closed >> scene.name;
      scene.path = std::stoull(hash, nullptr, 16);
      scene.kind = kind == "Quest"   ? conversations::Kind::Quest
                   : kind == "Mixed" ? conversations::Kind::Mixed
                                     : conversations::Kind::Repeatable;
      for (std::istringstream items(closed == "-" ? "" : closed); std::getline(items, tag, ',');) {
        const auto dot = tag.find('.');
        scene.closed.push_back({static_cast<std::uint32_t>(std::stoul(tag.substr(0, dot))),
                                static_cast<std::uint16_t>(std::stoul(tag.substr(dot + 1)))});
      }
      out.push_back(std::move(scene));
      quests.emplace_back();
    } else if (tag == "E") {
      for (std::uint32_t id = 0; row >> id;)
        out.back().graph.entries.push_back(id);
    } else if (tag == "N") {
      conversations::Node node;
      std::string kind;
      row >> node.id >> kind;
      if (kind == "c") {
        node.choice = true;
        row >> node.options;
      } else if (kind == "q") {
        Pending quest{node.id, 0, {}};
        row >> quest.code;
        std::getline(row >> std::ws, quest.arg); // a fact's name may hold spaces
        quests.back().push_back(quest);
      }
      out.back().graph.nodes.push_back(node);
    } else if (tag == "O") {
      std::uint32_t id = 0;
      conversations::Socket socket;
      row >> id >> socket.name >> socket.ordinal;
      for (std::uint32_t to = 0; row >> to;)
        socket.to.push_back(to);
      auto &nodes = out.back().graph.nodes;
      if (const auto it = std::ranges::find(nodes, id, &conversations::Node::id); it != nodes.end())
        it->outputs.push_back(std::move(socket));
    }
  }
  // Each quest node's write, by the journal read whole (as the plugin does).
  for (std::size_t i = 0; i < out.size(); ++i)
    for (const auto &quest : quests[i]) {
      const auto bar = quest.arg.find('|');
      const auto arg = quest.arg.substr(0, bar);
      const auto more = bar == std::string::npos ? std::string() : quest.arg.substr(bar + 1);
      bool story = false, entry = false, pin = false;
      if (quest.code == 1) {
        const auto comma = more.find(',');
        story = journal.StoryFactSet(
            arg, more.substr(0, comma) == "1",
            comma == std::string::npos ? 1 : std::stoi(more.substr(comma + 1)));
      } else if (quest.code == 2) {
        entry = journal.QuestTypeOf(arg) >= 0;
        pin = more == "gameJournalPointOfInterestMappin";
      }
      auto &nodes = out[i].graph.nodes;
      std::ranges::find(nodes, quest.id, &conversations::Node::id)->writes = conversations::Writes(
          static_cast<conversations::QuestNode>(quest.code), story, entry, pin);
    }
  return out;
}
} // namespace

TEST_CASE("conversations: 2.50's side characters, classed from their scenes and the journal") {
  using conversations::Kind;
  conversations::Journal journal;
  const auto scenes = GoldenScenes(journal);
  CHECK(journal.Quests() > 400);
  REQUIRE(scenes.size() == 61);
  int quest = 0, mixed = 0, repeatable = 0;
  for (const auto &scene : scenes) {
    CAPTURE(scene.name);
    const auto verdict = conversations::Classify(scene.graph);
    CHECK(verdict.kind == scene.kind);
    CHECK(verdict.closed == scene.closed);
    quest += verdict.kind == Kind::Quest;
    mixed += verdict.kind == Kind::Mixed;
    repeatable += verdict.kind == Kind::Repeatable;
  }
  // Research story.md §13.249, §13.250: 12 a quest's (Joss's now, Judy's
  // mixed), 8 mixed, 41 repeatable before; the run-time rule's 12
  // differences are listed there.
  CHECK(quest + mixed + repeatable == 61);
  const auto find = [&](std::uint64_t path) {
    return *std::ranges::find(scenes, path, &GoldenScene::path);
  };
  // Viktor's: the chip's talk closed, his shop and small talk run.
  const auto viktor = find(0xdc84f496178163ffull);
  CHECK(viktor.kind == Kind::Mixed);
  CHECK(std::ranges::find(viktor.closed, conversations::Option{9, 0}) != viktor.closed.end());
  CHECK(std::ranges::find(viktor.closed, conversations::Option{840, 0}) != viktor.closed.end());
  // Wilson's (sq_q001_wilson's journal) a quest's; Fingers' shop and the
  // Northside ripperdoc's, Kerry's talk repeatable.
  CHECK(find(0x369c717539b03d4aull).kind == Kind::Quest);
  CHECK(find(0x16164cf8f5b011ccull).kind == Kind::Repeatable);
  CHECK(find(0x89143d0f6340cff8ull).kind == Kind::Repeatable);
  CHECK(find(0x4b45a1b362363bcfull).kind == Kind::Repeatable);
}

TEST_CASE("conversations: which may start") {
  using conversations::Kind;
  // Which may start: a repeatable one; a mixed one once closed here.
  CHECK(conversations::MayRun(Kind::Repeatable, false));
  CHECK(conversations::MayRun(Kind::Mixed, true));
  CHECK_FALSE(conversations::MayRun(Kind::Mixed, false));
  CHECK_FALSE(conversations::MayRun(Kind::Quest, true));
  CHECK(conversations::Name(Kind::Quest) == "a quest's");
}

TEST_CASE("story rules: the journal put back") {
  CHECK(story::SameState(0, 1));
  CHECK(story::SameState(1, 0));
  CHECK(story::SameState(-1, 1));
  CHECK(story::SameState(3, 3));
  CHECK_FALSE(story::SameState(1, 2));
  CHECK_FALSE(story::SameState(2, 1));
  CHECK_FALSE(story::SameState(2, 3));
  // Not in our game, or as it was: nothing.
  CHECK(story::PutBackTo(-1, 2) == -1);
  CHECK(story::PutBackTo(1, 0) == -1);
  CHECK(story::PutBackTo(2, 2) == -1);
  // Undefined before: Inactive.
  CHECK(story::PutBackTo(2, 0) == 1);
  CHECK(story::PutBackTo(1, 3) == 3);
  CHECK(story::PutBackTo(2, 4) == 4);
  // Failed is refused on an Inactive entry: through Active.
  CHECK(story::ThroughActive(4, 1));
  CHECK(story::ThroughActive(4, 0));
  CHECK_FALSE(story::ThroughActive(4, 2));
  CHECK_FALSE(story::ThroughActive(3, 1));
  CHECK(story::AnotherPass(1, 3));
  CHECK_FALSE(story::AnotherPass(1, 4));
  CHECK_FALSE(story::AnotherPass(0, 0));
}

TEST_CASE("story rules: what of the host's story is left over") {
  CHECK(story::LeftOver(false, false, 0, false, 0, false, false, 0) == 0);
  CHECK(story::LeftOver(true, false, 0, false, 0, false, false, 0) == 1);
  CHECK(story::LeftOver(false, true, 0, false, 0, false, false, 0) == 1);
  CHECK(story::LeftOver(false, false, 3, false, 0, false, false, 0) == 1);
  CHECK(story::LeftOver(false, false, 0, true, 0, false, false, 0) == 1);
  CHECK(story::LeftOver(false, false, 0, false, 2, false, false, 0) == 1);
  CHECK(story::LeftOver(false, false, 0, false, 0, true, false, 0) == 16);
  CHECK(story::LeftOver(false, false, 0, false, 0, false, true, 0) == 16);
  CHECK(story::LeftOver(false, false, 0, false, 0, false, false, 1) == 16);
  CHECK(story::LeftOver(true, true, 1, true, 1, true, true, 1) == 17);
}

TEST_CASE("story rules: the reward windows") {
  CHECK(story::Recent(20.0f, 10.0f));
  CHECK_FALSE(story::Recent(20.1f, 10.0f));
  // A clock gone back (a load): not recent.
  CHECK_FALSE(story::Recent(5.0f, 10.0f));
  CHECK(story::Recent(10.0f, 10.0f));
  CHECK(story::OwnRewardKnown(true, false, 7, 15.0f, 10.0f));
  CHECK_FALSE(story::OwnRewardKnown(false, false, 7, 15.0f, 10.0f));
  CHECK_FALSE(story::OwnRewardKnown(true, true, 7, 15.0f, 10.0f));
  CHECK_FALSE(story::OwnRewardKnown(true, false, 0, 15.0f, 10.0f));
  CHECK_FALSE(story::OwnRewardKnown(true, false, 7, 20.1f, 10.0f));
  CHECK(story::OwnRewardKnown(true, false, 7, 20.0f, 10.0f));
}
