import NotulaKit

@MainActor
public struct EditorAttachmentProxy {
  private let session: NotulaEditorSession

  public var currentAttachment: EditorAttachmentInfo? {
    guard let host = session.activeHost(), let model = host.model else { return nil }
    return session.currentAttachmentResizer().currentAttachment(in: model)
  }

  public var hasActivePreview: Bool {
    guard session.activeHost() != nil else { return false }
    return session.currentAttachmentResizer().hasActivePreview
  }

  init(session: NotulaEditorSession) {
    self.session = session
  }

  public func attachment(at paragraph: Int) -> AttachmentReference? {
    guard let host = session.activeHost(), let model = host.model else { return nil }
    return session.currentAttachmentResizer().attachment(at: paragraph, in: model)
  }

  public func canResize(paragraphID: Int) -> Bool {
    guard let host = session.activeHost(), let model = host.model else { return false }
    return session.currentAttachmentResizer().canResize(paragraphID: paragraphID, in: model)
  }

  public func canClearSize(paragraphID: Int) -> Bool {
    guard let host = session.activeHost(), let model = host.model else { return false }
    return session.currentAttachmentResizer().canClearSize(paragraphID: paragraphID, in: model)
  }

  @discardableResult
  public func previewSize(
    _ sizeHint: AttachmentSizeHint, forParagraphID paragraphID: Int
  ) -> EditorAttachmentResizeOutcome {
    guard let host = session.activeHost(), let model = host.model, let layout = host.layout else {
      return .rejected(.detached)
    }
    if model.marked != nil {
      return .rejected(.composing)
    }
    if !host.isReadOnly {
      host.flushExport()
    }
    let outcome = session.currentAttachmentResizer().previewSize(
      sizeHint,
      forParagraphID: paragraphID,
      in: model,
      layout: layout,
      visibleRect: host.visibleRect,
      isReadOnly: host.isReadOnly
    )
    if outcome.isPreviewed {
      host.refreshAfterAttachmentPreview()
    }
    session.syncState()
    return outcome
  }

  @discardableResult
  public func commitSize(
    _ sizeHint: AttachmentSizeHint, forParagraphID paragraphID: Int
  ) -> EditorAttachmentResizeOutcome {
    guard let host = session.activeHost(), let model = host.model, let layout = host.layout else {
      return .rejected(.detached)
    }
    if host.isReadOnly { return .rejected(.readOnly) }
    if model.marked != nil { return .rejected(.composing) }
    var outcome: EditorAttachmentResizeOutcome = .rejected(.noChange)
    host.performEdit {
      outcome = session.currentAttachmentResizer().commitSize(
        sizeHint,
        forParagraphID: paragraphID,
        in: model,
        layout: layout,
        visibleRect: host.visibleRect,
        isReadOnly: host.isReadOnly
      )
    }
    session.syncState()
    return outcome
  }

  @discardableResult
  public func clearSize(forParagraphID paragraphID: Int) -> EditorAttachmentResizeOutcome {
    guard let host = session.activeHost(), let model = host.model, let layout = host.layout else {
      return .rejected(.detached)
    }
    if host.isReadOnly { return .rejected(.readOnly) }
    if model.marked != nil { return .rejected(.composing) }
    var outcome: EditorAttachmentResizeOutcome = .rejected(.noChange)
    host.performEdit {
      outcome = session.currentAttachmentResizer().clearSize(
        forParagraphID: paragraphID,
        in: model,
        layout: layout,
        visibleRect: host.visibleRect,
        isReadOnly: host.isReadOnly
      )
    }
    session.syncState()
    return outcome
  }

  @discardableResult
  public func clearSize(paragraph: Int) -> EditorCommandOutcome {
    guard let host = session.activeHost(), let model = host.model, let layout = host.layout else {
      return .rejected(.detached)
    }
    if host.isReadOnly { return .rejected(.readOnly) }
    if model.marked != nil { return .rejected(.composing) }
    let paragraphs = model.document.paragraphs
    guard paragraphs.indices.contains(paragraph) else {
      return .rejected(.invalidRange)
    }
    let paragraphID = paragraphs[paragraph].id
    var resizeOutcome: EditorAttachmentResizeOutcome = .rejected(.noChange)
    host.performEdit {
      resizeOutcome = session.currentAttachmentResizer().clearSize(
        forParagraphID: paragraphID,
        in: model,
        layout: layout,
        visibleRect: host.visibleRect,
        isReadOnly: host.isReadOnly
      )
    }
    session.syncState()
    switch resizeOutcome {
    case .applied:
      return .applied
    case .rejected(let rejection):
      return .rejected(rejection)
    case .notAttachment:
      return .rejected(.invalidRange)
    case .previewed, .cancelled, .unsupportedSyntax, .invalidSize:
      return .rejected(.noChange)
    }
  }

