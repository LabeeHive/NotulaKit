import CoreGraphics
import NotulaKit

@MainActor
public struct EditorTableProxy {
  private let session: NotulaEditorSession

  public var cellSelection: EditorTableCellSelection? {
    session.tableCellSelection
  }

  init(session: NotulaEditorSession) {
    self.session = session
  }

  public func cellCoordinate(at position: TextPosition? = nil) -> EditorTableCellCoordinate? {
    guard let host = session.activeHost(), let model = host.model else { return nil }
    return EditorTableOperations.cellCoordinate(in: model, at: position)
  }

  public func cellCoordinate(at anchor: EditorInsertionAnchor) -> EditorTableCellCoordinate? {
    guard let host = session.activeHost(), let model = host.model else { return nil }
    return EditorTableOperations.cellCoordinate(
      in: model, at: anchor, documentID: session.documentID)
  }

  public func selectCells(_ selection: EditorTableCellSelection?) {
    guard let host = session.activeHost(), let model = host.model else { return }
    guard let selection else {
      host.tableCellSelection = nil
      session.syncState()
      return
    }
    guard
      EditorTableOperations.readCellRect(
        in: model,
        tableStartParagraph: selection.tableStartParagraph,
        rowRange: selection.rowRange,
        columnRange: selection.columnRange) != nil
    else {
      return
    }
    if model.selection != nil {
      model.setCaret(model.caret)
    }
    host.tableCellSelection = selection
    session.syncState()
  }

  public func selectRow(_ rowIndex: Int, inTableAt paragraphIndex: Int? = nil) {
    guard let host = session.activeHost(), let model = host.model,
      let coordinate = resolveTableCoordinate(at: paragraphIndex, in: model),
      rowIndex >= 0, rowIndex < coordinate.rowCount
    else {
      return
    }
    if model.selection != nil {
      model.setCaret(model.caret)
    }
    host.tableCellSelection = EditorTableCellSelection.row(
      rowIndex,
      columnCount: coordinate.columnCount,
      tableStartParagraph: coordinate.tableStartParagraph)
    session.syncState()
  }

  public func selectColumn(_ columnIndex: Int, inTableAt paragraphIndex: Int? = nil) {
    guard let host = session.activeHost(), let model = host.model,
      let coordinate = resolveTableCoordinate(at: paragraphIndex, in: model),
      columnIndex >= 0, columnIndex < coordinate.columnCount
    else {
      return
    }
    if model.selection != nil {
      model.setCaret(model.caret)
    }
    host.tableCellSelection = EditorTableCellSelection.column(
      columnIndex,
      rowCount: coordinate.rowCount,
      tableStartParagraph: coordinate.tableStartParagraph)
    session.syncState()
  }

  @discardableResult
  public func clearSelectedCells() -> EditorCommandOutcome {
    guard let host = session.activeHost(), let model = host.model else {
      return .rejected(.detached)
    }
    if host.isReadOnly { return .rejected(.readOnly) }
    if model.marked != nil { return .rejected(.composing) }
    guard let selection = host.tableCellSelection else {
      return .rejected(.emptySelection)
    }
    var outcome: EditorCommandOutcome = .rejected(.noChange)
    host.performEdit {
      outcome = EditorTableOperations.clearCellRect(
        in: model,
        tableStartParagraph: selection.tableStartParagraph,
        rowRange: selection.rowRange,
        columnRange: selection.columnRange,
        isReadOnly: host.isReadOnly)
    }
    if outcome.isApplied {
      host.tableCellSelection = nil
    }
    session.syncState()
    return outcome
  }

  public func selectedClipboardData() -> EditorTableClipboardData? {
    guard let host = session.activeHost(),
      let model = host.model,
      let selection = host.tableCellSelection,
      let rect = EditorTableOperations.readCellRect(
        in: model,
        tableStartParagraph: selection.tableStartParagraph,
        rowRange: selection.rowRange,
        columnRange: selection.columnRange)
    else {
      return nil
    }
    return EditorTableClipboardFormatter.format(
      rows: rect.rows,
      includesHeaderRow: rect.includesHeader,
      alignments: rect.alignments)
  }

  public func columnWidths(at position: TextPosition? = nil) -> [CGFloat?]? {
    guard let host = session.activeHost(), let model = host.model else { return nil }
    return EditorTableOperations.columnWidths(in: model, at: position)
  }

