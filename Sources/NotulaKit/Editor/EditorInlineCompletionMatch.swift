public struct EditorInlineCompletionMatch: Equatable, Sendable {
  // MARK: - Properties

  public let trigger: EditorInlineTrigger
  public let paragraphIndex: Int
  public let paragraphID: Int
  public let triggerRange: Range<Int>
  public let queryRange: Range<Int>
  public let query: String
  public let anchor: EditorInsertionAnchor

  // MARK: - Initialization

  public init(
    trigger: EditorInlineTrigger,
    paragraphIndex: Int,
    paragraphID: Int,
    triggerRange: Range<Int>,
    queryRange: Range<Int>,
    query: String,
    anchor: EditorInsertionAnchor
  ) {
    self.trigger = trigger
    self.paragraphIndex = paragraphIndex
    self.paragraphID = paragraphID
    self.triggerRange = triggerRange
    self.queryRange = queryRange
    self.query = query
    self.anchor = anchor
  }
}
