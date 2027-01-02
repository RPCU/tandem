// What may pop up on the player's screen, and when (docs/architecture/
// strings.md, "Notices"). One rule for every message: its class and its
// family are a row of the table in notices.cpp, and `Line` shows one at a time,
// never in the way of a conversation, a cinematic, a fight or a screen.
// Plain values and a clock handed in: the plugin keeps one (`TandemNoticeLine`,
// degraded_natives.cpp); Text.reds says to it and draws what it hands out.

#pragma once

#include <cstddef>
#include <cstdint>
#include <deque>
#include <optional>
#include <span>
#include <string>
#include <string_view>
#include <vector>

namespace tandem::notices {
enum class Class : std::uint8_t {
  Quiet,  // the log and the co-op menu's status panel only
  Glance, // worth a glance: waits for a calm moment, dropped if none comes
  Reply,  // why what the player just did had no effect: now or never
  Offer,  // needs a press (its hint is in the game's hint bar meanwhile)
  Now,    // co-op cannot go on, or something would be lost: waits to be read
};

struct Rule {
  std::string_view key; // Text.reds' key
  Class klass{};
  // The newest of a family takes the place of the others, waiting or up
  // ("": the key alone). A Quiet one ends its family.
  std::string_view family{};
  bool each = false;  // one of the family for each player it is about
  bool stays = false; // still true after the session's end and a load
};
std::span<const Rule> Rules();
// The row of `key`; one without a row is Quiet.
Rule RuleOf(std::string_view key);

// What the player is in (`Line::Next`).
inline constexpr std::uint32_t kTalks = 1;    // a conversation, a phone call
inline constexpr std::uint32_t kFilm = 2;     // a cinematic, another's eyes
inline constexpr std::uint32_t kFights = 4;   // in combat
inline constexpr std::uint32_t kMenu = 8;     // a menu, a shop, the trade table
inline constexpr std::uint32_t kCovered = 16; // photo mode, a braindance, a trip
inline constexpr std::uint32_t kLoading = 32; // no V: a load
// What holds a notice of this class back.
std::uint32_t HeldBy(Class klass);
// The player's setting: 0 all, 1 no glances, 2 only what must be read or
// needs a press.
bool Wanted(Class klass, std::int32_t level);

// How long a notice is up: its words' reading time, within its class's.
std::uint64_t ShowUs(Class klass, std::string_view text);
// How long it may wait for its moment; what waited longer is past.
// `seconds`: an offer's own time.
std::uint64_t WaitUs(Class klass, float seconds);
// The same words about the same thing said again within this are dropped.
std::uint64_t RepeatUs(Class klass);

// The line is calm once nothing has held a glance or an offer for this long
// (a conversation's choices come and go).
inline constexpr std::uint64_t kCalmUs = 1'500'000;
// Between two notices.
inline constexpr std::uint64_t kGapUs = 500'000;
inline constexpr std::uint64_t kGlanceGapUs = 3'000'000;
// One up for less than this when another takes its place comes back after it.
inline constexpr std::uint64_t kSeenUs = 1'000'000;
// No `Next` for this long: no tick runs (a menu of a stopped world), so a Reply
// is shown at once.
inline constexpr std::uint64_t kTickGapUs = 1'000'000;
inline constexpr std::size_t kMost = 4;

struct Notice {
  std::string key;
  std::string text;
  std::string about;       // who or what ({1}): a family is kept for each
  float seconds{};         // an offer's time
  std::uint32_t session{}; // our player id when it was said (0: out of a session)
  std::uint64_t saidUs{};  // when it was said (Push sets it)
};

enum class Said : std::uint8_t {
  Quiet,  // in the log and the status panel only
  Hidden, // not by the player's setting
  Repeat, // said already
  Waits,  // `Next` hands it out
  Now,    // show it at once (`Next` is not called: no tick)
};

struct Shown {
  bool gone{}; // take ours off first
  bool has{};  // then show this one
  bool sound{};
  float seconds{};
  Notice what;
};

class Line {
public:
  Said Push(std::uint64_t nowUs, Notice notice, std::int32_t level = 0);
  // Every tick. `session`: our player id now (0: none); `holds`: what the
  // player is in (k* above).
  Shown Next(std::uint64_t nowUs, std::uint32_t session, std::uint32_t holds);
  // The reason of a family's offer (or what must be read) is over: gone,
  // waiting or up. Its Reply stays: it answers the press that ended it.
  void End(std::string_view family);
  // A tick with nothing waiting or up needs no `Next` (and its gathering).
  bool Idle(std::uint64_t nowUs);
  std::size_t Waiting() const { return m_waiting.size(); }
  // The keys the last Push or Next dropped unseen, for the log.
  const std::vector<std::string> &Dropped() const { return m_dropped; }
  void Clear();

private:
  struct Memory {
    std::string family, about, key, text;
    std::uint64_t atUs{};
  };
  void Show(std::uint64_t nowUs, const Notice &notice);
  void Forget(const Rule &rule, std::string_view about);

  std::deque<Notice> m_waiting;
  std::optional<Notice> m_on;
  bool m_endOn{};
  std::uint64_t m_shownUs{};
  std::uint64_t m_freeUs{}; // when the one up goes by itself
  std::uint64_t m_heldUs{}; // the last tick something held a glance back
  bool m_everHeld{};
  std::uint64_t m_nextUs{};
  bool m_everNext{};
  std::vector<Memory> m_said;
  std::vector<std::string> m_dropped;
};

// A small sign at the top of the screen for a state that holds: steady (a
// state that flaps for a moment neither shows nor hides it), and with `forUs` only
// told at its start, not again within `againUs`.
class Sign {
public:
  constexpr Sign(std::uint64_t afterUs, std::uint64_t leaveUs, std::uint64_t forUs,
                 std::uint64_t againUs)
      : m_afterUs(afterUs), m_leaveUs(leaveUs), m_forUs(forUs), m_againUs(againUs) {}
  bool Up(std::uint64_t nowUs, bool on);
  void Reset();

private:
  std::uint64_t m_afterUs, m_leaveUs, m_forUs, m_againUs;
  std::uint64_t m_sinceUs{};
  std::uint64_t m_upUs{};
  bool m_on{}, m_up{}, m_told{}, m_ever{};
};
// Nobody sees our V, in the host's story.
inline constexpr Sign kUnseenSign{3'000'000, 1'000'000, 5'000'000, 300'000'000};
// Somebody sees through our eyes: for as long as they do.
inline constexpr Sign kWatchedSign{1'500'000, 1'500'000, 0, 0};

// The story's line (brought beside the host, in its eyes): not the same one
// again within kCardUs.
inline constexpr std::uint64_t kCardUs = 45'000'000;
class Cards {
public:
  bool Due(std::uint64_t nowUs, std::string_view key);
  void Clear() { m_shown.clear(); }

private:
  std::vector<std::pair<std::string, std::uint64_t>> m_shown;
};
} // namespace tandem::notices
