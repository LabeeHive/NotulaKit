public struct ParagraphItem: Equatable, Sendable {
  public var id: Int
  public var content: LineContent

  public init(id: Int, content: LineContent) {
    self.id = id
    self.content = content
  }
}
