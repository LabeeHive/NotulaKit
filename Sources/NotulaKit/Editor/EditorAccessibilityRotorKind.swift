public enum EditorAccessibilityRotorKind: Equatable, Sendable {
  case headings
  case headingLevel(Int)
  case links
  case tasks
  case tables
  case images
  case lists
  case misspelledWords
}
