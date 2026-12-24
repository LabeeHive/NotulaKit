import CoreGraphics

public struct EditorTableControlGeometry: Equatable, Sendable {
  // MARK: - Properties

  public let tableStartParagraph: Int
  public let tableEndParagraph: Int
  public let headerParagraphID: Int
  public let rowCount: Int
  public let columnCount: Int
  public let tableFrame: CGRect
  public let contentWidth: CGFloat
  public let horizontalScrollOffset: CGFloat
  public let maxHorizontalScrollOffset: CGFloat
  public let addRowButtonRect: CGRect
  public let addColumnButtonRect: CGRect
  public let rowHandleRects: [CGRect]
  public let columnHandleRects: [CGRect]
  public let columnBoundaryRects: [CGRect]
  public let cellRects: [[CGRect]]

  // MARK: - Initialization

  public init(
    tableStartParagraph: Int,
    tableEndParagraph: Int,
    headerParagraphID: Int,
    rowCount: Int,
    columnCount: Int,
    tableFrame: CGRect,
    contentWidth: CGFloat,
    horizontalScrollOffset: CGFloat,
    maxHorizontalScrollOffset: CGFloat,
    addRowButtonRect: CGRect,
    addColumnButtonRect: CGRect,
    rowHandleRects: [CGRect],
    columnHandleRects: [CGRect],
    columnBoundaryRects: [CGRect],
    cellRects: [[CGRect]]
  ) {
    self.tableStartParagraph = tableStartParagraph
    self.tableEndParagraph = tableEndParagraph
    self.headerParagraphID = headerParagraphID
    self.rowCount = rowCount
    self.columnCount = columnCount
    self.tableFrame = tableFrame
    self.contentWidth = contentWidth
    self.horizontalScrollOffset = horizontalScrollOffset
    self.maxHorizontalScrollOffset = maxHorizontalScrollOffset
    self.addRowButtonRect = addRowButtonRect
    self.addColumnButtonRect = addColumnButtonRect
    self.rowHandleRects = rowHandleRects
    self.columnHandleRects = columnHandleRects
    self.columnBoundaryRects = columnBoundaryRects
    self.cellRects = cellRects
  }
}
