// A ride as the passenger or a watching partner sees it, to a video with its
// numbers: reads the replay's CSV (docs/architecture/testing.md, "Seeing a
// ride"). One row is one drawn frame of the game; the video shows the last row
// drawn at each of its own frames, as a screen does: nothing is interpolated.
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <map>
#include <sstream>
#include <string>
#include <vector>

namespace {

struct Vec {
  double x = 0, y = 0, z = 0;
  Vec operator+(Vec o) const { return {x + o.x, y + o.y, z + o.z}; }
  Vec operator-(Vec o) const { return {x - o.x, y - o.y, z - o.z}; }
  Vec operator*(double s) const { return {x * s, y * s, z * s}; }
};
double Dot(Vec a, Vec b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
Vec Cross(Vec a, Vec b) {
  return {a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x};
}
double Len(Vec a) { return std::sqrt(Dot(a, a)); }
Vec Unit(Vec a) {
  const double l = Len(a);
  return l > 1e-9 ? a * (1 / l) : Vec{0, 1, 0};
}

struct Quat {
  double i = 0, j = 0, k = 0, r = 1;
  Vec Rotate(Vec v) const {
    const Vec q{i, j, k}, t = Cross(q, v) * 2;
    return v + t * r + Cross(q, t);
  }
};

struct Row {
  double t = 0, moment = 0, step = 0;
  Vec at, truth, camera;
  Quat turn, cameraTurn;
  bool put = false, hasCamera = false;
  double judder = 0, jerk = 0, lag = 0, speed = 0, off = 0; // mm, m/s3, ms, m/s, m
};

std::vector<Row> Read(const std::string &path, int &cut) {
  std::ifstream in(path);
  std::vector<Row> rows;
  std::string line;
  if (!std::getline(in, line))
    return rows;
  std::map<std::string, std::size_t> column;
  std::stringstream head(line);
  for (std::string name; std::getline(head, name, ',');)
    column.emplace(name, column.size());
  for (const char *need : {"host_us", "moment_us", "step_s", "x", "y", "z", "qi", "qj", "qk", "qr",
                           "true_x", "true_y", "true_z", "put"})
    if (!column.contains(need)) {
      std::fprintf(stderr, "ride-view: %s has no column %s\n", path.c_str(), need);
      return rows;
    }
  while (std::getline(in, line)) {
    std::vector<double> v;
    std::stringstream cells(line);
    for (std::string cell; std::getline(cells, cell, ',');)
      v.push_back(std::strtod(cell.c_str(), nullptr));
    if (v.size() < column.size()) {
      ++cut;
      continue;
    }
    const auto get = [&](const char *name) { return v[column.at(name)]; };
    Row row;
    row.t = get("host_us") * 1e-6;
    row.moment = get("moment_us") * 1e-6;
    row.step = get("step_s");
    row.at = {get("x"), get("y"), get("z")};
    row.truth = {get("true_x"), get("true_y"), get("true_z")};
    row.turn = {get("qi"), get("qj"), get("qk"), get("qr")};
    row.put = get("put") != 0;
    if (column.contains("cam_x")) {
      row.hasCamera = true;
      row.camera = {get("cam_x"), get("cam_y"), get("cam_z")};
      row.cameraTurn = {get("cam_qi"), get("cam_qj"), get("cam_qk"), get("cam_qr")};
    }
    rows.push_back(row);
  }
  return rows;
}

double Median(std::vector<double> v) {
  if (v.empty())
    return 0;
  std::nth_element(v.begin(), v.begin() + std::ptrdiff_t(v.size() / 2), v.end());
  return v[v.size() / 2];
}

double At(std::vector<double> v, double share) {
  if (v.empty())
    return 0;
  std::sort(v.begin(), v.end());
  return v[std::min(v.size() - 1, std::size_t(share * double(v.size())))];
}

// The numbers: what a frame moved against what the motion around it says it
// should have (the median velocity of the nine frames, times its own step).
void Measure(std::vector<Row> &rows) {
  const std::size_t n = rows.size();
  std::vector<Vec> v(n);
  const auto cut = [&](std::size_t i) { return i == 0 || rows[i].put || rows[i].step <= 1e-6; };
  for (std::size_t i = 1; i < n; ++i)
    if (!cut(i))
      v[i] = (rows[i].at - rows[i - 1].at) * (1 / rows[i].step);
  for (std::size_t i = 0; i < n; ++i) {
    rows[i].lag = (rows[i].t - rows[i].moment) * 1e3;
    rows[i].off = Len(rows[i].at - rows[i].truth);
    if (cut(i))
      continue;
    std::vector<double> x, y, z;
    for (std::size_t k = i > 4 ? i - 4 : 1; k < std::min(n, i + 5); ++k)
      if (!cut(k)) {
        x.push_back(v[k].x);
        y.push_back(v[k].y);
        z.push_back(v[k].z);
      }
    const Vec around{Median(x), Median(y), Median(z)};
    rows[i].speed = Len(around);
    rows[i].judder = Len(v[i] - around) * rows[i].step * 1e3;
    if (i >= 3 && !cut(i - 1) && !cut(i - 2))
      rows[i].jerk = Len(v[i] - v[i - 1] * 2 + v[i - 2]) / (rows[i].step * rows[i].step);
  }
}

constexpr int kWidth = 1280, kHeight = 720, kPanel = 132, kSamples = 2;
constexpr int kW = kWidth * kSamples, kH = kHeight * kSamples;
using Colour = std::array<std::uint8_t, 3>;

struct Screen {
  std::vector<Colour> pixel = std::vector<Colour>(std::size_t(kW) * kH);
  std::vector<float> depth = std::vector<float>(std::size_t(kW) * kH);
  Vec eye, right, up, forward;
  double focal = 0;

  void Look(Vec from, Vec to, Vec top, double degrees) {
    eye = from;
    forward = Unit(to);
    right = Unit(Cross(forward, top));
    up = Cross(right, forward);
    focal = kW / 2.0 / std::tan(degrees * M_PI / 360);
  }

  // Sky, and the ground: 2 m squares and a kerb every 10 m, filtered by
  // distance so that it does not shimmer of itself.
  void Clear() {
    for (int y = 0; y < kH; ++y) {
      for (int x = 0; x < kW; ++x) {
        const Vec ray = forward * focal + right * (x - kW / 2.0) - up * (y - kH / 2.0);
        Colour c{120, 150, 185};
        if (ray.z < -1e-6) {
          const double t = -eye.z / ray.z;
          const Vec p = eye + ray * t;
          const double far = t * focal;
          const double fade = std::clamp(1 - far / 90, 0.0, 1.0);
          const bool odd =
              (std::int64_t(std::floor(p.x / 2)) + std::int64_t(std::floor(p.y / 2))) & 1;
          const double g = 88 + (odd ? 16 : -16) * fade;
          const double haze = std::clamp(far / 260, 0.0, 1.0);
          c = {std::uint8_t(g + (120 - g) * haze), std::uint8_t(g + (150 - g) * haze),
               std::uint8_t(g + (185 - g) * haze)};
        }
        pixel[std::size_t(y) * kW + x] = c;
      }
    }
    std::fill(depth.begin(), depth.end(), 0.f);
  }

  void Triangle(const Vec *p, Colour c) { // camera space, all beyond the near plane
    double sx[3], sy[3], w[3];
    for (int i = 0; i < 3; ++i) {
      w[i] = 1 / p[i].z;
      sx[i] = kW / 2.0 + focal * p[i].x * w[i];
      sy[i] = kH / 2.0 - focal * p[i].y * w[i];
    }
    const double area = (sx[1] - sx[0]) * (sy[2] - sy[0]) - (sx[2] - sx[0]) * (sy[1] - sy[0]);
    if (std::abs(area) < 1e-9)
      return;
    const int x0 = std::max(0, int(std::floor(std::min({sx[0], sx[1], sx[2]}))));
    const int x1 = std::min(kW - 1, int(std::ceil(std::max({sx[0], sx[1], sx[2]}))));
    const int y0 = std::max(0, int(std::floor(std::min({sy[0], sy[1], sy[2]}))));
    const int y1 = std::min(kH - 1, int(std::ceil(std::max({sy[0], sy[1], sy[2]}))));
    for (int y = y0; y <= y1; ++y)
      for (int x = x0; x <= x1; ++x) {
        const double a = ((sx[1] - x) * (sy[2] - y) - (sx[2] - x) * (sy[1] - y)) / area;
        const double b = ((sx[2] - x) * (sy[0] - y) - (sx[0] - x) * (sy[2] - y)) / area;
        const double g = 1 - a - b;
        if (a < 0 || b < 0 || g < 0)
          continue;
        const float d = float(a * w[0] + b * w[1] + g * w[2]);
        float &at = depth[std::size_t(y) * kW + x];
        if (d > at) {
          at = d;
          pixel[std::size_t(y) * kW + x] = c;
        }
      }
  }

  void Quad(const Vec (&world)[4], Colour c) {
    constexpr double kNear = 0.06;
    std::vector<Vec> in, out;
    for (const Vec &p : world) {
      const Vec d = p - eye;
      in.push_back({Dot(d, right), Dot(d, up), Dot(d, forward)});
    }
    for (std::size_t i = 0; i < in.size(); ++i) {
      const Vec a = in[i], b = in[(i + 1) % in.size()];
      if (a.z >= kNear)
        out.push_back(a);
      if ((a.z >= kNear) != (b.z >= kNear))
        out.push_back(a + (b - a) * ((kNear - a.z) / (b.z - a.z)));
    }
    for (std::size_t i = 2; i < out.size(); ++i) {
      const Vec t[3]{out[0], out[i - 1], out[i]};
      Triangle(t, c);
    }
  }

  // A box by its centre and half sizes in a body's frame.
  void Box(Vec at, Quat turn, Vec centre, Vec half, Colour c) {
    Vec corner[8];
    for (int i = 0; i < 8; ++i)
      corner[i] = at + turn.Rotate(centre + Vec{i & 1 ? half.x : -half.x, i & 2 ? half.y : -half.y,
                                                i & 4 ? half.z : -half.z});
    constexpr int kFace[6][4]{{0, 1, 3, 2}, {4, 5, 7, 6}, {0, 1, 5, 4},
                              {2, 3, 7, 6}, {0, 2, 6, 4}, {1, 3, 7, 5}};
    constexpr double kShade[6]{0.5, 1.0, 0.8, 0.7, 0.62, 0.88};
    for (int f = 0; f < 6; ++f) {
      const Vec quad[4]{corner[kFace[f][0]], corner[kFace[f][1]], corner[kFace[f][2]],
                        corner[kFace[f][3]]};
      Quad(quad, {std::uint8_t(c[0] * kShade[f]), std::uint8_t(c[1] * kShade[f]),
                  std::uint8_t(c[2] * kShade[f])});
    }
  }
};

// The car: open from the passenger's eyes (floor, dash, bonnet, pillars, the
// driver), closed with a roof for a partner.
void DrawCar(Screen &s, Vec at, Quat q, bool inside) {
  const Colour body{178, 46, 52}, dark{42, 44, 50}, cloth{60, 86, 130}, skin{205, 160, 130};
  s.Box(at, q, {0, 1.55, 0.72}, {0.88, 0.72, 0.16}, body);   // bonnet
  s.Box(at, q, {0, 0.78, 0.86}, {0.84, 0.12, 0.14}, dark);   // dash
  s.Box(at, q, {0, -0.3, 0.32}, {0.88, 1.9, 0.08}, dark);    // floor
  s.Box(at, q, {-0.88, -0.2, 0.62}, {0.05, 1.0, 0.3}, body); // doors
  s.Box(at, q, {0.88, -0.2, 0.62}, {0.05, 1.0, 0.3}, body);
  s.Box(at, q, {-0.8, 0.72, 1.2}, {0.03, 0.06, 0.26}, dark); // pillars
  s.Box(at, q, {0.8, 0.72, 1.2}, {0.03, 0.06, 0.26}, dark);
  s.Box(at, q, {0, 0.3, 1.47}, {0.8, 0.45, 0.02}, dark);       // roof's front
  s.Box(at, q, {-0.38, 0.62, 1.0}, {0.17, 0.02, 0.15}, dark);  // wheel
  s.Box(at, q, {-0.38, -0.2, 0.85}, {0.2, 0.12, 0.28}, cloth); // driver
  s.Box(at, q, {-0.38, -0.16, 1.27}, {0.09, 0.1, 0.12}, skin);
  s.Box(at, q, {-0.55, 0.2, 0.97}, {0.05, 0.36, 0.05}, cloth);
  s.Box(at, q, {-0.21, 0.2, 0.97}, {0.05, 0.36, 0.05}, cloth);
  if (inside)
    return;
  s.Box(at, q, {0, -1.75, 0.78}, {0.88, 0.5, 0.2}, body);
  s.Box(at, q, {0, -0.55, 1.48}, {0.78, 0.7, 0.03}, body);
  s.Box(at, q, {0.38, -0.2, 0.85}, {0.2, 0.12, 0.28}, {110, 120, 70}); // our V
  s.Box(at, q, {0.38, -0.16, 1.27}, {0.09, 0.1, 0.12}, skin);
  for (double x : {-0.86, 0.86})
    for (double y : {1.4, -1.45})
      s.Box(at, q, {x, y, 0.33}, {0.12, 0.33, 0.33}, {24, 24, 26});
}

const char *Glyph(char c) { // 5x7, rows of 5
  switch (c) {
  case '0':
    return "01110100011001110101110011000101110";
  case '1':
    return "00100011000010000100001000010001110";
  case '2':
    return "01110100010000100010001000100011111";
  case '3':
    return "11111000100010000010000011000101110";
  case '4':
    return "00010001100101010010111110001000010";
  case '5':
    return "11111100001111000001000011000101110";
  case '6':
    return "00110010001000011110100011000101110";
  case '7':
    return "11111000010001000100010000100001000";
  case '8':
    return "01110100011000101110100011000101110";
  case '9':
    return "01110100011000101111000010001001100";
  case 'A':
    return "01110100011000111111100011000110001";
  case 'B':
    return "11110100011000111110100011000111110";
  case 'C':
    return "01110100011000010000100001000101110";
  case 'D':
    return "11100100101000110001100011001011100";
  case 'E':
    return "11111100001000011110100001000011111";
  case 'F':
    return "11111100001000011110100001000010000";
  case 'G':
    return "01110100011000010111100011000101111";
  case 'H':
    return "10001100011000111111100011000110001";
  case 'I':
    return "01110001000010000100001000010001110";
  case 'J':
    return "00111000100001000010000101001001100";
  case 'K':
    return "10001100101010011000101001001010001";
  case 'L':
    return "10000100001000010000100001000011111";
  case 'M':
    return "10001110111010110101100011000110001";
  case 'N':
    return "10001100011100110101100111000110001";
  case 'O':
    return "01110100011000110001100011000101110";
  case 'P':
    return "11110100011000111110100001000010000";
  case 'Q':
    return "01110100011000110001101011001001101";
  case 'R':
    return "11110100011000111110101001001010001";
  case 'S':
    return "01111100001000001110000010000111110";
  case 'T':
    return "11111001000010000100001000010000100";
  case 'U':
    return "10001100011000110001100011000101110";
  case 'V':
    return "10001100011000110001100010101000100";
  case 'W':
    return "10001100011000110101101011010101010";
  case 'X':
    return "10001100010101000100010101000110001";
  case 'Y':
    return "10001100011000101010001000010000100";
  case 'Z':
    return "11111000010001000100010001000011111";
  case '.':
    return "00000000000000000000000000110001100";
  case '-':
    return "00000000000000011111000000000000000";
  case '/':
    return "00000000010001000100010001000000000";
  case ':':
    return "00000011000110000000011000110000000";
  default:
    return "00000000000000000000000000000000000";
  }
}

struct Image {
  std::vector<Colour> pixel = std::vector<Colour>(std::size_t(kWidth) * (kHeight + kPanel));
  void Set(int x, int y, Colour c) {
    if (x >= 0 && y >= 0 && x < kWidth && y < kHeight + kPanel)
      pixel[std::size_t(y) * kWidth + x] = c;
  }
  void Text(int x, int y, int size, const std::string &text, Colour c) {
    for (const char raw : text) {
      const char *g = Glyph(char(std::toupper(static_cast<unsigned char>(raw))));
      for (int i = 0; i < 35; ++i)
        if (g[i] == '1')
          for (int a = 0; a < size; ++a)
            for (int b = 0; b < size; ++b)
              Set(x + (i % 5) * size + a, y + (i / 5) * size + b, c);
      x += 6 * size;
    }
  }
  // The last five seconds of a value, a bar per drawn frame, against its top.
  void Graph(int x, int y, int w, int h, const std::vector<Row> &rows, std::size_t now,
             double Row::*value, double top, Colour c) {
    for (int i = 0; i < w; ++i) {
      Set(x + i, y + h, {90, 90, 96});
      Set(x + i, y, {50, 50, 56});
    }
    for (std::size_t k = now + 1; k-- > 0;) {
      const double age = rows[now].t - rows[k].t;
      if (age > 5)
        break;
      const int px = x + w - 2 - int(age / 5 * (w - 2));
      const int bar = int(std::clamp(rows[k].*value / top, 0.0, 1.0) * h);
      for (int i = 0; i < bar; ++i) {
        Set(px, y + h - 1 - i, c);
        Set(px + 1, y + h - 1 - i, c);
      }
    }
  }
};

std::string Number(const char *format, double value) {
  char out[64];
  std::snprintf(out, sizeof out, format, value);
  return out;
}

void Usage() {
  std::fprintf(stderr, "usage: ride-view RIDE.csv [--video OUT.mp4] [--view passenger|partner]\n"
                       "       [--fps 60] [--from S] [--to S] [--name TEXT] [--camera-late FRAMES] "
                       "[--picture OUT.ppm@S]\n"
                       "  no --video, no --picture: the numbers only\n");
}

} // namespace

int main(int argc, char **argv) {
  std::string csv, video, view = "passenger", picture, name;
  double fps = 60, from = 0, to = 1e9, pictureAt = 0;
  int late = 0;
  for (int i = 1; i < argc; ++i) {
    const std::string a = argv[i];
    const auto next = [&]() -> std::string { return i + 1 < argc ? argv[++i] : ""; };
    if (a == "--video")
      video = next();
    else if (a == "--view")
      view = next();
    else if (a == "--name")
      name = next();
    else if (a == "--fps")
      fps = std::atof(next().c_str());
    else if (a == "--from")
      from = std::atof(next().c_str());
    else if (a == "--to")
      to = std::atof(next().c_str());
    else if (a == "--camera-late")
      late = std::atoi(next().c_str());
    else if (a == "--picture") {
      picture = next();
      if (const auto cut = picture.rfind('@'); cut != std::string::npos) {
        pictureAt = std::atof(picture.c_str() + cut + 1);
        picture.resize(cut);
      }
    } else if (a[0] != '-' && csv.empty())
      csv = a;
    else {
      Usage();
      return 2;
    }
  }
  if (csv.empty() || fps <= 0 || (view != "passenger" && view != "partner")) {
    Usage();
    return 2;
  }
  int cut = 0;
  auto rows = Read(csv, cut);
  if (rows.size() < 12) {
    std::fprintf(stderr, "ride-view: %s: no ride in it\n", csv.c_str());
    return 1;
  }
  if (cut)
    std::printf("%d row(s) cut short, left out: is the file whole?\n", cut);
  if (!picture.empty() && pictureAt > rows.back().t - rows.front().t) {
    std::fprintf(stderr, "ride-view: no picture at %.1f s: the ride ends at %.1f s\n", pictureAt,
                 rows.back().t - rows.front().t);
    return 1;
  }
  Measure(rows);
  // A camera that keeps an older frame of its car: how far the cabin moves
  // against the eye, the fault a passenger calls shaking.
  std::vector<double> judder, jerk, lag, cabin, step, off;
  double put = 0;
  for (std::size_t i = 1; i < rows.size(); ++i) {
    const Row &row = rows[i];
    put += row.put;
    off.push_back(row.off);
    if (row.put || row.step <= 1e-6)
      continue;
    judder.push_back(row.judder);
    jerk.push_back(row.jerk);
    lag.push_back(row.lag);
    step.push_back(row.step * 1e3);
    const Row &old = rows[i >= std::size_t(late) ? i - std::size_t(late) : 0];
    cabin.push_back(row.hasCamera ? 0 : Len(row.at - old.at) * 1e3);
  }
  std::printf("%s: %zu frames, %.1f s, step %.1f ms (p95 %.1f), put %d\n", csv.c_str(), rows.size(),
              rows.back().t - rows.front().t, At(step, 0.5), At(step, 0.95), int(put));
  std::printf("judder mm p50 %.1f p95 %.1f max %.1f; jerk m/s3 p50 %.0f p95 %.0f; lag ms p50 %.0f "
              "p95 %.0f; cabin against the eye mm p95 %.1f\n",
              At(judder, 0.5), At(judder, 0.95), At(judder, 1), At(jerk, 0.5), At(jerk, 0.95),
              At(lag, 0.5), At(lag, 0.95), At(cabin, 0.95));
  std::printf("off its car m p50 %.2f p95 %.2f max %.2f\n", At(off, 0.5), At(off, 0.95),
              At(off, 1));
  if (video.empty() && picture.empty())
    return 0;

  // Posts and blocks beside the way driven, never on it.
  struct Post {
    Vec at, half;
    Colour c;
  };
  std::vector<Post> posts;
  double walked = 0;
  std::uint32_t seed = 7;
  const auto random = [&] { return double((seed = seed * 1664525u + 1013904223u) >> 16) / 65536; };
  const auto clear = [&](Vec p, double r) {
    return std::none_of(rows.begin(), rows.end(), [&](const Row &row) {
      return std::hypot(row.truth.x - p.x, row.truth.y - p.y) < r;
    });
  };
  Vec last = rows.front().truth;
  const auto place = [&](Vec at, Vec way) {
    const Vec side{way.y, -way.x, 0};
    for (const double s : {-1.0, 1.0}) {
      const Vec post = at + side * (s * 5), block = at + side * (s * (13 + 5 * random()));
      if (clear(post, 4))
        posts.push_back({{post.x, post.y, 1.6}, {0.07, 0.07, 1.6}, {200, 196, 170}});
      const double tall = 3 + 9 * random(), wide = 2.2 + 2 * random();
      if (clear(block, 7.5))
        posts.push_back({{block.x, block.y, tall},
                         {wide, wide, tall},
                         {std::uint8_t(90 + 90 * random()), std::uint8_t(90 + 70 * random()),
                          std::uint8_t(100 + 80 * random())}});
    }
  };
  const Vec firstWay = rows.front().turn.Rotate({0, 1, 0});
  for (int i = -2; i < 8; ++i)
    place(rows.front().truth + firstWay * (i * 10.0), firstWay);
  for (const Row &row : rows) {
    walked += Len(row.truth - last);
    const Vec way = Unit(row.truth - last);
    if (walked > 10) {
      place(row.truth, way);
      walked = 0;
    }
    last = row.truth;
  }
  const Vec lastWay = rows.back().turn.Rotate({0, 1, 0});
  for (int i = 1; i < 12; ++i)
    place(rows.back().truth + lastWay * (i * 10.0), lastWay);

  std::FILE *out = nullptr;
  if (!video.empty()) {
    if (video.find_first_of("'\\") != std::string::npos) {
      std::fprintf(stderr, "ride-view: a plain file name, please\n");
      return 2;
    }
    char command[1024];
    std::snprintf(command, sizeof command,
                  "ffmpeg -v error -y -f rawvideo -pix_fmt rgb24 -s %dx%d -r %g -i - -c:v libx264 "
                  "-threads 2 -preset fast -crf 19 -pix_fmt yuv420p -movflags +faststart '%s'",
                  kWidth, kHeight + kPanel, fps, video.c_str());
    out = popen(command, "w");
    if (!out)
      return 1;
  }
  Screen screen;
  Image image;
  const double base = rows.front().truth.z;
  const double start = rows.front().t + from, end = std::min(rows.back().t, rows.front().t + to);
  const double topJudder = std::max(20.0, At(judder, 0.98)),
               topLag = std::max(150.0, At(lag, 0.98)), topOff = std::max(0.5, At(off, 1));
  std::size_t now = 0, drawn = std::size_t(-1);
  Vec chase;
  bool chasing = false;
  double before = start;
  for (long frame = 0;; ++frame) {
    const double t = picture.empty() ? start + double(frame) / fps : rows.front().t + pictureAt;
    if (t > end)
      break;
    while (now + 1 < rows.size() && rows[now + 1].t <= t)
      ++now;
    // The partner's own camera is smooth: what shakes in its picture is the car.
    Vec truth = rows[now].truth, way = rows[now].turn.Rotate({0, 1, 0});
    if (view == "partner") {
      Vec sum;
      double weight = 0;
      for (const Row &row : rows)
        if (std::abs(row.t - t) < 1) {
          const double w = std::exp(-8 * (row.t - t) * (row.t - t));
          sum = sum + row.truth * w;
          weight += w;
        }
      if (weight > 0)
        truth = sum * (1 / weight);
      const Vec want = truth - way * 7.5 + Vec{way.y * 2.5, -way.x * 2.5, 2.4};
      chase = chasing ? chase + (want - chase) * (1 - std::exp(-(t - before) * 3)) : want;
      chasing = true;
      before = t;
    }
    if (now != drawn || view == "partner") {
      drawn = now;
      const Row &row = rows[now];
      const Row &seen = rows[now >= std::size_t(late) ? now - std::size_t(late) : 0];
      const Vec lift{0, 0, -base};
      if (view == "partner")
        screen.Look(chase + lift, truth + Vec{0, 0, 0.9} - chase, {0, 0, 1}, 60);
      else if (row.hasCamera)
        screen.Look(row.camera + lift, row.cameraTurn.Rotate({0, 1, 0}),
                    row.cameraTurn.Rotate({0, 0, 1}), 80);
      else
        screen.Look(seen.at + lift + seen.turn.Rotate({0.38, -0.1, 1.28}),
                    seen.turn.Rotate({0, 1, -0.08}), {0, 0, 1}, 80);
      screen.Clear();
      for (const Post &post : posts)
        if (Len(post.at - row.truth - lift) < 160)
          screen.Box(post.at, {}, {}, post.half, post.c);
      DrawCar(screen, row.at + lift, row.turn, view == "passenger");
      for (int y = 0; y < kHeight; ++y)
        for (int x = 0; x < kWidth; ++x) {
          int c[3]{};
          for (int a = 0; a < kSamples; ++a)
            for (int b = 0; b < kSamples; ++b)
              for (int k = 0; k < 3; ++k)
                c[k] += screen.pixel[std::size_t(y * kSamples + a) * kW + x * kSamples + b][k];
          constexpr int kAll = kSamples * kSamples;
          image.pixel[std::size_t(y) * kWidth + x] = {
              std::uint8_t(c[0] / kAll), std::uint8_t(c[1] / kAll), std::uint8_t(c[2] / kAll)};
        }
      std::fill(image.pixel.begin() + std::ptrdiff_t(kWidth) * kHeight, image.pixel.end(),
                Colour{22, 23, 27});
      const Colour text{222, 222, 226}, warm{240, 170, 60}, cool{90, 170, 235};
      image.Text(16, kHeight + 14, 3, Number("%5.1f S", row.t - rows.front().t), text);
      image.Text(16, kHeight + 48, 3, Number("%5.1f KM/H", row.speed * 3.6), text);
      image.Text(16, kHeight + 88, 2,
                 (name.empty() ? view : name) + (late ? " CAMERA LATE" : "") +
                     (row.put ? " PUT" : ""),
                 text);
      const auto graph = [&](int at, const char *words, double Row::*value, double top,
                             const char *most, Colour c) {
        image.Text(at, kHeight + 10, 2, Number(words, row.*value), c);
        image.Text(at + 210, kHeight + 10, 2, Number(most, top), {130, 130, 136});
        image.Graph(at, kHeight + 32, 316, 84, rows, now, value, top, c);
      };
      graph(262, "JUDDER %.1f MM", &Row::judder, topJudder, "TOP %.0f", warm);
      graph(604, "OFF CAR %.2f M", &Row::off, topOff, "TOP %.1f", {225, 95, 120});
      graph(946, "LAG %.0f MS", &Row::lag, topLag, "TOP %.0f", cool);
    }
    if (!picture.empty()) {
      std::FILE *f = std::fopen(picture.c_str(), "wb");
      if (!f)
        return 1;
      std::fprintf(f, "P6\n%d %d\n255\n", kWidth, kHeight + kPanel);
      std::fwrite(image.pixel.data(), 3, image.pixel.size(), f);
      std::fclose(f);
      break;
    }
    if (std::fwrite(image.pixel.data(), 3, image.pixel.size(), out) != image.pixel.size())
      break;
  }
  return out && pclose(out) != 0 ? 1 : 0;
}
