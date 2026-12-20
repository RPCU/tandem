// What a player types to join, and the recent hosts file.

#include "tandem/files.hpp"
#include "tandem/hosts.hpp"
#include "tandem/lookup.hpp"

#include <doctest/doctest.h>

#include <chrono>
#include <filesystem>
#include <format>
#include <fstream>
#include <sstream>

#include <unistd.h>

using namespace tandem;

TEST_CASE("the player's small files are replaced whole or left as they were") {
  const auto dir = std::filesystem::temp_directory_path() /
                   std::format("tandem-files-{}", getpid()) / "a folder \xc3\xa9t\xc3\xa9";
  std::filesystem::remove_all(dir.parent_path());
  std::filesystem::create_directories(dir);
  const auto read = [](const std::filesystem::path &path) {
    std::ifstream in(path, std::ios::binary);
    std::stringstream text;
    text << in.rdbuf();
    return text.str();
  };
  const auto path = dir / "recent.txt";
  // A first write makes it; another replaces it; nothing is left beside it.
  CHECK(files::WriteWhole(path, "one\n"));
  CHECK(read(path) == "one\n");
  CHECK(files::WriteWhole(path, "two\r\nlines\n"));
  CHECK(read(path) == "two\r\nlines\n");
  CHECK(files::WriteWhole(path, ""));
  CHECK(read(path).empty());
  CHECK(std::distance(std::filesystem::directory_iterator(dir), {}) == 1);
  // Where it cannot be written (no such folder), false, and nothing made.
  CHECK_FALSE(files::WriteWhole(dir / "missing" / "recent.txt", "three\n"));
  CHECK_FALSE(std::filesystem::exists(dir / "missing"));
  // What could not replace it leaves it as it was: the place is a folder.
  std::filesystem::create_directories(dir / "kept");
  std::ofstream(dir / "kept" / "inside") << "x";
  CHECK_FALSE(files::WriteWhole(dir / "kept", "four\n"));
  CHECK(read(dir / "kept" / "inside") == "x");
  CHECK_FALSE(std::filesystem::exists(dir / "kept.new"));
  // Read back whole; no such file is empty, never an error; a place that is
  // there and is no file to read is nothing (what was there is not rebuilt).
  CHECK(files::ReadWhole(path) == std::string());
  CHECK(files::WriteWhole(path, "five\r\nsix"));
  CHECK(files::ReadWhole(path) == std::string("five\r\nsix"));
  CHECK(files::ReadWhole(dir / "none.txt") == std::string());
  CHECK_FALSE(files::ReadWhole(dir / "kept").has_value());
  std::filesystem::remove_all(dir.parent_path());
}

TEST_CASE("a name is looked up off the caller's thread; digits are their own answer") {
  using namespace std::chrono_literals;
  CHECK(net::Ipv4Digits("192.0.2.7") == std::string("192.0.2.7"));
  CHECK(net::Ipv4Digits("010.0.0.1") == std::string("10.0.0.1"));
  for (const char *name : {"", "1.2.3", "1.2.3.4.5", "256.1.1.1", "1..2.3", "a.b.c.d", "1.2.3.4 ",
                           "relay.example.org", "1.2.3.", "1234.1.1.1"})
    CHECK_FALSE(net::Ipv4Digits(name).has_value());
  // No thread for digits: done as it is made.
  const net::Lookup digits("203.0.113.9");
  CHECK(digits.Done());
  CHECK(digits.Address() == std::string("203.0.113.9"));
  // A name: asked without waiting, answered in digits.
  const net::Lookup local("localhost");
  CHECK(local.Name() == "localhost");
  CHECK(net::WaitForLookups(10s));
  CHECK(net::LookupsRunning() == 0);
  REQUIRE(local.Done());
  CHECK(local.Address() == std::string("127.0.0.1"));
}

// The host-ID flow's rules (hosts::KeyOf, KeyOfTarget, WelcomedBy, CardTarget).
TEST_CASE("a recent host's campaign key: its ID, else its address, else its name") {
  const std::string id(32, 'a');
  const hosts::Recent byAddress{.target = {"192.0.2.10", 27450}, .name = "Judy"};
  const hosts::Recent byCode{.name = "Judy", .code = "K7Q2M9"};
  CHECK(hosts::KeyOf(byAddress) == "192.0.2.10:27450");
  CHECK(hosts::KeyOf(byCode) == "name:judy");
  auto withId = byCode;
  withId.hostId = id;
  CHECK(hosts::KeyOf(withId) == "id:" + id);
  // What the menu joins: an address is its own key; a code, its recent host's.
  const std::vector<hosts::Recent> list{byAddress, withId};
  CHECK(hosts::KeyOfTarget(list, "192.0.2.10:27450") == "192.0.2.10:27450");
  CHECK(hosts::KeyOfTarget(list, "k7q-2m9") == "id:" + id);
  CHECK(hosts::KeyOfTarget({byCode}, "K7Q2M9") == "name:judy");
  // A code no recent host came with: none.
  CHECK(hosts::KeyOfTarget(list, "ABC234").empty());
}

