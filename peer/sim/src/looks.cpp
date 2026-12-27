#include "tandem/sim/looks.hpp"

#include "tandem/puppet_rules.hpp"
#include "tandem/records.hpp"
#include "tandem/sim/names.hpp"

#include <algorithm>
#include <charconv>
#include <cstdlib>
#include <exception>
#include <format>
#include <fstream>
#include <random>
#include <string_view>

namespace tandem::sim {
namespace {
// The clothes a mock V wears, a slot a line; the second its jacket or coat.
const std::vector<std::vector<std::string_view>> &Pieces() {
  static const std::vector<std::vector<std::string_view>> s_pieces = {
      {"Items.FormalShirt_01_rich_06", "Items.FormalShirt_02_basic_03",
       "Items.LooseShirt_01_rich_02", "Items.Fixer_01_Set_TShirt"},
      {"Items.Jacket_19_basic_04", "Items.Jacket_20_basic_01", "Items.Jacket_01_rich_01",
       "Items.Jacket_17_rich_06", "Items.Coat_01_basic_03", "Items.Coat_04_rich_02",
       "Items.FormalJacket_02_basic_02", "Items.FormalJacket_04_basic_02"},
      {"Items.Pants_02_basic_01", "Items.Pants_04_basic_01", "Items.Pants_08_rich_01",
       "Items.FormalPants_02_rich_01", "Items.FormalPants_03_rich_02",
       "Items.FormalSkirt_01_rich_01", "Items.FormalSkirt_02_rich_03"},
      {"Items.Boots_03_basic_02", "Items.Boots_07_basic_01", "Items.Boots_09_rich_01",
       "Items.CasualShoes_01_basic_01", "Items.CasualShoes_02_basic_01",
       "Items.CasualShoes_05_basic_03", "Items.FormalShoes_01_rich_02",
       "Items.FormalShoes_03_rich_01"},
      // Head and face: sometimes nothing.
      {"", "", "Items.Cap_02_basic_01", "Items.Cap_03_rich_02", "Items.Hat_02_rich_02",
       "Items.Hat_03_basic_02"},
      {"", "", "Items.Glasses_01_basic_03", "Items.Glasses_03_basic_06"},
  };
  return s_pieces;
}
constexpr std::size_t kJacket = 1;

constexpr LookPart kWoman[] = {
    {"base\\characters\\head\\player_base_heads\\appearances\\head\\ht_000__basehead.app",
     "female_ht_000__basehead"},
    {"base\\characters\\head\\player_base_heads\\appearances\\head\\h0_000__basehead_d05.app",
     "h0_000_pwa__basehead__05_bl_espresso"},
    {"ep1\\characters\\head\\player_base_heads\\appearances\\head\\face_rig\\h0_000__basehead_face_"
     "rig_ep1.app",
     "h0_000_pwa__basehead__face_rig"},
    {"archive_xl\\characters\\head\\player_base_heads\\appearances\\head\\hel_000_pwa__basehead."
     "app",
     "female__05_brown_liquorice"},
    {"archive_xl\\characters\\head\\player_base_heads\\appearances\\head\\he_000_pwa__basehead.app",
     "he_000_pwa__basehead__09_blood_gradient_yellow"},
    {"archive_xl\\characters\\head\\player_base_heads\\appearances\\head\\eyebrows\\heb_000_pwa__"
     "basehead_02.app",
     "female__05_brown_liquorice"},
    {"base\\characters\\head\\player_base_heads\\appearances\\head\\hx_000__cyberware.app",
     "hx_000_pwa__cyberware_07__05_bl_espresso"},
    {"base\\characters\\head\\player_base_heads\\appearances\\head\\makeup_eyes\\hx_000__basehead_"
     "makeup_eyes_01.app",
     "hx_000_pwa__basehead_makeup_eyes__02_blue"},
    {"base\\characters\\head\\player_base_heads\\appearances\\head\\piercings\\i0_000__earring_11."
     "app",
     "i0_000_pwa__earring__01_silver"},
    {"base\\characters\\head\\player_base_heads\\appearances\\hairs\\hh_026_pwa__hairs_083_bulb_01."
     "app",
     "17_blue_steel"},
    {"base\\characters\\common\\player_base_bodies\\appearances\\t0_000_base__full.app",
     "t0_000_pwa_base__05_bl_espresso"},
    {"base\\characters\\common\\player_base_bodies\\appearances\\l0_000_base__full.app",
     "l0_000_pwa_base__05_bl_espresso"},
    {"base\\characters\\common\\player_base_bodies\\appearances\\l0_000_base__cs_flat.app",
     "l0_000_pwa_base__05_bl_espresso"},
    {"base\\characters\\common\\player_base_bodies\\appearances\\a0_000_base__full.app",
     "a0_000_pwa_base__05_bl_espresso"},
    {"base\\characters\\common\\player_base_bodies\\appearances\\a0_000_base__nails.app",
     "a0_000_pwa_base__nails_02_fire__multilayer"},
    {"base\\characters\\common\\player_base_bodies\\appearances\\arms\\a0_000_holstered_data.app",
     "holstered_arms_data_female"},
};
constexpr LookPart kMan[] = {
    {"base\\characters\\head\\player_base_heads\\appearances\\head\\ht_000__basehead.app",
     "male_ht_000__basehead"},
    {"base\\characters\\head\\player_base_heads\\appearances\\head\\h0_000__basehead_d04.app",
     "h0_000_pma__basehead__01_ca_pale_00_warm_ivory"},
    {"ep1\\characters\\head\\player_base_heads\\appearances\\head\\face_rig\\h0_000__basehead_face_"
     "rig_ep1.app",
     "h0_000_pma__basehead__face_rig"},
    {"archive_xl\\characters\\head\\player_base_heads\\appearances\\head\\hel_000_pma__basehead."
     "app",
     "male__05_brown_liquorice"},
    {"archive_xl\\characters\\head\\player_base_heads\\appearances\\head\\he_000_pma__basehead.app",
     "he_000_pma__basehead__09_blood_gradient_yellow"},
    {"archive_xl\\characters\\head\\player_base_heads\\appearances\\head\\eyebrows\\heb_000_pma__"
     "basehead_07.app",
     "male__05_brown_liquorice"},
    {"base\\characters\\head\\player_base_heads\\appearances\\head\\hx_000__cyberware.app",
     "hx_000_pma__cyberware_07__01_ca_pale_00_warm_ivory"},
    {"base\\characters\\head\\player_base_heads\\appearances\\hairs\\hh_010_pma__hairs_037.app",
     "05_brown_liquorice"},
    {"base\\characters\\common\\player_base_bodies\\appearances\\t0_000_base__full.app",
     "t0_000_pma_base__01_ca_pale_00_warm_ivory"},
    {"base\\characters\\common\\player_base_bodies\\appearances\\a0_000_base__full.app",
     "a0_000_pma_base__01_ca_pale_00_warm_ivory"},
    {"base\\characters\\common\\player_base_bodies\\appearances\\a0_000_base__nails.app",
     "a0_000_pma_base__nails_beige"},
    {"base\\characters\\common\\player_base_bodies\\appearances\\arms\\personal_link\\a0_000_"
     "holstered_personal_link.app",
     "male_a0_000_personal_link"},
    {"base\\characters\\common\\player_base_bodies\\appearances\\arms\\a0_000_holstered_data.app",
     "holstered_arms_data_male"},
};

// FNV-1a 64, the game's hash of a name and (of names already in its lower
// case and backslashes, as above) of a resource path.
std::uint64_t Hash(std::string_view text) {
  std::uint64_t hash = 0xCBF29CE484222325;
  for (const unsigned char c : text)
    hash = (hash ^ c) * 0x100000001B3;
  return hash;
}
} // namespace

std::filesystem::path LookKeysDir(const std::string &option) {
  if (!option.empty() && option != "creator")
    return option;
  if (const char *cache = std::getenv("XDG_CACHE_HOME"); cache && *cache)
    return std::filesystem::path(cache) / "tandem" / "looks";
  if (const char *home = std::getenv("HOME"); home && *home)
    return std::filesystem::path(home) / ".cache" / "tandem" / "looks";
  return "looks";
}

std::filesystem::path LookKeysFile(const std::filesystem::path &dir, proto::Body body) {
  return dir / (body == proto::Body::Male ? "male.keys" : "female.keys");
}

std::vector<proto::AppearanceKey> LoadLookKeys(const std::filesystem::path &file) {
  std::vector<proto::AppearanceKey> keys;
  std::ifstream in(file);
  for (std::string resource, definition; in >> resource >> definition;) {
    try {
      keys.push_back({std::stoull(resource, nullptr, 16), std::stoull(definition, nullptr, 16)});
    } catch (const std::exception &) {
      return {};
    }
  }
  if (keys.size() > proto::kMaxAppearanceKeys)
    keys.resize(proto::kMaxAppearanceKeys);
  return keys;
}

std::span<const LookPart> StockLook(proto::Body body) {
  if (body == proto::Body::Male)
    return kMan;
  return kWoman;
}

proto::AppearanceKey KeyOf(const LookPart &part) {
  return {Hash(part.resource), Hash(part.appearance)};
}

std::vector<proto::AppearanceKey> LookKeysOf(const std::string &option, proto::Body body) {
  const bool creator = option == "creator";
  std::vector<proto::AppearanceKey> keys;
  if (!creator)
    keys = LoadLookKeys(LookKeysFile(LookKeysDir(option), body));
  if (keys.empty() && (creator || option.empty()))
    for (const auto &part : StockLook(body))
      keys.push_back(KeyOf(part));
  return keys;
}

std::optional<proto::Body> SavedBody(const std::filesystem::path &dir) {
  for (const auto body : {proto::Body::Male, proto::Body::Female})
    if (!LoadLookKeys(LookKeysFile(dir, body)).empty())
      return body;
  return std::nullopt;
}

proto::Appearance RandomLook(proto::Body body, unsigned seed,
                             std::vector<proto::AppearanceKey> keys,
                             const std::vector<std::pair<std::string, proto::RecordHint>> &extra,
                             std::string *picked) {
  std::mt19937 random(seed);
  proto::Appearance look{.body = body, .look = std::move(keys)};
  std::string names;
  for (const auto &slot : Pieces()) {
    const auto name = slot[random() % slot.size()];
    if (name.empty())
      continue;
    look.items.push_back(TweakDBID(name));
    look.hints.push_back({});
    names += std::format(" {}", name.substr(6));
  }
  for (const auto &[name, hint] : extra) {
    look.items.push_back(TweakDBID(name));
    look.hints.push_back(hint);
    names += std::format(" {} (a mod's)", name);
  }
  if (picked)
    *picked = std::move(names);
  return look;
}

std::optional<std::vector<proto::ShapePart>> ShapeOf(proto::Body body, std::string_view spec,
                                                     std::string &error) {
  const bool male = body == proto::Body::Male;
  if (spec == "creator")
    spec = male ? "eyes=1,nose=6,mouth=13,jaw=11"
                : "eyes=14,nose=16,mouth=6,jaw=16,ear=11,breast=2,nails=1";
  constexpr std::string_view kFace[] = {"eyes", "nose", "mouth", "jaw", "ear"};
  std::vector<proto::ShapePart> shape;
  while (!spec.empty()) {
    const auto comma = spec.find(',');
    const auto part = spec.substr(0, comma);
    spec = comma == std::string_view::npos ? std::string_view{} : spec.substr(comma + 1);
    const auto equals = part.find('=');
    const auto region = part.substr(0, equals);
    int at = -1;
    if (equals != std::string_view::npos)
      std::from_chars(part.data() + equals + 1, part.data() + part.size(), at);
    const auto face = std::ranges::find(kFace, region);
    if (face != std::end(kFace) && at >= 0 && at <= (male ? 20 : 21)) {
      // The head's targets: h, the position, the region's own digit.
      if (at > 0)
        shape.push_back(
            {Hash(region), Hash(std::format("h{:02}{}", at, face - std::begin(kFace) + 1))});
    } else if (region == "breast" && !male && at >= 0 && at <= 2) {
      if (at != 1)
        shape.push_back({Hash(region), Hash(at == 0 ? "t0_000_wa_base__full_breast_small"
                                                    : "t0_000_wa_base__full_breast_big")});
    } else if (region == "nails" && (at == 0 || at == 1)) {
      for (const char side : {'l', 'r'})
        if (at == 1)
          shape.push_back({Hash(std::format("nails_{}", side)),
                           Hash(male ? std::format("a0_000_pma_base__nails_{}_001", side)
                                     : std::format("a0_000_pwa_base__nails_{}", side))});
    } else {
      error = std::format("shape: no '{}' of a {} V", part, male ? "male" : "female");
      return std::nullopt;
    }
  }
  return shape;
}

std::size_t Reskin(std::vector<proto::AppearanceKey> &keys, std::string_view skin) {
  constexpr std::string_view kSkins[] = {"01_ca_pale",           "01_ca_pale_00_warm_ivory",
                                         "02_ca_limestone",      "02_ca_limestone_00_beige",
                                         "03_ca_senna",          "03_ca_senna_00_amber",
                                         "03_ca_senna_01_honey", "03_ca_senna_02_band",
                                         "04_ca_almond",         "04_ca_almond_00_umber",
                                         "05_bl_espresso",       "06_bl_dark"};
  if (std::ranges::find(kSkins, skin) == std::end(kSkins))
    return 0;
  std::size_t changed = 0;
  for (const std::string part :
       {"h0_000_pma__basehead__", "h0_000_pwa__basehead__", "t0_000_pma_base__",
        "t0_000_pwa_base__", "a0_000_pma_base__", "a0_000_pwa_base__"})
    for (auto &key : keys)
      for (const auto worn : kSkins)
        if (key.definition == Hash(part + std::string(worn))) {
          key.definition = Hash(part + std::string(skin));
          ++changed;
          break;
        }
  return changed;
}

std::uint8_t ArmsOf(std::string_view name) {
  constexpr std::string_view kNames[] = {"mantis", "gorilla", "monowire", "launcher"};
  const auto at = std::ranges::find(kNames, name);
  return at == std::end(kNames) ? 0 : static_cast<std::uint8_t>(at - std::begin(kNames) + 1);
}

std::vector<proto::AppearanceKey> BrandArms(const proto::Appearance &look) {
  const bool male = look.body == proto::Body::Male;
  auto keys =
      puppets::DrawnArmsKeys(look.look, male, static_cast<puppets::DrawnArms>(look.drawnArms));
  if (keys.empty())
    return keys;
  const auto app = [](std::string_view name) {
    return Hash("base\\characters\\common\\player_base_bodies\\appearances\\arms\\" +
                std::string(name));
  };
  constexpr std::string_view kBrands[] = {
      "mantisblade\\pimp_chrome\\arasaka\\a0_000_unholstered_mantisblade_arasaka__cyberware_01.app",
      "strong_arms\\pimp_chrome\\mox\\a0_000_unholstered_strong_arms_mox__cyberware_01.app",
      "monowire_whip\\pimp_chrome\\arasaka\\a0_000_unholstered_monowire_arasaka_whip.app",
      "launcher\\pimp_chrome\\darra\\a0_000_unholstered_launcher_darra__cyberware_01.app"};
  const auto brand = app(kBrands[look.drawnArms - 1]);
  if (look.drawnArms == static_cast<std::uint8_t>(puppets::DrawnArms::Nanowire))
    keys[0].resource = brand; // one part, by skin
  else
    keys[1] = {brand, Hash(male ? "male" : "female")};
  return keys;
}

proto::Appearance StyledFists(proto::Appearance look) {
  const std::string bodies = "base\\characters\\common\\player_base_bodies\\appearances\\";
  for (auto &key : look.look)
    if (key.resource == Hash(bodies + "a0_000_base__full.app"))
      key = {Hash(bodies + "arms\\strong_arms\\pimp_chrome\\mox\\tpp\\"
                           "a0_000_holstered_strong_arms_mox__cyberware_01_tpp.app"),
             Hash(look.body == proto::Body::Male ? "male" : "female")};
  return look;
}

proto::Appearance OtherClothes(proto::Appearance look, bool whole) {
  for (auto &item : look.items)
    for (std::size_t s = 0; s < Pieces().size(); ++s) {
      const auto &slot = Pieces()[s];
      const auto at = std::ranges::find_if(
          slot, [&](auto name) { return !name.empty() && TweakDBID(name) == item; });
      if (at == slot.end())
        continue;
      if (whole || s == kJacket) {
        auto next = at;
        do
          next = std::next(next) == slot.end() ? slot.begin() : std::next(next);
        while (next->empty());
        item = TweakDBID(*next);
      }
      break;
    }
  return look;
}

proto::Appearance Barefoot(proto::Appearance look) {
  constexpr std::size_t kShoes = 3;
  for (std::size_t i = look.items.size(); i-- > 0;)
    if (std::ranges::any_of(Pieces()[kShoes], [&](auto name) {
          return !name.empty() && TweakDBID(name) == look.items[i];
        })) {
      look.items.erase(look.items.begin() + static_cast<long>(i));
      if (i < look.hints.size())
        look.hints.erase(look.hints.begin() + static_cast<long>(i));
    }
  return look;
}

std::string ClothesNames(const proto::Appearance &look) {
  std::vector<std::string> names;
  for (const auto item : look.items) {
    const auto name = records::NameOf(item);
    names.push_back(name.empty() ? records::HashOf(item) : std::string(name));
  }
  std::ranges::sort(names);
  std::string line;
  for (const auto &name : names)
    line += (line.empty() ? "" : " ") + name;
  return line;
}
} // namespace tandem::sim
