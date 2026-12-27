#include "tandem/sim/block.hpp"

#include "tandem/endpoint.hpp"
#include "tandem/npcs.hpp"
#include "tandem/regions.hpp"
#include "tandem/sim/referee.hpp"
#include "tandem/traffic.hpp"
#include "tandem/twins.hpp"

#include <algorithm>
#include <array>
#include <cmath>
#include <deque>
#include <format>
#include <set>
#include <thread>
#include <utility>

namespace tandem::sim {
namespace {
namespace p = proto;
using namespace std::chrono_literals;

constexpr std::uint64_t kSecond = 1'000'000;
// Our script's tick, and its share round (Npcs.reds Tick).
constexpr std::uint64_t kTickUs = 50'000;
constexpr double kRoundEvery = 0.1;
// The game streams its own people and cars in and out round its V: a crowd
// or community body is attached within about 85 m and detached past that
// (research traffic-police.md §13.231), nearer than regions::kLose, where an
// owner still shares one it runs on a body of tandem's.
constexpr float kPeopleIn = 85.f, kPeopleOut = 95.f;
constexpr float kCarsIn = 130.f, kCarsOut = 150.f;
// A person is looked for on a screen whose V is this near its place.
constexpr float kNear = 40.f;
// Two places of the block are further apart than this; a body this near a
// place stands at it.
constexpr float kAtPlace = 0.8f;
constexpr double kSeenWait = 20.; // SuppressSoon: before our V's eyes
constexpr std::size_t kCrowd = 3; // each game's own passers-by

constexpr std::uint64_t kEntryBase = 0x5EC7'0000'0000'0000ull;
constexpr std::uint64_t kPersonBody = 0x1'0000'0000ull, kCarBody = 0x2'0000'0000ull,
                        kCrowdBody = 0x3'0000'0000ull, kSpawnedBody = 0x4'0000'0000ull;
constexpr std::uint64_t kCrate = 0xC4A7'0000'0000'0001ull;

constexpr const char *kGanger = "Character.kab_tyger_claws_biker1_ranged1_saratoga_ma";
constexpr const char *kHooligan = "Character.rcr_sixthstreet_hooligan_melee1_knife_wa";
constexpr const char *kVendor = "Character.main_boss_oda"; // any record of its own

// ---- What stands in every game ----

struct Place {
  std::uint64_t entry{}, record{};
  p::Vec3 at;
  bool armed{};
};
struct Parked {
  std::uint64_t record{};
  p::Vec3 at;
  // A quest's or a placed car: the game never takes it out of its world.
  bool fixed{};
};
const std::vector<Place> &Places() {
  static const std::vector<Place> places = [] {
    std::vector<Place> out;
    const auto entry = [&](int index, const char *record, bool armed,
                           std::initializer_list<p::Vec3> at) {
      for (const auto &where : at)
        out.push_back({.entry = kEntryBase + static_cast<std::uint64_t>(index) * 0x100000,
                       .record = TweakDBID(record),
                       .at = where,
                       .armed = armed});
    };
    // Three alike at a corner, closer than twins::kReach to each other.
    entry(1, kGanger, true, {{0.f, 0.f, 0.f}, {1.9f, 0.f, 0.f}, {0.f, 1.9f, 0.f}});
    entry(2, kHooligan, true, {{-18.f, 14.f, 0.f}, {-18.f, 16.2f, 0.f}});
    entry(3, kVendor, false, {{16.f, 12.f, 0.f}});
    // Down the street: its own three alike, out of the corner's streaming.
    entry(4, kGanger, true, {{170.f, 0.f, 0.f}, {171.9f, 0.f, 0.f}, {170.f, 1.9f, 0.f}});
    return out;
  }();
  return places;
}
const std::vector<Parked> &Cars() {
  static const std::vector<Parked> cars{
      {TweakDBID("Vehicle.v_standard2_makigai_maimai"), {9.f, -7.f, 0.f}, true},
      {TweakDBID("Vehicle.v_standard3_chevalier_emperor"), {-10.f, -9.f, 0.f}, false},
      {TweakDBID("Vehicle.v_standard2_archer_hella"), {160.f, -8.f, 0.f}, true},
  };
  return cars;
}
constexpr p::Vec3 kCrateAt{4.f, -4.f, 0.f};
const p::Vec3 kCorner{2.f, -6.f, 0.f};

// The truth every screen is held to: who is dead, who died before the host's
// world was loaded again (its world has them back, a guest's own does not:
// not judged any more).
struct Truth {
  std::set<int> dead, unsure;
  // Who stands in some games' worlds only (BlockOptions::differ): by game;
  // the story's among them; which game each player id was.
  std::map<std::size_t, std::set<int>> absent;
  std::set<int> story;
  std::map<p::PlayerId, std::size_t> game;
  bool Differs(int person) const {
    return std::ranges::any_of(absent,
                               [&](const auto &world) { return world.second.contains(person); });
  }
  bool Lacks(p::PlayerId player, int person) const {
    const auto it = game.find(player);
    return it != game.end() && absent.contains(it->second) &&
           absent.at(it->second).contains(person);
  }
};

struct Body {
  std::uint64_t id{};
  int person{-1}, car{-1}; // which place, or parked car, of the block
  bool crowd{};            // one of this game's own passers-by
  std::uint64_t record{}, entry{};
  p::Vec3 at;
  bool armed{}, managed{}, dead{};
  bool shown{true};
  bool forGood{};         // hidden for good: back with its next streaming only
  double fadedAt{-1.};    // gone from the eyes from then
  double attachedAt{};    // spawned: there from then
  double unlistedUntil{}; // the targeting query leaves it out until then
};

struct Known {
  p::NpcId npc{};
  std::uint64_t body{}, placed{};
  bool managed{}, dead{}, seen{};
};
struct Proxy {
  p::NpcId npc{};
  std::uint64_t body{}, placed{};
  bool native{}, dead{};
  double seenAt{};
  float orphanSince{}, goneSince{};
};
struct Twin {
  p::NpcId npc{};
  p::PlayerId owner{};
  std::uint64_t record{};
  p::Vec3 at;
  double since{};
};
struct Car {
  p::TrafficId id{};
  std::uint64_t record{}, body{}, spot{};
  p::Vec3 at;
  bool mine{}, own{}, seen{};
  double givenAt{-10.};
  double twinAt{}, twinSince{};
  float goneSince{};
  int goneTries{};
};

class BlockGame {
public:
  BlockGame(std::size_t index, const BlockOptions &options, Truth &truth, Random random)
      : m_index(index), m_options(options), m_truth(truth), m_random(random) {
    const p::Vec3 start =
        index < options.starts.size()
            ? options.starts[index]
            : p::Vec3{m_random.Between(-12.f, 12.f), m_random.Between(-20.f, -8.f), 0.f};
    m_at = m_goal = start;
    m_yaw = YawTo(m_at, {});
  }

  bool Start(std::uint16_t port, std::string &error) {
    const Identity identity{std::format("block-{}", m_index + 1), p::Body::Female};
    if (m_index == 0) {
      m_endpoint = Endpoint::Host(identity, 0, error, m_timing);
    } else {
      m_hostPort = port;
      if (m_options.link) {
        m_shaper = net::Shaper::Start(0, "127.0.0.1", port, *m_options.link, error,
                                      m_options.seed * 131 + m_index * 17 + m_joins);
        if (!m_shaper)
          return false;
        port = m_shaper->Port();
      }
      m_endpoint = Endpoint::Join(identity, "127.0.0.1", port, error, m_timing);
    }
    if (!m_endpoint)
      return false;
    ++m_joins;
    // Two games merge in the twins' time; three and four at one corner take
    // a few seconds more now and then (4.3 s, seed 2): told past the block's
    // own six, as its bodies are.
    Referee::Options judged;
    judged.limits.onePostUs = m_options.games > 2 ? 6'000'000 : 3'000'000;
    m_referee = std::make_unique<Referee>(m_index == 0, judged);
    m_referee->Attach(*m_endpoint);
    return true;
  }
  std::uint16_t Port() const { return m_endpoint ? m_endpoint->LocalPort() : 0; }

  void Do(const BlockStep &step, std::uint64_t nowUs) {
    using What = BlockStep::What;
    switch (step.what) {
    case What::Walk:
      m_goal = step.to;
      break;
    case What::Jump:
      // A fast travel: the epoch as its loading screen comes up (the net
      // thread's), the world streamed anew where it lands.
      if (Joined())
        m_endpoint->BumpEpoch(p::kEpochFastTravel);
      m_landsAt = step.to;
      Loading(nowUs, false);
      break;
    case What::Leave:
      if (m_endpoint) {
        m_endpoint->Leave("the block's plan");
        std::this_thread::sleep_for(5ms);
      }
      Drop();
      break;
    case What::Vanish:
      Drop();
      m_npcCounter = m_carCounter = 0;
      m_landsAt = m_at;
      Loading(nowUs, false);
      m_newProcess = true;
      break;
    case What::Join:
      if (m_index != 0 && !m_endpoint) {
        std::string error;
        if (!Start(m_hostPort, error))
          Find("block: could not join again: " + error);
      }
      break;
    case What::Load:
      m_landsAt = m_at;
      Loading(nowUs, true);
      break;
    case What::Kill:
      m_kill = true;
      break;
    case What::KillGiven:
      m_killGiven = true;
      break;
    case What::KillTaken:
      m_killTaken = true;
      break;
    case What::Push:
      Push(nowUs);
      break;
    case What::Shove:
      m_shove = true;
      break;
    }
  }

  void Step(std::uint64_t nowUs) {
    Pump();
    if (nowUs < m_nextTickUs)
      return;
    const double step =
        m_nextTickUs == 0 ? 0.05 : 0.05 + static_cast<double>(nowUs - m_nextTickUs) / 1e6;
    m_nextTickUs = nowUs + kTickUs;
    if (nowUs < m_loadingUntilUs)
      return; // the scripts and the world stand still, the net thread does not
    if (m_loading)
      Landed(nowUs);
    m_now += step;
    Move(static_cast<float>(step), nowUs);
    Stream();
    if (Joined()) {
      m_you = m_endpoint->You();
      m_truth.game[m_you] = m_index;
      m_wasIn = true;
      TakeRegionEvents();
      Kill();
      if (m_now - m_lastRound >= kRoundEvery) {
        m_lastRound = m_now;
        Share();
        ShareCars();
      }
      Follow();
      FollowCars();
      // (A fifth of them a round in the scripts: each twice a second.)
      if (m_now - m_lastRelease >= 0.5) {
        m_lastRelease = m_now;
        ReleaseHeld();
      }
      if (m_now - m_lastCheck >= 1.) {
        m_lastCheck = m_now;
        Check();
        CheckCars();
      }
      Props();
    } else {
      m_inbox.clear();
      if (std::exchange(m_wasIn, false))
        EndSession();
    }
    SweepLeft();
    if (m_referee) {
      m_referee->Tick();
      for (const auto &finding : m_referee->Take())
        if (!finding.hint) {
          ++m_violations;
          Find(finding.Line());
        }
    }
  }

  void Stop() {
    if (m_endpoint)
      m_endpoint->Leave("the block is over");
    Drop();
  }

