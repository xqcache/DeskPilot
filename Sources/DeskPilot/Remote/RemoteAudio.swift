import AVFoundation
import AudioToolbox
import CoreAudio

// Xiaomi Remote 2 / 2 Pro use the same big-endian ATVV 1.0 control channel.
struct RemoteStream {
  static let query = Data([10, 1, 0, 0, 3, 3])
  private(set) var frameBytes = 0
  private(set) var session: UInt8?
  private var partial = [UInt8]()
  private var sample = 0, index = 0
  private var sync: (Int, Int)?
  // IMA ADPCM quantizer steps and index deltas.
  private static let delta = [-1, -1, -1, -1, 2, 4, 6, 8]
  private static let steps = [
    7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31, 34, 37, 41, 45, 50, 55, 60, 66, 73,
    80, 88,
    97, 107, 118, 130, 143, 157, 173, 190, 209, 230, 253, 279, 307, 337, 371, 408, 449, 494, 544,
    598,
    658, 724, 796, 876, 963, 1060, 1166, 1282, 1411, 1552, 1707, 1878, 2066, 2272, 2499, 2749, 3024,
    3327, 3660, 4026, 4428, 4871, 5358, 5894, 6484, 7132, 7845, 8630, 9493, 10442, 11487, 12635,
    13899, 15289, 16818, 18500, 20350, 22385, 24623, 27086, 29794, 32767,
  ]
  mutating func configure(_ packet: [UInt8]) -> Bool {
    self = Self()
    guard packet.count >= 7, packet[0] == 11, packet[1] == 1 else { return false }
    let mask = packet[3] == 0 && packet.count >= 9 ? packet[4] : packet[3]
    let length = Int(packet[5]) * 256 + Int(packet[6])
    guard mask & 2 != 0, length <= 1024 else { return false }
    frameBytes = length == 0 ? 120 : length
    return true
  }
  mutating func begin(_ packet: [UInt8]) -> Bool {
    guard frameBytes > 0, packet.count >= 4, packet[0] == 4, packet[2] == 2 else { return false }
    finish()
    session = packet[3]
    return true
  }
  mutating func finish() {
    partial.removeAll()
    session = nil
    sample = 0
    index = 0
    sync = nil
  }
  mutating func synchronize(_ packet: [UInt8]) {
    guard session != nil, packet.count >= 7, packet[0] == 10, packet[6] <= 88 else { return }
    sync = (Int(Int16(bitPattern: UInt16(packet[4]) * 256 + UInt16(packet[5]))), Int(packet[6]))
  }
  private mutating func decode(_ n: Int) -> Float {
    let step = Self.steps[index]
    var difference = step >> 3
    if n & 4 != 0 { difference += step }
    if n & 2 != 0 { difference += step >> 1 }
    if n & 1 != 0 { difference += step >> 2 }
    sample = Int(Int16(clamping: sample + (n < 8 ? difference : -difference)))
    index = min(88, max(0, index + Self.delta[n & 7]))
    return Float(sample) / 32768
  }
  mutating func receive(_ bytes: Data) -> [Float] {
    guard session != nil, bytes.count <= 4096 else { return [] }
    partial.append(contentsOf: bytes)
    let length = partial.count / frameBytes * frameBytes
    guard length > 0 else { return [] }
    if let sync {
      (sample, index) = sync
      self.sync = nil
    }
    var output = [Float]()
    output.reserveCapacity(length * 2)
    for i in 0..<length {
      let b = Int(partial[i])
      output.append(decode(b >> 4))
      output.append(decode(b & 15))
    }
    partial.removeFirst(length)
    return output
  }
}

