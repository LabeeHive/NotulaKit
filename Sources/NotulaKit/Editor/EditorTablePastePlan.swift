public struct EditorTablePastePlan: Equatable, Hashable, Sendable {
  // MARK: - Nested types

  public enum Target: Equatable, Hashable, Sendable {
    case newTable
    case existingTable(EditorTableCellCoordinate)
  }

  // MARK: - Properties

  public let target: Target
  public let rowCount: Int
  public let columnCount: Int
  public let requiredAdditionalRows: Int
  public let requiredAdditionalColumns: Int
  public let hasUnsupportedNewlines: Bool
  public let rejection: EditorCommandRejection?

  public var canApply: Bool { rejection == nil }
  public var isExpandingTable: Bool {
    requiredAdditionalRows > 0 || requiredAdditionalColumns > 0
  }

  // MARK: - Initialization

  public init(
    target: Target,
    rowCount: Int,
    columnCount: Int,
    requiredAdditionalRows: Int,
    requiredAdditionalColumns: Int,
    hasUnsupportedNewlines: Bool,
    rejection: EditorCommandRejection?
  ) {
    self.target = target
    self.rowCount = rowCount
    self.columnCount = columnCount
    self.requiredAdditionalRows = requiredAdditionalRows
    self.requiredAdditionalColumns = requiredAdditionalColumns
    self.hasUnsupportedNewlines = hasUnsupportedNewlines
    self.rejection = rejection
  }
}
