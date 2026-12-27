// Startup checks, what two installations differ in, and what both players
// read when their versions do not match.

#include "ports.hpp"
#include "slowdown.hpp"
#include "tandem/compat.hpp"
#include "tandem/endpoint.hpp"
#include "tandem/names.hpp"

#include <doctest/doctest.h>

#include <filesystem>
#include <format>
#include <fstream>

#include <unistd.h>

using namespace std::chrono_literals;
using namespace tandem;

namespace {
// A folder of its own under the system's temporary one, gone with the test.
struct Scratch {
  std::filesystem::path root;
  explicit Scratch(const char *name) {
    root = std::filesystem::temp_directory_path() / std::format("tandem-{}-{}", name, getpid());
    std::filesystem::remove_all(root);
    std::filesystem::create_directories(root);
  }
  ~Scratch() { std::filesystem::remove_all(root); }
  void Put(const std::string &file, std::string_view text) const {
    const auto path = root / file;
    std::filesystem::create_directories(path.parent_path());
    std::ofstream(path, std::ios::binary) << text;
  }
};

compat::Facts Good() {
  compat::Facts facts{.game = compat::kGame};
  for (const auto &need : compat::kRequirements)
    facts.mods.push_back({std::string(need.name), true, need.minimum});
  return facts;
}

bool Mentions(const std::vector<std::string> &lines, std::string_view word) {
  for (const auto &line : lines)
    if (line.find(word) != std::string::npos)
      return true;
  return false;
}
} // namespace

TEST_CASE("versions are read with or without a v, in two to four parts") {
  CHECK(compat::ParseVersion("1.21.2") == compat::Version{1, 21, 2, 0});
  CHECK(compat::ParseVersion("v1.12") == compat::Version{1, 12, 0, 0});
  CHECK(compat::ParseVersion("3.0.88.65183") == compat::kGame);
  CHECK_FALSE(compat::ParseVersion(""));
  CHECK_FALSE(compat::ParseVersion("1."));
  CHECK_FALSE(compat::ParseVersion("1.2.3.4.5"));
  CHECK_FALSE(compat::ParseVersion("one"));
  CHECK(compat::Format({1, 21, 2, 0}) == "1.21.2");
  CHECK(compat::Format(compat::kGame) == "3.0.88.65183");
  CHECK(compat::Version{1, 21, 2, 0} < compat::Version{1, 21, 10, 0});
}

TEST_CASE("the game and the mods this build was made for pass the startup check") {
  const auto startup = compat::Check(Good());
  CHECK_FALSE(startup.Blocked());
  CHECK(startup.warnings.empty());
}

TEST_CASE("an older game version turns co-op off and says both versions") {
  auto facts = Good();
  facts.game = compat::Version{3, 0, 80, 51928};
  auto startup = compat::Check(facts);
  REQUIRE(startup.problems.size() == 1);
  CHECK(Mentions(startup.problems, "2.51"));
  CHECK(Mentions(startup.problems, "3.0.80.51928"));
  CHECK(startup.unverified.empty());
  // Patch 2.50 (3.0.88.46235) on a 2.51 build: older by its build number.
  facts.game = compat::Version{3, 0, 88, 46235};
  startup = compat::Check(facts);
  CHECK(startup.Blocked());
  CHECK(Mentions(startup.problems, "3.0.88.46235"));
}

TEST_CASE("a newer game runs behind the engine's self-checks, said, not refused") {
  // Milestone 12: a patch costs a check, not a port. 2.51 was 3.0.88 with a
  // later build number than 2.50: the next patch may be the same.
  auto facts = Good();
  facts.game = compat::Version{3, 0, 88, 65400};
  auto startup = compat::Check(facts);
  CHECK_FALSE(startup.Blocked());
  CHECK(Mentions(startup.warnings, "3.0.88.65400"));
  CHECK(startup.unverified.find("newer than patch 2.51") != std::string::npos);
  facts.game = compat::Version{3, 1, 0, 0};
  CHECK_FALSE(compat::Check(facts).Blocked());
  // Another generation of the engine is refused like an older one.
  facts.game = compat::Version{4, 0, 0, 0};
  startup = compat::Check(facts);
  CHECK(startup.Blocked());
  CHECK(startup.unverified.empty());
  // The game this build was checked on: nothing to say.
  CHECK(compat::Check(Good()).unverified.empty());
}

