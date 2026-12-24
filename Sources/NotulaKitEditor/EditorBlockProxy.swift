import CoreGraphics
import NotulaKit

@MainActor
public struct EditorBlockProxy {
  private let session: NotulaEditorSession

  public var capabilities: EditorBlockCapabilities {
    guard let host = session.activeHost(), let model = host.model else {
      return NotulaEditorSession.detachedBlockCapabilities
    }
    return EditorBlockOperations.capabilities(in: model, isReadOnly: host.isReadOnly)
  }

  public var currentAlert: EditorAlertInfo? {
    guard let host = session.activeHost(), let model = host.model else {
      return nil
    }
    return EditorAlertOperations.currentAlert(in: model)
  }

  public var highlightedRange: ClosedRange<Int>? {
    session.highlightedBlockRange
  }

  init(session: NotulaEditorSession) {
    self.session = session
  }

  public func resolveRange() -> Result<EditorBlockRange, EditorCommandRejection> {
    guard let host = session.activeHost(), let model = host.model else {
      return .failure(.detached)
    }
    return EditorBlockOperations.resolveRange(in: model)
  }

  public func highlightTargetRange(_ range: ClosedRange<Int>?) {
    session.setHighlightedBlockRange(range)
  }

  public func beginHighlightTargetRange() {
    session.setHighlightedBlockRange(capabilities.targetRange)
  }

  public func endHighlightTargetRange() {
    session.setHighlightedBlockRange(nil)
  }

  @discardableResult
  public func moveUp() -> EditorCommandOutcome {
    perform { model, isReadOnly in
      EditorBlockOperations.moveUp(in: model, isReadOnly: isReadOnly)
    }
  }

  @discardableResult
  public func moveDown() -> EditorCommandOutcome {
    perform { model, isReadOnly in
      EditorBlockOperations.moveDown(in: model, isReadOnly: isReadOnly)
    }
  }

  @discardableResult
  public func duplicate() -> EditorCommandOutcome {
    perform { model, isReadOnly in
      EditorBlockOperations.duplicate(in: model, isReadOnly: isReadOnly)
    }
  }

  @discardableResult
  public func delete() -> EditorCommandOutcome {
    perform { model, isReadOnly in
      EditorBlockOperations.delete(in: model, isReadOnly: isReadOnly)
    }
  }

  public func availableTargets() -> [EditorBlockTarget] {
    guard let host = session.activeHost(), let model = host.model else { return [] }
    return EditorBlockConverter.availableTargets(in: model, isReadOnly: host.isReadOnly)
  }

  @discardableResult
  public func convert(
    to target: EditorBlockTarget, consuming range: Range<Int>? = nil
  ) -> EditorCommandOutcome {
    perform { model, isReadOnly in
      EditorBlockConverter.convert(target, in: model, consuming: range, isReadOnly: isReadOnly)
    }
  }

  @discardableResult
  public func setAlertKind(_ kind: AlertKind) -> EditorCommandOutcome {
    perform { model, isReadOnly in
      EditorAlertOperations.setAlertKind(kind, in: model, isReadOnly: isReadOnly)
    }
  }

  @discardableResult
  public func revertAlertToQuote() -> EditorCommandOutcome {
    perform { model, isReadOnly in
      EditorAlertOperations.revertToQuote(in: model, isReadOnly: isReadOnly)
    }
  }

  public func isCalloutCollapsed(atParagraph index: Int) -> Bool {
    guard let host = session.activeHost(), let model = host.model, let layout = host.layout else {
      return false
    }
    return layout.isCalloutCollapsed(at: index, in: model.document)
  }

  public func isCurrentCalloutCollapsed() -> Bool {
    guard let host = session.activeHost(),
      let model = host.model,
      let layout = host.layout,
      let headerIndex = EditorAlertOperations.calloutHeaderIndex(
        containing: model.caret.paragraph, in: model.document)
    else {
      return false
    }
    return layout.isCalloutCollapsed(at: headerIndex, in: model.document)
  }

