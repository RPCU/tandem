#include "tandem/wording.hpp"

#include <vector>

namespace tandem::wording {
namespace {
// A sentence as its producer formats it ({}: a part), and which parts the
// translation shows as {1} and {2} (-1: none).
struct Row {
  std::string_view key;
  std::string_view pattern;
  int a{-1}, b{-1};
};

// Exact ones before the ones that begin with a part.
constexpr Row kRows[] = {
    // compat::RefusalForHost (who empty: "A player"), ExpansionRefusalForHost.
    {"Said-StrangerVersion",
     "A player could not join: their tandem speaks protocol {}, yours ({}) protocol {}: both "
     "players need the same tandem release"},
    {"Said-RefusedVersion",
     "{} could not join: their tandem ({}) speaks protocol {}, yours ({}) protocol {}: both "
     "players need the same tandem release",
     0, 1},
    {"Said-RefusedVersionNoBuild",
     "{} could not join: their tandem speaks protocol {}, yours ({}) protocol {}: both players "
     "need the same tandem release",
     0},
    {"Said-RefusedTheirExpansion",
     "{} could not join: their game has no Phantom Liberty (tandem needs the expansion on every "
     "player's game)",
     0},
    {"Said-RefusedOurExpansion",
     "{} could not join: your game has no Phantom Liberty (tandem needs the expansion on every "
     "player's game)",
     0},
    // compat::Differences.
    {"Said-DiffersBuild", "{} runs tandem {}, you run {}: install the same release on both games",
     0, 1},
    {"Said-DiffersGame", "{}'s game is version {}, yours is {}", 0, 1},
    {"Said-DiffersScriptsTweaks",
     "{}'s tandem scripts and tweaks differ from yours: install the whole release again on both "
     "games",
     0},
    {"Said-DiffersScripts",
     "{}'s tandem scripts differ from yours: install the whole release again on both games", 0},
    {"Said-DiffersTweaks",
     "{}'s tandem tweaks differ from yours: install the whole release again on both games", 0},
    // compat::Check's problems, compat::ExpansionProblem.
    {"Said-GameVersion",
     "This tandem is built for Cyberpunk 2077 patch {} ({}); this game is {}. Co-op is off: "
     "install the tandem release made for your game.",
     0, 2},
    {"Said-ModMissing", "{} is not installed ({}). tandem needs {} {} or newer. Co-op is off.", 0,
     3},
    {"Said-ModOld", "{} {} is too old: tandem needs {} or newer. Co-op is off.", 0, 2},
    {"Said-ScriptsMissing", "tandem's scripts are missing (r6/scripts/tandem): install the whole "
                            "release again. Co-op is off."},
    {"Said-TweaksMissing", "tandem's tweaks are missing (r6/tweaks/tandem): install the whole "
                           "release again. Co-op is off."},
    {"Said-ExpansionDisabled",
     "Phantom Liberty is owned but not installed or not enabled in this game. tandem needs it on "
     "every player's game (the items, vehicles and Relic perks a V brings only exist with it). "
     "Install and enable it. Co-op is off."},
    {"Said-ExpansionMissing",
     "This game does not have the Phantom Liberty expansion. tandem needs it on every player's "
     "game (the items, vehicles and Relic perks a V brings only exist with it). Co-op is off."},
    // Why a session could not start, or ended (session.cpp, relay.cpp, the
    // plugin's net thread).
    {"Reason-ListenPort", "could not listen on UDP port {}", 0},
    {"Reason-UnknownHost", "unknown host {}", 0},
    {"Reason-UnknownRelay", "unknown relay {}", 0},
    {"Reason-Socket", "could not create a UDP socket"},
    {"Reason-NeedsRelay", "a join code needs a relay (relay = host:port in tandem.ini)"},
    {"Reason-RelayError", "the relay refused us (error {})", 0},
    {"Reason-Ended", "the session ended"},
};

// The parts of `sentence` when it is `pattern`'s: each literal stretch in
// its place, each part not empty.
bool Parts(std::string_view pattern, std::string_view sentence,
           std::vector<std::string_view> &out) {
  out.clear();
  std::size_t at = 0; // in the sentence
  for (std::size_t from = 0;;) {
    const auto hole = pattern.find("{}", from);
    const auto literal = pattern.substr(from, hole == std::string_view::npos ? hole : hole - from);
    if (from == 0) {
      if (!sentence.starts_with(literal))
        return false;
      at = literal.size();
    } else if (hole == std::string_view::npos) {
      // The last stretch ends the sentence; the part before it is the rest.
      if (sentence.size() < at + literal.size() || !sentence.ends_with(literal))
        return false;
      const auto part = sentence.substr(at, sentence.size() - literal.size() - at);
      if (part.empty())
        return false;
      out.push_back(part);
      return true;
    } else {
      const auto next = literal.empty() ? std::string_view::npos : sentence.find(literal, at + 1);
      if (next == std::string_view::npos)
        return false;
      out.push_back(sentence.substr(at, next - at));
      at = next + literal.size();
    }
    if (hole == std::string_view::npos)
      return at == sentence.size();
    from = hole + 2;
  }
}
} // namespace

Said Of(std::string_view sentence) {
  std::vector<std::string_view> parts;
  for (const auto &row : kRows) {
    if (!Parts(row.pattern, sentence, parts))
      continue;
    const auto part = [&](int index) {
      return index >= 0 && static_cast<std::size_t>(index) < parts.size()
                 ? std::string(parts[static_cast<std::size_t>(index)])
                 : std::string();
    };
    return {std::string(row.key), part(row.a), part(row.b)};
  }
  return {};
}
} // namespace tandem::wording
