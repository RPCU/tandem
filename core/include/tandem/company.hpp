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
//    walked off itself is let go (the user, 2027-01-02): who of the two went,
//    since they were last together, says which it is.
// What a guest sees of a scene (the host's eyes) is story::Spectator's.

#include "tandem/protocol.hpp"

namespace tandem::story {

struct CompanyAsk {
  bool quest{};  // the host is in its quest: a moment, or its quest's hold
  bool fights{}; // the host's V is in combat
  int tier{};    // the host's scene tier
  bool known{};  // where the host's V is
  proto::Vec3 host;
  proto::Vec3 ours;
  bool shut{};    // the host's story locked a door between us (DoorBetween)
  bool moving{};  // the host rides, or stands in a lift on its way, or loads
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
// so far off that nothing says who did.
inline constexpr float kCompanyNear = 60.f;
inline constexpr float kCompanyLost = 400.f;
// Together: from there on, who of the two goes away is counted.
inline constexpr float kCompanyTogether = 12.f;
// The quest's hold over, it lasts a little: between two moments.
inline constexpr float kCompanyHold = 12.f;
// Left behind: a shut door and the host this far past it; another floor; far.
// Each for so long, the host still (a ride, a lift: once it is over).
inline constexpr float kShutMetres = 8.f, kShutSeconds = 2.f;
inline constexpr float kFloorUp = 3.5f, kFloorMetres = 12.f, kFloorSeconds = 8.f;
inline constexpr float kFarMetres = 80.f, kFarSeconds = 8.f;
inline constexpr float kFetchAgain = 15.f;

class Company {
public:
  CompanyAnswer Update(const CompanyAsk &ask, float now);
  void Clear() { *this = {}; }

private:
  bool m_with{};
  float m_questAt{-1};        // the quest's hold last seen
  proto::Vec3 m_host, m_ours; // where both stood when last together (or first near)
  float m_shutAt{-1}, m_floorAt{-1}, m_farAt{-1};
  float m_fetchedAt{-1};
};

// A shut door at `door` lies between the two: on the way from one to the other,
// not beside or behind either. Any door the story locked within 40 m of us had a
// guest 8 m from the host in one room taken beside it every 15 s.
inline constexpr float kDoorAside = 1.5f; // m: the detour by the door
bool DoorBetween(const proto::Vec3 &host, const proto::Vec3 &ours, const proto::Vec3 &door);

// A guest's act on somebody of the host's world while the host is at peace in
// its quest: refused unless that one is the host's enemy (`hostile`).
bool PeaceRefuses(bool quest, bool fights, int tier, bool hostile);

// The wheel of a partner's car is nobody's here: something else drives its V
// about in it (`ride`, its TransitKind: a cab, its scene's), or the host's quest
// (`quest`, the car the host's) put it there and its V never drove it itself.
bool StoryWheel(int ride, bool quest, bool drove);

} // namespace tandem::story
