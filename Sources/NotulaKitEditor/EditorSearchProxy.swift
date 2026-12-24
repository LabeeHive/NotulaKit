import CoreGraphics
import NotulaKit

@MainActor
public struct EditorSearchProxy {
  private let session: NotulaEditorSession

  public var matches: [FindMatch] {
    session.currentSearchSession()?.matches ?? []
  }

  public var currentIndex: Int? {
    session.currentSearchSession()?.currentIndex
  }

  public var options: FindOptions {
    session.currentSearchSession()?.options ?? .default
  }

  init(session: NotulaEditorSession) {
    self.session = session
  }

  @discardableResult
  public func search(_ query: String) -> [FindMatch] {
    search(query, options: .default)
  }

  @discardableResult
  public func search(_ query: String, options: FindOptions) -> [FindMatch] {
    guard let host = session.activeHost(), let searchSession = session.currentSearchSession() else {
      return []
    }
    let matches = searchSession.search(query, options: options)
    host.updateSearchHighlights(searchSession.matches, activeIndex: searchSession.currentIndex)
    return matches
  }

  @discardableResult
  public func next() -> FindMatch? {
    guard let host = session.activeHost(), let searchSession = session.currentSearchSession() else {
      return nil
    }
    guard !searchSession.matches.isEmpty else { return nil }
    discardMarkedTextIfNeeded(for: host)
    let match = searchSession.next()
    if let match {
      expandCollapsedSections(for: [match], visibleRect: host.visibleRect)
    }
    host.updateSearchHighlights(searchSession.matches, activeIndex: searchSession.currentIndex)
    if match != nil {
      host.notifySelectionChange()
      session.syncState()
    }
    return match
  }

  @discardableResult
  public func previous() -> FindMatch? {
    guard let host = session.activeHost(), let searchSession = session.currentSearchSession() else {
      return nil
    }
    guard !searchSession.matches.isEmpty else { return nil }
    discardMarkedTextIfNeeded(for: host)
    let match = searchSession.previous()
    if let match {
      expandCollapsedSections(for: [match], visibleRect: host.visibleRect)
    }
    host.updateSearchHighlights(searchSession.matches, activeIndex: searchSession.currentIndex)
    if match != nil {
      host.notifySelectionChange()
      session.syncState()
    }
    return match
  }

  @discardableResult
  public func selectMatch(at index: Int) -> FindMatch? {
    guard let host = session.activeHost(), let searchSession = session.currentSearchSession() else {
      return nil
    }
    guard searchSession.matches.indices.contains(index) else { return nil }
    discardMarkedTextIfNeeded(for: host)
    let match = searchSession.selectMatch(at: index)
    if let match {
      expandCollapsedSections(for: [match], visibleRect: host.visibleRect)
    }
    host.updateSearchHighlights(searchSession.matches, activeIndex: searchSession.currentIndex)
    if match != nil {
      host.notifySelectionChange()
      session.syncState()
    }
    return match
  }

  @discardableResult
  public func replaceCurrent(with replacement: String) -> EditorCommandOutcome {
    guard let host = session.activeHost(), let model = host.model,
      let searchSession = session.currentSearchSession()
    else {
      return .rejected(.detached)
    }
    if host.isReadOnly { return .rejected(.readOnly) }
    if model.marked != nil { return .rejected(.composing) }
    let targetMatch = searchSession.currentMatch
    var outcome: EditorCommandOutcome = .rejected(.noChange)
    host.performEdit {
      outcome = searchSession.replaceCurrent(with: replacement, isReadOnly: host.isReadOnly)
      if outcome == .applied, let targetMatch {
        expandCollapsedSections(for: [targetMatch], visibleRect: host.visibleRect)
      }
    }
    host.updateSearchHighlights(searchSession.matches, activeIndex: searchSession.currentIndex)
    session.syncState()
    return outcome
  }

  @discardableResult
  public func replaceAll(with replacement: String) -> EditorCommandOutcome {
    guard let host = session.activeHost(), let model = host.model,
      let searchSession = session.currentSearchSession()
    else {
      return .rejected(.detached)
    }
    if host.isReadOnly { return .rejected(.readOnly) }
    if model.marked != nil { return .rejected(.composing) }
    let targetMatches = searchSession.matches
    var outcome: EditorCommandOutcome = .rejected(.noChange)
    host.performEdit {
      outcome = searchSession.replaceAll(with: replacement, isReadOnly: host.isReadOnly)
      if outcome == .applied {
        expandCollapsedSections(for: targetMatches, visibleRect: host.visibleRect)
      }
    }
    host.updateSearchHighlights(searchSession.matches, activeIndex: searchSession.currentIndex)
    session.syncState()
    return outcome
  }

  public func clear() {
    guard let host = session.activeHost() else { return }
    session.currentSearchSession()?.clear()
    host.updateSearchHighlights([], activeIndex: nil)
  }

  private func expandCollapsedSections(for targetMatches: [FindMatch], visibleRect: CGRect) {
    guard !targetMatches.isEmpty,
      let outline = session.currentHeadingOutline(),
      let paragraphCount = session.activeHost()?.model?.document.count,
      paragraphCount > 0
    else {
      return
    }
    let maxParagraph = paragraphCount - 1
    var paragraphs: Set<Int> = []
    for match in targetMatches {
      let lower = min(max(match.start.paragraph, 0), maxParagraph)
      let upper = min(max(match.end.paragraph, lower), maxParagraph)
      for paragraph in lower...upper {
        paragraphs.insert(paragraph)
      }
    }
    outline.expandSections(containing: paragraphs, visibleRect: visibleRect)
  }

  private func discardMarkedTextIfNeeded(for host: any EditorHostProtocol) {
    if let platformHost = host as? PlatformEditorHost {
      platformHost.discardMarkedTextIfNeeded()
    } else if host.model?.marked != nil {
      host.model?.cancelComposition()
    }
  }
}
