// See armpicture.hpp. Offsets: RTTI's, read against the running game's first;
// the generator's from 2.51's code (0x1434611B0, 0x143461240, 0x1434613D0).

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
                      kIsGamma = 0xE, kTextureResource = 0x88, kHeader = 0x30, kMips = 0x20,
                      kData = 0x78;
// DynamicTexture; its generator: the engine's texture (+0x38), the size it was
// started with (+0x58, +0x5C), and "here is an image" (its vtable's +0x110).
constexpr std::size_t kMadeWidth = 0x40, kMadeHeight = 0x44, kMadeFormat = 0x58,
                      kMadeGenerator = 0x88;
constexpr std::uint8_t kRgba8Gamma = 6; // DynamicTextureDataFormat.RGBA_Uint8_SRGB
constexpr std::size_t kGeneratorTexture = 0x38, kGeneratorWidth = 0x58, kGeneratorHeight = 0x5C,
                      kGiveImageSlot = 0x110;
constexpr std::uint32_t kGiveImage = 3750239561;
using GiveImage = bool (*)(void *generator, const RED4ext::DynArray<std::uint8_t> &image);

struct Mip { // rendRenderTextureBlobMipMapInfo
  std::uint32_t rowPitch, slicePitch, offset, size;
};

RED4ext::CClass *g_bitmap = nullptr, *g_dynamic = nullptr, *g_generator = nullptr;
std::uintptr_t g_giveImage = 0;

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
    std::vector<std::uint8_t> png;
    std::size_t width{}, height{};
    std::uint32_t mean{}; // of what was made
    std::size_t read{};   // bytes of the arm's own picture that are not nought
    std::atomic_bool done{false};
  };
  std::shared_ptr<Image> image = std::make_shared<Image>();
  RED4ext::Handle<RED4ext::CResource> made; // the DynamicTexture
  std::uint64_t madeUs{}, givenUs{};
  int given{};
  bool ready{};
  std::string failed;
};
std::map<PictureKey, Making> g_pictures;
// Let go while the file thread was at them: what the engine gave is let go on
// the game thread, once that is done.
std::vector<Making> g_leaving;
constexpr std::uint64_t kPatienceUs = 20'000'000;
// The engine takes an image at any time and uploads it the next frame, also
// when the texture is not on the video card yet: then it is lost, and the
// plates are black (arms-colours 14:54, 2026-12-27, given in the same tick). So
// it is given a moment later, and once more.
constexpr std::uint64_t kSettleUs = 150'000;
constexpr int kTimesGiven = 2;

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

RED4ext::Handle<RED4ext::CResource> Texture(std::size_t width, std::size_t height) {
  auto *made = static_cast<RED4ext::CResource *>(g_dynamic->CreateInstance(true));
  auto *generator = static_cast<RED4ext::ISerializable *>(g_generator->CreateInstance(true));
  if (!made || !generator)
    return {};
  RED4ext::Handle<RED4ext::CResource> texture(made);
  At<std::uint32_t>(made, kMadeWidth) = static_cast<std::uint32_t>(width);
  At<std::uint32_t>(made, kMadeHeight) = static_cast<std::uint32_t>(height);
  At<std::uint8_t>(made, kMadeFormat) = kRgba8Gamma;
  At<RED4ext::Handle<RED4ext::ISerializable>>(made, kMadeGenerator) =
      RED4ext::Handle<RED4ext::ISerializable>(generator);
  RED4ext::PostLoadParams params{};
  made->PostLoad(params); // what a texture of its files goes through once read
  return texture;
}