  // ---- What the check reads ----
  bool Joined() const { return m_endpoint && m_endpoint->IsJoined(); }
  bool Playing() const { return !m_loading && m_wasIn && Joined(); }
  p::PlayerId You() const { return m_you; }
  const p::Vec3 &At() const { return m_at; }
  bool InSight(const p::Vec3 &at) const { return Seen(at, 0.5f); }
  bool StandsUnshared(int person) const {
    bool unplaced = false;
    return std::ranges::any_of(m_bodies, [&](const auto &entry) {
      const auto &body = entry.second;
      if (body.person != person || body.managed || !Visible(body) || Find(body.id))
        return false;
      const auto by = CoveredBy(body.at, npcs::kTheirPeople, unplaced);
      return by != p::kNoPlayer && m_truth.Lacks(by, person);
    });
  }
  double Now() const { return m_now; }
  bool Visible(const Body &body) const {
    return body.shown && !body.dead && m_now >= body.attachedAt &&
           (body.fadedAt < 0. || m_now < body.fadedAt);
  }
  // The living bodies on our screen standing at `at` (a placed person's), and
  // whether one of them waits in our V's sight to be held back.
  int Standing(const p::Vec3 &at, std::uint64_t record, bool &waits) const {
    int count = 0;
    for (const auto &[id, body] : m_bodies)
      if (body.car < 0 && !body.crowd && body.record == record && Visible(body) &&
          Distance(body.at, at) < kAtPlace) {
        ++count;
        const auto fresh = m_fresh.find(id);
        waits = waits || (fresh != m_fresh.end() && m_now - fresh->second <= kSeenWait + 1. &&
                          Seen(body.at, 0.5f));
      }
    return count;
  }
  // The living bodies on our screen of one community entry's people.
  int OfEntry(std::uint64_t entry, bool &waits) const {
    int count = 0;
    std::set<std::size_t> counted;
    for (std::size_t i = 0; i < Places().size(); ++i)
      if (Places()[i].entry == entry)
        count += Standing(Places()[i].at, Places()[i].record, waits);
    return count;
  }
  int CarsOf(std::uint64_t record) const {
    int count = 0;
    for (const auto &[id, body] : m_bodies)
      count += body.car >= 0 && body.record == record && Visible(body) ? 1 : 0;
    return count;
  }
  // Our own body of a person hidden for good in a session since over: back
  // with its next streaming (Npcs.reds ShowHeldBack), by design.
  bool KeptOut(int person) const {
    return std::ranges::any_of(m_bodies, [&](const auto &entry) {
      return entry.second.person == person && entry.second.forGood &&
             !m_hidden.contains(entry.first);
    });
  }
  struct Passer {
    std::uint64_t body{};
    p::NpcId npc{};
    p::Vec3 at;
  };
  std::vector<Passer> Passers() const {
    std::vector<Passer> out;
    for (const auto &[id, body] : m_bodies)
      if (body.crowd && Visible(body)) {
        const auto *known = Find(id);
        const auto *proxy = ProxyOfBody(id);
        out.push_back({id, known ? known->npc : proxy ? proxy->npc : 0, body.at});
      }
    return out;
  }
  bool Shows(p::NpcId npc) const {
    for (const auto &proxy : m_proxies)
      if (proxy.npc == npc)
        if (const auto body = m_bodies.find(proxy.body); body != m_bodies.end())
          return Visible(body->second);
    for (const auto &known : m_known)
      if (known.npc == npc)
        if (const auto body = m_bodies.find(known.body); body != m_bodies.end())
          return Visible(body->second);
    return false;
  }
  // Its body is asked for and not there: the engine's to bring (Spawn: some
  // come late, or never).
  bool Awaits(p::NpcId npc) const {
    for (const auto &proxy : m_proxies)
      if (proxy.npc == npc) {
        const auto body = m_bodies.find(proxy.body);
        return body == m_bodies.end() || m_now < body->second.attachedAt;
      }
    return false;
  }
  std::size_t DeathsOf(std::uint64_t entry) const {
    return Joined() ? m_endpoint->Deaths().OfEntry(entry).count : 0;
  }
  bool LinkedWith(p::PlayerId player) const { return Joined() && m_endpoint->LinkedWith(player); }
  std::string SayCar(std::uint64_t id) const {
    for (const auto &car : m_cars)
      if (car.body == id)
        return std::format(" vehicle {}{}{}", car.id, car.mine ? " ours" : " proxy",
                           car.own ? " on our own" : "");
    return " unshared";
  }
  std::string Say(const p::Vec3 &at, std::uint64_t record) const {
    std::string out;
    for (const auto &[id, body] : m_bodies) {
      if (body.record != record || Distance(body.at, at) > 4.f)
        continue;
      const auto *known = Find(id);
      const auto *proxy = ProxyOfBody(id);
      out += std::format("{}{}{:x}{}{}", out.empty() ? "" : ", ",
                         body.managed ? "spawned " : "own ", id,
                         known   ? std::format(" npc {}", known->npc)
                         : proxy ? std::format(" proxy {} of player {}", proxy->npc,
                                               m_endpoint ? m_endpoint->NpcOwner(proxy->npc) : 0)
                                 : std::string{" unshared"},
                         Visible(body) ? ""
                         : body.dead   ? " dead"
                                       : " unseen");
    }
    return out.empty() ? "no body" : out;
  }

  void Note(const std::string &line) const { Log(line); }
  std::size_t Number() const { return m_index + 1; }
  void Find(const std::string &what) {
    Log(what);
    if (m_findings.size() < 40 && m_told.insert(what.substr(0, what.find(':', 7))).second)
      m_findings.push_back(std::format("{} (game {}, {:.1f} s)", what, m_index + 1, m_now));
  }
  std::vector<std::string> m_findings;
  std::map<std::string, std::uint32_t> m_counts;
  std::uint32_t m_violations{};
  bool m_everJoined{};

private:
  void Log(const std::string &line) const {
    if (m_options.log)
      m_options.log(std::format("game {}: {}", m_index + 1, line));
  }

  // ---- The net thread ----

  void Pump() {
    if (!m_endpoint)
      return;
    for (auto &event : m_endpoint->Update(0ms)) {
      if (std::holds_alternative<events::Joined>(event)) {
        m_everJoined = true;
        if (m_index != 0) {
          const auto floors = m_endpoint->WelcomeFloors();
          m_npcCounter = regions::SeedCounter(m_npcCounter, floors.npc);
          m_carCounter = regions::SeedCounter(m_carCounter, floors.traffic);
        }
      } else if (const auto *ended = std::get_if<events::Ended>(&event)) {
        Log("session ended: " + ended->reason);
        Drop();
        return;
      }
      // A push asked of a game whose scripts stand still is answered late by
      // its net thread (net_thread.cpp): the pusher's to say.
      if (const auto *pushed = std::get_if<events::PropPushed>(&event); pushed && m_loading) {
        m_endpoint->SendPropRefused({.player = pushed->push.player,
                                     .entity = pushed->push.entity,
                                     .part = pushed->push.part,
                                     .reason = p::PropRefusal::Late});
        continue;
      }
      m_inbox.push_back(std::move(event));
    }
  }

  void Drop() {
    if (m_referee) {
      m_referee->End();
      for (const auto &finding : m_referee->Take())
        if (!finding.hint) {
          ++m_violations;
          Find(finding.Line());
        }
    }
    m_referee.reset();
    m_endpoint.reset();
    m_shaper.reset();
  }

  // ---- The world ----

  void Loading(std::uint64_t nowUs, bool save) {
    m_loading = true;
    m_loadingSave = save;
    m_loadingUntilUs = nowUs + static_cast<std::uint64_t>(m_random.Between(1.5f, 3.f) * 1e6f);
    ++m_counts[save ? "loads" : "jumps"];
  }

  void Landed(std::uint64_t) {
    m_loading = false;
    m_at = m_goal = m_landsAt;
    m_yaw = YawTo(m_at, m_at.x > 100.f ? p::Vec3{170.f, 0.f, 0.f} : p::Vec3{});
    m_jumpedAt = m_now;
    if (m_loadingSave || m_newProcess) {
      // Every script anew, every body of the old world gone, ours too.
      m_newProcess = false;
      m_bodies.clear();
      ForgetScripts();
      m_removed.clear();
      m_left.clear();
      if (m_loadingSave && Joined()) {
        m_endpoint->OurWorldAnew();
        std::vector<p::TrafficId> ours;
        for (const auto &[id, spawn] : m_endpoint->SharedTraffic())
          if (m_endpoint->OwnsTraffic(id))
            ours.push_back(id);
        for (const auto id : ours)
          m_endpoint->SendTrafficGone({.id = id, .reason = p::kTrafficAway});
        m_inbox.clear(); // the new scripts hear the session from here
        if (m_index == 0) {
          // The host's world has everyone back (WorldRewound).
          for (const auto person : m_truth.dead)
            m_truth.unsure.insert(person);
          m_truth.dead.clear();
        } else {
          m_endpoint->AskResync(p::kDomainDevices | p::kDomainWorld | p::kDomainNpcs |
                                p::kDomainPlayers);
        }
      }
      return;
    }
    // A fast travel: what stood round the old place streamed out, the bodies
    // we spawned with it.
    std::erase_if(m_bodies,
                  [&](const auto &entry) { return Distance(entry.second.at, m_at) > kPeopleOut; });
  }

  void ForgetScripts() {
    m_known.clear();
    m_proxies.clear();
    m_twins.clear();
    m_fresh.clear();
    m_alone.clear();
    m_empty.clear();
    m_hidden.clear();
    m_faded.clear();
    m_buried.clear();
    m_unlisted.clear();
    m_missing.clear();
    m_refused.clear();
    m_takes.clear();
    m_cars.clear();
    m_missingCars.clear();
    m_pushed.reset();
    m_moving.reset();
  }

  void Move(float dt, std::uint64_t nowUs) {
    const float left = Distance(m_at, m_goal);
    p::Vec3 velocity;
    if (left > 0.3f) {
      m_yaw = YawTo(m_at, m_goal);
      const float speed = std::min(14.f, left / dt);
      velocity = Forward(m_yaw) * speed;
      m_at = m_at + velocity * dt;
    } else {
      m_yaw += 0.6f * dt; // looking round
    }
    if (Joined() && nowUs >= m_nextStateUs) {
      m_nextStateUs = nowUs + 90'000;
      m_endpoint->SendLocalState(
          {.position = m_at, .orientation = QuatOfYaw(m_yaw), .velocity = velocity});
    }
  }

  // TandemSight.Seen: within 50 m, in the camera's cone widened by a quarter.
  bool Seen(const p::Vec3 &at, float radius) const {
    const float far = Distance(m_at, at);
    if (far > 50.f)
      return false;
    if (far < radius)
      return true;
    const float half = 80.f / 180.f * kPi * 0.5f * 1.25f + std::atan2(radius, far);
    const auto way = Forward(m_yaw);
    const auto to = at - m_at;
    return (to.x * way.x + to.y * way.y) / far > std::cos(half);
  }

  void Stream() {
    for (std::size_t i = 0; i < Places().size(); ++i) {
      const auto &place = Places()[i];
      // A community's NPC has an entity id of its own each time it comes.
      const bool here = std::ranges::any_of(
          m_bodies, [&](const auto &entry) { return entry.second.person == static_cast<int>(i); });
      if (const auto lacks = m_truth.absent.find(m_index);
          lacks != m_truth.absent.end() && lacks->second.contains(static_cast<int>(i)))
        continue;
      if (!here && Distance(place.at, m_at) < kPeopleIn)
        Appear({.id = kPersonBody + ++m_spawned * 16 + i,
                .person = static_cast<int>(i),
                .record = place.record,
                .entry = place.entry,
                .at = Near(place.at),
                .armed = place.armed});
    }
    for (std::size_t i = 0; i < Cars().size(); ++i) {
      const auto &car = Cars()[i];
      const auto id = kCarBody + i;
      if (Distance(car.at, m_at) > kCarsOut)
        m_removed.erase(id);
      if (!m_bodies.contains(id) && !m_removed.contains(id) && Distance(car.at, m_at) < kCarsIn)
        Appear({.id = id, .car = static_cast<int>(i), .record = car.record, .at = car.at});
    }
    // Our own crowd: posted while no higher-ranked player's region is over
    // our V (Npcs.reds UpdateQuiet), one at a time.
    std::size_t passers = 0;
    for (const auto &[id, body] : m_bodies)
      passers += body.crowd && !body.forGood && Distance(body.at, m_at) < 60.f ? 1 : 0;
    if (passers < kCrowd && m_now >= m_nextPasser &&
        (!Joined() || m_endpoint->AreaOwner(m_you) == m_you)) {
      m_nextPasser = m_now + 2.;
      const float angle = m_random.Between(-kPi, kPi);
      Appear({.id = kCrowdBody + ++m_spawned,
              .crowd = true,
              .record = TweakDBID(kHooligan),
              .at = m_at + Forward(angle) * m_random.Between(9.f, 35.f)});
    }
    std::erase_if(m_bodies, [&](const auto &entry) {
      const auto &body = entry.second;
      return !body.managed && Distance(body.at, m_at) > (body.car >= 0 ? kCarsOut : kPeopleOut);
    });
    if (m_options.drops)
      for (auto &[id, body] : m_bodies)
        if (body.car < 0 && m_random.Chance(0.002))
          body.unlistedUntil = m_now + m_random.Between(0.2f, 4.f);
  }
  // Each world's own copy stands a step off the next one's.
  p::Vec3 Near(const p::Vec3 &at) {
    return at + p::Vec3{m_random.Between(-0.25f, 0.25f), m_random.Between(-0.25f, 0.25f), 0.f};
  }
  void Appear(Body body) {
    body.attachedAt = m_now + m_random.Between(0.05f, 0.4f);
    m_bodies.emplace(body.id, body);
  }
  std::uint64_t Spawn(std::uint64_t record, const p::Vec3 &at, int car) {
    const auto id = kSpawnedBody + ++m_spawned;
    Body body{.id = id, .car = car, .record = record, .at = at, .managed = true};
    // Asked for, then there: GetEntity hands it out before its attach.
    body.attachedAt = m_now + m_random.Between(0.1f, 0.5f);
    // One in twenty is late (a template to load), one in fifty never comes.
    if (car < 0 && m_random.Chance(0.05))
      body.attachedAt = m_now + m_random.Between(2.f, 6.f);
    else if (car < 0 && m_random.Chance(0.02))
      body.attachedAt = 1e9;
    m_bodies.emplace(id, body);
    Log(std::format("{:.1f} body {:x} asked for at {:.0f} {:.0f}{}", m_now, id, at.x, at.y,
                    car >= 0 ? " (a car)" : ""));
    return id;
  }
  // FindEntityByID: a body once attached.
  Body *BodyOf(std::uint64_t id) {
    const auto body = m_bodies.find(id);
    return body != m_bodies.end() && m_now >= body->second.attachedAt ? &body->second : nullptr;
  }