  @discardableResult
  public func setColumnWidth(
    _ width: CGFloat?,
    at columnIndex: Int,
    inTableAt paragraphIndex: Int? = nil
  ) -> EditorCommandOutcome {
    perform {
      EditorTableOperations.setColumnWidth(
        width,
        at: columnIndex,
        inTableAt: paragraphIndex,
        in: $0,
        isReadOnly: $1)
    }
  }

  @discardableResult
  public func appendRow(inTableAt paragraphIndex: Int? = nil) -> EditorCommandOutcome {
    perform { model, isReadOnly in
      EditorTableOperations.appendRow(
        inTableAt: paragraphIndex ?? model.caret.paragraph,
        in: model,
        isReadOnly: isReadOnly)
    }
  }

  @discardableResult
  public func appendColumn(inTableAt paragraphIndex: Int? = nil) -> EditorCommandOutcome {
    perform { model, isReadOnly in
      EditorTableOperations.appendColumn(
        inTableAt: paragraphIndex ?? model.caret.paragraph,
        in: model,
        isReadOnly: isReadOnly)
    }
  }

  @discardableResult
  public func moveRow(
    from sourceRow: Int,
    to destinationRow: Int,
    inTableAt paragraphIndex: Int? = nil
  ) -> EditorCommandOutcome {
    perform { model, isReadOnly in
      EditorTableOperations.moveRow(
        from: sourceRow,
        to: destinationRow,
        inTableAt: paragraphIndex ?? model.caret.paragraph,
        in: model,
        isReadOnly: isReadOnly)
    }
  }

  @discardableResult
  public func moveColumn(
    from sourceColumn: Int,
    to destinationColumn: Int,
    inTableAt paragraphIndex: Int? = nil
  ) -> EditorCommandOutcome {
    perform { model, isReadOnly in
      EditorTableOperations.moveColumn(
        from: sourceColumn,
        to: destinationColumn,
        inTableAt: paragraphIndex ?? model.caret.paragraph,
        in: model,
        isReadOnly: isReadOnly)
    }
  }

  public func controlGeometry(at position: TextPosition? = nil) -> EditorTableControlGeometry? {
    guard let host = session.activeHost(), let model = host.model, let layout = host.layout else {
      return nil
    }
    let targetParagraph = position?.paragraph ?? model.caret.paragraph
    return layout.tableControlGeometry(forTableAt: targetParagraph)
  }

  public func readCells(
    at position: TextPosition? = nil,
    rowCount: Int,
    columnCount: Int
  ) -> [[String]]? {
    guard let host = session.activeHost(), let model = host.model else { return nil }
    return EditorTableOperations.readCells(
      in: model, at: position, rowCount: rowCount, columnCount: columnCount)
  }

  public func readCells(
    at anchor: EditorInsertionAnchor,
    rowCount: Int,
    columnCount: Int
  ) -> [[String]]? {
    guard let host = session.activeHost(), let model = host.model else { return nil }
    return EditorTableOperations.readCells(
      in: model,
      at: anchor,
      documentID: session.documentID,
      rowCount: rowCount,
      columnCount: columnCount)
  }

  @discardableResult
  public func insertRowAbove() -> EditorCommandOutcome {
    perform { EditorTableOperations.insertRowAbove(in: $0, isReadOnly: $1) }
  }

  @discardableResult
  public func insertRowBelow() -> EditorCommandOutcome {
    perform { EditorTableOperations.insertRowBelow(in: $0, isReadOnly: $1) }
  }

  @discardableResult
  public func deleteRow() -> EditorCommandOutcome {
    perform { EditorTableOperations.deleteRow(in: $0, isReadOnly: $1) }
  }

  @discardableResult
  public func moveRowUp() -> EditorCommandOutcome {
    perform { EditorTableOperations.moveRowUp(in: $0, isReadOnly: $1) }
  }

  @discardableResult
  public func moveRowDown() -> EditorCommandOutcome {
    perform { EditorTableOperations.moveRowDown(in: $0, isReadOnly: $1) }
  }

  @discardableResult
  public func insertColumnLeft() -> EditorCommandOutcome {
    perform { EditorTableOperations.insertColumnLeft(in: $0, isReadOnly: $1) }
  }

  @discardableResult
  public func insertColumnRight() -> EditorCommandOutcome {
    perform { EditorTableOperations.insertColumnRight(in: $0, isReadOnly: $1) }
  }

