// Listen in when near (docs/architecture/scene-replay.md §14): which scenes
// are listened in, what the owner says, who hears it, what a listener does.

#include "ports.hpp"
#include "slowdown.hpp"
#include "tandem/endpoint.hpp"
#include "tandem/listen.hpp"
#include "tandem/pose.hpp"
#include "tandem/story.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <functional>

using namespace std::chrono_literals;
using namespace tandem;

namespace {
using test::NextPort;
using Kind = scene::Cue::Kind;
using listen::Share;

constexpr std::uint64_t kSecond = 1'000'000;
constexpr std::uint64_t kT0 = 7'000 * kSecond; // a host clock
constexpr std::uint64_t kVendor = 0x7e9d0e5ull, kChat = 0xc4a7ull;
constexpr Timing kFast{.timeout = 1000ms, .takeover = 400ms};

bool Pump(std::vector<Endpoint *> endpoints,
          const std::function<bool(std::size_t, const std::vector<SessionEvent> &)> &done,
          std::chrono::milliseconds limit = 3s) {
  const auto deadline = std::chrono::steady_clock::now() + test::Patience(limit);
  bool finished = false;
  while (!finished && std::chrono::steady_clock::now() < deadline)
    for (std::size_t i = 0; i < endpoints.size(); ++i)
      finished = done(i, endpoints[i]->Update(1ms)) || finished;
  return finished;
}

std::size_t Count(const std::vector<listen::Cue> &cues, Kind kind) {
  return static_cast<std::size_t>(
      std::ranges::count_if(cues, [&](const auto &cue) { return cue.cue.kind == kind; }));
}

const listen::Cue *First(const std::vector<listen::Cue> &cues, Kind kind) {
  for (const auto &cue : cues)
    if (cue.cue.kind == kind)
      return &cue;
  return nullptr;
}

// Our V at a vendor's counter: the vendor (npc 7) 1.5 m off, a passer-by
// (npc 9) 50 m away, not of it.
listen::Sample AtVendor(std::uint64_t which = kVendor) {
  return {.scene = which,
          .own = {10.f, 10.f, 5.f},
          .actors = {{.npc = 7, .position = {10.f, 11.5f, 5.f}, .flags = proto::kActorPosed},
                     {.npc = 9, .position = {60.f, 10.f, 5.f}}}};
}

// A listener's game as the plugin drives it: every listen-in message
// through a Board at that endpoint's host clock.
struct Listener {
  listen::Board board;
  std::vector<listen::Cue> cues;
  std::vector<proto::ActorPose> poses;
  std::vector<proto::RigPose> faces;
  std::vector<proto::RigTracks> tracks;
  void Take(Endpoint &endpoint, const std::vector<SessionEvent> &events) {
    for (const auto &event : events) {
      std::vector<listen::Cue> more;
      if (const auto *heard = std::get_if<events::Listened>(&event)) {
        if (const auto *scene = std::get_if<proto::ListenScene>(&heard->message))
          more = board.Note(*scene, endpoint.HostNowUs());
        else if (const auto *line = std::get_if<proto::ListenLine>(&heard->message))
          more = board.Note(*line, endpoint.HostNowUs());
      } else if (const auto *pose = std::get_if<events::HostActorPose>(&event)) {
        poses.push_back(pose->pose);
      } else if (const auto *story = std::get_if<events::Story>(&event)) {
        if (const auto *face = std::get_if<proto::RigPose>(&story->message))
          faces.push_back(*face);
        else if (const auto *said = std::get_if<proto::RigTracks>(&story->message))
          tracks.push_back(*said);
      } else if (std::holds_alternative<events::Ended>(event)) {
        more = board.Reset();
      }
      cues.insert(cues.end(), more.begin(), more.end());
    }
  }
};
} // namespace

TEST_CASE("a street's conversation met in a story scene does not take it over") {
  listen::ClassHold hold;
  CHECK(hold.Of(1, listen::kClassNone, 1.f) == listen::kClassNone);
  CHECK(hold.Of(4, listen::kClassImportant, 2.f) == listen::kClassImportant);
  CHECK(hold.Of(3, listen::kClassNone, 3.f) == listen::kClassNone);
  CHECK(hold.Of(3, listen::kClassMinor, 4.f) == listen::kClassImportant); // driven past
  CHECK(hold.Of(3, listen::kClassRomance, 5.f) == listen::kClassRomance);
  // Let go: the next one is its own, from its start to its end.
  CHECK(hold.Of(1, listen::kClassMinor, 6.f) == listen::kClassMinor);
  CHECK(hold.Of(2, listen::kClassNone, 7.f) == listen::kClassNone);
  CHECK(hold.Of(2, listen::kClassMinor, 8.f) == listen::kClassMinor);
  CHECK(hold.Of(2, listen::kClassNone, 60.f) == listen::kClassNone); // waiting on its choice
  CHECK(hold.Of(2, listen::kClassMinor, 90.f) == listen::kClassMinor);
  // A ride that never said its class, a minute in.
  CHECK(hold.Of(1, listen::kClassNone, 100.f) == listen::kClassNone);
  CHECK(hold.Of(3, listen::kClassNone, 101.f) == listen::kClassNone);
  CHECK(hold.Of(3, listen::kClassMinor, 197.f) == listen::kClassImportant);
  CHECK(hold.Of(3, listen::kClassMinor, 198.f) == listen::kClassImportant);
}