TEST_CASE("a missing or outdated mod turns co-op off; an optional one never does") {
  auto facts = Good();
  facts.mods[1].version = compat::Version{1, 20, 5, 0}; // Codeware
  facts.mods[2].present = false;                        // TweakXL
  facts.mods[3].present = false;                        // ArchiveXL: not needed
  const auto startup = compat::Check(facts);
  REQUIRE(startup.problems.size() == 2);
  CHECK(Mentions(startup.problems, "Codeware 1.20.5 is too old"));
  CHECK(Mentions(startup.problems, "TweakXL is not installed"));
  CHECK_FALSE(Mentions(startup.problems, "ArchiveXL"));
}

TEST_CASE("Codeware 1.22.3's first builds, which hang as our bodies go, are refused") {
  auto facts = Good();
  const auto codeware = std::ranges::find(facts.mods, "Codeware", &compat::Found::name);
  REQUIRE(codeware != facts.mods.end());
  // Built 2026-12-20 00:40, and one of the day before (2612191319's low bits:
  // a higher number, an older build).
  for (const std::string bad : {"1.22.3.616", "1.22.3.57431"}) {
    codeware->version = compat::ParseVersion(bad);
    CHECK_MESSAGE(Mentions(compat::Check(facts).problems, "Codeware " + bad + " is too old"), bad);
    CHECK_FALSE(compat::ScriptsCanCompile(facts)); // nothing of ours runs on it
  }
  // The zip's, and any later release whatever its build.
  for (const std::string_view fine : {"1.22.3.1604", "1.22.4.12", "1.23.0.7"}) {
    codeware->version = compat::ParseVersion(fine);
    CHECK_MESSAGE(!compat::Check(facts).Blocked(), fine);
  }
}

TEST_CASE("the mods made for patch 2.50 are too old on 2.51; the zip's are not") {
  // 2.50's last releases end the game on 2.51, as do the 2.51 builds before
  // the releases (RED4ext 1.31.1+f4e4ea7 reported 1.31.1, the 2.51 betas
  // 1.22.0 and 1.13.0); the zip ships RED4ext 1.32.3, Codeware 1.22.3,
  // TweakXL 1.13.1 (their file versions).
  auto facts = Good();
  facts.mods[0].version = compat::Version{1, 31, 1, 0};     // RED4ext
  facts.mods[1].version = compat::Version{1, 21, 6, 43090}; // Codeware
  facts.mods[2].version = compat::Version{1, 12, 2, 0};     // TweakXL
  auto startup = compat::Check(facts);
  REQUIRE(startup.problems.size() == 3);
  CHECK(Mentions(startup.problems, "RED4ext 1.31.1 is too old: tandem needs 1.32.2"));
  CHECK(Mentions(startup.problems, "Codeware 1.21.6.43090 is too old: tandem needs 1.22.3"));
  CHECK(Mentions(startup.problems, "TweakXL 1.12.2 is too old: tandem needs 1.13.1"));
  facts.mods[0].version = compat::Version{1, 32, 1, 0};
  facts.mods[1].version = compat::Version{1, 22, 0, 62800};
  facts.mods[2].version = compat::Version{1, 13, 0, 62804};
  startup = compat::Check(facts);
  CHECK(startup.problems.size() == 3);
  facts.mods[0].version = compat::Version{1, 32, 3, 0};
  facts.mods[1].version = compat::Version{1, 22, 3, 1604};
  facts.mods[2].version = compat::Version{1, 13, 1, 8134};
  startup = compat::Check(facts);
  CHECK_FALSE(startup.Blocked());
}

TEST_CASE("what cannot be read is a warning, not a problem") {
  auto facts = Good();
  facts.game.reset();
  facts.mods[1].version.reset();
  const auto startup = compat::Check(facts);
  CHECK_FALSE(startup.Blocked());
  CHECK(startup.warnings.size() == 2);
}

TEST_CASE("missing tandem files turn co-op off; a missing redscript is only said") {
  auto facts = Good();
  facts.tweaks = false;
  facts.redscript = false;
  const auto startup = compat::Check(facts);
  REQUIRE(startup.problems.size() == 1);
  CHECK(Mentions(startup.problems, "r6/tweaks/tandem"));
  CHECK(Mentions(startup.warnings, "redscript"));
}

