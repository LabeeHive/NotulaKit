import CoreGraphics
import Foundation
import NotulaKit
import Observation

#if os(macOS)
  import NotulaKitAppKit
#elseif os(iOS)
  import NotulaKitUIKit
#endif

@MainActor
@Observable
public final class NotulaEditorSession {
  static let detachedBlockCapabilities = EditorBlockCapabilities(
    targetRange: nil,
    canMoveUp: false,
    canMoveDown: false,
    canDuplicate: false,
    canDelete: false,
    isReadOnly: false
  )

  public let documentID: UUID
  public private(set) var selection: EditorSelectionSnapshot?
  public private(set) var caretParagraphContext: EditorCaretParagraphContext?
  public private(set) var viewportAnchor: EditorViewportAnchor?
  public private(set) var currentAlert: EditorAlertInfo?
  public private(set) var blockCapabilities = NotulaEditorSession.detachedBlockCapabilities
  public private(set) var highlightedBlockRange: ClosedRange<Int>?
  public private(set) var tableCellSelection: EditorTableCellSelection?
  public private(set) var isAttached = false
  public private(set) var isFocused = false
  @ObservationIgnored public var onInterceptPaste: ((String?, EditorInsertionAnchor) -> Bool)? {
    didSet { syncHostHooks() }
  }
  @ObservationIgnored public var onInterceptPastePayload: ((EditorPastePayload) -> Bool)? {
    didSet { syncHostHooks() }
  }
  @ObservationIgnored public var onDrop: ((EditorDropPayload) -> Bool)? {
    didSet { syncHostHooks() }
  }
  @ObservationIgnored public var onInterceptKey: ((EditorInterceptedKey) -> Bool)? {
    didSet { syncHostHooks() }
  }
  @ObservationIgnored public var onCaretParagraphChange: ((EditorCaretParagraphContext) -> Void)?
  @ObservationIgnored public var onMetrics: ((EditMetrics) -> Void)?

  @ObservationIgnored private var host: (any EditorHostProtocol)?
  @ObservationIgnored private var pendingHosts: [any EditorHostProtocol] = []
  @ObservationIgnored private var searchSession: EditorSearchSession?
  @ObservationIgnored private var headingOutline: EditorHeadingOutline?
  @ObservationIgnored private var attachmentResizer = EditorAttachmentResizer()
  @ObservationIgnored private var statisticsTracker = EditorDocumentStatisticsTracker()
  @ObservationIgnored private var isSyncingState = false

  public var formatting: EditorFormattingProxy { EditorFormattingProxy(session: self) }
  public var viewport: EditorViewportProxy { EditorViewportProxy(session: self) }
  public var search: EditorSearchProxy { EditorSearchProxy(session: self) }
  public var outline: EditorOutlineProxy { EditorOutlineProxy(session: self) }
  public var blocks: EditorBlockProxy { EditorBlockProxy(session: self) }
  public var table: EditorTableProxy { EditorTableProxy(session: self) }
  public var codeBlocks: EditorCodeBlockProxy { EditorCodeBlockProxy(session: self) }
  public var footnotes: EditorFootnoteProxy { EditorFootnoteProxy(session: self) }
  public var math: EditorMathProxy { EditorMathProxy(session: self) }
  public var attachments: EditorAttachmentProxy { EditorAttachmentProxy(session: self) }
  public var insertion: EditorInsertionProxy { EditorInsertionProxy(session: self) }
  public var completion: EditorCompletionProxy { EditorCompletionProxy(session: self) }
  public var hasPendingExport: Bool { activeHost()?.hasPendingExport ?? false }

  public init(documentID: UUID) {
    self.documentID = documentID
  }

  public convenience init() {
    self.init(documentID: Self.makeDocumentID())
  }

  public func focus() {
    guard let host = activeHost() else { return }
    host.focus()
    syncState()
  }

  public func refresh() {
    syncState()
  }

  public func flushExport() {
    guard let host = activeHost() else { return }
    host.flushExport()
  }

  public func documentStatistics() -> EditorDocumentStatistics? {
    guard let host = activeHost(), let model = host.model else { return nil }
    return statisticsTracker.statistics(for: model)
  }

  public func viewRect(forDocumentRect rect: CGRect) -> CGRect? {
    guard let host = activeHost() else { return nil }
    return host.viewRect(forDocumentRect: rect)
  }

  #if os(macOS)
    func attachView(_ view: NoteTextView) {
      view.bridgeDocumentID = documentID
      if let current = host as? PlatformEditorHost, current.view === view {
        syncState()
        return
      }
      pendingHosts.removeAll { ($0 as? PlatformEditorHost)?.view === view || !$0.isAlive }
      attachHost(PlatformEditorHost(view: view))
    }