TEST_CASE("the host's welcome keeps its entry by the way it was joined") {
  using Entry = hosts::Welcome::Entry;
  const std::string id(32, 'b');
  const hosts::Target address{"192.0.2.10", 27450};
  // By its ID: by the ID, whatever else tandem.ini says.
  const hosts::Joined byId{.hostId = id, .joinCode = "K7Q2M9", .address = address};
  CHECK(hosts::WelcomedBy(byId, "Judy") == hosts::Welcome{Entry::ById, "id:" + id});
  CHECK_FALSE(hosts::CardTarget(byId));
  // By address.
  const hosts::Joined byAddress{.address = address};
  CHECK(hosts::WelcomedBy(byAddress, "") == hosts::Welcome{Entry::ByAddress, "192.0.2.10:27450"});
  CHECK(hosts::CardTarget(byAddress) == address);
  // By a code: known by the host's name, nothing without one.
  const hosts::Joined byCode{.joinCode = "K7Q2M9", .address = address};
  CHECK(hosts::WelcomedBy(byCode, "Judy") == hosts::Welcome{Entry::ByCode, "name:judy"});
  CHECK(hosts::WelcomedBy(byCode, "") == hosts::Welcome{});
  CHECK_FALSE(hosts::CardTarget(byCode));
  // At the welcome, before the roster names the host: a host-ID join is
  // still by its ID (never an address row), and its line only moves first.
  CHECK(hosts::WelcomedBy(byId, "").entry == Entry::ById);
  std::vector<hosts::Recent> list{{.name = "Panam"}, {.name = "Judy", .hostId = id}};
  list[0].target = address;
  hosts::RememberById(list, id, "");
  REQUIRE(list.size() == 2);
  CHECK(list[0].hostId == id);
  CHECK(list[0].name == "Judy");
}

TEST_CASE("an address alone joins on the default port") {
  const auto target = hosts::Parse("  192.168.1.20 ", 27450);
  REQUIRE(target);
  CHECK(target->address == "192.168.1.20");
  CHECK(target->port == 27450);
}

TEST_CASE("an address with a port, and a host name in any case") {
  const auto target = hosts::Parse("ANYA.LAN:27451", 27450);
  REQUIRE(target);
  CHECK(target->address == "anya.lan");
  CHECK(target->port == 27451);
  CHECK(hosts::Format(*target) == "anya.lan:27451");
}

TEST_CASE("nonsense is refused") {
  CHECK_FALSE(hosts::Parse("", 27450));
  CHECK_FALSE(hosts::Parse("   ", 27450));
  CHECK_FALSE(hosts::Parse("host:", 27450));
  CHECK_FALSE(hosts::Parse("host:0", 27450));
  CHECK_FALSE(hosts::Parse("host:70000", 27450));
  CHECK_FALSE(hosts::Parse("host:12ab", 27450));
  CHECK_FALSE(hosts::Parse("two words", 27450));
  CHECK_FALSE(hosts::Parse("a/b", 27450));
  CHECK_FALSE(hosts::Parse(":27450", 27450));
  // No port to fall back on.
  CHECK_FALSE(hosts::Parse("host", 0));
}

TEST_CASE("join by address: each refusal says why") {
  using P = hosts::Problem;
  const auto problem = [](std::string_view text) { return hosts::Check(text, 27450).problem; };
  CHECK(problem("  ") == P::Empty);
  CHECK(problem("host:") == P::Port);
  CHECK(problem("host:65536") == P::Port);
  CHECK(problem("host:+1") == P::Port);
  CHECK(problem("10.0.0.300") == P::Name);
  CHECK(problem("10.0.0") == P::Name);
  CHECK(problem("12345") == P::Name);
  CHECK(problem("-host.lan") == P::Name);
  CHECK(problem("host..lan") == P::Name);
  CHECK(problem(".lan") == P::Name);
  CHECK(problem(std::string(64, 'a')) == P::Name);
  // IPv6: bracketed with a port or not, or bare on the default port.
  CHECK(problem("[fd7a:115c:a1e0::1]:27450") == P::None);
  CHECK(problem("[::1]") == P::None);
  CHECK(problem("fd7a:115c:a1e0::1") == P::None);
  CHECK(problem("[::1]:0") == P::Port);
  CHECK(problem("[::1]27450") == P::Port);
  CHECK(problem("[host]:27450") == P::Name);
  CHECK(problem("[::1") == P::Name);
  CHECK(problem("[1::2::3]") == P::Name);
  CHECK(problem("[12345::1]") == P::Name);
  CHECK(problem("1:2:3:4:5:6:7") == P::Name);
  CHECK(problem("[]") == P::Name);
  CHECK(hosts::ProblemWord(P::None).empty());
}

