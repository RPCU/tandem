#include "tandem/loot.hpp"

#include <algorithm>
#include <iterator>

namespace tandem::loot {
namespace {
bool Same(const proto::ItemStack &item, std::uint64_t record, std::uint32_t seed) {
  return item.record == record && item.seed == seed;
}
} // namespace

std::uint32_t Count(const Stacks &stacks, std::uint64_t record, std::uint32_t seed) {
  std::uint32_t count = 0;
  for (const auto &stack : stacks)
    if (Same(stack.item, record, seed))
      count += stack.item.quantity;
  return count;
}

void Add(Stacks &into, const proto::LootStack &stack) {
  if (stack.item.quantity == 0)
    return;
  for (auto &known : into)
    if (Same(known.item, stack.item.record, stack.item.seed)) {
      known.item.quantity += stack.item.quantity;
      if (known.stats.empty())
        known.stats = stack.stats;
      return;
    }
  into.push_back(stack);
}

std::uint32_t Remove(Stacks &from, std::uint64_t record, std::uint32_t seed,
                     std::uint32_t quantity) {
  std::uint32_t removed = 0;
  for (auto &stack : from) {
    if (!Same(stack.item, record, seed))
      continue;
    const auto take = std::min(quantity - removed, stack.item.quantity);
    stack.item.quantity -= take;
    removed += take;
  }
  std::erase_if(from, [](const auto &stack) { return stack.item.quantity == 0; });
  return removed;
}

Stacks Beyond(const Stacks &of, const Stacks &than) {
  auto left = of;
  for (const auto &stack : than)
    Remove(left, stack.item.record, stack.item.seed, stack.item.quantity);
  return left;
}

// ---- the host's record ----

Book::Heard Book::Offer(const proto::LootList &list, proto::PlayerId from, bool ours) {
  const bool body =
      (list.flags & proto::kLootBody) != 0 || list.what.kind != proto::LootKind::Placed;
  // Who decides of it: our world's containers are ours, a body its owner's.
  const bool decides = body ? (list.flags & proto::kLootOwn) != 0 : ours;
  const auto it = m_lists.find(list.what);
  if (list.flags & proto::kLootAdd) {
    if (it == m_lists.end() || !decides || list.stacks.empty())
      return Heard::Ignored;
    for (const auto &stack : list.stacks)
      if (it->second.stacks.size() < proto::kMaxLootStacks ||
          Count(it->second.stacks, stack.item.record, stack.item.seed) > 0)
        Add(it->second.stacks, stack);
    return Heard::Changed;
  }
  if (it != m_lists.end()) {
    m_asked[list.what].askers.insert(from);
    if (!it->second.anew || !ours)
      return Heard::Listed;
    // Our world after our load: as our save has it, less what guests have.
    auto &known = it->second;
    known.anew = false;
    known.stacks.clear();
    for (const auto &stack : list.stacks)
      Add(known.stacks, stack);
    known.stacks = Beyond(known.stacks, known.guests);
    return Heard::Changed;
  }
  if (decides || (list.flags & proto::kLootInsist)) {
    Adopt(list, from);
    m_asked[list.what].askers.insert(from);
    return Heard::Listed;
  }
  auto asked = m_asked.find(list.what);
  if (asked == m_asked.end()) {
    if (m_asked.size() >= kMaxAsked)
      m_asked.erase(m_asked.begin());
    asked = m_asked.emplace(list.what, Asked{.offer = list, .by = from, .askers = {}}).first;
  }
  asked->second.askers.insert(from);
  return body ? Heard::Waits : Heard::AskOurGame;
}

bool Book::Absent(const proto::LootKey &what) {
  const auto asked = m_asked.find(what);
  if (asked == m_asked.end() || asked->second.askers.empty())
    return false;
  if (!m_lists.contains(what))
    Adopt(asked->second.offer, asked->second.by);
  return true;
}

std::set<proto::PlayerId> Book::TakeAskers(const proto::LootKey &what) {
  const auto asked = m_asked.find(what);
  if (asked == m_asked.end())
    return {};
  auto askers = std::move(asked->second.askers);
  m_asked.erase(asked);
  return askers;
}

const Stacks *Book::Find(const proto::LootKey &what) const {
  const auto it = m_lists.find(what);
  return it == m_lists.end() ? nullptr : &it->second.stacks;
}

void Book::Adopt(const proto::LootList &list, proto::PlayerId by) {
  if (m_lists.size() >= kMaxListed) {
    auto oldest = m_lists.end();
    for (auto it = m_lists.begin(); it != m_lists.end(); ++it)
      if (oldest == m_lists.end() || std::pair{it->second.touched, it->second.order} <
                                         std::pair{oldest->second.touched, oldest->second.order})
        oldest = it;
    m_lists.erase(oldest);
  }
  List entry{.stacks = {},
             .by = by,
             .order = m_next++,
             .body =
                 (list.flags & proto::kLootBody) != 0 || list.what.kind != proto::LootKind::Placed,
             .guests = {},
             .last = {}};
  for (const auto &stack : list.stacks)
    Add(entry.stacks, stack);
  m_lists[list.what] = std::move(entry);
}

proto::LootTaken Book::Claim(const proto::LootTaken &claim, bool ours) {
  auto answer = claim;
  answer.refused = 0;
  const auto it = m_lists.find(claim.what);
  // A list we have no more (our load's, the oldest of a long night): its
  // taker keeps it, nobody is known to have it.
  if (it == m_lists.end())
    return answer;
  auto &list = it->second;
  const std::pair item{claim.item.record, claim.item.seed};
  answer.item.quantity = Remove(list.stacks, item.first, item.second, claim.item.quantity);
  answer.refused = claim.item.quantity - answer.item.quantity;
  list.touched = true;
  if (answer.item.quantity > 0) {
    list.last[item] = claim.taker;
    if (!ours)
      Add(list.guests, {.item = answer.item, .stats = {}});
  } else {
    const auto last = list.last.find(item);
    answer.taker = last == list.last.end() ? proto::kNoPlayer : last->second;
  }
  return answer;
}

void Book::OurWorldAnew(proto::PlayerId us) {
  // (A guest's own NPCs still lie in its world, which did not load.)
  std::erase_if(m_lists, [&](const auto &entry) {
    return entry.second.body &&
           (entry.second.by == us || entry.first.kind == proto::LootKind::Placed ||
            entry.first.kind == proto::LootKind::DropOfPlaced);
  });
  for (auto &[what, list] : m_lists)
    list.anew = !list.body;
  m_asked.clear();
}

void Book::Clear() {
  m_lists.clear();
  m_asked.clear();
}

// ---- rules ----

LookNow LookAt(float metres, bool settled) {
  if (!(metres <= (settled ? kLookRange : kAskRange)))
    return LookNow::No;
  return metres <= kReach ? LookNow::Near : LookNow::Yes;
}

float FellFrom(bool held, bool ammo, float metres, float sinceFall) {
  if (!(sinceFall >= 0.f && sinceFall <= 4.f))
    return -1.f;
  // The very item it held, wherever it flew; ammunition has no name: what
  // fell beside it.
  if (held)
    return metres <= 15.f ? metres * 0.01f : -1.f;
  return ammo && metres <= 4.f ? 1.f + metres : -1.f;
}

// ---- our game's side ----

void Shelf::Begin(std::uint64_t nowUs, bool host) {
  m_host = host;
  m_far.clear();
  m_farChanged = false;
  m_places.clear();
  m_words.clear();
  m_backs.clear();
  // Taken as the line was cut: nobody heard, and the host's list still has it.
  if (nowUs - m_endedUs <= kOwedUs)
    for (const auto &[what, claim] : m_owed) {
      At(what).claims.push_back(claim);
      m_words.push_back(
          proto::LootTaken{.what = what, .item = claim.item, .refused = 0, .taker = 0});
    }
  m_owed.clear();
}

void Shelf::End(std::uint64_t nowUs) {
  m_owed.clear();
  for (const auto &[what, place] : m_places)
    for (const auto &claim : place.claims)
      m_owed.emplace_back(what, claim);
  m_endedUs = nowUs;
  m_far.clear();
  m_farChanged = false;
  m_places.clear();
  m_words.clear();
  m_backs.clear();
}

void Shelf::NewWorld() {
  // (Our new world's save is from before what guests took since.)
  m_farChanged = !m_far.empty();
  for (auto &[what, place] : m_places) {
    // (Claims under way are answered all the same.)
    auto claims = std::move(place.claims);
    place = {};
    place.claims = std::move(claims);
  }
}

void Shelf::KeepFar(const proto::LootKey &what, Stacks stacks, bool taken) {
  if (!m_host || what.kind != proto::LootKind::Placed)
    return;
  auto it = m_far.find(what);
  if (it == m_far.end()) {
    if (m_far.size() >= kMaxPlaces)
      return;
    it = m_far.emplace(what, FarList{}).first;
  }
  it->second.stacks = std::move(stacks);
  it->second.taken = it->second.taken || taken;
  m_farChanged = m_farChanged || it->second.taken;
}

std::vector<std::uint64_t> Shelf::Far() const {
  std::vector<std::uint64_t> flat;
  std::size_t things = 0;
  for (const auto &[what, list] : m_far) {
    if (!list.taken || ++things > kMaxFar)
      continue;
    flat.push_back(what.id);
    flat.push_back(list.stacks.size());
    for (const auto &stack : list.stacks) {
      flat.push_back(stack.item.record);
      flat.push_back(std::uint64_t{stack.item.seed} << 32 | stack.item.quantity);
    }
  }
  return flat;
}

void Shelf::SetFar(const std::vector<std::uint64_t> &far) {
  for (std::size_t i = 0; i + 1 < far.size();) {
    const proto::LootKey what{proto::LootKind::Placed, far[i]};
    const auto stacks = far[i + 1];
    i += 2;
    if (what.id == 0 || stacks > proto::kMaxLootStacks || i + stacks * 2 > far.size())
      return; // no list of ours
    Stacks list;
    for (std::uint64_t s = 0; s < stacks; ++s, i += 2)
      if (far[i] != 0)
        Add(list, {.item = {far[i], static_cast<std::uint32_t>(far[i + 1] >> 32),
                            static_cast<std::uint32_t>(far[i + 1])},
                   .stats = {}});
    KeepFar(what, std::move(list), true);
  }
  m_farChanged = false;
}

bool Shelf::OfferFar(const proto::LootKey &what) {
  const auto it = m_far.find(what);
  if (it == m_far.end())
    return false;
  m_words.push_back(proto::LootList{.what = what, .flags = 0, .stacks = it->second.stacks});
  return true;
}

Shelf::Place &Shelf::At(const proto::LootKey &what) {
  if (!m_places.contains(what) && m_places.size() >= kMaxPlaces) {
    auto oldest = m_places.end();
    for (auto it = m_places.begin(); it != m_places.end(); ++it)
      if (it->second.claims.empty() &&
          (oldest == m_places.end() || it->second.seenUs < oldest->second.seenUs))
        oldest = it;
    if (oldest != m_places.end())
      m_places.erase(oldest);
  }
  return m_places[what];
}

Stacks Shelf::Mirror(Place &place, const std::vector<Held> &held) {
  Stacks mirror;
  for (const auto &item : held) {
    auto stack = item.stack;
    for (const auto &alias : place.aliases)
      if (Same(stack.item, alias.record, alias.ours)) {
        stack.item.seed = alias.lists;
        break;
      }
    if (item.everyones)
      place.everyones.insert(stack.item.record);
    Add(mirror, stack);
  }
  // (Its stats are read once: NeedsStats.)
  for (auto &stack : mirror)
    for (const auto &before : place.mirror)
      if (stack.stats.empty() && Same(before.item, stack.item.record, stack.item.seed))
        stack.stats = before.stats;
  return mirror;
}

std::uint32_t Shelf::OurSeed(const Place &place, std::uint64_t record, std::uint32_t seed) {
  for (const auto &alias : place.aliases)
    if (alias.record == record && alias.lists == seed)
      return alias.ours;
  return seed;
}

void Shelf::Claim(const proto::LootKey &what, Place &place, const proto::ItemStack &item,
                  std::uint32_t ourSeed, bool everyones) {
  place.claims.push_back({.item = item, .ourSeed = ourSeed, .everyones = everyones});
  m_words.push_back(proto::LootTaken{.what = what, .item = item, .refused = 0, .taker = 0});
}

std::vector<Shelf::Want> Shelf::See(const Look &look, const std::vector<Held> &held) {
  auto &place = At(look.what);
  const bool fresh = !place.mirrored || look.nowUs - place.seenUs > kFreshUs;
  place.seenUs = look.nowUs;
  place.loose = look.loose;
  place.body = look.body;
  const auto now = Mirror(place, held);
  const auto took = !fresh && look.inReach ? Beyond(place.mirror, now) : Stacks{};
  const std::uint8_t flags = static_cast<std::uint8_t>((look.own ? proto::kLootOwn : 0) |
                                                       (look.body ? proto::kLootBody : 0));

  if (!place.listed) {
    for (const auto &stack : took)
      place.early.push_back({.item = stack.item,
                             .ourSeed = stack.item.seed,
                             .everyones = place.everyones.contains(stack.item.record)});
    place.mirror = now;
    place.mirrored = true;
    if (place.asks > 0 && look.nowUs - place.askedUs < kAgainUs)
      return {};
    if (place.asks == 0)
      place.firstAskedUs = look.nowUs;
    place.askedUs = look.nowUs;
    proto::LootList ask{
        .what = look.what,
        .flags = static_cast<std::uint8_t>(flags | (place.asks > 0 ? proto::kLootInsist : 0)),
        .stacks = now};
    // (As it was before our V took from it: what it took is claimed next.)
    for (const auto &taken : place.early)
      Add(ask.stacks, {.item = taken.item, .stats = {}});
    // What guests left of it while our world had it not.
    if (const auto far = m_far.find(look.what); far != m_far.end())
      ask.stacks = far->second.stacks;
    if (ask.stacks.size() > proto::kMaxLootStacks)
      ask.stacks.resize(proto::kMaxLootStacks);
    ++place.asks;
    m_words.push_back(std::move(ask));
    return {};
  }

  for (const auto &stack : took) {
    const auto seed = OurSeed(place, stack.item.record, stack.item.seed);
    Claim(look.what, place, stack.item, seed, place.everyones.contains(stack.item.record));
    Remove(place.known, stack.item.record, stack.item.seed, stack.item.quantity);
  }
  if (look.own && !fresh) {
    // Our world put something in it (a quest): in everyone's.
    auto came = Beyond(now, place.mirror);
    // (Something of the list our copy had not, there at last: no news.)
    const auto late = Beyond(came, Beyond(came, place.lack));
    came = Beyond(came, late);
    place.lack = Beyond(place.lack, late);
    if (!came.empty()) {
      for (const auto &stack : came)
        Add(place.known, stack);
      m_words.push_back(proto::LootList{.what = look.what,
                                        .flags = static_cast<std::uint8_t>(flags | proto::kLootAdd),
                                        .stacks = came});
    }
  }
  std::vector<Want> wants;
  for (const auto &stack : Beyond(Beyond(place.known, now), place.lack))
    wants.push_back({.how = Want::How::Give, .stack = stack, .ourSeed = stack.item.seed});
  for (const auto &stack : Beyond(now, place.known))
    wants.push_back({.how = Want::How::Take,
                     .stack = stack,
                     .ourSeed = OurSeed(place, stack.item.record, stack.item.seed)});
  for (const auto &stamp : std::exchange(place.stamps, {}))
    for (const auto &stack : place.known)
      if (Same(stack.item, stamp.record, stamp.lists) && !stack.stats.empty())
        wants.push_back({.how = Want::How::Stamp, .stack = stack, .ourSeed = stamp.ours});
  place.mirror = now;
  place.mirrored = true;
  place.applied = true;
  // Our world's copy holds it now, and so does our save.
  if (const auto far = m_far.find(look.what); far != m_far.end()) {
    m_farChanged = m_farChanged || far->second.taken;
    m_far.erase(far);
  }
  return wants;
}

void Shelf::Settled(const proto::LootKey &what, const std::vector<Held> &held) {
  const auto it = m_places.find(what);
  if (it == m_places.end())
    return;
  auto &place = it->second;
  place.mirror = Mirror(place, held);
  place.lack = Beyond(place.known, place.mirror);
}

void Shelf::Hear(const proto::LootList &list) {
  const auto it = m_places.find(list.what);
  // One we never asked about: asked when our V comes near.
  if (it == m_places.end() || (!it->second.listed && it->second.asks == 0)) {
    KeepFar(list.what, list.stacks, false);
    return;
  }
  auto &place = it->second;
  place.listed = true;
  place.applied = false;
  place.known.clear();
  place.lack.clear();
  for (const auto &stack : list.stacks)
    Add(place.known, stack);
  if (place.loose) {
    // The same thing lies there in every game: known by its record, whatever
    // seed our world made it with.
    const auto alias = [&](const proto::ItemStack &ours) {
      if (Count(place.known, ours.record, ours.seed) > 0)
        return;
      for (const auto &stack : place.known)
        if (stack.item.record == ours.record &&
            std::ranges::none_of(place.aliases, [&](const Alias &known) {
              return known.record == ours.record &&
                     (known.ours == ours.seed || known.lists == stack.item.seed);
            })) {
          const Alias made{ours.record, ours.seed, stack.item.seed};
          place.aliases.push_back(made);
          place.stamps.push_back(made);
          return;
        }
    };
    for (const auto &stack : place.mirror)
      alias(stack.item);
    for (const auto &taken : place.early)
      alias(taken.item);
    for (const auto &made : place.aliases) {
      for (auto &stack : place.mirror)
        if (Same(stack.item, made.record, made.ours))
          stack.item.seed = made.lists;
      for (auto &taken : place.early)
        if (Same(taken.item, made.record, made.ours))
          taken.item.seed = made.lists;
    }
  }
  // Our claims the host had not heard as it said this.
  for (const auto &claim : place.claims)
    Remove(place.known, claim.item.record, claim.item.seed, claim.item.quantity);
  // What our V took before this came: a claim if it was the list's, never
  // ours otherwise.
  for (auto taken : std::exchange(place.early, {})) {
    const auto wanted = taken.item.quantity;
    const auto had = Remove(place.known, taken.item.record, taken.item.seed, wanted);
    if (had > 0) {
      auto item = taken.item;
      item.quantity = had;
      Claim(list.what, place, item, taken.ourSeed, taken.everyones);
    }
    if (had < wanted && !taken.everyones)
      m_backs.push_back({.what = list.what,
                         .item = {taken.item.record, taken.ourSeed, wanted - had},
                         .winner = proto::kNoPlayer});
  }
}

void Shelf::Hear(const proto::LootTaken &taken, proto::PlayerId you) {
  const bool answers = taken.item.quantity == 0 || (taken.taker == you && you != proto::kNoPlayer);
  const auto it = m_places.find(taken.what);
  if (it == m_places.end() || (!it->second.listed && it->second.asks == 0 && !answers)) {
    if (const auto far = m_far.find(taken.what); far != m_far.end()) {
      auto left = far->second.stacks;
      Remove(left, taken.item.record, taken.item.seed, taken.item.quantity);
      KeepFar(taken.what, std::move(left), true);
    }
    return;
  }
  auto &place = it->second;
  if (answers) {
    const auto claim = std::ranges::find_if(place.claims, [&](const Claimed &made) {
      return Same(made.item, taken.item.record, taken.item.seed) &&
             made.item.quantity == taken.item.quantity + taken.refused;
    });
    if (claim == place.claims.end())
      return;
    if (taken.refused > 0 && !claim->everyones)
      m_backs.push_back({.what = taken.what,
                         .item = {claim->item.record, claim->ourSeed, taken.refused},
                         .winner = taken.taker == you ? proto::kNoPlayer : taken.taker});
    place.claims.erase(claim);
    return;
  }
  if (!place.listed)
    return; // the list on its way has it
  Remove(place.known, taken.item.record, taken.item.seed, taken.item.quantity);
  place.applied = false;
  if (!place.body)
    KeepFar(taken.what, place.known, true);
}

Shelf::State Shelf::StateOf(const proto::LootKey &what) const {
  const auto it = m_places.find(what);
  if (it == m_places.end() || (!it->second.listed && it->second.asks == 0))
    return State::Unknown;
  if (it->second.listed)
    return State::Listed;
  return it->second.asks >= kGivenUp ? State::Alone : State::Asked;
}

bool Shelf::SettledAt(const proto::LootKey &what) const {
  const auto it = m_places.find(what);
  return it != m_places.end() && it->second.listed && it->second.applied;
}

bool Shelf::Hides(const proto::LootKey &what, std::uint64_t nowUs) const {
  const auto it = m_places.find(what);
  if (it == m_places.end() || it->second.asks == 0)
    return false;
  return it->second.listed ? !it->second.applied && nowUs - it->second.firstAskedUs < kHiddenUs
                           : nowUs - it->second.firstAskedUs < kHiddenUs;
}

const Stacks *Shelf::Known(const proto::LootKey &what) const {
  const auto it = m_places.find(what);
  return it == m_places.end() || !it->second.listed ? nullptr : &it->second.known;
}

bool Shelf::NeedsStats(const proto::LootKey &what, std::uint64_t record, std::uint32_t seed) const {
  if (seed == 0)
    return false;
  const auto it = m_places.find(what);
  if (it == m_places.end())
    return true;
  const auto &place = it->second;
  if (!place.listed)
    return Count(place.mirror, record, seed) == 0 || place.asks == 0;
  const bool aliased = std::ranges::any_of(place.aliases, [&](const Alias &alias) {
    return alias.record == record && alias.ours == seed;
  });
  return !aliased && Count(place.mirror, record, seed) == 0;
}
} // namespace tandem::loot
