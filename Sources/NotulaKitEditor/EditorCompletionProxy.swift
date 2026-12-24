import CoreGraphics
import NotulaKit

@MainActor
public struct EditorCompletionProxy {
  // MARK: - Properties

  private let session: NotulaEditorSession

  // MARK: - Initialization

  init(session: NotulaEditorSession) {
    self.session = session
  }

  // MARK: - Public methods

  public func match(for triggers: [EditorInlineTrigger]) -> EditorInlineCompletionMatch? {
    guard let host = session.activeHost(), let model = host.model else { return nil }
    return EditorInlineCompletionOperations.match(
      for: triggers, in: model, documentID: session.documentID)
  }

  public func anchorRect(for match: EditorInlineCompletionMatch) -> CGRect? {
    guard let host = session.activeHost(),
      let model = host.model,
      let layout = host.layout,
      model.marked == nil,
      !match.anchor.isComposingAtCapture,
      match.anchor.documentID == session.documentID,
      match.anchor.revision == model.revision,
      !layout.isCollapsed(paragraphID: match.paragraphID)
    else { return nil }
    let paragraphIndex = model.document.indexOf(match.paragraphID)
    guard paragraphIndex >= 0,
      paragraphIndex < model.document.count,
      paragraphIndex < layout.count
    else { return nil }
    let paragraphLength = model.document.paragraphs[paragraphIndex].length
    guard match.triggerRange.lowerBound >= 0,
      match.triggerRange.lowerBound <= paragraphLength
    else { return nil }
    let position = TextPosition(paragraph: paragraphIndex, offset: match.triggerRange.lowerBound)
    let documentRect = layout.caretRect(position)
    return host.viewRect(forDocumentRect: documentRect)
  }

  @discardableResult
  public func apply(
    _ payload: EditorInsertionPayload,
    replacing match: EditorInlineCompletionMatch
  ) -> EditorCommandOutcome {
    guard let host = session.activeHost(), let model = host.model else {
      return .rejected(.detached)
    }
    if host.isReadOnly { return .rejected(.readOnly) }
    if model.marked != nil || match.anchor.isComposingAtCapture { return .rejected(.composing) }
    if case .cancelled = payload { return .rejected(.noChange) }
    if match.anchor.documentID != session.documentID { return .rejected(.inactiveDocument) }
    if match.anchor.revision != model.revision { return .rejected(.staleRevision) }
    if model.document.indexOf(match.anchor.paragraphID) < 0 { return .rejected(.invalidRange) }
    if let rejection = EditorInsertionCoordinator.preflightRejection(
      for: payload, at: match.anchor, in: model, adapters: host.attachmentAdapters)
    {
      return .rejected(rejection)
    }

    var outcome: EditorCommandOutcome = .rejected(.noChange)
    host.performEdit {
      outcome = EditorInlineCompletionOperations.apply(
        payload,
        replacing: match,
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
