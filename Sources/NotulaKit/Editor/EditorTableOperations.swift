import CoreGraphics
import Foundation

public enum EditorTableOperations {
  // MARK: - Nested types

  private struct TableContext {
    let startParagraph: Int
    let endParagraph: Int
    let quote: Int
    let alignments: [TableAlignment]
    let columnWidths: [Double?]?
    let coordinate: EditorTableCellCoordinate

    var delimiterParagraph: Int { startParagraph + 1 }
    var columnCount: Int { coordinate.columnCount }
    var rowCount: Int { coordinate.rowCount }

    func paragraphIndex(forRow rowIndex: Int) -> Int {
      rowIndex == 0 ? startParagraph : startParagraph + 1 + rowIndex
    }
  }

  private struct CellData {
    let text: [UInt16]
    let spans: [InlineSpan]
    let linkReferences: [LinkReferenceAnnotation]
    let inlineDelimiters: [InlineDelimiterAnnotation]
    let inlineSources: [InlineSourceAnnotation]
    let inlineLinkFormats: [InlineLinkFormatAnnotation]

    init(
      text: [UInt16],
      spans: [InlineSpan] = [],
      linkReferences: [LinkReferenceAnnotation] = [],
      inlineDelimiters: [InlineDelimiterAnnotation] = [],
      inlineSources: [InlineSourceAnnotation] = [],
      inlineLinkFormats: [InlineLinkFormatAnnotation] = []
    ) {
      self.text = text
      self.spans = spans
      self.linkReferences = linkReferences
      self.inlineDelimiters = inlineDelimiters
      self.inlineSources = inlineSources
      self.inlineLinkFormats = inlineLinkFormats
    }

    init(slice: LineContent) {
      self.text = slice.text
      self.spans = slice.spans
      self.linkReferences = slice.linkReferences
      self.inlineDelimiters = slice.inlineDelimiters
      self.inlineSources = slice.inlineSources
      self.inlineLinkFormats = slice.inlineLinkFormats
    }
  }

  // MARK: - Public methods

  public static func cellCoordinate(
    in model: EditorModel,
    at position: TextPosition? = nil
  ) -> EditorTableCellCoordinate? {
    tableContext(in: model, at: position ?? model.caret)?.coordinate
  }

  public static func cellCoordinate(
    in model: EditorModel,
    at anchor: EditorInsertionAnchor,
    documentID: UUID? = nil
  ) -> EditorTableCellCoordinate? {
    guard
      case .success(let position) = resolveAnchor(
        anchor, documentID: documentID, in: model, isReadOnly: false, checksEditability: false)
    else {
      return nil
    }
    return tableContext(in: model, at: position)?.coordinate
  }

  public static func cellTextRange(
    in model: EditorModel,
    at position: TextPosition? = nil
  ) -> Range<Int>? {
    guard case .success(let targetPosition) = resolvePosition(position, in: model) else {
      return nil
    }
    guard let context = tableContext(in: model, at: targetPosition) else { return nil }
    let text = model.document.paragraphs[targetPosition.paragraph].content.text
    let ranges = TableCellLayout.cellRanges(text)
    let column = context.coordinate.columnIndex
    guard column >= 0, column < ranges.count else { return nil }
    return ranges[column]
  }

  public static func columnWidths(
    in model: EditorModel,
    at position: TextPosition? = nil
  ) -> [CGFloat?]? {
    guard case .success(let targetPosition) = resolvePosition(position, in: model) else {
      return nil
    }
    guard let context = tableContext(in: model, forTableAt: targetPosition.paragraph) else {
      return nil
    }
    if let widths = context.columnWidths {
      return (0..<context.columnCount).map { col in
        col < widths.count ? widths[col].map { CGFloat($0) } : nil
      }
    }
    return [CGFloat?](repeating: nil, count: context.columnCount)
  }

  @discardableResult
  public static func setColumnWidth(
    _ width: CGFloat?,
    at columnIndex: Int,
    inTableAt paragraphIndex: Int? = nil,
    in model: EditorModel,
    isReadOnly: Bool = false
  ) -> EditorCommandOutcome {
    if let rejection = guardEditable(model: model, isReadOnly: isReadOnly) {
      return .rejected(rejection)
    }
    let context: TableContext
    if let paragraphIndex {
      guard paragraphIndex >= 0, paragraphIndex < model.document.count else {
        return .rejected(.invalidRange)
      }
      guard let resolved = tableContext(in: model, forTableAt: paragraphIndex) else {
        return .rejected(.unsupportedContext)
      }
      context = resolved
    } else {
      guard let resolved = tableContext(in: model, forTableAt: model.caret.paragraph) else {
        return .rejected(.unsupportedContext)
      }
      context = resolved
    }
    guard columnIndex >= 0, columnIndex < context.columnCount else {
      return .rejected(.invalidRange)
    }
    let normalizedWidth: Double?
    if let width {
      guard width.isFinite, width > 0 else { return .rejected(.invalidRange) }
      normalizedWidth = max(
        BlockStyle.minimumTableColumnWidth,
        min(Double(width), BlockStyle.maximumTableColumnWidth))
    } else {
      normalizedWidth = nil
    }
    var widths =
      context.columnWidths ?? [Double?](repeating: nil, count: context.columnCount)
    if widths[columnIndex] == normalizedWidth {
      return .rejected(.noChange)
    }
    widths[columnIndex] = normalizedWidth
    let updatedWidths = widths.contains(where: { $0 != nil }) ? widths : nil
    let delimiterParagraph = model.document.paragraphs[context.delimiterParagraph]
    let updated = delimiterContent(
      alignments: context.alignments,
      columnWidths: updatedWidths,
      quote: context.quote,
      preservingMetadataFrom: delimiterParagraph.content)
    let currentParagraph = model.document.paragraphs[model.caret.paragraph]
    let caretAfter = ModelPosition(id: currentParagraph.id, offset: model.caret.offset)
    return model.run(
      [.setContent(id: delimiterParagraph.id, content: updated)],
      origin: .command, caretAfter: caretAfter) != nil
      ? .applied : .rejected(.invalidRange)
  }

  @discardableResult
  public static func appendRow(
    inTableAt paragraphIndex: Int,
    in model: EditorModel,
    isReadOnly: Bool = false
  ) -> EditorCommandOutcome {
    if let rejection = guardEditable(model: model, isReadOnly: isReadOnly) {
      return .rejected(rejection)
    }
    guard paragraphIndex >= 0, paragraphIndex < model.document.count else {
      return .rejected(.invalidRange)
    }
    guard let context = tableContext(in: model, forTableAt: paragraphIndex) else {
      return .rejected(.unsupportedContext)
    }
    let afterID = model.document.paragraphs[context.endParagraph].id
    let newRowID = model.document.allocateID()
    let empty = emptyRow(columns: context.columnCount, quote: context.quote)
    let operations: [Operation] = [
      .insertParagraphs(afterID: afterID, items: [ParagraphItem(id: newRowID, content: empty)])
    ]
    let caretAfter = ModelPosition(id: newRowID, offset: 0)
    return model.run(operations, origin: .command, caretAfter: caretAfter) != nil
      ? .applied : .rejected(.invalidRange)
  }

  @discardableResult
  public static func appendColumn(
    inTableAt paragraphIndex: Int,
    in model: EditorModel,
    isReadOnly: Bool = false
  ) -> EditorCommandOutcome {
    if let rejection = guardEditable(model: model, isReadOnly: isReadOnly) {
      return .rejected(rejection)
    }
    guard paragraphIndex >= 0, paragraphIndex < model.document.count else {
      return .rejected(.invalidRange)
    }
    guard let context = tableContext(in: model, forTableAt: paragraphIndex) else {
      return .rejected(.unsupportedContext)
    }
    let newColumnIndex = context.columnCount
    var alignments = context.alignments
    alignments.append(.none)
    var updatedWidths = context.columnWidths
    if var widths = updatedWidths {
      widths.append(nil)
      updatedWidths = widths
    }
    let paragraphs = model.document.paragraphs
    let caretParagraphIndex: Int
    if model.caret.paragraph >= context.startParagraph,
      model.caret.paragraph <= context.endParagraph,
      model.caret.paragraph != context.delimiterParagraph
    {
      caretParagraphIndex = model.caret.paragraph
    } else {
      caretParagraphIndex = context.startParagraph
    }
    var operations: [Operation] = []
    var caretOffset = 0
    for index in context.startParagraph...context.endParagraph {
      let paragraph = paragraphs[index]
      if index == context.delimiterParagraph {
        let delimiter = delimiterContent(
          alignments: alignments,
          columnWidths: updatedWidths,
          quote: context.quote,
          preservingMetadataFrom: paragraph.content)
        operations.append(.setContent(id: paragraph.id, content: delimiter))
        continue
      }
      var cells = extractCells(from: paragraph.content, columnCount: context.columnCount)
      cells.append(CellData(text: []))
      let updated = buildRow(
        cells: cells, block: paragraph.content.block, preservingMetadataFrom: paragraph.content)
      operations.append(.setContent(id: paragraph.id, content: updated))
      if index == caretParagraphIndex {
        caretOffset = cellStartOffset(in: updated.text, column: newColumnIndex)
      }
    }
    let caretAfter = ModelPosition(id: paragraphs[caretParagraphIndex].id, offset: caretOffset)
    return model.run(operations, origin: .command, caretAfter: caretAfter) != nil
      ? .applied : .rejected(.invalidRange)
  }

