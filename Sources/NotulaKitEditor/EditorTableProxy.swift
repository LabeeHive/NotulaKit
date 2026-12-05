import NotulaKit

@MainActor
public struct EditorTableProxy {
  private let session: NotulaEditorSession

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
    session.syncState()
    return outcome
  }
}
