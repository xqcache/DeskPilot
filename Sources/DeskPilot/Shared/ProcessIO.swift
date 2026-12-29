import Darwin
import Foundation

// One worker owns both directions. No blocked writer, detached reader or
// pipe handed down to another process can keep a finished job alive.
final class ProcessIO: @unchecked Sendable {
  struct Output {
    var data = Data()
    var truncated = false
  }
  struct Result {
    let status: Int32
    let stdout: Output
    let stderr: Output
  }

  private let lock = NSLock()
  private var stopped = false
  var cancelled: Bool { lock.withLock { stopped } }
  func stop() { lock.withLock { stopped = true } }

  private static func nonblocking(_ fd: Int32) throws {
    let flags = fcntl(fd, F_GETFL)
    guard flags >= 0, fcntl(fd, F_SETFL, flags | O_NONBLOCK) == 0 else {
      throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
  }

  private static func end(_ child: Process) {
    guard child.isRunning else { return }
    child.terminate()
    for _ in 0..<20 where child.isRunning { usleep(10_000) }
    if child.isRunning { kill(child.processIdentifier, SIGKILL) }
    for _ in 0..<20 where child.isRunning { usleep(10_000) }
  }

  // Always call on a worker. FileHandle (not Pipe) makes ownership of the
  // parent copies explicit, including when launch fails.
  func run(_ child: Process, input: Data? = nil, limit: Int = 16 << 20,
           captureErrors: Bool = false, timeout: TimeInterval? = nil) throws -> Result {
    let clock = ProcessInfo.processInfo
    let deadline = timeout.map { clock.systemUptime + $0 } ?? .infinity
    let incoming = input == nil ? nil : Pipe()
    let outgoing = Pipe()
    let errors = captureErrors ? Pipe() : nil
    let readers = [outgoing.fileHandleForReading, errors?.fileHandleForReading]
    let writer = incoming?.fileHandleForWriting
    let childHandles = [incoming?.fileHandleForReading, outgoing.fileHandleForWriting, errors?.fileHandleForWriting]
    defer {
      for handle in readers + [writer] + childHandles { try? handle?.close() }
    }
    child.standardInput = childHandles[0] ?? FileHandle.nullDevice
    child.standardOutput = childHandles[1]
    child.standardError = childHandles[2] ?? FileHandle.nullDevice
    for handle in readers + [writer] {
      if let handle { try Self.nonblocking(handle.fileDescriptor) }
    }
    if let writer, fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1) < 0 {
      throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
    guard !cancelled, !Task.isCancelled, clock.systemUptime < deadline else { throw CancellationError() }
    try child.run()
    defer { Self.end(child) }
    for handle in childHandles { try? handle?.close() }
    var fds = readers.map { pollfd(fd: $0?.fileDescriptor ?? -1, events: Int16(POLLIN), revents: 0) }
    fds.append(pollfd(fd: writer?.fileDescriptor ?? -1, events: Int16(POLLOUT), revents: 0))
    var output = [Output(), Output()]
    var offset = 0
    var buffer = [UInt8](repeating: 0, count: 16_384)
    var drainUntil: TimeInterval?
    while true {
      let now = clock.systemUptime
      guard !cancelled, !Task.isCancelled, now < deadline else { throw CancellationError() }
      if !child.isRunning {
        // Drain bytes already written by the direct child. A busy descendant
        // may still write continuously, so even this final drain has a bound.
        if drainUntil == nil { drainUntil = now + 0.1 }
        if now >= (drainUntil ?? now) || (fds[0].fd < 0 && fds[1].fd < 0) { break }
      }
      if fds[2].fd >= 0, offset == input?.count || drainUntil != nil {
        try? writer?.close()
        fds[2].fd = -1
      }
      let wait: Int32 = drainUntil == nil ? 20 : 0
      let ready = poll(&fds, 3, wait)
      if ready < 0 {
        if errno == EINTR { continue }
        throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
      }
      if ready == 0, drainUntil != nil { break }
      for i in 0..<2 where fds[i].revents != 0 {
        let n = Darwin.read(fds[i].fd, &buffer, buffer.count)
        if n > 0 {
          let available = max(0, limit - output[i].data.count)
          output[i].data.append(contentsOf: buffer.prefix(min(available, n)))
          if n > available { output[i].truncated = true }
        } else if n == 0 || (errno != EINTR && errno != EAGAIN) {
          fds[i].fd = -1
        }
      }
      if let input, fds[2].revents != 0, fds[2].fd >= 0 {
        let n = input.withUnsafeBytes { bytes in
          Darwin.write(fds[2].fd, bytes.baseAddress?.advanced(by: offset), min(16_384, bytes.count - offset))
        }
        if n > 0 { offset += n }
        else if errno != EAGAIN && errno != EINTR {
          try? writer?.close()
          fds[2].fd = -1
        }
      }
    }
    return Result(status: child.terminationStatus, stdout: output[0], stderr: output[1])
  }
}
