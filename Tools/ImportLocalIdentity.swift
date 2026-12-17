import Foundation
import Security

// Read a fresh random password through stdin, never through a shell argument or a source file.
func check(_ status: OSStatus, _ operation: String) {
  guard status == errSecSuccess else {
    fputs("\(operation) failed (\(status))\n", stderr)
    exit(1)
  }
}
let label = "DeskPilot Local Code Signing"
let archive = try Data(contentsOf: URL(fileURLWithPath: ".local-signing/DeskPilot.p12"))
let secret = FileHandle.standardInput.readDataToEndOfFile()
guard secret.count == 64, let password = String(data: secret, encoding: .ascii) else { exit(2) }
var keychain: SecKeychain?
let login = NSHomeDirectory() + "/Library/Keychains/login.keychain-db"
check(SecKeychainOpen(login, &keychain), "Open login keychain")
var trusted: SecTrustedApplication?
check(SecTrustedApplicationCreateFromPath("/usr/bin/codesign", &trusted), "Locate codesign")
var access: SecAccess?
check(SecAccessCreate(label as CFString, [trusted!] as CFArray, &access), "Set signing access")
let attributes = [kSecAttrIsPermanent, kSecAttrIsSensitive] as CFArray
let usage = [kSecAttrCanSign] as CFArray
let pass = password as CFString
var params = SecItemImportExportKeyParameters()
params.version = UInt32(SEC_KEY_IMPORT_EXPORT_PARAMS_VERSION)
params.passphrase = Unmanaged.passUnretained(pass)
params.accessRef = Unmanaged.passUnretained(access!)
params.keyAttributes = Unmanaged.passUnretained(attributes)
params.keyUsage = Unmanaged.passUnretained(usage)
var format = SecExternalFormat.formatPKCS12
var kind = SecExternalItemType.itemTypeAggregate
let record: [String: Any] = [
  kSecClass as String: kSecClassGenericPassword,
  kSecAttrService as String: "DeskPilot.p12",
  kSecAttrLabel as String: "DeskPilot.p12",
  kSecAttrAccount as String: "local.xqliang.DeskPilot",
  kSecValueData as String: secret,
  kSecUseKeychain as String: keychain!,
]
check(SecItemAdd(record as CFDictionary, nil), "Save archive password")
withExtendedLifetime((pass, access, attributes, usage)) {
  check(
    SecItemImport(archive as CFData, nil, &format, &kind, [], &params, keychain, nil),
    "Import DeskPilot signing identity")
}
