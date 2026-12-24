// DeskPilot Mic — fixed-rate, stereo Core Audio loopback. No files, IPC or
// allocations on the I/O path.
#include <CoreAudio/AudioServerPlugIn.h>
#include <CoreFoundation/CFPlugInCOM.h>
#include "Loopback.hpp"
#include <atomic>
#include <cmath>
#include <cstring>
#include <mach/mach_time.h>

namespace {
using Driver = AudioServerPlugInDriverRef;
using ID = AudioObjectID;
using Address = AudioObjectPropertyAddress;
using Cycle = AudioServerPlugInIOCycleInfo;
constexpr ID plugin = kAudioObjectPlugInObject, device = 2, input = 3,
             output = 4;
using mic::delay;
using mic::period;
using mic::rate;
constexpr AudioStreamBasicDescription format{rate,
                                             kAudioFormatLinearPCM,
                                             kAudioFormatFlagsNativeFloatPacked,
                                             8,
                                             1,
                                             8,
                                             2,
                                             32,
                                             0};
constexpr OSStatus unknown = kAudioHardwareUnknownPropertyError,
                   bad = kAudioHardwareBadObjectError;
std::atomic<UInt32> refs{1};
mic::Loopback loopback;
double ticks;

OSStatus start(Driver, ID id, UInt32) {
  if (id != device)
    return bad;
  loopback.start(mach_absolute_time);
  return noErr;
}
OSStatus stop(Driver, ID id, UInt32) {
  if (id != device)
    return bad;
  return loopback.stop() ? noErr : kAudioHardwareIllegalOperationError;
}
OSStatus clockTime(Driver, ID id, UInt32, Float64 *sample, UInt64 *host,
                   UInt64 *seed) {
  if (id != device || !host || !sample || !seed)
    return bad;
  loopback.timestamp(mach_absolute_time, ticks, *sample, *host, *seed);
  return noErr;
}
OSStatus supports(Driver, ID id, UInt32, UInt32 op, Boolean *yes,
                  Boolean *inplace) {
  if (id != device || !yes || !inplace)
    return bad;
  *yes = op == kAudioServerPlugInIOOperationReadInput ||
         op == kAudioServerPlugInIOOperationWriteMix;
  *inplace = true;
  return noErr;
}
OSStatus boundary(Driver, ID, UInt32, UInt32, UInt32, const Cycle *) {
  return noErr;
}
OSStatus io(Driver, ID id, ID stream, UInt32, UInt32 op, UInt32 n,
            const Cycle *cycle, void *data, void *) {
  if (id != device || !cycle || !data)
    return bad;
  const bool write = op == kAudioServerPlugInIOOperationWriteMix && stream == output;
  if (!write && !(op == kAudioServerPlugInIOOperationReadInput && stream == input))
    return kAudioHardwareUnsupportedOperationError;
  const auto &time = write ? cycle->mOutputTime : cycle->mInputTime;
  return loopback.transfer(write, time.mSampleTime, n, data)
             ? noErr : kAudioHardwareIllegalOperationError;
}

// One selector table serves discovery, size queries and reads.
struct Result {
  UInt32 room;
  UInt32 *length;
  void *data;
  OSStatus emit(const void *src, UInt32 n) const {
    *length = n;
    if (!data || n == 0)
      return noErr;
    if (room < n)
      return kAudioHardwareBadPropertySizeError;
    std::memcpy(data, src, n);
    return noErr;
  }
  template <class T> OSStatus put(const T &v) const {
    return emit(&v, sizeof(v));
  }
  OSStatus word(UInt32 v) const { return put(v); }
  OSStatus text(CFStringRef s) const {
    OSStatus status = put(s);
    if (!status && data)
      CFRetain(s);
    return status;
  }
};
OSStatus read(ID id, const Address *a, UInt32 qn, const void *q,
              Result result) {
  if (!a || id < plugin || id > output)
    return bad;
  const bool in = a->mScope == kAudioObjectPropertyScopeInput;
  const bool global = a->mScope == kAudioObjectPropertyScopeGlobal;
  const ID streams[2] = {input, output};
  const auto uid = CFSTR("local.xqliang.DeskPilot.Mic");
  switch (a->mSelector) {
  case kAudioObjectPropertyBaseClass:
    return result.word(kAudioObjectClassID);
  case kAudioObjectPropertyClass:
    return result.word(id == plugin   ? kAudioPlugInClassID
                       : id == device ? kAudioDeviceClassID
                                      : kAudioStreamClassID);
  case kAudioObjectPropertyOwner:
    return result.word(id == plugin   ? kAudioObjectUnknown
                       : id == device ? plugin
                                      : device);
  case kAudioObjectPropertyManufacturer:
    return result.text(CFSTR("DeskPilot"));
  case kAudioObjectPropertyName:
    return result.text(CFSTR("DeskPilot Mic"));
  case kAudioObjectPropertyOwnedObjects:
    if (id == plugin)
      return result.word(device);
    if (id == device)
      return global ? result.emit(streams, sizeof streams)
                    : result.word(in ? input : output);
    return result.emit(nullptr, 0);
  }
  if (id == plugin) {
    switch (a->mSelector) {
    case kAudioPlugInPropertyDeviceList:
      return result.word(device);
    case kAudioPlugInPropertyResourceBundle:
      return result.text(CFSTR(""));
    case kAudioPlugInPropertyTranslateUIDToDevice: {
      CFStringRef value = nullptr;
      if (q && qn == sizeof(value))
        std::memcpy(&value, q, sizeof(value));
      return result.word(value && CFEqual(uid, value) ? device
                                                      : kAudioObjectUnknown);
    }
    default:
      return unknown;
    }
  }
  if (id == device) {
    switch (a->mSelector) {
    case kAudioDevicePropertyDeviceUID:
      return result.text(uid);
    case kAudioDevicePropertyModelUID:
      return result.text(CFSTR("local.xqliang.DeskPilot.Mic.v1"));
    case kAudioDevicePropertyTransportType:
      return result.word(kAudioDeviceTransportTypeVirtual);
    case kAudioDevicePropertyRelatedDevices:
      return result.word(device);
    case kAudioDevicePropertyDeviceIsAlive:
    case kAudioDevicePropertyClockIsStable:
      return result.word(1);
    case kAudioDevicePropertyDeviceIsRunning:
      return result.word(loopback.running());
    case kAudioDevicePropertyDeviceCanBeDefaultDevice:
      return result.word(in);
    case kAudioDevicePropertyDeviceCanBeDefaultSystemDevice:
    case kAudioDevicePropertyIsHidden:
    case kAudioDevicePropertyClockDomain:
    case kAudioDevicePropertySafetyOffset:
      return result.word(0);
    case kAudioDevicePropertyLatency:
      return result.word(in ? delay : 0);
    case kAudioDevicePropertyStreams:
      return global ? result.emit(streams, sizeof streams)
                    : result.word(in ? input : output);
    case kAudioObjectPropertyControlList:
      return result.emit(nullptr, 0);
    case kAudioDevicePropertyPreferredChannelsForStereo: {
      UInt32 channels[] = {1, 2};
      return result.emit(channels, sizeof channels);
    }
    case kAudioDevicePropertyPreferredChannelLayout: {
      AudioChannelLayout layout{};
      layout.mChannelLayoutTag = kAudioChannelLayoutTag_Stereo;
      return result.emit(&layout,
                         offsetof(AudioChannelLayout, mChannelDescriptions));
    }
    case kAudioDevicePropertyZeroTimeStampPeriod:
      return result.word(period);
    case kAudioDevicePropertyNominalSampleRate:
      return result.put(rate);
    case kAudioDevicePropertyAvailableNominalSampleRates:
      return result.put(AudioValueRange{rate, rate});
    default:
      return unknown;
    }
  }
  switch (a->mSelector) {
  case kAudioStreamPropertyIsActive:
    return result.word(loopback.active[id - input].load());
  case kAudioStreamPropertyDirection:
    return result.word(id == input);
  case kAudioStreamPropertyTerminalType:
    return result.word(id == input ? kAudioStreamTerminalTypeMicrophone
                                   : kAudioStreamTerminalTypeSpeaker);
  case kAudioStreamPropertyStartingChannel:
    return result.word(1);
  case kAudioStreamPropertyLatency:
    return result.word(0);
  case kAudioStreamPropertyVirtualFormat:
  case kAudioStreamPropertyPhysicalFormat:
    return result.put(format);
  case kAudioStreamPropertyAvailableVirtualFormats:
  case kAudioStreamPropertyAvailablePhysicalFormats:
    return result.put(AudioStreamRangedDescription{format, {rate, rate}});
  default:
    return unknown;
  }
}

Boolean has(Driver, ID id, pid_t, const Address *a) {
  UInt32 n = 0;
  return read(id, a, 0, nullptr, {0, &n, nullptr}) == noErr;
}
OSStatus writable(Driver d, ID id, pid_t pid, const Address *a, Boolean *yes) {
  if (!yes || !has(d, id, pid, a))
    return unknown;
  *yes = (id == input || id == output) &&
         a->mSelector == kAudioStreamPropertyIsActive;
  return noErr;
}
OSStatus sizeOf(Driver, ID id, pid_t, const Address *a, UInt32 n, const void *q,
                UInt32 *len) {
  if (!len)
    return bad;
  return read(id, a, n, q, {0, len, nullptr});
}
OSStatus get(Driver, ID id, pid_t, const Address *a, UInt32 n, const void *q,
             UInt32 room, UInt32 *len, void *data) {
  if (!len || (!data && room))
    return bad;
  return read(id, a, n, q, {room, len, data});
}
AudioServerPlugInHostRef hostRef = nullptr;
OSStatus set(Driver d, ID id, pid_t pid, const Address *a, UInt32, const void *,
             UInt32 n, const void *data) {
  Boolean allowed = false;
  if (writable(d, id, pid, a, &allowed) || !allowed)
    return kAudioHardwareIllegalOperationError;
  if (n != sizeof(UInt32) || !data)
    return kAudioHardwareBadPropertySizeError;
  const UInt32 value = *static_cast<const UInt32 *>(data) != 0;
  if (loopback.active[id - input].exchange(value) != value && hostRef &&
      hostRef->PropertiesChanged)
    hostRef->PropertiesChanged(hostRef, id, 1, a);
  return noErr;
}
ULONG add(void *) { return ++refs; }
ULONG release(void *) { return --refs; }
HRESULT query(void *obj, REFIID uuid, LPVOID *ptr) {
  if (!ptr)
    return E_POINTER;
  auto id = CFUUIDCreateFromUUIDBytes(nullptr, uuid);
  bool ok = CFEqual(id, IUnknownUUID) ||
            CFEqual(id, kAudioServerPlugInDriverInterfaceUUID);
  CFRelease(id);
  *ptr = ok ? obj : nullptr;
  if (!ok)
    return E_NOINTERFACE;
  add(obj);
  return S_OK;
}
OSStatus init(Driver, AudioServerPlugInHostRef h) {
  hostRef = h;
  mach_timebase_info_data_t scale{};
  mach_timebase_info(&scale);
  ticks = 1e9 * scale.denom / (scale.numer * rate);
  return noErr;
}
OSStatus create(Driver, CFDictionaryRef, const AudioServerPlugInClientInfo *,
                ID *) {
  return kAudioHardwareUnsupportedOperationError;
}
OSStatus destroy(Driver, ID) { return kAudioHardwareUnsupportedOperationError; }
OSStatus client(Driver, ID id, const AudioServerPlugInClientInfo *) {
  return id == device ? noErr : bad;
}
OSStatus config(Driver, ID, UInt64, void *) {
  return kAudioHardwareUnsupportedOperationError;
}
AudioServerPlugInDriverInterface table = {
    nullptr, query,  add,       release,  init,     create, destroy, client,
    client,  config, config,    has,      writable, sizeOf, get,     set,
    start,   stop,   clockTime, supports, boundary, io,     boundary};
auto *implementation = &table;
} // namespace
extern "C" __attribute__((visibility("default"))) void *
DeskPilotMicFactory(CFAllocatorRef, CFUUIDRef type) {
  return type && CFEqual(type, kAudioServerPlugInTypeUUID) ? &implementation
                                                           : nullptr;
}
