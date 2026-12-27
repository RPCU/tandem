// See armtint.hpp. Offsets: the class layouts of the SDK, read against the
// running game's first; the mesh's lock (+0x218) and an appearance's mesh
// (+0x50) from 2.51's code and ArchiveXL's headers (MIT).

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../log.hpp"
#include "access.hpp"
#include "armtint.hpp"

#include <RED4ext/CNamePool.hpp>
#include <RED4ext/NativeTypes.hpp>
#include <RED4ext/RTTISystem.hpp>
#include <RED4ext/ResourceLoader.hpp>
#include <RED4ext/Scripting/Natives/CMaterialInstance.hpp>
#include <RED4ext/Scripting/Natives/CMesh.hpp>
#include <RED4ext/Scripting/Natives/Generated/Color.hpp>
#include <RED4ext/Scripting/Natives/Generated/mesh/MeshAppearance.hpp>

#include <atomic>
#include <format>
#include <map>
#include <mutex>
#include <new>
#include <string>
#include <thread>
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

// Appearances of ours, by name: the mesh's own each was made from.
std::map<std::uint64_t, CName> g_sources;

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

template <class T>
void SetParameter(CMaterialInstance *material, const char *name, CName type, const T &to) {
  for (auto &parameter : material->params)
    if (parameter.name == name) {
      parameter.data = RED4ext::Variant(type, &to);
      return;
    }
  RED4ext::MaterialParameterInstance parameter;
  parameter.name = RED4ext::CNamePool::Add(name);
  parameter.data = RED4ext::Variant(type, &to);
  material->params.PushBack(parameter);
}

RED4ext::Color ColorOf(std::uint32_t rgb) {
  return {static_cast<std::uint8_t>(rgb >> 16), static_cast<std::uint8_t>(rgb >> 8),
          static_cast<std::uint8_t>(rgb), 255};
}

Token Load(std::uint64_t path) {
  Token token;
  RED4ext::ResourceRequest request;
  request.path = RED4ext::ResourcePath(path);
  g_known.load(RED4ext::ResourceLoader::Get(), token, request);
  return token;
}

// (test) The plates in one colour with no part of theirs in the scene's pair:
// their mask of what the pair colours is black, their own picture times this.
constexpr RED4ext::ResourcePath kNothingMasked("engine\\textures\\editor\\black.xbm");
Token g_black;

bool OneColour(CMaterialInstance *made, std::uint32_t rgb) {
  struct Reference { // the engine's rRef
    std::uint64_t path;
    Token token;
  };
  for (auto &parameter : made->params)
    if (parameter.name == "CWCustomizationMask") {
      auto *mask = static_cast<Reference *>(parameter.data.GetDataPtr());
      if (!mask)
        return false;
      mask->path = kNothingMasked;
      mask->token = g_black;
      const RED4ext::Vector4 colour(((rgb >> 16) & 255) / 255.f, ((rgb >> 8) & 255) / 255.f,
                                    (rgb & 255) / 255.f, 0.f);
      SetParameter(made, "BaseColorScale", "Vector4", colour);
      return true;
    }
  return false;
}

RED4ext::Handle<RED4ext::IMaterial> Tinted(const CMaterialInstance &from, std::uint32_t first,
                                           std::uint32_t second) {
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
  if (second == kOneColour)
    return OneColour(made, first) ? copy : RED4ext::Handle<RED4ext::IMaterial>();
  SetParameter(made, "CWCustomizationDebug", "Float", 1.0f);
  SetParameter(made, "CWCustomizationDebugPrimary", "Color", ColorOf(first));
  SetParameter(made, "CWCustomizationDebugSecondary", "Color", ColorOf(second));
  return copy;
}

