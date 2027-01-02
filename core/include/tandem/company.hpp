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
//    shut between them, a lift gone without it, the host far off.
// What a guest sees of a scene (the host's eyes) is story::Spectator's.

#include <cstdint>

namespace tandem::story {

struct CompanyAsk {
  bool quest{};     // the host is in its quest: a moment, or its quest's hold
  bool fights{};    // the host's V is in combat
  int tier{};       // the host's scene tier
  float metres{-1}; // from our V to the host's (under 0: not known)
  float up{};       // the host's height over ours
  bool shut{};      // the host's story locked a door by us (TandemDevices::ShutIn)
  bool moving{};    // the host rides, or stands in a lift on its way, or loads
  bool busy{};      // our V cannot go: in a vehicle, a seat, down, a screen, on its way,
                    // elsewhere, in the host's eyes, a gate of our story between
  bool weFight{};   // our V is in combat
};

struct CompanyAnswer {
  bool with{};   // in the host's company
  bool unseen{}; // not there for anybody
  bool fetch{};  // bring our V beside the host now (said once, then again after kFetchAgain)
};

// In it once this near; out of it past this, for what the host's quest itself
// did not do (a guest that went its own way is let go).
inline constexpr float kCompanyNear = 60.f;
inline constexpr float kCompanyLost = 400.f;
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
  float m_questAt{-1}; // the quest's hold last seen
  float m_shutAt{-1}, m_floorAt{-1}, m_farAt{-1};
  float m_fetchedAt{-1};
};

// A guest's act on somebody of the host's world while the host is at peace in
// its quest: refused unless that one is the host's enemy (`hostile`).
bool PeaceRefuses(bool quest, bool fights, int tier, bool hostile);

} // namespace tandem::story
