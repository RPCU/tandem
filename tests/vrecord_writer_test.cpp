// The V record's writes off the game thread (tandem/vrecord_writer.hpp):
// each write's steps in their order, the newest text always on the disk, a
// failure reported, the wait's limit, and the last write made at the stop.

#include "tandem/vrecord.hpp"
#include "tandem/vrecord_writer.hpp"

#include "tandem/sim/virtual_clock.hpp"

#include <doctest/doctest.h>

#include <atomic>
#include <chrono>
#include <condition_variable>
#include <filesystem>
#include <fstream>
#include <map>
#include <mutex>
#include <sstream>
#include <string>
#include <thread>
#include <vector>

using namespace tandem;
using namespace std::chrono_literals;

namespace {
// A disk in memory: the files, each step made, and a gate that holds the
// writes while a test posts behind them.
struct FakeDisk {
  std::mutex lock;
  std::condition_variable opened;
  std::map<std::string, std::string> files;
  std::vector<std::string> steps;
  bool held = false;
  bool failRename = false;
  std::atomic<int> begun{0}; // writes begun (their first step asked)

  vrecord::FileOps Ops() {
    vrecord::FileOps ops;
    ops.exists = [this](const std::filesystem::path &p) {
      ++begun;
      std::scoped_lock l(lock);
      return files.contains(p.string());
    };
    ops.copy = [this](const std::filesystem::path &from, const std::filesystem::path &to,
                      std::string &) {
      std::scoped_lock l(lock);
      steps.push_back("copy " + to.string());
      files[to.string()] = files[from.string()];
      return true;
    };
    ops.write = [this](const std::filesystem::path &p, const std::string &text) {
      std::unique_lock l(lock);
      opened.wait(l, [this] { return !held; });
      steps.push_back("write " + p.string());
      files[p.string()] = text;
      return true;
    };
    ops.rename = [this](const std::filesystem::path &from, const std::filesystem::path &to,
                        std::string &error) {
      std::scoped_lock l(lock);
      if (failRename) {
        error = "denied";
        return false;
      }
      steps.push_back("rename " + to.string());
      files[to.string()] = files[from.string()];
      files.erase(from.string());
      return true;
    };
    ops.remove = [this](const std::filesystem::path &p) {
      std::scoped_lock l(lock);
      steps.push_back("remove " + p.string());
      files.erase(p.string());
    };
    return ops;
  }
  void Hold(bool on) {
    {
      std::scoped_lock l(lock);
      held = on;
    }
    opened.notify_all();
  }
};
} // namespace

TEST_CASE("vrecord writer: the steps in their order, the last good kept from the second") {
  FakeDisk disk;
  const auto ops = disk.Ops();
  auto first = vrecord::WriteFile("r.txt", "one", ops);
  CHECK(first.failed.empty());
  auto second = vrecord::WriteFile("r.txt", "two", ops);
  CHECK(second.failed.empty());
  CHECK(disk.steps == std::vector<std::string>{"write r.txt.new", "rename r.txt", "copy r.txt.bak",
                                               "write r.txt.new", "rename r.txt"});
  CHECK(disk.files["r.txt"] == "two");
  CHECK(disk.files["r.txt.bak"] == "one");
  CHECK_FALSE(disk.files.contains("r.txt.new"));
}

// Spoilt from outside between two writes: the copy of the last good one stays,
// or a crash inside this write would leave no record that reads.
TEST_CASE("vrecord writer: a file that does not read is no last-good copy") {
  const auto dir = std::filesystem::temp_directory_path() / "tandem-vrecord-spoilt-test";
  std::filesystem::remove_all(dir);
  std::filesystem::create_directories(dir);
  const auto path = dir / "vrecord-1.txt";
  const auto copy = std::filesystem::path(path).concat(".bak");
  const auto ops = vrecord::RecordFiles();
  const auto read = [](const std::filesystem::path &p) {
    std::ifstream in(p, std::ios::binary);
    std::stringstream text;
    text << in.rdbuf();
    return text.str();
  };
  vrecord::Record record;
  record.session = 7;
  const auto text = vrecord::Write(record);
  REQUIRE(vrecord::Read(text));
  CHECK(vrecord::WriteFile(path, text, ops).notKept.empty());
  CHECK(vrecord::WriteFile(path, text, ops).notKept.empty());
  CHECK(read(copy) == text);
  std::ofstream(path, std::ios::binary | std::ios::trunc) << text.substr(0, text.size() / 2);
  const auto result = vrecord::WriteFile(path, text, ops);
  CHECK(result.failed.empty());
  CHECK_FALSE(result.notKept.empty());
  CHECK(read(copy) == text);
  CHECK(read(path) == text);
  std::filesystem::remove_all(dir);
}