  // ---- Npcs.reds ----

  const Known *Find(std::uint64_t body) const {
    for (const auto &known : m_known)
      if (known.body == body)
        return &known;
    return nullptr;
  }
  Known *FindNpc(p::NpcId npc) {
    for (auto &known : m_known)
      if (known.npc == npc)
        return &known;
    return nullptr;
  }
  Proxy *FindProxy(p::NpcId npc) {
    for (auto &proxy : m_proxies)
      if (proxy.npc == npc)
        return &proxy;
    return nullptr;
  }
  const Proxy *ProxyOfBody(std::uint64_t body) const {
    for (const auto &proxy : m_proxies)
      if (proxy.body == body)
        return &proxy;
    return nullptr;
  }
  std::uint64_t PlacedOf(p::NpcId npc) const {
    const auto &placed = m_endpoint->PlacedNpcs();
    const auto it = placed.find(npc);
    return it == placed.end() ? 0 : it->second.entity;
  }
  bool IsTwinOfProxy(std::uint64_t entry) const {
    if (entry == 0)
      return false;
    for (const auto &proxy : m_proxies)
      if (!proxy.native && regions::OfEntry(PlacedOf(proxy.npc), entry))
        return true;
    return false;
  }
  // TandemRegions.CoveredBy.
  p::PlayerId CoveredBy(const p::Vec3 &at, float radius, bool &unplaced) const {
    p::PlayerId best = p::kNoPlayer;
    const auto &holders = m_endpoint->RegionHolders();
    for (const auto player : m_endpoint->Linked()) {
      if (!regions::Outranks(player, m_you, 1, holders))
        continue;
      const auto place = m_endpoint->Places().find(player);
      if (place == m_endpoint->Places().end() || !place->second.known) {
        unplaced = true;
        continue;
      }
      if (regions::Distance(at, place->second.position) < radius &&
          (best == p::kNoPlayer || regions::Outranks(player, best, 1, holders)))
        best = player;
    }
    if (best != p::kNoPlayer)
      unplaced = false;
    return best;
  }

  // Npcs.reds StoodInFor: which of our own copies of this entry's people
  // someone else is here: a proxy, or one we run on a body we spawned (taken
  // over). One for one, the nearest first (twins::Match).
  using Stands = twins::Stands;
  Stands StoodInFor(const Body &body) const {
    return body.entry == 0 ? Stands::No : StandIns(body.entry, body.id).stands;
  }
  // Those who stand in for this entry's people, and our own copies of it.
  struct Crew {
    Stands stands{Stands::No};
    std::size_t theirs{}, ours{};
  };
  Crew StandIns(std::uint64_t entry, std::uint64_t own) const {
    std::vector<twins::StandIn> theirs;
    std::vector<twins::Body> ours;
    std::size_t self = 0;
    p::Vec3 selfAt;
    const auto stand = [&](std::uint64_t placed, const p::Vec3 &at, bool present) {
      if (!regions::OfEntry(placed, entry))
        return;
      theirs.push_back({.post = {.position = at, .entity = placed}, .at = at, .here = present});
    };
    // Other games' as the session has them, their proxies here yet or not.
    const auto &placed = m_endpoint->PlacedNpcs();
    for (auto it = placed.begin(); it != placed.end(); ++it) {
      const auto spawn = m_endpoint->SharedNpcs().find(it->first);
      // (As Endpoint::ProxiedNpcs: a guest has only what the host showed it.)
      const auto owner = m_endpoint->NpcOwner(it->first);
      if (!regions::OfEntry(it->second.entity, entry) || spawn == m_endpoint->SharedNpcs().end() ||
          m_endpoint->OwnsNpc(it->first) ||
          (m_endpoint->IsHost() && !m_endpoint->LinkedWith(owner)))
        continue;
      const auto *proxy = const_cast<BlockGame *>(this)->FindProxy(it->first);
      if (!proxy || !proxy->native)
        stand(it->second.entity, spawn->second.position,
              proxy && Shown(proxy->body) &&
                  (!m_options.rules.swaps || npcs::StandInHere(static_cast<float>(
                                                 m_now - m_bodies.at(proxy->body).attachedAt))));
    }
    for (const auto &proxy : m_proxies)
      if (proxy.dead && !proxy.native)
        if (const auto other = m_bodies.find(proxy.body); other != m_bodies.end())
          stand(proxy.placed, other->second.at, true);
    for (const auto &known : m_known)
      if (known.managed)
        if (const auto other = m_bodies.find(known.body); other != m_bodies.end())
          stand(known.placed, other->second.at, Shown(known.body));
    for (const auto &[id, other] : m_bodies)
      if (!other.managed && other.entry == entry && !ProxyOfBody(id)) {
        if (id == own) {
          self = ours.size();
          selfAt = other.at;
        }
        ours.push_back({.position = other.at, .entity = other.entry});
      }
    return {.stands =
                self < ours.size() ? twins::StandsFor(theirs, ours, self, selfAt) : Stands::No,
            .theirs = theirs.size(),
            .ours = ours.size()};
  }
  bool Shown(std::uint64_t id) const {
    const auto body = m_bodies.find(id);
    return body != m_bodies.end() && (Visible(body->second) || body->second.dead);
  }

  npcs::Admit AdmitOf(const Body &body) {
    bool unplaced = false;
    const bool covered = CoveredBy(body.at, regions::kShare, unplaced) != p::kNoPlayer;
    if (m_options.rules.standIns && body.entry != 0) {
      // Its first second in our world runs from here (SuppressSoon), so that
      // it goes at once when its stand-in is seen.
      m_fresh.try_emplace(body.id, m_now);
      const auto stands = StoodInFor(body);
      if (stands != Stands::No)
        m_alone.erase(body.id);
      const double alone =
          stands != Stands::No ? 0. : m_now - m_alone.try_emplace(body.id, m_now).first->second;
      return npcs::AdmitPlaced(stands, unplaced, false, covered, TheirWorld(body), false, false,
                               false, static_cast<float>(alone));
    }
    return npcs::AdmitNew(unplaced, false, covered, false, false, false, true,
                          IsTwinOfProxy(body.entry), covered && Seen(body.at, 0.5f),
                          body.entry != 0);
  }

  bool Near(const Body &body) const {
    bool unplaced = false;
    return CoveredBy(body.at, npcs::kTheirPeople, unplaced) != p::kNoPlayer;
  }
  bool TheirWorld(const Body &body) const {
    bool unplaced = false;
    return m_options.rules.theirWorld &&
           npcs::TheirWorld(CoveredBy(body.at, regions::kShare, unplaced) != p::kNoPlayer,
                            Near(body), m_truth.story.contains(body.person));
  }

  void SuppressSoon(Body &body) {
    const auto fresh = m_fresh.try_emplace(body.id, m_now).first;
    const double waited = m_now - fresh->second;
    const bool seen = waited >= 1. && Seen(body.at, 0.5f);
    if (npcs::HoldsNow(static_cast<float>(waited), seen,
                       seen && m_options.rules.standIns && StoodInFor(body) == Stands::Beside)) {
      m_fresh.erase(fresh);
      Suppress(body);
    } else if (seen) {
      m_longestInSight = std::max(m_longestInSight, waited);
    }
  }
  void HoldBackDue() {
    if (!m_options.rules.heldEveryRound)
      return;
    std::vector<std::uint64_t> fresh;
    for (const auto &[id, since] : m_fresh)
      fresh.push_back(id);
    for (const auto id : fresh) {
      auto *body = BodyOf(id);
      if (!body || Find(id))
        continue;
      bool unplaced = false;
      const bool covered = CoveredBy(body->at, regions::kShare, unplaced) != p::kNoPlayer;
      if (!m_options.rules.heldVerdict) {
        if (covered)
          SuppressSoon(*body);
        else if (!unplaced)
          m_fresh.erase(id);
        continue;
      }
      const auto admit = AdmitOf(*body);
      if (admit >= npcs::Admit::Hold && admit <= npcs::Admit::HoldTwin)
        SuppressSoon(*body);
      else if (admit == npcs::Admit::Announce && !covered && !unplaced)
        m_fresh.erase(id);
    }
  }
  void Suppress(Body &body) {
    if (m_hidden.contains(body.id))
      return;
    ++m_counts["held back"];
    HideOwn(body, Seen(body.at, 0.5f));
  }
  // HoldBack, Dispose: an armed one, or one in sight, is faded and comes back
  // with the session's end; the others are hidden for good.
  void HideOwn(Body &body, bool seen) {
    if (seen || body.armed || (body.entry != 0 && m_options.rules.standIns)) {
      // Into its stand-in: a cut, or the two stand there while it fades.
      const bool cut = m_options.rules.swaps && seen && StoodInFor(body) == Stands::Beside;
      body.fadedAt = m_now + (seen && !cut ? 0.6 : 0.);
      m_faded.insert(body.id);
    } else {
      body.shown = false;
      body.forGood = true;
    }
    m_hidden.insert(body.id);
  }

  std::uint64_t MemberId(p::NpcId npc, std::uint64_t entry) {
    std::vector<std::uint64_t> ours, theirs;
    for (const auto &known : m_known)
      if (regions::OfEntry(known.placed, entry))
        ours.push_back(known.placed);
    for (const auto &[other, placed] : m_endpoint->PlacedNpcs()) {
      if (other == npc || !regions::OfEntry(placed.entity, entry))
        continue;
      const auto owner = m_endpoint->NpcOwner(other);
      if (owner == p::kNoPlayer)
        continue;
      if (regions::PlacedHolder(placed.entity, npc,
                                {{.npc = other, .entity = placed.entity, .owner = owner}},
                                m_you) != 0)
        ours.push_back(placed.entity);
      else
        theirs.push_back(placed.entity);
    }
    for (const auto &death : m_endpoint->Deaths().InOrder())
      if (regions::OfEntry(death.entity, entry))
        ours.push_back(death.entity);
    if (!m_options.rules.memberIds)
      return std::ranges::find(ours, entry) == ours.end() ? entry : 0;
    if (m_options.rules.ownShare)
      return regions::PlacedMember(entry, ours, npc);
    // As before: the first free of all, the entry's own id whoever has it.
    for (std::uint64_t i = 0; i < regions::kMembersEach; ++i)
      if (std::ranges::find(ours, entry + i) == ours.end() &&
          (i == 0 || std::ranges::find(theirs, entry + i) == theirs.end()))
        return entry + i;
    return 0;
  }

  // Said to the others where their world has nobody there (kNearEdge: a V
  // walks up to it meanwhile), or one of the story's in their region.
  void CheckSharedThere(const Body &body) {
    constexpr float kNearEdge = 5.f;
    bool unplaced = false;
    const auto by = CoveredBy(body.at, regions::kShare, unplaced);
    if (by == p::kNoPlayer)
      return;
    if (m_truth.story.contains(body.person))
      Find(std::format("block: story: one of the story's people shared in player {}'s region", by));
    const auto near = CoveredBy(body.at, npcs::kTheirPeople - kNearEdge, unplaced);
    if (near != p::kNoPlayer && m_truth.Lacks(near, body.person))
      Find(std::format("block: cleared: person {} shared where player {}'s world has nobody",
                       body.person, near));
  }

  void Announce(Body &body) {
    CheckSharedThere(body);
    m_npcCounter = regions::NextNpcCounter(m_npcCounter);
    Known known{.npc = regions::MakeNpcId(m_you, m_npcCounter), .body = body.id, .seen = true};
    if (const auto left = m_renumbered.find(body.id);
        left != m_renumbered.end() && m_now - left->second.second < 3.)
      Find(std::format("block: renumbered: npc {} the list left out for a moment came back as "
                       "npc {}, a new copy on every other screen",
                       left->second.first, known.npc));
    m_endpoint->SendNpcSpawn({.npc = known.npc,
                              .record = body.record,
                              .appearance = CName("default"),
                              .position = body.at});
    if (body.entry != 0) {
      known.placed = MemberId(known.npc, body.entry);
      if (known.placed != 0)
        m_endpoint->SendCombat(p::NpcPlaced{.npc = known.npc, .entity = known.placed});
    }
    m_known.push_back(known);
    ++m_counts["announced"];
    Log(std::format("{:.1f} npc {} announced{}, body {:x}", m_now, known.npc,
                    body.crowd ? " (a passer-by)" : "", body.id));
  }

  void ForgetKnown(p::NpcId npc) {
    Log(std::format("{:.1f} npc {} is ours no more", m_now, npc));
    std::erase_if(m_known, [&](const Known &known) { return known.npc == npc; });
  }
  void Delete(std::uint64_t body) {
    if (m_bodies.erase(body))
      Log(std::format("{:.1f} body {:x} deleted", m_now, body));
  }

