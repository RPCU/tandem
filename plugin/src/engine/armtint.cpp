// See armtint.hpp. Offsets: the class layouts of the SDK, read against the
// running game's first; the mesh's lock (+0x218) and an appearance's mesh
// (+0x50) from 2.51's code and ArchiveXL's headers (MIT).

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../log.hpp"
#include "access.hpp"
#include "armpicture.hpp"
#include "armtint.hpp"

#include "tandem/session.hpp"

#include <RED4ext/CNamePool.hpp>
#include <RED4ext/NativeTypes.hpp>
#include <RED4ext/RTTISystem.hpp>
#include <RED4ext/ResourceLoader.hpp>
#include <RED4ext/Scripting/Natives/CMaterialInstance.hpp>
#include <RED4ext/Scripting/Natives/CMesh.hpp>
#include <RED4ext/Scripting/Natives/Generated/mesh/MeshAppearance.hpp>

#include <algorithm>
#include <atomic>
#include <format>
#include <map>
#include <memory>
#include <mutex>
#include <set>
#include <string>
#include <thread>
#include <utility>
#include <vector>

namespace tandem::plugin::engine {
namespace {
using RED4ext::CMaterialInstance;
using RED4ext::CMesh;
using RED4ext::CName;
using Appearance = RED4ext::mesh::MeshAppearance;

constexpr RED4ext::ResourcePath kPlates("base\\materials\\metal_base_cyberware_customization.mt");
constexpr std::size_t kMeshLock = 0x218, kAppearanceMesh = 0x50;

// As conversations.cpp: the loader's request (the SDK's by-path one is inlined
// in 2.51).
constexpr std::uint32_t kLoad = 2365013187;
constexpr std::uint32_t kLoaderInstance = 2017202228; // the SDK's ResourceLoader::Get
using Token = RED4ext::SharedPtr<RED4ext::ResourceToken<>>;
using LoadFn = std::uintptr_t (*)(RED4ext::ResourceLoader *, Token &,
                                  const RED4ext::ResourceRequest &);

// The engine's reader-writer spin lock: a byte, -1 written, 0 free, else its
// readers.
class Writes {
public:
  explicit Writes(CMesh *mesh)
      : m_state(
            *reinterpret_cast<std::int8_t *>(reinterpret_cast<std::uint8_t *>(mesh) + kMeshLock)) {
    for (std::int8_t open = 0; !m_state.compare_exchange_weak(open, -1, std::memory_order_acquire);
         open = 0)
      std::this_thread::yield();
  }
  ~Writes() { m_state.store(0, std::memory_order_release); }
  Writes(const Writes &) = delete;
  Writes &operator=(const Writes &) = delete;

private:
  std::atomic_ref<std::int8_t> m_state;
};

struct Layout {
  LoadFn load = nullptr;
  RED4ext::CClass *appearance = nullptr;
  RED4ext::CClass *material = nullptr;
  bool ok = false;
};

Layout g_known;

// What was made for one mesh in one pair.
struct Made {
  RED4ext::WeakHandle<RED4ext::CResource> mesh;
  CName appearance, source; // and the mesh's own it was made from
  std::uint64_t colours{};
};
std::vector<Made> g_made;
// Since when each pair of g_made is worn by nobody.
std::map<std::uint64_t, std::uint64_t> g_unusedUs;
constexpr std::uint64_t kUnusedUs = 10'000'000;
// The pairs the loaded meshes have at once, whoever wore them: a pair is some
// 6 MB of pictures a brand, kept with its mesh.
constexpr std::size_t kMostPairs = 16;

template <class T> T *Value(RED4ext::ent::IComponent *component, const char *property) {
  auto *found = component->GetType()->GetProperty(property);
  return found ? reinterpret_cast<T *>(reinterpret_cast<std::uint8_t *>(component) +
                                       found->valueOffset)
               : nullptr;
}

Appearance *Named(CMesh *mesh, CName name) {
  for (auto &appearance : mesh->appearances)
    if (appearance && appearance->name == name)
      return appearance.GetPtr();
  return nullptr;
}

Token Load(std::uint64_t path) {
  Token token;
  RED4ext::ResourceRequest request;
  request.path = RED4ext::ResourcePath(path);
  g_known.load(RED4ext::ResourceLoader::Get(), token, request);
  return token;
}

// Black: nothing of the plates for the scene's pair to colour.
constexpr RED4ext::ResourcePath kNothingMasked("engine\\textures\\editor\\black.xbm");
Token g_black;

struct Reference { // the engine's rRef
  std::uint64_t path;
  Token token;
};
static_assert(sizeof(Reference) == 0x18);
Reference *ReferenceOf(CMaterialInstance *material, const char *name) {
  for (auto &parameter : material->params)
    if (parameter.name == name)
      return static_cast<Reference *>(parameter.data.GetDataPtr());
  return nullptr;
}

// A copy of a plates' material with this picture for its own.
RED4ext::Handle<RED4ext::IMaterial> Painted(const CMaterialInstance &from,
                                            const RED4ext::Handle<RED4ext::CResource> &picture) {
  auto *made = static_cast<CMaterialInstance *>(g_known.material->CreateInstance(true));
  if (!made)
    return {};
  RED4ext::Handle<RED4ext::IMaterial> copy(static_cast<RED4ext::IMaterial *>(made));
  made->baseMaterial = from.baseMaterial;
  made->enableMask = from.enableMask;
  made->resourceVersion = from.resourceVersion;
  made->audioTag = from.audioTag;
  for (const auto &parameter : from.params)
    made->params.PushBack(parameter);
  auto *base = ReferenceOf(made, "BaseColor"), *mask = ReferenceOf(made, "CWCustomizationMask");
  if (!base || !mask)
    return {};
  auto token = RED4ext::MakeShared<RED4ext::ResourceToken<>>();
  token->path = RED4ext::ResourcePath(base->path);
  token->resource = picture;
  token->finished = 1;
  base->token = token;
  mask->path = kNothingMasked;
  mask->token = g_black;
  return copy;
}

// A loaded mesh is only ever added to: nothing of ours is taken out of its
// lists, nor moved, before the mesh itself is let go. The engine's readers of
// the materials take the mesh's lock, and one that comes back from loading
// looks for the entry it left by number and name (2.51 0x140DA6467); the
// appearances have no lock. So each list grows in a new buffer, whose address
// goes in before its size, and the old one stays as it was for whoever is still
// at it, until the mesh is gone.
struct RawList {
  void *entries;
  std::uint32_t capacity;
  std::uint32_t size;
};
struct Retired {
  RED4ext::WeakHandle<RED4ext::CResource> mesh;
  std::shared_ptr<void> list;
};
std::vector<Retired> g_retired;

template <class T>
void Append(const RED4ext::Handle<RED4ext::CResource> &mesh, RED4ext::DynArray<T> &list,
            const std::vector<T> &added) {
  static_assert(sizeof(RED4ext::DynArray<T>) == sizeof(RawList));
  auto next = std::make_shared<RED4ext::DynArray<T>>(list.GetAllocator());
  next->Reserve(list.Size() + static_cast<std::uint32_t>(added.size()));
  for (const auto &one : list)
    next->PushBack(one);
  for (const auto &one : added)
    next->PushBack(one);
  auto &from = *reinterpret_cast<RawList *>(next.get());
  auto &to = *reinterpret_cast<volatile RawList *>(&list);
  const RawList old{to.entries, to.capacity, to.size};
  to.entries = from.entries;
  to.capacity = from.capacity;
  to.size = from.size;
  from = old;
  g_retired.push_back({mesh, std::move(next)});
}

bool Loaded(const RED4ext::WeakHandle<RED4ext::CResource> &mesh) {
  return static_cast<bool>(mesh.Lock());
}
} // namespace

void CheckArmTint() {
  constexpr auto feature = feature::kArmTint;
  bool ok = ClassSizeIs(feature, "CMesh", sizeof(CMesh));
  ok = ClassSizeIs(feature, "meshMeshAppearance", sizeof(Appearance)) && ok;
  ok = ClassSizeIs(feature, "CMaterialInstance", sizeof(CMaterialInstance)) && ok;
  ok = ClassSizeIs(feature, "CMeshMaterialEntry", sizeof(RED4ext::CMeshMaterialEntry)) && ok;
  ok = PropertyAt(feature, "CMesh", "materialEntries", 0xE0) && ok;
  ok = PropertyAt(feature, "CMesh", "appearances", 0x1E0) && ok;
  ok = PropertyAt(feature, "meshMeshAppearance", "name", 0x30) && ok;
  ok = PropertyAt(feature, "meshMeshAppearance", "chunkMaterials", 0x38) && ok;
  ok = PropertyAt(feature, "CMaterialInstance", "params", 0x78) && ok;
  ok = PropertyAt(feature, "CMaterialInstance", "baseMaterial", 0x48) && ok;
  g_known.load = Find<LoadFn>(feature, "the resource loader's load request", kLoad);
  ok = g_known.load && FindAddress(feature, "the resource loader (SDK)", kLoaderInstance) && ok;
  auto *rtti = RED4ext::CRTTISystem::Get();
  g_known.appearance = rtti->GetClass("meshMeshAppearance");
  g_known.material = rtti->GetClass("CMaterialInstance");
  ok = CheckArmPictures() && ok;
  g_known.ok = ok;
  if (ok)
    FeatureOn(feature);
}

static bool g_testOff = false; // game thread

bool ArmTintOn() { return g_known.ok && !g_testOff; }

void TestArmTint(bool on) { g_testOff = !on; }

CName ArmTint(RED4ext::ent::IComponent *component, std::uint64_t colours) {
  if (!component || colours == 0 || !ArmTintOn())
    return {};
  auto *path = Value<std::uint64_t>(component, "mesh");
  auto *shown = Value<CName>(component, "meshAppearance");
  if (!path || !*path || !shown)
    return {};
  // On the body already, so loaded: the token has it at once.
  const auto token = Load(*path);
  if (!token || !token->IsLoaded())
    return {};
  auto *resource = token->resource.GetPtr();
  if (!resource || resource->GetType()->GetName() != "CMesh")
    return {};
  auto *mesh = static_cast<CMesh *>(resource);
  auto source = *shown;
  for (const auto &made : g_made)
    if (made.appearance == *shown) {
      if (made.colours == colours)
        return {};
      source = made.source;
    }
  const CName wanted(
      std::format("tandem_tint_{:012x}_{}", colours & 0xFFFFFFFFFFFF, source.ToString()).c_str());
  for (const auto &made : g_made)
    if (made.appearance == wanted && made.mesh.Lock().GetPtr() == resource)
      return wanted;
  auto *from = Named(mesh, source);
  if (!from)
    from = Named(mesh, "default");
  if (!from ||
      *reinterpret_cast<CMesh **>(reinterpret_cast<std::uint8_t *>(from) + kAppearanceMesh) != mesh)
    return {};
  std::set<std::uint64_t> pairs{colours};
  for (const auto &made : g_made)
    pairs.insert(made.colours);
  if (pairs.size() > kMostPairs) {
    g_known.ok = false;
    FeatureOff(feature::kArmTint, std::format("more than {} pairs of colours at once", kMostPairs));
    return {};
  }
  // Its plates' materials, held from here: the engine lets go of them once the
  // look they are of is not shown.
  std::map<std::uint64_t, RED4ext::Handle<RED4ext::IMaterial>> plates;
  {
    const Writes _(mesh);
    for (const auto &entry : mesh->materialEntries) {
      if (std::ranges::find(from->chunkMaterials, entry.name) == from->chunkMaterials.end())
        continue;
      const auto material = entry.materialWeak.Lock();
      if (material && material->GetType() == g_known.material &&
          material->baseMaterial.path == kPlates)
        plates.emplace(entry.name.hash, material);
    }
  }
  if (plates.empty())
    return {};
  if (!g_black)
    g_black = Load(kNothingMasked);
  if (!g_black || !g_black->IsLoaded())
    return kArmTintWaits;
  std::map<std::uint64_t, RED4ext::Handle<RED4ext::CResource>> pictures;
  bool waits = false;
  for (const auto &[name, material] : plates) {
    auto *instance = static_cast<CMaterialInstance *>(material.GetPtr());
    const auto *base = ReferenceOf(instance, "BaseColor"),
               *mask = ReferenceOf(instance, "CWCustomizationMask");
    if (!base || !mask) // the template's own checker or grey: no style's plate
      continue;
    std::string why;
    auto &picture = pictures[name];
    const auto step = PictureOf({base->path, mask->path, colours}, picture, why);
    if (step == PictureStep::Failed) {
      // For every partner: half of them right would be told apart by no one.
      g_known.ok = false;
      FeatureOff(feature::kArmTint,
                 std::format("the plates of {}: {}", component->name.ToString(), why));
      return {};
    }
    waits = waits || step == PictureStep::Wait;
  }
  if (waits)
    return kArmTintWaits;
  if (pictures.empty())
    return {};
  Made made{.mesh = token->resource, .source = source, .colours = colours};
  std::vector<std::pair<CName, RED4ext::Handle<RED4ext::IMaterial>>> copies;
  std::map<std::uint64_t, CName> renamed;
  for (const auto &[name, picture] : pictures) {
    auto copy = Painted(*static_cast<const CMaterialInstance *>(plates[name].GetPtr()), picture);
    if (!copy)
      return {};
    const auto own = RED4ext::CNamePool::Add(
        std::format("{}_tandem_{:012x}", CName(name).ToString(), colours & 0xFFFFFFFFFFFF).c_str());
    renamed[name] = own;
    copies.emplace_back(own, std::move(copy));
  }
  {
    const Writes _(mesh);
    std::vector<RED4ext::CMeshMaterialEntry> added;
    for (auto &[name, copy] : copies) {
      // (There already: another look of this mesh in the same pair.)
      const auto there = std::ranges::any_of(mesh->materialEntries,
                                             [&](const auto &entry) { return entry.name == name; });
      if (there)
        continue;
      // (Its number is never looked up: the entry has its material.)
      RED4ext::CMeshMaterialEntry entry{};
      entry.name = name;
      entry.isLocalInstance = true;
      entry.material = copy;
      entry.materialWeak = copy;
      added.push_back(entry);
    }
    if (!added.empty())
      Append(token->resource, mesh->materialEntries, added);
  }
  auto *appearance = static_cast<Appearance *>(g_known.appearance->CreateInstance(true));
  if (!appearance)
    return {};
  const RED4ext::Handle<Appearance> handle(appearance);
  made.appearance = RED4ext::CNamePool::Add(
      std::format("tandem_tint_{:012x}_{}", colours & 0xFFFFFFFFFFFF, source.ToString()).c_str());
  appearance->name = made.appearance;
  for (const auto chunk : from->chunkMaterials) {
    const auto own = renamed.find(chunk.hash);
    appearance->chunkMaterials.PushBack(own == renamed.end() ? chunk : own->second);
  }
  *reinterpret_cast<CMesh **>(reinterpret_cast<std::uint8_t *>(appearance) + kAppearanceMesh) =
      mesh;
  Append(token->resource, mesh->appearances, {handle});
  log::Info("arm tint: {} of {} in {:06x} and {:06x}: {} of {} materials",
            component->name.ToString(), source.ToString(), colours >> 24 & 0xFFFFFF,
            colours & 0xFFFFFF, renamed.size(), from->chunkMaterials.Size());
  g_made.push_back(std::move(made));
  return wanted;
}

void KeepArmTints(std::span<const std::uint64_t> colours) {
  const auto now = net::NowUs();
  std::erase_if(g_retired, [](const Retired &old) { return !Loaded(old.mesh); });
  std::erase_if(g_made, [](const Made &made) { return !Loaded(made.mesh); });
  std::erase_if(g_unusedUs, [&](const auto &pair) {
    return std::ranges::find(colours, pair.first) != colours.end();
  });
  // A pair nobody wears: its pictures go with the last material that has them.
  for (const auto pair : PairsOfPictures()) {
    if (std::ranges::find(colours, pair) != colours.end())
      continue;
    const auto since = g_unusedUs.try_emplace(pair, now).first->second;
    if (!colours.empty() && now - since < kUnusedUs)
      continue;
    g_unusedUs.erase(pair);
    ForgetPictures(pair);
    log::Info("arm tint: nobody wears {:06x} and {:06x}: let go, {} picture(s) kept; {} look(s) "
              "stay with their mesh",
              pair >> 24 & 0xFFFFFF, pair & 0xFFFFFF, PicturesKept(), g_made.size());
  }
  if (colours.empty()) {
    ForgetPictures(0);
    g_black = {};
  }
}
} // namespace tandem::plugin::engine
