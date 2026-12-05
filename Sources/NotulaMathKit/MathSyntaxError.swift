public struct MathSyntaxError: Equatable, Hashable, Sendable {
  public let kind: MathSyntaxErrorKind
  public let range: Range<Int>

  public init(kind: MathSyntaxErrorKind, range: Range<Int>) {
    self.kind = kind
    self.range = range
  }
}
