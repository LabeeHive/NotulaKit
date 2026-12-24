public struct EditorParsedTabularText: Equatable, Hashable, Sendable {
  // MARK: - Properties

  public let format: EditorTabularTextFormat
  public let rows: [[String]]

  public var rowCount: Int { rows.count }
  public var columnCount: Int { rows.map(\.count).max() ?? 0 }

  // MARK: - Initialization

  public init(format: EditorTabularTextFormat, rows: [[String]]) {
    self.format = format
    self.rows = rows
  }
}
