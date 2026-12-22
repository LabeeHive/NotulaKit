import AppKit
import NotulaKit
import NotulaMarkdownKit
import QuartzCore

@MainActor
package final class NoteTextView: NSView, @MainActor NSTextInputClient,
  NSUserInterfaceValidations
{
  private struct ActiveResizeDrag {
    let paragraphID: Int
    let startPoint: CGPoint
    let initialWidth: CGFloat
    let maxWidth: CGFloat
    var currentWidth: CGFloat
  }

  private static let minAttachmentResizeWidth: CGFloat = 48
  private static let markdownPasteboardType = NSPasteboard.PasteboardType(
    "jp.labee.NotulaKit.markdown")
  private static let fragmentPasteboardType = NSPasteboard.PasteboardType(
    "jp.labee.NotulaKit.fragment")
  private static let legacyMarkdownPasteboardType = NSPasteboard.PasteboardType(
    "net.daringfireball.markdown")

  package private(set) var model: EditorModel
  package let layout: NoteLayout
  package private(set) var headingOutline: EditorHeadingOutline
  package private(set) var attachmentResizer = EditorAttachmentResizer()
  package var attachmentAdapters: [any AttachmentSyntaxAdapterProtocol]
  package var attachmentRevision = 0 {
    didSet {
      guard attachmentRevision != oldValue else { return }
      prepareVisible()
      updateCaret()
    }
  }
  package var localization: EditorLocalization = .default
  package var exportStrategy: EditorExportStrategy = .debounced(
    EditorExportStrategy.defaultDebounce
  )
  {
    didSet {
      if isExportingImmediately, pendingExport != nil {
        flushExport()
      }
    }
  }
  var editorAccessibilityLabel: String?
  package var onChange: ((String) -> Void)?
  package var onMetrics: ((EditMetrics) -> Void)?
  package var onBridgeMetrics: ((EditMetrics) -> Void)?
  package var onSelectionChange: (() -> Void)?
  package var onAttachmentActivate: ((AttachmentReference) -> Void)?
  package var onLinkActivate: ((LinkActivation) -> Bool)?
  package var onFootnoteActivate: ((FootnoteActivation) -> Bool)?
  package var onMathActivate: ((EditorMathTarget) -> Bool)?
  package var linkOpener: ((URL) -> Void)?
  package var bridgeDocumentID: UUID
  package var isReadOnly = false {
    didSet {
      guard isReadOnly != oldValue else { return }
      if isReadOnly {
        cancelAllAttachmentPreviews()
        if model.marked != nil {
          model.cancelComposition()
          inputContext?.discardMarkedText()
        }
        if let coordinator = writingToolsCoordinator, coordinator.state != .inactive {
          coordinator.stopWritingTools()
        }
      }
      updateCaret()
      needsDisplay = true
      window?.invalidateCursorRects(for: self)
      onBridgeStateChange?()
    }
  }
  package var onBridgeStateChange: (() -> Void)?
  package var onBeforePaste: ((String?, TextPosition) -> Bool)?
  package var onInterceptKey: ((EditorInterceptedKey) -> Bool)?
  package var searchHighlightMatches: [FindMatch] = [] {
    didSet {
      guard searchHighlightMatches != oldValue else { return }
      needsDisplay = true
    }
  }
  package var activeSearchMatchIndex: Int? {
    didSet {
      guard activeSearchMatchIndex != oldValue else { return }
      needsDisplay = true
    }
  }
  package var highlightedBlockRange: ClosedRange<Int>? {
    didSet {
      guard highlightedBlockRange != oldValue else { return }
      needsDisplay = true
    }
  }
  package var customTheme: NoteTheme? {
    didSet {
      if applyTheme() {
        relayout()
      }
    }
  }
  package private(set) var lastExported: String
  private(set) var metrics = EditMetrics()
  private let caretLayer = CALayer()
  private let contentLayer = CALayer()
  private var goalX: CGFloat?
  package var isUpstream = false
  private var isDragging = false
  private var dragAnchor: TextPosition?
  private var activeResizeDrag: ActiveResizeDrag?
  private var lastCollapsedParagraphIDs: Set<Int> = []
  private var pendingExport: Task<Void, Never>?
  private let markdownExporter = IncrementalMarkdownExporter()
  lazy var textCheckingClient = TextCheckingClient(view: self)
  package lazy var textChecking = NSTextCheckingController(client: textCheckingClient)
  package var annotations = TextAnnotations()
  var writingContexts: [UUID: Int] = [:]
  var isApplyingWritingTools = false
  var accessibilityLineCache: (key: AccessibilityLineKey, starts: [Int])?
  var accessibilityParagraphLineCache = AccessibilityLineKey.ParagraphCache()

  @objc var spellCheckingType: NSTextInputTraitType = .yes
  @objc var grammarCheckingType: NSTextInputTraitType = .yes
  @objc var autocorrectionType: NSTextInputTraitType = .no
  @objc var smartQuotesType: NSTextInputTraitType = .no
  @objc var smartDashesType: NSTextInputTraitType = .no
  @objc var smartInsertDeleteType: NSTextInputTraitType = .no
  @objc var textReplacementType: NSTextInputTraitType = .no
  @objc var dataDetectionType: NSTextInputTraitType = .no
  @objc var linkDetectionType: NSTextInputTraitType = .no
  @objc var textCompletionType: NSTextInputTraitType = .no
  @objc var inlinePredictionType: NSTextInputTraitType = .no
  @objc var mathExpressionCompletionType: NSTextInputTraitType = .no
  @objc var writingToolsBehavior: NSWritingToolsBehavior = .complete
  @objc var allowedWritingToolsResultOptions: NSWritingToolsResultOptions = [.plainText]

  package override var isFlipped: Bool { true }
  package override var acceptsFirstResponder: Bool { true }
  package override var isOpaque: Bool { false }

  package var hasPendingExport: Bool { pendingExport != nil }

  var isExportingImmediately: Bool {
    get {
      switch exportStrategy {
      case .immediate: true
      case .debounced(let duration): duration <= .zero
      }
    }
    set {
      exportStrategy = newValue ? .immediate : .debounced(EditorExportStrategy.defaultDebounce)
    }
  }

  var pasteboard: NSPasteboard = .general

  private var exportedRevision = 0

  private var isPreparing = false
  private var lastViewport: CGRect?

  // MARK: Drawing

  package override var wantsUpdateLayer: Bool { true }

  package var caretRect: CGRect {
    layout.caretRect(model.displayCaret, upstream: isUpstream && model.marked == nil)
  }

  package var onRequestLink: (() -> Void)?

  @objc package var unionRectInVisibleSelectedRange: NSRect {
    let range = model.linearMarked ?? model.linearSelection
    let start = model.position(linear: range.lowerBound)
    let end = model.position(linear: range.upperBound)
    var union = layout.caretRect(start)
    if start != end {
      for rect in layout.selectionRects(from: start, to: end, model: model, in: visibleRect) {
        union = union.union(rect)
      }
    }
    let visible = union.intersection(visibleRect)
    return screenRect(visible.isNull ? layout.caretRect(start) : visible)
  }

  @objc package var documentVisibleRect: NSRect { screenRect(visibleRect) }

  package var attachmentProvider: (any AttachmentProviderProtocol)? {
    get { layout.attachmentProvider }
    set {
      guard layout.attachmentProvider !== newValue else { return }
      layout.attachmentProvider = newValue
      relayout()
    }
  }

  package var codeHighlighter: (any CodeHighlighterProtocol)? {
    get { layout.codeHighlighter }
    set {
      guard layout.codeHighlighter !== newValue else { return }
      layout.codeHighlighter = newValue
      relayout()
    }
  }

  package var mathRenderer: (any MathRendererProtocol)? {
    get { layout.mathRenderer }
    set {
      guard layout.mathRenderer !== newValue else { return }
      layout.mathRenderer = newValue
      relayout()
    }
  }

  package init(
    markdown: String,
    attachmentAdapters: [any AttachmentSyntaxAdapterProtocol] = []
  ) {
    self.attachmentAdapters = attachmentAdapters
    bridgeDocumentID = Self.makeDocumentID()
    model = Self.makeModel(markdown: markdown, attachmentAdapters: attachmentAdapters)
    lastExported = markdown
    layout = NoteLayout(width: 400, theme: .standard(dark: false))
    headingOutline = EditorHeadingOutline(model: model, layout: layout)
    super.init(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
    wantsLayer = true
    caretLayer.isHidden = true
    caretLayer.actions = ["position": NSNull(), "bounds": NSNull(), "hidden": NSNull()]
    contentLayer.actions = [
      "position": NSNull(), "bounds": NSNull(), "contents": NSNull(), "frame": NSNull(),
    ]
    layer?.addSublayer(contentLayer)
    layer?.addSublayer(caretLayer)
    applyTheme()
    layout.update(model)
    if NSWritingToolsCoordinator.isWritingToolsAvailable {
      let coordinator = NSWritingToolsCoordinator(delegate: self)
      coordinator.preferredBehavior = .complete
      coordinator.preferredResultOptions = [.plainText]
      writingToolsCoordinator = coordinator
    }
  }

  package required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

  // MARK: Content

  package func load(markdown: String) {
    pendingExport?.cancel()
    pendingExport = nil
    activeResizeDrag = nil
    attachmentResizer = EditorAttachmentResizer()
    if model.marked != nil {
      model.cancelComposition()
    }
    inputContext?.discardMarkedText()
    if let coordinator = writingToolsCoordinator, coordinator.state != .inactive {
      coordinator.stopWritingTools()
    }
    writingContexts.removeAll()
    model = Self.makeModel(markdown: markdown, attachmentAdapters: attachmentAdapters)
    markdownExporter.reset()
    headingOutline = EditorHeadingOutline(model: model, layout: layout)
    lastCollapsedParagraphIDs = []
    lastExported = markdown
    exportedRevision = model.revision
    goalX = nil
    isUpstream = false
    annotations.removeAll()
    accessibilityLineCache = nil
    accessibilityParagraphLineCache.reset()
    searchHighlightMatches = []
    activeSearchMatchIndex = nil
    highlightedBlockRange = nil
    relayout()
    scrollToVisible(NSRect(x: 0, y: 0, width: 1, height: 1))
    considerVisibleTextChecking()
    onSelectionChange?()
    onBridgeStateChange?()
  }

  package func applyExternal(markdown: String) {
    guard !Self.areUTF8BytesEqual(markdown, lastExported) else { return }
    pendingExport?.cancel()
    pendingExport = nil
    cancelAllAttachmentPreviews()
    if model.marked != nil {
      model.cancelComposition()
      inputContext?.discardMarkedText()
    }
    if let coordinator = writingToolsCoordinator, coordinator.state != .inactive {
      coordinator.stopWritingTools()
    }
    writingContexts.removeAll()
    if model.applyExternal(
      source: markdown, codec: GFMMarkdownCodec(attachmentAdapters: attachmentAdapters))
    {
      markdownExporter.reset()
      lastExported = markdown
      exportedRevision = model.revision
      if !headingOutline.collapsedHeadingIDs.isEmpty {
        headingOutline.syncCollapsedState(visibleRect: viewportVisibleRect)
        lastCollapsedParagraphIDs = layout.collapsedParagraphIDs
      }
      relayout()
      considerVisibleTextChecking()
      onSelectionChange?()
      onBridgeStateChange?()
    }
  }

  package func flushExport() {
    guard pendingExport != nil else { return }
    pendingExport?.cancel()
    pendingExport = nil
    _ = exportNow(shouldNotifyMetrics: true)
  }

  // MARK: Layout

  package override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    applyTheme()
    relayout()
  }

  package func widthDidChange(_ width: CGFloat) {
    let viewport = enclosingScrollView?.contentView.bounds ?? visibleRect
    guard abs(layout.width - width) > 0.5 || lastViewport?.height != viewport.height else { return }
    let previous = lastViewport ?? viewport
    lastViewport = viewport
    let offset = layout.reflow(
      width: width, visible: previous, height: viewport.height,
      caret: window?.firstResponder === self ? model.displayCaret : nil,
      upstream: isUpstream && model.marked == nil)
    prepareVisible(anchoredAt: offset)
    updateCaret()
    window?.invalidateCursorRects(for: self)
    onBridgeStateChange?()
  }

  func prepareVisible(anchoredAt offset: CGFloat? = nil) {
    guard !isPreparing else { return }
    isPreparing = true
    defer { isPreparing = false }
    let clip = enclosingScrollView?.contentView
    var visible = clip.map { convert($0.bounds, from: $0) } ?? visibleRect
    if let offset { visible.origin.y = offset }
    var pinned = [model.caret.paragraph]
    if let selection = model.selection {
      pinned.append(selection.start.paragraph)
      pinned.append(selection.end.paragraph)
    }
    let delta = Instrumentation.interval("prepare") {
      layout.prepare(visible: visible, pinned: pinned)
    }
    resizeToFit()
    let target = min(max(0, visible.minY + delta), max(0, frame.height - visible.height))
    if let clip, offset != nil || abs(delta) > 0.5, abs(target - clip.bounds.minY) > 0.5 {
      clip.scroll(to: NSPoint(x: clip.bounds.minX, y: target))
      enclosingScrollView?.reflectScrolledClipView(clip)
    }
    if let clip, clip.bounds.size == lastViewport?.size { lastViewport = clip.bounds }
    needsDisplay = true
  }

  package override func viewDidMoveToSuperview() {
    super.viewDidMoveToSuperview()
    NotificationCenter.default.removeObserver(
      self, name: NSView.boundsDidChangeNotification, object: nil)
    NotificationCenter.default.removeObserver(
      self, name: NSView.frameDidChangeNotification, object: nil)
    guard let clip = enclosingScrollView?.contentView else { return }
    clip.postsBoundsChangedNotifications = true
    clip.postsFrameChangedNotifications = true
    NotificationCenter.default.addObserver(
      self, selector: #selector(clipViewBoundsDidChange(_:)),
      name: NSView.boundsDidChangeNotification, object: clip)
    NotificationCenter.default.addObserver(
      self, selector: #selector(clipViewFrameDidChange(_:)),
      name: NSView.frameDidChangeNotification, object: clip)
  }

  package override func updateLayer() {
    let clip = enclosingScrollView?.contentView
    let visible = (clip.map { convert($0.bounds, from: $0) } ?? visibleRect).intersection(bounds)
    guard !visible.isEmpty else {
      contentLayer.contents = nil
      return
    }
    let scale = window?.backingScaleFactor ?? 2
    let space = window?.colorSpace?.cgColorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)
    let image = Instrumentation.interval("render") {
      renderImage(of: visible, scale: scale, space: space)
    }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    contentLayer.contentsScale = scale
    contentLayer.frame = visible
    contentLayer.contents = image
    CATransaction.commit()
  }

  func snapshot(of rect: CGRect, scale: CGFloat) -> CGImage? {
    renderImage(
      of: rect, scale: scale,
      space: window?.colorSpace?.cgColorSpace ?? CGColorSpace(name: CGColorSpace.sRGB))
  }

  package override func draw(_ dirtyRect: NSRect) {
    guard let context = NSGraphicsContext.current?.cgContext else { return }
    paint(in: context, rect: dirtyRect)
  }

  func scrollCaretVisible() {
    scrollToVisible(caretRect.insetBy(dx: -4, dy: -12))
  }

  // MARK: Change pipeline

  package func edit(_ action: () -> Void) {
    let clock = ContinuousClock()
    let start = clock.now
    if !isApplyingWritingTools, let coordinator = writingToolsCoordinator,
      coordinator.state != .inactive
    {
      coordinator.stopWritingTools()
    }
    action()
    let afterModel = clock.now
    layout.update(model)
    prepareVisible()
    let afterLayout = clock.now
    goalX = nil
    isUpstream = false
    needsDisplay = true
    updateCaret()
    scrollCaretVisible()
    inputContext?.invalidateCharacterCoordinates()
    window?.invalidateCursorRects(for: self)
    NSAccessibility.post(element: self, notification: .valueChanged)
    let modelMilliseconds = (afterModel - start).milliseconds
    let layoutMilliseconds = (afterLayout - afterModel).milliseconds
    let rebuiltParagraphs = layout.lastRebuilt
    let reusedParagraphs = layout.lastReused
    if isExportingImmediately, model.marked == nil {
      let exportMilliseconds = scheduleExport(shouldNotifyMetrics: false)
      metrics = EditMetrics(
        modelMilliseconds: modelMilliseconds,
        layoutMilliseconds: layoutMilliseconds,
        exportMilliseconds: exportMilliseconds,
        rebuiltParagraphs: rebuiltParagraphs,
        reusedParagraphs: reusedParagraphs)
      notifyMetrics()
      onSelectionChange?()
      onBridgeStateChange?()
    } else {
      metrics = EditMetrics(
        modelMilliseconds: modelMilliseconds,
        layoutMilliseconds: layoutMilliseconds,
        exportMilliseconds: 0,
        rebuiltParagraphs: rebuiltParagraphs,
        reusedParagraphs: reusedParagraphs)
      notifyMetrics()
      onSelectionChange?()
      onBridgeStateChange?()
      _ = scheduleExport(shouldNotifyMetrics: true)
    }
    textDidChangeForChecking()
  }

  package func selectionChanged(keepsGoal: Bool = false, upstream: Bool = false) {
    if !keepsGoal { goalX = nil }
    isUpstream = upstream
    if model.revision != exportedRevision {
      layout.update(model)
      prepareVisible()
      scheduleExport()
    } else if layout.collapsedParagraphIDs != lastCollapsedParagraphIDs {
      lastCollapsedParagraphIDs = layout.collapsedParagraphIDs
      accessibilityLineCache = nil
      prepareVisible()
      window?.invalidateCursorRects(for: self)
    }
    needsDisplay = true
    updateCaret()
    scrollCaretVisible()
    inputContext?.invalidateCharacterCoordinates()
    NSAccessibility.post(element: self, notification: .selectedTextChanged)
    textChecking.didChangeSelectedRange()
    onSelectionChange?()
    onBridgeStateChange?()
  }

  // MARK: Focus

  package override func becomeFirstResponder() -> Bool {
    defer {
      updateCaret()
      onBridgeStateChange?()
    }
    return true
  }

  package override func resignFirstResponder() -> Bool {
    if activeResizeDrag != nil {
      cancelAttachmentResizeDrag()
    }
    if model.marked != nil {
      inputContext?.discardMarkedText()
      if isReadOnly {
        model.cancelComposition()
      } else {
        edit { model.commitMarked() }
      }
    }
    flushExport()
    caretLayer.isHidden = true
    onBridgeStateChange?()
    return true
  }

  package override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    NotificationCenter.default.removeObserver(
      self, name: NSWindow.didBecomeKeyNotification, object: nil)
    NotificationCenter.default.removeObserver(
      self, name: NSWindow.didResignKeyNotification, object: nil)
    guard let window else { return }
    NotificationCenter.default.addObserver(
      self, selector: #selector(windowKeyStatusDidChange(_:)),
      name: NSWindow.didBecomeKeyNotification, object: window)
    NotificationCenter.default.addObserver(
      self, selector: #selector(windowKeyStatusDidChange(_:)),
      name: NSWindow.didResignKeyNotification, object: window)
    Task { @MainActor [weak self] in
      guard let self, let window = self.window else { return }
      if window.firstResponder === window || window.firstResponder == nil {
        window.makeFirstResponder(self)
      }
    }
  }

  package override func resetCursorRects() {
    addCursorRect(visibleRect, cursor: .iBeam)
    for position in layout.visibleRange(visibleRect) where position < model.document.count {
      if let foldRect = layout.headingFoldRect(forParagraph: position) {
        addCursorRect(foldRect, cursor: .pointingHand)
      }
    }
    if !isReadOnly {
      for rect in layout.checkboxRects(in: visibleRect) {
        addCursorRect(rect, cursor: .pointingHand)
      }
      for position in layout.visibleRange(visibleRect) where position < model.document.count {
        let paragraph = model.document.paragraphs[position]
        guard attachmentResizer.canResize(paragraphID: paragraph.id, in: model),
          let handleRect = layout.attachmentResizeHandleRect(forParagraph: position)
        else { continue }
        addCursorRect(handleRect.insetBy(dx: -4, dy: -4), cursor: .resizeLeftRight)
      }
    }
  }

  // MARK: Mouse

  package override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  package override func mouseDown(with event: NSEvent) {
    window?.makeFirstResponder(self)
    if activeResizeDrag != nil {
      cancelAttachmentResizeDrag()
    }
    let hadMarkedText = hasMarkedText() || model.marked != nil
    if model.marked != nil {
      inputContext?.discardMarkedText()
      if isReadOnly {
        model.cancelComposition()
      } else {
        edit { model.commitMarked() }
      }
    }
    let point = convert(event.locationInWindow, from: nil)
    if !hadMarkedText, !isReadOnly, model.marked == nil, event.clickCount == 1,
      beginAttachmentResizeDrag(at: point)
    {
      return
    }
    if !hadMarkedText, event.clickCount == 1, let headingIndex = layout.headingFoldHit(at: point),
      toggleHeadingFold(at: headingIndex)
    {
      return
    }
    if !isReadOnly, event.clickCount == 1, let paragraph = layout.checkboxHit(at: point) {
      edit { model.toggleTask(paragraph: paragraph) }
      return
    }
    let hit = layout.hit(at: point)
    let position = hit.position
    if !hadMarkedText, event.modifierFlags.contains(.command), activateLink(at: position) {
      return
    }
    if !hadMarkedText, event.clickCount == 1, !event.modifierFlags.contains(.shift),
      activateFootnote(at: position) || activateMath(at: point)
    {
      return
    }
    var isUpstream = false
    switch event.clickCount {
    case 2:
      let word = model.wordRange(at: position)
      model.select(
        anchor: TextPosition(paragraph: position.paragraph, offset: word.lowerBound),
        head: TextPosition(paragraph: position.paragraph, offset: word.upperBound))
    case 3...:
      model.select(
        anchor: TextPosition(paragraph: position.paragraph, offset: 0),
        head: TextPosition(
          paragraph: position.paragraph,
          offset: model.document.paragraphs[position.paragraph].length))
    default:
      let extending = event.modifierFlags.contains(.shift)
      model.setCaret(position, extending: extending)
      isUpstream = !extending && hit.upstream
    }
    dragAnchor = model.anchor ?? model.caret
    isDragging = true
    selectionChanged(upstream: isUpstream)
    if event.clickCount == 1, let onAttachmentActivate,
      let attachmentHit = layout.attachmentHit(at: point)
    {
      onAttachmentActivate(attachmentHit.reference)
    }
  }

  package override func mouseDragged(with event: NSEvent) {
    if activeResizeDrag != nil {
      let point = convert(event.locationInWindow, from: nil)
      updateAttachmentResizeDrag(to: point)
      return
    }
    guard isDragging, let anchor = dragAnchor else { return }
    autoscroll(with: event)
    let point = convert(event.locationInWindow, from: nil)
    model.select(anchor: anchor, head: layout.position(at: point))
    selectionChanged()
  }

  package override func mouseUp(with event: NSEvent) {
    if activeResizeDrag != nil {
      endAttachmentResizeDrag()
      return
    }
    isDragging = false
  }

  @discardableResult
  package func activateLink(at position: TextPosition) -> Bool {
    guard !hasMarkedText(), model.marked == nil else { return false }
    guard isReadOnly || model.selection == nil else { return false }
    guard let activation = model.linkActivation(at: position) else { return false }
    if let onLinkActivate, onLinkActivate(activation) {
      return true
    }
    let open = linkOpener ?? { NSWorkspace.shared.open($0) }
    open(activation.url)
    return true
  }

  @discardableResult
  package func activateFootnote(at position: TextPosition) -> Bool {
    guard !hasMarkedText(), model.marked == nil else { return false }
    guard isReadOnly || model.selection == nil else { return false }
    guard let onFootnoteActivate,
      let activation = EditorFootnoteQuery.activation(at: position, in: model)
    else { return false }
    return onFootnoteActivate(activation)
  }

  @discardableResult
  package func activateMath(at position: TextPosition) -> Bool {
    guard !hasMarkedText(), model.marked == nil else { return false }
    guard isReadOnly || model.selection == nil else { return false }
    guard let onMathActivate,
      let target = EditorMathEditor.target(at: position, in: model, layout: layout)
    else { return false }
    return onMathActivate(target)
  }

  @discardableResult
  package func activateMath(at point: CGPoint) -> Bool {
    guard !hasMarkedText(), model.marked == nil else { return false }
    guard isReadOnly || model.selection == nil else { return false }
    guard let onMathActivate,
      let target = EditorMathEditor.target(at: point, in: model, layout: layout)
    else { return false }
    return onMathActivate(target)
  }

  @discardableResult
  package func toggleHeadingFold(at paragraphIndex: Int) -> Bool {
    guard paragraphIndex >= 0, paragraphIndex < model.document.count else { return false }
    guard !layout.headingBodyParagraphIDs(forHeadingAt: paragraphIndex, in: model.document).isEmpty
    else { return false }
    let before = layout.collapsedParagraphIDs
    let caretBefore = model.caret
    let anchorBefore = model.anchor
    _ = headingOutline.toggleCollapsed(
      atParagraphIndex: paragraphIndex, visibleRect: viewportVisibleRect)
    guard layout.collapsedParagraphIDs != before else { return false }
    lastCollapsedParagraphIDs = layout.collapsedParagraphIDs
    accessibilityLineCache = nil
    prepareVisible()
    resizeToFit()
    needsDisplay = true
    updateCaret()
    window?.invalidateCursorRects(for: self)
    NSAccessibility.post(element: self, notification: .layoutChanged)
    if model.caret != caretBefore || model.anchor != anchorBefore {
      NSAccessibility.post(element: self, notification: .selectedTextChanged)
      onSelectionChange?()
    }
    onBridgeStateChange?()
    return true
  }

  func foldableHeadingParagraphForCaret() -> Int? {
    let index = model.caret.paragraph
    guard index >= 0, index < model.document.count else { return nil }
    if case .heading = model.document.paragraphs[index].content.block.kind {
      return layout.headingBodyParagraphIDs(forHeadingAt: index, in: model.document).isEmpty
        ? nil : index
    }
    guard
      let ancestor = EditorHeadingOutline.ancestorHeadingParagraphs(containing: index, in: model)
        .last
    else { return nil }
    return layout.headingBodyParagraphIDs(forHeadingAt: ancestor, in: model.document).isEmpty
      ? nil : ancestor
  }

  func link(at position: TextPosition) -> String? {
    let content = model.document.paragraphs[position.paragraph].content
    return layout.layout(position.paragraph).link(at: position.offset, spans: content.spans)
  }

  package override func menu(for event: NSEvent) -> NSMenu? {
    let point = convert(event.locationInWindow, from: nil)
    if model.selection == nil {
      finishMarkedText()
      model.setCaret(layout.position(at: point))
      selectionChanged()
    }
    let menu = NSMenu()
    if !isReadOnly {
      appendTextCheckingItems(to: menu, at: point)
    }
    func item(
      _ title: String, _ action: Selector, _ key: String = "",
      _ mask: NSEvent.ModifierFlags = .command
    ) {
      let entry = NSMenuItem(title: title, action: action, keyEquivalent: key)
      entry.keyEquivalentModifierMask = mask
      entry.target = self
      menu.addItem(entry)
    }
    if isReadOnly {
      item(
        localization.resolve(
          key: "editor.menu.copy",
          defaultValue: "Copy",
          fallback: String(localized: "editor.menu.copy", defaultValue: "Copy", bundle: .module)
        ),
        #selector(copy(_:)), "c")
      if model.marked == nil, let activation = model.linkActivation(at: model.caret) {
        menu.addItem(.separator())
        let format = localization.resolve(
          key: "editor.menu.openLink",
          defaultValue: "Open Link: %@",
          fallback: String(
            localized: "editor.menu.openLink", defaultValue: "Open Link: %@", bundle: .module)
        )
        item(String(format: format, activation.rawURL), #selector(openLinkAction(_:)))
      }
      return menu
    }
    item(
      localization.resolve(
        key: "editor.menu.cut",
        defaultValue: "Cut",
        fallback: String(localized: "editor.menu.cut", defaultValue: "Cut", bundle: .module)
      ),
      #selector(cut(_:)), "x")
    item(
      localization.resolve(
        key: "editor.menu.copy",
        defaultValue: "Copy",
        fallback: String(localized: "editor.menu.copy", defaultValue: "Copy", bundle: .module)
      ),
      #selector(copy(_:)), "c")
    item(
      localization.resolve(
        key: "editor.menu.paste",
        defaultValue: "Paste",
        fallback: String(localized: "editor.menu.paste", defaultValue: "Paste", bundle: .module)
      ),
      #selector(paste(_:)), "v")
    item(
      localization.resolve(
        key: "editor.menu.pasteAsPlainText",
        defaultValue: "Paste as Plain Text",
        fallback: String(
          localized: "editor.menu.pasteAsPlainText", defaultValue: "Paste as Plain Text",
          bundle: .module)
      ),
      #selector(pasteAsPlainText(_:)), "v", [.command, .option, .shift])
    menu.addItem(.separator())
    func styleItem(
      _ title: String, _ action: Selector, _ style: InlineStyle, _ key: String,
      _ mask: NSEvent.ModifierFlags = .command
    ) {
      let entry = NSMenuItem(title: title, action: action, keyEquivalent: key)
      entry.keyEquivalentModifierMask = mask
      entry.target = self
      entry.state = styleMenuState(for: style)
      menu.addItem(entry)
    }
    styleItem(
      localization.resolve(
        key: "editor.menu.bold",
        defaultValue: "Bold",
        fallback: String(localized: "editor.menu.bold", defaultValue: "Bold", bundle: .module)
      ),
      #selector(toggleBoldAction(_:)), .bold, "b")
    styleItem(
      localization.resolve(
        key: "editor.menu.italic",
        defaultValue: "Italic",
        fallback: String(localized: "editor.menu.italic", defaultValue: "Italic", bundle: .module)
      ),
      #selector(toggleItalicAction(_:)), .italic, "i")
    styleItem(
      localization.resolve(
        key: "editor.menu.strikethrough",
        defaultValue: "Strikethrough",
        fallback: String(
          localized: "editor.menu.strikethrough", defaultValue: "Strikethrough", bundle: .module)
      ),
      #selector(toggleStrikeAction(_:)), .strike, "x", [.command, .shift])
    styleItem(
      localization.resolve(
        key: "editor.menu.highlight",
        defaultValue: "Highlight",
        fallback: String(
          localized: "editor.menu.highlight", defaultValue: "Highlight", bundle: .module)
      ),
      #selector(toggleHighlightAction(_:)), .highlight, "h", [.command, .shift])
    styleItem(
      localization.resolve(
        key: "editor.menu.code",
        defaultValue: "Code",
        fallback: String(localized: "editor.menu.code", defaultValue: "Code", bundle: .module)
      ),
      #selector(toggleCodeAction(_:)), .code, "e")
    if onRequestLink != nil {
      item(
        localization.resolve(
          key: "editor.menu.link",
          defaultValue: "Link…",
          fallback: String(localized: "editor.menu.link", defaultValue: "Link…", bundle: .module)
        ),
        #selector(editLinkAction(_:)), "k")
    }
    if model.marked == nil, model.selection == nil,
      let activation = model.linkActivation(at: model.caret)
    {
      menu.addItem(.separator())
      let format = localization.resolve(
        key: "editor.menu.openLink",
        defaultValue: "Open Link: %@",
        fallback: String(
          localized: "editor.menu.openLink", defaultValue: "Open Link: %@", bundle: .module)
      )
      item(String(format: format, activation.rawURL), #selector(openLinkAction(_:)))
    }
    menu.addItem(.separator())
    if model.isInTable, model.marked == nil {
      menu.addItem(makeTableMenuItem())
    } else {
      item(
        localization.resolve(
          key: "editor.menu.insertTable",
          defaultValue: "Insert Table",
          fallback: String(
            localized: "editor.menu.insertTable", defaultValue: "Insert Table", bundle: .module)
        ),
        #selector(insertTableAction(_:)))
    }
    return menu
  }

  @objc func toggleBoldAction(_ sender: Any?) { toggle(.bold) }
  @objc func toggleItalicAction(_ sender: Any?) { toggle(.italic) }
  @objc func toggleStrikeAction(_ sender: Any?) { toggle(.strike) }
  @objc func toggleHighlightAction(_ sender: Any?) { toggle(.highlight) }
  @objc func toggleCodeAction(_ sender: Any?) { toggle(.code) }
  @objc func editLinkAction(_ sender: Any?) {
    guard !isReadOnly, !hasMarkedText(), model.marked == nil else { return }
    onRequestLink?()
  }
  @objc func insertTableAction(_ sender: Any?) { insertTable() }
  @objc func tableInsertRowAboveAction(_ sender: Any?) {
    performTableOperation { EditorTableOperations.insertRowAbove(in: $0, isReadOnly: isReadOnly) }
  }
  @objc func tableInsertRowBelowAction(_ sender: Any?) {
    performTableOperation { EditorTableOperations.insertRowBelow(in: $0, isReadOnly: isReadOnly) }
  }
  @objc func tableDeleteRowAction(_ sender: Any?) {
    performTableOperation { EditorTableOperations.deleteRow(in: $0, isReadOnly: isReadOnly) }
  }
  @objc func tableMoveRowUpAction(_ sender: Any?) {
    performTableOperation { EditorTableOperations.moveRowUp(in: $0, isReadOnly: isReadOnly) }
  }
  @objc func tableMoveRowDownAction(_ sender: Any?) {
    performTableOperation { EditorTableOperations.moveRowDown(in: $0, isReadOnly: isReadOnly) }
  }
  @objc func tableInsertColumnLeftAction(_ sender: Any?) {
    performTableOperation {
      EditorTableOperations.insertColumnLeft(in: $0, isReadOnly: isReadOnly)
    }
  }
  @objc func tableInsertColumnRightAction(_ sender: Any?) {
    performTableOperation {
      EditorTableOperations.insertColumnRight(in: $0, isReadOnly: isReadOnly)
    }
  }
  @objc func tableDeleteColumnAction(_ sender: Any?) {
    performTableOperation { EditorTableOperations.deleteColumn(in: $0, isReadOnly: isReadOnly) }
  }
  @objc func tableMoveColumnLeftAction(_ sender: Any?) {
    performTableOperation { EditorTableOperations.moveColumnLeft(in: $0, isReadOnly: isReadOnly) }
  }
  @objc func tableMoveColumnRightAction(_ sender: Any?) {
    performTableOperation {
      EditorTableOperations.moveColumnRight(in: $0, isReadOnly: isReadOnly)
    }
  }
  @objc func tableAlignLeftAction(_ sender: Any?) {
    performTableOperation {
      EditorTableOperations.setAlignment(.left, in: $0, isReadOnly: isReadOnly)
    }
  }
  @objc func tableAlignCenterAction(_ sender: Any?) {
    performTableOperation {
      EditorTableOperations.setAlignment(.center, in: $0, isReadOnly: isReadOnly)
    }
  }
  @objc func tableAlignRightAction(_ sender: Any?) {
    performTableOperation {
      EditorTableOperations.setAlignment(.right, in: $0, isReadOnly: isReadOnly)
    }
  }
  @objc func tableDeleteTableAction(_ sender: Any?) {
    performTableOperation { EditorTableOperations.deleteTable(in: $0, isReadOnly: isReadOnly) }
  }

  @objc func openLinkAction(_ sender: Any?) {
    activateLink(at: model.caret)
  }

  // MARK: Commands

  package func toggle(_ style: InlineStyle) {
    guard !isReadOnly, model.marked == nil else { return }
    edit { model.toggle(style) }
  }

  package func insertTable() {
    guard !isReadOnly else { return }
    edit { model.insertTable(columns: 2) }
  }

  package func setAlert(_ kind: AlertKind) {
    guard !isReadOnly else { return }
    edit { model.setAlert(kind) }
  }

  package func setBlock(_ make: @escaping (BlockStyle) -> BlockStyle) {
    guard !isReadOnly else { return }
    edit { model.setBlock(make) }
  }

  package func setLink(_ url: String?) {
    guard !isReadOnly else { return }
    edit { model.setLink(url) }
  }

  @discardableResult
  package func find(_ query: String, backwards: Bool) -> Bool {
    let found = model.findNext(query, backwards: backwards) != nil
    selectionChanged()
    return found
  }

  // MARK: Keyboard

  package override func keyDown(with event: NSEvent) {
    if activeResizeDrag != nil,
      event.keyCode == 53 || event.charactersIgnoringModifiers == "\u{1B}"
    {
      cancelAttachmentResizeDrag()
      return
    }
    if event.modifierFlags.contains(.command),
      event.keyCode == 36 || event.charactersIgnoringModifiers == "\r",
      !hasMarkedText(),
      model.marked == nil,
      isReadOnly || model.selection == nil,
      activateLink(at: model.caret)
        || activateFootnote(at: model.caret)
        || activateMath(at: model.caret)
    {
      return
    }
    if !hasMarkedText(),
      model.marked == nil,
      let onInterceptKey,
      let interceptedKey = Self.interceptedKey(for: event),
      onInterceptKey(interceptedKey)
    {
      return
    }
    if !hasMarkedText(),
      model.marked == nil,
      !isReadOnly,
      Self.isLineBreakKeyEvent(event),
      isSelectionInTableCell()
    {
      edit { model.insertLineBreak() }
      return
    }
    if inputContext?.handleEvent(event) != true { super.keyDown(with: event) }
  }

  package override func performKeyEquivalent(with event: NSEvent) -> Bool {
    guard !isReadOnly,
      !hasMarkedText(),
      model.marked == nil,
      window?.firstResponder === self,
      let key = event.charactersIgnoringModifiers?.lowercased()
    else { return super.performKeyEquivalent(with: event) }
    let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
    switch (modifiers, key) {
    case (.command, "b"): toggle(.bold)
    case (.command, "i"): toggle(.italic)
    case (.command, "e"): toggle(.code)
    case ([.command, .shift], "x"): toggle(.strike)
    case ([.command, .shift], "h"): toggle(.highlight)
    case (.command, "k") where onRequestLink != nil: onRequestLink?()
    default: return super.performKeyEquivalent(with: event)
    }
    return true
  }

  package override func doCommand(by selector: Selector) {
    switch selector {
    case #selector(moveLeft(_:)), #selector(moveBackward(_:)):
      move(forward: false, extending: false)
    case #selector(moveRight(_:)), #selector(moveForward(_:)):
      move(forward: true, extending: false)
    case #selector(moveLeftAndModifySelection(_:)), #selector(moveBackwardAndModifySelection(_:)):
      move(forward: false, extending: true)
    case #selector(moveRightAndModifySelection(_:)), #selector(moveForwardAndModifySelection(_:)):
      move(forward: true, extending: true)
    case #selector(moveUp(_:)): moveVertically(up: true, extending: false)
    case #selector(moveDown(_:)): moveVertically(up: false, extending: false)
    case #selector(moveUpAndModifySelection(_:)): moveVertically(up: true, extending: true)
    case #selector(moveDownAndModifySelection(_:)): moveVertically(up: false, extending: true)
    case #selector(moveWordLeft(_:)), #selector(moveWordBackward(_:)):
      moveWord(forward: false, extending: false)
    case #selector(moveWordRight(_:)), #selector(moveWordForward(_:)):
      moveWord(forward: true, extending: false)
    case #selector(moveWordLeftAndModifySelection(_:)),
      #selector(moveWordBackwardAndModifySelection(_:)):
      moveWord(forward: false, extending: true)
    case #selector(moveWordRightAndModifySelection(_:)),
      #selector(moveWordForwardAndModifySelection(_:)):
      moveWord(forward: true, extending: true)
    case #selector(moveToBeginningOfLine(_:)), #selector(moveToLeftEndOfLine(_:)):
      moveLine(end: false, extending: false)
    case #selector(moveToEndOfLine(_:)), #selector(moveToRightEndOfLine(_:)):
      moveLine(end: true, extending: false)
    case #selector(moveToBeginningOfLineAndModifySelection(_:)),
      #selector(moveToLeftEndOfLineAndModifySelection(_:)):
      moveLine(end: false, extending: true)
    case #selector(moveToEndOfLineAndModifySelection(_:)),
      #selector(moveToRightEndOfLineAndModifySelection(_:)):
      moveLine(end: true, extending: true)
    case #selector(moveToBeginningOfParagraph(_:)): moveParagraphEdge(end: false, extending: false)
    case #selector(moveToEndOfParagraph(_:)): moveParagraphEdge(end: true, extending: false)
    case #selector(moveToBeginningOfParagraphAndModifySelection(_:)),
      #selector(moveParagraphBackwardAndModifySelection(_:)):
      moveParagraphEdge(end: false, extending: true)
    case #selector(moveToEndOfParagraphAndModifySelection(_:)),
      #selector(moveParagraphForwardAndModifySelection(_:)):
      moveParagraphEdge(end: true, extending: true)
    case #selector(moveToBeginningOfDocument(_:)):
      moveDocumentEdge(end: false, extending: false)
    case #selector(moveToEndOfDocument(_:)):
      moveDocumentEdge(end: true, extending: false)
    case #selector(moveToBeginningOfDocumentAndModifySelection(_:)):
      moveDocumentEdge(end: false, extending: true)
    case #selector(moveToEndOfDocumentAndModifySelection(_:)):
      moveDocumentEdge(end: true, extending: true)
    case #selector(pageUp(_:)): movePage(up: true, extending: false)
    case #selector(pageDown(_:)): movePage(up: false, extending: false)
    case #selector(pageUpAndModifySelection(_:)): movePage(up: true, extending: true)
    case #selector(pageDownAndModifySelection(_:)): movePage(up: false, extending: true)
    case #selector(scrollPageUp(_:)): scrollPage(up: true)
    case #selector(scrollPageDown(_:)): scrollPage(up: false)
    case #selector(scrollToBeginningOfDocument(_:)):
      scrollToVisible(NSRect(x: 0, y: 0, width: 1, height: 1))
    case #selector(scrollToEndOfDocument(_:)):
      scrollToVisible(NSRect(x: 0, y: bounds.maxY - 1, width: 1, height: 1))
    case #selector(centerSelectionInVisibleArea(_:)):
      let visible = visibleRect
      scrollToVisible(caretRect.insetBy(dx: 0, dy: -visible.height / 2))
    case #selector(deleteBackward(_:)), #selector(deleteBackwardByDecomposingPreviousCharacter(_:)):
      guard !isReadOnly else { return }
      edit { model.deleteBackward() }
    case #selector(deleteForward(_:)):
      guard !isReadOnly else { return }
      edit { model.deleteForward() }
    case #selector(deleteWordBackward(_:)):
      guard !isReadOnly else { return }
      deleteTo { wordBoundary(from: model.caret, forward: false) }
    case #selector(deleteWordForward(_:)):
      guard !isReadOnly else { return }
      deleteTo { wordBoundary(from: model.caret, forward: true) }
    case #selector(deleteToBeginningOfLine(_:)):
      guard !isReadOnly else { return }
      deleteTo { layout.lineBoundary(of: model.caret, upstream: isUpstream, end: false).position }
    case #selector(deleteToEndOfLine(_:)):
      guard !isReadOnly else { return }
      deleteTo { layout.lineBoundary(of: model.caret, upstream: isUpstream, end: true).position }
    case #selector(deleteToBeginningOfParagraph(_:)):
      guard !isReadOnly else { return }
      deleteTo { TextPosition(paragraph: model.caret.paragraph, offset: 0) }
    case #selector(deleteToEndOfParagraph(_:)):
      guard !isReadOnly else { return }
      deleteTo {
        let caret = model.caret
        let length = model.document.paragraphs[caret.paragraph].length
        return caret.offset == length
          ? TextPosition(paragraph: min(caret.paragraph + 1, model.document.count - 1), offset: 0)
          : TextPosition(paragraph: caret.paragraph, offset: length)
      }
    case #selector(insertNewline(_:)), #selector(insertParagraphSeparator(_:)):
      guard !isReadOnly else { return }
      edit { model.newline() }
    case #selector(insertLineBreak(_:)), #selector(insertNewlineIgnoringFieldEditor(_:)):
      guard !isReadOnly else { return }
      edit { model.insertLineBreak() }
    case #selector(insertTab(_:)), #selector(insertTabIgnoringFieldEditor(_:)):
      guard !isReadOnly else { return }
      edit { if !model.moveCell(forward: true) { model.indent(by: 1) } }
    case #selector(insertBacktab(_:)):
      guard !isReadOnly else { return }
      edit { if !model.moveCell(forward: false) { model.indent(by: -1) } }
    case #selector(cancelOperation(_:)):
      if activeResizeDrag != nil {
        cancelAttachmentResizeDrag()
        return
      }
      finishMarkedText(canceling: true)
      selectionChanged()
    case #selector(selectAll(_:)):
      finishMarkedText()
      model.selectAll()
      selectionChanged()
    case NSSelectorFromString("noop:"):
      break
    default:
      NSSound.beep()
    }
  }

  // MARK: Responder actions

  @objc func copy(_ sender: Any?) {
    _ = copySelectionToPasteboard()
  }

  @objc func cut(_ sender: Any?) {
    guard !isReadOnly, model.selection != nil else { return }
    guard copySelectionToPasteboard() else { return }
    edit { _ = model.cut() }
  }

  @objc func paste(_ sender: Any?) {
    guard !isReadOnly, model.marked == nil else { return }
    let fragmentData = pasteboard.data(forType: Self.fragmentPasteboardType)
    let hasValidFragment = fragmentData.flatMap(RichTextFragment.init(data:)) != nil
    let explicitMarkdown =
      pasteboard.string(forType: Self.markdownPasteboardType)
      ?? pasteboard.string(forType: Self.legacyMarkdownPasteboardType)
    let plainText = pasteboard.string(forType: .string)
    let text = explicitMarkdown ?? plainText
    if let onBeforePaste, onBeforePaste(text, model.caret) {
      return
    }
    let htmlLines = pasteboardHTML().map { HTMLDecoder().decode($0) } ?? []
    let hasPlainText = plainText.map { !$0.isEmpty } ?? false
    let shouldPasteHTML =
      explicitMarkdown == nil
      && !htmlLines.isEmpty
      && (!hasPlainText || HTMLDecoder.hasRichFormatting(htmlLines))
    let hasText = text.map { !$0.isEmpty } ?? false
    guard hasValidFragment || shouldPasteHTML || hasText else { return }
    edit {
      if let fragmentData, model.insertFragmentData(fragmentData) {
        return
      }
      if shouldPasteHTML, model.insertDecodedLines(htmlLines) {
        return
      }
      if let text, !text.isEmpty, !model.insertAttachment(text, adapters: attachmentAdapters) {
        model.insertMarkdown(text)
      }
    }
  }

  @objc func pasteAsPlainText(_ sender: Any?) {
    guard !isReadOnly, model.marked == nil else { return }
    guard let text = pasteboard.string(forType: .string), !text.isEmpty else { return }
    edit { model.insertPlainText(text) }
  }

  @objc package func undo(_ sender: Any?) {
    guard !isReadOnly, model.marked == nil else { return }
    edit { model.undo() }
  }

  @objc package func redo(_ sender: Any?) {
    guard !isReadOnly, model.marked == nil else { return }
    edit { model.redo() }
  }

  package override func selectAll(_ sender: Any?) {
    finishMarkedText()
    model.selectAll()
    selectionChanged()
  }

  package func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
    switch item.action {
    case #selector(undo(_:)):
      return !isReadOnly && model.marked == nil && model.history.canUndo
    case #selector(redo(_:)):
      return !isReadOnly && model.marked == nil && model.history.canRedo
    case #selector(copy(_:)): return model.selection != nil
    case #selector(cut(_:)): return !isReadOnly && model.selection != nil
    case #selector(paste(_:)):
      return !isReadOnly
        && model.marked == nil
        && (pasteboard.data(forType: Self.fragmentPasteboardType) != nil
          || pasteboard.string(forType: Self.markdownPasteboardType) != nil
          || pasteboard.string(forType: Self.legacyMarkdownPasteboardType) != nil
          || pasteboardHTML() != nil
          || pasteboard.string(forType: .string) != nil
          || (onBeforePaste != nil && !(pasteboard.types?.isEmpty ?? true)))
    case #selector(pasteAsPlainText(_:)):
      return !isReadOnly && model.marked == nil && pasteboard.string(forType: .string) != nil
    case #selector(toggleBoldAction(_:)):
      return validateStyleAction(.bold, menuItem: item as? NSMenuItem)
    case #selector(toggleItalicAction(_:)):
      return validateStyleAction(.italic, menuItem: item as? NSMenuItem)
    case #selector(toggleStrikeAction(_:)):
      return validateStyleAction(.strike, menuItem: item as? NSMenuItem)
    case #selector(toggleHighlightAction(_:)):
      return validateStyleAction(.highlight, menuItem: item as? NSMenuItem)
    case #selector(toggleCodeAction(_:)):
      return validateStyleAction(.code, menuItem: item as? NSMenuItem)
    case #selector(insertTableAction(_:)):
      return !isReadOnly
    case #selector(tableInsertRowAboveAction(_:)),
      #selector(tableInsertRowBelowAction(_:)),
      #selector(tableDeleteRowAction(_:)),
      #selector(tableMoveRowUpAction(_:)),
      #selector(tableMoveRowDownAction(_:)),
      #selector(tableInsertColumnLeftAction(_:)),
      #selector(tableInsertColumnRightAction(_:)),
      #selector(tableDeleteColumnAction(_:)),
      #selector(tableMoveColumnLeftAction(_:)),
      #selector(tableMoveColumnRightAction(_:)),
      #selector(tableAlignLeftAction(_:)),
      #selector(tableAlignCenterAction(_:)),
      #selector(tableAlignRightAction(_:)),
      #selector(tableDeleteTableAction(_:)):
      return validateTableAction(item.action, menuItem: item as? NSMenuItem)
    case #selector(editLinkAction(_:)):
      return !isReadOnly && !hasMarkedText() && model.marked == nil
        && (model.selection != nil || link(at: model.caret) != nil)
    case #selector(checkSpelling(_:)), #selector(showGuessPanel(_:)),
      #selector(changeSpelling(_:)), #selector(ignoreSpelling(_:)),
      #selector(checkTextInDocument(_:)):
      return !isReadOnly
    case #selector(toggleContinuousSpellChecking(_:)):
      (item as? NSMenuItem)?.state = spellCheckingType == .no ? .off : .on
      return !isReadOnly
    case #selector(toggleGrammarChecking(_:)):
      (item as? NSMenuItem)?.state = grammarCheckingType == .no ? .off : .on
      return !isReadOnly
    default: return responds(to: item.action)
    }
  }

  // MARK: - NSTextInputClient

  package func insertText(_ string: Any, replacementRange: NSRange) {
    guard !isReadOnly else { return }
    let text = plain(string)
    let wasComposing = model.marked != nil
    edit {
      if replacementRange.location != NSNotFound, model.marked == nil {
        let target = clampedLinearRange(replacementRange)
        model.select(
          anchor: model.position(linear: target.lowerBound),
          head: model.position(linear: target.upperBound))
      }
      model.insert(text)
    }
    let length = (text as NSString).length
    if !wasComposing, length > 0 {
      let end = model.linear(model.caret)
      textChecking.insertedText(in: NSRange(location: max(0, end - length), length: length))
    }
  }

  package func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
    guard !isReadOnly else { return }
    let text = plain(string)
    let selected = clampedSelectionRange(selectedRange, maxLength: (text as NSString).length)
    edit {
      if replacementRange.location != NSNotFound, model.marked == nil {
        let target = clampedLinearRange(replacementRange)
        model.select(
          anchor: model.position(linear: target.lowerBound),
          head: model.position(linear: target.upperBound))
      }
      model.setMarked(text, selected: selected)
    }
  }

  package func unmarkText() {
    guard !isReadOnly else { return }
    edit { model.commitMarked() }
  }

  package func selectedRange() -> NSRange {
    let range = model.linearSelection
    return NSRange(location: range.lowerBound, length: range.count)
  }

  package func markedRange() -> NSRange {
    guard let range = model.linearMarked else { return NSRange(location: NSNotFound, length: 0) }
    return NSRange(location: range.lowerBound, length: range.count)
  }

  package func hasMarkedText() -> Bool { model.marked != nil }

  package func attributedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?)
    -> NSAttributedString?
  {
    guard range.location != NSNotFound else {
      actualRange?.pointee = NSRange(location: NSNotFound, length: 0)
      return nil
    }
    let target = clampedLinearRange(range)
    actualRange?.pointee = NSRange(location: target.lowerBound, length: target.count)
    let units = model.text(
      from: model.position(linear: target.lowerBound),
      to: model.position(linear: target.upperBound))
    return NSAttributedString(string: String(decoding: units, as: UTF16.self))
  }

  package func validAttributesForMarkedText() -> [NSAttributedString.Key] { [] }

  package func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
    let located = firstLineRect(range)
    actualRange?.pointee = located.actual
    return screenRect(located.rect)
  }

  package func firstLineRect(_ range: NSRange) -> (rect: CGRect, actual: NSRange) {
    let target = clampedLinearRange(range)
    let start = model.position(linear: target.lowerBound)
    let end = model.position(linear: target.upperBound)
    let caret = layout.caretRect(start)
    guard !target.isEmpty else {
      return (caret, NSRange(location: target.lowerBound, length: 0))
    }
    let line = layout.layout(start.paragraph).lineBounds(at: start.offset)
    let paragraphEnd =
      start.paragraph == end.paragraph ? end.offset : model.displayedLength(start.paragraph)
    let upper = min(paragraphEnd, line.upperBound)
    guard upper > start.offset,
      let rect = layout.selectionRects(
        from: start, to: TextPosition(paragraph: start.paragraph, offset: upper), model: model
      ).first
    else {
      return (caret, NSRange(location: target.lowerBound, length: 0))
    }
    return (rect, NSRange(location: target.lowerBound, length: upper - start.offset))
  }

  func finishMarkedText(canceling: Bool = false) {
    guard model.marked != nil else { return }
    inputContext?.discardMarkedText()
    if canceling || isReadOnly {
      model.cancelComposition()
    } else {
      model.commitMarked()
    }
  }

  func clampedLinearRange(_ range: NSRange) -> Range<Int> {
    clampedSelectionRange(range, maxLength: model.linearLength)
  }

  func clampedSelectionRange(_ range: NSRange, maxLength: Int) -> Range<Int> {
    let limit = max(0, maxLength)
    guard range.location != NSNotFound else { return limit..<limit }
    let lower = min(max(range.location, 0), limit)
    let length = max(0, range.length)
    let (end, isOverflow) = range.location.addingReportingOverflow(length)
    let upper = isOverflow ? limit : min(max(end, lower), limit)
    return lower..<upper
  }

  func screenRect(_ rect: CGRect) -> NSRect {
    guard let window else { return rect }
    return window.convertToScreen(convert(rect, to: nil))
  }

  package func characterIndex(for point: NSPoint) -> Int {
    guard let window else { return NSNotFound }
    let local = convert(window.convertPoint(fromScreen: point), from: nil)
    return model.linear(layout.position(at: local))
  }

  private static func makeDocumentID() -> UUID { Live.makeDocumentID() }

  @objc private func clipViewBoundsDidChange(_ notification: Notification) {
    prepareVisible()
    considerVisibleTextChecking()
    onBridgeStateChange?()
  }

  @objc private func clipViewFrameDidChange(_ notification: Notification) {
    onBridgeStateChange?()
  }

  @objc private func windowKeyStatusDidChange(_ notification: Notification) {
    windowKeyChanged()
  }

  private static func makeModel(
    markdown: String, attachmentAdapters: [any AttachmentSyntaxAdapterProtocol]
  ) -> EditorModel {
    let document = NoteDocument(
      source: markdown, codec: GFMMarkdownCodec(attachmentAdapters: attachmentAdapters))
    return EditorModel(document: document, history: Live.makeHistory())
  }

  private static func areUTF8BytesEqual(_ lhs: String, _ rhs: String) -> Bool {
    let fastResult = lhs.utf8.withContiguousStorageIfAvailable { lhsBuffer in
      rhs.utf8.withContiguousStorageIfAvailable { rhsBuffer -> Bool in
        guard lhsBuffer.count == rhsBuffer.count else { return false }
        if lhsBuffer.baseAddress == rhsBuffer.baseAddress {
          return true
        }
        return lhsBuffer.elementsEqual(rhsBuffer)
      }
    }
    if let resolved = fastResult.flatMap({ $0 }) {
      return resolved
    }
    return lhs.utf8.elementsEqual(rhs.utf8)
  }

  private func notifyMetrics() {
    onMetrics?(metrics)
    onBridgeMetrics?(metrics)
  }

  @discardableResult
  private func scheduleExport(shouldNotifyMetrics: Bool = true) -> Double {
    guard model.marked == nil else {
      pendingExport?.cancel()
      pendingExport = nil
      return 0
    }
    switch exportStrategy {
    case .immediate:
      pendingExport?.cancel()
      pendingExport = nil
      guard exportedRevision != model.revision else { return 0 }
      exportedRevision = model.revision
      return exportNow(shouldNotifyMetrics: shouldNotifyMetrics)
    case .debounced(let duration) where duration <= .zero:
      pendingExport?.cancel()
      pendingExport = nil
      guard exportedRevision != model.revision else { return 0 }
      exportedRevision = model.revision
      return exportNow(shouldNotifyMetrics: shouldNotifyMetrics)
    case .debounced(let duration):
      exportedRevision = model.revision
      pendingExport?.cancel()
      pendingExport = Task { @MainActor [weak self] in
        do {
          try await Task.sleep(for: duration)
        } catch {
          return
        }
        guard !Task.isCancelled else { return }
        self?.pendingExport = nil
        _ = self?.exportNow(shouldNotifyMetrics: shouldNotifyMetrics)
      }
      return 0
    }
  }

  @discardableResult
  private func exportNow(shouldNotifyMetrics: Bool = true) -> Double {
    guard model.marked == nil else { return 0 }
    let clock = ContinuousClock()
    let start = clock.now
    let contentsOverride =
      attachmentResizer.hasActivePreview
      ? attachmentResizer.committedContents(in: model.document) : nil
    let markdown = markdownExporter.export(
      document: model.document,
      contents: contentsOverride,
      attachmentAdapters: attachmentAdapters)
    let exportMilliseconds = (clock.now - start).milliseconds
    if shouldNotifyMetrics {
      metrics.exportMilliseconds = exportMilliseconds
      notifyMetrics()
    }
    if !Self.areUTF8BytesEqual(markdown, lastExported) {
      lastExported = markdown
      onChange?(markdown)
    }
    return exportMilliseconds
  }

  @discardableResult
  private func applyTheme() -> Bool {
    let target: NoteTheme
    if let customTheme {
      target = customTheme
    } else {
      let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
      target = .standard(dark: dark)
    }
    let current = layout.theme
    let didChange =
      target.identifier != current.identifier || target.bodySize != current.bodySize
      || target.isDark != current.isDark
    if didChange {
      layout.setTheme(target)
    }
    effectiveAppearance.performAsCurrentDrawingAppearance {
      caretLayer.backgroundColor = NSColor.controlAccentColor.cgColor
    }
    return didChange
  }

  private func relayout() {
    layout.update(model)
    prepareVisible()
    needsDisplay = true
    updateCaret()
    window?.invalidateCursorRects(for: self)
  }

  private func resizeToFit() {
    let visible = enclosingScrollView?.contentView.bounds.height ?? 0
    let height = max(layout.totalHeight, visible)
    if abs(frame.height - height) > 0.5 || abs(frame.width - layout.width) > 0.5 {
      Instrumentation.event("resize")
      setFrameSize(NSSize(width: layout.width, height: height))
    }
  }

  private func renderImage(of rect: CGRect, scale: CGFloat, space: CGColorSpace?) -> CGImage? {
    guard rect.width.isFinite, rect.height.isFinite, scale.isFinite,
      let pixelWidth = Int(exactly: (rect.width * scale).rounded(.up)),
      let pixelHeight = Int(exactly: (rect.height * scale).rounded(.up))
    else { return nil }
    let width = max(1, pixelWidth)
    let height = max(1, pixelHeight)
    guard
      let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: space ?? CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
          | CGBitmapInfo.byteOrder32Little.rawValue)
    else { return nil }
    context.scaleBy(x: scale, y: scale)
    context.translateBy(x: 0, y: rect.height)
    context.scaleBy(x: 1, y: -1)
    context.translateBy(x: -rect.minX, y: -rect.minY)
    paint(in: context, rect: rect)
    return context.makeImage()
  }

  private func paint(in context: CGContext, rect: CGRect) {
    drawBlockHighlight(in: context, rect: rect)
    drawSearchHighlights(in: context, rect: rect)
    if let range = model.selection {
      context.setFillColor(layout.theme.selection)
      for selected in layout.selectionRects(
        from: range.start, to: range.end, model: model, in: rect)
      where selected.intersects(rect) {
        context.fill(selected)
      }
    }
    layout.draw(in: context, rect: rect)
    drawAttachmentResizeHandles(in: context, rect: rect)
    drawTextCheckingMarks(in: context, rect: rect)
  }

  private func drawAttachmentResizeHandles(in context: CGContext, rect: CGRect) {
    guard !isReadOnly, layout.count > 0, model.document.count > 0 else { return }
    let isDark = layout.theme.isDark
    let defaultFill = CGColor(
      srgbRed: isDark ? 0.16 : 0.98, green: isDark ? 0.17 : 0.98, blue: isDark ? 0.20 : 0.99,
      alpha: isDark ? 0.85 : 0.90)
    let activeFill =
      layout.theme.accentColor.copy(alpha: isDark ? 0.85 : 0.90)
      ?? CGColor(srgbRed: 0.0, green: 0.48, blue: 1.0, alpha: 0.88)
    let borderColor = CGColor(
      srgbRed: isDark ? 0.72 : 0.22, green: isDark ? 0.75 : 0.24, blue: isDark ? 0.80 : 0.28,
      alpha: isDark ? 0.45 : 0.30)
    let gripColor = CGColor(
      srgbRed: isDark ? 0.88 : 0.25, green: isDark ? 0.90 : 0.27, blue: isDark ? 0.94 : 0.30,
      alpha: 0.85)
    let activeGripColor = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.95)
    for position in layout.visibleRange(rect) where position < model.document.count {
      let paragraph = model.document.paragraphs[position]
      guard attachmentResizer.canResize(paragraphID: paragraph.id, in: model),
        let handleRect = layout.attachmentResizeHandleRect(forParagraph: position),
        handleRect.intersects(rect)
      else { continue }
      let isActive =
        activeResizeDrag?.paragraphID == paragraph.id
        || attachmentResizer.isPreviewing(paragraphID: paragraph.id)
      let radius = min(3, handleRect.width / 4, handleRect.height / 4)
      let path = CGPath(
        roundedRect: handleRect, cornerWidth: radius, cornerHeight: radius, transform: nil)
      context.saveGState()
      context.setFillColor(isActive ? activeFill : defaultFill)
      context.addPath(path)
      context.fillPath()
      context.setStrokeColor(isActive ? activeFill : borderColor)
      context.setLineWidth(1)
      context.addPath(path)
      context.strokePath()
      context.setStrokeColor(isActive ? activeGripColor : gripColor)
      context.setLineWidth(1.2)
      context.setLineCap(.round)
      let pad: CGFloat = 3
      context.move(to: CGPoint(x: handleRect.minX + pad, y: handleRect.maxY - pad))
      context.addLine(to: CGPoint(x: handleRect.maxX - pad, y: handleRect.minY + pad))
      context.move(to: CGPoint(x: handleRect.midX, y: handleRect.maxY - pad))
      context.addLine(to: CGPoint(x: handleRect.maxX - pad, y: handleRect.midY))
      context.strokePath()
      context.restoreGState()
    }
  }

  @discardableResult
  private func beginAttachmentResizeDrag(at point: CGPoint) -> Bool {
    guard !isReadOnly, model.marked == nil,
      let hit = layout.attachmentResizeHandleHit(at: point),
      attachmentResizer.canResize(paragraphID: hit.paragraphID, in: model)
    else { return false }
    flushExport()
    let maxWidth = max(Self.minAttachmentResizeWidth, hit.rect.width)
    let hintedWidth = hit.reference.sizeHint?.width.flatMap(AttachmentSizeHint.dimension).map(
      CGFloat.init)
    let initialWidth = max(
      Self.minAttachmentResizeWidth, min(maxWidth, hintedWidth ?? maxWidth))
    activeResizeDrag = ActiveResizeDrag(
      paragraphID: hit.paragraphID,
      startPoint: point,
      initialWidth: initialWidth,
      maxWidth: maxWidth,
      currentWidth: initialWidth)
    needsDisplay = true
    return true
  }

  private func updateAttachmentResizeDrag(to point: CGPoint) {
    guard var drag = activeResizeDrag else { return }
    let dx = point.x - drag.startPoint.x
    let newWidth = max(Self.minAttachmentResizeWidth, min(drag.maxWidth, drag.initialWidth + dx))
      .rounded()
    drag.currentWidth = newWidth
    activeResizeDrag = drag
    _ = attachmentResizer.previewSize(
      AttachmentSizeHint(width: newWidth),
      forParagraphID: drag.paragraphID,
      in: model,
      layout: layout,
      visibleRect: viewportVisibleRect,
      isReadOnly: isReadOnly)
    refreshAfterAttachmentPreview()
  }

  private func endAttachmentResizeDrag() {
    guard let drag = activeResizeDrag else { return }
    activeResizeDrag = nil
    guard attachmentResizer.isPreviewing(paragraphID: drag.paragraphID) else {
      needsDisplay = true
      onBridgeStateChange?()
      return
    }
    let outcome = attachmentResizer.commitSize(
      AttachmentSizeHint(width: drag.currentWidth),
      forParagraphID: drag.paragraphID,
      in: model,
      layout: layout,
      visibleRect: viewportVisibleRect,
      isReadOnly: isReadOnly)
    if outcome.isApplied {
      layout.update(model)
      prepareVisible()
      needsDisplay = true
      updateCaret()
      window?.invalidateCursorRects(for: self)
      NSAccessibility.post(element: self, notification: .valueChanged)
      onSelectionChange?()
      onBridgeStateChange?()
      scheduleExport()
    } else {
      refreshAfterAttachmentPreview()
    }
  }

  private func cancelAttachmentResizeDrag() {
    guard let drag = activeResizeDrag else { return }
    activeResizeDrag = nil
    _ = attachmentResizer.cancelPreview(
      forParagraphID: drag.paragraphID,
      in: model,
      layout: layout,
      visibleRect: viewportVisibleRect)
    refreshAfterAttachmentPreview()
  }

  private func cancelAllAttachmentPreviews() {
    activeResizeDrag = nil
    guard attachmentResizer.hasActivePreview else { return }
    let visible = viewportVisibleRect
    for paragraph in model.document.paragraphs
    where attachmentResizer.isPreviewing(paragraphID: paragraph.id) {
      _ = attachmentResizer.cancelPreview(
        forParagraphID: paragraph.id, in: model, layout: layout, visibleRect: visible)
    }
  }

  private func drawBlockHighlight(in context: CGContext, rect: CGRect) {
    guard let range = highlightedBlockRange, model.document.count > 0 else { return }
    let lower = max(0, range.lowerBound)
    let upper = min(model.document.count - 1, range.upperBound)
    guard lower <= upper else { return }
    let minY = layout.top(of: lower)
    let maxY =
      upper + 1 < layout.count
      ? layout.top(of: upper + 1)
      : layout.totalHeight - layout.theme.verticalPadding
    guard maxY > minY else { return }
    let horizontalInset = max(0, layout.padding - 6)
    let highlightRect = CGRect(
      x: horizontalInset,
      y: minY,
      width: max(0, layout.width - horizontalInset * 2),
      height: maxY - minY
    )
    guard highlightRect.width > 0, highlightRect.intersects(rect) else { return }
    let alpha: CGFloat = layout.theme.isDark ? 0.16 : 0.10
    let fillColor =
      layout.theme.accentColor.copy(alpha: alpha)
      ?? CGColor(srgbRed: 0.0, green: 0.48, blue: 1.0, alpha: alpha)
    let cornerRadius = min(6, highlightRect.width / 2, highlightRect.height / 2)
    let path = CGPath(
      roundedRect: highlightRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius,
      transform: nil)
    context.saveGState()
    context.setFillColor(fillColor)
    context.addPath(path)
    context.fillPath()
    context.restoreGState()
  }

  private func drawSearchHighlights(in context: CGContext, rect: CGRect) {
    guard !searchHighlightMatches.isEmpty, model.document.count > 0 else { return }
    let first = layout.position(at: CGPoint(x: 0, y: rect.minY)).paragraph
    let last = layout.position(at: CGPoint(x: max(rect.maxX, layout.width), y: rect.maxY)).paragraph
    guard first <= last else { return }
    let activeColor = CGColor(
      srgbRed: 1.0, green: 0.72, blue: 0.0, alpha: layout.theme.isDark ? 0.55 : 0.65)
    let passiveColor = CGColor(
      srgbRed: 1.0, green: 0.85, blue: 0.0, alpha: layout.theme.isDark ? 0.28 : 0.30)
    for (index, match) in searchHighlightMatches.enumerated() {
      guard match.end.paragraph >= first, match.start.paragraph <= last else { continue }
      guard match.start.paragraph >= 0, match.end.paragraph < model.document.count else { continue }
      let startLength = model.document.paragraphs[match.start.paragraph].length
      let endLength = model.document.paragraphs[match.end.paragraph].length
      guard match.start.offset <= startLength, match.end.offset <= endLength else { continue }
      context.setFillColor(index == activeSearchMatchIndex ? activeColor : passiveColor)
      for highlight in layout.selectionRects(
        from: match.start, to: match.end, model: model, in: rect)
      where highlight.intersects(rect) {
        context.fill(highlight)
      }
    }
  }

  private func updateCaret() {
    let isFocused = window?.firstResponder === self && window?.isKeyWindow == true
    let showsCaret = !isReadOnly && isFocused && model.selection == nil
    caretLayer.isHidden = !showsCaret
    guard showsCaret else { return }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    caretLayer.frame = caretRect
    CATransaction.commit()
    caretLayer.removeAnimation(forKey: "blink")
    let blink = CAKeyframeAnimation(keyPath: "opacity")
    blink.values = [1, 1, 0, 0]
    blink.keyTimes = [0, 0.5, 0.5, 1]
    blink.duration = 1.0
    blink.beginTime = CACurrentMediaTime() + 0.5
    blink.repeatCount = .infinity
    caretLayer.add(blink, forKey: "blink")
  }

  private func windowKeyChanged() { updateCaret() }

  private static func isStructuralBoundary(_ kind: BlockKind) -> Bool {
    switch kind {
    case .tableHeader, .tableDelimiter, .tableRow, .fence, .alert, .rule, .attachment:
      true
    case .paragraph, .heading, .bullet, .ordered, .code:
      false
    }
  }

  private func deleteTo(_ target: () -> TextPosition) {
    guard !isReadOnly, model.marked == nil else { return }
    edit {
      if model.selection == nil {
        let caret = model.caret
        let destination = target()
        if destination == caret { return }
        if destination.paragraph != caret.paragraph {
          let low = min(caret.paragraph, destination.paragraph)
          let high = max(caret.paragraph, destination.paragraph)
          let crossesStructural = (low...high).contains { index in
            guard index >= 0, index < model.document.count else { return false }
            return Self.isStructuralBoundary(model.document.paragraphs[index].content.block.kind)
          }
          if crossesStructural {
            let isForward = destination > caret
            let currentLength = model.document.paragraphs[caret.paragraph].length
            let edgeOffset = isForward ? currentLength : 0
            if caret.offset == edgeOffset {
              if isForward {
                model.deleteForward()
              } else {
                model.deleteBackward()
              }
            } else {
              let clamped = TextPosition(paragraph: caret.paragraph, offset: edgeOffset)
              model.select(anchor: caret, head: clamped)
              model.deleteSelection()
            }
            return
          }
        }
        model.select(anchor: caret, head: destination)
      }
      if model.selection != nil { model.deleteSelection() }
    }
  }

  private func move(forward: Bool, extending: Bool) {
    finishMarkedText()
    model.moveHorizontally(forward: forward, extending: extending)
    selectionChanged()
  }

  private func moveVertically(up: Bool, extending: Bool) {
    finishMarkedText()
    if !extending, let range = model.selection {
      model.setCaret(up ? range.start : range.end)
      selectionChanged()
      return
    }
    let caret = model.caret
    let x = goalX ?? caretRect.minX
    let target = layout.vertical(from: caret, upstream: isUpstream, up: up, goalX: x)
    model.setCaret(target.position, extending: extending)
    goalX = x
    selectionChanged(keepsGoal: true, upstream: !extending && target.upstream)
  }

  private func moveWord(forward: Bool, extending: Bool) {
    finishMarkedText()
    model.setCaret(wordBoundary(from: model.caret, forward: forward), extending: extending)
    selectionChanged()
  }

  private func moveLine(end: Bool, extending: Bool) {
    finishMarkedText()
    let target = layout.lineBoundary(of: model.caret, upstream: isUpstream, end: end)
    model.setCaret(target.position, extending: extending)
    selectionChanged(upstream: target.upstream)
  }

  private func moveParagraphEdge(end: Bool, extending: Bool) {
    finishMarkedText()
    let caret = model.caret
    let length = model.document.paragraphs[caret.paragraph].length
    var target = TextPosition(paragraph: caret.paragraph, offset: end ? length : 0)
    if target == caret {
      let next = caret.paragraph + (end ? 1 : -1)
      if next >= 0, next < model.document.count {
        target = TextPosition(
          paragraph: next, offset: end ? model.document.paragraphs[next].length : 0)
      }
    }
    model.setCaret(target, extending: extending)
    selectionChanged()
  }

  private func moveDocumentEdge(end: Bool, extending: Bool) {
    finishMarkedText()
    let last = model.document.count - 1
    model.setCaret(
      end
        ? TextPosition(paragraph: last, offset: model.document.paragraphs[last].length)
        : TextPosition(paragraph: 0, offset: 0), extending: extending)
    selectionChanged()
  }

  private func movePage(up: Bool, extending: Bool) {
    finishMarkedText()
    let height = max(40, visibleRect.height - 40)
    let caret = caretRect
    let x = goalX ?? caret.minX
    let y = up ? max(0, caret.midY - height) : min(bounds.maxY - 1, caret.midY + height)
    model.setCaret(layout.position(at: CGPoint(x: x, y: y)), extending: extending)
    goalX = x
    scrollPage(up: up)
    selectionChanged(keepsGoal: true)
  }

  private func scrollPage(up: Bool) {
    let visible = visibleRect
    let delta = max(40, visible.height - 40) * (up ? -1 : 1)
    scrollToVisible(visible.offsetBy(dx: 0, dy: delta))
  }

  private func wordBoundary(from position: TextPosition, forward: Bool) -> TextPosition {
    let text = model.document.paragraphs[position.paragraph].content.string as NSString
    let offset = min(max(0, position.offset), text.length)
    if forward {
      if offset >= text.length {
        return position.paragraph + 1 < model.document.count
          ? TextPosition(paragraph: position.paragraph + 1, offset: 0) : position
      }
      var result = text.length
      text.enumerateSubstrings(
        in: NSRange(location: offset, length: text.length - offset),
        options: .byWords
      ) { _, range, _, stop in
        result = range.location + range.length
        stop.pointee = true
      }
      return TextPosition(paragraph: position.paragraph, offset: result)
    }
    if offset == 0 {
      guard position.paragraph > 0 else { return position }
      return TextPosition(
        paragraph: position.paragraph - 1,
        offset: model.document.paragraphs[position.paragraph - 1].length)
    }
    var result = 0
    text.enumerateSubstrings(
      in: NSRange(location: 0, length: offset), options: [.byWords, .reverse]
    ) { _, range, _, stop in
      result = range.location
      stop.pointee = true
    }
    return TextPosition(paragraph: position.paragraph, offset: result)
  }

  private func plain(_ value: Any) -> String {
    if let attributed = value as? NSAttributedString { return attributed.string }
    return value as? String ?? ""
  }

  private func copySelectionToPasteboard() -> Bool {
    guard let plainText = model.selectedPlainText(), let markdown = model.selectedMarkdown() else {
      return false
    }
    pasteboard.clearContents()
    let hasCopiedPlainText = pasteboard.setString(plainText, forType: .string)
    let hasCopiedMarkdown = pasteboard.setString(markdown, forType: Self.markdownPasteboardType)
    if let html = model.selectedHTMLString() {
      _ = pasteboard.setString(html, forType: .html)
    }
    if let data = model.selectedFragmentData() {
      _ = pasteboard.setData(data, forType: Self.fragmentPasteboardType)
    }
    return hasCopiedPlainText && hasCopiedMarkdown
  }

  private func pasteboardHTML() -> String? {
    if let html = pasteboard.string(forType: .html), !html.isEmpty {
      return html
    }
    if let data = pasteboard.data(forType: .html),
      let html = String(data: data, encoding: .utf8),
      !html.isEmpty
    {
      return html
    }
    return nil
  }

  private func makeTableMenuItem() -> NSMenuItem {
    let title = localization.resolve(
      key: "editor.menu.table",
      defaultValue: "Table",
      fallback: String(localized: "editor.menu.table", defaultValue: "Table", bundle: .module)
    )
    let submenu = NSMenu(title: title)
    func add(_ itemTitle: String, _ action: Selector) {
      let entry = NSMenuItem(title: itemTitle, action: action, keyEquivalent: "")
      entry.target = self
      entry.isEnabled = validateTableAction(action, menuItem: entry)
      submenu.addItem(entry)
    }
    add(
      localization.resolve(
        key: "editor.menu.tableInsertRowAbove",
        defaultValue: "Insert Row Above",
        fallback: String(
          localized: "editor.menu.tableInsertRowAbove", defaultValue: "Insert Row Above",
          bundle: .module)
      ),
      #selector(tableInsertRowAboveAction(_:)))
    add(
      localization.resolve(
        key: "editor.menu.tableInsertRowBelow",
        defaultValue: "Insert Row Below",
        fallback: String(
          localized: "editor.menu.tableInsertRowBelow", defaultValue: "Insert Row Below",
          bundle: .module)
      ),
      #selector(tableInsertRowBelowAction(_:)))
    add(
      localization.resolve(
        key: "editor.menu.tableDeleteRow",
        defaultValue: "Delete Row",
        fallback: String(
          localized: "editor.menu.tableDeleteRow", defaultValue: "Delete Row", bundle: .module)
      ),
      #selector(tableDeleteRowAction(_:)))
    add(
      localization.resolve(
        key: "editor.menu.tableMoveRowUp",
        defaultValue: "Move Row Up",
        fallback: String(
          localized: "editor.menu.tableMoveRowUp", defaultValue: "Move Row Up", bundle: .module)
      ),
      #selector(tableMoveRowUpAction(_:)))
    add(
      localization.resolve(
        key: "editor.menu.tableMoveRowDown",
        defaultValue: "Move Row Down",
        fallback: String(
          localized: "editor.menu.tableMoveRowDown", defaultValue: "Move Row Down", bundle: .module)
      ),
      #selector(tableMoveRowDownAction(_:)))
    submenu.addItem(.separator())
    add(
      localization.resolve(
        key: "editor.menu.tableInsertColumnLeft",
        defaultValue: "Insert Column Left",
        fallback: String(
          localized: "editor.menu.tableInsertColumnLeft", defaultValue: "Insert Column Left",
          bundle: .module)
      ),
      #selector(tableInsertColumnLeftAction(_:)))
    add(
      localization.resolve(
        key: "editor.menu.tableInsertColumnRight",
        defaultValue: "Insert Column Right",
        fallback: String(
          localized: "editor.menu.tableInsertColumnRight", defaultValue: "Insert Column Right",
          bundle: .module)
      ),
      #selector(tableInsertColumnRightAction(_:)))
    add(
      localization.resolve(
        key: "editor.menu.tableDeleteColumn",
        defaultValue: "Delete Column",
        fallback: String(
          localized: "editor.menu.tableDeleteColumn", defaultValue: "Delete Column", bundle: .module
        )
      ),
      #selector(tableDeleteColumnAction(_:)))
    add(
      localization.resolve(
        key: "editor.menu.tableMoveColumnLeft",
        defaultValue: "Move Column Left",
        fallback: String(
          localized: "editor.menu.tableMoveColumnLeft", defaultValue: "Move Column Left",
          bundle: .module)
      ),
      #selector(tableMoveColumnLeftAction(_:)))
    add(
      localization.resolve(
        key: "editor.menu.tableMoveColumnRight",
        defaultValue: "Move Column Right",
        fallback: String(
          localized: "editor.menu.tableMoveColumnRight", defaultValue: "Move Column Right",
          bundle: .module)
      ),
      #selector(tableMoveColumnRightAction(_:)))
    submenu.addItem(.separator())
    add(
      localization.resolve(
        key: "editor.menu.tableAlignLeft",
        defaultValue: "Align Left",
        fallback: String(
          localized: "editor.menu.tableAlignLeft", defaultValue: "Align Left", bundle: .module)
      ),
      #selector(tableAlignLeftAction(_:)))
    add(
      localization.resolve(
        key: "editor.menu.tableAlignCenter",
        defaultValue: "Align Center",
        fallback: String(
          localized: "editor.menu.tableAlignCenter", defaultValue: "Align Center", bundle: .module)
      ),
      #selector(tableAlignCenterAction(_:)))
    add(
      localization.resolve(
        key: "editor.menu.tableAlignRight",
        defaultValue: "Align Right",
        fallback: String(
          localized: "editor.menu.tableAlignRight", defaultValue: "Align Right", bundle: .module)
      ),
      #selector(tableAlignRightAction(_:)))
    submenu.addItem(.separator())
    add(
      localization.resolve(
        key: "editor.menu.tableDeleteTable",
        defaultValue: "Delete Table",
        fallback: String(
          localized: "editor.menu.tableDeleteTable", defaultValue: "Delete Table", bundle: .module)
      ),
      #selector(tableDeleteTableAction(_:)))
    let tableItem = NSMenuItem(title: title, action: nil, keyEquivalent: "")
    tableItem.submenu = submenu
    return tableItem
  }

  private func styleMenuState(for style: InlineStyle) -> NSControl.StateValue {
    if model.activeStyles.contains(style) {
      return .on
    }
    if model.partialStyles.contains(style) {
      return .mixed
    }
    return .off
  }

  private func validateStyleAction(_ style: InlineStyle, menuItem: NSMenuItem?) -> Bool {
    guard !isReadOnly, model.marked == nil else {
      menuItem?.state = .off
      return false
    }
    menuItem?.state = styleMenuState(for: style)
    return true
  }

  private func validateTableAction(_ action: Selector?, menuItem: NSMenuItem?) -> Bool {
    guard !isReadOnly, model.marked == nil else {
      menuItem?.state = .off
      return false
    }
    if action == #selector(tableDeleteTableAction(_:)) {
      return model.isInTable
    }
    guard let coordinate = EditorTableOperations.cellCoordinate(in: model) else {
      menuItem?.state = .off
      return false
    }
    switch action {
    case #selector(tableInsertRowAboveAction(_:)):
      return !coordinate.isHeader
    case #selector(tableInsertRowBelowAction(_:)):
      return true
    case #selector(tableDeleteRowAction(_:)):
      return !coordinate.isHeader
    case #selector(tableMoveRowUpAction(_:)):
      return !coordinate.isHeader && coordinate.rowIndex > 1
    case #selector(tableMoveRowDownAction(_:)):
      return !coordinate.isHeader && coordinate.rowIndex + 1 < coordinate.rowCount
    case #selector(tableInsertColumnLeftAction(_:)),
      #selector(tableInsertColumnRightAction(_:)):
      return true
    case #selector(tableDeleteColumnAction(_:)):
      return coordinate.columnCount > 1
    case #selector(tableMoveColumnLeftAction(_:)):
      return coordinate.columnIndex > 0
    case #selector(tableMoveColumnRightAction(_:)):
      return coordinate.columnIndex + 1 < coordinate.columnCount
    case #selector(tableAlignLeftAction(_:)):
      menuItem?.state = currentTableAlignment(for: coordinate) == .left ? .on : .off
      return true
    case #selector(tableAlignCenterAction(_:)):
      menuItem?.state = currentTableAlignment(for: coordinate) == .center ? .on : .off
      return true
    case #selector(tableAlignRightAction(_:)):
      menuItem?.state = currentTableAlignment(for: coordinate) == .right ? .on : .off
      return true
    default:
      return false
    }
  }

  private func currentTableAlignment(for coordinate: EditorTableCellCoordinate) -> TableAlignment {
    let delimiterIndex = coordinate.tableStartParagraph + 1
    guard delimiterIndex >= 0, delimiterIndex < model.document.count,
      case .tableDelimiter(let alignments) = model.document.paragraphs[delimiterIndex].content.block
        .kind,
      coordinate.columnIndex < alignments.count
    else {
      return .none
    }
    return alignments[coordinate.columnIndex]
  }

  private func performTableOperation(_ operation: (EditorModel) -> EditorCommandOutcome) {
    guard !isReadOnly, model.marked == nil else { return }
    edit {
      _ = operation(model)
    }
  }
}

extension NoteTextView: @MainActor NSWritingToolsCoordinator.Delegate {
  // MARK: Contexts

  package func writingToolsCoordinator(
    _ writingToolsCoordinator: NSWritingToolsCoordinator,
    requestsContextsFor scope: NSWritingToolsCoordinator.ContextScope,
    completion: @escaping ([NSWritingToolsCoordinator.Context]) -> Void
  ) {
    guard !isReadOnly else {
      completion([])
      return
    }
    finishMarkedText()
    let selection = model.linearSelection
    let span: Range<Int>
    switch scope {
    case .userSelection:
      span = paragraphAligned(selection)
    default:
      span = 0..<model.linearLength
    }
    let units = model.text(
      from: model.position(linear: span.lowerBound), to: model.position(linear: span.upperBound))
    let text = NSAttributedString(string: String(decoding: units, as: UTF16.self))
    let focus: NSRange =
      selection.isEmpty
      ? NSRange(location: 0, length: span.count)
      : NSRange(location: selection.lowerBound - span.lowerBound, length: selection.count)
    let context = NSWritingToolsCoordinator.Context(attributedString: text, range: focus)
    writingContexts = [context.identifier: span.lowerBound]
    completion([context])
  }

  private func linearRange(_ range: NSRange, in context: NSWritingToolsCoordinator.Context)
    -> Range<Int>?
  {
    guard let start = writingContexts[context.identifier],
      range.location != NSNotFound,
      range.location >= 0,
      range.length >= 0
    else { return nil }
    let total = model.linearLength
    let (rawLower, isLowerOverflow) = start.addingReportingOverflow(range.location)
    guard !isLowerOverflow, rawLower <= total else { return nil }
    let (rawUpper, isUpperOverflow) = rawLower.addingReportingOverflow(range.length)
    let upper = isUpperOverflow ? total : min(rawUpper, total)
    return rawLower..<upper
  }

  // MARK: Applying changes

  package func writingToolsCoordinator(
    _ writingToolsCoordinator: NSWritingToolsCoordinator,
    replace range: NSRange,
    in context: NSWritingToolsCoordinator.Context,
    proposedText replacementText: NSAttributedString,
    reason: NSWritingToolsCoordinator.TextReplacementReason,
    animationParameters: NSWritingToolsCoordinator.AnimationParameters?,
    completion: @escaping (NSAttributedString?) -> Void
  ) {
    guard !isReadOnly, let target = linearRange(range, in: context) else {
      completion(nil)
      return
    }
    isApplyingWritingTools = true
    edit { model.replaceText(linear: target, with: replacementText.string) }
    isApplyingWritingTools = false
    completion(NSAttributedString(string: replacementText.string))
  }

  package func writingToolsCoordinator(
    _ writingToolsCoordinator: NSWritingToolsCoordinator,
    select ranges: [NSValue],
    in context: NSWritingToolsCoordinator.Context,
    completion: @escaping () -> Void
  ) {
    if let first = ranges.first?.rangeValue, let target = linearRange(first, in: context) {
      model.select(
        anchor: model.position(linear: target.lowerBound),
        head: model.position(linear: target.upperBound))
      selectionChanged()
    }
    completion()
  }

  // MARK: Geometry

  private func lineRects(_ range: NSRange, in context: NSWritingToolsCoordinator.Context)
    -> [CGRect]
  {
    guard let target = linearRange(range, in: context) else { return [] }
    let start = model.position(linear: target.lowerBound)
    let end = model.position(linear: target.upperBound)
    if start == end { return [layout.caretRect(start)] }
    return layout.selectionRects(from: start, to: end, model: model)
  }

  package func writingToolsCoordinator(
    _ writingToolsCoordinator: NSWritingToolsCoordinator,
    requestsBoundingBezierPathsFor range: NSRange,
    in context: NSWritingToolsCoordinator.Context,
    completion: @escaping ([NSBezierPath]) -> Void
  ) {
    completion(lineRects(range, in: context).map { NSBezierPath(rect: $0) })
  }

  package func writingToolsCoordinator(
    _ writingToolsCoordinator: NSWritingToolsCoordinator,
    requestsUnderlinePathsFor range: NSRange,
    in context: NSWritingToolsCoordinator.Context,
    completion: @escaping ([NSBezierPath]) -> Void
  ) {
    completion(
      lineRects(range, in: context).map {
        NSBezierPath(rect: CGRect(x: $0.minX, y: $0.maxY - 2, width: $0.width, height: 1))
      })
  }

  // MARK: Animations and previews

  package func writingToolsCoordinator(
    _ writingToolsCoordinator: NSWritingToolsCoordinator,
    prepareFor textAnimation: NSWritingToolsCoordinator.TextAnimation,
    for range: NSRange,
    in context: NSWritingToolsCoordinator.Context,
    completion: @escaping () -> Void
  ) {
    completion()
  }

  package func writingToolsCoordinator(
    _ writingToolsCoordinator: NSWritingToolsCoordinator,
    finish textAnimation: NSWritingToolsCoordinator.TextAnimation,
    for range: NSRange,
    in context: NSWritingToolsCoordinator.Context,
    completion: @escaping () -> Void
  ) {
    completion()
  }

  package func writingToolsCoordinator(
    _ writingToolsCoordinator: NSWritingToolsCoordinator,
    requestsPreviewFor textAnimation: NSWritingToolsCoordinator.TextAnimation,
    of range: NSRange,
    in context: NSWritingToolsCoordinator.Context,
    completion: @escaping ([NSTextPreview]?) -> Void
  ) {
    let rects = lineRects(range, in: context)
    guard let preview = preview(of: rects) else {
      completion(nil)
      return
    }
    completion([preview])
  }

  package func writingToolsCoordinator(
    _ writingToolsCoordinator: NSWritingToolsCoordinator,
    requestsPreviewFor rect: NSRect,
    in context: NSWritingToolsCoordinator.Context,
    completion: @escaping (NSTextPreview?) -> Void
  ) {
    completion(preview(of: [rect]))
  }

  private func preview(of rects: [CGRect]) -> NSTextPreview? {
    guard let first = rects.first else { return nil }
    let frame = rects.dropFirst().reduce(first) { $0.union($1) }.intersection(bounds)
    guard !frame.isEmpty,
      let image = snapshot(of: frame, scale: window?.backingScaleFactor ?? 2)
    else { return nil }
    return NSTextPreview(
      snapshotImage: image, presentationFrame: frame,
      candidateRects: rects.map { NSValue(rect: $0) })
  }

  private static func interceptedKey(for event: NSEvent) -> EditorInterceptedKey? {
    let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
    let characters = event.charactersIgnoringModifiers
    if modifiers == .shift {
      if event.keyCode == 48 || characters == "\t" || characters == "\u{19}" {
        return .shiftTab
      }
      return nil
    }
    guard modifiers.isEmpty else { return nil }
    if characters == "\u{19}" {
      return .shiftTab
    }
    if event.keyCode == 126 || characters == "\u{F700}" {
      return .upArrow
    }
    if event.keyCode == 125 || characters == "\u{F701}" {
      return .downArrow
    }
    if event.keyCode == 123 || characters == "\u{F702}" {
      return .leftArrow
    }
    if event.keyCode == 124 || characters == "\u{F703}" {
      return .rightArrow
    }
    if event.keyCode == 36 || event.keyCode == 76
      || characters == "\r" || characters == "\n" || characters == "\u{03}"
    {
      return .returnKey
    }
    if event.keyCode == 53 || characters == "\u{1B}" {
      return .escape
    }
    if event.keyCode == 48 || characters == "\t" {
      return .tab
    }
    return nil
  }

  private static func isLineBreakKeyEvent(_ event: NSEvent) -> Bool {
    let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
    guard modifiers == .shift || modifiers == .option else { return false }
    let characters = event.charactersIgnoringModifiers
    return event.keyCode == 36 || event.keyCode == 76
      || characters == "\r" || characters == "\n" || characters == "\u{03}"
  }

  private func isSelectionInTableCell() -> Bool {
    guard let selection = model.selection else {
      let targetIndex = model.caret.paragraph
      guard targetIndex >= 0, targetIndex < model.document.count else { return false }
      return model.document.paragraphs[targetIndex].content.block.kind.isTableCells
    }
    let start = selection.start.paragraph
    let end = selection.end.paragraph
    guard start >= 0, end < model.document.count, start <= end else { return false }
    let paragraphs = model.document.paragraphs
    guard paragraphs[start].content.block.kind.isTableCells,
      paragraphs[end].content.block.kind.isTableCells
    else { return false }
    for index in start...end {
      if case .tableDelimiter = paragraphs[index].content.block.kind {
        return false
      }
      if !paragraphs[index].content.block.kind.isTableCells {
        return false
      }
    }
    return true
  }
}

extension NoteTextView {
  package var isEditorFocused: Bool { window?.firstResponder === self }

  package var viewportVisibleRect: CGRect {
    let clip = enclosingScrollView?.contentView
    return clip.map { convert($0.bounds, from: $0) } ?? visibleRect
  }

  package func viewRect(forDocumentRect rect: CGRect) -> CGRect {
    if let scrollView = enclosingScrollView {
      return convert(rect, to: scrollView)
    }
    return rect.offsetBy(dx: -visibleRect.minX, dy: -visibleRect.minY)
  }

  package func scrollToViewportY(_ y: CGFloat, movesCaret: Bool) {
    prepareVisible(anchoredAt: max(0, y))
    if movesCaret {
      selectionChanged()
    } else {
      onBridgeStateChange?()
    }
  }

  package func focusEditor() {
    window?.makeFirstResponder(self)
    onBridgeStateChange?()
  }

  package func updateSearchHighlights(_ matches: [FindMatch], activeIndex: Int?) {
    guard searchHighlightMatches != matches || activeSearchMatchIndex != activeIndex else { return }
    searchHighlightMatches = matches
    activeSearchMatchIndex = activeIndex
    needsDisplay = true
  }

  package func updateHighlightedBlockRange(_ range: ClosedRange<Int>?) {
    guard highlightedBlockRange != range else { return }
    highlightedBlockRange = range
    needsDisplay = true
  }

  package func refreshAfterAttachmentPreview() {
    prepareVisible()
    updateCaret()
    needsDisplay = true
    window?.invalidateCursorRects(for: self)
    onBridgeStateChange?()
  }

  package func discardMarkedTextIfNeeded() {
    guard model.marked != nil else { return }
    inputContext?.discardMarkedText()
    model.cancelComposition()
  }

  package func finishMarkedTextIfNeeded() {
    finishMarkedText()
  }
}
