#pragma once

// A guest in the host's story, one rule for every quest and every moment of it
// (docs/architecture/story.md, "In the host's company"; the user, 2027-01-02:
// "so we don't have to fix story moments one by one", "guests participate
// without breaking"). Before, each moment had its own mend: an offer at a shut
// door, a camera that saw a guest, a lift that left without one.
//
// While the host is in its quest, a guest that is with it
//  - is not there for anybody as long as the host itself is at peace: neither
//    world's people, cameras or turrets see it, and it cannot hurt who is not
//    the host's enemy. The host's fight is everybody's at once;
//  - is brought along, asked nothing, when the quest has left it behind: a door
//    shut between them, a lift gone without it, the host far off. One that
//    walked off itself is let go (the user, 2027-01-02): who of the two opened
//    the distance between them says which it is.
// The numbers below were checked against 2.51's quests (1,669 steps of the main,
// big side and Phantom Liberty's quests: story-audit.md, "In the host's company").
// What a guest sees of a scene (the host's eyes) is story::Spectator's.

#include "tandem/protocol.hpp"

#include <vector>

namespace tandem::story {

// What says that the host is in its quest, here and now.
struct QuestSigns {
  std::uint8_t flags{}; // its StoryState's (kStory*)
  int tier{};           // its scene tier
  bool ride{};          // a ride its scene or quest drives
  bool kept{};          // its story keeps something from its V (StoryRestrictions)
  bool holds{};         // ... more than what a quest keeps for hours (records::kLoose, kPhone)
  float place{-1};      // metres from its V to its tracked quest's objective (-1: unknown)
};
// Hours of free roam under a quest's loose hold (the clock, the summons, fast
// travel) are not in it: the objective is far. And at its objective the host is
// in it with no sign at all (one step in seven).
inline constexpr float kPlaceLoose = 250.f, kPlaceNear = 40.f;
bool InQuest(const QuestSigns &signs);

struct CompanyAsk {
  bool quest{};  // the host is in its quest: a moment, or its quest's hold
  bool fights{}; // the host's V is in combat
  int tier{};    // the host's scene tier
  bool known{};  // where the host's V is
  proto::Vec3 host{};
  proto::Vec3 ours{};
  // The doors by us the host's story locked and our save leaves open
  // (TandemDevices::ShutDoors). Most are in nobody's way: three steps in five
  // have one somewhere.
  std::vector<proto::Vec3> doors{};
  bool sees{};    // nothing stands between the host and our V
  bool moving{};  // the host rides
  bool carried{}; // ... stands in a lift, or a workspot or a scene's animation holds it
  bool busy{};    // our V cannot go: in a vehicle, a seat, down, a screen, on its way,
                  // elsewhere, in the host's eyes, a gate of our story between
  bool weFight{}; // our V is in combat
};

struct CompanyAnswer {
  bool with{};   // in the host's company (near it, or left behind by it)
  bool unseen{}; // not there for anybody
  bool fetch{};  // bring our V beside the host now (said once, then again after kFetchAgain)
};

// In it once this near; out of it past that, if our V went and not the host, or
// this far off if ours went on by itself too (kCompanyStayed from where it was
// left). One that stayed where the quest left it is with it at any distance.
inline constexpr float kCompanyNear = 60.f;
inline constexpr float kCompanyLost = 400.f;
inline constexpr float kCompanyStayed = 40.f;
// Together: from there on, who of the two goes away is counted.
inline constexpr float kCompanyTogether = 12.f;
// The quest's hold over, it lasts a little: between two moments. And the one it
// left is remembered this long, for when it goes on elsewhere (the drive there).
inline constexpr float kCompanyHold = 12.f;
inline constexpr float kCompanyRemember = 300.f;
// Left behind: a shut door between and the host this far; a shut door by us and
// the host farther; another floor (a lift took it: soon; stairs: our V has legs);
// far. Each for so long, the host still (a ride, a lift: once it is over) and
// our V not on its way (kComing nearer: the time starts over).
inline constexpr float kShutMetres = 8.f, kShutSeconds = 2.f;
inline constexpr float kShutNear = 15.f, kShutFar = 30.f, kShutFarSeconds = 6.f;
inline constexpr float kFloorUp = 3.5f, kFloorMetres = 12.f, kFloorSeconds = 8.f;
inline constexpr float kStairsSeconds = 20.f;
inline constexpr float kFarMetres = 80.f, kFarSeconds = 8.f;
inline constexpr float kComing = 4.f;
inline constexpr float kFetchAgain = 15.f;

class Company {
public:
  CompanyAnswer Update(const CompanyAsk &ask, float now);
  void Clear() { *this = {}; }

private:
  void Went(const CompanyAsk &ask);

  bool m_with{};
  float m_questAt{-1};              // the quest's hold last seen
  bool m_seen{};                    // both stood somewhere at the last check:
  proto::Vec3 m_host, m_ours;       // there
  float m_hostWent{}, m_oursWent{}; // how far each opened the distance since together
  proto::Vec3 m_left;               // ours when last near
  float m_movedAt{-1};              // the host last moved
  bool m_taken{};                   // a ride or a lift took the host since together
  float m_nearest{-1};              // the least distance since left behind
  float m_shutAt{-1}, m_shutFarAt{-1}, m_floorAt{-1}, m_farAt{-1};
  float m_fetchedAt{-1};
};

// A shut door at `door` lies between the two: on the way from one to the other,
// not beside or behind either. Any door the story locked within 40 m of us had a
// guest 8 m from the host in one room taken beside it every 15 s.
inline constexpr float kDoorAside = 1.5f; // m: the detour by the door
bool DoorBetween(const proto::Vec3 &host, const proto::Vec3 &ours, const proto::Vec3 &door);

// Whom a guest's act is on, in the host's world.
struct PeaceAsk {
  bool quest{};  // the host is in its quest (a private scene too)
  bool fights{}; // ... in combat
  int tier{};    // its scene tier
  bool duel{};   // its quest's fist fight (GameplayRestriction.FistFight): its alone
  bool hostile{};
  bool quests{}; // its quest's own (GameObject.IsQuest): its death may fail it
};
// Refused: anybody who is not the host's enemy while it is at peace, its quest's
// people also while it fights, and everybody in its duel.
bool PeaceRefuses(const PeaceAsk &ask);

// The wheel of a partner's car is nobody's here: something else drives its V
// about in it (`ride`, its TransitKind: a cab, its scene's), or the host's quest
// (`quest`, the car the host's) put it there and its V never drove it itself.
bool StoryWheel(int ride, bool quest, bool drove);

} // namespace tandem::story
