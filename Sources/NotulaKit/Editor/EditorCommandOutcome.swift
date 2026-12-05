public enum EditorCommandOutcome: Equatable, Hashable, Sendable {
  case applied
  case rejected(EditorCommandRejection)

  public var isApplied: Bool {
    if case .applied = self { return true }
    return false
  }
}
