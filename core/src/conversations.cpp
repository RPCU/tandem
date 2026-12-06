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
