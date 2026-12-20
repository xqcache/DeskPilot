import CoreBluetooth

enum BluetoothAccess {
  static var authorized: Bool? {
    switch CBManager.authorization {
    case .notDetermined: return nil
    case .allowedAlways: return true
    default: return false
    }
  }
}