  @discardableResult
  public static func moveRow(
    from sourceRow: Int,
    to destinationRow: Int,
    inTableAt paragraphIndex: Int,
    in model: EditorModel,
    isReadOnly: Bool = false
  ) -> EditorCommandOutcome {
    if let rejection = guardEditable(model: model, isReadOnly: isReadOnly) {
      return .rejected(rejection)
    }
    guard paragraphIndex >= 0, paragraphIndex < model.document.count else {
      return .rejected(.invalidRange)
    }
    guard let context = tableContext(in: model, forTableAt: paragraphIndex) else {
      return .rejected(.unsupportedContext)
    }
    if sourceRow == 0 || destinationRow == 0 {
      return .rejected(.unsupportedContext)
    }
    guard sourceRow >= 1, sourceRow < context.rowCount,
      destinationRow >= 1, destinationRow < context.rowCount
    else {
      return .rejected(.invalidRange)
    }
    if sourceRow == destinationRow {
      return .rejected(.noChange)
    }
    let paragraphs = model.document.paragraphs
    let bodyIndices = Array((context.startParagraph + 2)...context.endParagraph)
    var contents = bodyIndices.map { paragraphs[$0].content }
    let moved = contents.remove(at: sourceRow - 1)
    contents.insert(moved, at: destinationRow - 1)
    var operations: [Operation] = []
    for (offset, index) in bodyIndices.enumerated() {
      let paragraph = paragraphs[index]
      if contents[offset] != paragraph.content {
        operations.append(.setContent(id: paragraph.id, content: contents[offset]))
      }
    }
    if operations.isEmpty {
      return .rejected(.noChange)
    }
    let targetParagraphIndex = bodyIndices[destinationRow - 1]
    let sourceParagraphIndex = bodyIndices[sourceRow - 1]
    let caretOffset: Int
    if model.caret.paragraph == sourceParagraphIndex {
      caretOffset = min(model.caret.offset, contents[destinationRow - 1].text.count)
    } else {
      caretOffset = 0
    }
    let caretAfter = ModelPosition(id: paragraphs[targetParagraphIndex].id, offset: caretOffset)
    return model.run(operations, origin: .command, caretAfter: caretAfter) != nil
      ? .applied : .rejected(.invalidRange)
  }

  @discardableResult
  public static func moveColumn(
    from sourceColumn: Int,
    to destinationColumn: Int,
    inTableAt paragraphIndex: Int,
    in model: EditorModel,
    isReadOnly: Bool = false
  ) -> EditorCommandOutcome {
    if let rejection = guardEditable(model: model, isReadOnly: isReadOnly) {
      return .rejected(rejection)
    }
    guard paragraphIndex >= 0, paragraphIndex < model.document.count else {
      return .rejected(.invalidRange)
    }
    guard let context = tableContext(in: model, forTableAt: paragraphIndex) else {
      return .rejected(.unsupportedContext)
    }
    guard sourceColumn >= 0, sourceColumn < context.columnCount,
      destinationColumn >= 0, destinationColumn < context.columnCount
    else {
      return .rejected(.invalidRange)
    }
    if sourceColumn == destinationColumn {
      return .rejected(.noChange)
    }
    var alignments = context.alignments
    let movedAlignment = alignments.remove(at: sourceColumn)
    alignments.insert(movedAlignment, at: destinationColumn)
    var updatedWidths = context.columnWidths
    if var widths = updatedWidths {
      let movedWidth = widths.remove(at: sourceColumn)
      widths.insert(movedWidth, at: destinationColumn)
      updatedWidths = widths.contains(where: { $0 != nil }) ? widths : nil
    }
    let paragraphs = model.document.paragraphs
    let isCaretInTable =
      model.caret.paragraph >= context.startParagraph
      && model.caret.paragraph <= context.endParagraph
      && model.caret.paragraph != context.delimiterParagraph
    let caretParagraphIndex = isCaretInTable ? model.caret.paragraph : context.startParagraph
    let targetCaretColumn: Int
    let innerOffset: Int
    if isCaretInTable, let caretContext = tableContext(in: model, at: model.caret) {
      let oldCol = caretContext.coordinate.columnIndex
      innerOffset = offsetWithinCell(
        in: paragraphs[caretParagraphIndex].content.text, offset: model.caret.offset,
        column: oldCol)
      if oldCol == sourceColumn {
        targetCaretColumn = destinationColumn
      } else if sourceColumn < destinationColumn, oldCol > sourceColumn,
        oldCol <= destinationColumn
      {
        targetCaretColumn = oldCol - 1
      } else if destinationColumn < sourceColumn, oldCol >= destinationColumn,
        oldCol < sourceColumn
      {
        targetCaretColumn = oldCol + 1
      } else {
        targetCaretColumn = oldCol
      }
    } else {
      targetCaretColumn = destinationColumn
      innerOffset = 0
    }
    var operations: [Operation] = []
    var caretOffset = 0
    for index in context.startParagraph...context.endParagraph {
      let paragraph = paragraphs[index]
      if index == context.delimiterParagraph {
        let delimiter = delimiterContent(
          alignments: alignments,
          columnWidths: updatedWidths,
          quote: context.quote,
          preservingMetadataFrom: paragraph.content)
        operations.append(.setContent(id: paragraph.id, content: delimiter))
        continue
      }
      var cells = extractCells(from: paragraph.content, columnCount: context.columnCount)
      let movedCell = cells.remove(at: sourceColumn)
      cells.insert(movedCell, at: destinationColumn)
      let updated = buildRow(
        cells: cells, block: paragraph.content.block, preservingMetadataFrom: paragraph.content)
      operations.append(.setContent(id: paragraph.id, content: updated))
      if index == caretParagraphIndex {
        caretOffset = cellOffset(
          in: updated.text, column: targetCaretColumn, innerOffset: innerOffset)
      }
    }
    let caretAfter = ModelPosition(id: paragraphs[caretParagraphIndex].id, offset: caretOffset)
    return model.run(operations, origin: .command, caretAfter: caretAfter) != nil
      ? .applied : .rejected(.invalidRange)
  }

  public static func readCellRect(
    in model: EditorModel,
    tableStartParagraph: Int,
    rowRange: ClosedRange<Int>,
    columnRange: ClosedRange<Int>
  ) -> (rows: [[String]], alignments: [TableAlignment], includesHeader: Bool)? {
    let paragraphs = model.document.paragraphs
    guard tableStartParagraph >= 0, tableStartParagraph < paragraphs.count,
      paragraphs[tableStartParagraph].content.block.kind == .tableHeader,
      let context = tableContext(
        in: model, at: TextPosition(paragraph: tableStartParagraph, offset: 0))
    else {
      return nil
    }
    guard rowRange.lowerBound >= 0, rowRange.upperBound < context.rowCount,
      columnRange.lowerBound >= 0, columnRange.upperBound < context.columnCount
    else {
      return nil
    }
    var rows: [[String]] = []
    rows.reserveCapacity(rowRange.count)
    for rowIndex in rowRange {
      let paragraph = paragraphs[context.paragraphIndex(forRow: rowIndex)]
      let cells = extractCells(from: paragraph.content, columnCount: context.columnCount)
      let values = columnRange.map { col in
        String(decoding: cells[col].text, as: UTF16.self)
      }
      rows.append(values)
    }
    let alignments = Array(context.alignments[columnRange])
    return (rows: rows, alignments: alignments, includesHeader: rowRange.lowerBound == 0)
  }

