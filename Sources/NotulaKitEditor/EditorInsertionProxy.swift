import NotulaKit

@MainActor
public struct EditorInsertionProxy {
  private let session: NotulaEditorSession

  init(session: NotulaEditorSession) {
    self.session = session
  }

  public func capture(at position: TextPosition? = nil) -> EditorInsertionAnchor? {
    guard let host = session.activeHost(), let model = host.model else { return nil }
    return EditorInsertionCoordinator.capture(
      from: model, documentID: session.documentID, at: position
    )
  }

  @discardableResult
  public func apply(
    _ payload: EditorInsertionPayload, at anchor: EditorInsertionAnchor
  ) -> EditorCommandOutcome {
    guard let host = session.activeHost(), let model = host.model else {
      return .rejected(.detached)
    }
    if host.isReadOnly { return .rejected(.readOnly) }
    guard session.documentID == anchor.documentID else { return .rejected(.inactiveDocument) }
    if case .cancelled = payload { return .rejected(.noChange) }
    if model.marked != nil || anchor.isComposingAtCapture { return .rejected(.composing) }
    guard model.document.paragraph(withID: anchor.paragraphID) != nil else {
      return .rejected(.invalidRange)
    }
    guard anchor.revision == model.revision else { return .rejected(.staleRevision) }
    if let endID = anchor.selectionEndParagraphID,
      model.document.paragraph(withID: endID) == nil
    {
      return .rejected(.invalidRange)
    }
    if let rejection = EditorInsertionCoordinator.preflightRejection(
      for: payload, at: anchor, in: model, adapters: host.attachmentAdapters)
    {
      return .rejected(rejection)
    }
    var outcome: EditorCommandOutcome = .rejected(.noChange)
    host.performEdit {
      outcome = EditorInsertionCoordinator.apply(
        payload,
        at: anchor,
        in: model,
        documentID: session.documentID,
        adapters: host.attachmentAdapters,
        isReadOnly: host.isReadOnly
      )
    }
    if outcome.isApplied {
      session.syncState()
    }
    return outcome
  }
}
