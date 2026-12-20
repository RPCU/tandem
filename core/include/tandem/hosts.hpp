#pragma once

// Where to join: what a player types in the co-op menu ("host" or
// "host:port") and the hosts recently joined, which the plugin keeps in a
// file next to the DLL (one per line, newest first).

#include <cstddef>
#include <cstdint>
#include <optional>
#include <string>
#include <string_view>
#include <vector>

namespace tandem::hosts {
struct Target {
  std::string address; // an IPv4 or IPv6 address (no brackets) or a host name, lower case
  std::uint16_t port{};

  bool operator==(const Target &) const = default;
};

// Why a typed address is not one to join.
enum class Problem {
  None,
  Empty,
  Port, // not 1 to 65535
  Name, // not a host name, an IPv4 address nor an IPv6 one
};

struct Checked {
  std::optional<Target> target;
  Problem problem{Problem::None};
};

// "address" (on defaultPort) or "address:port", spaces around trimmed. The
// address is a host name (labels of letters, digits, '-' and '_', 1 to 63
// characters, no '-' at either end), a dotted IPv4 address, or an IPv6 one
// ("[fd7a::1]:27450", "[fd7a::1]", or bare "fd7a::1" on defaultPort; the
// session's socket shim speaks IPv6, session.md).
Checked Check(std::string_view text, std::uint16_t defaultPort);
// Check's target alone.
std::optional<Target> Parse(std::string_view text, std::uint16_t defaultPort);
// The problem as a word for the scripts: "", "empty", "port", "name".
std::string_view ProblemWord(Problem problem);
std::string Format(const Target &target); // "address:port", "[IPv6]:port"

struct Recent {
  Target target;    // joined by address; empty for a join code
  std::string name; // the host's player name, as last seen (may be empty)
  // Joined by this join code ("K7Q2M9", normalized): the host's last one,
  // the same next time only when the relay keeps it; known by its name.
  std::string code;
  // The host's ID on the relay (32 hex digits, its proto::HostCard), once
  // it said it: the Join list asks whether it is online, and joins by it.
  std::string hostId;
  // The host's seal key (64 hex digits, tandem/seal.hpp), proven at a join:
  // pinned for the next join by ID or by address; "" none yet, or forgotten.
  std::string sealKey;

  bool operator==(const Recent &) const = default;
};

inline constexpr std::size_t kMaxRecent = 8;

// The file's text: "address:port name" or "code:K7Q2M9 name" per line,
// after "id:HEX " when the host's ID is known and "seal:HEX " when its seal
// key is; bad lines are skipped.
std::vector<Recent> ParseRecent(std::string_view text);
std::string FormatRecent(const std::vector<Recent> &list);
// `target` first: an older entry for it is dropped (its name kept when the
// new one is empty), and the list is cut to kMaxRecent.
void Remember(std::vector<Recent> &list, const Target &target, std::string name);
// A host joined by a join code, first: known by its name (a code changes from
// session to session), so an older code entry of that name (any case) is
// dropped. No name: nothing to remember it by.
void RememberCode(std::vector<Recent> &list, std::string code, std::string name);
// The host's ID heard: kept on its entry (by address, or a code entry by
// name). False: no entry is that host's.
bool NoteHostId(std::vector<Recent> &list, const std::optional<Target> &target,
                std::string_view name, std::string hostId);
// Joined by the host's ID: its entry first, its name as last seen.
void RememberById(std::vector<Recent> &list, std::string_view hostId, std::string name);

// What campaigns.txt knows a recent host by (campaigns.hpp): its ID once it
// said it ("id:HEX"), else its address ("address:port"), else, joined by a
// code, its name ("name:NAME").
std::string KeyOf(const Recent &recent);
// The key of what the co-op menu joins (a join code as typed, or
// "address:port"): an address is its own key; a code, the recent host's
// that came with it (its code, any case, dashes dropped; "" when none did).
std::string KeyOfTarget(const std::vector<Recent> &list, std::string_view target);

// How this guest joins its host (the session chosen).
struct Joined {
  std::string hostId;   // a recent host's ID, joined by it; "" else
  std::string joinCode; // the join code; "" else
  Target address;       // tandem.ini's or the menu's address
};

// What the host's welcome (its PlayerJoined, its name known by then) keeps:
// its recent entry, by which way, and the key our V is noted for.
struct Welcome {
  enum class Entry { None, ById, ByAddress, ByCode };
  Entry entry{Entry::None};
  std::string key; // campaigns.txt's ("": none to note)

  bool operator==(const Welcome &) const = default;
};
// By its ID when joined by it, else by address when no code; by a code only
// with the host's name (nothing to know it by else).
Welcome WelcomedBy(const Joined &joined, std::string_view hostName);
// The host's card heard (its ID): the recent entry to keep it on, by
// address when joined by address (else by the host's name, NoteHostId).
std::optional<Target> CardTarget(const Joined &joined);

// The host's seal key pinned for this join (net::SealOptions::pinned): its
// entry's, by ID when joined by it, else by address when no code; "" for a
// code (its host is not known before the welcome) or an entry with none.
std::string PinOf(const std::vector<Recent> &list, const Joined &joined);
// The host's seal key proven at the join, kept on the entry of the way we
// came (WelcomedBy's: by ID, by address, by a code's host name). False: no
// such entry, or not a key (64 hex digits).
bool NoteSealKey(std::vector<Recent> &list, const Joined &joined, std::string_view hostName,
                 std::string key);
// The co-op menu forgets a host's key (KeyOf's `key`): its next join learns
// it again. False: no entry of that key had one.
bool ForgetSealKey(std::vector<Recent> &list, std::string_view key);
} // namespace tandem::hosts
