import CoreGraphics
import NotulaKit

@MainActor
public struct EditorViewportProxy {
  private let session: NotulaEditorSession

  init(session: NotulaEditorSession) {
    self.session = session
  }

  public func viewRect(forDocumentRect rect: CGRect) -> CGRect? {
    session.viewRect(forDocumentRect: rect)
  }

  public func captureAnchor() -> EditorViewportAnchor? {
    guard let host = session.activeHost(), let model = host.model, let layout = host.layout else {
      return nil
    }
    let anchor = model.viewportAnchor(
      documentID: session.documentID,
      layout: layout,
      visibleRect: host.visibleRect
    )
    session.syncState()
    return anchor
  }

  @discardableResult
  public func scroll(to target: EditorScrollTarget, movesCaret: Bool = false) -> EditorScrollResult
  {
    guard let host = session.activeHost(), let model = host.model, let layout = host.layout else {
      return .rejected(.detached)
    }
    switch model.resolveScrollTarget(target, documentID: session.documentID, layout: layout) {
    case .failure(let rejection):
      return .rejected(rejection)
    case .success(let resolved):
      if movesCaret {
        model.setCaret(resolved.position)
      }
      let rect = layout.caretRect(resolved.position)
      host.scrollToViewportY(max(0, rect.minY - resolved.topOffset), movesCaret: movesCaret)
      session.syncState()
      return .scrolled(resolved.position)
    }
  }
}
