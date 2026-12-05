import CoreGraphics
import NotulaKit

@MainActor
public struct EditorCodeBlockProxy {
  private let session: NotulaEditorSession

  init(session: NotulaEditorSession) {
    self.session = session
  }

  public func visible() -> [EditorCodeBlockInfo] {
    guard let host = session.activeHost(), let model = host.model, let layout = host.layout else {
      return []
    }
    return EditorCodeBlockQuery.codeBlocks(in: host.visibleRect, model: model, layout: layout)
  }

  public func at(paragraph: Int) -> EditorCodeBlockInfo? {
    guard let host = session.activeHost(), let model = host.model, let layout = host.layout else {
      return nil
    }
    return EditorCodeBlockQuery.codeBlock(at: paragraph, model: model, layout: layout)
  }

  public func at(point: CGPoint) -> EditorCodeBlockInfo? {
    guard let host = session.activeHost(), let model = host.model, let layout = host.layout else {
      return nil
    }
    return EditorCodeBlockQuery.codeBlock(at: point, model: model, layout: layout)
  }

  public func visibleSummaries() -> [EditorCodeBlockSummary] {
    guard let host = session.activeHost(), let model = host.model, let layout = host.layout else {
      return []
    }
    return EditorCodeBlockQuery.summaries(in: host.visibleRect, model: model, layout: layout)
  }

  public func allSummaries() -> [EditorCodeBlockSummary] {
    guard let host = session.activeHost(), let model = host.model else {
      return []
    }
    if let layout = host.layout {
      return EditorCodeBlockQuery.allSummaries(model: model, layout: layout)
    }
    return EditorCodeBlockQuery.allSummaries(model: model)
  }

  public func summaryAtCaret() -> EditorCodeBlockSummary? {
    guard let host = session.activeHost(), let model = host.model, let layout = host.layout else {
      return nil
    }
    return EditorCodeBlockQuery.summary(at: model.caret.paragraph, model: model, layout: layout)
  }

  public func summary(atParagraph paragraph: Int) -> EditorCodeBlockSummary? {
    guard let host = session.activeHost(), let model = host.model, let layout = host.layout else {
      return nil
    }
    return EditorCodeBlockQuery.summary(at: paragraph, model: model, layout: layout)
  }

  public func summary(atPoint point: CGPoint) -> EditorCodeBlockSummary? {
    guard let host = session.activeHost(), let model = host.model, let layout = host.layout else {
      return nil
    }
    return EditorCodeBlockQuery.summary(at: point, model: model, layout: layout)
  }

  public func summary(withID id: Int) -> EditorCodeBlockSummary? {
    guard let host = session.activeHost(), let model = host.model, let layout = host.layout else {
      return nil
    }
    return EditorCodeBlockQuery.summary(withID: id, model: model, layout: layout)
  }

  public func body(for blockID: Int) -> String? {
    guard let host = session.activeHost(), let model = host.model else {
      return nil
    }
    return EditorCodeBlockQuery.body(forCodeBlockID: blockID, in: model)
  }

  @discardableResult
  public func setLanguage(_ language: String, for blockID: Int) -> EditorCommandOutcome {
    guard let host = session.activeHost(), let model = host.model else {
      return .rejected(.detached)
    }
    if host.isReadOnly { return .rejected(.readOnly) }
    if model.marked != nil { return .rejected(.composing) }
    var outcome: EditorCommandOutcome = .rejected(.noChange)
    host.performEdit {
      outcome = EditorCodeBlockQuery.setLanguage(
        language, for: blockID, in: model, isReadOnly: host.isReadOnly
      )
    }
    session.syncState()
    return outcome
  }
}
