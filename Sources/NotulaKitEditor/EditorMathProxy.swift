import CoreGraphics
import NotulaKit

@MainActor
public struct EditorMathProxy {
  private let session: NotulaEditorSession

  init(session: NotulaEditorSession) {
    self.session = session
  }

  public func visibleTargets() -> [EditorMathTarget] {
    guard let host = session.activeHost(), let model = host.model, let layout = host.layout else {
      return []
    }
    return EditorMathEditor.targets(in: host.visibleRect, model: model, layout: layout)
  }

  public func target(at position: TextPosition) -> EditorMathTarget? {
    guard let host = session.activeHost(), let model = host.model, let layout = host.layout else {
      return nil
    }
    return EditorMathEditor.target(at: position, in: model, layout: layout)
  }

  public func target(at point: CGPoint) -> EditorMathTarget? {
    guard let host = session.activeHost(), let model = host.model, let layout = host.layout else {
      return nil
    }
    return EditorMathEditor.target(at: point, in: model, layout: layout)
  }

  @discardableResult
  public func replaceLatex(of target: EditorMathTarget, with latex: String) -> EditorCommandOutcome
  {
    guard let host = session.activeHost(), let model = host.model else {
      return .rejected(.detached)
    }
    if host.isReadOnly { return .rejected(.readOnly) }
    if model.marked != nil { return .rejected(.composing) }
    var outcome: EditorCommandOutcome = .rejected(.noChange)
    host.performEdit {
      outcome = EditorMathEditor.replaceLatex(
        of: target, with: latex, in: model, isReadOnly: host.isReadOnly
      )
    }
    session.syncState()
    return outcome
  }
}
