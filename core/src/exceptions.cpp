#include "tandem/exceptions.hpp"

#include <algorithm>
#include <array>
#include <cctype>
#include <format>

namespace tandem::exceptions {
namespace {
using namespace std::string_view_literals;

constexpr std::array kMomentVerdicts{"watch"sv, "play"sv};
constexpr std::array kPhaseVerdicts{"world"sv, "activity"sv, "gig"sv, "story"sv};
constexpr std::array kActorVerdicts{"private"sv};
constexpr std::array kContactVerdicts{"host"sv};
constexpr std::array kSceneVerdicts{"private"sv, "public"sv, "home"sv};
constexpr std::array kInteractVerdicts{"host"sv, "allow"sv};
constexpr std::array kNames{"moment"sv, "phase"sv, "actor"sv, "contact"sv, "scene"sv, "interact"sv};

std::string_view Trim(std::string_view text) {
  while (!text.empty() && std::isspace(static_cast<unsigned char>(text.front())))
    text.remove_prefix(1);
  while (!text.empty() && std::isspace(static_cast<unsigned char>(text.back())))
    text.remove_suffix(1);
  return text;
}

std::string Lower(std::string_view text) {
  std::string out(text);
  std::ranges::transform(out, out.begin(),
                         [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
  return out;
}

// The next word of `line` (taken off it), "" at its end.
std::string_view Word(std::string_view &line) {
  line = Trim(line);
  const auto end = line.find_first_of(" \t");
  const auto word = line.substr(0, end);
  line = end == std::string_view::npos ? std::string_view{} : line.substr(end);
  return word;
}

// A key as the lists compare it: a path's case and slashes do not count.
std::string KeyOf(Kind kind, std::string_view key) {
  return kind == Kind::Phase || kind == Kind::Scene ? NormalPath(key) : std::string(key);
}
} // namespace

const char *NameOf(Kind kind) {
  const auto index = static_cast<std::size_t>(kind);
  return index < kNames.size() ? kNames[index].data() : "unknown";
}

std::span<const std::string_view> VerdictsOf(Kind kind) {
  switch (kind) {
  case Kind::Moment:
    return kMomentVerdicts;
  case Kind::Phase:
    return kPhaseVerdicts;
  case Kind::Actor:
    return kActorVerdicts;
  case Kind::Contact:
    return kContactVerdicts;
  case Kind::Scene:
    return kSceneVerdicts;
  case Kind::Interact:
    return kInteractVerdicts;
  }
  return {};
}

std::string NormalPath(std::string_view path) {
  std::string out = Lower(Trim(path));
  std::ranges::replace(out, '/', '\\');
  return out;
}

std::optional<Entry> ParseLine(std::string_view line, std::string &error) {
  error.clear();
  std::string_view note;
  if (const auto mark = line.find('#'); mark != std::string_view::npos) {
    note = Trim(line.substr(mark + 1));
    line = line.substr(0, mark);
  }
  line = Trim(line);
  if (line.empty())
    return std::nullopt;
  const auto kindWord = Lower(Word(line));
  const auto key = Word(line);
  const auto verdict = Lower(Word(line));
  if (key.empty() || verdict.empty() || !Trim(line).empty()) {
    error = "a line is `KIND KEY VERDICT  # why; date; section`";
    return std::nullopt;
  }
  const auto known = std::ranges::find(kNames, std::string_view{kindWord});
  if (known == kNames.end()) {
    error =
        std::format("unknown kind {} (moment, phase, actor, contact, scene or interact)", kindWord);
    return std::nullopt;
  }
  Entry entry{.kind = static_cast<Kind>(known - kNames.begin()), .verdict = verdict};
  const auto verdicts = VerdictsOf(entry.kind);
  if (std::ranges::find(verdicts, std::string_view{verdict}) == verdicts.end()) {
    std::string all;
    for (const auto one : verdicts)
      all += std::format("{}{}", all.empty() ? "" : " or ", one);
    error = std::format("a {} is {}, not {}", kindWord, all, verdict);
    return std::nullopt;
  }
  entry.key = KeyOf(entry.kind, key);
  // The comment's three parts; a date and a section are never the first.
  const auto first = note.find(';');
  entry.why = std::string(Trim(note.substr(0, first)));
  if (first != std::string_view::npos) {
    const auto rest = note.substr(first + 1);
    const auto second = rest.find(';');
    entry.date = std::string(Trim(rest.substr(0, second)));
    if (second != std::string_view::npos)
      entry.section = std::string(Trim(rest.substr(second + 1)));
  }
  return entry;
}

void List::Add(Entry entry) { m_entries.push_back(std::move(entry)); }

bool List::AddLine(std::string_view line, std::string &error) {
  if (auto entry = ParseLine(line, error)) {
    Add(std::move(*entry));
    return true;
  }
  return error.empty();
}

void List::Drop(Kind kind) {
  std::erase_if(m_entries, [&](const Entry &entry) { return entry.kind == kind; });
}

bool List::Remove(Kind kind, std::string_view key) {
  const auto wanted = KeyOf(kind, key);
  return std::erase_if(m_entries, [&](const Entry &entry) {
           return entry.kind == kind && entry.key == wanted;
         }) != 0;
}

std::vector<std::string> List::Keys(Kind kind, std::string_view verdict) const {
  std::vector<std::string> keys;
  for (const auto &entry : m_entries)
    if (entry.kind == kind && entry.verdict == verdict)
      keys.push_back(entry.key);
  return keys;
}

std::string_view List::Of(Kind kind, std::string_view key) const {
  const auto wanted = KeyOf(kind, key);
  for (const auto &entry : m_entries)
    if (entry.kind == kind && entry.key == wanted)
      return entry.verdict;
  return {};
}

List Parse(std::string_view text, std::vector<std::string> *errors) {
  List list;
  int number = 0;
  // A UTF-8 byte order mark (an editor's "UTF-8 with BOM") is no part of
  // the first line.
  if (text.starts_with("\xEF\xBB\xBF"))
    text.remove_prefix(3);
  while (!text.empty()) {
    const auto end = text.find('\n');
    auto line = text.substr(0, end);
    text = end == std::string_view::npos ? std::string_view{} : text.substr(end + 1);
    ++number;
    if (!line.empty() && line.back() == '\r')
      line.remove_suffix(1);
    std::string error;
    if (!list.AddLine(line, error) && errors)
      errors->push_back(std::format("line {}: {}", number, error));
  }
  return list;
}

bool HostOnlyContact(const List &list, std::string_view contact) {
  const auto id = Lower(contact);
  for (const auto &entry : list.Entries())
    if (entry.kind == Kind::Contact && entry.verdict == "host" && !entry.key.empty() &&
        id.starts_with(Lower(entry.key)))
      return true;
  return false;
}
} // namespace tandem::exceptions