    func detachView(_ view: NoteTextView) {
      pendingHosts.removeAll { ($0 as? PlatformEditorHost)?.view === view || !$0.isAlive }
      guard let current = host as? PlatformEditorHost, current.view === view else { return }
      detachHost(current)
    }
  #elseif os(iOS)
    func attachView(_ view: NoteEditorView) {
      view.bridgeDocumentID = documentID
      if let current = host as? PlatformEditorHost, current.view === view {
        syncState()
        return
      }
      pendingHosts.removeAll { ($0 as? PlatformEditorHost)?.view === view || !$0.isAlive }
      attachHost(PlatformEditorHost(view: view))
    }

    func detachView(_ view: NoteEditorView) {
      pendingHosts.removeAll { ($0 as? PlatformEditorHost)?.view === view || !$0.isAlive }
      guard let current = host as? PlatformEditorHost, current.view === view else { return }
      detachHost(current)
    }
  #endif

  func attachHost(_ newHost: any EditorHostProtocol) {
    pendingHosts.removeAll { $0 === newHost || !$0.isAlive }
    if let existing = host, existing.isAlive, existing !== newHost {
      pendingHosts.append(newHost)
      return
    }
    host = newHost
    searchSession = nil
    headingOutline = nil
    attachmentResizer = EditorAttachmentResizer()
    statisticsTracker.reset()
    newHost.onStateChange = { [weak self, weak newHost] in
      guard let self, let newHost, self.host === newHost else { return }
      self.syncState()
    }
    newHost.onMetrics = { [weak self, weak newHost] metrics in
      guard let self, let newHost, self.host === newHost else { return }
      self.onMetrics?(metrics)
    }
    syncHostHooks(on: newHost)
    syncState()
  }

  func detachHost(_ target: any EditorHostProtocol) {
    pendingHosts.removeAll { $0 === target || !$0.isAlive }
    guard host === target else { return }
    target.onStateChange = nil
    target.onMetrics = nil
    target.onBeforePaste = nil
    target.onBeforeRichPaste = nil
    target.onDropItems = nil
    target.onInterceptKey = nil
    target.updateSearchHighlights([], activeIndex: nil)
    target.updateHighlightedBlockRange(nil)
    target.tableCellSelection = nil
    host = nil
    while let next = pendingHosts.popLast() {
      guard next.isAlive else { continue }
      attachHost(next)
      return
    }
    searchSession = nil
    headingOutline = nil
    statisticsTracker.reset()
    isAttached = false
    isFocused = false
    selection = nil
    caretParagraphContext = nil
    viewportAnchor = nil
    currentAlert = nil
    blockCapabilities = Self.detachedBlockCapabilities
    highlightedBlockRange = nil
    tableCellSelection = nil
  }

  func activeHost() -> (any EditorHostProtocol)? {
    guard let host else { return nil }
    guard host.isAlive else {
      detachHost(host)
      return self.host?.isAlive == true ? self.host : nil
    }
    return host
  }

  func currentSearchSession() -> EditorSearchSession? {
    guard let host = activeHost(), let model = host.model else { return nil }
    if let existing = searchSession, existing.model === model {
      return existing
    }
    let created = EditorSearchSession(model: model)
    searchSession = created
    return created
  }

  func currentHeadingOutline() -> EditorHeadingOutline? {
    guard let host = activeHost(), let model = host.model, let layout = host.layout else {
      return nil
    }
    if let hostOutline = host.headingOutline,
      hostOutline.model === model, hostOutline.layout === layout
    {
      return hostOutline
    }
    if let existing = headingOutline, existing.model === model, existing.layout === layout {
      return existing
    }
    let created = EditorHeadingOutline(model: model, layout: layout)
    headingOutline = created
    return created
  }

  func currentAttachmentResizer() -> EditorAttachmentResizer {
    activeHost()?.attachmentResizer ?? attachmentResizer
  }

  func setHighlightedBlockRange(_ range: ClosedRange<Int>?) {
    guard let host = activeHost() else {
      if highlightedBlockRange != nil { highlightedBlockRange = nil }
      return
    }
    if highlightedBlockRange != range {
      highlightedBlockRange = range
    }
    host.updateHighlightedBlockRange(range)
  }

