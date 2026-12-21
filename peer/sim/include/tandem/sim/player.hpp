#pragma once

// The simulated V (docs/architecture/sim.md, "The simulated V"): a player
// with goals, picked by its persona's tastes from what the scene makes
// possible (fight the NPC nearest, ride in the partner's car, revive them
// when they are down...), moving the way a real V moves (motion.hpp), and
// answering what the session does to it the way its game would: hits that
// hurt, shots fired at it that may miss, going down when another V is up and
// out when nobody is, the host's calls and choice hubs, regroup offers.
//
// It writes protocol messages about its own V and its requests to an Outbox
// (scene.hpp); as host, the runner hands its requests on NPCs to the
// world instead (a host's V hits its own NPCs without a message).
//
// Its world is the test field's: placed physics props and turrets at the
// same places in every game (FieldProps, FieldTurrets), its own summoned car.

#include "tandem/props.hpp"
#include "tandem/sim/coverage.hpp"
#include "tandem/sim/motion.hpp"
#include "tandem/sim/persona.hpp"
#include "tandem/sim/scene.hpp"

#include <cstdint>
#include <map>
#include <optional>
#include <set>
#include <string>
#include <utility>
#include <vector>

namespace tandem::sim {
// The test field's placed objects (sector data: the same in every game),
// around SimV::Config::start: physics props by their entity's static id or,
// a world node's bodies (the street's clutter), by their node's name
// (props::NodeId) and instance, a camera, turrets by their place
// (devices::PlaceKey).
struct FieldObject {
  std::uint64_t entity{};
  proto::Vec3 position;
  std::uint8_t part{};
  bool node{}; // a world node's body: destructible (a hard kick breaks it)
};
std::vector<FieldObject> FieldProps(const proto::Vec3 &start);
std::vector<proto::Vec3> FieldTurrets(const proto::Vec3 &start);
proto::Vec3 FieldCamera(const proto::Vec3 &start);

class SimV {
public:
  struct Config {
    bool host{};
    float pace{1.f};                            // goals this many times faster (tests)
    proto::Vec3 start{-915.f, 1879.5f, 36.19f}; // the test field
    // The look sent (tandem-peer sim: a real V's body keys and random
    // clothes, looks.hpp); the default: the body alone, a stand-in on it.
    proto::Appearance look{.body = proto::Body::Female};
    std::string car{"Vehicle.v_standard2_archer_hella_player"};
    std::string gun{"Items.Preset_Lexington_Default"};
    std::string blade{"Items.Preset_Katana_Default"};
  };
  SimV(const Persona &persona, Config config, Random random, Coverage *coverage, Motion *motion);

  // One frame: the goal goes on, the V moves, its state goes out.
  void Tick(std::uint64_t nowUs, const Scene &scene, Outbox &out);
  // What the session tells this game (events), and, as host, what our own
  // world says (its replies to our V, its uploads) as if heard.
  void On(const SessionEvent &event, std::uint64_t nowUs, const Scene &scene, Outbox &out);
  void Heard(const proto::Message &message, std::uint64_t nowUs, const Scene &scene, Outbox &out);
  // One of our own world's NPCs hit our V (host: never a message).
  void HitBy(const proto::PlayerHit &hit, std::uint64_t nowUs, const Scene &scene, Outbox &out);
  // A new session (a rejoin): what the old one knew of us is gone.
  void Rejoined(std::uint64_t nowUs);
  // A save of ours loaded inside the session (Game::LoadSave): our V as the
  // save left it (up, on foot, empty-handed), said again as the game's new
  // scripts say it.
  void SaveLoaded(std::uint64_t nowUs, Outbox &out);
  // Our V's look, held items, life... for a new connection to send again.
  void Introduce(Outbox &out) const;

  // Our V as the models see it.
  const SeenPlayer &Self() const { return m_self; }
  Goal Doing() const { return m_goal; }
  float Health() const { return m_health; }
  const Persona &Who() const { return m_persona; }
  // Our world was rebuilt around us (host: the world rebuilds too).
  bool Rebuilt() { return std::exchange(m_rebuilt, false); }
  // Our summoned car out in the world, as we last said it (none: no car out).
  const std::optional<proto::OwnCar> &OwnCarOut() const { return m_ownCar; }

private:
  struct Task {
    Goal goal{Goal::Follow};
    std::uint64_t startUs{}, untilUs{}, nextUs{};
    int step{};
    proto::NpcId npc{};
    proto::PlayerId who{};
    proto::Vec3 where;
    std::uint64_t entity{}; // a prop's, a turret's key
    std::uint8_t part{};    // a prop's body
    bool melee{}, asked{}, accepted{};
  };
  // A placed prop as our game has it (props.md).
  struct Prop {
    proto::Vec3 position, velocity;
    float yaw{};
    proto::PlayerId speaker{}; // another game's word holds ours (0: our own physics)
    std::uint64_t speakerUs{};
    bool ours{};                  // our game simulates it and says it
    std::uint64_t stillSinceUs{}; // ours, at rest since (0: moving)
    bool node{};                  // a world node's body (it can break)
    bool broken{};                // broken: in no game any more
  };