// The mesh's list of appearances has no lock, and jobs read it: it grows in a
// new buffer, whose address goes in before its size; the old one is left as it
// is (some hundred bytes a pair of colours).
void Append(CMesh *mesh, const RED4ext::Handle<Appearance> &appearance) {
  using List = RED4ext::DynArray<RED4ext::Handle<Appearance>>;
  struct Raw {
    void *entries;
    std::uint32_t capacity;
    std::uint32_t size;
  };
  static_assert(sizeof(List) == sizeof(Raw));
  alignas(List) unsigned char room[sizeof(List)];
  auto *grown = new (room) List(mesh->appearances.GetAllocator()); // never destroyed: handed over
  grown->Reserve(mesh->appearances.Size() + 4);
  for (const auto &one : mesh->appearances)
    grown->PushBack(one);
  grown->PushBack(appearance);
  const auto &from = *reinterpret_cast<const Raw *>(room);
  auto &to = *reinterpret_cast<volatile Raw *>(&mesh->appearances);
  to.entries = from.entries;
  to.capacity = from.capacity;
  to.size = from.size;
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
  g_known.ok = ok;
  if (ok)
    FeatureOn(feature);
}

CName ArmTint(RED4ext::ent::IComponent *component, std::uint32_t first, std::uint32_t second) {
  if (!component || !g_known.ok)
    return {};
  auto *path = Value<std::uint64_t>(component, "mesh");
  auto *shown = Value<CName>(component, "meshAppearance");
  if (!path || !*path || !shown)
    return {};
  // On the body already, so loaded: the token has it at once.
  const auto token = Load(*path);
  if (!token || !token->IsLoaded())
    return {};
  if (second == kOneColour) {
    if (!g_black)
      g_black = Load(kNothingMasked);
    if (!g_black || !g_black->IsLoaded())
      return {};
  }
  auto *resource = token->resource.GetPtr();
  if (!resource || resource->GetType()->GetName() != "CMesh")
    return {};
  auto *mesh = static_cast<CMesh *>(resource);
  const auto known = g_sources.find(shown->hash);
  const auto source = known == g_sources.end() ? *shown : known->second;
  const auto wanted = std::format("tandem_tint_{:06x}_{:06x}_{}", first, second, source.ToString());
  if (Named(mesh, CName(wanted.c_str())))
    return CName(wanted.c_str());
  auto *from = Named(mesh, source);
  if (!from)
    from = Named(mesh, "default");
  if (!from ||
      *reinterpret_cast<CMesh **>(reinterpret_cast<std::uint8_t *>(from) + kAppearanceMesh) != mesh)
    return {};
  std::vector<CName> names;
  int plates = 0;
  {
    const Writes _(mesh);
    for (const auto chunk : from->chunkMaterials) {
      auto name = chunk;
      for (std::uint32_t i = 0; i < mesh->materialEntries.Size(); ++i) {
        auto &entry = mesh->materialEntries[i];
        if (entry.name != chunk)
          continue;
        const auto material = entry.materialWeak.Lock();
        if (material && material->GetType() == g_known.material &&
            material->baseMaterial.path == kPlates) {
          const auto text = std::format("{}_tandem_{:06x}_{:06x}", chunk.ToString(), first, second);
          name = RED4ext::CNamePool::Add(text.c_str());
          ++plates;
          entry.material = material; // else let go once nobody shows it: copied from again
          bool there = false;
          for (const auto &other : mesh->materialEntries)
            there = there || other.name == name;
          if (!there) {
            auto copy =
                Tinted(*static_cast<const CMaterialInstance *>(material.GetPtr()), first, second);
            if (!copy)
              return {};
            RED4ext::CMeshMaterialEntry added{};
            added.name = name;
            added.isLocalInstance = true;
            added.material = copy;
            added.materialWeak = copy;
            mesh->materialEntries.EmplaceBack(added);
          }
        }
        break;
      }
      names.push_back(name);
    }
  }
  if (plates == 0)
    return {};
  auto *appearance = static_cast<Appearance *>(g_known.appearance->CreateInstance(true));
  if (!appearance)
    return {};
  const RED4ext::Handle<Appearance> handle(appearance);
  appearance->name = RED4ext::CNamePool::Add(wanted.c_str());
  for (const auto name : names)
    appearance->chunkMaterials.PushBack(name);
  *reinterpret_cast<CMesh **>(reinterpret_cast<std::uint8_t *>(appearance) + kAppearanceMesh) =
      mesh;
  Append(mesh, handle);
  g_sources[appearance->name.hash] = source;
  log::Info("arm tint: {} of {} on {}: {} of {} materials in {:06x} and {:06x}", wanted,
            source.ToString(), component->name.ToString(), plates, names.size(), first, second);
  return appearance->name;
}
} // namespace tandem::plugin::engine
