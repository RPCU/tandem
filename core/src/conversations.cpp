#include "tandem/conversations.hpp"

#include <algorithm>

namespace tandem::conversations {
namespace {
#include "conversations.inc"
} // namespace

std::span<const Scene> Scenes() { return kScenes; }

const Scene *Find(std::uint64_t path) {
  const auto *it = std::ranges::find(kScenes, path, &Scene::path);
  return it == std::end(kScenes) ? nullptr : it;
}

Kind KindOf(std::uint64_t path) {
  const auto *scene = Find(path);
  return scene ? scene->kind : Kind::Quest;
}

std::span<const Option> ClosedOptions(std::uint64_t path) {
  const auto *scene = Find(path);
  return scene && scene->kind == Kind::Mixed ? scene->closed : std::span<const Option>{};
}

std::uint64_t VendorOf(std::uint64_t path) {
  const auto *scene = Find(path);
  return scene ? scene->vendor : 0;
}

bool TellRefusedShop(std::uint64_t near, bool refused, std::uint64_t &told) {
  if (near == 0) {
    told = 0;
    return false;
  }
  if (!refused || near == told)
    return false;
  told = near;
  return true;
}

bool MayRun(Kind kind, bool closedHere) {
  switch (kind) {
  case Kind::Repeatable:
    return true;
  case Kind::Mixed:
    return closedHere;
  case Kind::Quest:
    break;
  }
  return false;
}

std::uint32_t OfferedChoices(std::uint32_t options, bool frozen, bool storyScene,
                             std::uint64_t path, std::uint32_t node) {
  if (!frozen)
    return options;
  if (storyScene)
    return 0;
  for (const auto &option : ClosedOptions(path))
    if (option.node == node && option.index < 32)
      options &= ~(std::uint32_t{1} << option.index);
  return options;
}

std::string_view Name(Kind kind) {
  switch (kind) {
  case Kind::Repeatable:
    return "repeatable";
  case Kind::Mixed:
    return "mixed";
  case Kind::Quest:
    break;
  }
  return "a quest's";
}
} // namespace tandem::conversations
