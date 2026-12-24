import NotulaKit

@MainActor
public struct EditorFormattingProxy {
  private let session: NotulaEditorSession

  init(session: NotulaEditorSession) {
    self.session = session
  }

  @discardableResult
  public func toggle(_ style: InlineStyle) -> EditorCommandOutcome {
    guard let host = session.activeHost(), let model = host.model else {
      return .rejected(.detached)
    }
    if host.isReadOnly { return .rejected(.readOnly) }
    if model.marked != nil { return .rejected(.composing) }
    var outcome: EditorCommandOutcome = .rejected(.noChange)
    host.performEdit {
      outcome = model.toggleStyleCommand(style, isReadOnly: host.isReadOnly)
    }
    session.syncState()
    return outcome
  }

  @discardableResult
  public func setLink(_ url: String?) -> EditorCommandOutcome {
    guard let host = session.activeHost(), let model = host.model else {
      return .rejected(.detached)
    }
    if host.isReadOnly { return .rejected(.readOnly) }
    if model.marked != nil { return .rejected(.composing) }
    var outcome: EditorCommandOutcome = .rejected(.noChange)
    host.performEdit {
      outcome = model.setLinkCommand(url, isReadOnly: host.isReadOnly)
    }
    session.syncState()
    return outcome
  }

  @discardableResult
  public func undo() -> EditorCommandOutcome {
    guard let host = session.activeHost(), let model = host.model else {
      return .rejected(.detached)
    }
    if host.isReadOnly { return .rejected(.readOnly) }
    if model.marked != nil { return .rejected(.composing) }
    guard model.history.canUndo else { return .rejected(.noChange) }
    var outcome: EditorCommandOutcome = .rejected(.noChange)
    host.performEdit {
      outcome = model.undoCommand(isReadOnly: host.isReadOnly)
    }
    session.syncState()
    return outcome
  }

  @discardableResult
  public func redo() -> EditorCommandOutcome {
    guard let host = session.activeHost(), let model = host.model else {
      return .rejected(.detached)
    }
    if host.isReadOnly { return .rejected(.readOnly) }
    if model.marked != nil { return .rejected(.composing) }
    guard model.history.canRedo else { return .rejected(.noChange) }
    var outcome: EditorCommandOutcome = .rejected(.noChange)
    host.performEdit {
      outcome = model.redoCommand(isReadOnly: host.isReadOnly)
    }
    session.syncState()
    return outcome
  }

  @discardableResult
  public func indent(by delta: Int) -> EditorCommandOutcome {
    guard let host = session.activeHost(), let model = host.model else {
      return .rejected(.detached)
    }
    if host.isReadOnly { return .rejected(.readOnly) }
    if model.marked != nil { return .rejected(.composing) }
    if delta == 0 { return .rejected(.noChange) }
    let paragraphRange = selectedParagraphRange(in: model)
    let hasChange = paragraphRange.contains { index in
      guard model.document.paragraphs.indices.contains(index) else { return false }
      let block = model.document.paragraphs[index].content.block
      guard block.kind.isList else { return false }
      let updated = BlockStyle(kind: block.kind, depth: block.depth + delta, quote: block.quote)
      return updated != block
    }
    guard hasChange else { return .rejected(.noChange) }
    let revisionBefore = model.revision
    host.performEdit {
      model.indent(by: delta)
    }
    session.syncState()
    return model.revision != revisionBefore ? .applied : .rejected(.noChange)
  }

  @discardableResult
  public func toggleTask(atParagraph index: Int? = nil) -> EditorCommandOutcome {
    guard let host = session.activeHost(), let model = host.model else {
      return .rejected(.detached)
    }
    if host.isReadOnly { return .rejected(.readOnly) }
    if model.marked != nil { return .rejected(.composing) }
    let targetIndex = index ?? model.caret.paragraph
    guard model.document.paragraphs.indices.contains(targetIndex) else {
      return .rejected(.invalidRange)
    }
    guard model.document.paragraphs[targetIndex].content.block.kind.task != nil else {
      return .rejected(.unsupportedContext)
    }
    let revisionBefore = model.revision
    host.performEdit {
      model.toggleTask(paragraph: targetIndex)
    }
    session.syncState()
    return model.revision != revisionBefore ? .applied : .rejected(.noChange)
  }

  @discardableResult
  public func pasteAsPlainText(_ text: String) -> EditorCommandOutcome {
    guard let host = session.activeHost(), let model = host.model else {
      return .rejected(.detached)
    }
    if host.isReadOnly { return .rejected(.readOnly) }
    if model.marked != nil { return .rejected(.composing) }
    if text.isEmpty { return .rejected(.noChange) }
    let paragraphRange: ClosedRange<Int> =
      model.selection.map { $0.start.paragraph...$0.end.paragraph }
      ?? model.caret.paragraph...model.caret.paragraph
    guard paragraphRange.lowerBound >= 0,
      paragraphRange.upperBound < model.document.paragraphs.count
    else {
      return .rejected(.invalidRange)
    }
    let touchesDelimiter = paragraphRange.contains { index in
      if case .tableDelimiter = model.document.paragraphs[index].content.block.kind {
        return true
      }
      return false
    }
    if touchesDelimiter {
      return .rejected(.unsupportedContext)
    }
    let revisionBefore = model.revision
    host.performEdit {
      model.insertPlainText(text)
    }
    session.syncState()
    return model.revision != revisionBefore ? .applied : .rejected(.noChange)
  }

  private func selectedParagraphRange(in model: EditorModel) -> ClosedRange<Int> {
    guard let range = model.selection else {
      return model.caret.paragraph...model.caret.paragraph
    }
    let endParagraph =
      range.end.paragraph > range.start.paragraph && range.end.offset == 0
      ? range.end.paragraph - 1
      : range.end.paragraph
    return range.start.paragraph...endParagraph
  }
}
