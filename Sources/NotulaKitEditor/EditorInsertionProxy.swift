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
    session.syncState()
    return outcome
  }
}
