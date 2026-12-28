// See variants.hpp. Measured on 2.51 (offline); hash from the address library.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../log.hpp"
#include "access.hpp"
#include "guarded.hpp"
#include "tandem/look_variants.hpp"
#include "tandem/strong_count.hpp"
#include "variants.hpp"

#include <array>
#include <atomic>
#include <cstring>
#include <format>
#include <mutex>

namespace tandem::plugin::engine {
namespace {
constexpr std::string_view kFeature = feature::kLookVariants;

// The job that builds an entity's appearance (0x1418D3550, one caller): (work,
// context). The work: the builder at +0x00, the entity template's appearance at
// +0x18 (its name in the .app at +0x10). The builder: its request at +0xA0. The
// request: the entity's id +0x20, the look asked for +0x28, the variant +0x30
// (read before the roll, written after it) and whether to roll at all +0xCB.
// The builder may be gone by the time the job runs: whoever asked for the body
// let go of it, and its memory is something else's. The job says "called off"
// first (+0x08, its +0x5C), then takes a weak handle to the builder (+0x20, its
// count +0x28) and only then looks at it: so do we. (A hook that looked first
// crashed a partner's game, 2026-12-28 00:59: the count was 0.)
constexpr std::uint32_t kBuildAppearance = 368711144;
// The roll (0x1418791A0, called by that job alone): (the .app resource, where
// the name goes, the look): the look's name or one of its children's.
constexpr std::uint32_t kRollVariant = 2956074170;
constexpr std::size_t kWorkTemplate = 0x18, kTemplateLook = 0x10, kBuilderRequest = 0xA0,
                      kRequestEntity = 0x20, kRequestVariant = 0x30, kRequestRolls = 0xCB,
                      kWorkState = 0x08, kStateOff = 0x5C, kWorkHandle = 0x20;
// How the job lets go of the builder: one holder less (true: it was the last),
// then what it had, then its memory.
constexpr std::uint32_t kLetGo = 2816742918, kEmpty = 2574584325, kFree = 1100747769;

struct Code {
  std::uint32_t hash;
  std::uint32_t offset;
  const char *bytes; // hex, no relative operands
  const char *what;
};
constexpr Code kCode[] = {
    // push rbp,r12,r14; lea rbp,[rsp-70h]; sub rsp,170h
    {kBuildAppearance, 0x000, "405541544156488d6c24904881ec70010000", "a body's appearance"},
    // mov rax,[r14]; mov rbx,[r14+18h]; mov rdi,[rax+0A0h]; mov rbx,[rbx+10h];
    // cmp byte [rdi+0CBh],0; je: the look itself
    {kBuildAppearance, 0x110, "498b06498b5e18488bb8a0000000488b5b1080bfcb000000000f84",
     "whether a body's look is rolled"},
    // mov rax,[r14]; mov rcx,[rax+0A0h]; mov rax,r15; cmp byte [rcx+0CBh],0;
    // cmovne rax,rbx; mov [rcx+30h],rax: the variant it has
    {kBuildAppearance, 0x213, "498b06488b88a0000000498bc780b9cb00000000480f45c348894130",
     "where a body's variant is kept"},
    // mov rax,[rcx+8]; mov r12,rdx; mov r14,rcx; cmp byte [rax+5Ch],0; jne: off
    {kBuildAppearance, 0x012, "488b41084c8be24c8bf180785c000f85", "whether a body is called off"},
    // mov rax,[rcx+28h]; mov rax,[r14+20h]: the builder's weak handle
    {kBuildAppearance, 0x026, "488b4128", "a body's builder: its count"},
    {kBuildAppearance, 0x071, "498b4620", "a body's builder"},
    // push rbx; sub rsp,20h; mov rdx,[rcx+8]; mov rbx,rcx; test rdx,rdx
    {kLetGo, 0x000, "40534883ec20488b5108488bd94885d2", "one holder less"},
    // mov [rsp+10h],rbx; mov [rsp+18h],rsi; push rdi; sub rsp,20h; mov rbx,rcx;
    // add rcx,0F8h
    {kEmpty, 0x000, "48895c24104889742418574883ec20488bd94881c1f8000000", "a builder's end"},
    // sub rsp,38h; mov r9,rcx; mov [rsp+20h],rcx
    {kFree, 0x000, "4883ec384c8bc948894c2420", "a builder's memory given back"},
    // mov [rsp+18h],rbx; mov [rsp+10h],rdx; mov [rsp+8],rcx; push rbp to r15
    {kRollVariant, 0x000, "48895c2418488954241048894c2408", "the roll of a look's variant"},
};

using BuildAppearance = void (*)(std::uint8_t *, void *);
BuildAppearance g_build = nullptr;
using RollVariant = RED4ext::CName *(*)(void *, RED4ext::CName *, RED4ext::CName);
RollVariant g_roll = nullptr;
void *g_target = nullptr, *g_rollTarget = nullptr;

template <class T> T &At(std::uint8_t *base, std::size_t offset) {
  return *reinterpret_cast<T *>(base + offset);
}

// The engine's handle: a thing and the count of who holds it.
struct Handle {
  std::uint8_t *object;
  std::int32_t *count;
};
using LetGo = bool (*)(Handle *);
using OfBuilder = void (*)(std::uint8_t *);
LetGo g_letGo = nullptr;
OfBuilder g_empty = nullptr, g_free = nullptr;

// The builder this job is for, held as long as this lives; none: called off, or
// gone, and its memory is another's.
class Builder {
public:
  explicit Builder(std::uint8_t *work) {
    const auto *state = At<std::uint8_t *>(work, kWorkState);
    const auto &weak = At<Handle>(work, kWorkHandle);
    if (state[kStateOff] == 0 && weak.count && TakeStrong(*weak.count))
      m_held = weak;
  }
  ~Builder() {
    // (Let go of by everyone else meanwhile: its end is ours to see to, as it
    // is the job's.)
    if (auto *object = m_held.object; m_held.count && g_letGo(&m_held) && object) {
      g_empty(object);
      g_free(object);
    }
  }
  Builder(const Builder &) = delete;
  Builder &operator=(const Builder &) = delete;
  bool Held() const { return m_held.object != nullptr; }

private:
  Handle m_held{};
};

// Taken for a moment on a job thread, never across an engine call.
std::mutex g_lock;
variants::Book g_book;
std::atomic<std::uint32_t> g_built{0}, g_asked{0}, g_other{0};

// The body this thread builds the appearance of. The job calls the roll itself,
// on its own thread; what it rolled is taken there, never from the request once
// the job is over (its owner may be done with it).
struct Building {
  bool on = false;
  std::uint64_t wanted = 0, drawn = 0;
};
thread_local Building t_building;

// alone: nothing: it reads what the engine rolled; only a copy was asked for in one.
RED4ext::CName *DetourRoll(void *resource, RED4ext::CName *out, RED4ext::CName look) {
  auto *rolled = g_roll(resource, out, look);
  auto &now = t_building;
  if (now.on && rolled) {
    // The look itself is no child of its own: asked for, it is rolled past.
    if (now.wanted != 0 && now.wanted == look.hash)
      *rolled = look;
    now.drawn = rolled->hash;
  }
  return rolled;
}

// alone: nothing: it notes the variant drawn; only a session asks for one.
void DetourBuild(std::uint8_t *work, void *context) {
  std::uint64_t entity = 0, wanted = 0;
  {
    const Builder builder(work);
    auto *built = builder.Held() ? At<std::uint8_t *>(work, 0) : nullptr;
    auto *request = built ? At<std::uint8_t *>(built, kBuilderRequest) : nullptr;
    auto *look = request ? At<std::uint8_t *>(work, kWorkTemplate) : nullptr;
    if (look) {
      entity = At<std::uint64_t>(request, kRequestEntity);
      const auto parent = At<std::uint64_t>(look, kTemplateLook);
      {
        std::lock_guard _(g_lock);
        wanted = g_book.Wanted(entity, parent);
      }
      if (wanted != 0 && wanted != parent) {
        At<std::uint64_t>(request, kRequestVariant) = wanted;
        At<std::uint8_t>(request, kRequestRolls) = 1;
      }
      // Not rolled: the variant the request names, if the engine finds it among
      // the look's own (else it rolls); no roll at all: the look itself.
      const bool rolls = At<std::uint8_t>(request, kRequestRolls) != 0;
      t_building = {true, wanted, rolls ? At<std::uint64_t>(request, kRequestVariant) : parent};
    }
  }
  if (!t_building.on)
    return g_build(work, context); // nobody's any more: the job does nothing
  g_build(work, context);
  const auto drawn = t_building.drawn;
  t_building = {};
  g_built.fetch_add(1, std::memory_order_relaxed);
  if (wanted) {
    g_asked.fetch_add(1, std::memory_order_relaxed);
    if (drawn != wanted)
      g_other.fetch_add(1, std::memory_order_relaxed);
    log::Debug("look variants: entity {:x} asked in {}, built in {}", entity,
               RED4ext::CName(wanted).ToString(), RED4ext::CName(drawn).ToString());
  }
  std::lock_guard _(g_lock);
  g_book.Built(entity, drawn);
}

int Nibble(char c) {
  if (c >= '0' && c <= '9')
    return c - '0';
  return c >= 'a' && c <= 'f' ? c - 'a' + 10 : -1;
}

// Whether the code there is the one measured (said when not).
bool CodeMatches(const Code &code) {
  const auto base = FindAddress(kFeature, code.what, code.hash);
  if (!base)
    return false;
  std::array<std::uint8_t, 32> bytes{};
  const auto size = std::strlen(code.bytes) / 2;
  const auto at = base + code.offset;
  bool same = size <= bytes.size() && InGameImage(at) && InGameImage(at + size - 1) &&
              CopyOut(reinterpret_cast<const void *>(at), bytes.data(), size);
  for (std::size_t i = 0; same && i < size; ++i)
    same = bytes[i] == (Nibble(code.bytes[2 * i]) << 4 | Nibble(code.bytes[2 * i + 1]));
  if (!same)
    FeatureOff(kFeature, std::format("{} differs from 2.51 at +0x{:X} (or another mod's hook)",
                                     code.what, code.offset));
  return same;
}
} // namespace

std::string InstallLookVariants(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle) {
  const auto base = FindAddress(kFeature, "a body's appearance", kBuildAppearance);
  const auto roll = FindAddress(kFeature, "the roll of a look's variant", kRollVariant);
  if (!base || !roll)
    return "off (not found)";
  bool ok = true;
  for (const auto &code : kCode)
    ok = CodeMatches(code) && ok; // every mismatch named
  if (!ok)
    return "off (code differs from 2.51)";
  g_letGo = reinterpret_cast<LetGo>(FindAddress(kFeature, "one holder less", kLetGo));
  g_empty = reinterpret_cast<OfBuilder>(FindAddress(kFeature, "a builder's end", kEmpty));
  g_free =
      reinterpret_cast<OfBuilder>(FindAddress(kFeature, "a builder's memory given back", kFree));
  if (!g_letGo || !g_empty || !g_free)
    return "off (not found)";
  g_rollTarget = reinterpret_cast<void *>(roll);
  if (!sdk->hooking->Attach(handle, g_rollTarget, reinterpret_cast<void *>(&DetourRoll),
                            reinterpret_cast<void **>(&g_roll))) {
    g_rollTarget = nullptr;
    FeatureOff(kFeature, "could not hook the roll of a look's variant");
    return "off (hook refused)";
  }
  g_target = reinterpret_cast<void *>(base);
  if (!sdk->hooking->Attach(handle, g_target, reinterpret_cast<void *>(&DetourBuild),
                            reinterpret_cast<void **>(&g_build))) {
    g_target = nullptr;
    FeatureOff(kFeature, "could not hook what builds a body's appearance");
    return "off (hook refused)";
  }
  return "hooked (reads; writes for a copy asked in a variant alone)";
}

void RemoveLookVariants(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle) {
  if (g_target)
    sdk->hooking->Detach(handle, g_target);
  if (g_rollTarget)
    sdk->hooking->Detach(handle, g_rollTarget);
  g_target = g_rollTarget = nullptr;
}

void CheckLookVariants() {
  if (g_target) // (said at load when not)
    FeatureOn(kFeature);
}

std::uint64_t VariantOf(std::uint64_t entity) {
  std::lock_guard _(g_lock);
  return g_book.VariantOf(entity);
}

void WantVariant(std::uint64_t entity, std::uint64_t variant) {
  std::lock_guard _(g_lock);
  g_book.Want(entity, variant);
}

void LookVariantsReport() {
  const auto asked = g_asked.exchange(0), other = g_other.exchange(0), built = g_built.exchange(0);
  if (asked || built)
    log::Info("look variants: {} bodies built, {} copies asked in their owner's, {} of them "
              "built in another",
              built, asked, other);
}
} // namespace tandem::plugin::engine