  @discardableResult
  public static func clearCellRect(
    in model: EditorModel,
    tableStartParagraph: Int,
    rowRange: ClosedRange<Int>,
    columnRange: ClosedRange<Int>,
    isReadOnly: Bool = false
  ) -> EditorCommandOutcome {
    if let rejection = guardEditable(model: model, isReadOnly: isReadOnly) {
      return .rejected(rejection)
    }
    let paragraphs = model.document.paragraphs
    guard tableStartParagraph >= 0, tableStartParagraph < paragraphs.count else {
      return .rejected(.invalidRange)
    }
    guard paragraphs[tableStartParagraph].content.block.kind == .tableHeader,
      let context = tableContext(
        in: model, at: TextPosition(paragraph: tableStartParagraph, offset: 0))
    else {
      return .rejected(.unsupportedContext)
    }
    guard rowRange.lowerBound >= 0, rowRange.upperBound < context.rowCount,
      columnRange.lowerBound >= 0, columnRange.upperBound < context.columnCount
    else {
      return .rejected(.invalidRange)
    }
    var operations: [Operation] = []
    var caretParagraphID = paragraphs[context.paragraphIndex(forRow: rowRange.lowerBound)].id
    var caretOffset = 0
    for rowIndex in rowRange {
      let paragraphIndex = context.paragraphIndex(forRow: rowIndex)
      let paragraph = paragraphs[paragraphIndex]
      var cells = extractCells(from: paragraph.content, columnCount: context.columnCount)
      for col in columnRange {
        cells[col] = CellData(text: [])
      }
      let updated = buildRow(
        cells: cells, block: paragraph.content.block, preservingMetadataFrom: paragraph.content)
      if rowIndex == rowRange.lowerBound {
        caretParagraphID = paragraph.id
        caretOffset = cellStartOffset(in: updated.text, column: columnRange.lowerBound)
      }
      if updated != paragraph.content {
        operations.append(.setContent(id: paragraph.id, content: updated))
      }
    }
    if operations.isEmpty {
      return .rejected(.noChange)
    }
    let caretAfter = ModelPosition(id: caretParagraphID, offset: caretOffset)
    return model.run(operations, origin: .command, caretAfter: caretAfter) != nil
      ? .applied : .rejected(.invalidRange)
  }

  public static func readCells(
    in model: EditorModel,
    at position: TextPosition? = nil,
    rowCount: Int,
    columnCount: Int
  ) -> [[String]]? {
    guard case .success(let targetPosition) = resolvePosition(position, in: model) else {
      return nil
    }
    return readCellsResolved(
      in: model, at: targetPosition, rowCount: rowCount, columnCount: columnCount)
  }

  public static func readCells(
    in model: EditorModel,
    at anchor: EditorInsertionAnchor,
    documentID: UUID? = nil,
    rowCount: Int,
    columnCount: Int
  ) -> [[String]]? {
    guard
      case .success(let targetPosition) = resolveAnchor(
        anchor, documentID: documentID, in: model, isReadOnly: false, checksEditability: false)
    else {
      return nil
    }
    return readCellsResolved(
      in: model, at: targetPosition, rowCount: rowCount, columnCount: columnCount)
  }

  @discardableResult
  public static func insertRowAbove(
    in model: EditorModel,
    isReadOnly: Bool = false
  ) -> EditorCommandOutcome {
    if let rejection = guardEditable(model: model, isReadOnly: isReadOnly) {
      return .rejected(rejection)
    }
    guard let context = tableContext(in: model, at: model.caret), !context.coordinate.isHeader
    else {
      return .rejected(.unsupportedContext)
    }
    let paragraphIndex = context.paragraphIndex(forRow: context.coordinate.rowIndex)
    let afterID = model.document.paragraphs[paragraphIndex - 1].id
    let newRowID = model.document.allocateID()
    let empty = emptyRow(columns: context.columnCount, quote: context.quote)
    let operations: [Operation] = [
      .insertParagraphs(afterID: afterID, items: [ParagraphItem(id: newRowID, content: empty)])
    ]
    let caretAfter = ModelPosition(id: newRowID, offset: context.coordinate.columnIndex)
    return model.run(operations, origin: .command, caretAfter: caretAfter) != nil
      ? .applied : .rejected(.invalidRange)
  }

  @discardableResult
  public static func insertRowBelow(
    in model: EditorModel,
    isReadOnly: Bool = false
  ) -> EditorCommandOutcome {
    if let rejection = guardEditable(model: model, isReadOnly: isReadOnly) {
      return .rejected(rejection)
    }
    guard let context = tableContext(in: model, at: model.caret) else {
      return .rejected(.unsupportedContext)
    }
    let anchorParagraph =
      context.coordinate.isHeader
      ? context.delimiterParagraph
      : context.paragraphIndex(forRow: context.coordinate.rowIndex)
    let afterID = model.document.paragraphs[anchorParagraph].id
    let newRowID = model.document.allocateID()
    let empty = emptyRow(columns: context.columnCount, quote: context.quote)
    let operations: [Operation] = [
      .insertParagraphs(afterID: afterID, items: [ParagraphItem(id: newRowID, content: empty)])
    ]
    let caretAfter = ModelPosition(id: newRowID, offset: context.coordinate.columnIndex)
    return model.run(operations, origin: .command, caretAfter: caretAfter) != nil
      ? .applied : .rejected(.invalidRange)
  }

  @discardableResult
  public static func deleteRow(
    in model: EditorModel,
    isReadOnly: Bool = false
  ) -> EditorCommandOutcome {
    if let rejection = guardEditable(model: model, isReadOnly: isReadOnly) {
      return .rejected(rejection)
    }
    guard let context = tableContext(in: model, at: model.caret), !context.coordinate.isHeader
    else {
      return .rejected(.unsupportedContext)
    }
    let paragraphs = model.document.paragraphs
    let paragraphIndex = context.paragraphIndex(forRow: context.coordinate.rowIndex)
    let targetParagraphIndex: Int
    if paragraphIndex + 1 <= context.endParagraph {
      targetParagraphIndex = paragraphIndex + 1
    } else if paragraphIndex - 1 >= context.startParagraph + 2 {
      targetParagraphIndex = paragraphIndex - 1
    } else {
      targetParagraphIndex = context.startParagraph
    }
    let targetParagraph = paragraphs[targetParagraphIndex]
    let targetOffset = cellStartOffset(
      in: targetParagraph.content.text, column: context.coordinate.columnIndex)
    let operations: [Operation] = [.removeParagraphs(ids: [paragraphs[paragraphIndex].id])]
    let caretAfter = ModelPosition(id: targetParagraph.id, offset: targetOffset)
    return model.run(operations, origin: .command, caretAfter: caretAfter) != nil
      ? .applied : .rejected(.invalidRange)
  }

  @discardableResult
  public static func moveRowUp(
    in model: EditorModel,
    isReadOnly: Bool = false
  ) -> EditorCommandOutcome {
    if let rejection = guardEditable(model: model, isReadOnly: isReadOnly) {
      return .rejected(rejection)
    }
    guard let context = tableContext(in: model, at: model.caret), !context.coordinate.isHeader
    else {
      return .rejected(.unsupportedContext)
    }
    guard context.coordinate.rowIndex > 1 else {
      return .rejected(.noChange)
    }
    let paragraphs = model.document.paragraphs
    let currentIndex = context.paragraphIndex(forRow: context.coordinate.rowIndex)
    let previousIndex = currentIndex - 1
    let currentParagraph = paragraphs[currentIndex]
    let previousParagraph = paragraphs[previousIndex]
    let innerOffset = offsetWithinCell(
      in: currentParagraph.content.text, offset: model.caret.offset,
      column: context.coordinate.columnIndex)
    let caretOffset = cellOffset(
      in: currentParagraph.content.text, column: context.coordinate.columnIndex,
      innerOffset: innerOffset)
    let operations: [Operation] = [
      .setContent(id: previousParagraph.id, content: currentParagraph.content),
      .setContent(id: currentParagraph.id, content: previousParagraph.content),
    ]
    let caretAfter = ModelPosition(id: previousParagraph.id, offset: caretOffset)
    return model.run(operations, origin: .command, caretAfter: caretAfter) != nil
      ? .applied : .rejected(.invalidRange)
  }

