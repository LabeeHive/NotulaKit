public struct EditorAccessibilityParagraphStructure: Equatable, Sendable {
  public let headingLevel: Int?
  public let listItem: EditorAccessibilityListItemMetadata?
  public let taskIsCompleted: Bool?
  public let tableCell: EditorAccessibilityTableCellInfo?
  public let attachment: EditorAccessibilityAttachmentInfo?

  public init(
    headingLevel: Int? = nil,
    listItem: EditorAccessibilityListItemMetadata? = nil,
    taskIsCompleted: Bool? = nil,
    tableCell: EditorAccessibilityTableCellInfo? = nil,
    attachment: EditorAccessibilityAttachmentInfo? = nil
  ) {
    self.headingLevel = headingLevel
    self.listItem = listItem
    self.taskIsCompleted = taskIsCompleted
    self.tableCell = tableCell
    self.attachment = attachment
  }
}
