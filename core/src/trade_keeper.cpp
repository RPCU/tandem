#include "tandem/trade_keeper.hpp"

#include <algorithm>
#include <bit>
#include <utility>

namespace tandem::trade {
namespace {
void Mix(std::uint64_t &hash, std::uint64_t value) {
  for (int i = 0; i < 8; ++i) {
    hash ^= (value >> (8 * i)) & 0xFF;
    hash *= 1099511628211ull;
  }
}

Line *Find(Lines &lines, proto::TradeId id) {
  const auto it = std::ranges::find(lines, id, &Line::id);
  return it == lines.end() ? nullptr : &*it;
}

void Note(Lines &lines, const Line &line) {
  std::erase_if(lines, [&](const Line &l) { return l.id == line.id; });
  lines.push_back(line);
  if (lines.size() > kLinesKept)
    lines.erase(lines.begin());
}
} // namespace

bool Waiting::Add(const proto::TradeCommit &commit, std::uint64_t nowUs) {
  if (m_list.size() >= kMost ||
      std::ranges::any_of(m_list, [&](const One &one) { return one.commit.id == commit.id; }))
    return false;
  m_list.push_back({commit, nowUs});
  return true;
}

std::uint64_t SideHash(const proto::TradeOffer &side) {
  std::uint64_t hash = 14695981039346656037ull;
  Mix(hash, side.revision);
  Mix(hash, side.money);
  Mix(hash, side.asks);
  Mix(hash, side.items.size());
  for (const auto &item : side.items) {
    Mix(hash, item.item.record);
    Mix(hash, item.item.seed);
    Mix(hash, item.item.quantity);
    Mix(hash, item.stats.size());
    for (const auto &stat : item.stats) {
      Mix(hash, stat.stat);
      Mix(hash, std::bit_cast<std::uint32_t>(stat.value));
    }
    Mix(hash, item.parts.size());
    for (const auto &part : item.parts) {
      Mix(hash, part.slot);
      Mix(hash, part.record);
      Mix(hash, part.seed);
    }
  }
  return hash;
}

std::vector<std::uint64_t> Packed(const Lines &lines) {
  std::vector<std::uint64_t> words;
  for (const auto &line : lines) {
    words.push_back(line.id | std::uint64_t{line.applied} << 32);
    words.push_back(line.mine);
    words.push_back(line.theirs);
  }
  return words;
}

Lines Unpacked(const std::vector<std::uint64_t> &words) {
  Lines lines;
  for (std::size_t i = 0; i + 3 <= words.size() && lines.size() < kLinesKept; i += 3)
    if (words[i] >> 33 == 0)
      lines.push_back({.applied = (words[i] >> 32) != 0,
                       .id = static_cast<std::uint32_t>(words[i]),
                       .mine = words[i + 1],
                       .theirs = words[i + 2]});
  return lines;
}

std::vector<proto::Message> Keeper::Agree(std::vector<proto::Message> said,
                                          const proto::TradeOffer &held,
                                          const proto::TradeOffer &theirs, bool durable,
                                          Lines &lines) {
  if (said.empty())
    return said;
  m_agreed.insert(held.id);
  if (!durable)
    return said;
  Note(lines, {.id = held.id, .mine = SideHash(held), .theirs = SideHash(theirs)});
  m_said = std::move(said);
  m_saidId = held.id;
  m_saidSeq = 0;
  m_saidPosted = false;
  return {};
}

void Keeper::Posted(std::uint64_t seq) {
  // (A post that was refused is a write that failed: Written(0, false).)
  if (!m_said.empty() && !m_saidPosted) {
    m_saidPosted = true;
    m_saidSeq = seq;
  }
  if (!m_toAnswer.empty() && !m_answerPosted && seq != 0) {
    m_answerPosted = true;
    m_answerSeq = seq;
  }
}

std::uint64_t Keeper::Awaits() const {
  std::uint64_t seq = 0;
  if (!m_said.empty() && m_saidPosted)
    seq = m_saidSeq;
  if (!m_toAnswer.empty() && m_answerPosted)
    seq = seq == 0 ? m_answerSeq : std::min(seq, m_answerSeq);
  return seq;
}

Keeper::Step Keeper::Written(std::uint64_t seq, bool ok, const Seat &seat, Lines &lines) {
  Step step;
  if (!m_said.empty() && m_saidPosted && seq >= m_saidSeq) {
    auto said = std::exchange(m_said, {});
    // Taken back meanwhile (a changed table, our withdrawal, a close): the
    // host never hears it.
    const bool stands = seat.WeConfirmed() && seat.Holding() && seat.Held().id == m_saidId;
    if (stands && ok) {
      step.send = std::move(said);
    } else if (stands) {
      step.unsaid = true;
      m_agreed.erase(m_saidId);
      std::erase_if(lines, [&](const Line &l) { return l.id == m_saidId && !l.applied; });
    }
  }
  if (!m_toAnswer.empty() && m_answerPosted && seq >= m_answerSeq) {
    if (ok) {
      for (const auto id : std::exchange(m_toAnswer, {}))
        step.send.push_back(Answer(id));
    }
    // (Failed: the next write holds it too.)
    m_answerPosted = false;
  }
  return step;
}

Keeper::Judged Keeper::Judge(const proto::TradeCommit &commit, const Seat &seat,
                             proto::PlayerId you, bool ready, bool covers,
                             const Lines &lines) const {
  // What we hold for it: it gives exactly that.
  if (seat.Holding() && seat.Held().id == commit.id)
    return {Verdict::Apply};
  // Which side of the commit is ours, held with this very table?
  const auto line = std::ranges::find(lines, commit.id, &Line::id);
  const bool first = commit.first.player == you;
  const bool same = line != lines.end() &&
                    SideHash(first ? commit.first : commit.second) == line->mine &&
                    SideHash(first ? commit.second : commit.first) == line->theirs;
  // Our V is not the one its record says yet: this run's sets may speak of a
  // V a load undid, and the lines of its record may be on their way.
  if (!ready)
    return {same ? Verdict::Apply : Verdict::NotOurs, true};
  // Agreed in this run: its hold went back to our V (our session ended), or
  // away with its world, whose V has it again. As ever since, it stands.
  const bool ours = m_agreed.contains(commit.id);
  // Applied in our V, but a write that says so has not been made (it failed,
  // or the link was lost first): the host must keep it until one is, or a
  // crash now would leave our V as before it with nobody to say it again.
  const bool unkept = std::ranges::find(m_toAnswer, commit.id) != m_toAnswer.end();
  if (line == lines.end()) {
    if (m_done.contains(commit.id))
      return {.verdict = Verdict::Again, .unkept = unkept};
    if (!ours)
      return {Verdict::NotOurs};
    return covers ? Judged{Verdict::Apply} : Judged{.verdict = Verdict::NotOurs, .lacks = true};
  }
  // The line goes with the V in memory: it says more than this run's sets.
  if (!same)
    return {Verdict::NotOurs};
  if (line->applied)
    return {.verdict = Verdict::Again, .unkept = unkept};
  if (covers)
    return {Verdict::Apply};
  return {.verdict = Verdict::NotOurs, .lacks = true};
}

Keeper::Hold Keeper::JudgeHold(const proto::TradeCommit &commit, proto::PlayerId you, bool ready,
                               bool covers, bool hosts, const Lines &lines) const {
  if (!ready)
    return Hold::Wait;
  const auto line = std::ranges::find(lines, commit.id, &Line::id);
  const bool first = commit.first.player == you;
  const bool same = line != lines.end() &&
                    SideHash(first ? commit.first : commit.second) == line->mine &&
                    SideHash(first ? commit.second : commit.first) == line->theirs;
  if (line != lines.end() ? same && line->applied : m_done.contains(commit.id))
    return Hold::Again;
  if (!hosts && !(line != lines.end() ? same : m_agreed.contains(commit.id)))
    return Hold::NotOurs;
  return covers ? Hold::Hold : Hold::Lacks;
}

std::vector<proto::Message> Keeper::Applied(const proto::TradeCommit &commit, proto::PlayerId you,
                                            bool durable, Lines &lines) {
  m_done.insert(commit.id);
  if (!durable)
    return {Answer(commit.id)};
  const bool first = commit.first.player == you;
  Note(lines, {.applied = true,
               .id = commit.id,
               .mine = SideHash(first ? commit.first : commit.second),
               .theirs = SideHash(first ? commit.second : commit.first)});
  m_toAnswer.push_back(commit.id);
  m_answerPosted = false; // the write in hand may be older than this
  return {};
}

void Keeper::WorldGone() {
  m_said.clear();
  m_toAnswer.clear();
  m_answerPosted = m_saidPosted = false;
}

proto::Message Keeper::Answer(proto::TradeId id) {
  return proto::Trade{.id = id, .verb = proto::TradeVerb::Applied};
}

proto::Message Keeper::Refuse(proto::TradeId id, bool lacks) {
  return proto::Trade{.id = id,
                      .verb = proto::TradeVerb::Close,
                      .reason = lacks ? proto::TradeReason::Short : proto::TradeReason::Over};
}

void Keeper::TakenBack(proto::TradeId id, Lines &lines, proto::TradeReason reason) {
  if (reason == proto::TradeReason::Gone)
    return;
  m_agreed.erase(id);
  std::erase_if(lines, [&](const Line &l) { return l.id == id && !l.applied; });
}
} // namespace tandem::trade
