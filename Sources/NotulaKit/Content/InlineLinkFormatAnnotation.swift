public struct InlineLinkFormatAnnotation: Hashable, Sendable {
  public var range: Range<Int>
  public var rawSuffix: String

  public init(_ range: Range<Int>, rawSuffix: String) {
    self.range = range
    self.rawSuffix = rawSuffix
  }
}
