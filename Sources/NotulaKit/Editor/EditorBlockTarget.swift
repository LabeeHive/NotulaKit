public enum EditorBlockTarget: Equatable, Hashable, Sendable {
  case paragraph
  case heading(level: Int)
  case bullet
  case ordered
  case task
  case quote
  case codeBlock(language: String)
  case table(columns: Int)
  case alert(AlertKind)
  case displayMath
  case rule
}
