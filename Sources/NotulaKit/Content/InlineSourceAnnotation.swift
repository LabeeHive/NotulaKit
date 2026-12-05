public struct InlineSourceAnnotation: Hashable, Sendable {
  public var range: Range<Int>
  public var source: String

  public init(_ range: Range<Int>, source: String) {
    self.range = range
    self.source = source
  }
}
