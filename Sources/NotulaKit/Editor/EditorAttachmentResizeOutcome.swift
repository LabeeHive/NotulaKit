public enum EditorAttachmentResizeOutcome: Equatable, Hashable, Sendable {
  case applied(AttachmentReference)
  case previewed(AttachmentReference)
  case cancelled
  case rejected(EditorCommandRejection)
  case unsupportedSyntax
  case invalidSize
  case notAttachment

  public var isApplied: Bool {
    if case .applied = self { return true }
    return false
  }

  public var isPreviewed: Bool {
    if case .previewed = self { return true }
    return false
  }

  public var isUnsupportedSyntax: Bool {
    if case .unsupportedSyntax = self { return true }
    return false
  }
}
