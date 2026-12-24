#include "Loopback.hpp"
#include <algorithm>
#include <array>
#include <cassert>
#include <cstdio>
#include <limits>
#include <thread>

int main() {
  using namespace mic;
  Loopback loop;
  uint64_t now = 1000, host, seed;
  double sample;
  auto clock = [&] { return now; };
  auto readClock = [&] { loop.timestamp(clock, 2, sample, host, seed); };
  assert(!loop.stop());
  loop.start(clock);
  now += 2 * period + 1;
  loop.start(clock);
  readClock();
  assert(seed == 1000 && sample == period && host == now - 1);
  assert(loop.stop() && loop.running());

  using Block = std::array<uint64_t, 1024>;
  Block source{}, result{}, silence{};
  for (unsigned i = 0; i < source.size(); ++i)
    source[i] = (uint64_t(i + 1) << 32) | (1024 - i);
  auto read = [&](double at) {
    result.fill(UINT64_MAX);
    assert(loop.transfer(false, at + delay, result.size(), result.data()));
  };
  read(-delay);
  assert(result == silence);
  assert(loop.transfer(true, -16, 32, source.data()));
  read(-16);
  Block expected{};
  std::copy_n(source.begin() + 16, 16, expected.begin() + 16);
  assert(result == expected);

  // Uneven writer and reader sizes, including wraps and missing blocks.
  for (int t = 32; t < 64 * int(capacity); t += 1024) {
    assert(loop.transfer(true, t, 127, source.data()));
    assert(loop.transfer(true, t + 127, 897, source.data() + 127));
    read(t);
    assert(result == source);
    read(t);
    assert(result == source);
    read(t + capacity);
    assert(result == silence);
    read(t - capacity);
    assert(result == silence);
  }
  loop.active[1] = 0;
  assert(loop.transfer(true, 0, 1024, source.data()));
  loop.active[1] = 1;
  read(0);
  assert(result == silence);
  assert(loop.transfer(true, 0, 1024, source.data()));
  loop.active[0] = 0;
  read(0);
  assert(result == silence);
  loop.active[0] = 1;
  assert(!loop.transfer(false, std::numeric_limits<double>::quiet_NaN(),
                        1024, result.data()));
  assert(result == silence);
  assert(!loop.transfer(true, 0, capacity + 1, source.data()));
  assert(loop.stop());
  assert(loop.transfer(true, 0, 1024, source.data()));
  read(0);
  assert(result == silence);
  loop.start(clock);
  readClock();
  assert(seed == now && sample == 0 && host == now);
  read(0);
  assert(result == silence);

  // Keep the input client open as other clients come and go.
  auto churn = [&] {
    for (int i = 0; i < 10000; ++i) {
      loop.start(clock);
      assert(loop.stop());
    }
  };
  std::thread a(churn), b(churn);
  for (int t = 0; t < 100000; t += 1024) {
    assert(loop.transfer(true, t, 1024, source.data()));
    read(t);
    assert(result == source);
  }
  a.join();
  b.join();
  readClock();
  assert(seed == now && loop.stop() && !loop.running());
  // Race the final stop against a new first start. Once both return, no
  // client or non-silent frame may be left behind.
  for (int n = 0; n < 50; ++n) {
    loop.start(clock);
    assert(loop.transfer(true, 0, 1024, source.data()));
    std::thread restart([&] { loop.start(clock); });
    assert(loop.stop());
    restart.join();
    assert(loop.running() && loop.stop());
    loop.start(clock);
    read(0);
    assert(result == silence && loop.stop());
  }
  puts("DeskPilot Mic loopback core passed");
}
