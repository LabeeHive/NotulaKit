public struct ModelSelection: Equatable, Sendable {
  public var anchor: ModelPosition
  public var head: ModelPosition

  public var isCollapsed: Bool { anchor.id == head.id && anchor.offset == head.offset }

  public init(anchor: ModelPosition, head: ModelPosition) {
    self.anchor = anchor
    self.head = head
  }

  public init(collapsed position: ModelPosition) {
    anchor = position
    head = position
  }
}
