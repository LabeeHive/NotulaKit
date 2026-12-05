public struct LinkReferenceAnnotation: Hashable, Sendable {
  public var range: Range<Int>
  public var kind: LinkReferenceKind

  public init(_ range: Range<Int>, _ kind: LinkReferenceKind) {
    self.range = range
    self.kind = kind
  }
}
