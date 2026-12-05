public struct TextPosition: Equatable, Comparable, Hashable, Sendable {
  public var paragraph: Int
  public var offset: Int

  public init(paragraph: Int, offset: Int) {
    self.paragraph = paragraph
    self.offset = offset
  }

  public static func < (lhs: TextPosition, rhs: TextPosition) -> Bool {
    lhs.paragraph != rhs.paragraph ? lhs.paragraph < rhs.paragraph : lhs.offset < rhs.offset
  }
}