TEST_CASE("vrecord writer: a failed rename is said, the file keeps its last write") {
  FakeDisk disk;
  const auto ops = disk.Ops();
  vrecord::WriteFile("r.txt", "one", ops);
  disk.failRename = true;
  const auto result = vrecord::WriteFile("r.txt", "two", ops);
  CHECK(result.failed == "put in place: denied");
  CHECK(disk.files["r.txt"] == "one");
  CHECK_FALSE(disk.files.contains("r.txt.new"));
}

TEST_CASE("vrecord writer: the newest text reaches the disk, the ones it replaced are dropped") {
  FakeDisk disk;
  const tandem::sim::RealTime real; // the writer's thread waits on a condition
  vrecord::Writer writer(disk.Ops());
  disk.Hold(true);
  const auto a = writer.Post("r.txt", "a"); // taken, held in its write
  // Until the thread holds the first write, the posts below would replace it.
  for (int i = 0; i < 2000 && disk.begun.load() == 0; ++i)
    std::this_thread::sleep_for(1ms);
  REQUIRE(disk.begun.load() == 1);
  const auto b = writer.Post("r.txt", "b");
  const auto c = writer.Post("r.txt", "c");
  CHECK_FALSE(writer.Wait(c, 20ms)); // held: the limit runs out, nothing lost
  disk.Hold(false);
  const auto result = writer.Wait(b, 2000ms); // b was replaced by c: c's answer
  REQUIRE(result);
  CHECK(result->seq == c);
  CHECK(disk.files["r.txt"] == "c");
  const auto results = writer.TakeResults();
  REQUIRE(results.size() == 2); // a and c; b never written
  CHECK(results.front().seq == a);
  CHECK(results.back().seq == c);
  CHECK(writer.TakeResults().empty());
}

TEST_CASE("vrecord writer: a record's text is made on its thread, one dropped is not made") {
  FakeDisk disk;
  const tandem::sim::RealTime real;
  vrecord::Writer writer(disk.Ops());
  disk.Hold(true);
  writer.Post("r.txt", "a");
  for (int i = 0; i < 2000 && disk.begun.load() == 0; ++i)
    std::this_thread::sleep_for(1ms);
  REQUIRE(disk.begun.load() == 1);
  std::atomic<int> dropped{0};
  std::atomic<bool> here{true};
  const auto us = std::this_thread::get_id();
  writer.Post("r.txt", [&]() -> std::string {
    ++dropped;
    return "b";
  });
  const auto last = writer.Post("r.txt", [&]() -> std::string {
    here = std::this_thread::get_id() == us;
    return "c";
  });
  disk.Hold(false);
  const auto result = writer.Wait(last, 2000ms);
  REQUIRE(result);
  CHECK(result->bytes == 1);
  CHECK(disk.files["r.txt"] == "c");
  CHECK_FALSE(here.load());
  CHECK(dropped.load() == 0);
}

TEST_CASE("vrecord writer: the stop writes what waits") {
  FakeDisk disk;
  {
    vrecord::Writer writer(disk.Ops());
    writer.Post("r.txt", "first");
    writer.Post("r.txt", "last");
    CHECK(writer.Stop(2000ms));
    CHECK(writer.Post("r.txt", "late") == 0); // stopped: refused
  }
  CHECK(disk.files["r.txt"] == "last");
}

TEST_CASE("vrecord writer: on the disk, with its last-good copy") {
  const auto dir = std::filesystem::temp_directory_path() / "tandem-vrecord-writer-test";
  std::filesystem::remove_all(dir);
  std::filesystem::create_directories(dir);
  const auto path = dir / "vrecord-1.txt";
  {
    vrecord::Writer writer;
    const auto one = writer.Post(path, "one\n");
    const auto first = writer.Wait(one, 5000ms);
    REQUIRE(first);
    CHECK(first->failed.empty());
    const auto two = writer.Post(path, "two\n");
    REQUIRE(writer.Wait(two, 5000ms));
  }
  const auto read = [](const std::filesystem::path &p) {
    std::ifstream in(p);
    std::stringstream text;
    text << in.rdbuf();
    return text.str();
  };
  CHECK(read(path) == "two\n");
  CHECK(read(std::filesystem::path(path).concat(".bak")) == "one\n");
  CHECK_FALSE(std::filesystem::exists(std::filesystem::path(path).concat(".new")));
  std::filesystem::remove_all(dir);
}
