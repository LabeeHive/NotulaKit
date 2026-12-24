public struct EditorAccessibilityTableCellInfo: Equatable, Sendable {
  public let row: Int
  public let rowCount: Int
  public let column: Int
  public let columnCount: Int
  public let isHeader: Bool

  public init(row: Int, rowCount: Int, column: Int, columnCount: Int, isHeader: Bool) {
    self.row = row
    self.rowCount = rowCount
    self.column = column
    self.columnCount = columnCount
    self.isHeader = isHeader
  }
}
