// See partsguard.hpp. Read on 2.51 (0x1417AD4E0 and the two it calls first).

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../log.hpp"
#include "access.hpp"
#include "partsguard.hpp"

#include "tandem/loose_parts.hpp"

#include <RED4ext/RTTISystem.hpp>
#include <RED4ext/Scripting/Natives/entIComponent.hpp>

#include <algorithm>
#include <array>
#include <atomic>
#include <cstdint>
#include <cstring>
#include <format>
#include <map>
#include <string_view>
#include <vector>

namespace tandem::plugin::engine {
namespace {
constexpr auto kFeature = feature::kPartsGuard;
// (entity, what the parts are hung from: a handle, read and never let go: its
// two callers let go of theirs after it). Of the entity it reads the
// list of parts (+0xA0, their number +0xAC) and nothing else, nor does what it
// calls first (kTakeOff, which takes off what an earlier pass hung).
constexpr std::uint32_t kHang = 2098209992, kTakeOff = 4011596609, kHung = 2134974303;
constexpr std::size_t kParts = 0xA0;
// What a part hangs from, by its attachments (the first +0x80 of +0x70): one
// of its own that is on; +0x50: bit 0 off, bit 2 hung by an earlier pass.
constexpr std::size_t kAttachments = 0x70, kAttachmentCount = 0x80, kAttachmentFlags = 0x50;
constexpr std::uint8_t kOff = 0x1, kByThePass = 0x4;

// Its start on 2.51: the room on the stack, its first call, the list read. The
// call is relative: independent of where the game is loaded.
constexpr std::array<std::uint8_t, 0x38> kHangStart{
    0x48, 0x89, 0x54, 0x24, 0x10,                   // mov [rsp+0x10], rdx
    0x55, 0x53, 0x57,                               // push rbp, rbx, rdi
    0x48, 0x8D, 0xAC, 0x24, 0x10, 0xF3, 0xFF, 0xFF, // lea rbp, [rsp-0xCF0]
    0x48, 0x81, 0xEC, 0xF0, 0x0D, 0x00, 0x00,       // sub rsp, 0xDF0
    0x4C, 0x89, 0xAC, 0x24, 0xE0, 0x0D, 0x00, 0x00, // mov [rsp+0xDE0], r13
    0x48, 0x8B, 0xF9,                               // mov rdi, rcx
    0x4C, 0x8B, 0xEA,                               // mov r13, rdx
    0xE8, 0x36, 0xBC, 0xFF, 0xFF,                   // call kTakeOff
    0x48, 0x8B, 0x9F, 0xA0, 0x00, 0x00, 0x00,       // mov rbx, [rdi+0xA0]
    0x8B, 0xBF, 0xAC, 0x00, 0x00, 0x00,             // mov edi, [rdi+0xAC]: the entity is gone
    0x48,
};
// One more part in the list, the count right behind its 192nd.
constexpr std::size_t kGatherAt = 0x114;
constexpr std::array<std::uint8_t, 0x19> kGather{
    0x8B, 0x85, 0xB0, 0x0C, 0x00, 0x00,             // mov eax, [rbp+0xCB0]
    0xFF, 0xC0,                                     // inc eax
    0x89, 0x85, 0xB0, 0x0C, 0x00, 0x00,             // mov [rbp+0xCB0], eax
    0x48, 0x03, 0xC0,                               // add rax, rax
    0x4C, 0x89, 0xA4, 0xC5, 0xA0, 0x00, 0x00, 0x00, // mov [rbp+rax*8+0xA0], r12
};
constexpr std::array<std::uint8_t, 0x1E> kTakeOffStart{
    0x48, 0x8B, 0xC4,                         // mov rax, rsp
    0x55, 0x53, 0x57,                         // push rbp, rbx, rdi
    0x48, 0x8D, 0x68, 0xA1,                   // lea rbp, [rax-0x5F]
    0x48, 0x81, 0xEC, 0xB0, 0x00, 0x00, 0x00, // sub rsp, 0xB0
    0x48, 0x8B, 0x99, 0xA0, 0x00, 0x00, 0x00, // mov rbx, [rcx+0xA0]
    0x8B, 0xB9, 0xAC, 0x00, 0x00, 0x00,       // mov edi, [rcx+0xAC]
};
constexpr std::size_t kByThePassAt = 0x134;
constexpr std::array<std::uint8_t, 0x4> kByThePassTest{0xF6, 0x46, 0x50, 0x04};
// "Does it hang from another": where its attachments are, and which count.
constexpr std::size_t kCountAt = 0x2A, kListAt = 0x40, kOffAt = 0x9D;
constexpr std::array<std::uint8_t, 0x7> kCountRead{0x0F, 0xB7, 0xA8, 0x80, 0x00, 0x00, 0x00};
constexpr std::array<std::uint8_t, 0x7> kListRead{0x49, 0x8B, 0x07, 0x48, 0x8B, 0x78, 0x70};
constexpr std::array<std::uint8_t, 0x4> kOffTest{0xF6, 0x43, 0x50, 0x01};

using Hang = void (*)(void *, void *);
std::atomic<std::size_t> g_stretch{loose::kStretch};
Hang g_hang = nullptr;
void *g_target = nullptr;
// The classes, once the game has them (asked again until then).
std::atomic<const RED4ext::CClass *> g_placed{nullptr}, g_attachment{nullptr};

const RED4ext::CClass *Class(std::atomic<const RED4ext::CClass *> &kept, const char *name) {
  auto *found = kept.load(std::memory_order_relaxed);
  if (!found) {
    found = RED4ext::CRTTISystem::Get()->GetClass(name);
    kept.store(found, std::memory_order_relaxed);
  }
  return found;
}

struct Parts { // the engine's array of handles
  RED4ext::Handle<RED4ext::ent::IComponent> *entries;
  std::uint32_t capacity, size;
};
static_assert(__builtin_offsetof(Parts, size) == 0xC);

template <class T> const T &At(const void *object, std::size_t offset) {
  return *reinterpret_cast<const T *>(static_cast<const std::uint8_t *>(object) + offset);
}

// Whether the engine gathers this part, as it reads it.
bool Loose(RED4ext::ent::IComponent *part, const RED4ext::CClass *placed,
           const RED4ext::CClass *attachment) {
  if (!part || !part->GetType()->IsA(placed))
    return false;
  const auto *list = At<const RED4ext::Handle<RED4ext::ISerializable> *>(part, kAttachments);
  const auto count = At<std::uint16_t>(part, kAttachmentCount);
  for (std::uint16_t i = 0; list && i < count; ++i) {
    auto *one = list[i].GetPtr();
    if (one && one->GetType()->IsA(attachment) &&
        (At<std::uint8_t>(one, kAttachmentFlags) & (kOff | kByThePass)) == 0)
      return false;
  }
  return true;
}

// alone: guards: a body with more loose parts than the engine's list, a crash,
// is hung a stretch at a time: every part of it, as in one go.
void HangDetour(void *entity, void *root) {
  const auto &parts = At<Parts>(entity, kParts);
  const auto most = g_stretch.load(std::memory_order_relaxed);
  if (parts.size <= most)
    return g_hang(entity, root);
  const auto *placed = Class(g_placed, "entIPlacedComponent");
  const auto *attachment = Class(g_attachment, "entITransformAttachment");
  if (!placed || !attachment)
    return g_hang(entity, root);
  std::vector<bool> which(parts.size);
  for (std::uint32_t i = 0; i < parts.size; ++i)
    which[i] = Loose(parts.entries[i].GetPtr(), placed, attachment);
  const auto ends = loose::Stretches(which, most);
  if (ends.size() == 1)
    return g_hang(entity, root);
  // Of the entity only its list is read: one with a stretch of it stands in.
  alignas(16) std::array<std::uint8_t, 0x160> stand{};
  std::uint32_t from = 0;
  for (const auto end : ends) {
    const Parts some{parts.entries + from, static_cast<std::uint32_t>(end) - from,
                     static_cast<std::uint32_t>(end) - from};
    std::memcpy(stand.data() + kParts, &some, sizeof some);
    g_hang(stand.data(), root);
    from = static_cast<std::uint32_t>(end);
  }
  // (One change of a look comes here for each of its parts, hundreds of times
  // on a body that needs this: said once a number.)
  static std::atomic<std::size_t> s_said{0};
  if (s_said.exchange(which.size(), std::memory_order_relaxed) == which.size())
    return;
  log::Info("parts guard: a body of {} parts, {} of them hanging from no other, hung in {} goes",
            which.size(), std::ranges::count(which, true), ends.size());
}

template <std::size_t N>
bool Matches(std::string_view guard, const char *what, std::uintptr_t at,
             const std::array<std::uint8_t, N> &expected) {
  if (InGameImage(at) && InGameImage(at + N - 1) &&
      std::memcmp(reinterpret_cast<const void *>(at), expected.data(), N) == 0)
    return true;
  FeatureOff(guard, std::format("{} differs from 2.51", what));
  return false;
}
// The function behind a jump stub (as guards.cpp).
std::uintptr_t Follow(std::uintptr_t entry) { return CodeOf(entry); }
} // namespace

std::string InstallPartsGuard(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle) {
  const auto hang = Follow(FindAddress(kFeature, "what hangs a body's parts", kHang));
  const auto takeOff = Follow(FindAddress(kFeature, "what takes them off first", kTakeOff));
  const auto hung = Follow(FindAddress(kFeature, "whether a part hangs from another", kHung));
  if (!hang || !takeOff || !hung)
    return "off (not found)";
  // Every check, so the log names each difference at once.
  bool ok = Matches(kFeature, "what hangs a body's parts", hang, kHangStart);
  ok = Matches(kFeature, "its list", hang + kGatherAt, kGather) && ok;
  ok = Matches(kFeature, "what takes them off first", takeOff, kTakeOffStart) && ok;
  ok = Matches(kFeature, "which it takes off", takeOff + kByThePassAt, kByThePassTest) && ok;
  ok = Matches(kFeature, "a part's attachments' number", hung + kCountAt, kCountRead) && ok;
  ok = Matches(kFeature, "a part's attachments", hung + kListAt, kListRead) && ok;
  ok = Matches(kFeature, "an attachment that is off", hung + kOffAt, kOffTest) && ok;
  if (!ok)
    return "off (code differs from 2.51)";
  g_target = reinterpret_cast<void *>(hang);
  if (!sdk->hooking->Attach(handle, g_target, reinterpret_cast<void *>(&HangDetour),
                            reinterpret_cast<void **>(&g_hang))) {
    g_target = nullptr;
    FeatureOff(kFeature, "could not hook what hangs a body's parts");
    return "off (hook refused)";
  }
  FeatureOn(kFeature);
  return "on";
}

void RemovePartsGuard(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle) {
  if (g_target)
    sdk->hooking->Detach(handle, g_target);
  g_target = nullptr;
}

void TestStretch(int most) {
  g_stretch.store(most > 0 ? std::min<std::size_t>(static_cast<std::size_t>(most), loose::kStretch)
                           : loose::kStretch,
                  std::memory_order_relaxed);
}

int LooseParts(const RED4ext::ent::Entity *entity) {
  const auto *placed = Class(g_placed, "entIPlacedComponent");
  const auto *attachment = Class(g_attachment, "entITransformAttachment");
  if (!entity || !g_target || !placed || !attachment)
    return -1;
  int loose = 0;
  for (const auto &part : entity->components)
    loose += Loose(part.GetPtr(), placed, attachment) ? 1 : 0;
  return loose;
}

std::string LoosePartNames(const RED4ext::ent::Entity *entity) {
  const auto *placed = Class(g_placed, "entIPlacedComponent");
  const auto *attachment = Class(g_attachment, "entITransformAttachment");
  if (!entity || !g_target || !placed || !attachment)
    return {};
  std::map<std::string, int> names;
  for (const auto &part : entity->components)
    if (Loose(part.GetPtr(), placed, attachment))
      ++names[part->name.ToString()];
  std::string out;
  for (const auto &[name, count] : names)
    out += std::format("{}{}{}", out.empty() ? "" : " ", name,
                       count > 1 ? std::format("*{}", count) : "");
  return out;
}
} // namespace tandem::plugin::engine