  // The same dead stay dead (Buried, Ledger.reds Buries).
  bool Buries(const Body &body, const Known *known) const {
    if (m_options.rules.standIns && !known && StoodInFor(body) != Stands::No)
      return false; // its stand-in is that person, dead or alive
    if (body.entry == 0 || !npcs::MayBury(body.dead, false, false, known != nullptr, false))
      return false;
    const auto deaths = m_endpoint->Deaths().OfEntry(body.entry);
    if (deaths.by == p::kNoPlayer || m_buried.contains(body.id))
      return false;
    return Owes(body);
  }
  // More of this entry died than we keep out, this one aside, and lie here.
  bool Owes(const Body &body) const {
    const auto deaths = m_endpoint->Deaths().OfEntry(body.entry);
    std::size_t kept = 0;
    for (const auto id : m_buried)
      if (id != body.id)
        if (const auto other = m_bodies.find(id);
            other != m_bodies.end() && other->second.entry == body.entry &&
            (!m_options.rules.standIns || StoodInFor(other->second) == Stands::No))
          ++kept;
    // Those who lie here are their own deaths' bodies.
    if (m_options.rules.corpseCounts) {
      for (const auto &known : m_known)
        kept += known.dead && regions::OfEntry(known.placed, body.entry) &&
                        m_bodies.contains(known.body)
                    ? 1
                    : 0;
      for (const auto &proxy : m_proxies)
        kept += proxy.dead && regions::OfEntry(proxy.placed, body.entry) &&
                        m_bodies.contains(proxy.body)
                    ? 1
                    : 0;
    }
    return kept < deaths.count;
  }

  bool Candidate(const Body &body, float distance) const {
    return npcs::Candidate(static_cast<std::int32_t>(m_known.size()), false, body.dead, false,
                           ProxyOfBody(body.id) != nullptr, false, m_hidden.contains(body.id),
                           distance);
  }

  void Share() {
    std::vector<std::uint64_t> around;
    const auto listed = [&](const Body &body) {
      return m_now >= body.unlistedUntil && Distance(body.at, m_at) <= regions::kLose;
    };
    for (auto &[id, body] : m_bodies)
      if (body.car < 0 && m_now >= body.attachedAt && listed(body))
        around.push_back(id);
    // RefreshUnlisted, once a second.
    if (m_now - m_unlistedAt >= 1.) {
      m_unlistedAt = m_now;
      m_unlisted.clear();
      std::int32_t far = 0;
      float nearestOther = -1.f;
      for (auto &[id, body] : m_bodies) {
        if (body.car >= 0 || m_now < body.attachedAt || listed(body))
          continue;
        const float distance = Distance(body.at, m_at);
        nearestOther = -1.f;
        for (const auto player : m_endpoint->Linked())
          if (const auto place = m_endpoint->Places().find(player);
              place != m_endpoint->Places().end() && place->second.known) {
            const float d = Distance(body.at, place->second.position);
            nearestOther = nearestOther < 0.f ? d : std::min(nearestOther, d);
          }
        const auto as = npcs::Unlisted(Find(id) != nullptr, Candidate(body, distance), distance,
                                       nearestOther, far);
        if (as != npcs::UnlistedAs::No)
          m_unlisted.push_back(id);
        far += as == npcs::UnlistedAs::Far ? 1 : 0;
      }
    }
    for (const auto id : m_unlisted)
      if (std::ranges::find(around, id) == around.end() && BodyOf(id))
        around.push_back(id);

    p::NpcStates states;
    for (auto &known : m_known)
      known.seen = false;
    for (const auto id : around) {
      auto &body = m_bodies.at(id);
      auto *known = const_cast<Known *>(Find(id));
      if (Buries(body, known)) {
        if (known) {
          m_endpoint->SendNpcGone({.npc = known->npc, .reason = p::kGoneAway});
          ForgetKnown(known->npc);
        }
        m_hidden.erase(id);
        Suppress(body);
        m_buried.insert(id);
        ++m_counts["buried"];
        continue;
      }
      if (!known && Candidate(body, Distance(body.at, m_at))) {
        switch (AdmitOf(body)) {
        case npcs::Admit::Hold:
        case npcs::Admit::HoldBuried:
        case npcs::Admit::HoldTwin:
          SuppressSoon(body);
          break;
        case npcs::Admit::Announce:
          m_fresh.erase(id);
          Announce(body);
          break;
        default:
          break;
        }
        known = const_cast<Known *>(Find(id));
      }
      const auto how = npcs::Listed(known != nullptr, static_cast<std::int32_t>(states.npcs.size()),
                                    false, body.dead);
      if (known && (how & npcs::kListedSeen))
        known->seen = true;
      if (known && (how & npcs::kListedShared))
        states.npcs.push_back({.npc = known->npc, .position = body.at});
    }
    HoldBackDue();
    Sweep(around);
    if (!states.npcs.empty()) {
      states.seq = ++m_seq;
      m_endpoint->SendNpcStates(std::move(states));
    }
  }

  void Sweep(const std::vector<std::uint64_t> &around) {
    std::vector<Known> kept;
    for (auto &known : m_known) {
      auto *body = BodyOf(known.body);
      if (known.seen) {
        kept.push_back(known);
      } else if (body && body->dead) {
        if (!known.dead) {
          known.dead = true;
          m_endpoint->SendNpcGone({.npc = known.npc, .reason = p::kGoneDead, .killer = m_you});
        }
        kept.push_back(known);
      } else if (m_options.rules.keepsUnlisted && body &&
                 std::ranges::find(around, known.body) == around.end() &&
                 npcs::Unlisted(true, false, Distance(body->at, m_at), -1.f, 0) !=
                     npcs::UnlistedAs::No) {
        kept.push_back(known);
      } else {
        // Gone.
        m_endpoint->SendNpcGone({.npc = known.npc, .reason = p::kGoneAway});
        if (body && Distance(body->at, m_at) <= regions::kRadius && !known.managed)
          m_renumbered[known.body] = {known.npc, m_now};
        if (known.managed)
          Delete(known.body);
      }
    }
    m_known = std::move(kept);
  }

  void MergeTwins() {
    std::vector<Twin> due;
    std::erase_if(m_twins, [&](const Twin &twin) {
      if (!npcs::TwinDue(static_cast<float>(twin.since), static_cast<float>(m_now)))
        return false;
      due.push_back(twin);
      return true;
    });
    if (due.empty())
      return;
    std::vector<twins::Body> theirs, ours;
    std::vector<std::size_t> candidates;
    for (const auto &twin : due)
      theirs.push_back({.record = twin.record, .position = twin.at, .entity = PlacedOf(twin.npc)});
    for (std::size_t i = 0; i < m_known.size(); ++i) {
      const auto *body = BodyOf(m_known[i].body);
      if (std::ranges::find(due, m_known[i].npc, &Twin::npc) != due.end())
        continue;
      bool taken = m_known[i].managed && m_known[i].placed != 0 && m_options.rules.standIns;
      if (taken) {
        const auto crew =
            StandIns(m_known[i].placed & ~std::uint64_t{regions::kEntryMembers - 1}, 0);
        taken = npcs::OneTooMany(static_cast<std::int32_t>(crew.theirs),
                                 static_cast<std::int32_t>(crew.ours));
      }
      if (!body || !npcs::TwinCandidate(m_known[i].dead, false, m_known[i].managed && !taken))
        continue;
      // One of our own world gives way only to who stands in for it, all of
      // its entry weighed (Npcs.reds StoodInHere).
      if (m_options.rules.standIns && !m_known[i].managed && body->entry != 0 &&
          StoodInFor(*body) == Stands::No)
        continue;
      candidates.push_back(i);
      ours.push_back(
          {.record = body->record,
           .position = body->at,
           .entity = taken ? m_known[i].placed & ~(regions::kEntryMembers - 1) : body->entry});
    }
    for (std::size_t i = 0; i < due.size(); ++i)
      Log(std::format("{:.1f} twin of npc {} (placed {:x}) looked for among {} of ours", m_now,
                      due[i].npc, theirs[i].entity, ours.size()));
    std::vector<p::NpcId> gone;
    for (const auto &pair : twins::Match(theirs, ours)) {
      const auto &known = m_known[candidates[pair.ours]];
      Log(std::format("{:.1f} npc {} gives way to npc {}", m_now, known.npc, due[pair.theirs].npc));
      m_endpoint->SendNpcGone({.npc = known.npc, .reason = p::kGoneAway});
      if (known.managed)
        Delete(known.body);
      else if (m_options.rules.standIns)
        m_fresh[known.body] = m_now - 1.; // held back as its stand-in is seen
      else
        Suppress(*BodyOf(known.body));
      gone.push_back(known.npc);
      ++m_counts["twins"];
    }
    for (const auto npc : gone)
      ForgetKnown(npc);
  }

  // Its twin among our own gives way (MergeTwins): looked for as it comes.
  void WatchTwin(const p::NpcSpawn &spawn) {
    const auto owner = npcs::OwnerOr(m_endpoint->NpcOwner(spawn.npc), spawn.npc);
    if (npcs::WatchTwin(regions::Outranks(owner, m_you, 1, m_endpoint->RegionHolders()),
                        static_cast<std::int32_t>(m_twins.size())))
      m_twins.push_back({.npc = spawn.npc,
                         .owner = owner,
                         .record = spawn.record,
                         .at = spawn.position,
                         .since = m_now});
  }
  void SpawnProxy(p::NpcId npc, const p::NpcSpawn &spawn) {
    Log(std::format("{:.1f} proxy {} asked for", m_now, npc));
    m_proxies.push_back({.npc = npc, .body = Spawn(spawn.record, spawn.position, -1)});
  }

  // Our own copy of a person stands where its stand-in comes, too young to be
  // held back (npcs::kHoldFresh): the stand-in is asked for once it may go, so
  // that the two are never there at once.
  bool OursYoung(const p::NpcSpawn &spawn) const {
    if (!m_options.rules.swaps)
      return false;
    for (const auto &[id, body] : m_bodies)
      if (!body.managed && body.car < 0 && body.entry != 0 && body.record == spawn.record &&
          Visible(body) && !m_hidden.contains(id) &&
          npcs::StandInWaits(static_cast<float>(m_now - body.attachedAt)) &&
          Distance(body.at, spawn.position) < twins::kReach)
        return true;
    return false;
  }

  void Follow() {
    std::set<p::NpcId> more;
    for (const auto &event : m_npcEvents)
      if (const auto *went = std::get_if<events::HostNpcGone>(&event))
        more.insert(went->gone.npc);
    std::vector<SessionEvent> later;
    for (const auto &event : std::exchange(m_npcEvents, {})) {
      if (const auto *spawned = std::get_if<events::HostNpcSpawn>(&event)) {
        const auto &spawn = spawned->spawn;
        if (const auto refused = m_refused.find(spawn.npc); m_options.rules.refusedStays &&
                                                            refused != m_refused.end() &&
                                                            m_now - refused->second < 1.)
          continue;
        const auto how =
            npcs::SpawnFor(FindProxy(spawn.npc) != nullptr, FindNpc(spawn.npc) != nullptr, true,
                           Distance(spawn.position, m_at));
        if (how == npcs::Spawn::Far) {
          m_missing[spawn.npc] = -1.f;
        } else if (how == npcs::Spawn::Show && !more.contains(spawn.npc) && OursYoung(spawn)) {
          later.push_back(event);
        } else if (how == npcs::Spawn::Show) {
          WatchTwin(spawn);
          SpawnProxy(spawn.npc, spawn);
        }
      } else if (const auto *went = std::get_if<events::HostNpcGone>(&event)) {
        auto *proxy = FindProxy(went->gone.npc);
        if (!proxy)
          continue;
        if (went->gone.reason == p::kGoneDead) {
          proxy->dead = true;
          Log(std::format("{:.1f} proxy {} dies", m_now, proxy->npc));
          if (const auto body = m_bodies.find(proxy->body); body != m_bodies.end())
            body->second.dead = true;
        } else {
          Dispose(*proxy);
          std::erase_if(m_proxies, [&](const Proxy &p) { return p.npc == went->gone.npc; });
        }
      }
    }
    m_npcEvents = std::move(later);
    MergeTwins();
    const auto shared = m_endpoint->ProxiedNpcs();
    for (auto &proxy : m_proxies) {
      auto *body = BodyOf(proxy.body);
      if (!body)
        continue;
      if (proxy.seenAt <= 0.)
        proxy.seenAt = m_now;
      if (const auto placed = PlacedOf(proxy.npc); placed != 0)
        proxy.placed = placed; // kept past its death: the record drops it
      if (const auto it = shared.find(proxy.npc); it != shared.end() && !proxy.dead)
        body->at = it->second.position;
    }
  }

  void Dispose(const Proxy &proxy) {
    if (!proxy.native) {
      Delete(proxy.body);
      return;
    }
    if (auto *body = BodyOf(proxy.body); body && !m_hidden.contains(proxy.body))
      HideOwn(*body, false);
  }