  @discardableResult
  public func cancelPreview(forParagraphID paragraphID: Int) -> EditorAttachmentResizeOutcome {
    guard let host = session.activeHost(), let model = host.model, let layout = host.layout else {
      return .rejected(.detached)
    }
    let outcome = session.currentAttachmentResizer().cancelPreview(
      forParagraphID: paragraphID,
      in: model,
      layout: layout,
      visibleRect: host.visibleRect
    )
    if outcome == .cancelled {
      host.refreshAfterAttachmentPreview()
    }
    session.syncState()
    return outcome
  }

  @discardableResult
  public func replaceWithText(_ text: String, atParagraph paragraph: Int) -> EditorCommandOutcome {
    replaceAttachment(atParagraph: paragraph, requiresNonEmptyURL: nil) {
      resizer, paragraphID, model, isReadOnly in
      resizer.replaceWithText(
        text,
        forParagraphID: paragraphID,
        in: model,
        isReadOnly: isReadOnly
      )
    }
  }

  @discardableResult
  public func replaceWithLink(
    title: String, url: String, atParagraph paragraph: Int
  ) -> EditorCommandOutcome {
    replaceAttachment(atParagraph: paragraph, requiresNonEmptyURL: url) {
      resizer, paragraphID, model, isReadOnly in
      resizer.replaceWithLink(
        title: title,
        url: url,
        forParagraphID: paragraphID,
        in: model,
        isReadOnly: isReadOnly
      )
    }
  }

  @discardableResult
  public func updateMetadata(
    alt: String, title: String?, atParagraph index: Int? = nil
  ) -> EditorCommandOutcome {
    guard let host = session.activeHost(), let model = host.model, let layout = host.layout else {
      return .rejected(.detached)
    }
    if host.isReadOnly { return .rejected(.readOnly) }
    if model.marked != nil { return .rejected(.composing) }
    let targetIndex = index ?? model.caret.paragraph
    let paragraphs = model.document.paragraphs
    guard paragraphs.indices.contains(targetIndex) else {
      return .rejected(.invalidRange)
    }
    let resizer = session.currentAttachmentResizer()
    guard let reference = resizer.attachment(at: targetIndex, in: model) else {
      return .rejected(.invalidRange)
    }
    if alt == reference.alt && title == reference.title {
      return .rejected(.noChange)
    }
    let paragraphID = paragraphs[targetIndex].id
    var outcome: EditorCommandOutcome = .rejected(.noChange)
    host.performEdit {
      outcome = resizer.updateMetadata(
        alt: alt,
        title: title,
        forParagraphID: paragraphID,
        in: model,
        layout: layout,
        visibleRect: host.visibleRect,
        isReadOnly: host.isReadOnly
      )
    }
    session.syncState()
    return outcome
  }

  private func replaceAttachment(
    atParagraph paragraph: Int,
    requiresNonEmptyURL url: String?,
    action: (EditorAttachmentResizer, Int, EditorModel, Bool) -> EditorCommandOutcome
  ) -> EditorCommandOutcome {
    guard let host = session.activeHost(), let model = host.model else {
      return .rejected(.detached)
    }
    if host.isReadOnly { return .rejected(.readOnly) }
    if model.marked != nil { return .rejected(.composing) }
    if let url, url.isEmpty { return .rejected(.invalidRange) }
    let paragraphs = model.document.paragraphs
    guard paragraphs.indices.contains(paragraph) else {
      return .rejected(.invalidRange)
    }
    let resizer = session.currentAttachmentResizer()
    guard resizer.attachment(at: paragraph, in: model) != nil else {
      return .rejected(.invalidRange)
    }
    let paragraphID = paragraphs[paragraph].id
    var outcome = EditorCommandOutcome.rejected(.noChange)
    host.performEdit {
      outcome = action(resizer, paragraphID, model, host.isReadOnly)
    }
    session.syncState()
    return outcome
  }
}
