public enum EditorAccessibilityItemKind: Equatable, Sendable {
  case heading(level: Int)
  case link(target: String)
  case task(isCompleted: Bool)
  case table(rowCount: Int, columnCount: Int)
  case image(alt: String, source: String)
  case listItem(isOrdered: Bool, index: Int, level: Int)
  case misspelledWord
}
