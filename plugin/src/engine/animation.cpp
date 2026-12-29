// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "access.hpp"
#include "animation.hpp"

#include <utility>

namespace tandem::plugin::engine {
namespace {
// Address-library hashes, present in 2.50's list and 2.51's (measured on
// 2.51: Attach 0x142559C00, Detach 0x142559E30, Send 0x142559EC0,
// GetAnimLength 0x1418B00A0, no jump stubs; same arguments as on 2.50).
constexpr std::uint32_t kDriverAttach = 2624656810;
constexpr std::uint32_t kDriverDetach = 2385973466;
constexpr std::uint32_t kDriverSend = 2132808949;
constexpr std::uint32_t kGetAnimLength = 3750304414;

// The engine's functions, found once (0: not in this game, the feature off).
struct Functions {
  void (*attach)(DriverBinding *, RED4ext::ent::Entity *);
  void (*detach)(DriverBinding *);
  void (*send)(DriverBinding *, AnimationData &);
};
const Functions &Driver() {
  const auto f = feature::kMovement;
  static const Functions s_functions{
      Find<decltype(Functions::attach)>(f, "the animation driver's Attach", kDriverAttach),
      Find<decltype(Functions::detach)>(f, "the animation driver's Detach", kDriverDetach),
      Find<decltype(Functions::send)>(f, "the animation driver's Send", kDriverSend)};
  return s_functions;
}
// (ent::AnimationControllerComponent*, CName)
using LengthFn = float (*)(RED4ext::ISerializable *, RED4ext::CName);
LengthFn Length() {
  static const auto s_length = Find<LengthFn>(
      feature::kClipLengths, "AnimationControllerComponent::GetAnimLength", kGetAnimLength);
  return s_length;
}
} // namespace

bool AnimationDriver::Available() {
  const auto &driver = Driver();
  return driver.attach && driver.detach && driver.send;
}

bool CheckClipLengths() {
  if (!Length())
    return false;
  FeatureOn(feature::kClipLengths);
  return true;
}

// (A controller only exists once CheckMovement has found the three.)
void AnimationDriver::Attach(RED4ext::ent::Entity *entity) {
  if (!Available())
    return;
  DriverBinding fresh;
  Driver().attach(&fresh, entity);
  (void)m_bound.Exchange(std::move(fresh)); // an older one goes here, after the lock
}

void AnimationDriver::Detach() {
  auto old = m_bound.Exchange({});
  if (old.locomotion)
    Driver().detach(&old);
}

void AnimationDriver::Send(AnimationData &data) {
  auto bound = m_bound.Copy();
  if (bound.locomotion)
    Driver().send(&bound, data);
}

float AnimationDriver::ClipLength(RED4ext::CName clip) const {
  const auto length = Length();
  if (!length)
    return 0.f;
  const auto bound = m_bound.Copy();
  if (const auto controller = bound.component.Lock())
    return length(controller.GetPtr(), clip);
  return 0.f;
}
} // namespace tandem::plugin::engine