TEST_CASE("join by address: IPv6 addresses, kept and written bracketed") {
  const auto bracketed = hosts::Parse("[FD7A:115C:A1E0::1]:27451", 27450);
  REQUIRE(bracketed);
  CHECK(bracketed->address == "fd7a:115c:a1e0::1");
  CHECK(bracketed->port == 27451);
  CHECK(hosts::Format(*bracketed) == "[fd7a:115c:a1e0::1]:27451");
  CHECK(hosts::Parse(hosts::Format(*bracketed), 27450) == bracketed);
  const auto bare = hosts::Parse("2001:db8::7", 27450);
  REQUIRE(bare);
  CHECK(bare->port == 27450);
  CHECK(hosts::Parse("[::ffff:192.0.2.1]", 27450));
  CHECK(hosts::Parse("1:2:3:4:5:6:7:8", 27450));
  CHECK_FALSE(hosts::Parse("1:2:3:4:5:6:7:8:9", 27450));
  // A recent host by IPv6 survives the file.
  std::vector<hosts::Recent> list;
  hosts::Remember(list, *bracketed, "Mira");
  CHECK(hosts::ParseRecent(hosts::FormatRecent(list)) == list);
}

TEST_CASE("join by address: LAN and VPN addresses") {
  // Tailscale and NetBird hand out addresses in 100.64.0.0/10, and names.
  const auto vpn = hosts::Check("100.101.102.103", 27450);
  REQUIRE(vpn.target);
  CHECK(vpn.problem == hosts::Problem::None);
  CHECK(hosts::Format(*vpn.target) == "100.101.102.103:27450");
  const auto named = hosts::Check("my-pc.tail1234.ts.net:27451", 27450);
  REQUIRE(named.target);
  CHECK(hosts::Format(*named.target) == "my-pc.tail1234.ts.net:27451");
  CHECK(hosts::Parse("my_pc", 27450));
  CHECK(hosts::Parse("0.0.0.0", 27450));
}

TEST_CASE("recent hosts: newest first, no repeats, capped, names kept") {
  std::vector<hosts::Recent> list;
  hosts::Remember(list, {"10.0.0.1", 27450}, "Judy");
  hosts::Remember(list, {"10.0.0.2", 27450}, "Panam");
  // Back to the first one, its name not known yet this time.
  hosts::Remember(list, {"10.0.0.1", 27450}, "");
  REQUIRE(list.size() == 2);
  CHECK(list[0].target.address == "10.0.0.1");
  CHECK(list[0].name == "Judy");
  CHECK(list[1].name == "Panam");

  for (int i = 0; i < 20; ++i)
    hosts::Remember(list, {std::format("10.0.1.{}", i), 27450}, "");
  CHECK(list.size() == hosts::kMaxRecent);
  CHECK(list[0].target.address == "10.0.1.19");
}

TEST_CASE("recent hosts survive the file") {
  std::vector<hosts::Recent> list;
  hosts::Remember(list, {"anya", 27450}, "V the host");
  hosts::Remember(list, {"10.0.0.2", 27451}, "");
  const auto text = hosts::FormatRecent(list);
  CHECK(text == "10.0.0.2:27451\nanya:27450 V the host\n");
  CHECK(hosts::ParseRecent(text) == list);
  // Lines it did not write are skipped, the rest kept.
  CHECK(hosts::ParseRecent("garbage\n\n10.0.0.3:1 x\r\nnoport name\n10.0.0.3:1 again\n").size() ==
        1);
}

