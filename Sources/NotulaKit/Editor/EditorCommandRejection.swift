public enum EditorCommandRejection: Error, Equatable, Hashable, Sendable {
  case detached
  case inactiveDocument
  case staleRevision
  case readOnly
  case composing
  case emptySelection
  case unsupportedContext
  case invalidRange
  case noChange
}