  @discardableResult
  public static func moveRowDown(
    in model: EditorModel,
    isReadOnly: Bool = false
  ) -> EditorCommandOutcome {
    if let rejection = guardEditable(model: model, isReadOnly: isReadOnly) {
      return .rejected(rejection)
    }
    guard let context = tableContext(in: model, at: model.caret), !context.coordinate.isHeader
    else {
      return .rejected(.unsupportedContext)
    }
    guard context.coordinate.rowIndex + 1 < context.rowCount else {
      return .rejected(.noChange)
    }
    let paragraphs = model.document.paragraphs
    let currentIndex = context.paragraphIndex(forRow: context.coordinate.rowIndex)
    let nextIndex = currentIndex + 1
    let currentParagraph = paragraphs[currentIndex]
    let nextParagraph = paragraphs[nextIndex]
    let innerOffset = offsetWithinCell(
      in: currentParagraph.content.text, offset: model.caret.offset,
      column: context.coordinate.columnIndex)
    let caretOffset = cellOffset(
      in: currentParagraph.content.text, column: context.coordinate.columnIndex,
      innerOffset: innerOffset)
    let operations: [Operation] = [
      .setContent(id: nextParagraph.id, content: currentParagraph.content),
      .setContent(id: currentParagraph.id, content: nextParagraph.content),
    ]
    let caretAfter = ModelPosition(id: nextParagraph.id, offset: caretOffset)
    return model.run(operations, origin: .command, caretAfter: caretAfter) != nil
      ? .applied : .rejected(.invalidRange)
  }

  @discardableResult
  public static func insertColumnLeft(
    in model: EditorModel,
    isReadOnly: Bool = false
  ) -> EditorCommandOutcome {
    insertColumn(atOffset: 0, in: model, isReadOnly: isReadOnly)
  }

  @discardableResult
  public static func insertColumnRight(
    in model: EditorModel,
    isReadOnly: Bool = false
  ) -> EditorCommandOutcome {
    insertColumn(atOffset: 1, in: model, isReadOnly: isReadOnly)
  }

  @discardableResult
  public static func deleteColumn(
    in model: EditorModel,
    isReadOnly: Bool = false
  ) -> EditorCommandOutcome {
    if let rejection = guardEditable(model: model, isReadOnly: isReadOnly) {
      return .rejected(rejection)
    }
    guard let context = tableContext(in: model, at: model.caret) else {
      return .rejected(.unsupportedContext)
    }
    guard context.columnCount > 1 else {
      return .rejected(.unsupportedContext)
    }
    let removeIndex = context.coordinate.columnIndex
    var alignments = context.alignments
    alignments.remove(at: removeIndex)
    var updatedWidths = context.columnWidths
    if var widths = updatedWidths {
      widths.remove(at: removeIndex)
      updatedWidths = widths.contains(where: { $0 != nil }) ? widths : nil
    }
    let targetColumn = min(removeIndex, alignments.count - 1)
    let currentParagraphIndex = context.paragraphIndex(forRow: context.coordinate.rowIndex)
    let paragraphs = model.document.paragraphs
    var operations: [Operation] = []
    var caretOffset = 0
    for index in context.startParagraph...context.endParagraph {
      let paragraph = paragraphs[index]
      if index == context.delimiterParagraph {
        let delimiter = delimiterContent(
          alignments: alignments,
          columnWidths: updatedWidths,
          quote: context.quote,
          preservingMetadataFrom: paragraph.content)
        operations.append(.setContent(id: paragraph.id, content: delimiter))
        continue
      }
      var cells = extractCells(from: paragraph.content, columnCount: context.columnCount)
      cells.remove(at: removeIndex)
      let updated = buildRow(
        cells: cells, block: paragraph.content.block, preservingMetadataFrom: paragraph.content)
      operations.append(.setContent(id: paragraph.id, content: updated))
      if index == currentParagraphIndex {
        caretOffset = cellStartOffset(in: updated.text, column: targetColumn)
      }
    }
    let caretAfter = ModelPosition(id: paragraphs[currentParagraphIndex].id, offset: caretOffset)
    return model.run(operations, origin: .command, caretAfter: caretAfter) != nil
      ? .applied : .rejected(.invalidRange)
  }

  @discardableResult
  public static func moveColumnLeft(
    in model: EditorModel,
    isReadOnly: Bool = false
  ) -> EditorCommandOutcome {
    moveColumn(delta: -1, in: model, isReadOnly: isReadOnly)
  }

  @discardableResult
  public static func moveColumnRight(
    in model: EditorModel,
    isReadOnly: Bool = false
  ) -> EditorCommandOutcome {
    moveColumn(delta: 1, in: model, isReadOnly: isReadOnly)
  }

  @discardableResult
  public static func setAlignment(
    _ alignment: TableAlignment,
    at columnIndex: Int? = nil,
    in model: EditorModel,
    isReadOnly: Bool = false
  ) -> EditorCommandOutcome {
    if let rejection = guardEditable(model: model, isReadOnly: isReadOnly) {
      return .rejected(rejection)
    }
    guard let context = tableContext(in: model, at: model.caret) else {
      return .rejected(.unsupportedContext)
    }
    let targetColumn = columnIndex ?? context.coordinate.columnIndex
    guard targetColumn >= 0, targetColumn < context.columnCount else {
      return .rejected(.invalidRange)
    }
    var alignments = context.alignments
    if alignments[targetColumn] == alignment {
      return .rejected(.noChange)
    }
    alignments[targetColumn] = alignment
    let delimiterParagraph = model.document.paragraphs[context.delimiterParagraph]
    let updated = delimiterContent(
      alignments: alignments,
      columnWidths: context.columnWidths,
      quote: context.quote,
      preservingMetadataFrom: delimiterParagraph.content)
    let currentParagraph = model.document.paragraphs[model.caret.paragraph]
    let caretAfter = ModelPosition(id: currentParagraph.id, offset: model.caret.offset)
    return model.run(
      [.setContent(id: delimiterParagraph.id, content: updated)],
      origin: .command, caretAfter: caretAfter) != nil
      ? .applied : .rejected(.invalidRange)
  }

  @discardableResult
  public static func deleteTable(
    in model: EditorModel,
    isReadOnly: Bool = false
  ) -> EditorCommandOutcome {
    if let rejection = guardEditable(model: model, isReadOnly: isReadOnly) {
      return .rejected(rejection)
    }
    guard let range = tableParagraphRange(in: model, at: model.caret) else {
      return .rejected(.unsupportedContext)
    }
    let paragraphs = model.document.paragraphs
    if range.lowerBound == 0, range.upperBound == paragraphs.count - 1 {
      let first = paragraphs[0]
      var empty = LineContent()
      empty.hasLeadingBOM = first.content.hasLeadingBOM
      var operations: [Operation] = [.setContent(id: first.id, content: empty)]
      if paragraphs.count > 1 {
        operations.append(.removeParagraphs(ids: Array(paragraphs.dropFirst().map(\.id))))
      }
      return model.run(
        operations, origin: .command, caretAfter: ModelPosition(id: first.id, offset: 0)) != nil
        ? .applied : .rejected(.invalidRange)
    }
    let tableQuote = paragraphs[range.lowerBound].content.block.quote
    let removing = Array(paragraphs[range])
    var operations: [Operation] = [.removeParagraphs(ids: removing.map(\.id))]
    if let bomOperation = EditorBlockBoundary.leadingBOMTransferOperation(
      removing: range, in: paragraphs)
    {
      operations.append(bomOperation)
    }
    if tableQuote == 0,
      let quoteSeparator = EditorBlockBoundary.postDeleteQuoteSeparatorOperation(
        removing: range, in: paragraphs, document: model.document)
    {
      operations.append(quoteSeparator)
    }
    let caretAfter: ModelPosition
    if range.upperBound + 1 < paragraphs.count {
      let next = paragraphs[range.upperBound + 1]
      caretAfter = ModelPosition(id: next.id, offset: 0)
    } else {
      var previousIndex = range.lowerBound - 1
      if case .tableDelimiter = paragraphs[previousIndex].content.block.kind, previousIndex > 0 {
        previousIndex -= 1
      }
      let previous = paragraphs[previousIndex]
      caretAfter = ModelPosition(id: previous.id, offset: previous.length)
    }
    return model.run(operations, origin: .command, caretAfter: caretAfter) != nil
      ? .applied : .rejected(.invalidRange)
  }