TEST_CASE("which scenes are listened in: minor ones; romance, listed and forced ones private") {
  using listen::ShareOf;
  // A minor conversation holding our V: listened in.
  CHECK(ShareOf(false, 2, listen::kClassMinor, Share::Open) == Share::Listen);
  CHECK(ShareOf(false, 4, listen::kClassMinor, Share::Open) == Share::Listen);
  // Romance, a scene tandem.ini lists, or cmd story private on: never told.
  CHECK(ShareOf(false, 2, listen::kClassRomance, Share::Open) == Share::Private);
  CHECK(ShareOf(false, 2, listen::kClassMarked, Share::Listen) == Share::Private);
  CHECK(ShareOf(true, 0, listen::kClassMinor, Share::Open) == Share::Private);
  // The story's own scenes are the host's stage; free play is nothing.
  CHECK(ShareOf(false, 3, listen::kClassImportant, Share::Listen) == Share::Open);
  CHECK(ShareOf(false, 1, listen::kClassMinor, Share::Open) == Share::Open);
  // A class not known yet keeps what the scene was.
  CHECK(ShareOf(false, 2, listen::kClassNone, Share::Listen) == Share::Listen);
  CHECK(ShareOf(false, 2, listen::kClassNone, Share::Private) == Share::Private);
  CHECK(ShareOf(false, 2, listen::kClassNone, Share::Open) == Share::Open);
  CHECK(ShareOf(false, 1, listen::kClassNone, Share::Listen) == Share::Open);
  // The private rule the story script asks follows: a minor scene is no
  // longer private, romance and listed ones are.
  CHECK_FALSE(story::PrivateScene(false, 2, listen::kClassMinor, false));
  CHECK(story::PrivateScene(false, 2, listen::kClassRomance, false));
  CHECK(story::PrivateScene(false, 2, listen::kClassMarked, false));
}

TEST_CASE("a private actor is named by a word of the scene actor's name, never inside one") {
  // The game's own actor names (2.50's scenes, tools/archive/storyaudit.py).
  CHECK(listen::NamesActor("Judy", "judy"));
  CHECK(listen::NamesActor("Judy_holocall", "judy"));
  CHECK(listen::NamesActor("FPP_Panam", "panam"));
  CHECK(listen::NamesActor("River", "river"));
  CHECK(listen::NamesActor("Prostitute", "prostitute"));
  // mq057_voicelines (driver_01, driver_02) and sts_wat_nid_12_car_segment
  // (driver, max_jones) were a romance's: "driver" holds "river".
  CHECK_FALSE(listen::NamesActor("driver_01", "river"));
  CHECK_FALSE(listen::NamesActor("driver", "river"));
  CHECK_FALSE(listen::NamesActor("car_driver", "river"));
  CHECK_FALSE(listen::NamesActor("max_jones", "river"));
  CHECK_FALSE(listen::NamesActor("", "river"));
  CHECK_FALSE(listen::NamesActor("river", ""));
}

TEST_CASE("a listener hears a line within 40 m of its speaker and reads it within 20 m") {
  CHECK(listen::Hears(3.f).voice);
  CHECK(listen::Hears(3.f).subtitle);
  CHECK(listen::Hears(20.f).subtitle);
  CHECK(listen::Hears(30.f).voice);
  CHECK_FALSE(listen::Hears(30.f).subtitle);
  CHECK_FALSE(listen::Hears(41.f).voice);
  CHECK_FALSE(listen::Hears(-1.f).voice); // its speaker is not here
  CHECK_FALSE(listen::Hears(-1.f).subtitle);
}

