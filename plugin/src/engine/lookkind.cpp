// See lookkind.hpp.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../log.hpp"
#include "access.hpp"
#include "lookkind.hpp"

#include "tandem/session.hpp"

#include <RED4ext/RTTISystem.hpp>
#include <RED4ext/ResourceLoader.hpp>
#include <RED4ext/ResourcePath.hpp>
#include <RED4ext/Scripting/Natives/CResource.hpp>

#include <map>
#include <optional>

namespace tandem::plugin::engine {
namespace {
// As conversations.cpp and lipsync.cpp: the loader's request by path.
constexpr std::uint32_t kLoad = 2365013187;           // ResourceLoader_IssueLoadingRequest
constexpr std::uint32_t kLoaderInstance = 2017202228; // the SDK's ResourceLoader::Get
using Token = RED4ext::SharedPtr<RED4ext::ResourceToken<>>;
using LoadFn = std::uintptr_t (*)(RED4ext::ResourceLoader *, Token &,
                                  const RED4ext::ResourceRequest &);

struct Loading {
  Token token;
  std::uint64_t sinceUs{};
  std::optional<puppets::Piece> known;
};
// Every piece asked about; past kMostPieces the known ones are forgotten.
constexpr std::size_t kMostPieces = 1024;
std::map<std::uint64_t, Loading> g_pieces;
LoadFn g_load = nullptr;
RED4ext::CClass *g_appearance = nullptr;

Token Ask(std::uint64_t resource) {
  Token token;
  auto *loader = RED4ext::ResourceLoader::Get();
  if (!loader)
    return token;
  RED4ext::ResourceRequest request;
  request.path = RED4ext::ResourcePath(resource);
  g_load(loader, token, request);
  return token;
}

bool IsAppearance(const Token &token) {
  auto *resource = token->resource.GetPtr();
  auto *type = resource ? resource->GetType() : nullptr;
  return type && type->IsA(g_appearance);
}
} // namespace

bool CheckLookPieces() {
  constexpr auto feature = feature::kLooks;
  g_load = Find<LoadFn>(feature, "the resource loader's load request", kLoad);
  const bool loader = FindAddress(feature, "the resource loader (SDK)", kLoaderInstance) != 0;
  auto *rtti = RED4ext::CRTTISystem::Get();
  g_appearance = rtti ? rtti->GetClass("appearanceAppearanceResource") : nullptr;
  if (!g_appearance)
    FeatureOff(feature, "no class appearanceAppearanceResource");
  return g_load && loader && g_appearance;
}

puppets::Piece PieceOf(std::uint64_t resource) {
  if (!g_load || !g_appearance)
    return puppets::Piece::LeaveOff;
  auto it = g_pieces.find(resource);
  if (it == g_pieces.end()) {
    if (g_pieces.size() >= kMostPieces)
      std::erase_if(g_pieces, [](const auto &piece) { return piece.second.known.has_value(); });
    it = g_pieces.emplace(resource, Loading{Ask(resource), net::NowUs(), {}}).first;
  }
  auto &piece = it->second;
  if (piece.known)
    return *piece.known;
  const bool loaded = piece.token && piece.token->IsLoaded();
  const bool failed = !piece.token || piece.token->IsFailed();
  const auto waited = static_cast<float>(net::NowUs() - piece.sinceUs) / 1e6f;
  const auto step = puppets::PieceStep(loaded, failed, loaded && IsAppearance(piece.token), waited);
  if (step == puppets::Piece::Wait)
    return step;
  piece.known = step;
  if (step == puppets::Piece::LeaveOff) {
    piece.token = {};
    log::Warn("look: the piece {:016x} is left off: {}", resource,
              loaded ? "it is no appearance" : "it was still loading after 20 s");
  }
  return step;
}

bool LeftOff(std::uint64_t resource) {
  const auto it = g_pieces.find(resource);
  return it != g_pieces.end() && it->second.known == puppets::Piece::LeaveOff;
}

void ReleasePiece(std::uint64_t resource) {
  const auto it = g_pieces.find(resource);
  if (it != g_pieces.end() && it->second.known)
    it->second.token = {};
}

RED4ext::Handle<RED4ext::CResource> LoadedResource(std::uint64_t path) {
  if (!g_load)
    return {};
  const auto token = Ask(path);
  return token && token->IsLoaded() ? token->resource : RED4ext::Handle<RED4ext::CResource>();
}
} // namespace tandem::plugin::engine
