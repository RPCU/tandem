#pragma once

// A guest and the host's story calls (docs/architecture/story.md, "Calls and
// texts"; the user, 2027-01-02: "guests can hangup whenever and come back
// whenever"). The host's call is one thing, a guest's seat in it another:
// hanging up is the guest's alone, and ends nothing for anybody.
//
// A guest is in the host's call when it took that call (its phone), or listens
// to them all (its choice for the session), and did not hang up on this one.
// What its phone shows is asked each tick, never kept from an event: a call
// that ends, its own call, being down, each ends and begins by itself.

#include <cstdint>

namespace tandem::story {

// What the guest's phone shows of the host's call now.
enum class CallShown : std::int32_t { None = 0, Rings = 1, On = 2 };

class GuestCall {
public:
  // The host's call as told: its contact and questPhoneCallPhase (1 rings, 2
  // on, else none). Another contact, or a call after none, is a new one: what
  // was taken or hung up was the one before.
  void Told(std::uint64_t contact, std::int32_t phase);
  // Every call of the host's, or none but those taken.
  void Listen(bool on);
  void Take();
  void HangUp();
  // The session is over (`all`: our choice for it too).
  void Clear(bool all);

  // `busy`: our phone has a call of our own, or our V is down. Once let go, a
  // call comes back kCallAgain later at the earliest: the game's call view
  // still closes, and would take the new one with it.
  CallShown Shown(bool busy, float now);

  bool Live() const { return m_phase == 1 || m_phase == 2; }
  bool Listens() const { return m_listens; }
  // Our seat is taken, whatever keeps our phone from showing it.
  bool In() const { return Live() && !m_out && (m_listens || m_taken); }
  // We hung up on it: nothing of it is ours, in the host's eyes neither.
  bool Left() const { return Live() && m_out; }

private:
  std::uint64_t m_contact{};
  std::int32_t m_phase{};
  bool m_listens{};
  bool m_taken{};
  bool m_out{};
  CallShown m_shown{};
  float m_closedAt{-1.f};
};
inline constexpr float kCallAgain = 1.f;

} // namespace tandem::story
