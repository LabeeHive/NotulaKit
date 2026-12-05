public struct SplitParts: Equatable, Sendable {
  public var head: LineContent
  public var tail: LineContent

  public init(head: LineContent, tail: LineContent) {
    self.head = head
    self.tail = tail
  }
}
