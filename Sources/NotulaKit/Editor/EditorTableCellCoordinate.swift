public struct EditorTableCellCoordinate: Equatable, Hashable, Sendable {
  // MARK: - Properties

  public let tableStartParagraph: Int
  public let tableEndParagraph: Int
  public let rowIndex: Int
  public let columnIndex: Int
  public let rowCount: Int
  public let columnCount: Int
  public let isHeader: Bool

  // MARK: - Initialization

  public init(
    tableStartParagraph: Int,
    tableEndParagraph: Int,
    rowIndex: Int,
    columnIndex: Int,
    rowCount: Int,
    columnCount: Int,
    isHeader: Bool
  ) {
    self.tableStartParagraph = tableStartParagraph
    self.tableEndParagraph = tableEndParagraph
    self.rowIndex = rowIndex
    self.columnIndex = columnIndex
    self.rowCount = rowCount
    self.columnCount = columnCount
    self.isHeader = isHeader
  }
}