TEST_CASE("the owner's stage: begin with its cast, resay, a change, another scene, the end") {
  listen::Stage stage;
  auto said = stage.Update(AtVendor(), kT0);
  REQUIRE(said.size() == 1);
  CHECK(said[0].play == 1);
  CHECK(said[0].scene == kVendor);
  // The vendor only: the passer-by is not of the conversation.
  REQUIRE(said[0].actors.size() == 1);
  CHECK(said[0].actors[0].npc == 7);
  CHECK(said[0].actors[0].flags == proto::kActorPosed);
  CHECK((said[0].flags & proto::kListenStaged) != 0);
  CHECK(said[0].anchor.y == doctest::Approx(10.75f));
  CHECK(said[0].radius == doctest::Approx(0.75f));
  CHECK(proto::Fits(said[0]));
  CHECK(stage.Casts(7));
  CHECK_FALSE(stage.Casts(9));
  // Nothing new: nothing said, until the resay.
  CHECK(stage.Update(AtVendor(), kT0 + kSecond).empty());
  auto again = stage.Update(AtVendor(), kT0 + listen::kResayUs);
  REQUIRE(again.size() == 1);
  CHECK(again[0] == said[0]);
  // A hub holds it: said at once, the same play.
  auto held = AtVendor();
  held.held = true;
  again = stage.Update(held, kT0 + listen::kResayUs + 100'000);
  REQUIRE(again.size() == 1);
  CHECK((again[0].flags & proto::kListenHeld) != 0);
  CHECK(again[0].play == 1);
  // Another scene: the first ends, the second is another play.
  again = stage.Update(AtVendor(kChat), kT0 + 3 * kSecond);
  REQUIRE(again.size() == 2);
  CHECK(again[0].scene == 0);
  CHECK(again[0].play == 1);
  CHECK(again[1].scene == kChat);
  CHECK(again[1].play == 2);
  // Over.
  again = stage.Update({}, kT0 + 4 * kSecond);
  REQUIRE(again.size() == 1);
  CHECK(again[0].scene == 0);
  CHECK(again[0].play == 2);
  CHECK(proto::Fits(again[0]));
  CHECK_FALSE(stage.On());
  CHECK(stage.Update({}, kT0 + 5 * kSecond).empty());
}

TEST_CASE("the owner's stage: a sample with no name goes on with the play's; one with none named") {
  // A conversation waiting on its hub runs no node: its name is gone 3 s on
  // (scene::kUnnamedScene), and it is still the same play.
  listen::Stage stage;
  REQUIRE(stage.Update(AtVendor(), kT0).size() == 1);
  auto unnamed = AtVendor(scene::kUnnamedScene);
  auto said = stage.Update(unnamed, kT0 + kSecond);
  CHECK(said.empty());
  CHECK(stage.Play() == 1);
  CHECK(stage.State().scene == kVendor);
  CHECK(stage.Update(AtVendor(), kT0 + kSecond + kSecond / 2).empty());
  // Another name is another conversation.
  said = stage.Update(AtVendor(kChat), kT0 + 3 * kSecond);
  REQUIRE(said.size() == 2);
  CHECK(said[0].scene == 0);
  CHECK(said[1].play == 2);
  // A play begun with no name takes the first one seen, the same play.
  listen::Stage first;
  REQUIRE(first.Update(unnamed, kT0).size() == 1);
  said = first.Update(AtVendor(), kT0 + kSecond);
  REQUIRE(said.size() == 1);
  CHECK(said[0].play == 1);
  CHECK(said[0].scene == kVendor);
}

TEST_CASE("the owner's lines: its V's and its actors', with the subtitle; a hide is a cut") {
  listen::Stage stage;
  // No scene: no line.
  CHECK_FALSE(stage.Line(501, 7, proto::kNoPlayer, 3.f, 1, "Vendor", "Hi", kT0));
  stage.Update(AtVendor(), kT0);
  const auto vendor = stage.Line(501, 7, proto::kNoPlayer, 3.f, 1, "Vendor", "What'll it be?", kT0);
  REQUIRE(vendor);
  CHECK(vendor->play == 1);
  CHECK(vendor->speaker == 7);
  CHECK(vendor->speakerPlayer == proto::kNoPlayer);
  CHECK(vendor->text == "What'll it be?");
  CHECK(vendor->startUs == kT0);
  CHECK(proto::Fits(*vendor));
  const auto ours = stage.Line(502, 0, 2, 2.f, 1, "V", "A beer.", kT0 + kSecond);
  REQUIRE(ours);
  CHECK(ours->speakerPlayer == 2);
  // Someone not of the conversation: not its line.
  CHECK_FALSE(stage.Line(503, 9, proto::kNoPlayer, 2.f, 1, "Passer-by", "Hey", kT0));
  CHECK_FALSE(stage.Line(503, 0, proto::kNoPlayer, 2.f, 1, "", "Hey", kT0));
  // Hidden early: cut (its text not sent again); at its end: just over.
  const auto cut = stage.Hide(501, kT0 + kSecond);
  REQUIRE(cut);
  CHECK(cut->flags == proto::kVoiceStop);
  CHECK(cut->text.empty());
  CHECK(proto::Fits(*cut));
  CHECK_FALSE(stage.Hide(502, kT0 + 3 * kSecond));
  CHECK_FALSE(stage.Hide(999, kT0));
  // A text longer than the wire allows is cut whole characters at a time.
  std::string longText(proto::kMaxListenText - 1, 'a');
  longText += "\xc3\xa9\xc3\xa9"; // é é: the first one straddles the limit
  const auto cutText = stage.Line(504, 7, proto::kNoPlayer, 2.f, 1, "Vendor", longText, kT0);
  REQUIRE(cutText);
  CHECK(cutText->text.size() == proto::kMaxListenText - 1);
  CHECK(proto::Fits(*cutText));
}

TEST_CASE("an NPC in a scene near our V that speaks joins the cast, said before its line") {
  listen::Stage stage;
  // Misty's dialogue: our V by her shop, Misty 20 m off at her door (npc 4,
  // beyond the 12 m of an actor), a clinic's doctor in his own scene 3 m off
  // (npc 11, cast by distance), a shopper in a scene 45 m off (npc 5).
  listen::Sample sample{.scene = kChat,
                        .own = {0.f, 0.f, 0.f},
                        .actors = {{.npc = 11, .position = {3.f, 0.f, 0.f}},
                                   {.npc = 4, .position = {0.f, 20.f, 0.f}},
                                   {.npc = 5, .position = {45.f, 0.f, 0.f}}}};
  auto said = stage.Update(sample, kT0);
  REQUIRE(said.size() == 1);
  REQUIRE(said[0].actors.size() == 1);
  CHECK(said[0].actors[0].npc == 11);
  CHECK_FALSE(stage.TakeRecast());
  // Misty speaks: she joins the cast; the scene goes again before her line.
  const auto line = stage.Line(601, 4, proto::kNoPlayer, 2.f, 1, "Misty", "Hey, V.", kT0 + 10);
  REQUIRE(line);
  CHECK(line->speaker == 4);
  CHECK(stage.Casts(4));
  const auto recast = stage.TakeRecast();
  REQUIRE(recast);
  CHECK(recast->play == 1);
  CHECK(recast->actors.size() == 2);
  CHECK(recast->radius <= proto::kMaxListenRadius);
  CHECK(proto::Fits(*recast));
  CHECK_FALSE(stage.TakeRecast()); // once
  // Her next line: no recast. Too far to be of it: no line, no recast.
  CHECK(stage.Line(602, 4, proto::kNoPlayer, 2.f, 1, "Misty", "Come in.", kT0 + 20));
  CHECK_FALSE(stage.TakeRecast());
  CHECK_FALSE(stage.Line(603, 5, proto::kNoPlayer, 2.f, 1, "Shopper", "Hm.", kT0 + 30));
  CHECK_FALSE(stage.TakeRecast());
  // An NPC of no sample (not in a scene): not of it.
  CHECK_FALSE(stage.Line(604, 8, proto::kNoPlayer, 2.f, 1, "Someone", "Hi.", kT0 + 40));
  // The next samples keep her while she stays within reach of a speaker.
  CHECK(stage.Update(sample, kT0 + kSecond).empty());
  CHECK(stage.Casts(4));
  sample.actors[1].position = {0.f, 50.f, 0.f};
  said = stage.Update(sample, kT0 + 2 * kSecond);
  REQUIRE(said.size() == 1);
  CHECK_FALSE(stage.Casts(4));
  // Another play forgets who spoke.
  sample.actors[1].position = {0.f, 20.f, 0.f};
  stage.Update({}, kT0 + 3 * kSecond);
  stage.Update(sample, kT0 + 4 * kSecond);
  CHECK(stage.Play() == 2);
  CHECK_FALSE(stage.Casts(4));
}

TEST_CASE("the owner samples its conversation four times a second, at once when it turns on") {
  CHECK(listen::kSampleEvery == 0.25f);
  CHECK_FALSE(listen::SampleDue(10.1f, 10.0f, false, false));
  CHECK(listen::SampleDue(10.25f, 10.0f, false, false));
  CHECK(listen::SampleDue(10.1f, 10.0f, true, false));
  CHECK(listen::SampleDue(10.1f, 10.0f, false, true));
  CHECK_FALSE(listen::SampleDue(10.1f, 10.0f, true, true));
}

TEST_CASE("only the conversation's lines go the listen way; another NPC's keeps its sharing") {
  listen::Stage stage;
  // No scene: nobody's line is the conversation's.
  CHECK_FALSE(stage.Takes(0, 2, false, -1.f));
  CHECK_FALSE(stage.Takes(7, proto::kNoPlayer, true, 1.f));
  // Our V at Misty's: Misty (npc 4) 20 m off at her door, a passer-by in a
  // scene 45 m off (npc 5), the vendor at the counter (npc 7, cast).
  listen::Sample sample{.scene = kChat,
                        .own = {0.f, 0.f, 0.f},
                        .actors = {{.npc = 7, .position = {1.5f, 0.f, 0.f}},
                                   {.npc = 4, .position = {0.f, 20.f, 0.f}},
                                   {.npc = 5, .position = {45.f, 0.f, 0.f}}}};
  stage.Update(sample, kT0);
  REQUIRE(stage.Casts(7));
  CHECK(stage.Takes(0, 2, false, -1.f)); // our V
  CHECK(stage.Takes(7, proto::kNoPlayer, false, -1.f));
  // Misty would join the cast by speaking: hers, and asking casts nobody.
  CHECK(stage.Takes(4, proto::kNoPlayer, false, -1.f));
  CHECK_FALSE(stage.Casts(4));
  CHECK_FALSE(stage.TakeRecast());
  // The passer-by beyond 40 m, a barking NPC in no scene: not of it.
  CHECK_FALSE(stage.Takes(5, proto::kNoPlayer, false, -1.f));
  CHECK_FALSE(stage.Takes(8, proto::kNoPlayer, false, -1.f));
  // An NPC we do not share: the conversation's when a scene holds it near.
  CHECK(stage.Takes(0, proto::kNoPlayer, true, 3.f));
  CHECK_FALSE(stage.Takes(0, proto::kNoPlayer, true, 45.f));
  CHECK_FALSE(stage.Takes(0, proto::kNoPlayer, false, 3.f));
  CHECK_FALSE(stage.Takes(0, proto::kNoPlayer, true, -1.f));
  // As Line says: what Takes takes, Line says.
  CHECK(stage.Line(701, 4, proto::kNoPlayer, 2.f, 1, "Misty", "Hey, V.", kT0 + 10));
  CHECK_FALSE(stage.Line(702, 8, proto::kNoPlayer, 2.f, 4, "Ganger", "Move it.", kT0 + 20));
}

TEST_CASE("the owner's pick: a silent one said as its V's line, a spoken one as that line only") {
  listen::Stage stage;
  // No scene: no pick.
  CHECK_FALSE(stage.Pick(3, 1, "[Leave]", "Nova", 2, kT0));
  stage.Update(AtVendor(), kT0);
  // Silent: nothing until the wait is over, then the option's text as our V's.
  REQUIRE(stage.Pick(3, 1, "[Take the money]", "Nova", 2, kT0));
  CHECK_FALSE(stage.Due(kT0 + listen::kPickWaitUs - 1));
  const auto silent = stage.Due(kT0 + listen::kPickWaitUs);
  REQUIRE(silent);
  CHECK(silent->flags == proto::kListenPicked);
  CHECK(silent->text == "[Take the money]");
  CHECK(silent->speakerName == "Nova");
  CHECK(silent->speakerPlayer == 2);
  CHECK(silent->speaker == 0);
  CHECK(silent->line == listen::PickLine(1, 3, 1));
  CHECK((silent->line >> 63) == 1); // never a string id
  CHECK(silent->duration >= 2.f);
  CHECK(proto::Fits(*silent));
  CHECK_FALSE(stage.Due(kT0 + 2 * listen::kPickWaitUs)); // said once
  CHECK_FALSE(stage.TakePickSpoken());
  // Spoken: our V's line comes in the wait; the pick is that line, not said.
  REQUIRE(stage.Pick(3, 0, "Tell me about the job.", "Nova", 2, kT0 + 5 * kSecond));
  REQUIRE(stage.Line(601, 0, 2, 2.f, 1, "V", "So, the job?", kT0 + 5 * kSecond + 300'000));
  CHECK(stage.TakePickSpoken());
  CHECK_FALSE(stage.Due(kT0 + 8 * kSecond));
  // An NPC's line in the wait is not our V's: the pick stays silent.
  REQUIRE(stage.Pick(4, 2, "[Attack]", "Nova", 2, kT0 + 10 * kSecond));
  REQUIRE(stage.Line(602, 7, proto::kNoPlayer, 2.f, 1, "Vendor", "Whoa!", kT0 + 10 * kSecond));
  CHECK(stage.Due(kT0 + 12 * kSecond));
  // A pick waiting when its scene ends is nobody's.
  REQUIRE(stage.Pick(4, 0, "[Leave]", "Nova", 2, kT0 + 13 * kSecond));
  stage.Update({}, kT0 + 13 * kSecond + 100'000);
  CHECK_FALSE(stage.Due(kT0 + 16 * kSecond));
  // A pick names its owner's V; with an NPC, or nobody, it does not fit.
  auto bad = *silent;
  bad.speakerPlayer = proto::kNoPlayer;
  CHECK_FALSE(proto::Fits(bad));
  bad.speaker = 7;
  CHECK_FALSE(proto::Fits(bad));
}

TEST_CASE("a listener reads the owner's silent pick once, as its V's line, never voiced") {
  constexpr proto::PlayerId kOwner = 2;
  listen::Stage stage;
  listen::Board board;
  auto scene = stage.Update(AtVendor(), kT0)[0];
  scene.player = kOwner;
  board.Note(scene, kT0);
  stage.Pick(3, 1, "[Leave]", "Rook", kOwner, kT0);
  auto pick = *stage.Due(kT0 + listen::kPickWaitUs);
  pick.player = kOwner;
  auto cues = board.Note(pick, kT0 + listen::kPickWaitUs);
  REQUIRE(cues.size() == 1);
  CHECK(cues[0].picked);
  CHECK(cues[0].cue.kind == Kind::Voice);
  CHECK(cues[0].text == "[Leave]");
  CHECK(cues[0].speakerName == "Rook");
  CHECK(cues[0].cue.line.speakerPlayer == kOwner);
  CHECK(board.Speaking() == 0);                               // no voice
  CHECK(board.Note(pick, kT0 + listen::kPickWaitUs).empty()); // once
  // Of another play: nothing.
  auto old = pick;
  old.play = 9;
  old.line = listen::PickLine(9, 3, 1);
  CHECK(board.Note(old, kT0 + listen::kPickWaitUs).empty());
}

TEST_CASE("the audience: linked games within reach of the scene, kept until beyond the edge") {
  constexpr proto::PlayerId kHost = 1, kOwner = 2, kNear = 3, kFar = 4;
  std::map<proto::PlayerId, proto::Vec3> at{{kHost, {100.f, 10.f, 5.f}},
                                            {kOwner, {10.f, 10.f, 5.f}},
                                            {kNear, {20.f, 10.f, 5.f}},
                                            {kFar, {300.f, 10.f, 5.f}}};
  std::set<proto::PlayerId> unlinked;
  listen::Where where{
      .players = {kHost, kOwner, kNear, kFar},
      .position = [&](proto::PlayerId p) -> std::optional<proto::Vec3> { return at.at(p); },
      .linked = [&](proto::PlayerId viewer,
                    proto::PlayerId) { return !unlinked.contains(viewer); }};
  listen::Audience audience;
  listen::Stage stage;
  auto scene = stage.Update(AtVendor(), kT0)[0];
  scene.player = kOwner;
  auto sent = audience.Said(scene, where);
  // The near one only; never the owner itself; nobody far.
  REQUIRE(sent.size() == 1);
  CHECK(sent[0].to == kNear);
  CHECK(sent[0].scene.scene == kVendor);
  CHECK(audience.Of(kOwner) == std::set<proto::PlayerId>{kNear});
  CHECK(audience.Casts(kOwner, 7));
  // The host walks up to 45 m: not yet (40 m to come in)...
  at[kHost] = {55.f, 10.f, 5.f};
  CHECK(audience.Moved(where).empty());
  // ...at 30 m it is told; walking back to 45 m it still hears (50 to leave).
  at[kHost] = {40.f, 10.f, 5.f};
  sent = audience.Moved(where);
  REQUIRE(sent.size() == 1);
  CHECK(sent[0].to == kHost);
  CHECK(sent[0].scene.scene == kVendor);
  at[kHost] = {55.f, 10.f, 5.f};
  CHECK(audience.Moved(where).empty());
  // Beyond 50 m: its end, of that play.
  at[kHost] = {80.f, 10.f, 5.f};
  sent = audience.Moved(where);
  REQUIRE(sent.size() == 1);
  CHECK(sent[0].to == kHost);
  CHECK(sent[0].scene.scene == 0);
  CHECK(sent[0].scene.play == 1);
  // A game not linked with the owner (another world, regions) hears nothing.
  unlinked.insert(kNear);
  sent = audience.Moved(where);
  REQUIRE(sent.size() == 1);
  CHECK(sent[0].to == kNear);
  CHECK(sent[0].scene.scene == 0);
  unlinked.clear();
  CHECK(audience.Moved(where).size() == 1); // back in
  // Another play: the first ends for its listeners before the second goes.
  auto next = stage.Update(AtVendor(kChat), kT0 + kSecond);
  REQUIRE(next.size() == 2);
  next[1].player = kOwner;
  sent = audience.Said(next[1], where);
  REQUIRE(sent.size() == 2);
  CHECK(sent[0].scene.scene == 0);
  CHECK(sent[0].scene.play == 1);
  CHECK(sent[1].scene.play == 2);
  // The owner leaves: its scene ends for everyone who heard it.
  sent = audience.Forget(kOwner);
  REQUIRE(sent.size() == 1);
  CHECK(sent[0].to == kNear);
  CHECK(sent[0].scene.scene == 0);
  CHECK(audience.Of(kOwner).empty());
  CHECK_FALSE(audience.SceneOf(kOwner));
}

TEST_CASE("a listener's board: the scene, its actors, a line with its subtitle, the end") {
  constexpr proto::PlayerId kOwner = 2, kOther = 3;
  listen::Stage stage;
  listen::Board board;
  auto scene = stage.Update(AtVendor(), kT0)[0];
  scene.player = kOwner;
  auto cues = board.Note(scene, kT0);
  CHECK(Count(cues, Kind::Begin) == 1);
  REQUIRE(Count(cues, Kind::Actor) == 1);
  CHECK(First(cues, Kind::Actor)->owner == kOwner);
  CHECK(First(cues, Kind::Actor)->cue.actor.npc == 7);
  CHECK(board.Casts(kOwner, 7));
  CHECK_FALSE(board.Casts(kOther, 7));
  // Said again: nothing new.
  CHECK(board.Note(scene, kT0 + 2 * kSecond).empty());
  // A line, a second late: voiced from where it is, with its text.
  auto line = *stage.Line(501, 7, proto::kNoPlayer, 4.f, 1, "Vendor", "What'll it be?", kT0);
  line.player = kOwner;
  cues = board.Note(line, kT0 + kSecond);
  const auto *voice = First(cues, Kind::Voice);
  REQUIRE(voice);
  CHECK(voice->owner == kOwner);
  CHECK(voice->text == "What'll it be?");
  CHECK(voice->speakerName == "Vendor");
  CHECK(voice->type == 1);
  CHECK(voice->cue.seconds == doctest::Approx(1.f));
  CHECK(board.Speaking() == 1);
  // Repeated: not again. Of another owner's scene, unheard: nothing.
  CHECK(board.Note(line, kT0 + kSecond).empty());
  auto stray = line;
  stray.player = kOther;
  CHECK(board.Note(stray, kT0 + kSecond).empty());
  // Too late to play: nothing.
  auto late = *stage.Line(505, 7, proto::kNoPlayer, 1.f, 1, "Vendor", "Bye", kT0);
  late.player = kOwner;
  CHECK(board.Note(late, kT0 + 2 * kSecond).empty());
  // A second owner's scene beside it: its own cues, the first untouched.
  auto chat = scene;
  chat.player = kOther;
  chat.scene = kChat;
  chat.actors = {{.npc = 12}};
  cues = board.Note(chat, kT0 + kSecond);
  CHECK(Count(cues, Kind::Begin) == 1);
  CHECK(Count(cues, Kind::End) == 0);
  CHECK(board.Scenes() == 2);
  // The first is over: its voice stops, its actor is released.
  cues = board.Note(proto::ListenScene{.player = kOwner, .play = 1}, kT0 + 2 * kSecond);
  CHECK(Count(cues, Kind::VoiceStop) == 1);
  CHECK(Count(cues, Kind::ActorGone) == 1);
  CHECK(Count(cues, Kind::End) == 1);
  CHECK(std::ranges::all_of(cues, [](const auto &cue) { return cue.owner == kOwner; }));
  CHECK(board.Scenes() == 1);
  // The other owner leaves the session.
  cues = board.Leave(kOther);
  CHECK(Count(cues, Kind::End) == 1);
  CHECK(board.Scenes() == 0);
}

TEST_CASE("the listen-in messages survive the wire and refuse what no scene says") {
  const proto::ListenScene scene{.player = 2,
                                 .play = 3,
                                 .scene = kVendor,
                                 .flags = proto::kListenStaged,
                                 .anchor = {1.f, 2.f, 3.f},
                                 .radius = 2.5f,
                                 .actors = {{.npc = 7, .flags = proto::kActorPosed}}};
  const auto decoded = proto::Decode(proto::Encode(scene));
  REQUIRE(decoded);
  CHECK(std::get<proto::ListenScene>(*decoded) == scene);
  CHECK(proto::ChannelOf(scene) == proto::Channel::Event);
  auto bad = scene;
  bad.play = 0;
  CHECK_FALSE(proto::Decode(proto::Encode(bad)));
  bad = scene;
  bad.flags = 0x80;
  CHECK_FALSE(proto::Decode(proto::Encode(bad)));
  bad = scene;
  bad.radius = proto::kMaxListenRadius + 1.f;
  CHECK_FALSE(proto::Decode(proto::Encode(bad)));
  bad = scene;
  bad.actors.assign(proto::kMaxListenActors + 1, {.npc = 7});
  CHECK_FALSE(proto::Decode(proto::Encode(bad)));
  bad = scene;
  bad.actors = {{.npc = 0}};
  CHECK_FALSE(proto::Decode(proto::Encode(bad)));
}

TEST_CASE("listening in through the endpoints: a guest's vendor, the near ones hear it, the far "
          "one nothing") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kFast);
  REQUIRE_MESSAGE(host, error);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error, kFast);
  auto b = Endpoint::Join({"b"}, "127.0.0.1", port, error, kFast);
  REQUIRE((a && b));
  const std::vector<Endpoint *> all{host.get(), a.get(), b.get()};
  REQUIRE(Pump(all, [&](std::size_t, const auto &) {
    return a->IsJoined() && b->IsJoined() && host->Players().size() == 3;
  }));
  // a talks to the host's vendor; the host stands 5 m off; b is 1 km away.
  host->SendLocalState({.position = {15.f, 10.f, 5.f}});
  a->SendLocalState({.position = {10.f, 10.f, 5.f}});
  b->SendLocalState({.position = {1000.f, 10.f, 5.f}});
  REQUIRE(Pump(all, [&](std::size_t, const auto &) { return host->LinkedWith(a->You()); }));
  host->SendNpcSpawn({.npc = 7, .record = 1});
  REQUIRE(Pump(all, [&](std::size_t, const auto &) { return a->SharedNpcs().size() == 1; }));

  // a's game: the vendor's scene, a line of the vendor's, one of a's V.
  listen::Stage stage;
  for (const auto &scene : stage.Update(AtVendor(), a->HostNowUs()))
    a->SendListen(scene);
  a->SendListen(
      *stage.Line(501, 7, proto::kNoPlayer, 30.f, 1, "Vendor", "What'll it be?", a->HostNowUs()));
  a->SendListen(*stage.Line(502, 0, a->You(), 30.f, 1, "V", "A beer.", a->HostNowUs()));
  // A line a's scene does not have, and one in another player's name: dropped.
  a->SendListen(proto::ListenLine{.play = 1, .line = 600, .speaker = 9});
  a->SendListen(proto::ListenLine{.play = 1, .line = 601, .speakerPlayer = host->You()});

  Listener atHost, atA, atB;
  const auto listen = [&](std::size_t i, const auto &events) {
    if (i == 0)
      atHost.Take(*host, events);
    if (i == 1)
      atA.Take(*a, events);
    if (i == 2)
      atB.Take(*b, events);
    return Count(atHost.cues, Kind::Voice) >= 2;
  };
  REQUIRE(Pump(all, listen));
  CHECK(Count(atHost.cues, Kind::Begin) == 1);
  REQUIRE(Count(atHost.cues, Kind::Actor) == 1);
  CHECK(First(atHost.cues, Kind::Actor)->owner == a->You());
  CHECK(First(atHost.cues, Kind::Actor)->cue.actor.npc == 7);
  CHECK(First(atHost.cues, Kind::Voice)->text == "What'll it be?");
  CHECK(std::ranges::none_of(atHost.cues, [](const auto &cue) {
    return cue.cue.kind == Kind::Voice && cue.cue.line.line >= 600;
  }));
  CHECK(host->ListenAudience().Of(a->You()) == std::set<proto::PlayerId>{host->You()});
  // The owner hears nothing of its own; the far one nothing at all.
  CHECK(atA.cues.empty());
  CHECK(atB.cues.empty());

  // The vendor's body, as a's scene poses it: to the host, never to b.
  proto::ActorPose pose{.npc = 7};
  pose.hips = {0, 0, 8192};
  a->SendActorPose(pose);
  REQUIRE(Pump(all, [&](std::size_t i, const auto &events) {
    listen(i, events);
    return !atHost.poses.empty();
  }));
  CHECK(atHost.poses[0].npc == 7);
  CHECK(atHost.poses[0].timeUs != 0);
  CHECK(atB.poses.empty());

  // Its face and the face's float tracks, as a's game reads them: to the
  // host as its story stage's faces come, never to b.
  const std::vector<rig::Bone> rest(4, rig::Bone{.rotation = {0.f, 0.f, 0.f, 1.f}});
  auto face = rest;
  face[0].rotation = {0.1f, 0.f, 0.f, 0.995f};
  const std::vector<float> still(4, 0.f), moved{0.5f, 0.f, 0.f, 0.25f};
  REQUIRE(Pump(all, [&](std::size_t i, const auto &events) {
    listen(i, events);
    if (i == 1) {
      a->SendRigPose(7, proto::kRigFace, 0x77, rest, face);
      a->SendRigTracks(7, proto::kRigFace, 0x78, still, moved);
    }
    return !atHost.faces.empty() && !atHost.tracks.empty();
  }));
  CHECK(atHost.faces[0].npc == 7);
  CHECK(atHost.faces[0].part == proto::kRigFace);
  CHECK(atHost.faces[0].rig == 0x77);
  CHECK(atHost.tracks[0].npc == 7);
  CHECK(atB.faces.empty());
  CHECK(atA.faces.empty());

  // b comes near: it hears the scene (said again to it), its own copy of the
  // vendor first.
  b->SendLocalState({.position = {12.f, 12.f, 5.f}});
  REQUIRE(Pump(
      all,
      [&](std::size_t i, const auto &events) {
        listen(i, events);
        return Count(atB.cues, Kind::Begin) == 1;
      },
      6s));
  // Told a cast without the vendor (b showed none of it yet), b gets no
  // body of it, though it shows it now: the referee's listen.not-cast
  // (sim-fuzz, 2026-11-29). A second on, its body still names nobody to b.
  if (Count(atB.cues, Kind::Actor) == 0) {
    REQUIRE(Pump(all, [&](std::size_t, const auto &) { return b->SharedNpcs().contains(7); }));
    a->SendActorPose(pose);
    Pump(
        all,
        [&](std::size_t i, const auto &events) {
          listen(i, events);
          return false;
        },
        1200ms);
    CHECK(Count(atB.cues, Kind::Actor) == 0);
  }
  REQUIRE(Pump(
      all,
      [&](std::size_t i, const auto &events) {
        listen(i, events);
        // a's game says its scene again every two seconds: a cast b was not
        // told of yet comes with the next.
        if (i == 1)
          for (const auto &scene : stage.Update(AtVendor(), a->HostNowUs()))
            a->SendListen(scene);
        return Count(atB.cues, Kind::Actor) == 1;
      },
      6s));
  CHECK(Count(atB.cues, Kind::Begin) == 1);

  // The end: for both listeners; their actors released.
  for (const auto &scene : stage.Update({}, a->HostNowUs()))
    a->SendListen(scene);
  REQUIRE(Pump(all, [&](std::size_t i, const auto &events) {
    listen(i, events);
    return Count(atHost.cues, Kind::End) == 1 && Count(atB.cues, Kind::End) == 1;
  }));
  CHECK(Count(atHost.cues, Kind::ActorGone) == 1);
  CHECK(host->ListenAudience().Of(a->You()).empty());
}

TEST_CASE("listening in on the host's own conversation; a guest that walks off hears its end") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kFast);
  REQUIRE_MESSAGE(host, error);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error, kFast);
  REQUIRE(a);
  const std::vector<Endpoint *> all{host.get(), a.get()};
  REQUIRE(Pump(all, [&](std::size_t, const auto &) {
    return a->IsJoined() && host->Players().size() == 2;
  }));
  host->SendLocalState({.position = {10.f, 10.f, 5.f}});
  a->SendLocalState({.position = {14.f, 10.f, 5.f}});
  REQUIRE(Pump(all, [&](std::size_t, const auto &) { return host->LinkedWith(a->You()); }));
  host->SendNpcSpawn({.npc = 7, .record = 1});
  REQUIRE(Pump(all, [&](std::size_t, const auto &) { return a->SharedNpcs().size() == 1; }));

  listen::Stage stage;
  for (const auto &scene : stage.Update(AtVendor(), host->HostNowUs()))
    host->SendListen(scene);
  host->SendListen(*stage.Line(501, 0, host->You(), 30.f, 1, "V", "Hey.", host->HostNowUs()));
  // A silent pick of ours: read on a's game as our V's line.
  stage.Pick(3, 1, "[Leave]", "Nova", host->You(), host->HostNowUs() - listen::kPickWaitUs);
  host->SendListen(*stage.Due(host->HostNowUs()));
  Listener atA;
  REQUIRE(Pump(all, [&](std::size_t i, const auto &events) {
    if (i == 1)
      atA.Take(*a, events);
    return Count(atA.cues, Kind::Voice) == 2;
  }));
  REQUIRE(std::ranges::count_if(atA.cues, [](const auto &cue) { return cue.picked; }) == 1);
  CHECK(std::ranges::find_if(atA.cues, [](const auto &cue) { return cue.picked; })->text ==
        "[Leave]");
  CHECK(First(atA.cues, Kind::Voice)->cue.line.speakerPlayer == host->You());
  CHECK(First(atA.cues, Kind::Voice)->owner == host->You());
  // a walks 200 m away: the scene ends for it, though it goes on.
  a->SendLocalState({.position = {210.f, 10.f, 5.f}});
  REQUIRE(Pump(all, [&](std::size_t i, const auto &events) {
    if (i == 1)
      atA.Take(*a, events);
    return Count(atA.cues, Kind::End) == 1;
  }));
  CHECK(stage.On());
  CHECK(a->ListenHeard().empty());
  // The host's line now goes nowhere.
  host->SendListen(
      *stage.Line(502, 7, proto::kNoPlayer, 30.f, 1, "Vendor", "Bye.", host->HostNowUs()));
  Pump(
      all,
      [&](std::size_t i, const auto &events) {
        if (i == 1)
          atA.Take(*a, events);
        return false;
      },
      300ms);
  CHECK(Count(atA.cues, Kind::Voice) == 2);
}