  func syncState() {
    guard !isSyncingState else { return }
    isSyncingState = true
    var changedCaretParagraph: EditorCaretParagraphContext?
    do {
      defer { isSyncingState = false }
      guard let host = activeHost(), let model = host.model, let layout = host.layout else {
        if isAttached { isAttached = false }
        if isFocused { isFocused = false }
        if selection != nil { selection = nil }
        if caretParagraphContext != nil { caretParagraphContext = nil }
        if viewportAnchor != nil { viewportAnchor = nil }
        if currentAlert != nil { currentAlert = nil }
        if blockCapabilities != Self.detachedBlockCapabilities {
          blockCapabilities = Self.detachedBlockCapabilities
        }
        if highlightedBlockRange != nil { highlightedBlockRange = nil }
        if tableCellSelection != nil { tableCellSelection = nil }
        return
      }
      if !isAttached { isAttached = true }
      if isFocused != host.isFocused { isFocused = host.isFocused }
      let nextSelection = model.selectionSnapshot(
        documentID: documentID,
        layout: layout,
        isFocused: host.isFocused,
        isReadOnly: host.isReadOnly,
        upstream: host.isUpstream,
        viewRectTransform: { host.viewRect(forDocumentRect: $0) }
      )
      if selection != nextSelection {
        selection = nextSelection
      }
      let nextCaretParagraph = model.caretParagraphContext()
      if caretParagraphContext != nextCaretParagraph {
        caretParagraphContext = nextCaretParagraph
        changedCaretParagraph = nextCaretParagraph
      }
      let nextViewport = model.viewportAnchor(
        documentID: documentID,
        layout: layout,
        visibleRect: host.visibleRect
      )
      if viewportAnchor != nextViewport {
        viewportAnchor = nextViewport
      }
      let nextAlert = EditorAlertOperations.currentAlert(in: model)
      if currentAlert != nextAlert {
        currentAlert = nextAlert
      }
      let nextCapabilities = EditorBlockOperations.capabilities(
        in: model, isReadOnly: host.isReadOnly)
      if blockCapabilities != nextCapabilities {
        blockCapabilities = nextCapabilities
      }
      let nextHighlightedRange = host.highlightedBlockRange
      if highlightedBlockRange != nextHighlightedRange {
        highlightedBlockRange = nextHighlightedRange
      }
      let nextTableCellSelection = host.tableCellSelection
      if tableCellSelection != nextTableCellSelection {
        tableCellSelection = nextTableCellSelection
      }
    }
    if let changedCaretParagraph {
      onCaretParagraphChange?(changedCaretParagraph)
    }
  }

  private func syncHostHooks() {
    guard let host = activeHost() else { return }
    syncHostHooks(on: host)
  }

  private func syncHostHooks(on targetHost: any EditorHostProtocol) {
    if onInterceptPaste != nil {
      targetHost.onBeforePaste = { [weak self, weak targetHost] text, position in
        guard let self, let targetHost, self.host === targetHost else { return false }
        guard let onInterceptPaste = self.onInterceptPaste else { return false }
        let explicitPosition: TextPosition? =
          (targetHost.model?.selection != nil && targetHost.model?.caret == position)
          ? nil : position
        guard let anchor = self.insertion.capture(at: explicitPosition) else { return false }
        return onInterceptPaste(text, anchor)
      }
    } else {
      targetHost.onBeforePaste = nil
    }
    if onInterceptPastePayload != nil {
      targetHost.onBeforeRichPaste = { [weak self, weak targetHost] rawContent, position in
        guard let self, let targetHost, self.host === targetHost else { return false }
        guard let onInterceptPastePayload = self.onInterceptPastePayload else { return false }
        let explicitPosition: TextPosition? =
          (targetHost.model?.selection != nil && targetHost.model?.caret == position)
          ? nil : position
        guard let anchor = self.insertion.capture(at: explicitPosition) else { return false }
        return onInterceptPastePayload(rawContent.payload(anchor: anchor))
      }
    } else {
      targetHost.onBeforeRichPaste = nil
    }
    if onDrop != nil {
      targetHost.onDropItems = { [weak self, weak targetHost] items, position in
        guard let self, let targetHost, self.host === targetHost else { return false }
        guard let onDrop = self.onDrop else { return false }
        guard let anchor = self.insertion.capture(at: position) else { return false }
        return onDrop(EditorDropPayload(items: items, anchor: anchor))
      }
    } else {
      targetHost.onDropItems = nil
    }
    if onInterceptKey != nil {
      targetHost.onInterceptKey = { [weak self, weak targetHost] key in
        guard let self, let targetHost, self.host === targetHost else { return false }
        guard let onInterceptKey = self.onInterceptKey else { return false }
        return onInterceptKey(key)
      }
    } else {
      targetHost.onInterceptKey = nil
    }
  }

  private static func makeDocumentID() -> UUID { Live.makeDocumentID() }
}
