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
  auto word = [&](AudioObjectID object, AudioObjectPropertySelector selector,
                  AudioObjectPropertyScope scope) {
    AudioObjectPropertyAddress addr{selector, scope, 0};
    UInt32 value = 0, bytes = sizeof(value);
    assert(!driver->GetPropertyData(d, object, 0, &addr, 0, nullptr, bytes,
                                    &bytes, &value));
    assert(bytes == sizeof(value));
    return value;
  };
  const auto global = kAudioObjectPropertyScopeGlobal;
  const auto input = kAudioObjectPropertyScopeInput;
  const auto output = kAudioObjectPropertyScopeOutput;
  assert(word(2, kAudioDevicePropertyStreams, input) == 3);
  assert(word(2, kAudioDevicePropertyStreams, output) == 4);
  assert(word(2, kAudioDevicePropertyDeviceCanBeDefaultDevice, output) == 0);
  assert(word(2, kAudioDevicePropertyLatency, input) == 3072);
  assert(word(2, kAudioDevicePropertyDeviceIsRunning, global) == 0);
  assert(!driver->StartIO(d, 2, 1));
  assert(!driver->StartIO(d, 2, 2));
  AudioServerPlugInIOCycleInfo cycle{};
  UInt32 client = 2;
  auto transfer = [&](bool write, int offset, std::vector<float> &data) {
    cycle.mOutputTime.mSampleTime = offset;
    cycle.mInputTime.mSampleTime = offset + 3072;
    assert(
        !driver->DoIOOperation(d, 2, write ? 4 : 3, client,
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
  assert(word(2, kAudioDevicePropertyDeviceIsRunning, global) == 1);
  auto activate = [&](AudioObjectID stream, UInt32 enabled) {
    AudioObjectPropertyAddress addr{kAudioStreamPropertyIsActive, global, 0};
    assert(!driver->SetPropertyData(d, stream, 0, &addr, 0, nullptr,
                                    sizeof(enabled), &enabled));
    assert(word(stream, addr.mSelector, global) == enabled);
  };
  activate(3, 0);
  transfer(false, 999 * 512, back);
  assert(back == silence);
  activate(3, 1);
  transfer(false, 999 * 512, back);
  assert(back == data);
  activate(4, 0);
  transfer(true, 1000 * 512, data);
  activate(4, 1);
  transfer(false, 1000 * 512, back);
  assert(back == silence);
  assert(!driver->StopIO(d, 2, 2));
  assert(word(2, kAudioDevicePropertyDeviceIsRunning, global) == 0);
  client = 3;
  assert(!driver->StartIO(d, 2, client));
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