  public static func planPaste(
    _ rows: [[String]],
    at position: TextPosition? = nil,
    newlineMode: EditorTableCellNewlineMode = .reject,
    in model: EditorModel,
    isReadOnly: Bool = false
  ) -> EditorTablePastePlan {
    let rowCount = rows.count
    let columnCount = rows.map(\.count).max() ?? 0
    let hasUnsupportedNewlines = hasUnsupportedCellNewlines(in: rows, newlineMode: newlineMode)
    if let rejection = guardEditable(model: model, isReadOnly: isReadOnly) {
      let target: EditorTablePastePlan.Target
      let requiredAdditionalRows: Int
      let requiredAdditionalColumns: Int
      if case .success(let targetPosition) = resolvePosition(position, in: model),
        let context = tableContext(in: model, at: targetPosition)
      {
        target = .existingTable(context.coordinate)
        requiredAdditionalRows = max(0, context.coordinate.rowIndex + rowCount - context.rowCount)
        requiredAdditionalColumns = max(
          0, context.coordinate.columnIndex + columnCount - context.columnCount)
      } else {
        target = .newTable
        requiredAdditionalRows = 0
        requiredAdditionalColumns = 0
      }
      return EditorTablePastePlan(
        target: target,
        rowCount: rowCount,
        columnCount: columnCount,
        requiredAdditionalRows: requiredAdditionalRows,
        requiredAdditionalColumns: requiredAdditionalColumns,
        hasUnsupportedNewlines: hasUnsupportedNewlines,
        rejection: rejection)
    }
    switch resolvePosition(position, in: model) {
    case .failure(let rejection):
      return EditorTablePastePlan(
        target: .newTable,
        rowCount: rowCount,
        columnCount: columnCount,
        requiredAdditionalRows: 0,
        requiredAdditionalColumns: 0,
        hasUnsupportedNewlines: hasUnsupportedNewlines,
        rejection: rejection)
    case .success(let targetPosition):
      return planPasteResolved(
        rows,
        at: targetPosition,
        newlineMode: newlineMode,
        in: model,
        isReadOnly: isReadOnly)
    }
  }

  public static func planPaste(
    _ rows: [[String]],
    at anchor: EditorInsertionAnchor,
    documentID: UUID? = nil,
    newlineMode: EditorTableCellNewlineMode = .reject,
    in model: EditorModel,
    isReadOnly: Bool = false
  ) -> EditorTablePastePlan {
    let rowCount = rows.count
    let columnCount = rows.map(\.count).max() ?? 0
    let hasUnsupportedNewlines = hasUnsupportedCellNewlines(in: rows, newlineMode: newlineMode)
    switch resolveAnchor(
      anchor, documentID: documentID, in: model, isReadOnly: isReadOnly, checksEditability: true)
    {
    case .failure(let rejection):
      return EditorTablePastePlan(
        target: .newTable,
        rowCount: rowCount,
        columnCount: columnCount,
        requiredAdditionalRows: 0,
        requiredAdditionalColumns: 0,
        hasUnsupportedNewlines: hasUnsupportedNewlines,
        rejection: rejection)
    case .success(let targetPosition):
      return planPasteResolved(
        rows,
        at: targetPosition,
        newlineMode: newlineMode,
        in: model,
        isReadOnly: isReadOnly)
    }
  }

  @discardableResult
  public static func paste(
    _ rows: [[String]],
    at position: TextPosition? = nil,
    hasHeaderRow: Bool = true,
    newlineMode: EditorTableCellNewlineMode = .reject,
    in model: EditorModel,
    isReadOnly: Bool = false
  ) -> EditorCommandOutcome {
    let plan = planPaste(
      rows,
      at: position,
      newlineMode: newlineMode,
      in: model,
      isReadOnly: isReadOnly)
    if let rejection = plan.rejection {
      return .rejected(rejection)
    }
    guard case .success(let targetPosition) = resolvePosition(position, in: model) else {
      return .rejected(.invalidRange)
    }
    return applyPaste(
      rows,
      plan: plan,
      at: targetPosition,
      hasHeaderRow: hasHeaderRow,
      newlineMode: newlineMode,
      in: model)
  }

  @discardableResult
  public static func paste(
    _ rows: [[String]],
    at anchor: EditorInsertionAnchor,
    documentID: UUID? = nil,
    hasHeaderRow: Bool = true,
    newlineMode: EditorTableCellNewlineMode = .reject,
    in model: EditorModel,
    isReadOnly: Bool = false
  ) -> EditorCommandOutcome {
    let plan = planPaste(
      rows,
      at: anchor,
      documentID: documentID,
      newlineMode: newlineMode,
      in: model,
      isReadOnly: isReadOnly)
    if let rejection = plan.rejection {
      return .rejected(rejection)
    }
    guard
      case .success(let targetPosition) = resolveAnchor(
        anchor, documentID: documentID, in: model, isReadOnly: isReadOnly, checksEditability: true)
    else {
      return .rejected(.invalidRange)
    }
    return applyPaste(
      rows,
      plan: plan,
      at: targetPosition,
      hasHeaderRow: hasHeaderRow,
      newlineMode: newlineMode,
      in: model)
  }

  // MARK: - Private methods

  private static func guardEditable(
    model: EditorModel,
    isReadOnly: Bool
  ) -> EditorCommandRejection? {
    if isReadOnly { return .readOnly }
    if model.marked != nil { return .composing }
    return nil
  }

  private static func resolvePosition(
    _ position: TextPosition?,
    in model: EditorModel
  ) -> Result<TextPosition, EditorCommandRejection> {
    guard let position else { return .success(model.caret) }
    let paragraphs = model.document.paragraphs
    guard position.paragraph >= 0, position.paragraph < paragraphs.count else {
      return .failure(.invalidRange)
    }
    let length = paragraphs[position.paragraph].content.text.count
    guard position.offset >= 0, position.offset <= length else {
      return .failure(.invalidRange)
    }
    return .success(position)
  }

  private static func resolveAnchor(
    _ anchor: EditorInsertionAnchor,
    documentID: UUID?,
    in model: EditorModel,
    isReadOnly: Bool,
    checksEditability: Bool
  ) -> Result<TextPosition, EditorCommandRejection> {
    if checksEditability, isReadOnly { return .failure(.readOnly) }
    if let documentID, documentID != anchor.documentID {
      return .failure(.inactiveDocument)
    }
    if checksEditability, model.marked != nil || anchor.isComposingAtCapture {
      return .failure(.composing)
    }
    guard let startParagraph = model.document.paragraph(withID: anchor.paragraphID) else {
      return .failure(.invalidRange)
    }
    guard anchor.revision == model.revision else {
      return .failure(.staleRevision)
    }
    let startModelPosition = ModelPosition(
      id: startParagraph.id,
      offset: clampedOffset(anchor.offset, in: startParagraph))
    let resolvedModelPosition: ModelPosition
    if let endID = anchor.selectionEndParagraphID, let endOffset = anchor.selectionEndOffset {
      guard let endParagraph = model.document.paragraph(withID: endID) else {
        return .failure(.invalidRange)
      }
      let endModelPosition = ModelPosition(
        id: endParagraph.id,
        offset: clampedOffset(endOffset, in: endParagraph))
      resolvedModelPosition = Edits.ordered(model.document, startModelPosition, endModelPosition).0
    } else if anchor.selectionEndParagraphID != nil {
      return .failure(.invalidRange)
    } else {
      resolvedModelPosition = startModelPosition
    }
    let paragraphIndex = model.document.indexOf(resolvedModelPosition.id)
    guard paragraphIndex >= 0, paragraphIndex < model.document.paragraphs.count else {
      return .failure(.invalidRange)
    }
    return .success(TextPosition(paragraph: paragraphIndex, offset: resolvedModelPosition.offset))
  }

  private static func clampedOffset(_ offset: Int, in paragraph: Paragraph) -> Int {
    let text = paragraph.content.text
    var clamped = min(max(0, offset), text.count)
    if clamped > 0, clamped < text.count, UTF16.isTrailSurrogate(text[clamped]) {
      clamped -= 1
    }
    return clamped
  }

  private static func readCellsResolved(
    in model: EditorModel,
    at position: TextPosition,
    rowCount: Int,
    columnCount: Int
  ) -> [[String]]? {
    guard rowCount >= 0, columnCount >= 0 else { return nil }
    guard let context = tableContext(in: model, at: position) else { return nil }
    if rowCount == 0 || columnCount == 0 { return [] }
    let paragraphs = model.document.paragraphs
    let startRow = context.coordinate.rowIndex
    let startColumn = context.coordinate.columnIndex
    var result: [[String]] = []
    result.reserveCapacity(rowCount)
    for rowOffset in 0..<rowCount {
      let targetRow = startRow + rowOffset
      guard targetRow < context.rowCount else {
        result.append([String](repeating: "", count: columnCount))
        continue
      }
      let paragraph = paragraphs[context.paragraphIndex(forRow: targetRow)]
      let cells = extractCells(from: paragraph.content, columnCount: context.columnCount)
      var rowValues: [String] = []
      rowValues.reserveCapacity(columnCount)
      for columnOffset in 0..<columnCount {
        let targetColumn = startColumn + columnOffset
        if targetColumn < context.columnCount {
          rowValues.append(String(decoding: cells[targetColumn].text, as: UTF16.self))
        } else {
          rowValues.append("")
        }
      }
      result.append(rowValues)
    }
    return result
  }

