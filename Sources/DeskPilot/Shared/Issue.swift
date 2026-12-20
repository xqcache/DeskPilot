import Foundation

struct Issue: LocalizedError {
  var errorDescription: String?
  init(_ message: String) { errorDescription = message }
}
