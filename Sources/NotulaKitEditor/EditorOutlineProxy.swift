import CoreGraphics
import NotulaKit

@MainActor
public struct EditorOutlineProxy {
  private let session: NotulaEditorSession

  init(session: NotulaEditorSession) {
    self.session = session
  }

  public func headings() -> [EditorHeadingItem] {
    session.currentHeadingOutline()?.items() ?? []
  }

  public func isCollapsed(headingID: Int) -> Bool {
    session.currentHeadingOutline()?.isCollapsed(headingID: headingID) ?? false
  }

  public func containingSection(atParagraph paragraphIndex: Int) -> EditorContainingSectionInfo? {
    session.currentHeadingOutline()?.containingSection(forParagraphIndex: paragraphIndex)
  }

  public func containingSection(forParagraphID paragraphID: Int) -> EditorContainingSectionInfo? {
    session.currentHeadingOutline()?.containingSection(forParagraphID: paragraphID)
  }

  public func containingSectionAtCaret() -> EditorContainingSectionInfo? {
    session.currentHeadingOutline()?.containingSectionAtCaret()
  }

  @discardableResult
  public func setCollapsed(_ isCollapsed: Bool, headingID: Int) -> CGFloat {
    guard let host = session.activeHost(), let outline = session.currentHeadingOutline() else {
      return 0
    }
    let delta = outline.setCollapsed(
      isCollapsed, headingID: headingID, visibleRect: host.visibleRect
    )
    host.notifySelectionChange()
    session.syncState()
    return delta
  }

  @discardableResult
  public func setCollapsed(_ isCollapsed: Bool, forParagraphIDs paragraphIDs: Set<Int>) -> CGFloat {
    guard !paragraphIDs.isEmpty,
      let host = session.activeHost(),
      let outline = session.currentHeadingOutline()
    else {
      return 0
    }
    let delta = outline.setCollapsed(
      isCollapsed, forParagraphIDs: paragraphIDs, visibleRect: host.visibleRect
    )
    host.notifySelectionChange()
    session.syncState()
    return delta
  }

  @discardableResult
  public func setCollapsed(_ isCollapsed: Bool, atParagraphIndex paragraphIndex: Int) -> CGFloat {
    guard let host = session.activeHost(), let outline = session.currentHeadingOutline() else {
      return 0
    }
    let delta = outline.setCollapsed(
      isCollapsed, atParagraphIndex: paragraphIndex, visibleRect: host.visibleRect
    )
    host.notifySelectionChange()
    session.syncState()
    return delta
  }

  @discardableResult
  public func toggleCollapsed(headingID: Int) -> CGFloat {
    guard let outline = session.currentHeadingOutline() else { return 0 }
    return setCollapsed(!outline.isCollapsed(headingID: headingID), headingID: headingID)
  }

  @discardableResult
  public func toggleCollapsed(atParagraphIndex paragraphIndex: Int) -> CGFloat {
    guard let host = session.activeHost(), let outline = session.currentHeadingOutline() else {
      return 0
    }
    let delta = outline.toggleCollapsed(
      atParagraphIndex: paragraphIndex, visibleRect: host.visibleRect
    )
    host.notifySelectionChange()
    session.syncState()
    return delta
  }

  @discardableResult
  public func expandSections(containing paragraphIndices: Set<Int>) -> CGFloat {
    guard let host = session.activeHost(), let outline = session.currentHeadingOutline() else {
      return 0
    }
    let delta = outline.expandSections(
      containing: paragraphIndices, visibleRect: host.visibleRect
    )
    host.notifySelectionChange()
    session.syncState()
    return delta
  }

  @discardableResult
  public func expandSections(containing paragraphIndex: Int) -> CGFloat {
    expandSections(containing: [paragraphIndex])
  }

  @discardableResult
  public func collapseAll() -> CGFloat {
    guard let host = session.activeHost(), let outline = session.currentHeadingOutline() else {
      return 0
    }
    let delta = outline.collapseAll(visibleRect: host.visibleRect)
    host.notifySelectionChange()
    session.syncState()
    return delta
  }

  @discardableResult
  public func expandAll() -> CGFloat {
    guard let host = session.activeHost(), let outline = session.currentHeadingOutline() else {
      return 0
    }
    let delta = outline.expandAll(visibleRect: host.visibleRect)
    host.notifySelectionChange()
    session.syncState()
    return delta
  }
}