  private static func hasUnsupportedCellNewlines(
    in rows: [[String]],
    newlineMode: EditorTableCellNewlineMode
  ) -> Bool {
    guard newlineMode == .reject else { return false }
    return rows.contains { row in
      row.contains { cell in cell.contains("\n") || cell.contains("\r") }
    }
  }

  private static func planPasteResolved(
    _ rows: [[String]],
    at targetPosition: TextPosition,
    newlineMode: EditorTableCellNewlineMode,
    in model: EditorModel,
    isReadOnly: Bool
  ) -> EditorTablePastePlan {
    let rowCount = rows.count
    let columnCount = rows.map(\.count).max() ?? 0
    let hasUnsupportedNewlines = hasUnsupportedCellNewlines(in: rows, newlineMode: newlineMode)
    let context = tableContext(in: model, at: targetPosition)
    let target: EditorTablePastePlan.Target
    let requiredAdditionalRows: Int
    let requiredAdditionalColumns: Int
    if let context {
      target = .existingTable(context.coordinate)
      requiredAdditionalRows = max(0, context.coordinate.rowIndex + rowCount - context.rowCount)
      requiredAdditionalColumns = max(
        0, context.coordinate.columnIndex + columnCount - context.columnCount)
    } else {
      target = .newTable
      requiredAdditionalRows = 0
      requiredAdditionalColumns = 0
    }
    let rejection = pasteRejection(
      model: model,
      at: targetPosition,
      isReadOnly: isReadOnly,
      rowCount: rowCount,
      columnCount: columnCount,
      hasUnsupportedNewlines: hasUnsupportedNewlines,
      hasExistingTable: context != nil)
    return EditorTablePastePlan(
      target: target,
      rowCount: rowCount,
      columnCount: columnCount,
      requiredAdditionalRows: requiredAdditionalRows,
      requiredAdditionalColumns: requiredAdditionalColumns,
      hasUnsupportedNewlines: hasUnsupportedNewlines,
      rejection: rejection)
  }

  private static func applyPaste(
    _ rows: [[String]],
    plan: EditorTablePastePlan,
    at targetPosition: TextPosition,
    hasHeaderRow: Bool,
    newlineMode: EditorTableCellNewlineMode,
    in model: EditorModel
  ) -> EditorCommandOutcome {
    let normalized = normalizedMatrix(rows, columnCount: plan.columnCount)
    switch plan.target {
    case .newTable:
      return insertNewTable(
        from: normalized,
        columnCount: plan.columnCount,
        at: targetPosition,
        hasHeaderRow: hasHeaderRow,
        newlineMode: newlineMode,
        in: model)
    case .existingTable:
      guard let context = tableContext(in: model, at: targetPosition) else {
        return .rejected(.unsupportedContext)
      }
      return pasteIntoExistingTable(
        normalized,
        columnCount: plan.columnCount,
        context: context,
        newlineMode: newlineMode,
        in: model)
    }
  }

  private static func pasteRejection(
    model: EditorModel,
    at targetPosition: TextPosition,
    isReadOnly: Bool,
    rowCount: Int,
    columnCount: Int,
    hasUnsupportedNewlines: Bool,
    hasExistingTable: Bool
  ) -> EditorCommandRejection? {
    if let rejection = guardEditable(model: model, isReadOnly: isReadOnly) {
      return rejection
    }
    if rowCount == 0 || columnCount == 0 {
      return .noChange
    }
    if hasUnsupportedNewlines {
      return .unsupportedContext
    }
    if !hasExistingTable {
      let content = model.document.paragraphs[targetPosition.paragraph].content
      if content.block.kind.isTable || content.block.kind.isVerbatim
        || content.isAutomaticFormattingDisabled
      {
        return .unsupportedContext
      }
    }
    return nil
  }

  private static func tableContext(
    in model: EditorModel,
    forTableAt paragraphIndex: Int
  ) -> TableContext? {
    let paragraphs = model.document.paragraphs
    guard paragraphIndex >= 0, paragraphIndex < paragraphs.count else { return nil }
    let block = paragraphs[paragraphIndex].content.block
    if block.kind.isTableCells {
      return tableContext(in: model, at: TextPosition(paragraph: paragraphIndex, offset: 0))
    }
    if case .tableDelimiter = block.kind, paragraphIndex > 0,
      paragraphs[paragraphIndex - 1].content.block.kind == .tableHeader,
      paragraphs[paragraphIndex - 1].content.block.quote == block.quote
    {
      return tableContext(in: model, at: TextPosition(paragraph: paragraphIndex - 1, offset: 0))
    }
    return nil
  }

  private static func tableContext(
    in model: EditorModel,
    at position: TextPosition
  ) -> TableContext? {
    let paragraphs = model.document.paragraphs
    guard position.paragraph >= 0, position.paragraph < paragraphs.count else { return nil }
    let current = paragraphs[position.paragraph].content
    guard current.block.kind.isTableCells else { return nil }
    let quote = current.block.quote
    let startParagraph: Int
    switch current.block.kind {
    case .tableHeader:
      startParagraph = position.paragraph
    case .tableRow:
      var cursor = position.paragraph
      while cursor > 0,
        paragraphs[cursor].content.block.kind == .tableRow,
        paragraphs[cursor].content.block.quote == quote
      {
        cursor -= 1
      }
      guard cursor > 0,
        case .tableDelimiter = paragraphs[cursor].content.block.kind,
        paragraphs[cursor].content.block.quote == quote,
        paragraphs[cursor - 1].content.block.kind == .tableHeader,
        paragraphs[cursor - 1].content.block.quote == quote
      else {
        return nil
      }
      startParagraph = cursor - 1
    default:
      return nil
    }
    let delimiterIndex = startParagraph + 1
    guard delimiterIndex < paragraphs.count,
      case .tableDelimiter(let rawAlignments) = paragraphs[delimiterIndex].content.block.kind,
      paragraphs[delimiterIndex].content.block.quote == quote
    else {
      return nil
    }
    var endParagraph = delimiterIndex
    while endParagraph + 1 < paragraphs.count,
      paragraphs[endParagraph + 1].content.block.kind == .tableRow,
      paragraphs[endParagraph + 1].content.block.quote == quote
    {
      endParagraph += 1
    }
    let headerColumns = TableCellLayout.cellRanges(paragraphs[startParagraph].content.text).count
    let columnCount = max(1, headerColumns)
    var alignments = Array(rawAlignments.prefix(columnCount))
    while alignments.count < columnCount { alignments.append(.none) }
    let columnWidths = alignedColumnWidths(
      paragraphs[delimiterIndex].content.block.tableColumnWidths, columnCount: columnCount)
    let isHeader = position.paragraph == startParagraph
    let rowIndex = isHeader ? 0 : position.paragraph - startParagraph - 1
    let rowCount = endParagraph - startParagraph
    let ranges = TableCellLayout.cellRanges(current.text)
    let rawColumn =
      ranges.firstIndex { $0.lowerBound <= position.offset && position.offset <= $0.upperBound }
      ?? 0
    let columnIndex = min(max(rawColumn, 0), columnCount - 1)
    let coordinate = EditorTableCellCoordinate(
      tableStartParagraph: startParagraph,
      tableEndParagraph: endParagraph,
      rowIndex: rowIndex,
      columnIndex: columnIndex,
      rowCount: rowCount,
      columnCount: columnCount,
      isHeader: isHeader)
    return TableContext(
      startParagraph: startParagraph,
      endParagraph: endParagraph,
      quote: quote,
      alignments: alignments,
      columnWidths: columnWidths,
      coordinate: coordinate)
  }

  private static func alignedColumnWidths(
    _ rawWidths: [Double?]?,
    columnCount: Int
  ) -> [Double?]? {
    guard let rawWidths, !rawWidths.isEmpty else { return nil }
    var adjusted = Array(rawWidths.prefix(columnCount))
    while adjusted.count < columnCount { adjusted.append(nil) }
    return adjusted.contains(where: { $0 != nil }) ? adjusted : nil
  }

  private static func delimiterContent(
    alignments: [TableAlignment],
    columnWidths: [Double?]?,
    quote: Int,
    preservingMetadataFrom source: LineContent
  ) -> LineContent {
    var delimiter = LineContent(
      block: BlockStyle(
        kind: .tableDelimiter(alignments: alignments),
        quote: quote,
        tableColumnWidths: columnWidths))
    delimiter.hasLeadingBOM = source.hasLeadingBOM
    delimiter.originalLineEnding = source.originalLineEnding
    return delimiter
  }

