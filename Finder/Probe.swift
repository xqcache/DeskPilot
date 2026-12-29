import Foundation

// Read-only XPC round trip. No action ID is ever supplied.
@main struct Probe {
  static func main() {
    let connection = NSXPCConnection(serviceName: serviceID)
    connection.remoteObjectInterface = NSXPCInterface(with: Bridge.self)
    connection.resume()
    let proxy =
      connection.remoteObjectProxyWithErrorHandler { error in
        print(error)
        exit(1)
      } as! Bridge
    let query = Request(paths: ["/"], background: true)
    let start = DispatchTime.now().uptimeNanoseconds
    proxy.request(try! JSONEncoder().encode(query)) { data in
      let result = try! JSONDecoder().decode(Response.self, from: data)
      if let error = result.failure {
        print(error)
        exit(2)
      }
      print(
        "XPC menu OK: \(result.choices.count) top-level, \(result.choices.flatMap(\.children).count) child actions"
      )
      let all = result.choices + result.choices.flatMap(\.children)
      guard result.choices.count == 3, all.count == 6, all.filter({ $0.fileType != nil }).count == 3 else {
        print("Expected an isolated default menu")
        exit(5)
      }
      let images = all.compactMap(\.iconPNG)
      guard images.allSatisfy({ MenuIcon.pictureImage($0, size: 16) != nil }) else {
        print("Unreadable menu image")
        exit(4)
      }
      print(
        "XPC icons: \(images.count) images, \(all.count-images.count) symbols, \((DispatchTime.now().uptimeNanoseconds-start)/1_000_000) ms"
      )
      connection.invalidate()
      exit(0)
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 12) {
      print("XPC timeout")
      exit(3)
    }
    dispatchMain()
  }
}
