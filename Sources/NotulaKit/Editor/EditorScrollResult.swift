public enum EditorScrollResult: Equatable, Sendable {
  case scrolled(TextPosition)
  case rejected(EditorCommandRejection)

  public var isScrolled: Bool {
    if case .scrolled = self { return true }
    return false
  }
}