TEST_CASE("our scripts stay out without the mods they are written on") {
  CHECK(compat::ScriptsCanCompile(Good()));
  for (const std::string_view name : {"Codeware", "TweakXL"}) {
    auto facts = Good();
    const auto mod = std::ranges::find(facts.mods, name, &compat::Found::name);
    REQUIRE(mod != facts.mods.end());
    mod->version = compat::Version{1, 0, 0, 0};
    CHECK_FALSE(compat::ScriptsCanCompile(facts));
    mod->version.reset(); // there, its version unread: tried
    CHECK(compat::ScriptsCanCompile(facts));
    mod->present = false;
    CHECK_FALSE(compat::ScriptsCanCompile(facts));
  }
  // Ours to say in the menu, not theirs: another game version, no tweaks.
  auto facts = Good();
  facts.game = compat::Version{3, 0, 80, 51928};
  facts.tweaks = false;
  CHECK(compat::Check(facts).Blocked());
  CHECK(compat::ScriptsCanCompile(facts));
}

TEST_CASE("a folder's hash follows names and contents, not line endings or order") {
  const Scratch a("hash-a"), b("hash-b");
  CHECK(compat::HashTree(a.root) == 0);
  CHECK(compat::HashTree(a.root / "nowhere") == 0);
  a.Put("One.reds", "func A() {}\nfunc B() {}\n");
  a.Put("sub/Two.reds", "x");
  b.Put("sub/two.reds", "x");
  b.Put("one.reds", "func A() {}\r\nfunc B() {}\r\n");
  const auto hash = compat::HashTree(a.root);
  CHECK(hash != 0);
  CHECK(compat::HashTree(b.root) == hash);
  b.Put("one.reds", "func A() {}\nfunc C() {}\n");
  CHECK(compat::HashTree(b.root) != hash);
  a.Put("Three.reds", "");
  CHECK(compat::HashTree(a.root) != hash);
}

TEST_CASE("our scripts are the plugin's own; an older release's are moved out of their way") {
  const Scratch game("scripts");
  const auto own = game.root / "red4ext/plugins/tandem/scripts";
  const auto shared = game.root / "r6/scripts/tandem";
  // None, then where 0.4.0 has them: nothing to move.
  CHECK(compat::SetOldScriptsAside(game.root) == compat::OldScripts::None);
  game.Put("r6/scripts/tandem/System.reds", "old");
  CHECK(compat::ScriptsFolder(game.root) == shared);
  CHECK(compat::SetOldScriptsAside(game.root) == compat::OldScripts::None);
  const auto before = compat::LocalInstall(game.root, compat::kGame).scripts;
  CHECK(before != 0);

  // This release extracted over it.
  game.Put("red4ext/plugins/tandem/scripts/tandem/System.reds", "new");
  game.Put("r6/scripts/Other/Other.reds", "another mod's");
  CHECK(compat::SetOldScriptsAside(game.root) == compat::OldScripts::SetAside);
  CHECK(compat::ScriptsFolder(game.root) == own);
  CHECK_FALSE(std::filesystem::exists(shared));
  CHECK(std::filesystem::exists(game.root / "red4ext/plugins/tandem/old-scripts/System.reds"));
  CHECK(std::filesystem::exists(game.root / "r6/scripts/Other/Other.reds"));
  CHECK(compat::LocalInstall(game.root, compat::kGame).scripts != before);
  CHECK(compat::SetOldScriptsAside(game.root) == compat::OldScripts::None);

  // And again, the ones moved before still there.
  game.Put("r6/scripts/tandem/Older.reds", "older");
  CHECK(compat::SetOldScriptsAside(game.root) == compat::OldScripts::SetAside);
  CHECK(std::filesystem::exists(game.root / "red4ext/plugins/tandem/old-scripts/Older.reds"));
  CHECK_FALSE(
      std::filesystem::exists(game.root / "red4ext/plugins/tandem/old-scripts/System.reds"));
}

