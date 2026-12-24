public struct EditorTableCellSelection: Equatable, Hashable, Sendable {
  // MARK: - Properties

  public let tableStartParagraph: Int
  public let anchorRow: Int
  public let anchorColumn: Int
  public let headRow: Int
  public let headColumn: Int

  public var rowRange: ClosedRange<Int> {
    min(anchorRow, headRow)...max(anchorRow, headRow)
  }

  public var columnRange: ClosedRange<Int> {
    min(anchorColumn, headColumn)...max(anchorColumn, headColumn)
  }

  public var isSingleCell: Bool {
    rowRange.count == 1 && columnRange.count == 1
  }

  public var selectedRowCount: Int {
    rowRange.count
  }

  public var selectedColumnCount: Int {
    columnRange.count
  }

  // MARK: - Initialization

  public init(
    tableStartParagraph: Int,
    anchorRow: Int,
    anchorColumn: Int,
    headRow: Int,
    headColumn: Int
  ) {
    self.tableStartParagraph = max(0, tableStartParagraph)
    self.anchorRow = max(0, anchorRow)
    self.anchorColumn = max(0, anchorColumn)
    self.headRow = max(0, headRow)
    self.headColumn = max(0, headColumn)
  }

  // MARK: - Public methods

  public static func cell(tableStartParagraph: Int, row: Int, column: Int) -> Self {
    Self(
      tableStartParagraph: tableStartParagraph,
      anchorRow: row,
      anchorColumn: column,
      headRow: row,
      headColumn: column
    )
  }

  public static func row(
    _ rowIndex: Int,
    columnCount: Int,
    tableStartParagraph: Int
  ) -> Self {
    let lastColumn = max(0, columnCount - 1)
    return Self(
      tableStartParagraph: tableStartParagraph,
      anchorRow: rowIndex,
      anchorColumn: 0,
      headRow: rowIndex,
      headColumn: lastColumn
    )
  }

  public static func column(
    _ columnIndex: Int,
    rowCount: Int,
    tableStartParagraph: Int
  ) -> Self {
    let lastRow = max(0, rowCount - 1)
    return Self(
      tableStartParagraph: tableStartParagraph,
      anchorRow: 0,
      anchorColumn: columnIndex,
      headRow: lastRow,
      headColumn: columnIndex
    )
  }

  public func contains(row: Int, column: Int) -> Bool {
    rowRange.contains(row) && columnRange.contains(column)
  }
}