TEST_CASE("a listener's game back from a crash under its id is told the scene again") {
  // sim-fuzz, parties: the host kept a chaos guest back from a crash among
  // a scene's listeners, so its new game heard the lines and never the scene
  // (listen.no-scene).
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kFast);
  REQUIRE_MESSAGE(host, error);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error, kFast);
  REQUIRE(a);
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t, const auto &) {
    return a->IsJoined() && host->Players().size() == 2;
  }));
  const auto id = a->You();
  host->SendLocalState({.position = {10.f, 10.f, 5.f}});
  a->SendLocalState({.position = {14.f, 10.f, 5.f}});
  REQUIRE(
      Pump({host.get(), a.get()}, [&](std::size_t, const auto &) { return host->LinkedWith(id); }));
  host->SendNpcSpawn({.npc = 7, .record = 1});
  REQUIRE(Pump({host.get(), a.get()},
               [&](std::size_t, const auto &) { return a->SharedNpcs().size() == 1; }));
  listen::Stage stage;
  for (const auto &scene : stage.Update(AtVendor(), host->HostNowUs()))
    host->SendListen(scene);
  REQUIRE(Pump({host.get(), a.get()},
               [&](std::size_t, const auto &) { return !a->ListenHeard().empty(); }));

  // a's game crashes and comes back under its id: a fresh game.
  a.reset();
  Pump({host.get()}, [](std::size_t, const auto &) { return false; }, kFast.takeover + 100ms);
  auto back = Endpoint::Join({"a"}, "127.0.0.1", port, error, kFast);
  REQUIRE(back);
  bool returned = false;
  REQUIRE(Pump({host.get(), back.get()}, [&](std::size_t i, const auto &events) {
    for (const auto &event : events)
      returned |= i == 0 && std::holds_alternative<events::PlayerReturned>(event);
    return back->IsJoined() && returned;
  }));
  REQUIRE(back->You() == id);
  back->SendLocalState({.position = {14.f, 10.f, 5.f}});
  Listener atBack;
  REQUIRE(Pump({host.get(), back.get()}, [&](std::size_t i, const auto &events) {
    if (i == 1)
      atBack.Take(*back, events);
    return !back->ListenHeard().empty();
  }));
  // ...and then its lines.
  host->SendListen(*stage.Line(501, 0, host->You(), 30.f, 1, "V", "Hey.", host->HostNowUs()));
  REQUIRE(Pump({host.get(), back.get()}, [&](std::size_t i, const auto &events) {
    if (i == 1)
      atBack.Take(*back, events);
    return Count(atBack.cues, Kind::Voice) == 1;
  }));
}

TEST_CASE("the scene an owner is listened in on: its path hash, while it plays") {
  listen::Board board;
  CHECK(board.SceneOf(2) == 0);
  board.Note(proto::ListenScene{.player = 2, .play = 1, .scene = 0xABCDEFull}, kT0);
  CHECK(board.SceneOf(2) == 0xABCDEFull);
  CHECK(board.SceneOf(3) == 0);
  board.Note(proto::ListenScene{.player = 2, .play = 1, .scene = 0}, kT0 + kSecond);
  CHECK(board.SceneOf(2) == 0);
}
