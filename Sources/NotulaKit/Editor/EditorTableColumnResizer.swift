import CoreGraphics

public final class EditorTableColumnResizer {
  // MARK: - Properties

  private var previewWidthsByHeaderID: [Int: [CGFloat?]] = [:]

  public var hasActivePreview: Bool { !previewWidthsByHeaderID.isEmpty }

  // MARK: - Initialization

  public init() {}

  // MARK: - Public methods

  public func isPreviewing(headerParagraphID: Int) -> Bool {
    previewWidthsByHeaderID[headerParagraphID] != nil
  }

  @discardableResult
  public func previewColumnWidth(
    _ width: CGFloat?,
    atColumn columnIndex: Int,
    inTableAt paragraphIndex: Int,
    in model: EditorModel,
    layout: NoteLayout,
    visibleRect: CGRect? = nil,
    isReadOnly: Bool = false
  ) -> EditorCommandOutcome {
    guard !isReadOnly else { return .rejected(.readOnly) }
    guard model.marked == nil else { return .rejected(.composing) }
    guard paragraphIndex >= 0, paragraphIndex < model.document.count else {
      return .rejected(.invalidRange)
    }
    guard let table = resolveTable(at: paragraphIndex, in: model) else {
      return .rejected(.unsupportedContext)
    }
    guard columnIndex >= 0, columnIndex < table.columnCount else {
      return .rejected(.invalidRange)
    }
    let normalizedWidth: CGFloat?
    if let width {
      guard width.isFinite, width > 0 else { return .rejected(.invalidRange) }
      normalizedWidth = max(
        CGFloat(BlockStyle.minimumTableColumnWidth),
        min(width, CGFloat(BlockStyle.maximumTableColumnWidth)))
    } else {
      normalizedWidth = nil
    }
    var widths: [CGFloat?]
    if layout.hasPreviewTableColumnWidths(forHeaderParagraphID: table.headerParagraphID),
      let existing = previewWidthsByHeaderID[table.headerParagraphID],
      existing.count == table.columnCount
    {
      widths = existing
    } else {
      previewWidthsByHeaderID.removeValue(forKey: table.headerParagraphID)
      widths =
        EditorTableOperations.columnWidths(
          in: model, at: TextPosition(paragraph: table.headerParagraphIndex, offset: 0))
        ?? [CGFloat?](repeating: nil, count: table.columnCount)
    }
    widths[columnIndex] = normalizedWidth
    previewWidthsByHeaderID[table.headerParagraphID] = widths
    layout.setPreviewTableColumnWidths(
      widths, forHeaderParagraphID: table.headerParagraphID, visibleRect: visibleRect)
    return .applied
  }

  @discardableResult
  public func commitColumnWidth(
    _ width: CGFloat?,
    atColumn columnIndex: Int,
    inTableAt paragraphIndex: Int,
    in model: EditorModel,
    layout: NoteLayout,
    isReadOnly: Bool = false
  ) -> EditorCommandOutcome {
    let resolvedTable = resolveTable(at: paragraphIndex, in: model)

    func clearResolvedPreview() {
      guard let table = resolvedTable else { return }
      if previewWidthsByHeaderID.removeValue(forKey: table.headerParagraphID) != nil {
        layout.setPreviewTableColumnWidths(nil, forHeaderParagraphID: table.headerParagraphID)
      }
    }

    guard !isReadOnly else {
      clearResolvedPreview()
      return .rejected(.readOnly)
    }
    guard model.marked == nil else {
      clearResolvedPreview()
      return .rejected(.composing)
    }
    guard paragraphIndex >= 0, paragraphIndex < model.document.count else {
      return .rejected(.invalidRange)
    }
    guard let table = resolvedTable else {
      return .rejected(.unsupportedContext)
    }
    guard columnIndex >= 0, columnIndex < table.columnCount else {
      clearResolvedPreview()
      return .rejected(.invalidRange)
    }
    if let width {
      guard width.isFinite, width > 0 else {
        clearResolvedPreview()
        return .rejected(.invalidRange)
      }
    }
    clearResolvedPreview()
    let outcome = EditorTableOperations.setColumnWidth(
      width,
      at: columnIndex,
      inTableAt: table.headerParagraphIndex,
      in: model,
      isReadOnly: isReadOnly)
    if outcome.isApplied {
      layout.update(model)
    }
    return outcome
  }

  @discardableResult
  public func cancelPreview(
    forHeaderParagraphID headerParagraphID: Int,
    layout: NoteLayout
  ) -> EditorCommandOutcome {
    guard previewWidthsByHeaderID.removeValue(forKey: headerParagraphID) != nil else {
      return .rejected(.noChange)
    }
    layout.setPreviewTableColumnWidths(nil, forHeaderParagraphID: headerParagraphID)
    return .applied
  }

  public func cancelAllPreviews(layout: NoteLayout) {
    guard !previewWidthsByHeaderID.isEmpty else { return }
    let headerIDs = Array(previewWidthsByHeaderID.keys)
    previewWidthsByHeaderID.removeAll()
    for headerID in headerIDs {
      layout.setPreviewTableColumnWidths(nil, forHeaderParagraphID: headerID)
    }
  }

  // MARK: - Private methods

  private func resolveTable(
    at paragraphIndex: Int,
    in model: EditorModel
  ) -> (headerParagraphIndex: Int, headerParagraphID: Int, columnCount: Int)? {
    let paragraphs = model.document.paragraphs
    guard paragraphIndex >= 0, paragraphIndex < paragraphs.count else { return nil }
    let block = paragraphs[paragraphIndex].content.block
    guard block.kind.isTable else { return nil }
    let quote = block.quote
    var headerIndex = paragraphIndex
    while headerIndex > 0, paragraphs[headerIndex].content.block.kind != .tableHeader {
      let previous = paragraphs[headerIndex - 1].content.block
      guard previous.kind.isTable, previous.quote == quote else { break }
      headerIndex -= 1
    }
    guard paragraphs[headerIndex].content.block.kind == .tableHeader,
      paragraphs[headerIndex].content.block.quote == quote,
      headerIndex + 1 < paragraphs.count,
      case .tableDelimiter = paragraphs[headerIndex + 1].content.block.kind,
      paragraphs[headerIndex + 1].content.block.quote == quote
    else { return nil }
    let header = paragraphs[headerIndex]
    let columnCount = max(1, TableCellLayout.cellRanges(header.content.text).count)
    return (
      headerParagraphIndex: headerIndex, headerParagraphID: header.id, columnCount: columnCount
    )
  }
}