  @discardableResult
  public func toggleCalloutFold(atParagraph index: Int) -> CGFloat {
    guard let host = session.activeHost(), let model = host.model, let layout = host.layout else {
      return 0
    }
    return setCalloutCollapsed(
      !layout.isCalloutCollapsed(at: index, in: model.document), atParagraph: index)
  }

  @discardableResult
  public func setCalloutCollapsed(_ collapsed: Bool, atParagraph index: Int) -> CGFloat {
    guard let host = session.activeHost(), let model = host.model, let layout = host.layout else {
      return 0
    }
    let bodyIDs = layout.calloutBodyParagraphIDs(forHeaderAt: index, in: model.document)
    guard !bodyIDs.isEmpty else { return 0 }
    let wasCollapsed = layout.isCalloutCollapsed(at: index, in: model.document)
    let delta = layout.setCalloutCollapsed(
      collapsed, at: index, in: model.document, viewportTop: host.visibleRect.minY)
    let didEvacuate =
      collapsed
      && evacuateCaretFromCollapsedCallout(
        headerIndex: index, in: model, layout: layout, host: host)
    let isNowCollapsed = layout.isCalloutCollapsed(at: index, in: model.document)
    if didEvacuate || delta != 0 || isNowCollapsed != wasCollapsed {
      host.notifySelectionChange()
      session.syncState()
    }
    return delta
  }

  @discardableResult
  public func toggleCurrentCalloutFold() -> CGFloat {
    guard let host = session.activeHost(),
      let model = host.model,
      let headerIndex = EditorAlertOperations.calloutHeaderIndex(
        containing: model.caret.paragraph, in: model.document)
    else {
      return 0
    }
    return toggleCalloutFold(atParagraph: headerIndex)
  }

  @discardableResult
  public func setCurrentCalloutCollapsed(_ collapsed: Bool) -> CGFloat {
    guard let host = session.activeHost(),
      let model = host.model,
      let headerIndex = EditorAlertOperations.calloutHeaderIndex(
        containing: model.caret.paragraph, in: model.document)
    else {
      return 0
    }
    return setCalloutCollapsed(collapsed, atParagraph: headerIndex)
  }

  // MARK: - Private methods

  private func evacuateCaretFromCollapsedCallout(
    headerIndex: Int, in model: EditorModel, layout: NoteLayout, host: any EditorHostProtocol
  ) -> Bool {
    let paragraphs = model.document.paragraphs
    guard !paragraphs.isEmpty else { return false }
    let caretIndex = model.caret.paragraph
    let anchorIndex = model.anchor?.paragraph
    let isCaretHidden =
      caretIndex >= 0 && caretIndex < paragraphs.count
      && layout.isCollapsed(paragraphID: paragraphs[caretIndex].id)
    let isAnchorHidden =
      anchorIndex.map { index in
        index >= 0 && index < paragraphs.count
          && layout.isCollapsed(paragraphID: paragraphs[index].id)
      } ?? false
    guard isCaretHidden || isAnchorHidden else { return false }
    if model.marked != nil {
      if let platformHost = host as? PlatformEditorHost {
        platformHost.discardMarkedTextIfNeeded()
      } else {
        model.cancelComposition()
      }
    }
    if headerIndex >= 0, headerIndex < paragraphs.count,
      !layout.isCollapsed(paragraphID: paragraphs[headerIndex].id)
    {
      model.setCaret(TextPosition(paragraph: headerIndex, offset: 0))
      return true
    }
    let targetParagraph = isCaretHidden ? caretIndex : (anchorIndex ?? caretIndex)
    if let fallback = stride(from: targetParagraph, through: 0, by: -1).first(where: { index in
      !layout.isCollapsed(paragraphID: paragraphs[index].id)
    }) {
      model.setCaret(TextPosition(paragraph: fallback, offset: 0))
      return true
    }
    return false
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