  bool Possible(Goal goal, const Scene &scene) const;
  void Pick(std::uint64_t nowUs, const Scene &scene, Outbox &out);
  void Begin(Goal goal, std::uint64_t nowUs, const Scene &scene, Outbox &out);
  void Finish(std::uint64_t nowUs, Outbox &out);
  void Work(std::uint64_t nowUs, const Scene &scene, Outbox &out);
  void Move(float dt, const Scene &scene);
  void Send(std::uint64_t nowUs, Outbox &out);
  void Hurt(float damage, bool cannotKill, std::uint64_t nowUs, const Scene &scene, Outbox &out);
  void SetLife(proto::Life life, std::uint64_t nowUs, Outbox &out);
  void StopReviving(Outbox &out); // a revive we hold is called off (Cancel)
  void Hold(std::uint64_t right, Outbox &out);
  void Travel(const proto::Vec3 &to, std::uint8_t reason, std::uint64_t nowUs, Outbox &out);
  const SeenNpc *Target(const Scene &scene, bool forTakedown) const;
  // Our summoned car: said on change (OwnCar), its seat ours.
  void SayCar(std::uint8_t flags, Outbox &out);
  void CarGone(Outbox &out);
  void GetIn(Outbox &out);
  void Props(std::uint64_t nowUs, float dt, const Scene &scene, Outbox &out);
  void Push(const props::Key &key, const Scene &scene, Outbox &out);
  void Hands(std::uint64_t nowUs, const Scene &scene, Outbox &out);
  // Street races (activities.md, "Races"): a drive of ours may start one,
  // a V near its grid joins it in its own car.
  void StartRace(std::uint64_t nowUs, const Scene &scene, Outbox &out);
  void RaceTick(std::uint64_t nowUs, const Scene &scene, Outbox &out);
  void HeardRace(const proto::Race &race, std::uint64_t nowUs, const Scene &scene, Outbox &out);
  void LeaveRace(Outbox &out); // our drive ends: ours abandoned, theirs left
  proto::Race RaceWord(proto::RaceKind kind) const;
  std::optional<props::Key> NearProp(bool nodes = false) const; // nodes: a world node's body
  std::optional<proto::Vec3> NearTurret(const Scene &scene) const;
  std::uint64_t Seconds(float low, float high);
  std::uint64_t WalkUs(const proto::Vec3 &to) const;
  void Hit(std::string_view feature) {
    if (m_coverage)
      m_coverage->Hit(feature);
  }

