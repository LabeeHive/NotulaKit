public struct InlineSpan: Hashable, Sendable {
  public var range: Range<Int>
  public var style: InlineStyle

  public init(_ range: Range<Int>, _ style: InlineStyle) {
    self.range = range
    self.style = style
  }
}
