#include "tandem/guest_call.hpp"

namespace tandem::story {

void GuestCall::Told(std::uint64_t contact, std::int32_t phase) {
  const bool live = phase == 1 || phase == 2;
  if (!live || !Live() || contact != m_contact)
    m_taken = m_out = false;
  m_contact = live ? contact : 0;
  m_phase = live ? phase : 0;
}

void GuestCall::Listen(bool on) {
  m_listens = on;
  m_taken = m_out = false;
}

void GuestCall::Take() {
  m_taken = Live();
  m_out = false;
}

void GuestCall::HangUp() {
  m_taken = false;
  m_out = Live();
}

void GuestCall::Clear(bool all) {
  Told(0, 0);
  if (all)
    m_listens = false;
}

CallShown GuestCall::Shown(bool busy, float now) {
  const auto want = In() && !busy ? static_cast<CallShown>(m_phase) : CallShown::None;
  if (want == CallShown::None) {
    if (m_shown != CallShown::None)
      m_closedAt = now;
  } else if (m_shown == CallShown::None && m_closedAt >= 0.f && now >= m_closedAt &&
             now - m_closedAt < kCallAgain) {
    return CallShown::None;
  }
  m_shown = want;
  return want;
}

} // namespace tandem::story
