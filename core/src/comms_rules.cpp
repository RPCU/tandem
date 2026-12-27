// The phone's call to a partner and a link's change (core/include/tandem/
// comms.hpp; Comms.reds asks them through TandemCommsRules).

#include "tandem/comms.hpp"

namespace tandem::comms {
std::int32_t PhoneCall(LinkSetting setting, LinkState state, bool offeredThem, bool ringing) {
  if (setting == LinkSetting::Off)
    return kCallLinksOff;
  if (state == LinkState::Offered && offeredThem)
    return kCallAccept;
  if (state == LinkState::Asking && !ringing)
    return kCallWithdrawn + static_cast<std::int32_t>(LinkState::None);
  return static_cast<std::int32_t>(state);
}

bool CallsOn(LinkState state) { return state == LinkState::None || state == LinkState::Offered; }

const char *CallWhat(LinkState state) {
  switch (state) {
  case LinkState::None:
    return "calling";
  case LinkState::Asking:
    return "cancelling our call to";
  case LinkState::Offered:
    return "answering";
  default:
    return "hanging up on";
  }
}

std::int32_t CallNotice(bool done, LinkState state, LinkSetting setting) {
  if (done && state == LinkState::Asking)
    return 1;
  if (done && state == LinkState::None && setting == LinkSetting::Auto)
    return 2;
  return 0;
}

PartnerPress PressOnPartner(LinkSetting setting, LinkState state, bool ringing) {
  if (setting == LinkSetting::Off)
    return PartnerPress::LinksOff;
  if (state == LinkState::Linked)
    return PartnerPress::Ping;
  return state == LinkState::Asking && ringing ? PartnerPress::Asked : PartnerPress::Call;
}

LinkNews NewsOf(bool inSession, LinkState now, LinkState before, LinkSetting setting) {
  if (!inSession)
    return LinkNews::Gone;
  if (now == LinkState::Linked)
    return LinkNews::Linked;
  if (before == LinkState::Linked)
    return LinkNews::Broken;
  if (now == LinkState::Offered && before == LinkState::None)
    return LinkNews::Offer;
  if (now == LinkState::Asking && setting != LinkSetting::Auto)
    return LinkNews::Sent;
  return LinkNews::None;
}

bool CallEnds(LinkState now, LinkState before, bool justCalled) {
  return now == LinkState::None && !(before == LinkState::Asking && justCalled);
}

bool CallLapsed(std::int32_t mode, float now, float since, bool choices) {
  float limit = 0.f;
  switch (mode) {
  case 2:
    limit = kCallUnanswered;
    break;
  case 3:
    limit = choices ? kCallShownChoices : kCallShown;
    break;
  case 4:
    limit = kCallRefusedShown;
    break;
  default:
    return false; // ringing (theirs): no time of its own
  }
  return now - since > limit || now < since;
}

Tip TipStep(bool owed, bool shown, bool calm, bool pressed, float now, float since) {
  if (!owed)
    return shown ? Tip::Hide : Tip::Keep;
  if (pressed)
    return Tip::Seen;
  if (!calm)
    return shown ? Tip::Hide : Tip::Keep;
  if (shown)
    return now - since >= kTipFor ? Tip::Seen : Tip::Keep;
  return now - since >= kTipCalm ? Tip::Show : Tip::Keep;
}

Follow FollowStep(bool taken, bool stands, bool busy, float now, float since) {
  if (!stands || busy)
    return Follow::Over;
  if (taken)
    return Follow::Track;
  return now - since >= kFollowFor || now < since ? Follow::Over : Follow::Keep;
}
} // namespace tandem::comms
