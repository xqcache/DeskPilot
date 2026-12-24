// Manual, post-install check. Never open the system default device or save PCM.
#include <CoreAudio/CoreAudio.h>
#include <CoreFoundation/CoreFoundation.h>
#include <atomic>
#include <chrono>
#include <cmath>
#include <cstdio>
#include <thread>

namespace {
struct Meter {
  std::atomic<unsigned> received{0}, signal{0};
};
static_assert(std::atomic<unsigned>::is_always_lock_free);

OSStatus measure(AudioDeviceID, const AudioTimeStamp *, const AudioBufferList *in,
                 const AudioTimeStamp *, AudioBufferList *,
                 const AudioTimeStamp *, void *context) {
  if (!in)
    return noErr;
  auto &meter = *static_cast<Meter *>(context);
  unsigned count = 0, audible = 0;
  for (UInt32 b = 0; b < in->mNumberBuffers; ++b) {
    const auto &buffer = in->mBuffers[b];
    const auto *samples = static_cast<const Float32 *>(buffer.mData);
    if (!samples)
      continue;
    for (UInt32 i = 0; i < buffer.mDataByteSize / sizeof(Float32); ++i) {
      ++count;
      if (std::isfinite(samples[i]) && std::abs(samples[i]) > 0.001f)
        ++audible;
    }
  }
  meter.received += count;
  meter.signal += audible;
  return noErr;
}
} // namespace

int main() {
  CFStringRef uid = CFSTR("local.xqliang.DeskPilot.Mic");
  AudioObjectPropertyAddress address{kAudioHardwarePropertyTranslateUIDToDevice,
                                     kAudioObjectPropertyScopeGlobal, 0};
  AudioDeviceID id = kAudioObjectUnknown;
  UInt32 size = sizeof(id);
  if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &address, sizeof(uid),
                                 &uid, &size, &id) || id == kAudioObjectUnknown) {
    std::fprintf(stderr, "DeskPilot Mic 未加载，请核对驱动安装状态并重启 Mac。\n");
    return 1;
  }
  address = {kAudioDevicePropertyStreams, kAudioObjectPropertyScopeInput, 0};
  AudioStreamID stream = kAudioObjectUnknown;
  size = sizeof(stream);
  if (AudioObjectGetPropertyData(id, &address, 0, nullptr, &size, &stream) ||
      stream == kAudioObjectUnknown) {
    std::fprintf(stderr, "DeskPilot Mic 缺少输入流。\n");
    return 1;
  }
  address = {kAudioStreamPropertyVirtualFormat, kAudioObjectPropertyScopeGlobal, 0};
  AudioStreamBasicDescription format{};
  size = sizeof(format);
  if (AudioObjectGetPropertyData(stream, &address, 0, nullptr, &size, &format) ||
      format.mFormatID != kAudioFormatLinearPCM ||
      !(format.mFormatFlags & kAudioFormatFlagIsFloat) ||
      format.mBitsPerChannel != 32 || format.mChannelsPerFrame != 2 ||
      format.mSampleRate != 48000) {
    std::fprintf(stderr, "DeskPilot Mic 输入格式异常，预期 48 kHz 双声道 Float32。\n");
    return 1;
  }
  Meter meter;
  AudioDeviceIOProcID proc = nullptr;
  auto status = AudioDeviceCreateIOProcID(id, measure, &meter, &proc);
  if (!status)
    status = AudioDeviceStart(id, proc);
  if (status) {
    if (proc)
      AudioDeviceDestroyIOProcID(id, proc);
    std::fprintf(stderr, "无法启动输入 (%d)，请检查终端的麦克风权限。\n", int(status));
    return 1;
  }
  puts("已打开 DeskPilot Mic。请在 10 秒内按住遥控器语音键说话。");
  for (int i = 0; i < 100 && meter.signal.load() < 96; ++i)
    std::this_thread::sleep_for(std::chrono::milliseconds(100));
  AudioDeviceStop(id, proc);
  AudioDeviceDestroyIOProcID(id, proc);
  if (!meter.received.load()) {
    std::fprintf(stderr, "未收到输入帧，请检查设备和麦克风权限。\n");
    return 2;
  }
  if (meter.signal.load() < 96) {
    std::fprintf(stderr, "仅收到静音或微弱信号，请检查终端权限、设备选择和遥控器解码。\n");
    return 3;
  }
  puts("DeskPilot Mic 输入端已检测到音频信号。");
  return 0;
}