  // Npcs.reds ReleaseHeld: a person of our own world held back whom nobody
  // stands in for any more is ours again, and shared from the next round.
  void ReleaseHeld() {
    if (!m_options.rules.standIns)
      return;
    for (auto &[id, body] : m_bodies) {
      if (body.entry == 0 || body.managed || body.dead || !m_faded.contains(id) || ProxyOfBody(id))
        continue;
      const auto stands = StoodInFor(body);
      if (stands >= Stands::Here) {
        m_empty.erase(id);
        continue;
      }
      const double empty = m_now - m_empty.try_emplace(id, m_now).first->second;
      if (!npcs::Released(stands, static_cast<float>(empty), TheirWorld(body)))
        continue;
      // Its stand-in died here and its body is gone: ours is that person
      // (Ledger.reds KeepsOut).
      if (!m_buried.contains(id) && Owes(body)) {
        m_buried.insert(id);
        ++m_counts["kept for its dead"];
        continue;
      }
      if (m_buried.contains(id)) {
        if (m_endpoint->Deaths().OfEntry(body.entry).count > 0)
          continue;
        m_buried.erase(id);
      }
      m_faded.erase(id);
      m_hidden.erase(id);
      body.fadedAt = -1.;
      ++m_counts["released"];
    }
  }

  void Check() {
    std::erase_if(m_hidden, [&](std::uint64_t id) { return !m_bodies.contains(id); });
    std::erase_if(m_faded, [&](std::uint64_t id) { return !m_bodies.contains(id); });
    std::erase_if(m_buried, [&](std::uint64_t id) { return !m_bodies.contains(id); });
    std::erase_if(m_fresh, [&](const auto &entry) { return !m_bodies.contains(entry.first); });
    std::erase_if(m_alone, [&](const auto &entry) { return !m_bodies.contains(entry.first); });
    const auto now = static_cast<float>(m_now);
    const auto shared = m_endpoint->ProxiedNpcs();
    std::set<p::NpcId> lost;
    std::vector<Proxy> kept;
    for (auto &proxy : m_proxies) {
      const auto orphan =
          npcs::Orphan(proxy.dead, false, shared.contains(proxy.npc), proxy.orphanSince, now);
      proxy.orphanSince = orphan.since;
      const auto gone = npcs::BodyGone(!orphan.due, static_cast<float>(proxy.seenAt),
                                       m_bodies.contains(proxy.body), proxy.goneSince, now);
      proxy.goneSince = gone.since;
      if (gone.due && !proxy.dead)
        lost.insert(proxy.npc);
      if (orphan.due || gone.due) {
        Dispose(proxy);
        continue;
      }
      // KeepBody: a body of the game's own that it would take back.
      if (const auto *body = BodyOf(proxy.body);
          body &&
          npcs::OwnBody(proxy.native, false, npcs::Movable(true, proxy.dead, false, false, false),
                        Seen(body->at, 0.5f))) {
        const auto at = body->at;
        const auto record = body->record;
        Dispose(proxy);
        proxy.native = false;
        proxy.body = Spawn(record, at, -1);
        proxy.seenAt = 0.;
        ++m_counts["rebodied"];
      }
      kept.push_back(proxy);
    }
    m_proxies = std::move(kept);
    const bool streamed = npcs::Streamed(static_cast<float>(m_jumpedAt), now);
    std::map<p::NpcId, float> missing;
    for (const auto &[npc, spawn] : shared) {
      if (FindProxy(npc) || FindNpc(npc))
        continue;
      const auto noted = m_missing.find(npc);
      const float first = noted == m_missing.end() ? now : noted->second;
      const auto how = npcs::MissingFor(lost.contains(npc), streamed, true,
                                        Distance(spawn.position, m_at), first, now);
      if (how >= npcs::Missing::Spawn && !OursYoung(spawn)) {
        // One put off, or that came by no event (a load of ours), too.
        if (m_options.rules.lateTwin)
          WatchTwin(spawn);
        SpawnProxy(npc, spawn);
      } else
        missing[npc] = how == npcs::Missing::Far ? -1.f : first;
    }
    m_missing = std::move(missing);
  }

  // Handed to us before its body is here: once it is (Npcs.reds TakeOrWait).
  void TakeOrWait(const p::NpcHandoverState &state, double since) {
    for (const auto &event : std::exchange(m_npcEvents, {})) {
      const auto *spawned = std::get_if<events::HostNpcSpawn>(&event);
      if (m_options.rules.swaps && spawned && spawned->spawn.npc == state.npc &&
          !FindProxy(state.npc)) {
        WatchTwin(spawned->spawn);
        SpawnProxy(state.npc, spawned->spawn);
      } else
        m_npcEvents.push_back(event);
    }
    const auto *proxy = FindProxy(state.npc);
    if (m_options.rules.swaps &&
        npcs::TakeWaits(proxy && BodyOf(proxy->body), proxy && !proxy->dead,
                        static_cast<float>(m_now - since)))
      m_takes.push_back({state, since});
    else
      Take(state);
  }

  void TakeRegionEvents() {
    for (const auto &[state, since] : std::exchange(m_takes, {}))
      TakeOrWait(state, since);
    for (auto &event : std::exchange(m_inbox, {})) {
      if (const auto *give = std::get_if<events::NpcGive>(&event)) {
        Give(give->npc, give->to);
      } else if (const auto *take = std::get_if<events::NpcTake>(&event)) {
        TakeOrWait(take->state, m_now);
      } else if (const auto *owner = std::get_if<events::NpcOwnerChanged>(&event)) {
        if (owner->was == m_you)
          Lost(owner->npc, owner->owner);
      } else if (std::holds_alternative<events::HostNpcSpawn>(event) ||
                 std::holds_alternative<events::HostNpcGone>(event)) {
        m_npcEvents.push_back(std::move(event));
      } else if (const auto *combat = std::get_if<events::Combat>(&event)) {
        if (const auto *strike = std::get_if<p::NpcStrike>(&combat->message))
          if (auto *known = FindNpc(strike->npc))
            if (auto *body = BodyOf(known->body))
              Dies(*body);
      } else if (std::holds_alternative<events::TrafficSpawned>(event) ||
                 std::holds_alternative<events::TrafficLeft>(event) ||
                 std::holds_alternative<events::TrafficGive>(event) ||
                 std::holds_alternative<events::TrafficTake>(event) ||
                 std::holds_alternative<events::TrafficOwnerChanged>(event)) {
        m_carEvents.push_back(std::move(event));
      } else if (std::holds_alternative<events::PropPushed>(event) ||
                 std::holds_alternative<events::PropsMoved>(event) ||
                 std::holds_alternative<events::PropRested>(event) ||
                 std::holds_alternative<events::PropPushRefused>(event)) {
        m_propEvents.push_back(std::move(event));
      }
    }
  }

  void Give(p::NpcId npc, p::PlayerId to) {
    auto *known = FindNpc(npc);
    auto *body = known ? BodyOf(known->body) : nullptr;
    if (!body) {
      ForgetKnown(npc);
      m_endpoint->GiveNpc({.npc = npc, .to = to, .flags = p::kHandoverBlind});
      ++m_counts["given blind"];
      return;
    }
    if (std::exchange(m_killGiven, false)) {
      Dies(*body);
      ++m_counts["died as asked for"];
    }
    if (npcs::GiveRefused(false, known->dead, false, body->dead, false, false, false, false)) {
      m_endpoint->RefuseNpc(npc);
      return;
    }
    Proxy proxy{.npc = npc, .body = known->body, .native = !known->managed, .seenAt = m_now - 2.};
    const auto at = body->at;
    ForgetKnown(npc);
    m_proxies.push_back(proxy);
    m_endpoint->GiveNpc({.npc = npc, .to = to, .position = at, .health = 1.f, .poise = 1.f});
    ++m_counts["given"];
  }

  void Take(const p::NpcHandoverState &state) {
    auto *proxy = FindProxy(state.npc);
    auto *body = proxy ? BodyOf(proxy->body) : nullptr;
    if (!body || npcs::AdoptRefused(proxy->dead, body->dead, false)) {
      if (proxy) {
        Dispose(*proxy);
        std::erase_if(m_proxies, [&](const Proxy &p) { return p.npc == state.npc; });
      }
      m_endpoint->AdoptNpc(state.npc, false);
      m_refused[state.npc] = m_now; // its spawn may still be on its way to us
      ++m_counts["take refused"];
      return;
    }
    m_known.push_back({.npc = state.npc,
                       .body = proxy->body,
                       .placed = PlacedOf(state.npc),
                       .managed = !proxy->native,
                       .seen = true});
    const auto id = proxy->body;
    std::erase_if(m_proxies, [&](const Proxy &p) { return p.npc == state.npc; });
    m_endpoint->AdoptNpc(state.npc, true);
    // A copy of our own we share stands there too (its game went before its
    // own gave way): one of the two goes.
    if (m_options.rules.standIns)
      if (const auto taken = m_endpoint->SharedNpcs().find(state.npc);
          taken != m_endpoint->SharedNpcs().end())
        m_twins.push_back({.npc = state.npc,
                           .owner = m_you,
                           .record = taken->second.record,
                           .at = BodyOf(id)->at,
                           .since = m_now});
    Log(std::format("{:.1f} npc {} taken from player {}", m_now, state.npc, state.from));
    ++m_counts["taken"];
    if (std::exchange(m_killTaken, false)) {
      Dies(*BodyOf(id));
      ++m_counts["died as taken"];
    }
  }

  void Lost(p::NpcId npc, p::PlayerId owner) {
    const auto *known = FindNpc(npc);
    if (!known)
      return;
    auto *body = BodyOf(known->body);
    const Known was = *known;
    ForgetKnown(npc);
    if (owner != p::kNoPlayer && body && !body->dead)
      m_proxies.push_back(
          {.npc = npc, .body = was.body, .native = !was.managed, .seenAt = m_now - 2.});
    else if (was.managed && body && !body->dead)
      Delete(was.body);
  }

  // Our V kills the nearest shared person in reach: its own game's at once,
  // another's by a strike to its owner.
  void Kill() {
    if (!m_kill)
      return;
    Body *best = nullptr;
    p::NpcId npc{};
    bool ours = false;
    const auto look = [&](std::uint64_t id, p::NpcId of, bool mine) {
      auto *body = BodyOf(id);
      if (body && body->car < 0 && !body->dead && Visible(*body) && !body->crowd &&
          PlaceOf(*body) >= 0 && Distance(body->at, m_at) < 30.f &&
          (!best || Distance(body->at, m_at) < Distance(best->at, m_at))) {
        best = body;
        npc = of;
        ours = mine;
      }
    };
    for (const auto &known : m_known)
      look(known.body, known.npc, true);
    for (const auto &proxy : m_proxies)
      look(proxy.body, proxy.npc, false);
    if (!best)
      return;
    m_kill = false;
    if (ours)
      Dies(*best);
    else
      m_endpoint->SendCombat(p::NpcStrike{
          .npc = npc, .damage = 1000.f, .position = best->at, .direction = {0.f, 1.f, 0.f}});
    ++m_counts["kills"];
  }
  int PlaceOf(const Body &body) const {
    for (std::size_t i = 0; i < Places().size(); ++i)
      if (Places()[i].record == body.record && Distance(Places()[i].at, body.at) < kAtPlace)
        return static_cast<int>(i);
    return -1;
  }
  void Dies(Body &body) {
    if (body.dead)
      return;
    body.dead = true;
    if (const auto place = PlaceOf(body); place >= 0)
      m_truth.dead.insert(place);
  }

  void EndSession() {
    for (const auto &proxy : m_proxies)
      if (!proxy.native)
        Delete(proxy.body);
    for (const auto &known : m_known)
      if (known.managed)
        Delete(known.body);
    // ShowHeldBack.
    for (const auto id : m_faded)
      if (const auto body = m_bodies.find(id); body != m_bodies.end())
        body->second.fadedAt = -1.;
    for (const auto &car : m_cars)
      if (car.mine)
        LeaveSpawned(car);
      else
        Retire(car);
    ForgetScripts();
    m_npcEvents.clear();
    m_carEvents.clear();
    m_propEvents.clear();
    ++m_counts["sessions left"];
    Log(std::format("{:.1f} the session is over here", m_now));
  }

  // ---- Traffic.reds ----

