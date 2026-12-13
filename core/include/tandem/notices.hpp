// The HUD's warning line (docs/architecture/strings.md, "The warning
// line"): the game shows one message there, and a second one written while
// the first is up takes its place unread. `Line` gives each notice its time:
// what is said while another is up waits its turn. Plain values and a clock
// handed in: the plugin keeps one (`TandemNoticeLine`, degraded_natives.cpp),
// Text.reds asks it before it writes the game's message.

#pragma once

#include <cstddef>
#include <cstdint>
#include <deque>
#include <optional>
#include <string>

namespace tandem::notices {
// A notice on the line keeps it for its reading time (`ReadUs`): this long
// at least, longer for longer words, never past its own time.
inline constexpr std::uint64_t kReadUs = 2'500'000;
inline constexpr std::uint64_t kReadBaseUs = 1'000'000;
inline constexpr std::uint64_t kReadPerByteUs = 50'000;
// A notice up for less than this when a more important one takes the line
// is shown again after it.
inline constexpr std::uint64_t kGlanceUs = 1'000'000;
// No `Next` for this long: nothing would hand out what waits (no tick: a
// menu, a loading screen), so a notice is written at once, as before.
inline constexpr std::uint64_t kTickGapUs = 1'000'000;
// The most that wait; past it the oldest of the least important goes.
inline constexpr std::size_t kMost = 6;

struct Notice {
  std::string key; // Text.reds' key ("" when the text has none)
  std::string text;
  std::int32_t kind{}; // the game's SimpleMessageType, as it came
  float seconds{};
  std::int32_t importance{}; // TandemText.Importance: 0 news, 1, 2 asks or went wrong
};

enum class Said : std::uint8_t {
  Now,     // write it on the line
  Waits,   // `Next` hands it out
  Repeat,  // the line shows these very words: nothing to do
  Dropped, // too many wait, all at least as important
};

// How long `notice` keeps the line while others wait.
std::uint64_t ReadUs(const Notice &notice);

class Line {
public:
  Said Push(std::uint64_t nowUs, Notice notice);
  // The next notice to write, once the one on the line has had its time.
  std::optional<Notice> Next(std::uint64_t nowUs);
  std::size_t Waiting() const { return m_waiting.size(); }
  // A notice dropped by the last `Push` that answered Now or Waits (the one
  // that made room), for the log.
  const std::string &Lost() const { return m_lost; }
  void Clear();

private:
  void Show(std::uint64_t nowUs, const Notice &notice);
  bool Ticked(std::uint64_t nowUs) const;

  std::deque<Notice> m_waiting;
  Notice m_on;               // the one on the line (until m_freeUs)
  std::uint64_t m_shownUs{}; // when it went up
  std::uint64_t m_freeUs{};  // the line is free from then on
  std::uint64_t m_nextUs{};  // the last `Next`
  bool m_everNext{};
  std::string m_lost;
};
} // namespace tandem::notices
