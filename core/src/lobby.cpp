#include "tandem/lobby.hpp"

#include <algorithm>
#include <charconv>
#include <tuple>

namespace tandem::lobby {
namespace {
// The dot-separated parts of a version, each 0..255 (0 when missing or not
// a number that fits).
template <std::size_t N> std::array<std::uint8_t, N> Parts(std::string_view text) {
  std::array<std::uint8_t, N> out{};
  for (std::size_t i = 0; i < N && !text.empty(); ++i) {
    const auto dot = text.find('.');
    const auto part = text.substr(0, dot);
    unsigned value = 0;
    const auto [end, ec] = std::from_chars(part.data(), part.data() + part.size(), value);
    if (ec == std::errc{} && end == part.data() + part.size() && value <= 255)
      out[i] = static_cast<std::uint8_t>(value);
    text = dot == std::string_view::npos ? std::string_view{} : text.substr(dot + 1);
  }
  return out;
}

std::string Lower(std::string_view text) {
  std::string out(text);
  for (auto &c : out)
    if (c >= 'A' && c <= 'Z')
      c = static_cast<char>(c - 'A' + 'a');
  return out;
}
} // namespace

std::array<std::uint8_t, 2> GameOf(std::string_view patch) { return Parts<2>(patch); }
std::array<std::uint8_t, 3> ReleaseOf(std::string_view release) {
  // "0.4.0+2fa03ca": the release alone.
  return Parts<3>(release.substr(0, release.find('+')));
}

std::string GameText(const std::array<std::uint8_t, 2> &game) {
  return std::to_string(game[0]) + "." + std::to_string(game[1]);
}

std::string ReleaseText(const std::array<std::uint8_t, 3> &release) {
  return std::to_string(release[0]) + "." + std::to_string(release[1]) + "." +
         std::to_string(release[2]);
}

std::string CutName(std::string_view name, std::size_t bytes) {
  if (name.size() <= bytes)
    return std::string(name);
  std::size_t end = bytes;
  // Back to the first byte of a character (not a 10xxxxxx continuation).
  while (end > 0 && (static_cast<unsigned char>(name[end]) & 0xC0) == 0x80)
    --end;
  return std::string(name.substr(0, end));
}

net::RelayListing ListingOf(std::string_view name, std::size_t players, std::size_t max,
                            const Ours &ours, bool expansion) {
  net::RelayListing out;
  out.expansion = expansion;
  out.players = static_cast<std::uint8_t>(std::min<std::size_t>(players, 255));
  out.max = static_cast<std::uint8_t>(std::min<std::size_t>(max, 255));
  out.protocol = ours.protocol;
  out.game = ours.game;
  out.release = ours.release;
  out.name = CutName(name);
  return out;
}

Fit FitOf(const net::ListedSession &session, const Ours &ours) {
  const auto &listing = session.listing;
  if (listing.protocol != ours.protocol)
    return Fit::OtherVersion;
  if (listing.game != ours.game)
    return Fit::OtherGame;
  if (!listing.expansion)
    return Fit::NoExpansion;
  if (listing.max == 0 || listing.players >= listing.max)
    return Fit::Full;
  return Fit::Joinable;
}

std::vector<net::ListedSession> Arrange(std::vector<net::ListedSession> sessions, const Ours &ours,
                                        std::string_view ownCode, std::size_t most) {
  std::erase_if(sessions, [&](const auto &s) { return !ownCode.empty() && s.code == ownCode; });
  const auto key = [&](const net::ListedSession &s) {
    return std::make_tuple(static_cast<std::int32_t>(FitOf(s, ours)),
                           -static_cast<std::int32_t>(s.listing.players), Lower(s.listing.name),
                           s.code);
  };
  std::ranges::sort(sessions, [&](const auto &a, const auto &b) { return key(a) < key(b); });
  if (sessions.size() > most)
    sessions.resize(most);
  return sessions;
}

bool RefreshNow(bool busy, bool everDone, std::uint64_t sinceMs) {
  return !busy && (!everDone || sinceMs >= kRefreshEveryMs);
}
} // namespace tandem::lobby