  const Persona &m_persona;
  Config m_config;
  Random m_random;
  Coverage *m_coverage{};
  Motion *m_motion{};
  SeenPlayer m_self;
  Body m_body;
  Gait m_gait{Gait::Walk};
  bool m_crouch{};
  proto::Vec3 m_goalAt;
  Goal m_goal{Goal::Follow};
  Task m_task;
  std::uint64_t m_lastUs{}, m_nextStateUs{}, m_pickUs{};
  float m_health{100.f};
  std::uint64_t m_hurtUs{}, m_lifeUs{}, m_aloneDownUs{};
  std::uint32_t m_seq{}, m_vehicleSeq{}, m_shotSeq{}, m_offers{}, m_tokens{}, m_seeds{};
  std::uint64_t m_held{};
  bool m_paused{}, m_rebuilt{};
  // The car we drive, as its body.
  std::optional<Body> m_car;
  float m_carSpeed{};
  std::uint64_t m_brakedUntilUs{};
  // Reactions under way.
  std::optional<std::pair<proto::PlayerId, std::uint64_t>> m_reviving; // whom, done at
  std::uint64_t m_answerUs{}, m_suggestUs{};
  std::uint64_t m_lastCall{};
  // A text of the host's we answer: the reply picked, when it goes.
  std::uint32_t m_replyEntry{};
  std::uint64_t m_replyUs{};
  std::int32_t m_lastHub{-1};
  std::set<proto::WorldItemId> m_claimed;
  std::map<proto::WorldItemId, std::uint64_t> m_seenItems;
  std::set<proto::NpcId> m_brokenGuard; // their poise broke under our hits
  std::uint64_t m_chaosUs{}, m_chaosKickUs{};
  std::set<proto::PlayerId> m_seenOut; // chaos: the others it saw out
  // Our world stands still until then (a loading screen), or while our V is
  // out (its death screen): another V's push gets no word from our script.
  std::uint64_t m_stillUntilUs{};
  bool StandsStill(std::uint64_t nowUs) const {
    return m_self.life == proto::Life::Out || nowUs < m_stillUntilUs;
  }
  void KickAtWorst(std::uint64_t nowUs, const Scene &scene, Outbox &out);
  // Our summoned car: as last said; it drives in on its own (summoned), we
  // drive it remotely (our body on foot), where its remote view was said.
  std::optional<proto::OwnCar> m_ownCar;
  bool m_summoning{}, m_remote{};
  proto::Vec3 m_viewSaidAt;
  // The field's props, a turret in our hands (its key; refused by the host).
  std::map<props::Key, Prop> m_props;
  std::uint64_t m_nextPropsUs{};
  props::Budget m_propBudget; // which of ours each round says
  std::uint64_t m_turret{}, m_nextHandsUs{};
  std::uint64_t m_turnUs{}; // when another's turret may tempt us again
  bool m_turretRefused{};
  std::uint64_t m_refusedTurret{}, m_refusedUntilUs{}; // the turret refused us, till when
  int m_turretRaces{};                   // the host's turret races begun (a guest near)
  bool m_turretRaceDone{};               // ...and one held to its end
  bool m_carRun{};                       // the car run now (Pick): a drive, or a steal and a bump
  bool m_carRunDone{};                   // ...begun once
  int m_carRunWaits{};                   // ...and the wanders near before it
  bool m_carShot{};                      // hostile: its partner's car shot once on sight
  bool m_carHacked{}, m_trafficHacked{}; // ...its car and a world car quickhacked once
  bool m_grenaded{};                     // ...and a grenade at its partner's feet once
  int m_bursts{};                        // ...a guest's bursts in the air near it
  std::uint64_t m_burstAtUs{};           // ...the next one
  int m_nodeKicks{};                     // ...a guest's kicks at a world node's body (Pick)
  bool m_nodeBroke{};                    // ...one broken, by its first hard kick
  props::Key m_pieces{};                 // ...whose pieces it kicks once, at piecesAtUs
  std::uint64_t m_piecesAtUs{};
  int m_rams{};               // a guest driver's rams at a world car near (3 at most)...
  bool m_rammed{};            // ...till one landed
  proto::TrafficId m_ramAt{}; // ...that car now, till ramUntilUs
  std::uint64_t m_ramUntilUs{};
  int m_looks{};                // its first looks through the partner's eyes (Pick)
  std::uint64_t m_nextLookUs{}; // ...the next not before
  bool m_rodeOnce{};            // a guest's first ride (Pick)...
  bool m_firstRide{};           // ...now: the gunner seat asked
  bool m_turretRace{};          // ...and run now: its turret held a while in real time
  bool m_turretAnswered{};      // a guest's: the race run (the host refused us once)
  bool m_heardOpenWorld{};      // the host's first word on its open world came
  // Vehicles (vehicle-combat.md, traffic.md): our car's damage as its owner
  // game keeps it, our weapons in it, the gunner seat we hold in another's,
  // the shared vehicle we claimed, when we last bumped, rammed or hit.
  float m_carHealth{1.f};
  std::uint32_t m_damageRevision{}, m_fireSeq{}, m_aimSeq{};
  proto::SeatCombat m_seatCombat{};
  proto::VehicleRef m_gunnerOf{};
  bool m_gunner{};
  std::uint64_t m_nextAimUs{}, m_nextFireUs{}, m_bumpUs{}, m_ramUs{}, m_trafficHitUs{};
  std::uint64_t m_stolenRecord{};
  // The street race we started or joined: its starter, number, phase (ours
  // as we said it, theirs as heard), start line and checkpoints, how many
  // we passed; ours: the joiners seated (their slot, checkpoints, finish).
  struct Racer {
    std::uint8_t slot{};
    std::uint16_t checkpoint{};
    bool finished{};
  };
  struct Race {
    proto::PlayerId starter{};
    std::uint32_t id{};
    std::uint8_t phase{};
    proto::Vec3 at;
    float yaw{};
    std::vector<proto::Vec3> points;
    std::uint16_t passed{};
    bool seated{}; // theirs: the starter gave us a slot
    std::uint64_t phaseUs{}, nextInfoUs{}, nextBoardUs{}, heardUs{}, finishedUs{};
    std::map<proto::PlayerId, Racer> racers;
  };
  std::optional<Race> m_race;
  std::uint32_t m_racesStarted{};
  std::uint64_t m_raceJoinUs{}; // when another's grid may tempt us again
  void Vehicles(std::uint64_t nowUs, const Scene &scene, Outbox &out);
  // The nearest world vehicle another game runs within `within` (parked: a
  // parked one only).
  const SeenCar *NearCar(const Scene &scene, float within, bool parked = false) const;
  // NPC netrunners' traces on our V: whose, when each runs to its end.
  std::vector<std::pair<proto::NpcId, std::uint64_t>> m_traces;
  // Other hacks on our V, each with when its upload is done (HackDone).
  std::vector<std::pair<proto::NpcId, std::uint64_t>> m_uploads;
};
} // namespace tandem::sim
