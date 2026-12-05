import os

enum Instrumentation {
  static let signposter = OSSignposter(subsystem: "jp.labee.NotulaKit", category: "editor")

  static func interval<T>(_ name: StaticString, _ body: () -> T) -> T {
    let state = signposter.beginInterval(name)
    defer { signposter.endInterval(name, state) }
    return body()
  }

  static func event(_ name: StaticString) {
    signposter.emitEvent(name)
  }
}
