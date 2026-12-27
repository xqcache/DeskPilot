import AppKit
import Carbon.HIToolbox

protocol KeyRegistry: AnyObject {
  var pressed: ((Combo) -> Void)? { get set }
  func acquire(_ combo: Combo) -> String?
  func retainOnly(_ keys: Set<Combo>)
  func releaseHeld()
}

final class HotKeys: KeyRegistry {
  private let signature: OSType = 0x4B50_4C54
  private var next: UInt32 = 1
  private var handler: EventHandlerRef?
  private var entries: [Combo: (UInt32, EventHotKeyRef)] = [:]
  private var held = Set<UInt32>()
  var pressed: ((Combo) -> Void)?

  init() {
    var types = [
      EventTypeSpec(
        eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
      EventTypeSpec(
        eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
    ]
    InstallEventHandler(
      GetApplicationEventTarget(),
      { _, event, context in
        guard let event, let context else { return OSStatus(eventNotHandledErr) }
        let selfRef = Unmanaged<HotKeys>.fromOpaque(context).takeUnretainedValue()
        var key = EventHotKeyID()
        guard
          GetEventParameter(
            event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
            MemoryLayout<EventHotKeyID>.size, nil, &key) == noErr,
          key.signature == selfRef.signature
        else { return OSStatus(eventNotHandledErr) }
        if GetEventKind(event) == UInt32(kEventHotKeyReleased) {
          selfRef.held.remove(key.id)
        } else if selfRef.held.insert(key.id).inserted,
          let combo = selfRef.entries.first(where: { $0.value.0 == key.id })?.key
        {
          selfRef.pressed?(combo)
        }
        return noErr
      }, types.count, &types, Unmanaged.passUnretained(self).toOpaque(), &handler)
  }

  func acquire(_ combo: Combo) -> String? {
    guard handler != nil, combo.valid else { return L("无法注册快捷键，请检查修饰键。") }
    if entries[combo] != nil { return nil }
    var ref: EventHotKeyRef?
    let key = EventHotKeyID(signature: signature, id: next)
    next &+= 1
    let status = RegisterEventHotKey(
      combo.code, combo.modifiers, key, GetApplicationEventTarget(), UInt32(kEventHotKeyExclusive),
      &ref)
    guard status == noErr, let ref else { return L("\(combo.label) 被占用或无法注册（\(status)）。") }
    entries[combo] = (key.id, ref)
    return nil
  }
  func retainOnly(_ keys: Set<Combo>) {
    for key in Set(entries.keys).subtracting(keys) {
      if let (id, ref) = entries.removeValue(forKey: key) {
        UnregisterEventHotKey(ref)
        held.remove(id)
      }
    }
  }
  func releaseHeld() { held.removeAll() }
  deinit {
    retainOnly([])
    if let handler { RemoveEventHandler(handler) }
  }
}