TEST_CASE("the other mods are listed by name, tandem's own left out") {
  const Scratch game("mods");
  game.Put("red4ext/plugins/Codeware/Codeware.dll", "");
  game.Put("red4ext/plugins/tandem/tandem.dll", "");
  game.Put("archive/pc/mod/Nice Hair.archive", "");
  game.Put("archive/pc/mod/readme.txt", "");
  game.Put("r6/scripts/tandem/System.reds", "");
  game.Put("r6/scripts/Other/Other.reds", "");
  game.Put("r6/tweaks/tandem/puppets.yaml", "");
  game.Put("bin/x64/plugins/cyber_engine_tweaks/mods/SimpleMenu/init.lua", "");
  const auto mods = compat::InstalledMods(game.root);
  CHECK(mods.names == std::vector<std::string>{"archive:nice hair.archive", "cet:simplemenu",
                                               "red4ext:codeware", "script:other"});
  CHECK(mods.hash != 0);

  const auto install = compat::LocalInstall(game.root, compat::kGame);
  CHECK(install.build == compat::Build());
  CHECK(install.game == "3.0.88.65183");
  CHECK(install.scripts != 0);
  CHECK(install.tweaks != 0);
  CHECK(install.mods == mods.hash);
  CHECK(install.modCount == 4);

  game.Put("archive/pc/mod/More.archive", "");
  CHECK(compat::InstalledMods(game.root).hash != mods.hash);
  CHECK(compat::InstalledMods(game.root / "nowhere").hash == 0);
}

TEST_CASE("two games are compared in words; what is unknown is not compared") {
  const proto::Install ours{.build = "0.2.0+aaaaaaa",
                            .game = "3.0.88.65183",
                            .scripts = 1,
                            .tweaks = 2,
                            .mods = 3,
                            .modCount = 10};
  CHECK(compat::Differences(ours, ours, "Jackie").empty());
  // The mock player: a build, nothing else.
  CHECK(compat::Differences(ours, {.build = "0.2.0+aaaaaaa"}, "Jackie").empty());
  // A build made outside git is the same release.
  CHECK(compat::Differences(ours, {.build = "0.2.0"}, "Jackie").empty());

  auto theirs = ours;
  theirs.scripts = 9;
  auto lines = compat::Differences(ours, theirs, "Jackie");
  REQUIRE(lines.size() == 1);
  CHECK(lines[0] ==
        "Jackie's tandem scripts differ from yours: install the whole release again on both games");

  // Other mods: compared by what they add (ModList, mods_test.cpp), not
  // by their fingerprint.
  theirs = ours;
  theirs.mods = 99;
  theirs.modCount = 12;
  CHECK(compat::Differences(ours, theirs, "Jackie").empty());

  // Another build: said once, its files are not said to differ as well.
  theirs = ours;
  theirs.build = "0.3.0+bbbbbbb";
  theirs.scripts = 9;
  theirs.game = "3.0.80.51928";
  lines = compat::Differences(ours, theirs, "Jackie");
  REQUIRE(lines.size() == 2);
  CHECK(lines[0].find("Jackie runs tandem 0.3.0+bbbbbbb, you run 0.2.0+aaaaaaa") == 0);
  CHECK(lines[1] == "Jackie's game is version 3.0.80.51928, yours is 3.0.88.65183");
}

TEST_CASE("a protocol mismatch is worded for both players and is final") {
  const auto guest = compat::RefusalForGuest(5);
  CHECK(guest.find("your tandem speaks protocol 5") == 0);
  CHECK(guest.find(std::format("protocol {}", proto::kProtocolVersion)) != std::string::npos);
  CHECK(compat::IsFinalRefusal("refused: " + guest));
  CHECK_FALSE(compat::IsFinalRefusal("refused: the session is full"));
  const auto host = compat::RefusalForHost("Jackie", 5, "0.1.0+abc");
  CHECK(host.find("Jackie could not join: their tandem (0.1.0+abc) speaks protocol 5") == 0);
}

TEST_CASE("a game with another protocol is refused in words, and the host is told") {
  const auto port = test::NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  REQUIRE_MESSAGE(host, error);
  auto raw = net::Session::Connect("127.0.0.1", port, error);
  REQUIRE_MESSAGE(raw, error);

  std::optional<std::string> refusal, notice;
  bool welcomed = false;
  const auto deadline = std::chrono::steady_clock::now() + test::Patience(3s);
  while (!(refusal && notice) && std::chrono::steady_clock::now() < deadline) {
    for (const auto &event : raw->Poll(1ms)) {
      if (event.kind == net::Event::Kind::Connected)
        raw->Send(event.peer,
                  proto::Hello{.version = static_cast<std::uint16_t>(proto::kProtocolVersion - 1),
                               .name = "Jackie",
                               .gameVersion = "0.1.0+0ld"});
      if (event.kind != net::Event::Kind::Received)
        continue;
      welcomed |= std::holds_alternative<proto::Welcome>(*event.message);
      if (const auto *refused = std::get_if<proto::Refused>(&*event.message))
        refusal = refused->reason;
    }
    for (const auto &event : host->Update(1ms))
      if (const auto *refused = std::get_if<events::JoinRefused>(&event))
        notice = refused->notice;
  }
  REQUIRE(refusal);
  REQUIRE(notice);
  CHECK_FALSE(welcomed);
  CHECK(compat::IsFinalRefusal(*refusal));
  CHECK(notice->find("Jackie could not join: their tandem (0.1.0+0ld)") == 0);
  CHECK(host->Players().size() == 1);
}