  private static func tableParagraphRange(
    in model: EditorModel,
    at position: TextPosition
  ) -> ClosedRange<Int>? {
    if let context = tableContext(in: model, at: position) {
      return context.startParagraph...context.endParagraph
    }
    let paragraphs = model.document.paragraphs
    guard position.paragraph >= 0, position.paragraph < paragraphs.count else { return nil }
    let current = paragraphs[position.paragraph].content
    guard case .tableDelimiter = current.block.kind else { return nil }
    let quote = current.block.quote
    let startParagraph = position.paragraph - 1
    guard startParagraph >= 0,
      paragraphs[startParagraph].content.block.kind == .tableHeader,
      paragraphs[startParagraph].content.block.quote == quote
    else {
      return nil
    }
    var endParagraph = position.paragraph
    while endParagraph + 1 < paragraphs.count,
      paragraphs[endParagraph + 1].content.block.kind == .tableRow,
      paragraphs[endParagraph + 1].content.block.quote == quote
    {
      endParagraph += 1
    }
    return startParagraph...endParagraph
  }

  private static func insertColumn(
    atOffset offset: Int,
    in model: EditorModel,
    isReadOnly: Bool
  ) -> EditorCommandOutcome {
    if let rejection = guardEditable(model: model, isReadOnly: isReadOnly) {
      return .rejected(rejection)
    }
    guard let context = tableContext(in: model, at: model.caret) else {
      return .rejected(.unsupportedContext)
    }
    let insertIndex = context.coordinate.columnIndex + offset
    var alignments = context.alignments
    alignments.insert(.none, at: insertIndex)
    var updatedWidths = context.columnWidths
    if var widths = updatedWidths {
      widths.insert(nil, at: insertIndex)
      updatedWidths = widths
    }
    let currentParagraphIndex = context.paragraphIndex(forRow: context.coordinate.rowIndex)
    let paragraphs = model.document.paragraphs
    var operations: [Operation] = []
    var caretOffset = 0
    for index in context.startParagraph...context.endParagraph {
      let paragraph = paragraphs[index]
      if index == context.delimiterParagraph {
        let delimiter = delimiterContent(
          alignments: alignments,
          columnWidths: updatedWidths,
          quote: context.quote,
          preservingMetadataFrom: paragraph.content)
        operations.append(.setContent(id: paragraph.id, content: delimiter))
        continue
      }
      var cells = extractCells(from: paragraph.content, columnCount: context.columnCount)
      cells.insert(CellData(text: [], spans: []), at: insertIndex)
      let updated = buildRow(
        cells: cells, block: paragraph.content.block, preservingMetadataFrom: paragraph.content)
      operations.append(.setContent(id: paragraph.id, content: updated))
      if index == currentParagraphIndex {
        caretOffset = cellStartOffset(in: updated.text, column: insertIndex)
      }
    }
    let caretAfter = ModelPosition(id: paragraphs[currentParagraphIndex].id, offset: caretOffset)
    return model.run(operations, origin: .command, caretAfter: caretAfter) != nil
      ? .applied : .rejected(.invalidRange)
  }

  private static func moveColumn(
    delta: Int,
    in model: EditorModel,
    isReadOnly: Bool
  ) -> EditorCommandOutcome {
    if let rejection = guardEditable(model: model, isReadOnly: isReadOnly) {
      return .rejected(rejection)
    }
    guard let context = tableContext(in: model, at: model.caret) else {
      return .rejected(.unsupportedContext)
    }
    let sourceColumn = context.coordinate.columnIndex
    let targetColumn = sourceColumn + delta
    guard targetColumn >= 0, targetColumn < context.columnCount else {
      return .rejected(.noChange)
    }
    var alignments = context.alignments
    alignments.swapAt(sourceColumn, targetColumn)
    var updatedWidths = context.columnWidths
    if var widths = updatedWidths {
      widths.swapAt(sourceColumn, targetColumn)
      updatedWidths = widths
    }
    let currentParagraphIndex = context.paragraphIndex(forRow: context.coordinate.rowIndex)
    let paragraphs = model.document.paragraphs
    let innerOffset = offsetWithinCell(
      in: paragraphs[currentParagraphIndex].content.text, offset: model.caret.offset,
      column: sourceColumn)
    var operations: [Operation] = []
    var caretOffset = 0
    for index in context.startParagraph...context.endParagraph {
      let paragraph = paragraphs[index]
      if index == context.delimiterParagraph {
        let delimiter = delimiterContent(
          alignments: alignments,
          columnWidths: updatedWidths,
          quote: context.quote,
          preservingMetadataFrom: paragraph.content)
        operations.append(.setContent(id: paragraph.id, content: delimiter))
        continue
      }
      var cells = extractCells(from: paragraph.content, columnCount: context.columnCount)
      cells.swapAt(sourceColumn, targetColumn)
      let updated = buildRow(
        cells: cells, block: paragraph.content.block, preservingMetadataFrom: paragraph.content)
      operations.append(.setContent(id: paragraph.id, content: updated))
      if index == currentParagraphIndex {
        caretOffset = cellOffset(
          in: updated.text, column: targetColumn, innerOffset: innerOffset)
      }
    }
    let caretAfter = ModelPosition(id: paragraphs[currentParagraphIndex].id, offset: caretOffset)
    return model.run(operations, origin: .command, caretAfter: caretAfter) != nil
      ? .applied : .rejected(.invalidRange)
  }

  private static func insertNewTable(
    from matrix: [[String]],
    columnCount: Int,
    at targetPosition: TextPosition,
    hasHeaderRow: Bool,
    newlineMode: EditorTableCellNewlineMode,
    in model: EditorModel
  ) -> EditorCommandOutcome {
    let paragraphs = model.document.paragraphs
    let targetIndex = targetPosition.paragraph
    let paragraph = paragraphs[targetIndex]
    let quote = paragraph.content.block.quote
    let previousContent = targetIndex > 0 ? paragraphs[targetIndex - 1].content : nil
    let hasBlankLineBefore =
      previousContent.map {
        $0.block.kind == .paragraph && $0.isEmpty && $0.block.quote <= quote
      } ?? true
    let isCurrentParagraphBlank =
      paragraph.content.block.kind == .paragraph && paragraph.content.isEmpty
    let isReusingCurrentParagraph = isCurrentParagraphBlank && hasBlankLineBefore
    let headerID = isReusingCurrentParagraph ? paragraph.id : model.document.allocateID()
    let headerCells: [CellData]
    let bodyRows: ArraySlice<[String]>
    if hasHeaderRow {
      headerCells = matrix[0].map { sanitizeCellData($0, newlineMode: newlineMode) }
      bodyRows = matrix.dropFirst()
    } else {
      headerCells = [CellData](repeating: CellData(text: []), count: columnCount)
      bodyRows = matrix[...]
    }
    let headerContent = buildRow(
      cells: headerCells,
      block: BlockStyle(kind: .tableHeader, quote: quote),
      preservingMetadataFrom: isReusingCurrentParagraph ? paragraph.content : nil)
    let delimiterContent = LineContent(
      block: BlockStyle(
        kind: .tableDelimiter(alignments: [TableAlignment](repeating: .none, count: columnCount)),
        quote: quote))
    var trailingItems: [ParagraphItem] = [
      ParagraphItem(id: model.document.allocateID(), content: delimiterContent)
    ]
    var firstBodyID: Int?
    for row in bodyRows {
      let cells = row.map { sanitizeCellData($0, newlineMode: newlineMode) }
      let rowContent = buildRow(cells: cells, block: BlockStyle(kind: .tableRow, quote: quote))
      let rowID = model.document.allocateID()
      if firstBodyID == nil { firstBodyID = rowID }
      trailingItems.append(ParagraphItem(id: rowID, content: rowContent))
    }
    var operations: [Operation] = []
    if isReusingCurrentParagraph {
      operations.append(.setContent(id: headerID, content: headerContent))
      operations.append(.insertParagraphs(afterID: headerID, items: trailingItems))
    } else {
      trailingItems.insert(ParagraphItem(id: headerID, content: headerContent), at: 0)
      if !isCurrentParagraphBlank {
        let blankLine = LineContent(block: BlockStyle(quote: quote))
        trailingItems.insert(
          ParagraphItem(id: model.document.allocateID(), content: blankLine), at: 0)
      }
      operations.append(.insertParagraphs(afterID: paragraph.id, items: trailingItems))
    }
    let caretParagraphID = hasHeaderRow ? headerID : (firstBodyID ?? headerID)
    let caretAfter = ModelPosition(id: caretParagraphID, offset: 0)
    return model.run(operations, origin: .paste, caretAfter: caretAfter) != nil
      ? .applied : .rejected(.invalidRange)
  }

