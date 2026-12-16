#include "tandem/bosses.hpp"

#include "tandem/records.hpp"

#include <algorithm>
#include <cmath>

namespace tandem::bosses {
Kind KindOf(bool chimera, bool cerberus, bool boss, bool maxtac) {
  if (chimera)
    return Kind::Chimera;
  if (cerberus)
    return Kind::Cerberus;
  if (boss)
    return Kind::Boss;
  if (maxtac)
    return Kind::MaxTac;
  return Kind::None;
}

std::string_view Name(Kind kind) {
  switch (kind) {
  case Kind::Boss:
    return "boss";
  case Kind::Chimera:
    return "chimera";
  case Kind::Cerberus:
    return "cerberus";
  case Kind::MaxTac:
    return "maxtac";
  case Kind::None:
    break;
  }
  return "";
}

bool Mirrors(const Effect &effect) {
  if (effect.beingHacked || effect.quickhack || effect.daemon || effect.interrupts)
    return false;
  // A damage tick's or a death's.
  constexpr std::string_view kNot[] = {"Bleeding", "Burning", "Electrocuted",
                                       "Poisoned", "Kill",    "SoftKill"};
  return std::ranges::find(kNot, effect.type) == std::end(kNot);
}

bool SameSet(std::span<const std::uint64_t> a, std::span<const std::uint64_t> b) {
  if (a.size() != b.size())
    return false;
  return std::ranges::all_of(a,
                             [&](std::uint64_t id) { return std::ranges::find(b, id) != b.end(); });
}

bool SameInts(std::span<const std::int32_t> a, std::span<const std::int32_t> b) {
  return std::ranges::equal(a, b);
}

Say SayState(std::span<const std::uint64_t> effects, std::span<const std::uint64_t> sentEffects,
             std::span<const std::int32_t> spots, std::span<const std::int32_t> sentSpots,
             float now, float sentAt) {
  Say out;
  out.changed = !SameSet(effects, sentEffects) || !SameInts(spots, sentSpots);
  out.say = out.changed || now - sentAt >= kSayEvery;
  return out;
}

bool WearReady(float wordHealth, float health, float now, float pendingSince) {
  return !(wordHealth >= 0.0f && std::fabs(health - wordHealth) > kWearHealth &&
           now - pendingSince < kWearWait);
}

Spot SpotFor(std::int32_t said, float here, bool dead) {
  if (said < 0 || dead)
    return Spot::Keep;
  if (said == 0)
    return Spot::Break;
  if (here > static_cast<float>(said) + 0.5f)
    return Spot::Lower;
  return Spot::Keep;
}

bool BarWanted(bool fighting, float distance, bool hostile, bool hidden) {
  return fighting && distance <= kBarRange && hostile && !hidden;
}

Bar BarFor(bool said, bool held, bool alive, bool fighting, float distance, bool hostile,
           bool hidden) {
  if (!alive && held)
    return Bar::End;
  const bool wanted = alive && BarWanted(fighting, distance, hostile, hidden);
  if (wanted == said)
    return Bar::Keep;
  return wanted ? Bar::Ask : Bar::End;
}

bool Hurt(float last, float now) { return last >= 0.0f && now < last - 0.5f; }

std::int32_t NearestFighting(const std::vector<bool> &fighting, std::span<const float> distances) {
  std::int32_t best = -1;
  float bestAt = kNearFight;
  for (std::size_t i = 0; i < fighting.size() && i < distances.size(); ++i) {
    if (fighting[i] && distances[i] < bestAt) {
      best = static_cast<std::int32_t>(i);
      bestAt = distances[i];
    }
  }
  return best;
}

std::uint32_t MainTarget(std::span<const std::uint32_t> players, std::span<const float> seconds) {
  std::uint32_t most = 0;
  float longest = 0.0f;
  for (std::size_t i = 0; i < players.size() && i < seconds.size(); ++i) {
    if (seconds[i] > longest) {
      longest = seconds[i];
      most = players[i];
    }
  }
  return most;
}

bool SpotCredit(std::uint32_t by, float now, float at) { return by != 0 && now - at < kSpotCredit; }

std::int32_t PhaseOf(std::span<const std::uint64_t> effects) {
  std::int32_t phase = 0;
  for (const auto id : effects)
    phase = std::max(phase, records::PhaseOf(id));
  return phase;
}

bool InSmasherView(float angleDegrees) { return std::fabs(angleDegrees) < kSmasherView; }

bool CerberusDetects(float detection) { return detection > 99.90f; }

bool CloakedSeen(bool cloaked, float detection) { return cloaked && detection >= 1.00f; }

bool NewAiEvent(std::span<const AiHeard> before, const AiHeard &heard) {
  const auto same = [&](const AiHeard &a) {
    return a.entity == heard.entity && a.name == heard.name;
  };
  const auto countOf = [&](std::uint64_t component) {
    return std::count_if(before.begin(), before.end(),
                         [&](const AiHeard &a) { return same(a) && a.component == component; });
  };
  // The events of that name already counted: the most any component heard.
  std::ptrdiff_t counted = 0;
  for (const auto &a : before)
    if (same(a))
      counted = std::max(counted, countOf(a.component));
  return countOf(heard.component) + 1 > counted;
}
bool PulseBook::Heard(std::uint64_t entity, std::uint64_t name, std::uint64_t nowUs) {
  const std::pair key{entity, name};
  const auto it = m_last.find(key);
  const bool pulse =
      it != m_last.end() && nowUs >= it->second && nowUs - it->second < kPulseWithinUs;
  m_last[key] = nowUs;
  if (m_last.size() > kMaxPulses)
    std::erase_if(m_last, [&](const auto &entry) {
      return entry.first != key && (nowUs < entry.second || nowUs - entry.second >= kPulseWithinUs);
    });
  return pulse;
}

bool PlaysAiEvent(bool firstWord, bool pulse) { return !(firstWord && pulse); }
} // namespace tandem::bosses
