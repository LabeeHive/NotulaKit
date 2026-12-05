import Foundation

public struct EditorHeadingItem: Equatable, Hashable, Sendable {
  // MARK: - Properties

  public var paragraphIndex: Int
  public var paragraphID: Int
  public var level: Int
  public var title: String
  public var sectionRange: ClosedRange<Int>
  public var markdownLine: Int
  public var isCollapsed: Bool

  public var bodyRange: Range<Int> {
    (paragraphIndex + 1)..<(sectionRange.upperBound + 1)
  }

  public var hasBody: Bool {
    sectionRange.upperBound > paragraphIndex
  }

  // MARK: - Initialization

  public init(
    paragraphIndex: Int,
    paragraphID: Int,
    level: Int,
    title: String,
    sectionRange: ClosedRange<Int>,
    markdownLine: Int,
    isCollapsed: Bool
  ) {
    self.paragraphIndex = paragraphIndex
    self.paragraphID = paragraphID
    self.level = level
    self.title = title
    self.sectionRange = sectionRange
    self.markdownLine = markdownLine
    self.isCollapsed = isCollapsed
  }
}
