public struct InlineDelimiterAnnotation: Hashable, Sendable {
  public var range: Range<Int>
  public var kind: InlineDelimiterKind

  public init(_ range: Range<Int>, _ kind: InlineDelimiterKind) {
    self.range = range
    self.kind = kind
  }
}