struct LoopDevice: Identifiable, Equatable {
  let id: String, name: String
  let device: AudioDeviceID
  static let own = "local.xqliang.DeskPilot.Mic"
  static func list() -> [Self] {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0
    )
    var bytes: UInt32 = 0
    let host = AudioObjectID(kAudioObjectSystemObject)
    guard AudioObjectGetPropertyDataSize(host, &address, 0, nil, &bytes) == 0, bytes > 0 else {
      return []
    }
    var ids = [AudioDeviceID](repeating: 0, count: Int(bytes) / 4)
    guard AudioObjectGetPropertyData(host, &address, 0, nil, &bytes, &ids) == 0 else { return [] }
    func string(_ id: AudioDeviceID, _ selector: AudioObjectPropertySelector) -> String? {
      var prop = AudioObjectPropertyAddress(
        mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
      var value: Unmanaged<CFString>?
      var n = UInt32(MemoryLayout.size(ofValue: value))
      guard AudioObjectGetPropertyData(id, &prop, 0, nil, &n, &value) == 0 else { return nil }
      return value?.takeRetainedValue() as String?
    }
    return ids.compactMap { id -> Self? in
      guard let uid = string(id, kAudioDevicePropertyDeviceUID),
        [own, "MiRemoteV2ch_UID", "BlackHole2ch_UID"].contains(uid),
        let name = string(id, kAudioObjectPropertyName)
      else { return nil }
      return Self(id: uid, name: name, device: id)
    }.sorted { $0.id < $1.id }
  }
  static func selected(_ uid: String, in available: [Self]) -> Self? {
    if !uid.isEmpty { return available.first { $0.id == uid } }
    for choice in [own, "MiRemoteV2ch_UID", "BlackHole2ch_UID"] {
      if let device = available.first(where: { $0.id == choice }) { return device }
    }
    return nil
  }
}

// Route only to the explicitly matched loopback device, never to the default speakers.
final class VoiceOutput {
  private let engine = AVAudioEngine(), player = AVAudioPlayerNode()
  private let format = AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1)!
  private var queued = 0
  private var generation = 0
  private var target: AudioDeviceID = 0
  // Never retain an AudioUnit across graph changes. SDK 27 lends the
  // current output unit only for the duration of the operation.
  private func withOutput(_ action: (AudioUnit?) -> Bool) -> Bool {
    #if compiler(>=6.4)
      if #available(macOS 27, *) {
        return engine.outputNode.withAudioUnit { action($0) }
      } else {
        return action(engine.outputNode.audioUnit)
      }
    #else
      return action(engine.outputNode.audioUnit)
    #endif
  }

  func start(_ endpoint: LoopDevice) throws {
    var device = endpoint.device
    var hasOutput = false
    let configured = withOutput { output in
      guard let output else { return false }
      hasOutput = true
      return AudioUnitSetProperty(
        output, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &device, 4
      ) == noErr
    }
    guard hasOutput else { throw Issue(L("音频输出不可用。")) }
    target = endpoint.device
    guard configured, isBound else { throw Issue(L("无法打开所选虚拟麦克风。")) }
    engine.attach(player)
    do {
      #if compiler(>=6.4)
        if #available(macOS 27, *) {
          try engine.connectNode(player, to: engine.mainMixerNode, format: format)
          try startBoundEngine()
          try player.playAudio()
        } else {
          try startLegacyPlayer()
        }
      #else
        try startLegacyPlayer()
      #endif
    } catch {
      stop()
      throw error
    }
  }
  @available(macOS, deprecated: 27)
  private func startLegacyPlayer() throws {
    engine.connect(player, to: engine.mainMixerNode, format: format)
    try startBoundEngine()
    player.play()
  }

  private func startBoundEngine() throws {
    try engine.start()
    guard isBound else { throw Issue(L("麦克风连接已更改。")) }
  }
  private var isBound: Bool {
    guard target != kAudioObjectUnknown else { return false }
    return withOutput { output in
      guard let output else { return false }
      var device: AudioDeviceID = 0
      var n: UInt32 = 4
      return AudioUnitGetProperty(
        output, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &device, &n) == 0
        && device == target
    }
  }
  func play(_ samples: [Float]) -> Bool {
    guard !samples.isEmpty, queued < 8000, isBound, engine.isRunning,
      let buffer = AVAudioPCMBuffer(
        pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
      let dest = buffer.floatChannelData?[0]
    else { return false }
    buffer.frameLength = buffer.frameCapacity
    dest.update(from: samples, count: samples.count)
    let n = samples.count
    let token = generation
    queued += n
    player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
      DispatchQueue.main.async { if self?.generation == token { self?.queued -= n } }
    }
    return true
  }
  var drained: Bool { queued == 0 }
  // At 16 kHz the queue can hold half a second. Bound the wait even if the
  // device disappears before AVAudioPlayerNode delivers its last callback.
  static func drainTimeout(samples: Int) -> TimeInterval {
    max(0.32, Double(min(8000, max(0, samples))) / 16000 + 0.12)
  }
  var drainTimeout: TimeInterval { Self.drainTimeout(samples: queued) }
  func stop() {
    generation += 1
    player.stop()
    engine.stop()
    queued = 0
    target = kAudioObjectUnknown
  }
}