TEST_CASE("each side learns what the other has installed and what differs") {
  const auto port = test::NextPort();
  std::string error;
  const proto::Install hostHas{.build = "0.2.0+aaaaaaa", .scripts = 1, .mods = 5, .modCount = 3};
  const proto::Install guestHas{.build = "0.2.0+aaaaaaa", .scripts = 2, .mods = 5, .modCount = 3};
  auto host = Endpoint::Host({"Vee", {}, hostHas}, port, error);
  REQUIRE_MESSAGE(host, error);
  auto guest = Endpoint::Join({"Jackie", {}, guestHas}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(guest, error);

  std::optional<events::RemoteInstall> atHost, atGuest;
  const auto deadline = std::chrono::steady_clock::now() + test::Patience(3s);
  while (!(atHost && atGuest) && std::chrono::steady_clock::now() < deadline) {
    for (const auto &event : host->Update(1ms))
      if (const auto *install = std::get_if<events::RemoteInstall>(&event))
        atHost = *install;
    for (const auto &event : guest->Update(1ms))
      if (const auto *install = std::get_if<events::RemoteInstall>(&event))
        atGuest = *install;
  }
  REQUIRE(atHost);
  REQUIRE(atGuest);
  CHECK(atHost->install == guestHas);
  CHECK(atHost->player == guest->You());
  REQUIRE(atHost->differences.size() == 1);
  CHECK(atHost->differences[0].find("Jackie's tandem scripts differ") == 0);
  CHECK(atGuest->install == hostHas);
  CHECK(atGuest->player == guest->HostPlayer());
  REQUIRE(atGuest->differences.size() == 1);
  CHECK(atGuest->differences[0].find("Vee's tandem scripts differ") == 0);
  // Told, and still playing together.
  CHECK(guest->IsJoined());
  CHECK(host->Players().size() == 2);
}

TEST_CASE("games that say nothing but their build have nothing to differ in") {
  const auto port = test::NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", port, error);
  REQUIRE((host && guest));
  std::optional<events::RemoteInstall> atHost;
  const auto deadline = std::chrono::steady_clock::now() + test::Patience(3s);
  while (!atHost && std::chrono::steady_clock::now() < deadline) {
    for (const auto &event : host->Update(1ms))
      if (const auto *install = std::get_if<events::RemoteInstall>(&event))
        atHost = *install;
    guest->Update(1ms);
  }
  REQUIRE(atHost);
  CHECK(atHost->install.build == compat::Build());
  CHECK(atHost->differences.empty());
}

TEST_CASE("Phantom Liberty missing is worded for the player; known or enabled is no problem") {
  CHECK(compat::ExpansionProblem(compat::Expansion::Unknown).empty());
  CHECK(compat::ExpansionProblem(compat::Expansion::Enabled).empty());
  CHECK(compat::ExpansionProblem(compat::Expansion::Missing).find("does not have the Phantom") !=
        std::string::npos);
  CHECK(compat::ExpansionProblem(compat::Expansion::Disabled).find("not installed or not") !=
        std::string::npos);
  CHECK(compat::IsFinalRefusal("refused: " + std::string(compat::kExpansionGuestLacks)));
  CHECK(compat::IsFinalRefusal("refused: " + std::string(compat::kExpansionHostLacks)));
  CHECK(compat::ExpansionRefusalForHost("Jackie", false) ==
        "Jackie could not join: their game has no Phantom Liberty (tandem needs the expansion "
        "on every player's game)");
}

namespace {
// The end of a guest's join and what the host was told meanwhile.
struct Refusal {
  std::optional<std::string> guest, host;
};
Refusal JoinRefusal(Endpoint &host, Endpoint &guest) {
  Refusal out;
  const auto deadline = std::chrono::steady_clock::now() + test::Patience(3s);
  while (!(out.guest && out.host) && std::chrono::steady_clock::now() < deadline) {
    for (const auto &event : host.Update(1ms))
      if (const auto *refused = std::get_if<events::JoinRefused>(&event))
        out.host = refused->notice;
    for (const auto &event : guest.Update(1ms))
      if (const auto *ended = std::get_if<events::Ended>(&event))
        out.guest = ended->reason;
  }
  return out;
}
} // namespace

TEST_CASE("a guest without Phantom Liberty is refused in words, and the host is told") {
  const auto port = test::NextPort();
  std::string error;
  auto host = Endpoint::Host({"Vee"}, port, error);
  REQUIRE_MESSAGE(host, error);
  auto guest = Endpoint::Join({.name = "Jackie", .expansion = false}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(guest, error);
  const auto refusal = JoinRefusal(*host, *guest);
  REQUIRE(refusal.guest);
  REQUIRE(refusal.host);
  CHECK(*refusal.guest == "refused: " + std::string(compat::kExpansionGuestLacks));
  CHECK(compat::IsFinalRefusal(*refusal.guest));
  CHECK(*refusal.host == compat::ExpansionRefusalForHost("Jackie", false));
  CHECK(host->Players().size() == 1);
}

TEST_CASE("a host without Phantom Liberty takes nobody, and both are told") {
  const auto port = test::NextPort();
  std::string error;
  auto host = Endpoint::Host({.name = "Vee", .expansion = false}, port, error);
  REQUIRE_MESSAGE(host, error);
  auto guest = Endpoint::Join({"Jackie"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(guest, error);
  const auto refusal = JoinRefusal(*host, *guest);
  REQUIRE(refusal.guest);
  REQUIRE(refusal.host);
  CHECK(*refusal.guest == "refused: " + std::string(compat::kExpansionHostLacks));
  CHECK(*refusal.host == compat::ExpansionRefusalForHost("Jackie", true));
  CHECK(host->Players().size() == 1);
}

TEST_CASE("a refused stranger's name and build are shown as a session shows names") {
  // Anyone who reaches the port can say Hello: what it calls itself goes on
  // the host's screen and in its log only cleaned (16 characters, no control
  // characters; its build printable ASCII, 32 at most).
  auto host = Endpoint::Offline({"Vee"}, true);
  REQUIRE(host->OfflineSession());
  const std::string name = "Jackie\n\x1b[31m" + std::string(4000, 'x');
  const std::string build = "0.1.0\r\n<b>" + std::string(4000, 'y');
  const auto refusedAs = [&](proto::Hello hello) {
    std::optional<events::JoinRefused> refused;
    host->OfflineSession()->Inject({net::Event::Kind::Connected, 1, std::nullopt});
    host->OfflineSession()->Inject(
        {net::Event::Kind::Received, 1, proto::Message(std::move(hello))});
    for (const auto &event : host->Update(0ms))
      if (const auto *said = std::get_if<events::JoinRefused>(&event))
        refused = *said;
    host->OfflineSession()->Inject({net::Event::Kind::Disconnected, 1, std::nullopt});
    host->Update(0ms);
    return refused;
  };
  const auto shown = names::Sanitize(name);
  CHECK(names::Length(shown) <= names::kMaxLength);
  const auto newer = static_cast<std::uint16_t>(proto::kProtocolVersion + 1);
  const auto version = refusedAs({.version = newer, .name = name, .gameVersion = build});
  REQUIRE(version);
  CHECK(version->name == shown);
  CHECK(version->notice == compat::RefusalForHost(shown, newer, compat::Printable(build)));
  CHECK(version->notice.size() < 300);
  CHECK(version->notice.find_first_of("\r\n\x1b") == std::string::npos);
  const auto expansion = refusedAs({.name = name, .flags = 0});
  REQUIRE(expansion);
  CHECK(expansion->name == shown);
  CHECK(expansion->notice == compat::ExpansionRefusalForHost(shown, false));
  CHECK(compat::Printable("3.0.88\t\xc3\xa9" + std::string(100, '1')).size() == 32);
  CHECK(compat::Printable("0.3.0+2fa03ca") == "0.3.0+2fa03ca");
}

TEST_CASE("a Hello of another version is recognised even when its layout is not ours") {
  // The first fields never move: the version is read without decoding.
  const auto ours = proto::Encode(proto::Hello{.name = "V"});
  CHECK(proto::PeekHelloVersion(ours) == proto::kProtocolVersion);
  CHECK_FALSE(proto::PeekHelloVersion(proto::Encode(proto::Welcome{})));
  CHECK_FALSE(proto::PeekHelloVersion(std::span(ours).first(4)));

  // Protocol 6's Hello: the same without flags and what came after it.
  auto old = proto::Encode(proto::Hello{.version = 6, .name = "Jackie"});
  old.resize(old.size() - sizeof(proto::Hello::flags) - sizeof(proto::Hello::seat));
  REQUIRE_FALSE(proto::Decode(old));
  CHECK(proto::PeekHelloVersion(old) == 6);

  const auto port = test::NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  REQUIRE_MESSAGE(host, error);
  auto raw = net::Session::Connect("127.0.0.1", port, error);
  REQUIRE_MESSAGE(raw, error);
  std::optional<std::string> refusal, notice;
  const auto deadline = std::chrono::steady_clock::now() + test::Patience(3s);
  while (!(refusal && notice) && std::chrono::steady_clock::now() < deadline) {
    for (const auto &event : raw->Poll(1ms)) {
      if (event.kind == net::Event::Kind::Connected)
        raw->SendBytes(event.peer, old);
      if (event.kind == net::Event::Kind::Received)
        if (const auto *refused = std::get_if<proto::Refused>(&*event.message))
          refusal = refused->reason;
    }
    for (const auto &event : host->Update(1ms))
      if (const auto *refused = std::get_if<events::JoinRefused>(&event))
        notice = refused->notice;
  }
  REQUIRE(refusal);
  REQUIRE(notice);
  CHECK(refusal->find("your tandem speaks protocol 6") == 0);
  CHECK(notice->find("A player could not join: their tandem speaks protocol 6") == 0);
}

TEST_CASE("a game of another protocol (the mock player's --protocol) is refused in words") {
  // A guest of protocol 26: its Hello decodes, its version is not ours.
  {
    const auto port = test::NextPort();
    std::string error;
    auto host = Endpoint::Host({"Vee"}, port, error);
    REQUIRE_MESSAGE(host, error);
    auto guest = Endpoint::Join({.name = "Jackie", .protocol = 26}, "127.0.0.1", port, error);
    REQUIRE_MESSAGE(guest, error);
    const auto refusal = JoinRefusal(*host, *guest);
    REQUIRE(refusal.guest);
    REQUIRE(refusal.host);
    CHECK(*refusal.guest == "refused: " + compat::RefusalForGuest(26));
    CHECK(refusal.host->find("Jackie could not join: their tandem") == 0);
    CHECK(refusal.host->find("speaks protocol 26") != std::string::npos);
    CHECK(host->Players().size() == 1);
  }
  // The same in protocol 6's layout, which the host cannot decode: the
  // version alone is read, the refusal is the same.
  {
    const auto port = test::NextPort();
    std::string error;
    auto host = Endpoint::Host({"Vee"}, port, error);
    REQUIRE_MESSAGE(host, error);
    auto guest = Endpoint::Join({.name = "Jackie", .protocol = 6, .oldHelloLayout = true},
                                "127.0.0.1", port, error);
    REQUIRE_MESSAGE(guest, error);
    const auto refusal = JoinRefusal(*host, *guest);
    REQUIRE(refusal.guest);
    REQUIRE(refusal.host);
    CHECK(*refusal.guest == "refused: " + compat::RefusalForGuest(6));
    CHECK(refusal.host->find("A player could not join: their tandem speaks protocol 6") == 0);
  }
  // A host of protocol 26 refuses this build's guest, naming its own.
  {
    const auto port = test::NextPort();
    std::string error;
    auto host = Endpoint::Host({.name = "Vee", .protocol = 26}, port, error);
    REQUIRE_MESSAGE(host, error);
    auto guest = Endpoint::Join({"Jackie"}, "127.0.0.1", port, error);
    REQUIRE_MESSAGE(guest, error);
    const auto refusal = JoinRefusal(*host, *guest);
    REQUIRE(refusal.guest);
    REQUIRE(refusal.host);
    CHECK(*refusal.guest == "refused: " + compat::RefusalForGuest(proto::kProtocolVersion, 26));
    CHECK(refusal.guest->find(") protocol 26:") != std::string::npos);
  }
}