TEST_CASE("recent hosts keep their host ID, and are found by it") {
  std::vector<hosts::Recent> list;
  hosts::RememberCode(list, "K7Q2M9", "Judy");
  hosts::Remember(list, {"192.0.2.10", 27450}, "Panam");
  const std::string id(32, 'a'), other(32, 'b');
  CHECK(hosts::NoteHostId(list, std::nullopt, "judy", id));
  CHECK(hosts::NoteHostId(list, hosts::Target{"192.0.2.10", 27450}, "", other));
  CHECK_FALSE(hosts::NoteHostId(list, std::nullopt, "nobody", id));
  CHECK_FALSE(hosts::NoteHostId(list, std::nullopt, "judy", "short"));
  // Another day, another code: the ID stays.
  hosts::RememberCode(list, "ABC234", "Judy");
  REQUIRE(list.size() == 2);
  CHECK(list[0].hostId == id);
  // Joined by the ID: first again, with the name it has now.
  hosts::RememberById(list, other, "Panam V");
  CHECK(list[0].name == "Panam V");
  CHECK(list[0].hostId == other);
  const auto text = hosts::FormatRecent(list);
  CHECK(text == "id:" + other + " 192.0.2.10:27450 Panam V\nid:" + id + " code:ABC234 Judy\n");
  CHECK(hosts::ParseRecent(text) == list);
  // An ID that is not 32 hex digits: the line is skipped.
  CHECK(hosts::ParseRecent("id:xyz 192.0.2.1:1 a\nid:" + id + "\n").empty());
}

TEST_CASE("recent hosts keep their seal key: pinned by ID or address, never for a code") {
  std::vector<hosts::Recent> list;
  hosts::Remember(list, {"192.0.2.10", 27450}, "Panam");
  hosts::RememberCode(list, "K7Q2M9", "Judy");
  const std::string id(32, 'a');
  CHECK(hosts::NoteHostId(list, std::nullopt, "Judy", id));
  const std::string key(64, 'c'), other(64, 'd');
  const hosts::Joined byAddress{.address = {"192.0.2.10", 27450}};
  const hosts::Joined byId{.hostId = id};
  const hosts::Joined byCode{.joinCode = "K7Q2M9"};
  // Nothing pinned before a join proved a key.
  CHECK(hosts::PinOf(list, byAddress).empty());
  CHECK(hosts::NoteSealKey(list, byAddress, "Panam", key));
  CHECK(hosts::NoteSealKey(list, byCode, "judy", other));
  CHECK_FALSE(hosts::NoteSealKey(list, byCode, "nobody", other));
  CHECK_FALSE(hosts::NoteSealKey(list, byAddress, "Panam", "not hex"));
  CHECK(hosts::PinOf(list, byAddress) == key);
  CHECK(hosts::PinOf(list, byId) == other);
  // A code names no host before its welcome: nothing to pin.
  CHECK(hosts::PinOf(list, byCode).empty());
  // Kept across another join, the file, and a new code.
  hosts::Remember(list, {"192.0.2.10", 27450}, "");
  hosts::RememberCode(list, "ABC234", "Judy");
  CHECK(hosts::PinOf(list, byAddress) == key);
  CHECK(hosts::PinOf(list, byId) == other);
  const auto text = hosts::FormatRecent(list);
  CHECK(text.find("seal:" + key + " 192.0.2.10:27450") != std::string::npos);
  CHECK(text.find("id:" + id + " seal:" + other + " code:ABC234") != std::string::npos);
  CHECK(hosts::ParseRecent(text) == list);
  CHECK(hosts::ParseRecent("seal:abc 192.0.2.1:1 a\n").empty());
  // Forgotten from the menu, by its campaign key.
  CHECK(hosts::ForgetSealKey(list, hosts::KeyOf(list[1])));
  CHECK_FALSE(hosts::ForgetSealKey(list, hosts::KeyOf(list[1])));
  CHECK(hosts::PinOf(list, byAddress).empty());
  CHECK(hosts::PinOf(list, byId) == other);
}

TEST_CASE("recent hosts joined by a code: known by name, the newest code kept") {
  std::vector<hosts::Recent> list;
  hosts::Remember(list, {"192.0.2.10", 27450}, "Panam");
  hosts::RememberCode(list, "K7Q2M9", "Judy");
  // The same host another day, with another code: one entry, first.
  hosts::RememberCode(list, "ABC234", "judy");
  // No name to know it by: nothing.
  hosts::RememberCode(list, "ZZZ222", "");
  REQUIRE(list.size() == 2);
  CHECK(list[0].code == "ABC234");
  CHECK(list[0].name == "judy");
  CHECK(list[0].target == hosts::Target{});
  CHECK(list[1].name == "Panam");
  // An address entry of the same name stays apart.
  hosts::Remember(list, {"192.0.2.11", 27450}, "judy");
  CHECK(list.size() == 3);
  const auto text = hosts::FormatRecent(list);
  CHECK(text == "192.0.2.11:27450 judy\ncode:ABC234 judy\n192.0.2.10:27450 Panam\n");
  CHECK(hosts::ParseRecent(text) == list);
  // A code line without a name, or not a code, is skipped.
  CHECK(hosts::ParseRecent("code:ABC234\ncode:abc234 x\ncode:ABC23 x\ncode:ABC234 x\n").size() ==
        1);
}