  private static func pasteIntoExistingTable(
    _ matrix: [[String]],
    columnCount: Int,
    context: TableContext,
    newlineMode: EditorTableCellNewlineMode,
    in model: EditorModel
  ) -> EditorCommandOutcome {
    let startRow = context.coordinate.rowIndex
    let startColumn = context.coordinate.columnIndex
    let finalRowCount = max(context.rowCount, startRow + matrix.count)
    let finalColumnCount = max(context.columnCount, startColumn + columnCount)
    let additionalColumns = finalColumnCount - context.columnCount
    let paragraphs = model.document.paragraphs
    var operations: [Operation] = []
    if additionalColumns > 0 {
      let delimiterParagraph = paragraphs[context.delimiterParagraph]
      let newAlignments =
        context.alignments + [TableAlignment](repeating: .none, count: additionalColumns)
      let newWidths = context.columnWidths.map {
        $0 + [Double?](repeating: nil, count: additionalColumns)
      }
      let delimiter = delimiterContent(
        alignments: newAlignments,
        columnWidths: newWidths,
        quote: context.quote,
        preservingMetadataFrom: delimiterParagraph.content)
      operations.append(.setContent(id: delimiterParagraph.id, content: delimiter))
    }
    let anchorParagraph = paragraphs[context.paragraphIndex(forRow: startRow)]
    let anchorParagraphID = anchorParagraph.id
    var caretOffset = cellStartOffset(in: anchorParagraph.content.text, column: startColumn)
    for rowIndex in 0..<context.rowCount {
      let isTouchedByPaste = rowIndex >= startRow && rowIndex < startRow + matrix.count
      guard additionalColumns > 0 || isTouchedByPaste else { continue }
      let paragraph = paragraphs[context.paragraphIndex(forRow: rowIndex)]
      var cells = extractCells(from: paragraph.content, columnCount: context.columnCount)
      if additionalColumns > 0 {
        cells.append(
          contentsOf: repeatElement(CellData(text: []), count: additionalColumns))
      }
      if isTouchedByPaste {
        let sourceRow = matrix[rowIndex - startRow]
        for offset in 0..<columnCount {
          cells[startColumn + offset] = sanitizeCellData(
            sourceRow[offset], newlineMode: newlineMode)
        }
      }
      let updated = buildRow(
        cells: cells, block: paragraph.content.block, preservingMetadataFrom: paragraph.content)
      if updated != paragraph.content {
        operations.append(.setContent(id: paragraph.id, content: updated))
      }
      if rowIndex == startRow {
        caretOffset = cellStartOffset(in: updated.text, column: startColumn)
      }
    }
    if finalRowCount > context.rowCount {
      var newItems: [ParagraphItem] = []
      for rowIndex in context.rowCount..<finalRowCount {
        var cells = [CellData](repeating: CellData(text: []), count: finalColumnCount)
        if rowIndex >= startRow, rowIndex < startRow + matrix.count {
          let sourceRow = matrix[rowIndex - startRow]
          for offset in 0..<columnCount {
            cells[startColumn + offset] = sanitizeCellData(
              sourceRow[offset], newlineMode: newlineMode)
          }
        }
        let content = buildRow(
          cells: cells, block: BlockStyle(kind: .tableRow, quote: context.quote))
        newItems.append(ParagraphItem(id: model.document.allocateID(), content: content))
      }
      operations.append(
        .insertParagraphs(afterID: paragraphs[context.endParagraph].id, items: newItems))
    }
    if operations.isEmpty {
      return .rejected(.noChange)
    }
    let caretAfter = ModelPosition(id: anchorParagraphID, offset: caretOffset)
    return model.run(operations, origin: .paste, caretAfter: caretAfter) != nil
      ? .applied : .rejected(.invalidRange)
  }

  private static func emptyRow(columns: Int, quote: Int) -> LineContent {
    LineContent(
      text: [UInt16](repeating: TableCellLayout.separator, count: max(0, columns - 1)),
      block: BlockStyle(kind: .tableRow, quote: quote))
  }

  private static func normalizedMatrix(_ rows: [[String]], columnCount: Int) -> [[String]] {
    rows.map { row in
      if row.count == columnCount { return row }
      return row + [String](repeating: "", count: columnCount - row.count)
    }
  }

  private static func sanitizeCellData(
    _ text: String,
    newlineMode: EditorTableCellNewlineMode
  ) -> CellData {
    let units = Array(text.utf16)
    var output: [UInt16] = []
    output.reserveCapacity(units.count)
    var inlineSources: [InlineSourceAnnotation] = []
    let breakTagUnits = Array("<br>".utf16)
    var index = 0
    while index < units.count {
      let unit = units[index]
      if unit == 0x0D || unit == 0x0A {
        if unit == 0x0D, index + 1 < units.count, units[index + 1] == 0x0A {
          index += 2
        } else {
          index += 1
        }
        switch newlineMode {
        case .htmlBreak:
          let start = output.count
          output.append(contentsOf: breakTagUnits)
          inlineSources.append(InlineSourceAnnotation(start..<output.count, source: "<br>"))
        case .space, .reject:
          output.append(0x20)
        }
        continue
      }
      output.append(unit == TableCellLayout.separator ? 0x20 : unit)
      index += 1
    }
    return CellData(text: output, inlineSources: inlineSources)
  }

  private static func extractCells(from content: LineContent, columnCount: Int) -> [CellData] {
    let ranges = TableCellLayout.cellRanges(content.text)
    var cells: [CellData] = []
    cells.reserveCapacity(columnCount)
    for index in 0..<columnCount {
      if index < ranges.count {
        cells.append(CellData(slice: content.slice(ranges[index])))
      } else {
        cells.append(CellData(text: []))
      }
    }
    return cells
  }

  private static func buildRow(
    cells: [CellData],
    block: BlockStyle,
    preservingMetadataFrom source: LineContent? = nil
  ) -> LineContent {
    var text: [UInt16] = []
    var spans: [InlineSpan] = []
    var linkReferences: [LinkReferenceAnnotation] = []
    var inlineDelimiters: [InlineDelimiterAnnotation] = []
    var inlineSources: [InlineSourceAnnotation] = []
    var inlineLinkFormats: [InlineLinkFormatAnnotation] = []
    for (index, cell) in cells.enumerated() {
      if index > 0 {
        text.append(TableCellLayout.separator)
      }
      let base = text.count
      text.append(contentsOf: cell.text)
      for span in cell.spans {
        spans.append(InlineSpan(span.range.shifted(by: base), span.style))
      }
      for reference in cell.linkReferences {
        linkReferences.append(
          LinkReferenceAnnotation(reference.range.shifted(by: base), reference.kind))
      }
      for delimiter in cell.inlineDelimiters {
        inlineDelimiters.append(
          InlineDelimiterAnnotation(delimiter.range.shifted(by: base), delimiter.kind))
      }
      for inlineSource in cell.inlineSources {
        inlineSources.append(
          InlineSourceAnnotation(inlineSource.range.shifted(by: base), source: inlineSource.source))
      }
      for linkFormat in cell.inlineLinkFormats {
        inlineLinkFormats.append(
          InlineLinkFormatAnnotation(
            linkFormat.range.shifted(by: base), rawSuffix: linkFormat.rawSuffix))
      }
    }
    var result = LineContent(
      text: text,
      spans: spans,
      block: block,
      linkReferences: linkReferences,
      inlineDelimiters: inlineDelimiters,
      inlineSources: inlineSources,
      inlineLinkFormats: inlineLinkFormats)
    if let source {
      result.hasLeadingBOM = source.hasLeadingBOM
      result.originalLineEnding = source.originalLineEnding
    }
    return result
  }

  private static func cellStartOffset(in text: [UInt16], column: Int) -> Int {
    let ranges = TableCellLayout.cellRanges(text)
    guard !ranges.isEmpty else { return 0 }
    let index = min(max(column, 0), ranges.count - 1)
    return ranges[index].lowerBound
  }

  private static func offsetWithinCell(in text: [UInt16], offset: Int, column: Int) -> Int {
    let ranges = TableCellLayout.cellRanges(text)
    guard !ranges.isEmpty else { return 0 }
    let index = min(max(column, 0), ranges.count - 1)
    return max(0, min(offset - ranges[index].lowerBound, ranges[index].count))
  }

  private static func cellOffset(in text: [UInt16], column: Int, innerOffset: Int) -> Int {
    let ranges = TableCellLayout.cellRanges(text)
    guard !ranges.isEmpty else { return 0 }
    let index = min(max(column, 0), ranges.count - 1)
    return min(ranges[index].lowerBound + innerOffset, ranges[index].upperBound)
  }
}
