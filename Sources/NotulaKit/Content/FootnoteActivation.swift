public struct FootnoteActivation: Equatable, Hashable, Sendable {
  public let identifier: String
  public let paragraphIndex: Int
  public let range: Range<Int>

  public init(
    identifier: String,
    paragraphIndex: Int,
    range: Range<Int>
  ) {
    self.identifier = identifier
    self.paragraphIndex = paragraphIndex
    self.range = range
  }
}
