import NotulaKit

@MainActor
public struct EditorFootnoteProxy {
  private let session: NotulaEditorSession

  init(session: NotulaEditorSession) {
    self.session = session
  }

  public func allReferences() -> [EditorFootnoteInfo] {
    guard let host = session.activeHost(), let model = host.model else { return [] }
    return EditorFootnoteQuery.allReferences(in: model)
  }

  public func resolve(at position: TextPosition) -> EditorFootnoteInfo? {
    guard let host = session.activeHost(), let model = host.model else { return nil }
    return EditorFootnoteQuery.resolve(at: position, in: model)
  }

  @discardableResult
  public func jumpToDefinition(from info: EditorFootnoteInfo) -> TextPosition? {
    guard let host = session.activeHost(), let model = host.model else { return nil }
    let target = EditorFootnoteQuery.jumpToDefinition(from: info, in: model)
    if target != nil {
      host.notifySelectionChange()
      session.syncState()
    }
    return target
  }

  @discardableResult
  public func returnToReference(_ info: EditorFootnoteInfo) -> TextPosition? {
    guard let host = session.activeHost(), let model = host.model else { return nil }
    let target = EditorFootnoteQuery.returnToReference(info, in: model)
    if target != nil {
      host.notifySelectionChange()
      session.syncState()
    }
    return target
  }

  @discardableResult
  public func insert(label: String? = nil, definition: String) -> EditorCommandOutcome {
    perform { model, isReadOnly in
      EditorFootnoteOperations.insertFootnote(
        label: label, definition: definition, in: model, isReadOnly: isReadOnly)
    }
  }

  @discardableResult
  public func updateDefinition(label: String, text: String) -> EditorCommandOutcome {
    perform { model, isReadOnly in
      EditorFootnoteOperations.updateDefinition(
        label: label, text: text, in: model, isReadOnly: isReadOnly)
    }
  }

  @discardableResult
  public func deleteReference(
    _ info: EditorFootnoteInfo, removeDefinitionIfUnused: Bool = true
  ) -> EditorCommandOutcome {
    perform { model, isReadOnly in
      EditorFootnoteOperations.deleteReference(
        info, removeDefinitionIfUnused: removeDefinitionIfUnused, in: model,
        isReadOnly: isReadOnly)
    }
  }

  @discardableResult
  public func delete(label: String) -> EditorCommandOutcome {
    perform { model, isReadOnly in
      EditorFootnoteOperations.deleteFootnote(label: label, in: model, isReadOnly: isReadOnly)
    }
  }

  // MARK: - Private methods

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
