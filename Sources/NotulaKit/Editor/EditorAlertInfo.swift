public struct EditorAlertInfo: Equatable, Sendable {
  // MARK: - Properties

  public let kind: AlertKind
  public let startParagraph: Int
  public let endParagraph: Int
  public let hasCustomTitle: Bool
  public let foldState: CalloutFoldState?
  public let isStandardGitHubAlert: Bool

  // MARK: - Initialization

  public init(
    kind: AlertKind,
    startParagraph: Int,
    endParagraph: Int,
    hasCustomTitle: Bool,
    foldState: CalloutFoldState?,
    isStandardGitHubAlert: Bool
  ) {
    self.kind = kind
    self.startParagraph = startParagraph
    self.endParagraph = endParagraph
    self.hasCustomTitle = hasCustomTitle
    self.foldState = foldState
    self.isStandardGitHubAlert = isStandardGitHubAlert
  }
}
