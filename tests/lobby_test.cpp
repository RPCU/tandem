// The lobby list's rules without the game (docs/architecture/coop-menu.md,
// "Public sessions"): our listing, whether a listed session can be joined,
// the page's order.

#include "tandem/lobby.hpp"

#include <doctest/doctest.h>

#include <string>
#include <vector>

using namespace tandem;

namespace {
const lobby::Ours kOurs{.protocol = 53, .game = {2, 51}, .release = {0, 4, 0}};

net::ListedSession Listed(std::string code, std::string name, std::uint8_t players,
                          std::uint8_t max = 4) {
  net::ListedSession out;
  out.code = std::move(code);
  out.region = "EU";
  out.listing = lobby::ListingOf(name, players, max, kOurs, true);
  return out;
}

std::vector<std::string> Codes(const std::vector<net::ListedSession> &sessions) {
  std::vector<std::string> out;
  for (const auto &s : sessions)
    out.push_back(s.code);
  return out;
}
} // namespace

TEST_CASE("lobby: versions read and shown") {
  CHECK(lobby::GameOf("2.51") == std::array<std::uint8_t, 2>{2, 51});
  CHECK(lobby::ReleaseOf("0.4.0") == std::array<std::uint8_t, 3>{0, 4, 0});
  CHECK(lobby::ReleaseOf("0.4.0+2fa03ca") == std::array<std::uint8_t, 3>{0, 4, 0});
  CHECK(lobby::ReleaseOf("1.300.2") == std::array<std::uint8_t, 3>{1, 0, 2}); // past 255: 0
  CHECK(lobby::ReleaseOf("") == std::array<std::uint8_t, 3>{});
  CHECK(lobby::GameText({2, 51}) == "2.51");
  CHECK(lobby::ReleaseText({0, 4, 0}) == "0.4.0");
}

TEST_CASE("lobby: a name cut at a character") {
  CHECK(lobby::CutName("Ayla") == "Ayla");
  CHECK(lobby::CutName(std::string(30, 'a')) == std::string(24, 'a'));
  // é is two bytes: 12 of them fill 24, a 13th does not split.
  std::string accents;
  for (int i = 0; i < 13; ++i)
    accents += "\xC3\xA9";
  CHECK(lobby::CutName(accents).size() == 24);
  CHECK(lobby::CutName("a" + accents).size() == 23);
  CHECK(lobby::CutName("abc\xE2\x82\xAC", 5) == "abc"); // the euro sign is three bytes
}

TEST_CASE("lobby: our listing") {
  const auto listing = lobby::ListingOf("Ayla", 2, 4, kOurs, true);
  CHECK(listing.players == 2);
  CHECK(listing.max == 4);
  CHECK(listing.protocol == 53);
  CHECK(listing.game == kOurs.game);
  CHECK(listing.release == kOurs.release);
  CHECK(listing.expansion);
  CHECK(listing.name == "Ayla");
  CHECK(lobby::ListingOf(std::string(40, 'n'), 300, 4, kOurs, false).players == 255);
  CHECK(lobby::ListingOf(std::string(40, 'n'), 1, 4, kOurs, false).name.size() == 24);
}

TEST_CASE("lobby: whether a listed session can be joined") {
  auto session = Listed("K7Q2M9", "Ayla", 2);
  CHECK(lobby::FitOf(session, kOurs) == lobby::Fit::Joinable);
  session.listing.players = 4;
  CHECK(lobby::FitOf(session, kOurs) == lobby::Fit::Full);
  session.listing.max = 0;
  session.listing.players = 0;
  CHECK(lobby::FitOf(session, kOurs) == lobby::Fit::Full);
  session = Listed("K7Q2M9", "Ayla", 2);
  session.listing.expansion = false;
  CHECK(lobby::FitOf(session, kOurs) == lobby::Fit::NoExpansion);
  // Another protocol first: it decides whatever else differs.
  session.listing.game = {2, 50};
  CHECK(lobby::FitOf(session, kOurs) == lobby::Fit::OtherGame);
  session.listing.protocol = 52;
  session.listing.players = 4;
  CHECK(lobby::FitOf(session, kOurs) == lobby::Fit::OtherVersion);
}

TEST_CASE("lobby: the page's order") {
  auto older = Listed("AAAAAA", "Zed", 1);
  older.listing.protocol = 50;
  auto full = Listed("BBBBBB", "Bo", 4);
  auto noPl = Listed("CCCCCC", "Cy", 1);
  noPl.listing.expansion = false;
  const std::vector<net::ListedSession> all{older,
                                            full,
                                            noPl,
                                            Listed("DDDDDD", "dana", 1),
                                            Listed("EEEEEE", "Eli", 3),
                                            Listed("FFFFFF", "Dana", 1),
                                            Listed("GGGGGG", "Own", 2)};
  // Joinable first (the fuller first, then by name in any case, then code),
  // then full, another version, no Phantom Liberty; our own out.
  CHECK(Codes(lobby::Arrange(all, kOurs, "GGGGGG", 20)) ==
        std::vector<std::string>{"EEEEEE", "DDDDDD", "FFFFFF", "BBBBBB", "AAAAAA", "CCCCCC"});
  // At most `most`; no own code, nothing taken out.
  CHECK(Codes(lobby::Arrange(all, kOurs, "", 3)) ==
        std::vector<std::string>{"EEEEEE", "GGGGGG", "DDDDDD"});
  CHECK(lobby::Arrange({}, kOurs, "", 5).empty());
}

TEST_CASE("lobby: a refresh waits out the last one") {
  CHECK(lobby::RefreshNow(false, false, 0));
  CHECK_FALSE(lobby::RefreshNow(true, false, 100'000));
  CHECK_FALSE(lobby::RefreshNow(false, true, lobby::kRefreshEveryMs - 1));
  CHECK(lobby::RefreshNow(false, true, lobby::kRefreshEveryMs));
}
