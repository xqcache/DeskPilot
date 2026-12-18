#include <CoreAudio/AudioServerPlugIn.h>
#include <CoreFoundation/CoreFoundation.h>
#include <cassert>
#include <cstdio>
#include <cstring>
#include <vector>

// Exercise the packaged plug-in through its actual Info.plist and exported
// factory. This host process never installs the driver or restarts coreaudiod.
int main(int argc, char **argv) {
  assert(argc == 2);
  auto url = CFURLCreateFromFileSystemRepresentation(
      nullptr, reinterpret_cast<const UInt8 *>(argv[1]), std::strlen(argv[1]),
      true);
  assert(url);
  auto plugin = CFPlugInCreate(nullptr, url);
  assert(plugin);
  auto factories = CFPlugInFindFactoriesForPlugInTypeInPlugIn(
      kAudioServerPlugInTypeUUID, plugin);
  assert(factories && CFArrayGetCount(factories) == 1);
  auto uuid = static_cast<CFUUIDRef>(CFArrayGetValueAtIndex(factories, 0));
  auto d = static_cast<AudioServerPlugInDriverRef>(
      CFPlugInInstanceCreate(nullptr, uuid, kAudioServerPlugInTypeUUID));
  assert(d && *d);
  auto driver = *d;
  AudioServerPlugInHostInterface host{};
  assert(!driver->Initialize(d, &host));
  AudioObjectPropertyAddress a{kAudioDevicePropertyDeviceUID,
                               kAudioObjectPropertyScopeGlobal, 0};
  UInt32 n = 0;
  assert(driver->HasProperty(d, 2, 0, &a));
  assert(!driver->GetPropertyDataSize(d, 2, 0, &a, 0, nullptr, &n) &&
         n == sizeof(CFStringRef));
  CFStringRef uid = nullptr;
  assert(!driver->GetPropertyData(d, 2, 0, &a, 0, nullptr, n, &n, &uid));
  assert(CFEqual(uid, CFSTR("local.xqliang.DeskPilot.Mic")));
  CFRelease(uid);
  assert(!driver->StartIO(d, 2, 1));
  assert(!driver->StartIO(d, 2, 2));
  AudioServerPlugInIOCycleInfo cycle{};
  auto transfer = [&](bool write, int offset, std::vector<float> &data) {
    cycle.mOutputTime.mSampleTime = offset;
    cycle.mInputTime.mSampleTime = offset + 3072;
    assert(
        !driver->DoIOOperation(d, 2, write ? 4 : 3, 1,
                               write ? kAudioServerPlugInIOOperationWriteMix
                                     : kAudioServerPlugInIOOperationReadInput,
                               data.size() / 2, &cycle, data.data(), nullptr));
  };
  std::vector<float> data(1024), back(1024), silence(1024);
  for (int n = 0; n < 1000; ++n) {
    for (int i = 0; i < 1024; ++i)
      data[i] = float((i + n) % 1024) / 1024.f;
    transfer(true, n * 512, data);
    transfer(false, n * 512, back);
    assert(data == back);
    transfer(false, (n + 32) * 512, back);
    assert(back == silence);
  }
  assert(!driver->StopIO(d, 2, 1));
  assert(!driver->StopIO(d, 2, 2));
  assert(!driver->StartIO(d, 2, 3));
  transfer(false, 999 * 512, back);
  assert(back == silence);
  assert(!driver->StopIO(d, 2, 3));
  driver->Release(d);
  CFRelease(factories);
  CFRelease(plugin);
  CFRelease(url);
  puts("DeskPilot Mic: 1000 stereo blocks, stale frame rejection and restart "
       "passed");
}
