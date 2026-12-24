public struct EditorAccessibilityListItemMetadata: Equatable, Sendable {
  public let prefix: String
  public let index: Int
  public let level: Int

  public init(prefix: String, index: Int, level: Int) {
    self.prefix = prefix
    self.index = index
    self.level = level
  }
}