// The image given to the texture's generator, once the engine has started it.
PictureStep Give(Making &making) {
  auto *generator =
      At<RED4ext::Handle<RED4ext::ISerializable>>(making.made.GetPtr(), kMadeGenerator).GetPtr();
  if (!generator)
    return PictureStep::Failed;
  if (At<void *>(generator, kGeneratorTexture) == nullptr ||
      At<std::uint32_t>(generator, kGeneratorWidth) != making.image->width ||
      At<std::uint32_t>(generator, kGeneratorHeight) != making.image->height)
    return PictureStep::Wait;
  const auto slot = *reinterpret_cast<std::uintptr_t *>(
      *reinterpret_cast<std::uintptr_t *>(generator) + kGiveImageSlot);
  if (slot != g_giveImage)
    return PictureStep::Failed;
  RED4ext::DynArray<std::uint8_t> bytes;
  bytes.Reserve(static_cast<std::uint32_t>(making.image->png.size()));
  bytes.Assign(making.image->png.begin(), making.image->png.end());
  return reinterpret_cast<GiveImage>(slot)(generator, bytes) ? PictureStep::Ready
                                                             : PictureStep::Failed;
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
          image->png = armpaint::Png(*painted);
          image->mean = armpaint::Mean(painted->rgba);
          image->read = static_cast<std::size_t>(
              std::ranges::count_if(base.data, [](std::uint8_t byte) { return byte != 0; }));
          image->width = painted->width;
          image->height = painted->height;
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
  if (!making.made) {
    making.base = {}, making.mask = {};
    if (making.image->png.empty()) {
      making.failed = "one of its two pictures could not be read";
      return PictureStep::Failed;
    }
    making.made = Texture(making.image->width, making.image->height);
    if (!making.made) {
      making.failed = "the engine made no texture";
      return PictureStep::Failed;
    }
    making.madeUs = net::NowUs();
  }
  const auto now = net::NowUs();
  if (now - std::max(making.madeUs, making.givenUs) < kSettleUs)
    return PictureStep::Wait;
  auto step = making.given < kTimesGiven ? Give(making) : PictureStep::Ready;
  if (step == PictureStep::Ready && making.given < kTimesGiven) {
    ++making.given;
    making.givenUs = now;
    step = PictureStep::Wait;
  }
  if (step == PictureStep::Ready) {
    making.ready = true;
    log::Info("arm tint: a picture of {}x{} in {:06x} and {:06x}, {:.0f} ms after it was wanted "
              "(its mean {:06x}, {} bytes read, {} kept)",
              making.image->width, making.image->height, key.colours >> 24 & 0xFFFFFF,
              key.colours & 0xFFFFFF, static_cast<double>(net::NowUs() - making.sinceUs) / 1000.0,
              making.image->mean, making.image->read, g_pictures.size());
    making.image = {};
  } else if (step == PictureStep::Failed) {
    making.failed = "the engine did not take the image";
  }
  return step;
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
  ok = PropertyAt(feature, "STextureGroupSetup", "isGamma", kIsGamma) && ok;
  ok = PropertyAt(feature, "rendIRenderTextureBlob", "header", kHeader) && ok;
  ok = PropertyAt(feature, "rendIRenderTextureBlob", "textureData", kData) && ok;
  ok = PropertyAt(feature, "rendRenderTextureBlobHeader", "mipMapInfo", kMips) && ok;
  ok = ClassSizeIs(feature, "DynamicTexture", 0xA8) && ok;
  ok = PropertyAt(feature, "DynamicTexture", "width", kMadeWidth) && ok;
  ok = PropertyAt(feature, "DynamicTexture", "height", kMadeHeight) && ok;
  ok = PropertyAt(feature, "DynamicTexture", "dataFormat", kMadeFormat) && ok;
  ok = PropertyAt(feature, "DynamicTexture", "generator", kMadeGenerator) && ok;
  ok = ClassSizeIs(feature, "ImageTextureGenerator", 0x60) && ok;
  g_giveImage = FindAddress(feature, "a texture given an image", kGiveImage);
  auto *rtti = RED4ext::CRTTISystem::Get();
  g_bitmap = rtti->GetClass("CBitmapTexture");
  g_dynamic = rtti->GetClass("DynamicTexture");
  g_generator = rtti->GetClass("ImageTextureGenerator");
  return ok && g_giveImage && g_bitmap && g_dynamic && g_generator;
}

PictureStep PictureOf(const PictureKey &key, RED4ext::Handle<RED4ext::CResource> &texture,
                      std::string &why) {
  auto &making = g_pictures[key];
  if (making.sinceUs == 0)
    making.sinceUs = net::NowUs();
  if (making.ready) {
    texture = making.made;
    return PictureStep::Ready;
  }
  auto step = making.failed.empty() ? Go(key, making) : PictureStep::Failed;
  if (step == PictureStep::Wait && net::NowUs() - making.sinceUs > kPatienceUs) {
    making.failed = !making.posted ? "its two pictures were still loading after 20 s"
                    : making.made  ? "the engine had not started its texture after 20 s"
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
} // namespace tandem::plugin::engine