  @discardableResult
  public func deleteColumn() -> EditorCommandOutcome {
    perform { EditorTableOperations.deleteColumn(in: $0, isReadOnly: $1) }
  }

  @discardableResult
  public func moveColumnLeft() -> EditorCommandOutcome {
    perform { EditorTableOperations.moveColumnLeft(in: $0, isReadOnly: $1) }
  }

  @discardableResult
  public func moveColumnRight() -> EditorCommandOutcome {
    perform { EditorTableOperations.moveColumnRight(in: $0, isReadOnly: $1) }
  }

  @discardableResult
  public func setAlignment(
    _ alignment: TableAlignment, at columnIndex: Int? = nil
  ) -> EditorCommandOutcome {
    perform {
      EditorTableOperations.setAlignment(alignment, at: columnIndex, in: $0, isReadOnly: $1)
    }
  }

  @discardableResult
  public func deleteTable() -> EditorCommandOutcome {
    perform { EditorTableOperations.deleteTable(in: $0, isReadOnly: $1) }
  }

  public func planPaste(
    _ rows: [[String]],
    at position: TextPosition? = nil,
    newlineMode: EditorTableCellNewlineMode = .reject
  ) -> EditorTablePastePlan? {
    guard let host = session.activeHost(), let model = host.model else { return nil }
    return EditorTableOperations.planPaste(
      rows,
      at: position,
      newlineMode: newlineMode,
      in: model,
      isReadOnly: host.isReadOnly)
  }

  public func planPaste(
    _ rows: [[String]],
    at anchor: EditorInsertionAnchor,
    newlineMode: EditorTableCellNewlineMode = .reject
  ) -> EditorTablePastePlan? {
    guard let host = session.activeHost(), let model = host.model else { return nil }
    return EditorTableOperations.planPaste(
      rows,
      at: anchor,
      documentID: session.documentID,
      newlineMode: newlineMode,
      in: model,
      isReadOnly: host.isReadOnly)
  }

  @discardableResult
  public func paste(
    _ rows: [[String]],
    at position: TextPosition? = nil,
    hasHeaderRow: Bool = true,
    newlineMode: EditorTableCellNewlineMode = .reject
  ) -> EditorCommandOutcome {
    perform {
      EditorTableOperations.paste(
        rows,
        at: position,
        hasHeaderRow: hasHeaderRow,
        newlineMode: newlineMode,
        in: $0,
        isReadOnly: $1)
    }
  }

  @discardableResult
  public func paste(
    _ rows: [[String]],
    at anchor: EditorInsertionAnchor,
    hasHeaderRow: Bool = true,
    newlineMode: EditorTableCellNewlineMode = .reject
  ) -> EditorCommandOutcome {
    perform {
      EditorTableOperations.paste(
        rows,
        at: anchor,
        documentID: session.documentID,
        hasHeaderRow: hasHeaderRow,
        newlineMode: newlineMode,
        in: $0,
        isReadOnly: $1)
    }
  }

  private func resolveTableCoordinate(
    at paragraphIndex: Int?,
    in model: EditorModel
  ) -> EditorTableCellCoordinate? {
    let targetParagraph = paragraphIndex ?? model.caret.paragraph
    let paragraphs = model.document.paragraphs
    guard targetParagraph >= 0, targetParagraph < paragraphs.count else { return nil }
    if let coordinate = EditorTableOperations.cellCoordinate(
      in: model, at: TextPosition(paragraph: targetParagraph, offset: 0))
    {
      return coordinate
    }
    if case .tableDelimiter = paragraphs[targetParagraph].content.block.kind, targetParagraph > 0 {
      return EditorTableOperations.cellCoordinate(
        in: model, at: TextPosition(paragraph: targetParagraph - 1, offset: 0))
    }
    return nil
  }

  private func perform(_ action: (EditorModel, Bool) -> EditorCommandOutcome)
    -> EditorCommandOutcome
  {
    guard let host = session.activeHost(), let model = host.model else {
      return .rejected(.detached)
    }
    if host.isReadOnly { return .rejected(.readOnly) }
    if model.marked != nil { return .rejected(.composing) }
    var outcome: EditorCommandOutcome = .rejected(.noChange)
    host.performEdit {
      outcome = action(model, host.isReadOnly)
    }
    if outcome.isApplied {
      host.tableCellSelection = nil
    }
    session.syncState()
    return outcome
  }
}