  Car *FindCar(p::TrafficId id) {
    for (auto &car : m_cars)
      if (car.id == id)
        return &car;
    return nullptr;
  }
  bool Holds(std::uint64_t body) const {
    return std::ranges::any_of(m_cars, [&](const Car &car) { return car.body == body; });
  }
  static bool Managed(std::uint64_t body) { return body >= kSpawnedBody; }
  static int CarOf(std::uint64_t record) {
    for (std::size_t i = 0; i < Cars().size(); ++i)
      if (Cars()[i].record == record)
        return static_cast<int>(i);
    return -1;
  }
  bool Fixed(const Body &body) const {
    return !body.managed && body.car >= 0 && Cars()[static_cast<std::size_t>(body.car)].fixed;
  }
  bool OwnNear(const p::Vec3 &at, std::uint64_t record) {
    for (const auto &[id, body] : m_bodies)
      if (body.car >= 0 && !body.managed && m_now >= body.attachedAt && !Holds(id) &&
          Distance(body.at, at) < 5.f)
        return true;
    for (const auto &car : m_cars)
      if (const auto *other = BodyOf(car.body)) {
        const float reach = !car.mine ? 2.5f
                            : m_options.rules.pairsCars && car.record == record
                                ? traffic::kPairMetres
                                : -1.f;
        if (Distance(other->at, at) < reach)
          return true;
      }
    return false;
  }
  p::Vec3 Spot(const Car &car) const {
    const auto &shared = m_endpoint->SharedTraffic();
    const auto it = shared.find(car.id);
    return it == shared.end() ? car.at : it->second.position;
  }
  void Retire(const Car &car) {
    Log(std::format("{:.1f} vehicle {} retired, body {:x}", m_now, car.id, car.body));
    if (traffic::RetireStep(car.own, car.body != 0, Managed(car.body), false, false, false) ==
        traffic::Retire::Delete)
      Delete(car.body);
  }
  void LeaveSpawned(const Car &car) {
    if (car.mine && car.body != 0 && Managed(car.body) &&
        std::ranges::find(m_left, car.body, &std::pair<std::uint64_t, double>::first) ==
            m_left.end())
      m_left.emplace_back(car.body, m_now);
  }
  // Leftovers.reds: once nobody is in it for 5 s and out of our sight.
  void SweepLeft() {
    std::erase_if(m_left, [&](const auto &left) {
      const auto body = m_bodies.find(left.first);
      if (body == m_bodies.end())
        return true;
      const float far = Distance(body->second.at, m_at);
      if (m_now - left.second < 5. || far < 40.f || (far < 120.f && Seen(body->second.at, 2.5f)))
        return false;
      m_bodies.erase(body);
      return true;
    });
  }
  void TakeAsBody(Car &car, std::uint64_t body) {
    if (car.body != 0 && car.body != body)
      Retire(car);
    car.body = body;
    car.goneSince = 0.f;
    car.goneTries = 0;
    BecomeProxy(car);
  }
  void BecomeProxy(Car &car) {
    car.mine = false;
    car.givenAt = m_now;
    if (const auto *body = BodyOf(car.body))
      car.at = body->at;
    if (!Managed(car.body))
      car.own = true;
  }
  float ApartOf(const Car &car, std::uint64_t id, const p::Vec3 &there, const p::Vec3 &at) const {
    const auto known = m_spots.find(id);
    const bool same = m_options.rules.movedKnown && known != m_spots.end() &&
                      traffic::SameSpot(car.spot, known->second);
    return m_options.rules.lateCar && (same || traffic::AtSpot(car.spot, there))
               ? 0.f
               : Distance(there, at);
  }
  bool AdoptOwn(Car &car, const p::Vec3 &at) {
    if (!m_options.rules.pairsCars)
      return false;
    for (const auto &[id, body] : m_bodies)
      if (body.car >= 0 && !body.managed && body.record == car.record && !Holds(id) &&
          m_now >= body.attachedAt &&
          traffic::AdoptsOwn(ApartOf(car, id, body.at, at), false, true)) {
        TakeAsBody(car, id);
        ++m_counts["cars adopted"];
        return true;
      }
    return false;
  }
  // Traffic.reds TakesOver: a car of our own world that streams in where a
  // body we spawned stands for that very car (its proxy, or one we took
  // over) is its body from now on; the one we spawned goes.
  bool TakesOver(std::uint64_t id, const Body &body) {
    for (auto &car : m_cars) {
      if (car.record != body.record || (car.body != 0 && !Managed(car.body)))
        continue;
      // (A proxy's body may be asked for and not here yet, or put off.)
      const auto *old = BodyOf(car.body);
      if ((car.mine && !old) ||
          !traffic::TakesOver(car.mine, false, false, p::kTrafficParked, 1.f,
                              ApartOf(car, id, body.at, car.mine ? old->at : Spot(car))))
        continue;
      if (car.mine) {
        m_bodies.at(id).at = old->at;
        Delete(car.body);
        car.body = id;
      } else {
        TakeAsBody(car, id);
      }
      ++m_counts["cars taken as bodies"];
      return true;
    }
    return false;
  }
  bool Reclaim(Car &car, const p::Vec3 &at) {
    if (!m_options.rules.takesBackLeft)
      return false;
    for (auto it = m_left.begin(); it != m_left.end(); ++it) {
      auto *body = BodyOf(it->first);
      if (!body || body->record != car.record || Distance(body->at, at) >= 5.f)
        continue;
      car.body = it->first;
      body->at = at;
      m_left.erase(it);
      ++m_counts["cars taken back"];
      return true;
    }
    return false;
  }
  void OnSpawn(p::TrafficId id, std::uint64_t record, const p::Vec3 &at, std::uint64_t spot) {
    if (FindCar(id))
      return;
    Car car{.id = id, .record = record, .spot = spot, .at = at};
    Log(std::format("{:.1f} vehicle {} shown at {:.0f} {:.0f}", m_now, id, at.x, at.y));
    if (!Reclaim(car, at) && !AdoptOwn(car, at) && !OwnNear(at, record))
      car.body = Spawn(record, at, CarOf(record));
    m_cars.push_back(car);
  }

  void FollowCars() {
    for (const auto &event : std::exchange(m_carEvents, {})) {
      if (const auto *spawned = std::get_if<events::TrafficSpawned>(&event)) {
        OnSpawn(spawned->spawn.id, spawned->spawn.record, spawned->spawn.position,
                spawned->spawn.entity);
      } else if (const auto *left = std::get_if<events::TrafficLeft>(&event)) {
        if (auto *car = FindCar(left->gone.id); car && !car->mine) {
          Retire(*car);
          std::erase_if(m_cars, [&](const Car &c) { return c.id == left->gone.id; });
        }
      } else if (const auto *give = std::get_if<events::TrafficGive>(&event)) {
        auto *car = FindCar(give->id);
        const auto *body = car ? BodyOf(car->body) : nullptr;
        if (!body || traffic::CarGiveRefused(car->mine, false, false, false, false, false)) {
          m_endpoint->AnswerTraffic(give->id, false);
          continue;
        }
        m_endpoint->GiveTraffic({.id = car->id,
                                 .to = give->to,
                                 .position = body->at,
                                 .orientation = QuatOfYaw(0.f),
                                 .flags = p::kTrafficParked});
        BecomeProxy(*car);
        ++m_counts["cars given"];
        Log(std::format("{:.1f} vehicle {} given to player {}", m_now, give->id, give->to));
      } else if (const auto *take = std::get_if<events::TrafficTake>(&event)) {
        auto *car = FindCar(take->state.id);
        auto *body = car ? BodyOf(car->body) : nullptr;
        if (!body) {
          if (car) {
            Retire(*car);
            std::erase_if(m_cars, [&](const Car &c) { return c.id == take->state.id; });
          }
          m_endpoint->AnswerTraffic(take->state.id, false);
          continue;
        }
        car->mine = car->seen = true;
        car->own = false;
        body->at = take->state.position;
        // Traffic.reds JoinOurs.
        if (m_options.rules.takenJoins && Managed(car->body))
          for (auto &other : m_cars)
            if (auto *ours = BodyOf(other.body);
                ours && other.mine && other.id != car->id && other.record == car->record &&
                !Managed(other.body) && traffic::SameSpot(car->spot, other.spot)) {
              ours->at = take->state.position;
              Delete(std::exchange(car->body, other.body));
              ++m_counts["cars taken that joined ours"];
              m_endpoint->SendTrafficGone({.id = other.id, .reason = p::kTrafficAway});
              const auto gone = other.id;
              std::erase_if(m_cars, [&](const Car &c) { return c.id == gone; });
              car = FindCar(take->state.id);
              break;
            }
        m_endpoint->AnswerTraffic(take->state.id, true);
        ++m_counts["cars taken"];
        Log(std::format("{:.1f} vehicle {} taken, body {:x}", m_now, take->state.id, car->body));
      } else if (const auto *changed = std::get_if<events::TrafficOwnerChanged>(&event)) {
        if (auto *car = FindCar(changed->id); car && car->mine && changed->owner != m_you) {
          if (BodyOf(car->body))
            BecomeProxy(*car);
          else
            car->mine = false;
        }
      }
    }
    // Drive: each proxy where its owner says.
    for (auto &car : m_cars)
      if (!car.mine)
        if (auto *body = BodyOf(car.body)) {
          const auto at = Spot(car);
          car.at = body->at = at;
        }
  }

  void ShareCars() {
    const bool owns = m_endpoint->OwnsArea();
    std::vector<p::Vec3> viewers{m_at};
    std::vector<float> others;
    std::vector<p::PlayerId> players;
    for (const auto player : m_endpoint->Linked())
      if (const auto place = m_endpoint->Places().find(player);
          place != m_endpoint->Places().end() && place->second.known) {
        viewers.push_back(place->second.position);
        players.push_back(player);
      }
    p::TrafficStates states;
    for (auto &car : m_cars) {
      if (!car.mine)
        continue;
      auto *body = BodyOf(car.body);
      if (!body && m_bodies.contains(car.body))
        continue; // not attached yet
      if (!body) {
        // HandsLost: our world let it go; the partner beside it runs it on.
        std::vector<float> distances;
        for (const auto player : players)
          distances.push_back(Distance(m_endpoint->Places().at(player).position, car.at));
        if (const auto heir = traffic::StreamedHeir(distances); heir >= 0) {
          m_endpoint->GiveTraffic({.id = car.id,
                                   .to = players[static_cast<std::size_t>(heir)],
                                   .position = car.at,
                                   .orientation = QuatOfYaw(0.f),
                                   .flags = p::kTrafficParked});
          car.mine = car.own = false;
          car.body = 0;
          car.goneSince = 0.f;
          car.goneTries = 0;
          ++m_counts["cars lost and given"];
          continue;
        }
      }
      car.seen = false;
      // LeavesOneSided, Remove: a crowd's parked car where another game runs
      // our area leaves our world, out of sight.
      if (body && !Managed(car.body) && !Fixed(*body) &&
          traffic::LeavesOneSided(true, false, owns, false, false, p::kTrafficParked) &&
          Remove(car.body))
        body = nullptr;
      if (body && TakesPair(car, *body, owns))
        body = nullptr;
      const float nearest = body ? traffic::Nearest(body->at, viewers) : 1e6f;
      if (traffic::OursStep(body != nullptr, false, false, nearest, traffic::KeepReach(false)) !=
          traffic::Ours::Drop) {
        car.seen = true;
        if (Distance(car.at, body->at) > 0.05f)
          states.cars.push_back(traffic::Pack(
              {.id = car.id, .position = body->at, .orientation = QuatOfYaw(0.f), .velocity = {}}));
        car.at = body->at;
      }
    }
    // ShareNew.
    std::vector<std::uint64_t> fresh;
    for (const auto &[id, body] : m_bodies) {
      if (body.car < 0 || body.managed || m_now < body.attachedAt)
        continue;
      m_spots.try_emplace(id, traffic::SpotId(body.at));
      if (!Holds(id))
        fresh.push_back(id);
    }
    std::erase_if(m_spots, [&](const auto &spot) { return !m_bodies.contains(spot.first); });
    for (const auto id : fresh) {
      const auto body = m_bodies.at(id);
      if (m_options.rules.lateCar && TakesOver(id, body))
        continue;
      const bool held = !owns && !Fixed(body);
      if (held) {
        Remove(id);
        continue;
      }
      if (!traffic::MayAnnounce(owns, false, held, false, false) ||
          traffic::PlaceStep(traffic::Nearest(body.at, viewers), false,
                             static_cast<std::int32_t>(m_cars.size()), false,
                             0.f) != traffic::Place::Announce)
        continue;
      m_carCounter = traffic::NextCounter(m_carCounter);
      Car car{.id = p::MakeTrafficId(m_you, m_carCounter),
              .record = body.record,
              .body = id,
              .spot = m_options.rules.keepsSpot ? m_spots.at(id) : traffic::SpotId(body.at),
              .at = body.at,
              .mine = true,
              .seen = true};
      m_endpoint->SendTrafficSpawn({.id = car.id,
                                    .record = car.record,
                                    .appearance = CName("default"),
                                    .entity = car.spot,
                                    .position = body.at,
                                    .orientation = QuatOfYaw(0.f),
                                    .flags = p::kTrafficParked});
      m_cars.push_back(car);
      ++m_counts["cars announced"];
      Log(std::format("{:.1f} vehicle {} announced, body {:x}", m_now, car.id, id));
    }
    std::erase_if(m_cars, [&](const Car &car) {
      if (traffic::KeptShared(car.mine, car.seen))
        return false;
      Log(std::format("{:.1f} vehicle {} leaves our street, body {:x}", m_now, car.id, car.body));
      LeaveSpawned(car);
      m_endpoint->SendTrafficGone({.id = car.id, .reason = p::kTrafficAway});
      return true;
    });
    if (std::exchange(m_shove, false))
      for (auto &car : m_cars)
        if (car.mine)
          if (auto *body = BodyOf(car.body); body && Distance(body->at, m_at) < 60.f) {
            body->at = body->at + p::Vec3{0.f, -6.f, 0.f};
            ++m_counts["cars shoved"];
            break;
          }
    if (!states.cars.empty()) {
      states.seq = ++m_carSeq;
      m_endpoint->SendTrafficStates(std::move(states));
    }
  }

