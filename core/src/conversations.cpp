#include "tandem/conversations.hpp"

#include <algorithm>
#include <cctype>
#include <unordered_map>

namespace tandem::conversations {
namespace {
std::string Lower(std::string_view text) {
  std::string out(text);
  for (auto &c : out)
    c = c == '\\' ? '/' : static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
  return out;
}

std::string_view FirstWord(std::string_view text) { return text.substr(0, text.find('_')); }

struct Walker {
  std::unordered_map<std::uint32_t, const Node *> byId;

  // The nodes a node's sockets lead to (all, or those of one stamp).
  void After(const Node &node, std::vector<std::uint32_t> &out, int name = -1,
             int ordinal = -1) const {
    for (const auto &socket : node.outputs)
      if (name < 0 || (socket.name == name && socket.ordinal == ordinal))
        out.insert(out.end(), socket.to.begin(), socket.to.end());
  }

  // Whether anything from `starts` up to the next choice nodes (put in
  // `hubs`) writes the story.
  bool Walk(std::vector<std::uint32_t> todo, std::set<std::uint32_t> *hubs = nullptr) const {
    std::set<std::uint32_t> seen;
    bool writes = false;
    while (!todo.empty()) {
      const auto id = todo.back();
      todo.pop_back();
      const auto it = byId.find(id);
      if (it == byId.end() || !seen.insert(id).second)
        continue;
      const auto &node = *it->second;
      if (node.choice) {
        if (hubs)
          hubs->insert(id);
        continue;
      }
      writes = writes || node.writes;
      After(node, todo);
    }
    return writes;
  }
};
} // namespace

Verdict Classify(const Graph &graph) {
  Walker walker;
  std::vector<const Node *> choices;
  for (const auto &node : graph.nodes) {
    walker.byId.emplace(node.id, &node);
    if (node.choice)
      choices.push_back(&node);
  }
  std::ranges::sort(choices, {}, &Node::id);
  bool scene = walker.Walk(graph.entries);
  for (const auto *choice : choices)
    for (const auto &socket : choice->outputs)
      if (socket.name != 0)
        scene = walker.Walk(socket.to) || scene;

  struct Choice {
    Option option;
    bool writes{};
    std::set<std::uint32_t> hubs;
  };
  std::vector<Choice> options;
  for (const auto *choice : choices)
    for (std::uint16_t k = 0; k < choice->options; ++k) {
      Choice entry{.option = {choice->id, k}};
      std::vector<std::uint32_t> starts;
      walker.After(*choice, starts, 0, k);
      entry.writes = walker.Walk(starts, &entry.hubs);
      options.push_back(std::move(entry));
    }
  std::set<Option> closed;
  for (const auto &entry : options)
    if (entry.writes)
      closed.insert(entry.option);
  // An option leading only to hubs whose every option is closed is closed too.
  for (bool more = true; more;) {
    more = false;
    std::set<std::uint32_t> dead;
    for (const auto *choice : choices) {
      const auto own = [&](const Choice &entry) { return entry.option.node == choice->id; };
      const bool any = std::ranges::any_of(options, own);
      const bool all = std::ranges::all_of(options, [&](const Choice &entry) {
        return !own(entry) || closed.contains(entry.option);
      });
      if (any && all)
        dead.insert(choice->id);
    }
    for (const auto &entry : options)
      if (!entry.hubs.empty() && !closed.contains(entry.option) &&
          std::ranges::includes(dead, entry.hubs)) {
        closed.insert(entry.option);
        more = true;
      }
  }
  Verdict verdict;
  verdict.kind = scene ? Kind::Quest : closed.empty() ? Kind::Repeatable : Kind::Mixed;
  if (verdict.kind == Kind::Mixed)
    verdict.closed.assign(closed.begin(), closed.end());
  return verdict;
}

bool Writes(QuestNode node, bool storyFact, bool questEntry, bool pin) {
  switch (node) {
  case QuestNode::Fact:
    return storyFact;
  case QuestNode::Journal:
    return questEntry || !pin;
  case QuestNode::Call:
  case QuestNode::ItemChange:
  case QuestNode::Mappin:
  case QuestNode::Reward:
    return true;
  case QuestNode::Other:
  case QuestNode::Contact:
  case QuestNode::Item:
    break;
  }
  return false;
}

bool StoryType(std::int32_t type) { return type >= 0 && type <= 2; }

void Journal::Add(std::string_view path, std::int32_t type) {
  auto key = Lower(path);
  if (key.empty())
    return;
  if (StoryType(type)) {
    const auto slash = key.rfind('/');
    const auto word =
        FirstWord(std::string_view(key).substr(slash == std::string::npos ? 0 : slash + 1));
    if (!word.empty())
      m_storyWords.emplace(word);
  }
  m_quests.insert_or_assign(std::move(key), type);
}

std::int32_t Journal::QuestTypeOf(std::string_view path) const {
  auto key = Lower(path);
  for (;;) {
    if (const auto it = m_quests.find(key); it != m_quests.end())
      return it->second;
    const auto slash = key.rfind('/');
    if (slash == std::string::npos)
      return -1;
    key.resize(slash);
  }
}

bool Journal::StoryFact(std::string_view fact) const {
  const auto lower = Lower(fact);
  const auto word = FirstWord(lower);
  return !word.empty() && m_storyWords.contains(word);
}

bool MayRun(Kind kind, bool closedHere) {
  switch (kind) {
  case Kind::Repeatable:
    return true;
  case Kind::Mixed:
    return closedHere;
  case Kind::Quest:
    break;
  }
  return false;
}

std::string_view Name(Kind kind) {
  switch (kind) {
  case Kind::Repeatable:
    return "repeatable";
  case Kind::Mixed:
    return "mixed";
  case Kind::Quest:
    break;
  }
  return "a quest's";
}
} // namespace tandem::conversations
