// What a workspot or a scene authors for V's body (poses.hpp;
// docs/architecture/fpp-poses.md; research engine/story.md §13.183, read in
// the 2.50 archives with tools/archive/poses.py).

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../log.hpp"
#include "access.hpp"
#include "poses.hpp"

#include <RED4ext/RTTISystem.hpp>

#include <windows.h>

#include <algorithm>
#include <atomic>
#include <format>

namespace tandem::plugin::engine {
namespace {
// Offsets and sizes from the game's RTTI, by name (CheckPoseData).
struct Layout {
  RED4ext::CClass *workspot{}, *tree{}, *scene{}, *animSet{};
  std::uint32_t workspotTree{};                     // workWorkspotResource, a handle
  std::uint32_t finalAnimsets{};                    // workWorkspotTree
  std::uint32_t entrySize{}, entryRig{};            // workWorkspotAnimsetEntry
  std::uint32_t entrySetup{}, entryHandles{};       // its animations (animAnimSetup), handles
  std::uint32_t setupCinematics{}, setupGameplay{}; // animAnimSetup's two set lists
  std::uint32_t playerActors{}, refs{};             // scnSceneResource
  std::uint32_t actorSize{}, bodySets{};            // scnPlayerActorDef
  std::uint32_t idSize{}, id{};                     // scnCinematicAnimSetSRRefId
  std::uint32_t cinematicSets{};                    // scnSRRefCollection
  std::uint32_t setRefSize{}, setRef{};             // scnCinematicAnimSetSRRef
  std::uint32_t animSetRig{};                       // animAnimSet, an rRef
};
Layout g_layout;
std::atomic_bool g_ok{false};

constexpr std::uint32_t kMaxItems = 256;

// DynArray: entries +0, capacity +8, size +0xC.
struct Array {
  const std::uint8_t *entries;
  std::uint32_t size;
};
Array ArrayAt(const std::uint8_t *at) {
  return {*reinterpret_cast<const std::uint8_t *const *>(at),
          *reinterpret_cast<const std::uint32_t *>(at + 0xC)};
}
// rRef and raRef: the resource path's hash at +0.
std::uint64_t PathAt(const std::uint8_t *at) {
  return *reinterpret_cast<const std::uint64_t *>(at);
}

bool IsA(const void *object, RED4ext::CClass *type) {
  __try {
    auto *found = static_cast<RED4ext::ISerializable *>(const_cast<void *>(object))->GetType();
    return found && type && found->IsA(type);
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return false;
  }
}

// ---- guarded reads (no C++ objects with destructors in __try functions) ----

constexpr std::uint32_t kMaxRigs = 32;
struct Rigs {
  std::uint32_t count = 0;
  std::uint64_t hashes[kMaxRigs] = {};
};

bool ReadWorkspot(const std::uint8_t *resource, const Layout &l, Rigs &out) {
  __try {
    // A handle: the instance at +0.
    const auto *tree = *reinterpret_cast<const std::uint8_t *const *>(resource + l.workspotTree);
    if (!tree)
      return false;
    const auto sets = ArrayAt(tree + l.finalAnimsets);
    if (sets.size > kMaxItems || (sets.size && !sets.entries))
      return false;
    for (std::uint32_t i = 0; i < sets.size && out.count < kMaxRigs; ++i) {
      const auto *entry = sets.entries + i * l.entrySize;
      // A rig listed with no anim set holds no animation for it: every boss
      // grab's victim workspot lists the base rigs so, empty (research
      // combat.md §13.412), and read as authored the puppet tried to play
      // a workspot with nothing for its rig.
      const auto setup = entry + l.entrySetup;
      if (ArrayAt(setup + l.setupCinematics).size == 0 &&
          ArrayAt(setup + l.setupGameplay).size == 0 && ArrayAt(entry + l.entryHandles).size == 0)
        continue;
      if (const auto rig = PathAt(entry + l.entryRig); rig != 0)
        out.hashes[out.count++] = rig;
    }
    return true;
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return false;
  }
}

bool ReadScene(const std::uint8_t *resource, const Layout &l, Rigs &out) {
  __try {
    const auto actors = ArrayAt(resource + l.playerActors);
    const auto sets = ArrayAt(resource + l.refs + l.cinematicSets);
    if (actors.size > kMaxItems || sets.size > 4096 || (actors.size && !actors.entries) ||
        (sets.size && !sets.entries))
      return false;
    for (std::uint32_t a = 0; a < actors.size; ++a) {
      const auto ids = ArrayAt(actors.entries + a * l.actorSize + l.bodySets);
      if (ids.size > kMaxItems || (ids.size && !ids.entries))
        return false;
      for (std::uint32_t i = 0; i < ids.size && out.count < kMaxRigs; ++i) {
        const auto index =
            *reinterpret_cast<const std::uint32_t *>(ids.entries + i * l.idSize + l.id);
        if (index >= sets.size)
          continue;
        if (const auto set = PathAt(sets.entries + index * l.setRefSize + l.setRef); set != 0)
          out.hashes[out.count++] = set;
      }
    }
    return true;
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return false;
  }
}

bool ReadPath(const std::uint8_t *object, std::uint32_t offset, std::uint64_t &out) {
  __try {
    out = PathAt(object + offset);
    return true;
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return false;
  }
}

std::vector<std::uint64_t> Unique(const Rigs &rigs) {
  std::vector<std::uint64_t> out;
  for (std::uint32_t i = 0; i < rigs.count; ++i)
    if (std::find(out.begin(), out.end(), rigs.hashes[i]) == out.end())
      out.push_back(rigs.hashes[i]);
  return out;
}
} // namespace

void CheckPoseData() {
  auto *rtti = RED4ext::CRTTISystem::Get();
  Layout l;
  std::string missing;
  const auto cls = [&](const char *name) {
    auto *found = rtti->GetClass(name);
    if (!found)
      missing += std::format("{}{}", missing.empty() ? "" : ", ", name);
    return found;
  };
  const auto at = [&](RED4ext::CClass *type, const char *name) -> std::uint32_t {
    const auto *property = type ? type->GetProperty(name) : nullptr;
    if (!property) {
      missing += std::format("{}{}.{}", missing.empty() ? "" : ", ",
                             type ? type->GetName().ToString() : "?", name);
      return 0;
    }
    return property->valueOffset;
  };
  l.workspot = cls("workWorkspotResource");
  l.tree = cls("workWorkspotTree");
  auto *entry = cls("workWorkspotAnimsetEntry");
  auto *setup = cls("animAnimSetup");
  l.scene = cls("scnSceneResource");
  auto *actor = cls("scnPlayerActorDef");
  auto *id = cls("scnCinematicAnimSetSRRefId");
  auto *refs = cls("scnSRRefCollection");
  auto *setRef = cls("scnCinematicAnimSetSRRef");
  l.animSet = cls("animAnimSet");
  l.workspotTree = at(l.workspot, "workspotTree");
  l.finalAnimsets = at(l.tree, "finalAnimsets");
  l.entryRig = at(entry, "rig");
  l.entrySetup = at(entry, "animations");
  l.entryHandles = at(entry, "loadingHandles");
  l.setupCinematics = at(setup, "cinematics");
  l.setupGameplay = at(setup, "gameplay");
  l.playerActors = at(l.scene, "playerActors");
  l.refs = at(l.scene, "resouresReferences");
  l.bodySets = at(actor, "bodyCinematicAnimSets");
  l.id = at(id, "id");
  l.cinematicSets = at(refs, "cinematicAnimSets");
  l.setRef = at(setRef, "asyncAnimSet");
  l.animSetRig = at(l.animSet, "rig");
  l.entrySize = entry ? entry->GetSize() : 0;
  l.actorSize = actor ? actor->GetSize() : 0;
  l.idSize = id ? id->GetSize() : 0;
  l.setRefSize = setRef ? setRef->GetSize() : 0;
  if (!missing.empty() || !l.entrySize || !l.actorSize || !l.idSize || !l.setRefSize) {
    FeatureOff(feature::kPoseData,
               std::format("not in this game's RTTI: {}", missing.empty() ? "a size" : missing));
    return;
  }
  g_layout = l;
  g_ok = true;
  FeatureOn(feature::kPoseData);
  log::Info("poses: workspot tree +{:#x}, final anim sets +{:#x} (each {:#x}, rig +{:#x}, sets "
            "+{:#x}+{:#x}/+{:#x}, handles +{:#x}); scene player actors +{:#x} (each {:#x}, body "
            "sets +{:#x}), cinematic sets +{:#x}+{:#x}; anim set rig +{:#x}",
            l.workspotTree, l.finalAnimsets, l.entrySize, l.entryRig, l.entrySetup,
            l.setupCinematics, l.setupGameplay, l.entryHandles, l.playerActors, l.actorSize,
            l.bodySets, l.refs, l.cinematicSets, l.animSetRig);
}

std::optional<std::vector<std::uint64_t>> WorkspotRigs(const void *resource) {
  if (!g_ok || !resource || !IsA(resource, g_layout.workspot))
    return std::nullopt;
  Rigs rigs;
  if (!ReadWorkspot(static_cast<const std::uint8_t *>(resource), g_layout, rigs))
    return std::nullopt;
  return Unique(rigs);
}

std::optional<std::vector<std::uint64_t>> SceneBodySets(const void *resource) {
  if (!g_ok || !resource || !IsA(resource, g_layout.scene))
    return std::nullopt;
  Rigs sets;
  if (!ReadScene(static_cast<const std::uint8_t *>(resource), g_layout, sets))
    return std::nullopt;
  return Unique(sets);
}

std::optional<std::uint64_t> AnimSetRig(const void *resource) {
  std::uint64_t rig = 0;
  if (!g_ok || !resource || !IsA(resource, g_layout.animSet) ||
      !ReadPath(static_cast<const std::uint8_t *>(resource), g_layout.animSetRig, rig))
    return std::nullopt;
  return rig;
}

} // namespace tandem::plugin::engine
