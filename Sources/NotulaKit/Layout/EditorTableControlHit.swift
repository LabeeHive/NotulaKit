public enum EditorTableControlHit: Equatable, Sendable {
  case addRow(tableStartParagraph: Int)
  case addColumn(tableStartParagraph: Int)
  case rowHandle(tableStartParagraph: Int, rowIndex: Int)
  case columnHandle(tableStartParagraph: Int, columnIndex: Int)
  case columnResizeBoundary(tableStartParagraph: Int, columnIndex: Int)
}
