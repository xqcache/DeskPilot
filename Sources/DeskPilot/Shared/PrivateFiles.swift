import Darwin
import Foundation

// Shared by the app and the bundled Finder service. Never chmod an arbitrary
// parent supplied by a save panel or by a caller using a temporary file.
enum PrivateFiles {
  static let directory = URL.applicationSupportDirectory.appending(path: "DeskPilot", directoryHint: .isDirectory)
  static func prepare(_ directory: URL) throws {
    let manager = FileManager.default
    var isDirectory: ObjCBool = false
    if manager.fileExists(atPath: directory.path, isDirectory: &isDirectory) {
      guard isDirectory.boolValue else { throw CocoaError(.fileWriteFileExists) }
    } else {
      try manager.createDirectory(at: directory, withIntermediateDirectories: true,
                                  attributes: [.posixPermissions: 0o700])
    }
    let owned = Self.directory.standardizedFileURL
    if [owned.path, owned.appending(path: "Recovery").path].contains(directory.standardizedFileURL.path) {
      let fd = open(directory.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
      guard fd >= 0 else { throw failure() }
      defer { close(fd) }
      var info = stat()
      guard fstat(fd, &info) == 0 else { throw failure() }
      guard info.st_uid == geteuid() else { throw CocoaError(.fileWriteNoPermission) }
      if info.st_mode & 0o777 != 0o700, fchmod(fd, 0o700) != 0 { throw failure() }
    }
  }

  static func failure() -> POSIXError { POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }

  private static func checkFile(_ info: stat) throws {
    guard (info.st_mode & S_IFMT) == S_IFREG, info.st_uid == geteuid(), info.st_nlink == 1 else {
      throw CocoaError(.fileWriteNoPermission)
    }
  }

  // Only ENOENT indicates first use. An empty file is damaged input, not
  // permission to recreate defaults. Use the same descriptor for validation
  // and reading, including when snapshotting a damaged file for recovery.
  static func read(_ url: URL) throws -> Data? {
    let fd = open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
    guard fd >= 0 else {
      if errno == ENOENT { return nil }
      throw failure()
    }
    defer { close(fd) }
    var info = stat()
    guard fstat(fd, &info) == 0 else { throw failure() }
    try checkFile(info)
    return try FileHandle(fileDescriptor: fd, closeOnDealloc: false).readToEnd() ?? Data()
  }

  static func secure(_ url: URL, create: Bool) throws {
    // A separate open/close of a live SQLite file can release process-wide
    // POSIX locks held by another connection. Only open brand-new files.
    if create {
      let fd = open(url.path, O_WRONLY | O_CLOEXEC | O_NOFOLLOW | O_CREAT | O_EXCL, 0o600)
      if fd >= 0 { close(fd); return }
      if errno != EEXIST { throw failure() }
    }
    var info = stat()
    guard lstat(url.path, &info) == 0 else {
      if !create && errno == ENOENT { return }
      throw failure()
    }
    try checkFile(info)
    if info.st_mode & 0o777 != 0o600, lchmod(url.path, 0o600) != 0 { throw failure() }
  }

  // Create the sibling with its final mode before writing any private bytes.
  static func write(_ data: Data, to url: URL) throws {
    let folder = url.deletingLastPathComponent()
    try prepare(folder)
    let staged = folder.appending(path: ".deskpilot-" + UUID().uuidString)
    let fd = open(staged.path, O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC, 0o600)
    guard fd >= 0 else { throw failure() }
    let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    do {
      try file.write(contentsOf: data)
      try file.close()
      guard rename(staged.path, url.path) == 0 else { throw failure() }
    } catch {
      try? FileManager.default.removeItem(at: staged)
      throw error
    }
  }
}
