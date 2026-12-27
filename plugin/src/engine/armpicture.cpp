// See armpicture.hpp. Offsets: RTTI's, read against the running game's first;
// where a texture keeps what is on the video card (+0x68) from 2.51's code
// (0x14061CD90).

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../file_work.hpp"
#include "../log.hpp"
#include "access.hpp"
#include "armpicture.hpp"
#include "lookkind.hpp"

#include "tandem/armpaint.hpp"
#include "tandem/session.hpp"

#include <RED4ext/Buffer.hpp>
#include <RED4ext/Containers/DynArray.hpp>
#include <RED4ext/RTTISystem.hpp>

#include <algorithm>
#include <atomic>
#include <cstring>
#include <format>
#include <map>
#include <memory>
#include <optional>
#include <vector>

namespace tandem::plugin::engine {
namespace {
// CBitmapTexture: its size, how it is compressed, whether it is sRGB, and the
// blob on this machine's video card (rendRenderTextureBlobPC): its sizes and
// its data, which is loaded again when asked for.
constexpr std::size_t kWidth = 0x48, kHeight = 0x4C, kSetup = 0x54, kCompression = 0x0,
                      kRawFormat = 0x4, kIsGamma = 0xE, kTextureResource = 0x88, kHeader = 0x30,
                      kMips = 0x20, kData = 0x78;
constexpr std::size_t kOnCard = 0x68; // the render thread's texture, once made
// The blob's header, for one of our own.
constexpr std::size_t kVersion = 0x0, kSizeInfo = 0x4, kTextureInfo = 0xC, kFlags = 0x40;
constexpr std::uint32_t kNotCompressed = 0, kTrueColor = 1; // TCM_None, TRF_TrueColor

struct Mip { // rendRenderTextureBlobMipMapInfo
  std::uint32_t rowPitch, slicePitch, offset, size;
};
struct SizeInfo { // rendRenderTextureBlobSizeInfo
  std::uint16_t width, height, depth;
};
struct TextureInfo { // rendRenderTextureBlobTextureInfo; type 0 is a plain one
  std::uint32_t type, dataSize, sliceSize, alignment;
  std::uint16_t slices;
  std::uint8_t mips;
};
// (As CheckArmPictures reads them in the running game.)
static_assert(__builtin_offsetof(TextureInfo, dataSize) == 0x4 &&
              __builtin_offsetof(TextureInfo, sliceSize) == 0x8 &&
              __builtin_offsetof(TextureInfo, alignment) == 0xC &&
              __builtin_offsetof(TextureInfo, slices) == 0x10 &&
              __builtin_offsetof(TextureInfo, mips) == 0x12);

RED4ext::CClass *g_bitmap = nullptr, *g_blob = nullptr;

template <class T> T &At(void *object, std::size_t offset) {
  return *reinterpret_cast<T *>(static_cast<std::uint8_t *>(object) + offset);
}

// One of the game's own pictures on its way.
struct Source {
  RED4ext::SharedPtr<RED4ext::DeferredDataBufferCopyToken> data;
  RED4ext::Handle<RED4ext::CResource> texture;
  blocks::Format format{};
  std::size_t width{}, height{}, offset{}, size{};
  bool gamma{}, asked{};
};
struct Making {
  Source base, mask;
  std::uint64_t sinceUs{};
  bool posted{};
  // The file thread's: the image and its size, then `done`.
  struct Image {
    armpaint::Sizes sizes; // none: it could not be made
    std::uint32_t mean{};  // of what was made
    std::size_t read{};    // bytes of the arm's own picture that are not nought
    std::atomic_bool done{false};
  };
  std::shared_ptr<Image> image = std::make_shared<Image>();
  RED4ext::Handle<RED4ext::CResource> made; // set: it is on the video card
  std::string failed;
};
std::map<PictureKey, Making> g_pictures;
// Let go while the file thread was at them: what the engine gave is let go on
// the game thread, once that is done.
std::vector<Making> g_leaving;
constexpr std::uint64_t kPatienceUs = 20'000'000;
std::optional<blocks::Format> FormatOf(std::uint32_t compression) {
  switch (compression) { // ETextureCompression
  case 1:
    return blocks::Format::Bc1; // DXTNoAlpha
  case 2:
  case 9:
    return blocks::Format::Bc3; // DXTAlpha, DXTAlphaLinear
  case 4:
  case 11:
    return blocks::Format::Bc5; // Normalmap, QualityRG
  case 10:
    return blocks::Format::Bc4; // QualityR
  case 12:
    return blocks::Format::Bc7; // QualityColor
  default:
    return std::nullopt;
  }
}

// False: `why` says so, or it still loads (`why` empty).
bool Ask(Source &source, std::uint64_t path, std::string &why) {
  if (source.asked)
    return true;
  source.texture = LoadedResource(path);
  auto *texture = source.texture.GetPtr();
  if (!texture)
    return false;
  if (texture->GetType() != g_bitmap) {
    why = "it is no picture";
    return false;
  }
  const auto format = FormatOf(At<std::uint8_t>(texture, kSetup + kCompression));
  auto *blob = At<RED4ext::Handle<RED4ext::ISerializable>>(texture, kTextureResource).GetPtr();
  if (!format || !blob) {
    why = !format ? std::format("its compression ({}) is not read",
                                At<std::uint8_t>(texture, kSetup + kCompression))
                  : "the engine keeps nothing of it";
    return false;
  }
  const auto &mips = At<RED4ext::DynArray<Mip>>(blob, kHeader + kMips);
  const std::size_t width = At<std::uint32_t>(texture, kWidth),
                    height = At<std::uint32_t>(texture, kHeight);
  if (mips.Size() == 0 || width == 0 || height == 0) {
    why = "it has no size";
    return false;
  }
  const auto level = armpaint::Level(width, height, mips.Size());
  const auto &mip = mips[static_cast<std::uint32_t>(level)];
  source.format = *format;
  source.width = std::max<std::size_t>(1, width >> level);
  source.height = std::max<std::size_t>(1, height >> level);
  source.offset = mip.offset;
  source.size = mip.size;
  source.gamma = At<bool>(texture, kSetup + kIsGamma);
  source.data = At<RED4ext::DeferredDataBuffer>(blob, kData).LoadCopyAsync();
  source.asked = true;
  return true;
}

bool Here(const Source &source) {
  return source.data && source.data->raw && source.data->raw->data != nullptr;
}

armpaint::Picture PictureIn(const Source &source) {
  const auto &raw = *source.data->raw;
  armpaint::Picture picture{source.format, source.width, source.height, source.gamma, {}};
  if (source.offset < raw.size && source.size <= raw.size - source.offset)
    picture.data = {static_cast<const std::uint8_t *>(raw.data) + source.offset, source.size};
  return picture;
}

// A texture like those of the game's files that are not compressed: its blob
// has every size, the data loaded already, and its PostLoad puts it on the
// video card. None: that did not happen.
RED4ext::Handle<RED4ext::CResource> Texture(const armpaint::Sizes &sizes) {
  auto *made = static_cast<RED4ext::CResource *>(g_bitmap->CreateInstance(true));
  if (!made)
    return {};
  RED4ext::Handle<RED4ext::CResource> texture(made);
  auto *blob = static_cast<RED4ext::ISerializable *>(g_blob->CreateInstance(true));
  if (!blob)
    return {};
  At<RED4ext::Handle<RED4ext::ISerializable>>(made, kTextureResource) =
      RED4ext::Handle<RED4ext::ISerializable>(blob);
  const auto &largest = sizes.levels.front();
  const auto bytes = static_cast<std::uint32_t>(sizes.rgba.size());
  At<std::uint32_t>(made, kWidth) = static_cast<std::uint32_t>(largest.width);
  At<std::uint32_t>(made, kHeight) = static_cast<std::uint32_t>(largest.height);
  At<std::uint32_t>(made, kSetup + kCompression) = kNotCompressed;
  At<std::uint32_t>(made, kSetup + kRawFormat) = kTrueColor;
  At<bool>(made, kSetup + kIsGamma) = true;
  At<std::uint32_t>(blob, kHeader + kVersion) = 2; // the sizes one after the other
  At<SizeInfo>(blob, kHeader + kSizeInfo) = {static_cast<std::uint16_t>(largest.width),
                                             static_cast<std::uint16_t>(largest.height), 1};
  auto &info = At<TextureInfo>(blob, kHeader + kTextureInfo);
  info.type = 0;
  info.dataSize = info.sliceSize = bytes;
  info.alignment = 8;
  info.slices = 1;
  info.mips = static_cast<std::uint8_t>(sizes.levels.size());
  At<std::uint32_t>(blob, kHeader + kFlags) = 1; // it may be used
  auto &mips = At<RED4ext::DynArray<Mip>>(blob, kHeader + kMips);
  mips.Reserve(static_cast<std::uint32_t>(sizes.levels.size()));
  for (const auto &level : sizes.levels) {
    const auto row = static_cast<std::uint32_t>(4 * level.width),
               size = static_cast<std::uint32_t>(row * level.height);
    mips.PushBack({row, size, static_cast<std::uint32_t>(level.offset), size});
  }
  auto raw = RED4ext::MakeShared<RED4ext::RawBuffer>();
  raw->Initialize(nullptr, bytes, 16);
  if (!raw->data)
    return {};
  std::memcpy(raw->data, sizes.rgba.data(), bytes);
  auto &data = At<RED4ext::DeferredDataBuffer>(blob, kData);
  data.raw = raw;
  data.state = RED4ext::DeferredDataBufferState::Loaded;
  RED4ext::PostLoadParams params{};
  made->PostLoad(params); // what a texture of its files goes through once read
  if (At<void *>(made, kOnCard) == nullptr)
    return {};
  return texture;
}

PictureStep Go(const PictureKey &key, Making &making) {
  if (!making.posted) {
    std::string why;
    const bool base = Ask(making.base, key.base, why);
    if (why.empty() && Ask(making.mask, key.mask, why) && base && Here(making.base) &&
        Here(making.mask)) {
      // (The data stays `making`'s until the job is done.)
      making.posted = filework::Post([image = making.image, base = PictureIn(making.base),
                                      mask = PictureIn(making.mask), colours = key.colours] {
        const auto painted =
            armpaint::Paint(base, mask, static_cast<std::uint32_t>(colours >> 24 & 0xFFFFFF),
                            static_cast<std::uint32_t>(colours & 0xFFFFFF));
        if (painted) {
          image->sizes = armpaint::SizesOf(*painted);
          image->mean = armpaint::Mean(painted->rgba);
          image->read = static_cast<std::size_t>(
              std::ranges::count_if(base.data, [](std::uint8_t byte) { return byte != 0; }));
        }
        image->done.store(true, std::memory_order_release);
      });
      if (!making.posted)
        why = "the plugin's file thread is not running";
    }
    if (!why.empty()) {
      making.failed = why;
      return PictureStep::Failed;
    }
    return PictureStep::Wait;
  }
  if (!making.image->done.load(std::memory_order_acquire))
    return PictureStep::Wait;
  making.base = {}, making.mask = {};
  if (making.image->sizes.levels.empty()) {
    making.failed = "one of its two pictures could not be read";
    return PictureStep::Failed;
  }
  making.made = Texture(making.image->sizes);
  if (!making.made) {
    making.failed = "the engine made no texture of it";
    return PictureStep::Failed;
  }
  const auto &largest = making.image->sizes.levels.front();
  log::Info("arm tint: a picture of {}x{} in {:06x} and {:06x}, {:.0f} ms after it was wanted "
            "(its mean {:06x}, {} bytes read, {} kept)",
            largest.width, largest.height, key.colours >> 24 & 0xFFFFFF, key.colours & 0xFFFFFF,
            static_cast<double>(net::NowUs() - making.sinceUs) / 1000.0, making.image->mean,
            making.image->read, g_pictures.size());
  making.image = {};
  return PictureStep::Ready;
}
} // namespace

bool CheckArmPictures() {
  constexpr auto feature = feature::kArmTint;
  bool ok = ClassSizeIs(feature, "CBitmapTexture", 0xC0);
  ok = PropertyAt(feature, "CBitmapTexture", "width", kWidth) && ok;
  ok = PropertyAt(feature, "CBitmapTexture", "height", kHeight) && ok;
  ok = PropertyAt(feature, "CBitmapTexture", "setup", kSetup) && ok;
  ok = PropertyAt(feature, "CBitmapTexture", "renderTextureResource", kTextureResource) && ok;
  ok = PropertyAt(feature, "STextureGroupSetup", "compression", kCompression) && ok;
  ok = PropertyAt(feature, "STextureGroupSetup", "rawFormat", kRawFormat) && ok;
  ok = PropertyAt(feature, "STextureGroupSetup", "isGamma", kIsGamma) && ok;
  ok = ClassSizeIs(feature, "rendRenderTextureBlobPC", 0xD0) && ok;
  ok = PropertyAt(feature, "rendIRenderTextureBlob", "header", kHeader) && ok;
  ok = PropertyAt(feature, "rendIRenderTextureBlob", "textureData", kData) && ok;
  ok = PropertyAt(feature, "rendRenderTextureBlobHeader", "version", kVersion) && ok;
  ok = PropertyAt(feature, "rendRenderTextureBlobHeader", "sizeInfo", kSizeInfo) && ok;
  ok = PropertyAt(feature, "rendRenderTextureBlobHeader", "textureInfo", kTextureInfo) && ok;
  ok = PropertyAt(feature, "rendRenderTextureBlobHeader", "mipMapInfo", kMips) && ok;
  ok = PropertyAt(feature, "rendRenderTextureBlobHeader", "flags", kFlags) && ok;
  ok = PropertyAt(feature, "rendRenderTextureBlobTextureInfo", "textureDataSize", 0x4) && ok;
  ok = PropertyAt(feature, "rendRenderTextureBlobTextureInfo", "sliceSize", 0x8) && ok;
  ok = PropertyAt(feature, "rendRenderTextureBlobTextureInfo", "dataAlignment", 0xC) && ok;
  ok = PropertyAt(feature, "rendRenderTextureBlobTextureInfo", "sliceCount", 0x10) && ok;
  ok = PropertyAt(feature, "rendRenderTextureBlobTextureInfo", "mipCount", 0x12) && ok;
  auto *rtti = RED4ext::CRTTISystem::Get();
  g_bitmap = rtti->GetClass("CBitmapTexture");
  g_blob = rtti->GetClass("rendRenderTextureBlobPC");
  return ok && g_bitmap && g_blob;
}

PictureStep PictureOf(const PictureKey &key, RED4ext::Handle<RED4ext::CResource> &texture,
                      std::string &why) {
  auto &making = g_pictures[key];
  if (making.sinceUs == 0)
    making.sinceUs = net::NowUs();
  if (making.made) {
    texture = making.made;
    return PictureStep::Ready;
  }
  auto step = making.failed.empty() ? Go(key, making) : PictureStep::Failed;
  if (step == PictureStep::Wait && net::NowUs() - making.sinceUs > kPatienceUs) {
    making.failed = !making.posted ? "its two pictures were still loading after 20 s"
                                   : "it was not put together in 20 s";
    step = PictureStep::Failed;
  }
  if (step == PictureStep::Ready)
    texture = making.made;
  why = making.failed;
  return step;
}

void ForgetPictures(std::uint64_t colours) {
  std::erase_if(g_leaving, [](const Making &making) {
    return making.image->done.load(std::memory_order_acquire);
  });
  std::erase_if(g_pictures, [colours](auto &picture) {
    auto &[key, making] = picture;
    if (colours != 0 && key.colours != colours)
      return false;
    if (making.posted && making.image && !making.image->done.load(std::memory_order_acquire))
      g_leaving.push_back(std::move(making));
    return true;
  });
}

std::size_t PicturesKept() { return g_pictures.size(); }

std::set<std::uint64_t> PairsOfPictures() {
  std::set<std::uint64_t> pairs;
  for (const auto &[key, making] : g_pictures)
    pairs.insert(key.colours);
  return pairs;
}
} // namespace tandem::plugin::engine
