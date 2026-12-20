#pragma once

// The exception file (docs/architecture/story-coop.md, "The exception
// rule"): what of the story is told by name because no signal of the game
// tells it apart, as data. dist/exceptions.txt is shipped beside tandem.dll;
// tandem.ini's `exception =` adds lines. Never a list in code or a script.
//
//   KIND KEY VERDICT  # why; date; the research section of the failed attempt
//
//   moment   scene:PATH | phase:PATH | quest:TEXT   watch | play
//   phase    a .questphase resource path            world | activity | gig | story
//   actor    a word of a scene actor's name         private
//   contact  the start of a phone contact's id      host
//   scene    a .scene resource path                 private | public | home
//   interact a TweakDB record's name                host | allow
//
// Rules only: the plugin reads the file, hashes paths and asks its game
// whether an entry still resolves (the fallback `story exception stale`);
// tools/exceptions.py checks the shipped file against the game's data.

#include <cstdint>
#include <optional>
#include <span>
#include <string>
#include <string_view>
#include <vector>

namespace tandem::exceptions {
enum class Kind : std::uint8_t {
  Moment = 0,
  Phase = 1,
  Actor = 2,
  Contact = 3,
  Scene = 4,
  Interact = 5
};
inline constexpr std::size_t kKinds = 6;

struct Entry {
  Kind kind{};
  std::string key;     // as written (a path: lower case, backslashes)
  std::string verdict; // lower case, one of VerdictsOf(kind)
  // The line's comment: why, the date, the section (each "" when not said).
  std::string why, date, section;
  friend bool operator==(const Entry &, const Entry &) = default;
};

const char *NameOf(Kind kind);
// The verdicts a kind takes.
std::span<const std::string_view> VerdictsOf(Kind kind);
// A resource path as the lists compare it: lower case, backslashes.
std::string NormalPath(std::string_view path);

// One line. Blank lines and comments: nullopt, `error` empty; a line that is
// none of the kinds or verdicts above: nullopt, `error` says why.
std::optional<Entry> ParseLine(std::string_view line, std::string &error);

class List {
public:
  void Add(Entry entry);
  // A line added when it is an entry (false: `error` says why not; a blank
  // line or a comment adds nothing and is true).
  bool AddLine(std::string_view line, std::string &error);
  // Every entry of a kind dropped (tandem.ini's older private_actors
  // replaces the file's).
  void Drop(Kind kind);
  // One entry dropped (the running game cannot resolve it): true when it
  // was there.
  bool Remove(Kind kind, std::string_view key);
  const std::vector<Entry> &Entries() const { return m_entries; }
  std::size_t Size() const { return m_entries.size(); }
  // The keys of a kind with that verdict, in the file's order.
  std::vector<std::string> Keys(Kind kind, std::string_view verdict) const;
  // A key's verdict ("" when no entry of that kind has it; a path in any
  // case, either slash).
  std::string_view Of(Kind kind, std::string_view key) const;

private:
  std::vector<Entry> m_entries;
};

// A whole file's text. `errors`: one "line N: why" per line refused.
List Parse(std::string_view text, std::vector<std::string> *errors = nullptr);

// A phone contact whose calls and texts are the host's alone (story.md,
// "Calls and texts"): its id (a journal contact's last path segment, any
// case) starts with a `contact … host` key.
bool HostOnlyContact(const List &list, std::string_view contact);
} // namespace tandem::exceptions