  bool Remove(std::uint64_t id) {
    const auto body = m_bodies.find(id);
    if (body == m_bodies.end() || Seen(body->second.at, 2.5f) || m_now - m_removedAt < 0.5)
      return false;
    m_removedAt = m_now;
    m_bodies.erase(body);
    m_removed.insert(id);
    ++m_counts["cars removed"];
    return true;
  }

  // Traffic.reds SpotTwin: once a second.
  Car *SpotTwin(Car &car) {
    if (m_now < car.twinAt)
      return nullptr;
    car.twinAt = m_now + 1.;
    Car *twin = nullptr;
    for (auto &other : m_cars)
      if (!other.mine && other.record == car.record && traffic::SameSpot(car.spot, other.spot) &&
          (!twin || other.id < twin->id))
        twin = &other;
    if (!twin) {
      car.twinSince = 0.;
      return nullptr;
    }
    if (car.twinSince <= 0.)
      car.twinSince = m_now;
    // traffic::YieldsSpot
    return twin->id < car.id && m_now - car.twinSince >= 2. ? twin : nullptr;
  }
  bool TakesPair(Car &car, const Body &body, bool owns) {
    if (!m_options.rules.pairsCars)
      return false;
    if (owns) {
      Car *twin = m_options.rules.yieldsSpot ? SpotTwin(car) : nullptr;
      if (!twin)
        return false;
      TakeAsBody(*twin, car.body);
      car.body = 0;
      ++m_counts["cars that gave way at their spot"];
      Log(std::format("{:.1f} vehicle {} of ours gives way to {} at its spot", m_now, car.id,
                      twin->id));
      return true;
    }
    const auto apart = [&](const Car &other) {
      return m_options.rules.lateCar && traffic::SameSpot(car.spot, other.spot)
                 ? 0.f
                 : Distance(body.at, Spot(other));
    };
    Car *pair = nullptr;
    for (auto &other : m_cars)
      if (!other.mine && other.record == car.record && (!pair || apart(other) < apart(*pair)))
        pair = &other;
    if (!pair || !traffic::Paired(owns, apart(*pair), false))
      return false;
    TakeAsBody(*pair, car.body);
    if (m_options.rules.pairKeepsNoBody)
      car.body = 0;
    ++m_counts["cars paired"];
    Log(std::format("{:.1f} vehicle {} of ours is {} ", m_now, car.id, pair->id));
    return true;
  }

  void CheckCars() {
    const auto now = static_cast<float>(m_now);
    const bool rebuilt = traffic::Rebuilt(static_cast<float>(m_jumpedAt), now);
    const auto shown = m_endpoint->ProxiedTraffic();
    for (const auto &[id, spawn] : shown) {
      auto *car = FindCar(id);
      if (!car) {
        const auto since = m_missingCars.try_emplace(id, now).first->second;
        if (traffic::MissingDue(since, now))
          OnSpawn(id, spawn.record, spawn.position, spawn.entity);
        continue;
      }
      const bool body = BodyOf(car->body) != nullptr;
      if (!traffic::ProxyChecked(car->mine, false, car->own, body))
        continue;
      if (car->own) {
        car->own = false;
        car->goneSince = 0.f;
        car->body = 0;
      }
      const auto step = traffic::GoneStep(BodyOf(car->body) != nullptr,
                                          m_bodies.contains(car->body), car->goneSince);
      const float wait = traffic::RespawnWait(car->goneTries);
      if (step == traffic::Gone::Present) {
        car->goneSince = 0.f;
        car->goneTries = 0;

      } else if (step == traffic::Gone::Spawning) {
        car->goneSince = 0.f;
      } else if (step == traffic::Gone::Since) {
        car->goneSince = now;
      } else if (AdoptOwn(*car, Spot(*car))) {
        car->goneSince = 0.f;
      } else if (OwnNear(car->at, car->record) || Distance(car->at, m_at) > 250.f) {
        car->goneSince = now;
      } else if (traffic::RespawnDue(car->body != 0, car->goneSince, wait, now)) {
        const bool first = car->body == 0;
        Delete(car->body);
        car->goneTries += first ? 0 : 1;
        car->body = Spawn(car->record, Spot(*car), CarOf(car->record));
        car->goneSince = 0.f;
        if (traffic::RespawnSaid(first, rebuilt, car->goneTries) == traffic::Respawned::Fallback)
          Find(std::format("block: street body respawned: vehicle {}'s body was gone", id));
      }
    }
    std::erase_if(m_missingCars, [&](const auto &entry) {
      return !traffic::StillMissing(shown.contains(entry.first), FindCar(entry.first) != nullptr);
    });
    std::erase_if(m_cars, [&](const Car &car) {
      if (m_now - car.givenAt < 1. || !traffic::Orphaned(car.mine, shown.contains(car.id), false,
                                                         m_endpoint->TrafficOwnerOf(car.id), m_you))
        return false;
      Retire(car);
      return true;
    });
  }

  // ---- A crate every game has: pushed, answered ----

  void Push(std::uint64_t nowUs) {
    if (!Joined() || m_loading || Distance(m_at, kCrateAt) > 60.f || m_endpoint->OwnsArea() ||
        m_pushed)
      return;
    m_pushed = nowUs;
    m_endpoint->SendPropPush(
        {.entity = kCrate, .part = 0, .position = kCrateAt, .velocity = {0.f, 2.f, 0.f}});
    ++m_counts["pushes"];
  }
  void Props() {
    const auto nowUs = net::NowUs();
    for (const auto &event : std::exchange(m_propEvents, {})) {
      if (const auto *pushed = std::get_if<events::PropPushed>(&event)) {
        // A push we were asked for: its game answers it, whatever moved
        // meanwhile. Late by a tick or two, as the scripts are.
        m_moving = Moving{.player = pushed->push.player, .atUs = nowUs + 60'000};
      } else {
        m_pushed.reset(); // the word our push waited for
      }
    }
    if (m_moving && nowUs >= m_moving->atUs) {
      if (Distance(m_at, kCrateAt) > kPeopleOut) {
        m_endpoint->SendPropRefused({.player = m_moving->player,
                                     .entity = kCrate,
                                     .part = 0,
                                     .reason = p::PropRefusal::Absent});
        ++m_counts["pushes refused"];
      } else {
        m_endpoint->SendPropRest(
            {.entity = kCrate,
             .part = 0,
             // (Never the very place it had: the same rest again is no news.)
             .position = kCrateAt + p::Vec3{m_random.Between(-1.f, 1.f), 0.f, 0.f},
             .orientation = QuatOfYaw(0.f)});
      }
      m_moving.reset();
    }
    // Objects.reds puts the prop back 2 s after a push nothing answered.
    if (m_pushed && nowUs - *m_pushed > 3 * kSecond) {
      Find("block: push unanswered: the crate our V pushed was put back, no word of its game");
      m_pushed.reset();
    }
  }

  std::size_t m_index;
  const BlockOptions &m_options;
  Truth &m_truth;
  Random m_random;
  Timing m_timing{};
  std::unique_ptr<net::Shaper> m_shaper;
  std::unique_ptr<Endpoint> m_endpoint;
  std::unique_ptr<Referee> m_referee;
  std::uint16_t m_hostPort{};
  std::uint64_t m_joins{};
  std::deque<SessionEvent> m_inbox;
  std::vector<SessionEvent> m_npcEvents, m_carEvents, m_propEvents;

  p::PlayerId m_you{};
  p::Vec3 m_at, m_goal, m_landsAt;
  float m_yaw{};
  double m_now{1.}, m_lastRound{}, m_lastCheck{}, m_jumpedAt{-100.}, m_unlistedAt{}, m_nextPasser{},
      m_removedAt{-10.};
  double m_lastRelease{};
  std::uint64_t m_nextTickUs{}, m_nextStateUs{}, m_loadingUntilUs{};
  bool m_loading{}, m_loadingSave{}, m_newProcess{}, m_wasIn{};
  bool m_kill{}, m_killGiven{}, m_killTaken{}, m_shove{};

  std::map<std::uint64_t, Body> m_bodies;
  std::uint64_t m_spawned{};
  std::uint32_t m_npcCounter{}, m_carCounter{}, m_seq{}, m_carSeq{};
  std::vector<Known> m_known;
  std::vector<Proxy> m_proxies;
  std::vector<Twin> m_twins;
  std::map<std::uint64_t, double> m_fresh;
  std::map<std::uint64_t, double> m_alone, m_empty;
  std::set<std::uint64_t> m_hidden, m_faded, m_buried;
  std::vector<std::uint64_t> m_unlisted;
  std::map<p::NpcId, float> m_missing;
  std::map<p::NpcId, double> m_refused;
  std::vector<std::pair<p::NpcHandoverState, double>> m_takes;
  std::map<std::uint64_t, std::pair<p::NpcId, double>> m_renumbered;
  std::vector<Car> m_cars;
  std::map<std::uint64_t, std::uint64_t> m_spots; // our own cars', as first seen
  std::map<p::TrafficId, float> m_missingCars;
  std::vector<std::pair<std::uint64_t, double>> m_left;
  std::set<std::uint64_t> m_removed;
  struct Moving {
    p::PlayerId player{};
    std::uint64_t atUs{};
  };
  std::optional<Moving> m_moving;
  std::optional<std::uint64_t> m_pushed;
  std::set<std::string> m_told;

public:
  double m_longestInSight{};
};

// Before a V's eyes: this near, and in its sight.
constexpr float kInView = 30.f;
// What one look (every 50 ms) counts for at most.
constexpr double kLookAtMost = 0.1;
// Games running at once in one process: more, and a small machine starves
// them all, each second of theirs a few looks.
constexpr std::size_t kGamesAtOnce = 24;

// One run: its games, its plan, the check of every screen.
class BlockRun {
public:
  explicit BlockRun(const BlockOptions &options)
      : m_options(options), m_plan(options.plan.empty() ? BlockPlan(options) : options.plan) {
    std::ranges::stable_sort(m_plan, {}, &BlockStep::at);
    // The corner's three (places 0 to 2), or the vendor across it (5).
    if (options.differ == 1)
      m_truth.absent[0] = {0, 1, 2};
    if (options.differ == 2) {
      m_truth.story = {5};
      for (std::size_t i = 0; i < options.games; ++i)
        if (i != 1)
          m_truth.absent[i] = {5};
    }
    Random random(options.seed);
    for (std::size_t i = 0; i < options.games; ++i)
      m_games.push_back(std::make_unique<BlockGame>(i, m_options, m_truth, random.Fork()));
    m_startUs = net::NowUs();
    for (auto &game : m_games) {
      std::string error;
      if (!game->Start(m_games.front()->Port(), error)) {
        m_failed = "block: a game did not start: " + error;
        return;
      }
    }
  }
  bool Over() const { return !m_failed.empty() || Elapsed() >= m_options.seconds; }
  double Elapsed() const { return static_cast<double>(net::NowUs() - m_startUs) / 1e6; }

  void Step() {
    if (Over())
      return;
    while (m_next < m_plan.size() && m_plan[m_next].at <= Elapsed()) {
      const auto &step = m_plan[m_next++];
      if (step.game < m_games.size()) {
        if (m_options.log)
          m_options.log("plan: " + Describe(step));
        m_games[step.game]->Do(step, net::NowUs());
      }
    }
    for (auto &game : m_games)
      game->Step(net::NowUs());
    const auto nowUs = net::NowUs();
    if (nowUs >= m_nextLookUs) {
      m_nextLookUs = nowUs + 50'000;
      Look();
    }
  }

