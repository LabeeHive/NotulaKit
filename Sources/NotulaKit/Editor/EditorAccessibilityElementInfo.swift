public struct EditorAccessibilityElementInfo: Equatable, Sendable {
  public let paragraphIndex: Int
  public let linearRange: Range<Int>
  public let kind: EditorAccessibilityItemKind
  public let label: String

  public init(
    paragraphIndex: Int,
    linearRange: Range<Int>,
    kind: EditorAccessibilityItemKind,
    label: String
  ) {
    self.paragraphIndex = paragraphIndex
    self.linearRange = linearRange
    self.kind = kind
    self.label = label
  }
}
