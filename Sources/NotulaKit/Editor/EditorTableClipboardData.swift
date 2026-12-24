public struct EditorTableClipboardData: Equatable, Hashable, Sendable {
  // MARK: - Properties

  public let plainTextTSV: String
  public let html: String
  public let markdown: String

  // MARK: - Initialization

  public init(plainTextTSV: String, html: String, markdown: String) {
    self.plainTextTSV = plainTextTSV
    self.html = html
    self.markdown = markdown
  }
}