  BlockResult Take() {
    BlockResult result;
    if (!m_failed.empty()) {
      result.findings.push_back(m_failed);
      return result;
    }
    result.joined = true;
    result.doubled = m_doubled;
    result.missing = m_missing;
    result.cars = m_cars;
    for (const auto &[game, since] : m_since)
      for (const auto &[key, from] : since)
        Lasted(key, from);
    while (!m_seenFor.empty())
      SeenOver(*m_seenFor.begin()->first.first, std::string(m_seenFor.begin()->first.second));
    result.seen = m_seenLong;
    result.doubledSeen = m_doubledSeen;
    result.missingSeen = m_missingSeen;
    result.longestDoubledSeen = m_longestSeen.first;
    result.longestMissingSeen = m_longestSeen.second;
    result.longestDoubled = m_longest.first;
    result.longestMissing = m_longest.second;
    for (auto &game : m_games) {
      game->Stop();
      result.joined = result.joined && game->m_everJoined;
      result.violations += game->m_violations;
      result.findings.insert(result.findings.end(), game->m_findings.begin(),
                             game->m_findings.end());
      for (const auto &[what, count] : game->m_counts)
        result.counts[what] += count;
      result.longestInSight = std::max(result.longestInSight, game->m_longestInSight);
    }
    return result;
  }

private:
  // `wrong` on this screen, for how long (its V's own clock: a loading
  // screen stands still, and a machine that did not run the games for a
  // moment counts as one look): told past the grace.
  // `inView`: before this V's eyes (within kInView of it, in its sight).
  void Judge(BlockGame &game, const std::string &key, bool wrong, const std::string &what,
             double grace = kBlockGrace, bool inView = false) {
    if (wrong && inView)
      SeenWrong(game, key, what);
    else
      SeenOver(game, key);
    auto &since = m_since[&game];
    if (wrong && key.find("alone") == std::string::npos && key.find("car") == std::string::npos)
      (key.starts_with("tw") || key.starts_with("too m") ? m_doubled : m_missing) += 0.05;
    if (wrong && key.starts_with("car"))
      m_cars += 0.05;
    if (!wrong) {
      if (const auto was = since.find(key); was != since.end())
        Lasted(key, was->second);
      since.erase(key);
      return;
    }
    const auto [begun, first] = since.try_emplace(key, 0.);
    if (first)
      game.Note(std::format("{:.1f} episode {} begins: {}", game.Now(), key, what));
    else
      begun->second += m_ran.at(&game);
    if (m_options.grace > 0.)
      grace = std::max(grace, m_options.grace);
    if (begun->second > grace)
      game.Find(std::format("block: {}: {} for over {:.0f} s", key, what, grace));
  }

  void SeenOver(BlockGame &game, const std::string &key) {
    const auto lasted = m_seenFor.find({&game, key});
    if (lasted == m_seenFor.end())
      return;
    if (lasted->second.first >= kBlockSeen)
      m_seenLong.push_back(lasted->second);
    m_seenFor.erase(lasted);
  }

  void SeenWrong(BlockGame &game, const std::string &key, const std::string &what) {
    const bool doubled = key.starts_with("tw") || key.starts_with("too m");
    auto &total = doubled ? m_doubledSeen : m_missingSeen;
    auto &longest = doubled ? m_longestSeen.first : m_longestSeen.second;
    const double ran = m_ran.at(&game);
    total += ran;
    auto &lasted = m_seenFor[{&game, key}];
    if (lasted.second.empty())
      lasted.second =
          std::format("game {}, {:.1f} s: {}, {}", game.Number(), game.Now(), key, what);
    lasted.first += ran;
    longest = std::max(longest, lasted.first);
  }

  // A copy of its own on this screen where a partner's world near it has
  // nobody: gone within the wait in sight (npcs::kHoldInSight) and a moment.
  void LookAtTheCleared(BlockGame &game) {
    for (std::size_t i = 0; i < Places().size(); ++i)
      if (m_truth.Differs(static_cast<int>(i)))
        Judge(game, std::format("cleared {:x}", 100 + i), game.StandsUnshared(static_cast<int>(i)),
              "one of its own stands where the world of a player near it has nobody",
              npcs::kHoldInSight + 4.);
  }

  void Look() {
    for (auto &game : m_games) {
      auto &looked = m_looked.try_emplace(game.get(), game->Now()).first->second;
      m_ran[game.get()] = std::min(game->Now() - looked, kLookAtMost);
      looked = game->Now();
      if (!game->Playing()) {
        m_since[game.get()].clear();
        continue;
      }
      LookAtPeople(*game);
      LookAtTheCleared(*game);
      LookAtCars(*game);
    }
    LookAtPassers();
  }

  void Lasted(const std::string &key, double seconds) {
    if (key.find("alone") != std::string::npos || key.starts_with("car"))
      return;
    auto &longest =
        key.starts_with("tw") || key.starts_with("too m") ? m_longest.first : m_longest.second;
    longest = std::max(longest, seconds);
  }

  void LookAtPeople(BlockGame &game) {
    std::set<std::uint64_t> entries;
    for (std::size_t i = 0; i < Places().size(); ++i) {
      const auto &place = Places()[i];
      const int person = static_cast<int>(i);
      if (m_truth.unsure.contains(person) || m_truth.dead.contains(person))
        entries.insert(place.entry);
    }
    for (std::size_t i = 0; i < Places().size(); ++i) {
      const auto &place = Places()[i];
      const auto key = std::format("{:x}", 100 + i);
      const bool near = Distance(game.At(), place.at) < kNear;
      // One of an entry died: which of our own copies is kept out is the
      // ledger's count, not a place (Ledger.reds Buries).
      const bool judged =
          near && !entries.contains(place.entry) && !m_truth.Differs(static_cast<int>(i));
      bool waits = false;
      const int count = judged ? game.Standing(place.at, place.record, waits) : 1;
      const bool inView = Distance(game.At(), place.at) < kInView && game.InSight(place.at);
      Judge(game, "twice " + key, count > 1,
            std::format("{} bodies of one person ({})", count, game.Say(place.at, place.record)),
            kBlockGrace, inView);
      Judge(game, "missing " + key, count < 1 && !game.KeptOut(static_cast<int>(i)),
            std::format("nobody where a person stands ({})", game.Say(place.at, place.record)),
            kBlockGrace, inView);
    }
    // An entry with its dead: as many alive as are left, no more.
    std::set<std::uint64_t> done;
    for (std::size_t i = 0; i < Places().size(); ++i) {
      const auto &place = Places()[i];
      if (!entries.contains(place.entry) || !done.insert(place.entry).second)
        continue;
      int left = 0;
      bool unsure = false, kept = false, differs = false;
      for (std::size_t k = 0; k < Places().size(); ++k)
        if (Places()[k].entry == place.entry) {
          left += m_truth.dead.contains(static_cast<int>(k)) ? 0 : 1;
          unsure = unsure || m_truth.unsure.contains(static_cast<int>(k));
          differs = differs || m_truth.Differs(static_cast<int>(k));
          kept = kept || game.KeptOut(static_cast<int>(k));
        }
      const bool judged = !unsure && Distance(game.At(), place.at) < kNear && !differs;
      bool waits = false;
      const int count = judged ? game.OfEntry(place.entry, waits) : left;
      const auto key = std::format("entry {:x}", place.entry);
      Judge(game, "too many " + key, count > left,
            std::format("{} alive of {} left, {} dead in the ledger ({})", count, left,
                        game.DeathsOf(place.entry), game.Say(place.at, place.record)),
            kBlockGrace + 1., // the death's way through the host
            Distance(game.At(), place.at) < kInView && game.InSight(place.at));
      Judge(game, "too few " + key, count < left && !kept,
            std::format("{} alive of {} left, {} dead in the ledger ({})", count, left,
                        game.DeathsOf(place.entry), game.Say(place.at, place.record)),
            kBlockGrace, Distance(game.At(), place.at) < kInView && game.InSight(place.at));
    }
  }

  void LookAtCars(BlockGame &game) {
    for (std::size_t i = 0; i < Cars().size(); ++i) {
      const auto &car = Cars()[i];
      const bool near = Distance(game.At(), car.at) < 60.f;
      const int count = near ? game.CarsOf(car.record) : 1;
      Judge(game, std::format("car twice {}", i), count > 1,
            std::format("{} bodies of one parked car ({})", count, game.Say(car.at, car.record)));
      // A parked crowd car another game's street lacks goes for good.
      Judge(game, std::format("car missing {}", i), count < 1 && car.fixed,
            std::format("no body of a parked car ({})", game.Say(car.at, car.record)));
    }
  }

  // A passer-by one V sees exists for both.
  void LookAtPassers() {
    for (auto &game : m_games) {
      if (!game->Playing())
        continue;
      const auto passers = game->Passers();
      for (auto &other : m_games) {
        if (other == game || !other->Playing() || !game->LinkedWith(other->You()) ||
            !other->LinkedWith(game->You()))
          continue;
        for (const auto &passer : passers)
          Judge(*game, std::format("alone {:x} {}", passer.body, other->You()),
                Distance(passer.at, game->At()) < kNear &&
                    Distance(passer.at, other->At()) < kNear &&
                    (passer.npc == 0 || !other->Shows(passer.npc) && !other->Awaits(passer.npc)),
                std::format("a passer-by (npc {}) on this screen, not on player {}'s", passer.npc,
                            other->You()));
      }
    }
  }

  BlockOptions m_options;
  std::vector<BlockStep> m_plan;
  std::size_t m_next{};
  Truth m_truth;
  std::vector<std::unique_ptr<BlockGame>> m_games;
  std::map<BlockGame *, std::map<std::string, double>> m_since; // seconds each has lasted
  std::map<BlockGame *, double> m_looked, m_ran;                // when, and how long before it
  std::uint64_t m_startUs{}, m_nextLookUs{};
  std::string m_failed;
  double m_doubled{}, m_missing{}, m_cars{};
  std::pair<double, double> m_longest;
  // The same before a V's eyes, summed and the longest of each.
  double m_doubledSeen{}, m_missingSeen{};
  std::pair<double, double> m_longestSeen;
  std::map<std::pair<BlockGame *, std::string>, std::pair<double, std::string>> m_seenFor;
  std::vector<std::pair<double, std::string>> m_seenLong;
};
} // namespace

std::string Describe(const BlockStep &step) {
  static constexpr const char *kNames[] = {
      "walks", "jumps",          "leaves",         "vanishes", "joins",       "loads a save",
      "kills", "kills as given", "kills as taken", "pushes",   "shoves a car"};
  const bool goes = step.what == BlockStep::What::Walk || step.what == BlockStep::What::Jump;
  return std::format("{:.1f} s: game {} {}{}", step.at, step.game + 1,
                     kNames[static_cast<std::size_t>(step.what)],
                     goes ? std::format(" to {:.0f} {:.0f}", step.to.x, step.to.y) : "");
}

std::vector<BlockStep> BlockPlan(const BlockOptions &options) {
  using What = BlockStep::What;
  Random random(options.seed * 977 + 13);
  std::vector<BlockStep> plan;
  // The corner, its edge, past an owner's reach, past the links, the street's
  // other end.
  const auto somewhere = [&]() -> p::Vec3 {
    constexpr std::array<float, 6> kFar{4.f, 25.f, 70.f, 110.f, 165.f, 230.f};
    const float x = kFar[random.Index(kFar.size())];
    return {x + random.Between(-3.f, 3.f), random.Between(-9.f, -5.f), 0.f};
  };
  for (std::size_t game = 0; game < options.games; ++game) {
    double at = random.Between(2.f, 5.f);
    bool in = true;
    while (at < options.seconds - 4.) {
      const auto roll = random.Unit();
      BlockStep step{.at = at, .game = game};
      if (!in) {
        step.what = What::Join;
        in = true;
      } else if (roll < 0.50) {
        step.what = What::Walk;
        step.to = somewhere();
      } else if (roll < 0.60) {
        step.what = What::Jump;
        step.to = somewhere();
      } else if (roll < 0.67) {
        step.what = What::Load;
      } else if (roll < 0.72) {
        step.what = What::Kill;
      } else if (roll < 0.76) {
        step.what = What::KillGiven;
      } else if (roll < 0.80) {
        step.what = What::KillTaken;
      } else if (roll < 0.86) {
        step.what = What::Push;
      } else if (roll < 0.91) {
        step.what = What::Shove;
      } else if (game != 0) {
        step.what = random.Chance(0.6) ? What::Leave : What::Vanish;
        in = false;
      } else {
        step.what = What::Walk;
        step.to = kCorner;
      }
      plan.push_back(step);
      at += step.what == What::Walk ? random.Between(4.f, 11.f) : random.Between(2.5f, 6.f);
    }
  }
  std::ranges::stable_sort(plan, {}, &BlockStep::at);
  return plan;
}

std::vector<BlockResult> RunBlocks(std::span<const BlockOptions> options) {
  std::vector<BlockResult> results;
  while (!options.empty()) {
    std::vector<std::unique_ptr<BlockRun>> runs;
    std::size_t games = 0;
    while (runs.size() < options.size() &&
           (runs.empty() || games + options[runs.size()].games <= kGamesAtOnce)) {
      games += options[runs.size()].games;
      runs.push_back(std::make_unique<BlockRun>(options[runs.size()]));
    }
    while (std::ranges::any_of(runs, [](const auto &run) { return !run->Over(); })) {
      for (auto &run : runs)
        run->Step();
      std::this_thread::sleep_for(1ms);
    }
    for (auto &run : runs)
      results.push_back(run->Take());
    options = options.subspan(runs.size());
  }
  return results;
}
} // namespace tandem::sim
