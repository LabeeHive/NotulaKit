public struct ModelError: Error, CustomStringConvertible {
  public let description: String
  init(_ description: String) { self.description = description }
}
