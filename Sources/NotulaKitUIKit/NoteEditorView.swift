#if canImport(UIKit)
  import NotulaKit
  import NotulaMarkdownKit
  import QuartzCore
  import UIKit
  import UniformTypeIdentifiers

  public final class NoteEditorView: UIScrollView, UITextInput, UIGestureRecognizerDelegate,
    @MainActor UIEditMenuInteractionDelegate
  {
    private struct ActiveResizeDrag {
      let paragraphID: Int
      let startPoint: CGPoint
      let initialWidth: CGFloat
      let maxWidth: CGFloat
      var currentWidth: CGFloat
    }

    private static let spellingAnnotationKey = "spelling"
    private static let markdownPasteboardType = "jp.labee.NotulaKit.markdown"
    private static let legacyMarkdownPasteboardType = "net.daringfireball.markdown"
    private static let fragmentPasteboardType = "jp.labee.NotulaKit.fragment"
    private static let accessibilityNotificationInterval: Duration = .milliseconds(250)
    private static let minAttachmentResizeWidth: CGFloat = 48

    public private(set) var model: EditorModel
    public let layout: NoteLayout
    package private(set) var headingOutline: EditorHeadingOutline
    package private(set) var attachmentResizer = EditorAttachmentResizer()
    public var attachmentAdapters: [any AttachmentSyntaxAdapterProtocol]
    var attachmentRevision = 0 {
      didSet {
        guard attachmentRevision != oldValue else { return }
        refresh(scrollsToCaret: false)
      }
    }
    public private(set) var lastEditMilliseconds = 0.0
    private(set) var metrics = EditMetrics()
    public private(set) var annotations = TextAnnotations()
    public var onEdit: (() -> Void)?
    public var onMarkdownChange: ((String) -> Void)?
    public var onMetrics: ((EditMetrics) -> Void)?
    package var onBridgeMetrics: ((EditMetrics) -> Void)?
    public var onAttachmentActivate: ((AttachmentReference) -> Void)?
    public var onLinkActivate: ((LinkActivation) -> Bool)?
    public var onFootnoteActivate: ((FootnoteActivation) -> Bool)?
    public var onMathActivate: ((EditorMathTarget) -> Bool)?
    public var onRequestLink: (() -> Void)?
    public var bridgeDocumentID: UUID
    public var localization: EditorLocalization = .default {
      didSet {
        applyDefaultAccessibilityLocalization()
      }
    }
    public var exportStrategy: EditorExportStrategy = .immediate {
      didSet {
        if isExportingImmediately, pendingExport != nil {
          flushExport()
        }
      }
    }
    public var isReadOnly = false {
      didSet {
        guard isReadOnly != oldValue else { return }
        if isReadOnly {
          cancelAllAttachmentPreviews()
          if model.marked != nil {
            inputDelegate?.textWillChange(self)
            inputDelegate?.selectionWillChange(self)
            model.cancelComposition()
            inputDelegate?.selectionDidChange(self)
            inputDelegate?.textDidChange(self)
          }
        }
        updateTextInteraction()
        updateCaret()
        render()
        onBridgeStateChange?()
      }
    }
    public var onBridgeStateChange: (() -> Void)?
    package var onBeforePaste: ((String?, TextPosition) -> Bool)?
    public var onInterceptKey: ((EditorInterceptedKey) -> Bool)?
    package var linkOpener: ((URL) -> Void)?
    package var searchHighlightMatches: [FindMatch] = []
    package var activeSearchMatchIndex: Int?
    package var highlightedBlockRange: ClosedRange<Int>?
    public var customTheme: NoteTheme? {
      didSet {
        if applyTraits() {
          relayout()
          setNeedsLayout()
          setNeedsDisplay()
        }
      }
    }
    private var lastMarkdown: String
    private var defaultAccessibilityLabel: String?
    private var defaultAccessibilityHint: String?
    private var isInsideEdit = false
    private var pendingExport: Task<Void, Never>?
    private var exportedRevision = 0
    private let markdownExporter = IncrementalMarkdownExporter()
    private let contentLayer = CALayer()
    private let caretLayer = CALayer()
    private let textChecker = UITextChecker()
    private var isPreparing = false
    private var isForwardingDeclinedPresses = false
    private var renderedBounds = CGRect.null
    private var storedWritingToolsBehaviorRawValue: Int?
    private var storedAllowedWritingToolsResultOptionsRawValue: UInt?
    private var lastAccessibilityNotificationAt: ContinuousClock.Instant?
    private var lastAnnouncedSelection: Range<Int>?
    private var activeResizeDrag: ActiveResizeDrag?
    private lazy var interactiveTapGesture: UITapGestureRecognizer = {
      let gesture = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
      gesture.cancelsTouchesInView = false
      gesture.delegate = self
      return gesture
    }()
    private lazy var attachmentResizePanGesture: UIPanGestureRecognizer = {
      let gesture = UIPanGestureRecognizer(
        target: self, action: #selector(didPanAttachmentResizeHandle(_:)))
      gesture.maximumNumberOfTouches = 1
      gesture.delegate = self
      return gesture
    }()
    private var textInteraction: UITextInteraction?
    private lazy var editMenuInteraction = UIEditMenuInteraction(delegate: self)

    public var autocorrectionType: UITextAutocorrectionType = .default
    public var spellCheckingType: UITextSpellCheckingType = .default {
      didSet {
        guard spellCheckingType != oldValue else { return }
        refreshSpellChecking()
      }
    }
    public var smartQuotesType: UITextSmartQuotesType = .no
    public var smartDashesType: UITextSmartDashesType = .no
    public var smartInsertDeleteType: UITextSmartInsertDeleteType = .no
    public var keyboardType: UIKeyboardType = .default
    public var selectionAffinity: UITextStorageDirection = .forward
    public var markedTextStyle: [NSAttributedString.Key: Any]?
    public weak var inputDelegate: UITextInputDelegate?

    @available(iOS 18.0, *)
    public var writingToolsBehavior: UIWritingToolsBehavior {
      get {
        if isReadOnly { return .none }
        return storedWritingToolsBehaviorRawValue.flatMap(UIWritingToolsBehavior.init(rawValue:))
          ?? .default
      }
      set { storedWritingToolsBehaviorRawValue = newValue.rawValue }
    }

    @available(iOS 18.0, *)
    public var allowedWritingToolsResultOptions: UIWritingToolsResultOptions {
      get {
        storedAllowedWritingToolsResultOptionsRawValue.map(
          UIWritingToolsResultOptions.init(rawValue:)) ?? .plainText
      }
      set { storedAllowedWritingToolsResultOptionsRawValue = newValue.rawValue }
    }

    public var isEditable: Bool { !isReadOnly }

    public lazy var tokenizer: UITextInputTokenizer = UITextInputStringTokenizer(textInput: self)

    public var textInputView: UIView { self }
    public var hasText: Bool { model.linearLength > 0 }
    public var beginningOfDocument: UITextPosition { NoteTextPosition(0) }
    public var endOfDocument: UITextPosition { NoteTextPosition(model.linearLength) }
    public var exportedMarkdown: String {
      markdownExporter.export(
        document: model.document,
        contents: attachmentResizer.hasActivePreview
          ? attachmentResizer.committedContents(in: model.document) : nil,
        attachmentAdapters: attachmentAdapters)
    }
    public var caretFrame: CGRect { layout.caretRect(model.displayCaret) }

    public var attachmentProvider: (any AttachmentProviderProtocol)? {
      get { layout.attachmentProvider }
      set {
        guard layout.attachmentProvider !== newValue else { return }
        layout.attachmentProvider = newValue
        relayout()
      }
    }

    public var codeHighlighter: (any CodeHighlighterProtocol)? {
      get { layout.codeHighlighter }
      set {
        guard layout.codeHighlighter !== newValue else { return }
        layout.codeHighlighter = newValue
        relayout()
      }
    }

    public var mathRenderer: (any MathRendererProtocol)? {
      get { layout.mathRenderer }
      set {
        guard layout.mathRenderer !== newValue else { return }
        layout.mathRenderer = newValue
        relayout()
      }
    }

    public override var keyCommands: [UIKeyCommand]? {
      var commands: [UIKeyCommand] = []
      if model.marked == nil {
        commands.append(contentsOf: [
          UIKeyCommand(
            input: UIKeyCommand.inputLeftArrow, modifierFlags: [],
            action: #selector(moveLeftCommand)),
          UIKeyCommand(
            input: UIKeyCommand.inputRightArrow, modifierFlags: [],
            action: #selector(moveRightCommand)),
          UIKeyCommand(
            input: UIKeyCommand.inputUpArrow, modifierFlags: [],
            action: #selector(moveUpCommand)),
          UIKeyCommand(
            input: UIKeyCommand.inputDownArrow, modifierFlags: [],
            action: #selector(moveDownCommand)),
          UIKeyCommand(
            input: UIKeyCommand.inputLeftArrow, modifierFlags: .shift,
            action: #selector(selectLeftCommand)),
          UIKeyCommand(
            input: UIKeyCommand.inputRightArrow, modifierFlags: .shift,
            action: #selector(selectRightCommand)),
          UIKeyCommand(
            input: UIKeyCommand.inputUpArrow, modifierFlags: .shift,
            action: #selector(selectUpCommand)),
          UIKeyCommand(
            input: UIKeyCommand.inputDownArrow, modifierFlags: .shift,
            action: #selector(selectDownCommand)),
        ])
        if !isReadOnly {
          commands.append(contentsOf: [
            UIKeyCommand(
              input: "\t", modifierFlags: [],
              action: #selector(insertTabCommand)),
            UIKeyCommand(
              input: "\t", modifierFlags: .shift,
              action: #selector(insertBacktabCommand)),
            UIKeyCommand(
              input: "\r", modifierFlags: .shift,
              action: #selector(insertLineBreakCommand)),
            UIKeyCommand(
              input: "\r", modifierFlags: .alternate,
              action: #selector(insertLineBreakCommand)),
            UIKeyCommand(
              input: "b", modifierFlags: .command,
              action: #selector(toggleBoldCommand)),
            UIKeyCommand(
              input: "i", modifierFlags: .command,
              action: #selector(toggleItalicCommand)),
            UIKeyCommand(
              input: "e", modifierFlags: .command,
              action: #selector(toggleCodeCommand)),
            UIKeyCommand(
              input: "x", modifierFlags: [.command, .shift],
              action: #selector(toggleStrikeCommand)),
            UIKeyCommand(
              input: "h", modifierFlags: [.command, .shift],
              action: #selector(toggleHighlightCommand)),
            UIKeyCommand(
              input: "v", modifierFlags: [.command, .shift],
              action: #selector(pasteAsPlainTextCommand)),
            UIKeyCommand(
              input: "v", modifierFlags: [.command, .alternate, .shift],
              action: #selector(pasteAsPlainTextCommand)),
          ])
          if onRequestLink != nil {
            commands.append(
              UIKeyCommand(
                input: "k", modifierFlags: .command,
                action: #selector(editLinkCommand))
            )
          }
        }
        if !isReadOnly {
          commands.insert(
            UIKeyCommand(
              input: "z", modifierFlags: [.command, .shift], action: #selector(redoCommand)),
            at: 0)
          commands.insert(
            UIKeyCommand(input: "z", modifierFlags: .command, action: #selector(undoCommand)),
            at: 0)
        }
        commands.append(
          UIKeyCommand(input: "\r", modifierFlags: .command, action: #selector(openLinkCommand))
        )
      }
      for command in commands {
        command.wantsPriorityOverSystemBehavior = true
      }
      return commands
    }

    public override var canBecomeFirstResponder: Bool { true }

    public override var undoManager: UndoManager? { engineUndoManager }

    public override var accessibilityValue: String? {
      get { model.plainText() }
      set { super.accessibilityValue = newValue }
    }

    public override var accessibilityTraits: UIAccessibilityTraits {
      get { super.accessibilityTraits.subtracting([.staticText, .notEnabled]) }
      set { super.accessibilityTraits = newValue }
    }

    public override var accessibilityCustomActions: [UIAccessibilityCustomAction]? {
      get {
        var actions = super.accessibilityCustomActions ?? []
        if let headingIndex = foldableHeadingParagraphForCaret() {
          let isCollapsed = layout.isHeadingCollapsed(at: headingIndex, in: model.document)
          let name =
            isCollapsed
            ? localization.resolve(
              key: "editor.accessibility.expandSection",
              defaultValue: "Expand Section",
              fallback: String(
                localized: "editor.accessibility.expandSection",
                defaultValue: "Expand Section",
                bundle: .module)
            )
            : localization.resolve(
              key: "editor.accessibility.collapseSection",
              defaultValue: "Collapse Section",
              fallback: String(
                localized: "editor.accessibility.collapseSection",
                defaultValue: "Collapse Section",
                bundle: .module)
            )
          let action = UIAccessibilityCustomAction(name: name) { [weak self] _ in
            self?.toggleHeadingFold(at: headingIndex) ?? false
          }
          actions.append(action)
        }
        return actions.isEmpty ? nil : actions
      }
      set { super.accessibilityCustomActions = newValue }
    }

    private lazy var engineUndoManager = EngineUndoManager(
      canUndo: { [weak self] in
        guard let self else { return false }
        return !isReadOnly && model.history.canUndo
      },
      canRedo: { [weak self] in
        guard let self else { return false }
        return !isReadOnly && model.history.canRedo
      },
      undo: { [weak self] in self?.undoCommand() },
      redo: { [weak self] in self?.redoCommand() })

    public var selectedTextRange: UITextRange? {
      get { NoteTextRange(model.linearSelection) }
      set {
        guard let range = (newValue as? NoteTextRange)?.range else { return }
        let bounded = clampedRange(range)
        if model.marked == nil && bounded == model.linearSelection {
          return
        }
        if let marked = model.linearMarked {
          if bounded.lowerBound >= marked.lowerBound && bounded.upperBound <= marked.upperBound {
            return
          }
          inputDelegate?.textWillChange(self)
          inputDelegate?.selectionWillChange(self)
          if isReadOnly {
            model.cancelComposition()
          } else {
            edit { model.commitMarked() }
          }
          inputDelegate?.selectionDidChange(self)
          inputDelegate?.textDidChange(self)
        }
        let finalRange = clampedRange(bounded)
        let anchor = model.position(linear: finalRange.lowerBound)
        let head = model.position(linear: finalRange.upperBound)
        if anchor == head {
          model.setCaret(anchor)
        } else {
          model.select(anchor: anchor, head: head)
        }
        refresh(scrollsToCaret: true)
        notifyAccessibilitySelectionChanged()
        onBridgeStateChange?()
      }
    }

    public var markedTextRange: UITextRange? {
      model.linearMarked.map { NoteTextRange($0) }
    }

    private var visibleContentRect: CGRect {
      CGRect(x: 0, y: contentOffset.y, width: bounds.width, height: bounds.height)
    }

    private var isSpellCheckingEnabled: Bool { spellCheckingType != .no }

    private var isExportingImmediately: Bool {
      switch exportStrategy {
      case .immediate:
        return true
      case .debounced(let duration):
        return duration <= .zero
      }
    }

    public init(
      markdown: String, width: CGFloat = 390,
      attachmentAdapters: [any AttachmentSyntaxAdapterProtocol] = []
    ) {
      self.attachmentAdapters = attachmentAdapters
      bridgeDocumentID = Self.makeDocumentID()
      lastMarkdown = markdown
      model = Self.makeModel(markdown: markdown, attachmentAdapters: attachmentAdapters)
      exportedRevision = model.revision
      layout = NoteLayout(width: width, theme: .standard(dark: false, bodySize: 17))
      headingOutline = EditorHeadingOutline(model: model, layout: layout)
      super.init(frame: CGRect(x: 0, y: 0, width: width, height: 600))
      backgroundColor = .systemBackground
      alwaysBounceVertical = true
      delaysContentTouches = false
      isAccessibilityElement = true
      applyDefaultAccessibilityLocalization()
      accessibilityIdentifier = "editor"
      keyboardDismissMode = .interactive
      contentLayer.actions = [
        "position": NSNull(), "bounds": NSNull(), "contents": NSNull(), "frame": NSNull(),
      ]
      caretLayer.actions = ["position": NSNull(), "bounds": NSNull(), "hidden": NSNull()]
      caretLayer.backgroundColor = UIColor.systemBlue.cgColor
      caretLayer.isHidden = true
      layer.addSublayer(contentLayer)
      layer.addSublayer(caretLayer)
      addGestureRecognizer(interactiveTapGesture)
      addGestureRecognizer(attachmentResizePanGesture)
      addInteraction(editMenuInteraction)
      updateTextInteraction()
      applyTraits()
      registerForTraitChanges([
        UITraitUserInterfaceStyle.self, UITraitPreferredContentSizeCategory.self,
      ]) { (view: NoteEditorView, _: UITraitCollection) in
        if view.applyTraits() {
          view.relayout()
        }
      }
      layout.update(model)
      checkVisibleSpelling()
      observeMarkdownChanges()
    }

    public required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: Content

    public func load(markdown: String) {
      inputDelegate?.textWillChange(self)
      inputDelegate?.selectionWillChange(self)
      pendingExport?.cancel()
      pendingExport = nil
      markdownExporter.reset()
      lastMarkdown = markdown
      activeResizeDrag = nil
      attachmentResizer = EditorAttachmentResizer()
      if model.marked != nil {
        model.cancelComposition()
      }
      model = Self.makeModel(markdown: markdown, attachmentAdapters: attachmentAdapters)
      exportedRevision = model.revision
      headingOutline = EditorHeadingOutline(model: model, layout: layout)
      annotations.removeAll()
      searchHighlightMatches = []
      activeSearchMatchIndex = nil
      highlightedBlockRange = nil
      lastAnnouncedSelection = nil
      observeMarkdownChanges()
      contentOffset = .zero
      relayout()
      checkVisibleSpelling()
      render()
      inputDelegate?.selectionDidChange(self)
      inputDelegate?.textDidChange(self)
      postAccessibilityLayoutChangedIfNeeded()
      onBridgeStateChange?()
    }

    public func applyExternal(markdown: String) {
      guard !Self.areUTF8BytesEqual(markdown, lastMarkdown) else { return }
      pendingExport?.cancel()
      pendingExport = nil
      cancelAllAttachmentPreviews()
      let hadMarkedText = model.marked != nil
      if hadMarkedText {
        inputDelegate?.textWillChange(self)
        inputDelegate?.selectionWillChange(self)
        model.cancelComposition()
      }
      if model.applyExternal(
        source: markdown, codec: GFMMarkdownCodec(attachmentAdapters: attachmentAdapters))
      {
        if !hadMarkedText {
          inputDelegate?.textWillChange(self)
          inputDelegate?.selectionWillChange(self)
        }
        markdownExporter.reset()
        lastMarkdown = markdown
        exportedRevision = model.revision
        if !headingOutline.collapsedHeadingIDs.isEmpty {
          headingOutline.syncCollapsedState(visibleRect: viewportVisibleRect)
        }
        annotations.removeAll()
        relayout()
        checkVisibleSpelling()
        render()
        inputDelegate?.selectionDidChange(self)
        inputDelegate?.textDidChange(self)
        postAccessibilityLayoutChangedIfNeeded()
        onBridgeStateChange?()
      } else if hadMarkedText {
        relayout()
        render()
        inputDelegate?.selectionDidChange(self)
        inputDelegate?.textDidChange(self)
        postAccessibilityLayoutChangedIfNeeded()
        onBridgeStateChange?()
      }
    }

    // MARK: Layout

    public override func layoutSubviews() {
      super.layoutSubviews()
      guard bounds.width > 0, bounds.height > 0 else { return }
      let wasEditing =
        isFirstResponder && !isDragging && !isDecelerating
        && !renderedBounds.isNull && renderedBounds.size != bounds.size
        && renderedBounds.intersects(caretFrame)
      if abs(layout.width - bounds.width) > 0.5 {
        let offset = layout.reflow(
          width: bounds.width, visible: renderedBounds.isNull ? bounds : renderedBounds,
          height: bounds.height, caret: wasEditing ? model.displayCaret : nil)
        prepareVisible(anchoredAt: offset)
        if wasEditing { scrollCaretVisible() }
        render()
        updateCaret()
        onBridgeStateChange?()
        return
      }
      if renderedBounds != bounds {
        refresh(scrollsToCaret: wasEditing)
        onBridgeStateChange?()
      }
    }

    public override func becomeFirstResponder() -> Bool {
      let result = super.becomeFirstResponder()
      updateCaret()
      onBridgeStateChange?()
      return result
    }

    public override func resignFirstResponder() -> Bool {
      if activeResizeDrag != nil {
        cancelAttachmentResizeDrag()
      }
      if model.marked != nil {
        inputDelegate?.textWillChange(self)
        inputDelegate?.selectionWillChange(self)
        if isReadOnly {
          model.cancelComposition()
        } else {
          edit { model.commitMarked() }
        }
        inputDelegate?.selectionDidChange(self)
        inputDelegate?.textDidChange(self)
      }
      if pendingExport != nil {
        flushExport()
      }
      let result = super.resignFirstResponder()
      refresh(scrollsToCaret: false)
      onBridgeStateChange?()
      return result
    }

    public func relayout() {
      refresh(scrollsToCaret: false)
    }

    public func refresh(scrollsToCaret: Bool) {
      refresh(scrollsToCaret: scrollsToCaret, paragraphCountBeforeEdit: nil)
    }

    public func snapshot(of rect: CGRect, scale: CGFloat) -> CGImage? {
      renderImage(of: rect, scale: scale)
    }

    // MARK: Editing

    public func edit(_ action: () -> Void) {
      let wasInsideEdit = isInsideEdit
      isInsideEdit = true
      defer { isInsideEdit = wasInsideEdit }
      let clock = ContinuousClock()
      let start = clock.now
      let paragraphCountBefore = model.document.count
      action()
      let afterModel = clock.now
      refresh(scrollsToCaret: true, paragraphCountBeforeEdit: paragraphCountBefore)
      let afterLayout = clock.now
      let modelMilliseconds = (afterModel - start).milliseconds
      let layoutMilliseconds = (afterLayout - afterModel).milliseconds
      let rebuiltParagraphs = layout.lastRebuilt
      let reusedParagraphs = layout.lastReused
      if isExportingImmediately && model.marked == nil {
        let exportMilliseconds = scheduleExport(shouldNotifyMetrics: false)
        metrics = EditMetrics(
          modelMilliseconds: modelMilliseconds,
          layoutMilliseconds: layoutMilliseconds,
          exportMilliseconds: exportMilliseconds,
          rebuiltParagraphs: rebuiltParagraphs,
          reusedParagraphs: reusedParagraphs)
        notifyMetrics()
      } else {
        metrics = EditMetrics(
          modelMilliseconds: modelMilliseconds,
          layoutMilliseconds: layoutMilliseconds,
          exportMilliseconds: 0,
          rebuiltParagraphs: rebuiltParagraphs,
          reusedParagraphs: reusedParagraphs)
        notifyMetrics()
        scheduleExport(shouldNotifyMetrics: true)
      }
      let elapsed = clock.now - start
      lastEditMilliseconds = elapsed.milliseconds
      if model.marked == nil { postAccessibilityLayoutChangedIfNeeded() }
      onEdit?()
      onBridgeStateChange?()
    }

    public override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
      guard model.marked == nil, onInterceptKey != nil else {
        super.pressesBegan(presses, with: event)
        return
      }
      var unhandled: Set<UIPress> = []
      var hasDeclinedPress = false
      for press in presses {
        if let key = press.key, let intercepted = Self.interceptedKey(for: key) {
          if interceptKeyIfNeeded(intercepted) {
            continue
          }
          hasDeclinedPress = true
        }
        unhandled.insert(press)
      }
      guard !unhandled.isEmpty else { return }
      let isForwardingBefore = isForwardingDeclinedPresses
      if hasDeclinedPress { isForwardingDeclinedPresses = true }
      defer { isForwardingDeclinedPresses = isForwardingBefore }
      super.pressesBegan(unhandled, with: event)
    }

    public func insertText(_ text: String) {
      guard !isReadOnly else { return }
      let isNewline = text == "\n" || text == "\r" || text == "\r\n"
      if !isForwardingDeclinedPresses, model.marked == nil {
        if isNewline, interceptKeyIfNeeded(.returnKey) {
          return
        }
        if text == "\t", interceptKeyIfNeeded(.tab) {
          return
        }
      }
      edit {
        if isNewline {
          model.commitMarked()
          model.newline()
        } else if text == "\t" {
          model.commitMarked()
          if !model.moveCell(forward: true) {
            model.indent(by: 1)
          }
        } else if text.utf8.count < 5 || !model.insertAttachment(text, adapters: attachmentAdapters)
        {
          model.insert(text)
        }
      }
    }

    public func deleteBackward() {
      guard !isReadOnly else { return }
      edit { model.deleteBackward() }
    }

    public func setMarkedText(_ markedText: String?, selectedRange: NSRange) {
      guard !isReadOnly else { return }
      let text = markedText ?? ""
      let selected = clampedSelectionRange(selectedRange, maxLength: (text as NSString).length)
      edit {
        model.setMarked(text, selected: selected)
      }
    }

    public func unmarkText() {
      guard !isReadOnly else { return }
      edit { model.commitMarked() }
    }

    public func replace(_ range: UITextRange, withText text: String) {
      guard !isReadOnly, let range = (range as? NoteTextRange)?.range else { return }
      let bounded = clampedRange(range)
      edit { model.replaceText(linear: bounded, with: text) }
    }

    public func textStyling(at position: UITextPosition, in direction: UITextStorageDirection)
      -> [NSAttributedString.Key: Any]?
    {
      [
        .font: UIFont.systemFont(ofSize: layout.theme.bodySize),
        .foregroundColor: UIColor(cgColor: layout.theme.textColor),
      ]
    }

    @objc public func undoCommand() {
      guard !isReadOnly, model.marked == nil else { return }
      inputDelegate?.textWillChange(self)
      inputDelegate?.selectionWillChange(self)
      edit { model.undo() }
      inputDelegate?.selectionDidChange(self)
      inputDelegate?.textDidChange(self)
      postAccessibilityAnnouncementIfNeeded(
        localization.resolve(
          key: "editor.accessibility.undone",
          defaultValue: "Undone",
          fallback: String(
            localized: "editor.accessibility.undone",
            defaultValue: "Undone",
            bundle: .module)
        ))
    }

    @objc public func redoCommand() {
      guard !isReadOnly, model.marked == nil else { return }
      inputDelegate?.textWillChange(self)
      inputDelegate?.selectionWillChange(self)
      edit { model.redo() }
      inputDelegate?.selectionDidChange(self)
      inputDelegate?.textDidChange(self)
      postAccessibilityAnnouncementIfNeeded(
        localization.resolve(
          key: "editor.accessibility.redone",
          defaultValue: "Redone",
          fallback: String(
            localized: "editor.accessibility.redone",
            defaultValue: "Redone",
            bundle: .module)
        ))
    }

    @discardableResult
    public func activateLink(at position: TextPosition) -> Bool {
      guard model.marked == nil, isReadOnly || model.selection == nil,
        let activation = model.linkActivation(at: position)
      else { return false }
      if let onLinkActivate, onLinkActivate(activation) {
        return true
      }
      if let linkOpener {
        linkOpener(activation.url)
      } else {
        UIApplication.shared.open(activation.url, options: [:], completionHandler: nil)
      }
      return true
    }

    @discardableResult
    public func activateFootnote(at position: TextPosition) -> Bool {
      guard model.marked == nil, isReadOnly || model.selection == nil,
        let onFootnoteActivate,
        let activation = EditorFootnoteQuery.activation(at: position, in: model)
      else { return false }
      return onFootnoteActivate(activation)
    }

    @discardableResult
    public func activateMath(at position: TextPosition) -> Bool {
      guard model.marked == nil, isReadOnly || model.selection == nil,
        let onMathActivate,
        let target = EditorMathEditor.target(at: position, in: model, layout: layout)
      else { return false }
      return onMathActivate(target)
    }

    @discardableResult
    public func activateMath(at point: CGPoint) -> Bool {
      guard model.marked == nil, isReadOnly || model.selection == nil,
        let onMathActivate,
        let target = EditorMathEditor.target(at: point, in: model, layout: layout)
      else { return false }
      return onMathActivate(target)
    }

    @discardableResult
    public func toggleHeadingFold(at paragraphIndex: Int) -> Bool {
      guard paragraphIndex >= 0, paragraphIndex < model.document.count else { return false }
      guard
        !layout.headingBodyParagraphIDs(forHeadingAt: paragraphIndex, in: model.document).isEmpty
      else { return false }
      let before = layout.collapsedParagraphIDs
      let caretBefore = model.caret
      let anchorBefore = model.anchor
      _ = headingOutline.toggleCollapsed(
        atParagraphIndex: paragraphIndex, visibleRect: viewportVisibleRect)
      guard layout.collapsedParagraphIDs != before else { return false }
      prepareVisible()
      render()
      updateCaret()
      if model.caret != caretBefore || model.anchor != anchorBefore {
        inputDelegate?.selectionWillChange(self)
        inputDelegate?.selectionDidChange(self)
        notifyAccessibilitySelectionChanged()
      }
      postAccessibilityLayoutChangedIfNeeded()
      onBridgeStateChange?()
      return true
    }

    @objc public func openLinkCommand() {
      guard !activateLink(at: model.caret) else { return }
      guard !activateFootnote(at: model.caret) else { return }
      _ = activateMath(at: model.caret)
    }

    public override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
      switch action {
      case #selector(copy(_:)):
        return model.selection != nil
      case #selector(cut(_:)):
        return !isReadOnly && model.selection != nil
      case #selector(paste(_:)):
        return !isReadOnly
          && model.marked == nil
          && (UIPasteboard.general.hasStrings
            || UIPasteboard.general.contains(pasteboardTypes: [
              Self.fragmentPasteboardType, Self.markdownPasteboardType,
              Self.legacyMarkdownPasteboardType, UTType.html.identifier,
            ])
            || (onBeforePaste != nil && !UIPasteboard.general.types.isEmpty))
      case #selector(selectAll(_:)):
        return model.linearLength > 0
      case #selector(select(_:)):
        return model.selection == nil && model.linearLength > 0
      case #selector(undoCommand):
        return !isReadOnly && model.marked == nil && model.history.canUndo
      case #selector(redoCommand):
        return !isReadOnly && model.marked == nil && model.history.canRedo
      case #selector(insertTabCommand), #selector(insertBacktabCommand),
        #selector(insertLineBreakCommand), #selector(toggleBoldCommand),
        #selector(toggleItalicCommand), #selector(toggleCodeCommand),
        #selector(toggleStrikeCommand), #selector(toggleHighlightCommand):
        return !isReadOnly && model.marked == nil
      case #selector(editLinkCommand):
        return !isReadOnly && model.marked == nil && onRequestLink != nil
      case #selector(pasteAsPlainTextCommand), #selector(pasteAsPlainText(_:)):
        return !isReadOnly && model.marked == nil && UIPasteboard.general.hasStrings
      case #selector(openLinkCommand):
        return model.marked == nil && (isReadOnly || model.selection == nil)
          && (model.linkActivation(at: model.caret) != nil
            || (onFootnoteActivate != nil
              && EditorFootnoteQuery.activation(at: model.caret, in: model) != nil)
            || (onMathActivate != nil
              && EditorMathEditor.target(at: model.caret, in: model, layout: layout) != nil))
      default:
        return super.canPerformAction(action, withSender: sender)
      }
    }

    public override func copy(_ sender: Any?) {
      guard let plainText = model.selectedPlainText(), let markdown = model.selectedMarkdown()
      else {
        return
      }
      UIPasteboard.general.setItems([pasteboardItem(plainText: plainText, markdown: markdown)])
    }

    func pasteboardItem(plainText: String, markdown: String) -> [String: Any] {
      var item: [String: Any] = [
        UTType.utf8PlainText.identifier: plainText,
        Self.markdownPasteboardType: markdown,
      ]
      if let html = model.selectedHTMLString() {
        item[UTType.html.identifier] = html
      }
      if let data = model.selectedFragmentData() {
        item[Self.fragmentPasteboardType] = data
      }
      return item
    }

    public override func cut(_ sender: Any?) {
      guard !isReadOnly,
        let plainText = model.selectedPlainText(),
        let markdown = model.selectedMarkdown()
      else { return }
      UIPasteboard.general.setItems([pasteboardItem(plainText: plainText, markdown: markdown)])
      inputDelegate?.textWillChange(self)
      inputDelegate?.selectionWillChange(self)
      edit { _ = model.cut() }
      inputDelegate?.selectionDidChange(self)
      inputDelegate?.textDidChange(self)
    }

    public override func paste(_ sender: Any?) {
      guard !isReadOnly, model.marked == nil else { return }
      let fragmentData = UIPasteboard.general.data(forPasteboardType: Self.fragmentPasteboardType)
      let hasValidFragment = fragmentData.flatMap(RichTextFragment.init(data:)) != nil
      let explicitMarkdown = pasteboardMarkdown()
      let plainText = UIPasteboard.general.string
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
      inputDelegate?.textWillChange(self)
      inputDelegate?.selectionWillChange(self)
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
      inputDelegate?.selectionDidChange(self)
      inputDelegate?.textDidChange(self)
    }

    @objc public func pasteAsPlainText(_ sender: Any?) {
      guard !isReadOnly, model.marked == nil else { return }
      guard let text = UIPasteboard.general.string, !text.isEmpty else { return }
      inputDelegate?.textWillChange(self)
      inputDelegate?.selectionWillChange(self)
      edit { model.insertPlainText(text) }
      inputDelegate?.selectionDidChange(self)
      inputDelegate?.textDidChange(self)
      notifyAccessibilitySelectionChanged()
    }

    public override func selectAll(_ sender: Any?) {
      inputDelegate?.selectionWillChange(self)
      model.selectAll()
      refresh(scrollsToCaret: false)
      inputDelegate?.selectionDidChange(self)
      notifyAccessibilitySelectionChanged()
      onBridgeStateChange?()
    }

    public override func select(_ sender: Any?) {
      let caret = model.caret
      let word = model.wordRange(at: caret)
      guard !word.isEmpty else { return }
      inputDelegate?.selectionWillChange(self)
      model.select(
        anchor: TextPosition(paragraph: caret.paragraph, offset: word.lowerBound),
        head: TextPosition(paragraph: caret.paragraph, offset: word.upperBound)
      )
      refresh(scrollsToCaret: false)
      inputDelegate?.selectionDidChange(self)
      notifyAccessibilitySelectionChanged()
      onBridgeStateChange?()
    }

    public override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer)
      -> Bool
    {
      if gestureRecognizer === attachmentResizePanGesture {
        guard !isReadOnly, model.marked == nil else { return false }
        let point = gestureRecognizer.location(in: self)
        guard let hit = layout.attachmentResizeHandleHit(at: point) else { return false }
        return attachmentResizer.canResize(paragraphID: hit.paragraphID, in: model)
      }
      if gestureRecognizer === panGestureRecognizer {
        let point = gestureRecognizer.location(in: self)
        if !isReadOnly, model.marked == nil,
          let hit = layout.attachmentResizeHandleHit(at: point),
          attachmentResizer.canResize(paragraphID: hit.paragraphID, in: model)
        {
          return false
        }
      }
      if gestureRecognizer === interactiveTapGesture {
        let point = gestureRecognizer.location(in: self)
        if layout.headingFoldHit(at: point) != nil
          || (!isReadOnly && layout.checkboxHit(at: point) != nil)
          || (onAttachmentActivate != nil && layout.attachmentHit(at: point) != nil)
        {
          return true
        }
        if model.marked == nil && model.selection == nil {
          let position = layout.position(at: point)
          if (isReadOnly || !isFirstResponder) && model.linkActivation(at: position) != nil {
            return true
          }
          if (onFootnoteActivate != nil
            && EditorFootnoteQuery.activation(at: position, in: model) != nil)
            || (onMathActivate != nil
              && EditorMathEditor.target(at: point, in: model, layout: layout) != nil)
          {
            return true
          }
        }
        return isFirstResponder && model.selection == nil && model.marked == nil
          && layout.position(at: point) == model.caret
      }
      return super.gestureRecognizerShouldBegin(gestureRecognizer)
    }

    public func gestureRecognizer(
      _ gestureRecognizer: UIGestureRecognizer,
      shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
      gestureRecognizer === interactiveTapGesture
    }

    public func editMenuInteraction(
      _ interaction: UIEditMenuInteraction,
      menuFor configuration: UIEditMenuConfiguration,
      suggestedActions: [UIMenuElement]
    ) -> UIMenu? {
      buildEditMenu(suggestedActions: suggestedActions)
    }

    public func editMenu(
      for textRange: UITextRange,
      suggestedActions: [UIMenuElement]
    ) -> UIMenu? {
      buildEditMenu(suggestedActions: suggestedActions)
    }

    public func text(in range: UITextRange) -> String? {
      guard let range = (range as? NoteTextRange)?.range else { return nil }
      let bounded = clampedRange(range)
      let units = model.text(
        from: model.position(linear: bounded.lowerBound),
        to: model.position(linear: bounded.upperBound))
      return String(decoding: units, as: UTF16.self)
    }

    public func textRange(from fromPosition: UITextPosition, to toPosition: UITextPosition)
      -> UITextRange?
    {
      guard let from = fromPosition as? NoteTextPosition, let to = toPosition as? NoteTextPosition
      else { return nil }
      return NoteTextRange(min(from.index, to.index)..<max(from.index, to.index))
    }

    public func position(from position: UITextPosition, offset: Int) -> UITextPosition? {
      guard let base = position as? NoteTextPosition else { return nil }
      let target = base.index + offset
      if target < 0 || target > model.linearLength { return nil }
      return NoteTextPosition(target)
    }

    public func position(
      from position: UITextPosition, in direction: UITextLayoutDirection, offset: Int
    )
      -> UITextPosition?
    {
      guard let base = position as? NoteTextPosition else { return nil }
      switch direction {
      case .left:
        return NoteTextPosition(min(max(0, base.index - offset), model.linearLength))
      case .right:
        return NoteTextPosition(min(max(0, base.index + offset), model.linearLength))
      case .up, .down:
        var current = model.position(linear: base.index)
        let goalX = layout.caretRect(current).minX
        var isUpstream = false
        for _ in 0..<max(0, offset) {
          let target = layout.vertical(
            from: current, upstream: isUpstream, up: direction == .up, goalX: goalX)
          current = target.position
          isUpstream = target.upstream
        }
        return NoteTextPosition(model.linear(current))
      @unknown default:
        return nil
      }
    }

    public func compare(_ position: UITextPosition, to other: UITextPosition) -> ComparisonResult {
      guard let first = position as? NoteTextPosition, let second = other as? NoteTextPosition
      else { return .orderedSame }
      if first.index == second.index { return .orderedSame }
      return first.index < second.index ? .orderedAscending : .orderedDescending
    }

    public func offset(from: UITextPosition, to toPosition: UITextPosition) -> Int {
      guard let first = from as? NoteTextPosition, let second = toPosition as? NoteTextPosition
      else { return 0 }
      return second.index - first.index
    }

    public func position(within range: UITextRange, farthestIn direction: UITextLayoutDirection)
      -> UITextPosition?
    {
      guard let range = (range as? NoteTextRange)?.range else { return nil }
      switch direction {
      case .up, .left: return NoteTextPosition(range.lowerBound)
      case .down, .right: return NoteTextPosition(range.upperBound)
      @unknown default: return NoteTextPosition(range.upperBound)
      }
    }

    public func characterRange(
      byExtending position: UITextPosition, in direction: UITextLayoutDirection
    )
      -> UITextRange?
    {
      guard let base = position as? NoteTextPosition else { return nil }
      switch direction {
      case .up, .left: return NoteTextRange(0..<base.index)
      case .down, .right: return NoteTextRange(base.index..<model.linearLength)
      @unknown default: return NoteTextRange(base.index..<base.index)
      }
    }

    public func baseWritingDirection(
      for position: UITextPosition, in direction: UITextStorageDirection
    )
      -> NSWritingDirection
    {
      .leftToRight
    }

    public func setBaseWritingDirection(
      _ writingDirection: NSWritingDirection, for range: UITextRange
    ) {}

    // MARK: Geometry

    public func firstRect(for range: UITextRange) -> CGRect {
      guard let range = (range as? NoteTextRange)?.range else { return .zero }
      let bounded = clampedRange(range)
      let start = model.position(linear: bounded.lowerBound)
      let end = model.position(linear: bounded.upperBound)
      let caret = layout.caretRect(start)
      guard start != end else { return caret }
      let line = layout.layout(start.paragraph).lineBounds(at: start.offset)
      let paragraphEnd =
        start.paragraph == end.paragraph ? end.offset : model.displayedLength(start.paragraph)
      let upper = min(paragraphEnd, line.upperBound)
      guard upper > start.offset,
        let rect = layout.selectionRects(
          from: start, to: TextPosition(paragraph: start.paragraph, offset: upper), model: model
        ).first
      else { return caret }
      return rect
    }

    public func caretRect(for position: UITextPosition) -> CGRect {
      guard let position = position as? NoteTextPosition else { return .zero }
      return layout.caretRect(model.position(linear: min(position.index, model.linearLength)))
    }

    public func selectionRects(for range: UITextRange) -> [UITextSelectionRect] {
      guard let range = (range as? NoteTextRange)?.range else { return [] }
      let bounded = clampedRange(range)
      guard !bounded.isEmpty else { return [] }
      let rects = layout.selectionRects(
        from: model.position(linear: bounded.lowerBound),
        to: model.position(linear: bounded.upperBound), model: model)
      return rects.enumerated().map { index, rect in
        NoteSelectionRect(
          frame: rect, containsStart: index == 0, containsEnd: index == rects.count - 1)
      }
    }

    public func closestPosition(to point: CGPoint) -> UITextPosition? {
      NoteTextPosition(model.linear(layout.position(at: point)))
    }

    public func closestPosition(to point: CGPoint, within range: UITextRange) -> UITextPosition? {
      guard let range = (range as? NoteTextRange)?.range else { return nil }
      let linear = model.linear(layout.position(at: point))
      return NoteTextPosition(min(max(linear, range.lowerBound), range.upperBound))
    }

    public func characterRange(at point: CGPoint) -> UITextRange? {
      let linear = model.linear(layout.position(at: point))
      return NoteTextRange(linear..<min(linear + 1, model.linearLength))
    }

    // MARK: Spell Checking

    public func spellingGuesses(for range: UITextRange) -> [String] {
      guard isSpellCheckingEnabled, let linearRange = (range as? NoteTextRange)?.range else {
        return []
      }
      let bounded = clampedRange(linearRange)
      guard !bounded.isEmpty else { return [] }
      let start = model.position(linear: bounded.lowerBound)
      let end = model.position(linear: bounded.upperBound)
      guard start.paragraph == end.paragraph else { return [] }
      guard !model.isElidedByMarked(start.paragraph), model.marked?.paragraph != start.paragraph
      else {
        return []
      }
      let paragraphText = model.document.paragraphs[start.paragraph].content.string
      let paragraphLength = (paragraphText as NSString).length
      guard start.offset >= 0, end.offset > start.offset, end.offset <= paragraphLength else {
        return []
      }
      let wordRange = NSRange(location: start.offset, length: end.offset - start.offset)
      return textChecker.guesses(
        forWordRange: wordRange, in: paragraphText, language: spellCheckLanguage()) ?? []
    }

    public func misspelledWordRange(at position: UITextPosition) -> UITextRange? {
      guard isSpellCheckingEnabled, let textPosition = position as? NoteTextPosition else {
        return nil
      }
      let clamped = min(max(textPosition.index, 0), model.linearLength)
      let target = model.position(linear: clamped)
      let base = model.linearStart(of: target.paragraph)
      for run in annotations.runs(paragraph: target.paragraph, model: model) {
        guard run.values[Self.spellingAnnotationKey] != nil else { continue }
        if run.range.contains(target.offset) || run.range.upperBound == target.offset {
          return NoteTextRange((base + run.range.lowerBound)..<(base + run.range.upperBound))
        }
      }
      return nil
    }

    public func replaceMisspelling(in range: UITextRange, with replacement: String) {
      replace(range, withText: replacement)
    }

    @objc private func moveLeftCommand() {
      guard !interceptKeyIfNeeded(.leftArrow) else { return }
      moveHorizontalCommand(forward: false, extending: false)
    }
    @objc private func moveRightCommand() {
      guard !interceptKeyIfNeeded(.rightArrow) else { return }
      moveHorizontalCommand(forward: true, extending: false)
    }
    @objc private func selectLeftCommand() {
      moveHorizontalCommand(forward: false, extending: true)
    }
    @objc private func selectRightCommand() {
      moveHorizontalCommand(forward: true, extending: true)
    }
    @objc private func moveUpCommand() {
      guard !interceptKeyIfNeeded(.upArrow) else { return }
      moveVerticalCommand(up: true, extending: false)
    }
    @objc private func moveDownCommand() {
      guard !interceptKeyIfNeeded(.downArrow) else { return }
      moveVerticalCommand(up: false, extending: false)
    }
    @objc private func selectUpCommand() { moveVerticalCommand(up: true, extending: true) }
    @objc private func selectDownCommand() { moveVerticalCommand(up: false, extending: true) }

    @objc private func insertTabCommand() {
      guard !isReadOnly, model.marked == nil else { return }
      if !isForwardingDeclinedPresses, interceptKeyIfNeeded(.tab) { return }
      inputDelegate?.textWillChange(self)
      inputDelegate?.selectionWillChange(self)
      edit {
        if !model.moveCell(forward: true) {
          model.indent(by: 1)
        }
      }
      inputDelegate?.selectionDidChange(self)
      inputDelegate?.textDidChange(self)
      notifyAccessibilitySelectionChanged()
    }

    @objc private func insertBacktabCommand() {
      guard !isReadOnly, model.marked == nil else { return }
      if !isForwardingDeclinedPresses, interceptKeyIfNeeded(.shiftTab) { return }
      inputDelegate?.textWillChange(self)
      inputDelegate?.selectionWillChange(self)
      edit {
        if !model.moveCell(forward: false) {
          model.indent(by: -1)
        }
      }
      inputDelegate?.selectionDidChange(self)
      inputDelegate?.textDidChange(self)
      notifyAccessibilitySelectionChanged()
    }

    @objc private func insertLineBreakCommand() {
      guard !isReadOnly, model.marked == nil else { return }
      inputDelegate?.textWillChange(self)
      inputDelegate?.selectionWillChange(self)
      edit { model.insertLineBreak() }
      inputDelegate?.selectionDidChange(self)
      inputDelegate?.textDidChange(self)
      notifyAccessibilitySelectionChanged()
    }

    @objc private func toggleBoldCommand() { toggle(.bold) }
    @objc private func toggleItalicCommand() { toggle(.italic) }
    @objc private func toggleCodeCommand() { toggle(.code) }
    @objc private func toggleStrikeCommand() { toggle(.strike) }
    @objc private func toggleHighlightCommand() { toggle(.highlight) }

    @objc private func editLinkCommand() {
      guard !isReadOnly, model.marked == nil else { return }
      onRequestLink?()
    }

    @objc private func pasteAsPlainTextCommand() {
      pasteAsPlainText(nil)
    }

    private func buildEditMenu(suggestedActions: [UIMenuElement]) -> UIMenu? {
      guard model.marked == nil else { return nil }
      var leadingElements: [UIMenuElement] = []
      if isReadOnly || model.selection == nil, model.linkActivation(at: model.caret) != nil {
        let openAction = UIAction(
          title: localization.resolve(
            key: "editor.menu.openLink",
            defaultValue: "Open Link",
            fallback: String(
              localized: "editor.menu.openLink", defaultValue: "Open Link", bundle: .module)
          ),
          image: UIImage(systemName: "arrow.up.right.square")
        ) { [weak self] _ in
          guard let self else { return }
          _ = activateLink(at: model.caret)
        }
        leadingElements.append(openAction)
      }
      var trailingElements: [UIMenuElement] = []
      if !isReadOnly {
        if UIPasteboard.general.hasStrings {
          let pastePlainAction = UIAction(
            title: localization.resolve(
              key: "editor.menu.pasteAsPlainText",
              defaultValue: "Paste as Plain Text",
              fallback: String(
                localized: "editor.menu.pasteAsPlainText", defaultValue: "Paste as Plain Text",
                bundle: .module)
            ),
            image: UIImage(systemName: "doc.on.clipboard")
          ) { [weak self] _ in
            self?.pasteAsPlainText(nil)
          }
          trailingElements.append(pastePlainAction)
        }
        trailingElements.append(makeFormatEditMenu())
        if model.isInTable {
          trailingElements.append(makeTableEditMenu())
        } else {
          let insertTableAction = UIAction(
            title: localization.resolve(
              key: "editor.menu.insertTable",
              defaultValue: "Insert Table",
              fallback: String(
                localized: "editor.menu.insertTable", defaultValue: "Insert Table", bundle: .module)
            ),
            image: UIImage(systemName: "tablecells")
          ) { [weak self] _ in
            self?.insertTable()
          }
          trailingElements.append(insertTableAction)
        }
      }
      if leadingElements.isEmpty && trailingElements.isEmpty {
        return nil
      }
      return UIMenu(children: leadingElements + suggestedActions + trailingElements)
    }

    private func makeFormatEditMenu() -> UIMenu {
      let activeStyles = model.activeStyles
      var actions: [UIAction] = [
        UIAction(
          title: localization.resolve(
            key: "editor.menu.bold",
            defaultValue: "Bold",
            fallback: String(localized: "editor.menu.bold", defaultValue: "Bold", bundle: .module)
          ),
          image: UIImage(systemName: "bold"),
          state: activeStyles.contains(.bold) ? .on : .off
        ) { [weak self] _ in
          self?.toggle(.bold)
        },
        UIAction(
          title: localization.resolve(
            key: "editor.menu.italic",
            defaultValue: "Italic",
            fallback: String(
              localized: "editor.menu.italic", defaultValue: "Italic", bundle: .module)
          ),
          image: UIImage(systemName: "italic"),
          state: activeStyles.contains(.italic) ? .on : .off
        ) { [weak self] _ in
          self?.toggle(.italic)
        },
        UIAction(
          title: localization.resolve(
            key: "editor.menu.code",
            defaultValue: "Code",
            fallback: String(localized: "editor.menu.code", defaultValue: "Code", bundle: .module)
          ),
          image: UIImage(systemName: "chevron.left.forwardslash.chevron.right"),
          state: activeStyles.contains(.code) ? .on : .off
        ) { [weak self] _ in
          self?.toggle(.code)
        },
        UIAction(
          title: localization.resolve(
            key: "editor.menu.strikethrough",
            defaultValue: "Strikethrough",
            fallback: String(
              localized: "editor.menu.strikethrough", defaultValue: "Strikethrough", bundle: .module
            )
          ),
          image: UIImage(systemName: "strikethrough"),
          state: activeStyles.contains(.strike) ? .on : .off
        ) { [weak self] _ in
          self?.toggle(.strike)
        },
        UIAction(
          title: localization.resolve(
            key: "editor.menu.highlight",
            defaultValue: "Highlight",
            fallback: String(
              localized: "editor.menu.highlight", defaultValue: "Highlight", bundle: .module)
          ),
          image: UIImage(systemName: "highlighter"),
          state: activeStyles.contains(.highlight) ? .on : .off
        ) { [weak self] _ in
          self?.toggle(.highlight)
        },
      ]
      if onRequestLink != nil {
        actions.append(
          UIAction(
            title: localization.resolve(
              key: "editor.menu.link",
              defaultValue: "Link…",
              fallback: String(
                localized: "editor.menu.link", defaultValue: "Link…", bundle: .module)
            ),
            image: UIImage(systemName: "link")
          ) { [weak self] _ in
            guard let self, !isReadOnly, model.marked == nil else { return }
            onRequestLink?()
          }
        )
      }
      return UIMenu(
        title: localization.resolve(
          key: "editor.menu.format",
          defaultValue: "Format",
          fallback: String(localized: "editor.menu.format", defaultValue: "Format", bundle: .module)
        ),
        image: UIImage(systemName: "textformat"),
        children: actions
      )
    }

    private func makeTableEditMenu() -> UIMenu {
      let coordinate = EditorTableOperations.cellCoordinate(in: model)
      let hasCell = coordinate != nil
      let isHeader = coordinate?.isHeader ?? true
      let alignment = coordinate.map(currentTableAlignment(for:)) ?? .none
      let rowActions: [UIAction] = [
        UIAction(
          title: localization.resolve(
            key: "editor.menu.tableInsertRowAbove",
            defaultValue: "Insert Row Above",
            fallback: String(
              localized: "editor.menu.tableInsertRowAbove", defaultValue: "Insert Row Above",
              bundle: .module)
          ),
          attributes: hasCell && !isHeader ? [] : .disabled
        ) { [weak self] _ in
          guard let self else { return }
          performTableOperation {
            EditorTableOperations.insertRowAbove(in: $0, isReadOnly: self.isReadOnly)
          }
        },
        UIAction(
          title: localization.resolve(
            key: "editor.menu.tableInsertRowBelow",
            defaultValue: "Insert Row Below",
            fallback: String(
              localized: "editor.menu.tableInsertRowBelow", defaultValue: "Insert Row Below",
              bundle: .module)
          ),
          attributes: hasCell ? [] : .disabled
        ) { [weak self] _ in
          guard let self else { return }
          performTableOperation {
            EditorTableOperations.insertRowBelow(in: $0, isReadOnly: self.isReadOnly)
          }
        },
        UIAction(
          title: localization.resolve(
            key: "editor.menu.tableDeleteRow",
            defaultValue: "Delete Row",
            fallback: String(
              localized: "editor.menu.tableDeleteRow", defaultValue: "Delete Row", bundle: .module)
          ),
          attributes: hasCell && !isHeader ? .destructive : .disabled
        ) { [weak self] _ in
          guard let self else { return }
          performTableOperation {
            EditorTableOperations.deleteRow(in: $0, isReadOnly: self.isReadOnly)
          }
        },
        UIAction(
          title: localization.resolve(
            key: "editor.menu.tableMoveRowUp",
            defaultValue: "Move Row Up",
            fallback: String(
              localized: "editor.menu.tableMoveRowUp", defaultValue: "Move Row Up", bundle: .module)
          ),
          attributes: (coordinate.map { !$0.isHeader && $0.rowIndex > 1 } ?? false) ? [] : .disabled
        ) { [weak self] _ in
          guard let self else { return }
          performTableOperation {
            EditorTableOperations.moveRowUp(in: $0, isReadOnly: self.isReadOnly)
          }
        },
        UIAction(
          title: localization.resolve(
            key: "editor.menu.tableMoveRowDown",
            defaultValue: "Move Row Down",
            fallback: String(
              localized: "editor.menu.tableMoveRowDown", defaultValue: "Move Row Down",
              bundle: .module)
          ),
          attributes: (coordinate.map { !$0.isHeader && $0.rowIndex + 1 < $0.rowCount } ?? false)
            ? [] : .disabled
        ) { [weak self] _ in
          guard let self else { return }
          performTableOperation {
            EditorTableOperations.moveRowDown(in: $0, isReadOnly: self.isReadOnly)
          }
        },
      ]
      let columnActions: [UIAction] = [
        UIAction(
          title: localization.resolve(
            key: "editor.menu.tableInsertColumnLeft",
            defaultValue: "Insert Column Left",
            fallback: String(
              localized: "editor.menu.tableInsertColumnLeft", defaultValue: "Insert Column Left",
              bundle: .module)
          ),
          attributes: hasCell ? [] : .disabled
        ) { [weak self] _ in
          guard let self else { return }
          performTableOperation {
            EditorTableOperations.insertColumnLeft(in: $0, isReadOnly: self.isReadOnly)
          }
        },
        UIAction(
          title: localization.resolve(
            key: "editor.menu.tableInsertColumnRight",
            defaultValue: "Insert Column Right",
            fallback: String(
              localized: "editor.menu.tableInsertColumnRight", defaultValue: "Insert Column Right",
              bundle: .module)
          ),
          attributes: hasCell ? [] : .disabled
        ) { [weak self] _ in
          guard let self else { return }
          performTableOperation {
            EditorTableOperations.insertColumnRight(in: $0, isReadOnly: self.isReadOnly)
          }
        },
        UIAction(
          title: localization.resolve(
            key: "editor.menu.tableDeleteColumn",
            defaultValue: "Delete Column",
            fallback: String(
              localized: "editor.menu.tableDeleteColumn", defaultValue: "Delete Column",
              bundle: .module)
          ),
          attributes: (coordinate.map { $0.columnCount > 1 } ?? false) ? .destructive : .disabled
        ) { [weak self] _ in
          guard let self else { return }
          performTableOperation {
            EditorTableOperations.deleteColumn(in: $0, isReadOnly: self.isReadOnly)
          }
        },
        UIAction(
          title: localization.resolve(
            key: "editor.menu.tableMoveColumnLeft",
            defaultValue: "Move Column Left",
            fallback: String(
              localized: "editor.menu.tableMoveColumnLeft", defaultValue: "Move Column Left",
              bundle: .module)
          ),
          attributes: (coordinate.map { $0.columnIndex > 0 } ?? false) ? [] : .disabled
        ) { [weak self] _ in
          guard let self else { return }
          performTableOperation {
            EditorTableOperations.moveColumnLeft(in: $0, isReadOnly: self.isReadOnly)
          }
        },
        UIAction(
          title: localization.resolve(
            key: "editor.menu.tableMoveColumnRight",
            defaultValue: "Move Column Right",
            fallback: String(
              localized: "editor.menu.tableMoveColumnRight", defaultValue: "Move Column Right",
              bundle: .module)
          ),
          attributes: (coordinate.map { $0.columnIndex + 1 < $0.columnCount } ?? false)
            ? [] : .disabled
        ) { [weak self] _ in
          guard let self else { return }
          performTableOperation {
            EditorTableOperations.moveColumnRight(in: $0, isReadOnly: self.isReadOnly)
          }
        },
      ]
      let alignmentActions: [UIAction] = [
        UIAction(
          title: localization.resolve(
            key: "editor.menu.tableAlignLeft",
            defaultValue: "Align Left",
            fallback: String(
              localized: "editor.menu.tableAlignLeft", defaultValue: "Align Left", bundle: .module)
          ),
          attributes: hasCell ? [] : .disabled,
          state: alignment == .left ? .on : .off
        ) { [weak self] _ in
          guard let self else { return }
          performTableOperation {
            EditorTableOperations.setAlignment(.left, in: $0, isReadOnly: self.isReadOnly)
          }
        },
        UIAction(
          title: localization.resolve(
            key: "editor.menu.tableAlignCenter",
            defaultValue: "Align Center",
            fallback: String(
              localized: "editor.menu.tableAlignCenter", defaultValue: "Align Center",
              bundle: .module)
          ),
          attributes: hasCell ? [] : .disabled,
          state: alignment == .center ? .on : .off
        ) { [weak self] _ in
          guard let self else { return }
          performTableOperation {
            EditorTableOperations.setAlignment(.center, in: $0, isReadOnly: self.isReadOnly)
          }
        },
        UIAction(
          title: localization.resolve(
            key: "editor.menu.tableAlignRight",
            defaultValue: "Align Right",
            fallback: String(
              localized: "editor.menu.tableAlignRight", defaultValue: "Align Right", bundle: .module
            )
          ),
          attributes: hasCell ? [] : .disabled,
          state: alignment == .right ? .on : .off
        ) { [weak self] _ in
          guard let self else { return }
          performTableOperation {
            EditorTableOperations.setAlignment(.right, in: $0, isReadOnly: self.isReadOnly)
          }
        },
      ]
      let deleteTableAction = UIAction(
        title: localization.resolve(
          key: "editor.menu.tableDeleteTable",
          defaultValue: "Delete Table",
          fallback: String(
            localized: "editor.menu.tableDeleteTable", defaultValue: "Delete Table", bundle: .module
          )
        ),
        attributes: .destructive
      ) { [weak self] _ in
        guard let self else { return }
        performTableOperation {
          EditorTableOperations.deleteTable(in: $0, isReadOnly: self.isReadOnly)
        }
      }
      return UIMenu(
        title: localization.resolve(
          key: "editor.menu.table",
          defaultValue: "Table",
          fallback: String(localized: "editor.menu.table", defaultValue: "Table", bundle: .module)
        ),
        image: UIImage(systemName: "tablecells"),
        children: [
          UIMenu(options: .displayInline, children: rowActions),
          UIMenu(options: .displayInline, children: columnActions),
          UIMenu(options: .displayInline, children: alignmentActions),
          UIMenu(options: .displayInline, children: [deleteTableAction]),
        ])
    }

    private func currentTableAlignment(
      for coordinate: EditorTableCellCoordinate
    ) -> TableAlignment {
      let delimiterIndex = coordinate.tableStartParagraph + 1
      guard delimiterIndex >= 0, delimiterIndex < model.document.count,
        case .tableDelimiter(let alignments) = model.document.paragraphs[delimiterIndex].content
          .block.kind,
        coordinate.columnIndex < alignments.count
      else {
        return .none
      }
      return alignments[coordinate.columnIndex]
    }

    private func performTableOperation(_ operation: (EditorModel) -> EditorCommandOutcome) {
      guard !isReadOnly, model.marked == nil else { return }
      inputDelegate?.textWillChange(self)
      inputDelegate?.selectionWillChange(self)
      edit {
        _ = operation(model)
      }
      inputDelegate?.selectionDidChange(self)
      inputDelegate?.textDidChange(self)
      notifyAccessibilitySelectionChanged()
    }

    private func toggle(_ style: InlineStyle) {
      guard !isReadOnly, model.marked == nil else { return }
      inputDelegate?.textWillChange(self)
      inputDelegate?.selectionWillChange(self)
      edit {
        model.toggle(style)
      }
      inputDelegate?.selectionDidChange(self)
      inputDelegate?.textDidChange(self)
      notifyAccessibilitySelectionChanged()
    }

    private func insertTable() {
      guard !isReadOnly, model.marked == nil else { return }
      inputDelegate?.textWillChange(self)
      inputDelegate?.selectionWillChange(self)
      edit {
        model.insertTable(columns: 2)
      }
      inputDelegate?.selectionDidChange(self)
      inputDelegate?.textDidChange(self)
      notifyAccessibilitySelectionChanged()
    }

    private func interceptKeyIfNeeded(_ key: EditorInterceptedKey) -> Bool {
      guard model.marked == nil, let onInterceptKey else { return false }
      return onInterceptKey(key)
    }

    private static func interceptedKey(for key: UIKey) -> EditorInterceptedKey? {
      let modifiers = key.modifierFlags.intersection([.command, .alternate, .control, .shift])
      let characters = key.charactersIgnoringModifiers
      if modifiers == .shift {
        if key.keyCode == .keyboardTab || characters == "\t" {
          return .shiftTab
        }
        return nil
      }
      guard modifiers.isEmpty else { return nil }
      switch key.keyCode {
      case .keyboardUpArrow: return .upArrow
      case .keyboardDownArrow: return .downArrow
      case .keyboardLeftArrow: return .leftArrow
      case .keyboardRightArrow: return .rightArrow
      case .keyboardReturnOrEnter, .keypadEnter: return .returnKey
      case .keyboardEscape: return .escape
      case .keyboardTab: return .tab
      default:
        switch characters {
        case UIKeyCommand.inputUpArrow: return .upArrow
        case UIKeyCommand.inputDownArrow: return .downArrow
        case UIKeyCommand.inputLeftArrow: return .leftArrow
        case UIKeyCommand.inputRightArrow: return .rightArrow
        case "\r", "\n": return .returnKey
        case UIKeyCommand.inputEscape: return .escape
        case "\t": return .tab
        default: return nil
        }
      }
    }

    private func moveHorizontalCommand(forward: Bool, extending: Bool) {
      let hasMarkedText = model.marked != nil
      if hasMarkedText { inputDelegate?.textWillChange(self) }
      inputDelegate?.selectionWillChange(self)
      model.moveHorizontally(forward: forward, extending: extending)
      refresh(scrollsToCaret: true)
      inputDelegate?.selectionDidChange(self)
      if hasMarkedText { inputDelegate?.textDidChange(self) }
      notifyAccessibilitySelectionChanged()
      onBridgeStateChange?()
    }

    private func moveVerticalCommand(up: Bool, extending: Bool) {
      let hasMarkedText = model.marked != nil
      if hasMarkedText { inputDelegate?.textWillChange(self) }
      inputDelegate?.selectionWillChange(self)
      let current = model.caret
      let goalX = layout.caretRect(current).minX
      let target = layout.vertical(from: current, upstream: false, up: up, goalX: goalX)
      model.setCaret(target.position, extending: extending)
      refresh(scrollsToCaret: true)
      inputDelegate?.selectionDidChange(self)
      if hasMarkedText { inputDelegate?.textDidChange(self) }
      notifyAccessibilitySelectionChanged()
      onBridgeStateChange?()
    }

    private func refresh(scrollsToCaret: Bool, paragraphCountBeforeEdit: Int?) {
      layout.update(model)
      prepareVisible()
      if scrollsToCaret { scrollCaretVisible() }
      if let paragraphCountBeforeEdit {
        updateSpellingAfterEdit(paragraphCountBefore: paragraphCountBeforeEdit)
      }
      render()
      updateCaret()
    }

    private func prepareVisible(anchoredAt offset: CGFloat? = nil) {
      guard !isPreparing else { return }
      isPreparing = true
      defer { isPreparing = false }
      var pinned = [model.caret.paragraph]
      if let selection = model.selection {
        pinned.append(selection.start.paragraph)
        pinned.append(selection.end.paragraph)
      }
      var visible = visibleContentRect
      if let offset { visible.origin.y = offset }
      let delta = layout.prepare(visible: visible, pinned: pinned)
      let height = max(layout.totalHeight, bounds.height)
      if abs(contentSize.height - height) > 0.5 || abs(contentSize.width - layout.width) > 0.5 {
        contentSize = CGSize(width: layout.width, height: height)
      }
      if offset != nil || abs(delta) > 0.5 {
        let target = min(max(0, visible.minY + delta), max(0, height - bounds.height))
        contentOffset = CGPoint(x: 0, y: target)
      }
    }

    private func scrollCaretVisible() {
      let rect = caretFrame.insetBy(dx: 0, dy: -12)
      var offset = contentOffset.y
      if rect.minY < offset {
        offset = rect.minY
      } else if rect.maxY > offset + bounds.height {
        offset = rect.maxY - bounds.height
      }
      offset = min(max(0, offset), max(0, contentSize.height - bounds.height))
      guard abs(offset - contentOffset.y) > 0.5 else { return }
      contentOffset = CGPoint(x: 0, y: offset)
      prepareVisible()
    }

    private func render() {
      let visible = visibleContentRect.intersection(CGRect(origin: .zero, size: contentSize))
      renderedBounds = bounds
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      defer { CATransaction.commit() }
      guard !visible.isEmpty else {
        contentLayer.contents = nil
        return
      }
      let scale = max(1, traitCollection.displayScale)
      contentLayer.contentsScale = scale
      contentLayer.frame = visible
      contentLayer.contents = renderImage(of: visible, scale: scale)
    }

    private func renderImage(of rect: CGRect, scale: CGFloat) -> CGImage? {
      guard rect.width.isFinite, rect.height.isFinite, scale.isFinite,
        let pixelWidth = Int(exactly: (rect.width * scale).rounded(.up)),
        let pixelHeight = Int(exactly: (rect.height * scale).rounded(.up))
      else { return nil }
      let width = max(1, pixelWidth)
      let height = max(1, pixelHeight)
      guard
        let context = CGContext(
          data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
          space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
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
      drawSpellingMarks(in: context, rect: rect)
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

    @objc private func didPanAttachmentResizeHandle(_ gesture: UIPanGestureRecognizer) {
      let point = gesture.location(in: self)
      switch gesture.state {
      case .began:
        _ = beginAttachmentResizeDrag(at: point)
      case .changed:
        updateAttachmentResizeDrag(to: point)
      case .ended:
        endAttachmentResizeDrag()
      case .cancelled, .failed:
        cancelAttachmentResizeDrag()
      default:
        break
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
      render()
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
        render()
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
        refresh(scrollsToCaret: false)
        if model.marked == nil { postAccessibilityLayoutChangedIfNeeded() }
        onEdit?()
        onBridgeStateChange?()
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
      let last = layout.position(at: CGPoint(x: max(rect.maxX, layout.width), y: rect.maxY))
        .paragraph
      guard first <= last else { return }
      let activeColor = CGColor(
        srgbRed: 1.0, green: 0.72, blue: 0.0, alpha: layout.theme.isDark ? 0.55 : 0.65)
      let passiveColor = CGColor(
        srgbRed: 1.0, green: 0.85, blue: 0.0, alpha: layout.theme.isDark ? 0.28 : 0.30)
      for (index, match) in searchHighlightMatches.enumerated() {
        guard match.end.paragraph >= first, match.start.paragraph <= last else { continue }
        guard match.start.paragraph >= 0, match.end.paragraph < model.document.count else {
          continue
        }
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
      let showsCaret = !isReadOnly && isFirstResponder && model.selection == nil
      caretLayer.isHidden = !showsCaret
      guard showsCaret else { return }
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      caretLayer.frame = caretFrame
      CATransaction.commit()
    }

    private func updateTextInteraction() {
      if let existing = textInteraction {
        removeInteraction(existing)
      }
      let interaction = UITextInteraction(for: isReadOnly ? .nonEditable : .editable)
      interaction.textInput = self
      addInteraction(interaction)
      textInteraction = interaction
    }

    @objc private func tapped(_ gesture: UITapGestureRecognizer) {
      let point = gesture.location(in: self)
      let hadMarkedText = model.marked != nil
      if hadMarkedText {
        inputDelegate?.textWillChange(self)
        inputDelegate?.selectionWillChange(self)
        if isReadOnly {
          model.cancelComposition()
        } else {
          edit { model.commitMarked() }
        }
        inputDelegate?.selectionDidChange(self)
        inputDelegate?.textDidChange(self)
      }
      if !hadMarkedText, let headingIndex = layout.headingFoldHit(at: point),
        toggleHeadingFold(at: headingIndex)
      {
        return
      }
      if !isReadOnly, let paragraph = layout.checkboxHit(at: point) {
        if !isFirstResponder { _ = becomeFirstResponder() }
        inputDelegate?.textWillChange(self)
        inputDelegate?.selectionWillChange(self)
        edit { model.toggleTask(paragraph: paragraph) }
        inputDelegate?.selectionDidChange(self)
        inputDelegate?.textDidChange(self)
        return
      }
      if !hadMarkedText, let onAttachmentActivate,
        let attachmentHit = layout.attachmentHit(at: point)
      {
        onAttachmentActivate(attachmentHit.reference)
        return
      }
      let position = layout.position(at: point)
      if !hadMarkedText, model.marked == nil, model.selection == nil {
        if isReadOnly || !isFirstResponder, activateLink(at: position) {
          return
        }
        if activateFootnote(at: position) || activateMath(at: point) {
          return
        }
      }
      guard !hadMarkedText, isFirstResponder, model.selection == nil, model.marked == nil,
        position == model.caret
      else { return }
      let rect = caretFrame
      let configuration = UIEditMenuConfiguration(
        identifier: nil, sourcePoint: CGPoint(x: rect.midX, y: rect.minY))
      editMenuInteraction.presentEditMenu(with: configuration)
    }

    private func foldableHeadingParagraphForCaret() -> Int? {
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

    @discardableResult
    private func applyTraits() -> Bool {
      let target: NoteTheme
      if let customTheme {
        target = customTheme
      } else {
        let isDark = traitCollection.userInterfaceStyle == .dark
        let bodySize = UIFontMetrics(forTextStyle: .body).scaledValue(
          for: 17, compatibleWith: traitCollection)
        target = .standard(dark: isDark, bodySize: bodySize)
      }
      let current = layout.theme
      let didChange =
        target.identifier != current.identifier || target.bodySize != current.bodySize
        || target.isDark != current.isDark
      if didChange {
        layout.setTheme(target)
      }
      return didChange
    }

    // MARK: Positions

    private static func makeDocumentID() -> UUID { Live.makeDocumentID() }

    private static func makeModel(
      markdown: String, attachmentAdapters: [any AttachmentSyntaxAdapterProtocol]
    ) -> EditorModel {
      let document = NoteDocument(
        source: markdown, codec: GFMMarkdownCodec(attachmentAdapters: attachmentAdapters))
      return EditorModel(document: document, history: Live.makeHistory())
    }

    private static func areUTF8BytesEqual(_ lhs: String, _ rhs: String) -> Bool {
      let contiguousResult = lhs.utf8.withContiguousStorageIfAvailable { lhsBuffer in
        rhs.utf8.withContiguousStorageIfAvailable { rhsBuffer -> Bool in
          guard lhsBuffer.count == rhsBuffer.count else { return false }
          if lhsBuffer.baseAddress == rhsBuffer.baseAddress { return true }
          return lhsBuffer.elementsEqual(rhsBuffer)
        }
      }
      if let isEqual = contiguousResult ?? nil {
        return isEqual
      }
      return lhs.utf8.elementsEqual(rhs.utf8)
    }

    private func observeMarkdownChanges() {
      model.onEdit = { [weak self] in
        guard let self, !isInsideEdit else { return }
        scheduleExport(shouldNotifyMetrics: true)
      }
    }

    @discardableResult
    private func scheduleExport(shouldNotifyMetrics: Bool) -> Double {
      guard model.marked == nil else {
        pendingExport?.cancel()
        pendingExport = nil
        return 0
      }
      switch exportStrategy {
      case .immediate:
        guard exportedRevision != model.revision else { return 0 }
        exportedRevision = model.revision
        return exportNow(shouldNotifyMetrics: shouldNotifyMetrics)
      case .debounced(let duration):
        if duration <= .zero {
          guard exportedRevision != model.revision else { return 0 }
          exportedRevision = model.revision
          return exportNow(shouldNotifyMetrics: shouldNotifyMetrics)
        }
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
          self?.exportNow(shouldNotifyMetrics: true)
        }
        return 0
      }
    }

    @discardableResult
    private func exportNow(shouldNotifyMetrics: Bool) -> Double {
      guard model.marked == nil else { return 0 }
      let clock = ContinuousClock()
      let start = clock.now
      let markdown = exportedMarkdown
      let exportMilliseconds = (clock.now - start).milliseconds
      metrics.exportMilliseconds = exportMilliseconds
      if shouldNotifyMetrics {
        notifyMetrics()
      }
      if !Self.areUTF8BytesEqual(markdown, lastMarkdown) {
        lastMarkdown = markdown
        onMarkdownChange?(markdown)
      }
      return exportMilliseconds
    }

    private func notifyMetrics() {
      onMetrics?(metrics)
      onBridgeMetrics?(metrics)
    }

    private func applyDefaultAccessibilityLocalization() {
      let label = localization.resolve(
        key: "editor.accessibility.label",
        defaultValue: "Note",
        fallback: String(
          localized: "editor.accessibility.label", defaultValue: "Note", bundle: .module)
      )
      let hint = localization.resolve(
        key: "editor.accessibility.hint",
        defaultValue: "Editable text area",
        fallback: String(
          localized: "editor.accessibility.hint", defaultValue: "Editable text area",
          bundle: .module)
      )
      if accessibilityLabel == nil || accessibilityLabel == defaultAccessibilityLabel {
        accessibilityLabel = label
      }
      if accessibilityHint == nil || accessibilityHint == defaultAccessibilityHint {
        accessibilityHint = hint
      }
      defaultAccessibilityLabel = label
      defaultAccessibilityHint = hint
    }

    private func pasteboardMarkdown() -> String? {
      let pasteboard = UIPasteboard.general
      let types = [Self.markdownPasteboardType, Self.legacyMarkdownPasteboardType]
      for type in types {
        if let value = pasteboard.value(forPasteboardType: type) as? String {
          return value
        }
        if let data = pasteboard.data(forPasteboardType: type),
          let text = String(data: data, encoding: .utf8)
        {
          return text
        }
      }
      return nil
    }

    private func pasteboardHTML() -> String? {
      let pasteboard = UIPasteboard.general
      if let value = pasteboard.value(forPasteboardType: UTType.html.identifier) as? String,
        !value.isEmpty
      {
        return value
      }
      if let data = pasteboard.data(forPasteboardType: UTType.html.identifier),
        let html = String(data: data, encoding: .utf8),
        !html.isEmpty
      {
        return html
      }
      return nil
    }

    private func clampedRange(_ range: Range<Int>) -> Range<Int> {
      let total = model.linearLength
      let lower = min(max(range.lowerBound, 0), total)
      let upper = min(max(range.upperBound, lower), total)
      return lower..<upper
    }

    private func clampedSelectionRange(_ range: NSRange, maxLength: Int) -> Range<Int> {
      let limit = max(0, maxLength)
      guard range.location != NSNotFound else { return limit..<limit }
      let lower = min(max(range.location, 0), limit)
      let length = max(0, range.length)
      let (end, isOverflow) = range.location.addingReportingOverflow(length)
      let upper = isOverflow ? limit : min(max(end, lower), limit)
      return lower..<upper
    }

    // MARK: Spell Checking

    private func refreshSpellChecking() {
      annotations.removeAll()
      if isSpellCheckingEnabled { checkVisibleSpelling() }
      render()
    }

    private func updateSpellingAfterEdit(paragraphCountBefore: Int) {
      guard isSpellCheckingEnabled, model.marked == nil else { return }
      if model.document.count != paragraphCountBefore {
        checkVisibleSpelling()
      } else {
        checkSpelling(inParagraph: model.caret.paragraph)
      }
    }

    private func checkVisibleSpelling() {
      guard isSpellCheckingEnabled, model.document.count > 0 else { return }
      let visible = visibleContentRect
      let first = layout.position(at: CGPoint(x: 0, y: visible.minY)).paragraph
      let last = layout.position(at: CGPoint(x: max(visible.maxX, layout.width), y: visible.maxY))
        .paragraph
      guard first <= last else { return }
      for paragraph in first...last { checkSpelling(inParagraph: paragraph) }
    }

    private func checkSpelling(inParagraph paragraphIndex: Int) {
      guard paragraphIndex >= 0, paragraphIndex < model.document.count else { return }
      let paragraph = model.document.paragraphs[paragraphIndex]
      let length = paragraph.length
      let base = model.linearStart(of: paragraphIndex)
      guard length > 0 else { return }
      let fullRange = base..<(base + length)
      annotations.remove(Self.spellingAnnotationKey, in: fullRange, model: model)
      guard !isCodeBlock(paragraphIndex), model.marked?.paragraph != paragraphIndex else { return }

      let text = paragraph.content.string
      let totalLength = (text as NSString).length
      guard totalLength > 0 else { return }
      let codeRanges = paragraph.content.spans
        .filter { $0.style == .code }
        .map(\.range)
      let language = spellCheckLanguage()
      var cursor = 0
      while cursor < totalLength {
        let misspelled = textChecker.rangeOfMisspelledWord(
          in: text, range: NSRange(location: 0, length: totalLength),
          startingAt: cursor, wrap: false, language: language)
        guard misspelled.location != NSNotFound, misspelled.location >= 0, misspelled.length > 0
        else { break }
        let (end, isOverflow) = misspelled.location.addingReportingOverflow(misspelled.length)
        let upper = isOverflow ? totalLength : min(end, totalLength)
        guard misspelled.location < upper else { break }
        let wordRange = misspelled.location..<upper
        if !codeRanges.contains(where: { $0.overlaps(wordRange) }) {
          let linear = (base + wordRange.lowerBound)..<(base + wordRange.upperBound)
          annotations.set([Self.spellingAnnotationKey: "1"], in: linear, model: model)
        }
        cursor = wordRange.upperBound
      }
    }

    private func isCodeBlock(_ paragraph: Int) -> Bool {
      switch model.document.paragraphs[paragraph].content.block.kind {
      case .fence, .code, .tableDelimiter, .rule: return true
      default: return false
      }
    }

    private func spellCheckLanguage() -> String {
      let available = UITextChecker.availableLanguages
      let candidates = [textInputMode?.primaryLanguage, Locale.preferredLanguages.first]
        .compactMap { $0 }
      for candidate in candidates {
        let normalized = candidate.replacingOccurrences(of: "-", with: "_")
        if available.contains(normalized) { return normalized }
        let prefix = String(normalized.prefix(2))
        if let match = available.first(where: { $0.hasPrefix(prefix) }) { return match }
      }
      return available.first ?? "en_US"
    }

    private func drawSpellingMarks(in context: CGContext, rect: CGRect) {
      guard isSpellCheckingEnabled, model.document.count > 0 else { return }
      let first = layout.position(at: CGPoint(x: 0, y: rect.minY)).paragraph
      let last = layout.position(at: CGPoint(x: rect.maxX, y: rect.maxY)).paragraph
      guard first <= last else { return }
      let underlineColor = UIColor.systemRed.resolvedColor(with: traitCollection).cgColor
      for paragraph in first...last where model.marked?.paragraph != paragraph {
        for run in annotations.runs(paragraph: paragraph, model: model) {
          guard run.values[Self.spellingAnnotationKey] != nil else { continue }
          let rects = layout.selectionRects(
            from: TextPosition(paragraph: paragraph, offset: run.range.lowerBound),
            to: TextPosition(paragraph: paragraph, offset: run.range.upperBound), model: model,
            in: rect)
          for line in rects where line.intersects(rect) {
            drawDottedUnderline(
              in: context, from: line.minX, to: line.maxX, y: line.maxY - 2, color: underlineColor)
          }
        }
      }
    }

    private func drawDottedUnderline(
      in context: CGContext, from x0: CGFloat, to x1: CGFloat, y: CGFloat, color: CGColor
    ) {
      context.saveGState()
      context.setStrokeColor(color)
      context.setLineWidth(2)
      context.setLineCap(.round)
      context.setLineDash(phase: 0, lengths: [0.01, 4])
      context.move(to: CGPoint(x: x0 + 1, y: y))
      context.addLine(to: CGPoint(x: x1, y: y))
      context.strokePath()
      context.restoreGState()
    }

    // MARK: Accessibility

    private func postAccessibilityLayoutChangedIfNeeded() {
      guard UIAccessibility.isVoiceOverRunning, canPostAccessibilityNotification() else { return }
      UIAccessibility.post(notification: .layoutChanged, argument: nil)
    }

    private func postAccessibilityAnnouncementIfNeeded(_ message: String) {
      guard UIAccessibility.isVoiceOverRunning, !message.isEmpty,
        canPostAccessibilityNotification()
      else { return }
      UIAccessibility.post(notification: .announcement, argument: message)
    }

    private func notifyAccessibilitySelectionChanged() {
      guard UIAccessibility.isVoiceOverRunning else { return }
      let selection = model.linearSelection
      guard selection != lastAnnouncedSelection else { return }
      lastAnnouncedSelection = selection
      if selection.isEmpty {
        postAccessibilityLayoutChangedIfNeeded()
        return
      }
      guard let selectedText = model.selectedPlainText(), !selectedText.isEmpty else { return }
      let preview = selectedText.count > 80 ? String(selectedText.prefix(80)) : selectedText
      postAccessibilityAnnouncementIfNeeded(preview)
    }

    private func canPostAccessibilityNotification() -> Bool {
      let now = ContinuousClock.now
      if let last = lastAccessibilityNotificationAt,
        now - last < Self.accessibilityNotificationInterval
      {
        return false
      }
      lastAccessibilityNotificationAt = now
      return true
    }
  }

  extension NoteEditorView {
    package var isEditorFocused: Bool { isFirstResponder }
    package var hasPendingExport: Bool { pendingExport != nil }

    package var viewportVisibleRect: CGRect {
      CGRect(x: 0, y: contentOffset.y, width: bounds.width, height: bounds.height)
    }

    package func viewRect(forDocumentRect rect: CGRect) -> CGRect {
      let scale = zoomScale
      return CGRect(
        x: rect.minX * scale - contentOffset.x,
        y: rect.minY * scale - contentOffset.y,
        width: rect.width * scale,
        height: rect.height * scale
      )
    }

    package func scrollToViewportY(_ y: CGFloat, movesCaret: Bool) {
      if movesCaret {
        inputDelegate?.selectionWillChange(self)
      }
      prepareVisible(anchoredAt: max(0, y))
      render()
      updateCaret()
      if movesCaret {
        inputDelegate?.selectionDidChange(self)
        notifyAccessibilitySelectionChanged()
      }
      onBridgeStateChange?()
    }

    package func notifySelectionChange() {
      inputDelegate?.selectionWillChange(self)
      refresh(scrollsToCaret: true)
      inputDelegate?.selectionDidChange(self)
      notifyAccessibilitySelectionChanged()
      onBridgeStateChange?()
    }

    package func focusEditor() {
      _ = becomeFirstResponder()
      onBridgeStateChange?()
    }

    package func updateSearchHighlights(_ matches: [FindMatch], activeIndex: Int?) {
      guard searchHighlightMatches != matches || activeSearchMatchIndex != activeIndex else {
        return
      }
      searchHighlightMatches = matches
      activeSearchMatchIndex = activeIndex
      render()
    }

    package func updateHighlightedBlockRange(_ range: ClosedRange<Int>?) {
      guard highlightedBlockRange != range else { return }
      highlightedBlockRange = range
      render()
    }

    package func flushExport() {
      guard pendingExport != nil else { return }
      pendingExport?.cancel()
      pendingExport = nil
      guard model.marked == nil else { return }
      exportedRevision = model.revision
      exportNow(shouldNotifyMetrics: true)
    }

    package func refreshAfterAttachmentPreview() {
      prepareVisible()
      render()
      updateCaret()
      onBridgeStateChange?()
    }

    package func discardMarkedTextIfNeeded() {
      guard model.marked != nil else { return }
      inputDelegate?.textWillChange(self)
      inputDelegate?.selectionWillChange(self)
      model.cancelComposition()
      inputDelegate?.selectionDidChange(self)
      inputDelegate?.textDidChange(self)
    }

    package func finishMarkedTextIfNeeded() {
      guard model.marked != nil else { return }
      inputDelegate?.textWillChange(self)
      inputDelegate?.selectionWillChange(self)
      if isReadOnly {
        model.cancelComposition()
      } else {
        edit { model.commitMarked() }
      }
      inputDelegate?.selectionDidChange(self)
      inputDelegate?.textDidChange(self)
    }
  }
#endif
