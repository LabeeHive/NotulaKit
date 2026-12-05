import CoreGraphics
import Foundation
import NotulaKit
import NotulaMarkdownKit
import Testing

@testable import NotulaKitEditor

#if os(macOS)
  import AppKit
  @testable import NotulaKitAppKit
#endif

@MainActor
private final class StubAttachmentResizeHost: EditorHostProtocol {
  var isAlive = true
  let underlyingModel: EditorModel
  let underlyingLayout: NoteLayout
  let underlyingAttachmentResizer = EditorAttachmentResizer()
  var attachmentAdapters: [any AttachmentSyntaxAdapterProtocol]
  var isReadOnly = false
  var isFocused = true
  var isUpstream = false
  var hasPendingExport = false
  var flushExportCount = 0
  var previewRefreshCount = 0
  var onStateChange: (() -> Void)?
  var onBeforePaste: ((String?, TextPosition) -> Bool)?
  var onInterceptKey: ((EditorInterceptedKey) -> Bool)?
  var highlightedBlockRange: ClosedRange<Int>?

  var model: EditorModel? { isAlive ? underlyingModel : nil }
  var layout: NoteLayout? { isAlive ? underlyingLayout : nil }
  var attachmentResizer: EditorAttachmentResizer? {
    isAlive ? underlyingAttachmentResizer : nil
  }
  var visibleRect: CGRect { CGRect(x: 0, y: 0, width: underlyingLayout.width, height: 600) }

  init(
    markdown: String,
    attachmentAdapters: [any AttachmentSyntaxAdapterProtocol]
  ) {
    self.attachmentAdapters = attachmentAdapters
    let document = NoteDocument(
      source: markdown, codec: GFMMarkdownCodec(attachmentAdapters: attachmentAdapters))
    underlyingModel = EditorModel(
      document: document,
      history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
    underlyingLayout = NoteLayout(width: 480, theme: .standard(dark: false))
    underlyingLayout.update(underlyingModel)
    underlyingLayout.prepare(visible: CGRect(x: 0, y: 0, width: 480, height: 600))
  }

  init(
    contents: [LineContent],
    attachmentAdapters: [any AttachmentSyntaxAdapterProtocol]
  ) {
    self.attachmentAdapters = attachmentAdapters
    let document = NoteDocument(contents: contents)
    underlyingModel = EditorModel(
      document: document,
      history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
    underlyingLayout = NoteLayout(width: 480, theme: .standard(dark: false))
    underlyingLayout.update(underlyingModel)
    underlyingLayout.prepare(visible: CGRect(x: 0, y: 0, width: 480, height: 600))
  }

  func performEdit(_ action: () -> Void) {
    action()
    underlyingLayout.update(underlyingModel)
    onStateChange?()
  }

  func flushExport() {
    flushExportCount += 1
    hasPendingExport = false
  }

  func refreshAfterAttachmentPreview() {
    previewRefreshCount += 1
    onStateChange?()
  }

  func notifySelectionChange() {
    onStateChange?()
  }

  func scrollToViewportY(_ y: CGFloat, movesCaret: Bool) {}

  func focus() {
    isFocused = true
    onStateChange?()
  }

  func updateSearchHighlights(_ matches: [FindMatch], activeIndex: Int?) {}

  func updateHighlightedBlockRange(_ range: ClosedRange<Int>?) {
    highlightedBlockRange = range
  }

  func viewRect(forDocumentRect rect: CGRect) -> CGRect {
    rect
  }
}

private final class StubMediaKindAttachmentProvider: AttachmentProviderProtocol {
  var kinds: [String: AttachmentMediaKind]

  init(kinds: [String: AttachmentMediaKind]) {
    self.kinds = kinds
  }

  func cachedDescriptor(
    for reference: AttachmentReference, maxWidth: CGFloat
  ) -> AttachmentDescriptor {
    return AttachmentDescriptor(kind: kinds[reference.source] ?? .image, state: .ready)
  }

  func updateVisibleAttachments(
    visible: [AttachmentRequest], prefetch: [AttachmentRequest]
  ) {}

  func drawAttachment(
    _ reference: AttachmentReference, descriptor: AttachmentDescriptor,
    in context: CGContext, rect: CGRect, theme: NoteTheme
  ) -> Bool {
    true
  }
}

@MainActor
struct NotulaEditorAttachmentResizeTests {
  private static let documentID = UUID(uuidString: "00000000-0000-0000-0000-000000000601")!

  @Test func session_CurrentAttachmentAndAttachmentAt_ReturnsCommittedInfoAndIgnoresPreview() {
    // Arrange
    let adapters: [any AttachmentSyntaxAdapterProtocol] = [
      GFMAttachmentSyntaxAdapter(),
      ObsidianAttachmentSyntaxAdapter(),
    ]
    let markdown = """
      本文テキスト
      ![代替](photo.png "タイトル")
      ![[sized.png|240x120]]
      ![[plain.png]]
      """
    let session = NotulaEditorSession(documentID: Self.documentID)
    let host = StubAttachmentResizeHost(markdown: markdown, attachmentAdapters: adapters)
    session.attachHost(host)

    // Act
    host.underlyingModel.setCaret(TextPosition(paragraph: 0, offset: 0))
    let onText = session.attachments.currentAttachment

    host.underlyingModel.setCaret(TextPosition(paragraph: 1, offset: 0))
    let onGFM = session.attachments.currentAttachment

    host.underlyingModel.setCaret(TextPosition(paragraph: 2, offset: 0))
    let onSized = session.attachments.currentAttachment

    host.underlyingModel.select(
      anchor: TextPosition(paragraph: 1, offset: 0),
      head: TextPosition(paragraph: 2, offset: 0))
    let onMultiParagraph = session.attachments.currentAttachment

    let plainID = host.underlyingModel.document.paragraphs[3].id
    let previewOutcome = session.attachments.previewSize(
      AttachmentSizeHint(width: 320), forParagraphID: plainID)
    host.underlyingModel.setCaret(TextPosition(paragraph: 3, offset: 0))
    let currentDuringPreview = session.attachments.currentAttachment
    let directDuringPreview = session.attachments.attachment(at: 3)
    let outOfBounds = session.attachments.attachment(at: 99)
    let cancelOutcome = session.attachments.cancelPreview(forParagraphID: plainID)

    // Assert
    #expect(onText == nil)
    #expect(onGFM?.paragraph == 1)
    #expect(onGFM?.paragraphID == host.underlyingModel.document.paragraphs[1].id)
    #expect(onGFM?.reference.source == "photo.png")
    #expect(onGFM?.reference.alt == "代替")
    #expect(onGFM?.reference.title == "タイトル")
    #expect(onSized?.paragraph == 2)
    #expect(onSized?.reference.sizeHint == AttachmentSizeHint(width: 240, height: 120))
    #expect(onMultiParagraph == nil)
    #expect(previewOutcome.isPreviewed)
    #expect(currentDuringPreview?.reference.sizeHint == nil)
    #expect(directDuringPreview?.sizeHint == nil)
    #expect(outOfBounds == nil)
    #expect(cancelOutcome == .cancelled)
    #expect(host.previewRefreshCount == 2)
  }

  @Test func session_ClearSize_PreservesMetadataTargetsSingleDuplicateAndSupportsUndoRedo() {
    // Arrange
    let adapters: [any AttachmentSyntaxAdapterProtocol] = [
      GFMAttachmentSyntaxAdapter(),
      ObsidianAttachmentSyntaxAdapter(),
    ]
    let codec = GFMMarkdownCodec(attachmentAdapters: adapters)
    let gfmSized = AttachmentReference(
      source: "images/hero.png",
      alt: "ヒーロー画像",
      title: "見出しタイトル",
      sizeHint: AttachmentSizeHint(width: 280, height: 140),
      syntaxID: "gfm",
      rawOptions: nil)
    let obsidianSized = AttachmentReference(
      source: "dup.png",
      alt: "",
      title: nil,
      sizeHint: AttachmentSizeHint(width: 200, height: 100),
      syntaxID: "obsidian",
      rawOptions: "200x100")
    let host = StubAttachmentResizeHost(
      contents: [
        LineContent(block: BlockStyle(kind: .attachment(gfmSized))),
        LineContent(block: BlockStyle(kind: .attachment(obsidianSized))),
        LineContent(block: BlockStyle(kind: .attachment(obsidianSized))),
      ],
      attachmentAdapters: adapters)
    let session = NotulaEditorSession(documentID: Self.documentID)
    session.attachHost(host)
    let secondObsidianID = host.underlyingModel.document.paragraphs[2].id

    // Act
    let gfmClearOutcome = session.attachments.clearSize(paragraph: 0)
    let duplicateClearOutcome = session.attachments.clearSize(forParagraphID: secondObsidianID)
    let afterClear = host.underlyingModel.document.export(using: codec)
    let undoDuplicate = session.formatting.undo()
    let afterUndoDuplicate = host.underlyingModel.document.export(using: codec)
    let redoDuplicate = session.formatting.redo()
    let afterRedoDuplicate = host.underlyingModel.document.export(using: codec)
    let repeatedClear = session.attachments.clearSize(paragraph: 2)
    let invalidParagraph = session.attachments.clearSize(paragraph: 99)

    // Assert
    #expect(gfmClearOutcome == .applied)
    #expect(duplicateClearOutcome.isApplied)
    #expect(
      afterClear == """
        ![ヒーロー画像](images/hero.png "見出しタイトル")
        ![[dup.png|200x100]]
        ![[dup.png]]
        """)
    #expect(undoDuplicate == .applied)
    #expect(
      afterUndoDuplicate == """
        ![ヒーロー画像](images/hero.png "見出しタイトル")
        ![[dup.png|200x100]]
        ![[dup.png|200x100]]
        """)
    #expect(redoDuplicate == .applied)
    #expect(afterRedoDuplicate == afterClear)
    #expect(repeatedClear == .rejected(.noChange))
    #expect(invalidParagraph == .rejected(.invalidRange))
  }

  #if os(macOS)
    @Test func appKitHost_ExportDuringPreview_NeverLeaksPreviewDimensionsIntoMarkdown() {
      // Arrange
      let adapters: [any AttachmentSyntaxAdapterProtocol] = [ObsidianAttachmentSyntaxAdapter()]
      let initialMarkdown = "見出し\n![[photo.png|160]]"
      let textView = NoteTextView(markdown: initialMarkdown, attachmentAdapters: adapters)
      textView.isExportingImmediately = false
      textView.widthDidChange(480)
      var exportedSnapshots: [String] = []
      textView.onChange = { exportedSnapshots.append($0) }
      let session = NotulaEditorSession(documentID: Self.documentID)
      session.attachView(textView)
      let imageParagraphID = textView.model.document.paragraphs[1].id

      // Act
      textView.model.setCaret(TextPosition(paragraph: 0, offset: 3))
      textView.edit { textView.model.insert("追記") }
      let hadPendingBeforePreview = session.hasPendingExport

      let previewOutcome = session.attachments.previewSize(
        AttachmentSizeHint(width: 240), forParagraphID: imageParagraphID)
      let hasPendingRightAfterPreviewStart = session.hasPendingExport
      let hasActivePreview = session.attachments.hasActivePreview
      let exportedAfterPreviewStart = textView.lastExported

      textView.model.setCaret(TextPosition(paragraph: 0, offset: 5))
      textView.edit { textView.model.insert("さらに") }
      let hadPendingDuringPreview = session.hasPendingExport
      session.flushExport()
      let exportedWhenFlushedDuringPreview = textView.lastExported

      let commitOutcome = session.attachments.commitSize(
        AttachmentSizeHint(width: 240), forParagraphID: imageParagraphID)
      session.flushExport()
      let exportedAfterCommit = textView.lastExported

      // Assert
      #expect(hadPendingBeforePreview)
      #expect(previewOutcome.isPreviewed)
      #expect(!hasPendingRightAfterPreviewStart)
      #expect(hasActivePreview)
      #expect(exportedAfterPreviewStart == "見出し追記\n![[photo.png|160]]")
      #expect(!exportedAfterPreviewStart.contains("240"))
      #expect(hadPendingDuringPreview)
      #expect(exportedWhenFlushedDuringPreview == "見出し追記さらに\n![[photo.png|160]]")
      #expect(!exportedWhenFlushedDuringPreview.contains("240"))
      #expect(!exportedSnapshots.dropLast().contains(where: { $0.contains("240") }))
      #expect(commitOutcome.isApplied)
      #expect(!session.attachments.hasActivePreview)
      #expect(exportedAfterCommit == "見出し追記さらに\n![[photo.png|240]]")
    }

    @Test func appKitHost_DragResizeHandle_PreviewsLiveCommitsInSingleUndoAndRestoresOnUndo() {
      // Arrange
      let adapters: [any AttachmentSyntaxAdapterProtocol] = [ObsidianAttachmentSyntaxAdapter()]
      let source = "本文\n![[photo.png|160]]"
      let (window, textView) = makeMountedTextView(markdown: source, attachmentAdapters: adapters)
      defer { window.orderOut(nil) }
      let session = NotulaEditorSession(documentID: Self.documentID)
      session.attachView(textView)
      textView.model.setCaret(TextPosition(paragraph: 0, offset: 0))
      let initialCaret = textView.model.caret
      let handleRect = textView.layout.attachmentResizeHandleRect(forParagraph: 1)
      let initialHeight = textView.layout.layout(1).height

      // Act
      let startPoint = handleRect.map { CGPoint(x: $0.midX, y: $0.midY) }
      let draggedPoint = startPoint.map { CGPoint(x: $0.x + 60, y: $0.y) }
      if let startPoint {
        sendMouseEvent(.leftMouseDown, at: startPoint, in: textView, window: window)
      }
      let caretAfterMouseDown = textView.model.caret
      if let draggedPoint {
        sendMouseEvent(.leftMouseDragged, at: draggedPoint, in: textView, window: window)
      }
      let hasPreviewDuringDrag = session.attachments.hasActivePreview
      let canUndoDuringDrag = textView.model.history.canUndo
      let heightDuringDrag = textView.layout.layout(1).height
      let exportedDuringDrag = textView.lastExported

      if let draggedPoint {
        sendMouseEvent(.leftMouseUp, at: draggedPoint, in: textView, window: window)
      }
      let hasPreviewAfterMouseUp = session.attachments.hasActivePreview
      let historyDepthAfterCommit = textView.model.history.depth
      session.flushExport()
      let exportedAfterCommit = textView.lastExported

      let undoOutcome = session.formatting.undo()
      session.flushExport()
      let exportedAfterUndo = textView.lastExported

      // Assert
      #expect(handleRect != nil)
      #expect(caretAfterMouseDown == initialCaret)
      #expect(hasPreviewDuringDrag)
      #expect(!canUndoDuringDrag)
      #expect(heightDuringDrag > initialHeight)
      #expect(exportedDuringDrag == source)
      #expect(!hasPreviewAfterMouseUp)
      #expect(historyDepthAfterCommit == 1)
      #expect(exportedAfterCommit == "本文\n![[photo.png|220]]")
      #expect(undoOutcome == .applied)
      #expect(exportedAfterUndo == source)
    }

    @Test func appKitHost_CancelDragReadOnlyAndNonImage_GuardsAndRestoresCleanly() {
      // Arrange
      let adapters: [any AttachmentSyntaxAdapterProtocol] = [ObsidianAttachmentSyntaxAdapter()]
      let source = "本文\n![[photo.png|160]]\n![[paper.pdf]]"
      let (window, textView) = makeMountedTextView(markdown: source, attachmentAdapters: adapters)
      defer { window.orderOut(nil) }
      let provider = StubMediaKindAttachmentProvider(kinds: [
        "photo.png": .image,
        "paper.pdf": .pdf(pageCount: 2),
      ])
      textView.attachmentProvider = provider
      let session = NotulaEditorSession(documentID: Self.documentID)
      session.attachView(textView)
      let imageHandle = textView.layout.attachmentResizeHandleRect(forParagraph: 1)
      let pdfHandle = textView.layout.attachmentResizeHandleRect(forParagraph: 2)

      // Act
      if let imageHandle {
        let start = CGPoint(x: imageHandle.midX, y: imageHandle.midY)
        let dragged = CGPoint(x: start.x + 80, y: start.y)
        sendMouseEvent(.leftMouseDown, at: start, in: textView, window: window)
        sendMouseEvent(.leftMouseDragged, at: dragged, in: textView, window: window)
      }
      let hadPreviewBeforeEscape = session.attachments.hasActivePreview
      if let escapeEvent = NSEvent.keyEvent(
        with: .keyDown,
        location: .zero,
        modifierFlags: [],
        timestamp: 0,
        windowNumber: window.windowNumber,
        context: nil,
        characters: "\u{1B}",
        charactersIgnoringModifiers: "\u{1B}",
        isARepeat: false,
        keyCode: 53)
      {
        textView.keyDown(with: escapeEvent)
      }
      let hasPreviewAfterEscape = session.attachments.hasActivePreview
      let canUndoAfterEscape = textView.model.history.canUndo

      if let imageHandle {
        let start = CGPoint(x: imageHandle.midX, y: imageHandle.midY)
        let dragged = CGPoint(x: start.x + 80, y: start.y)
        sendMouseEvent(.leftMouseDown, at: start, in: textView, window: window)
        sendMouseEvent(.leftMouseDragged, at: dragged, in: textView, window: window)
      }
      textView.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
      let hasPreviewAfterCancelOp = session.attachments.hasActivePreview

      textView.isReadOnly = true
      if let imageHandle {
        let start = CGPoint(x: imageHandle.midX, y: imageHandle.midY)
        let dragged = CGPoint(x: start.x + 80, y: start.y)
        sendMouseEvent(.leftMouseDown, at: start, in: textView, window: window)
        sendMouseEvent(.leftMouseDragged, at: dragged, in: textView, window: window)
        sendMouseEvent(.leftMouseUp, at: dragged, in: textView, window: window)
      }
      let hasPreviewInReadOnly = session.attachments.hasActivePreview
      let imageID = textView.model.document.paragraphs[1].id
      let readOnlyPreview = session.attachments.previewSize(
        AttachmentSizeHint(width: 240), forParagraphID: imageID)
      let readOnlyClear = session.attachments.clearSize(paragraph: 1)

      textView.isReadOnly = false
      if let imageHandle {
        let start = CGPoint(x: imageHandle.midX, y: imageHandle.midY)
        let dragged = CGPoint(x: start.x + 80, y: start.y)
        sendMouseEvent(.leftMouseDown, at: start, in: textView, window: window)
        sendMouseEvent(.leftMouseDragged, at: dragged, in: textView, window: window)
      }
      textView.load(markdown: "新しい文書")
      let hasPreviewAfterLoad = session.attachments.hasActivePreview

      // Assert
      #expect(imageHandle != nil)
      #expect(pdfHandle == nil)
      #expect(hadPreviewBeforeEscape)
      #expect(!hasPreviewAfterEscape)
      #expect(!canUndoAfterEscape)
      #expect(!hasPreviewAfterCancelOp)
      #expect(!hasPreviewInReadOnly)
      #expect(readOnlyPreview == .rejected(.readOnly))
      #expect(readOnlyClear == .rejected(.readOnly))
      #expect(!hasPreviewAfterLoad)
      #expect(textView.lastExported == "新しい文書")
    }

    private func makeMountedTextView(
      markdown: String,
      attachmentAdapters: [any AttachmentSyntaxAdapterProtocol]
    ) -> (NSWindow, NoteTextView) {
      let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 480, height: 420))
      let textView = NoteTextView(markdown: markdown, attachmentAdapters: attachmentAdapters)
      textView.isExportingImmediately = false
      scrollView.documentView = textView
      let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 480, height: 420),
        styleMask: [.titled],
        backing: .buffered,
        defer: false)
      window.contentView = scrollView
      window.layoutIfNeeded()
      textView.widthDidChange(scrollView.contentView.bounds.width)
      return (window, textView)
    }

    private func sendMouseEvent(
      _ type: NSEvent.EventType,
      at viewPoint: CGPoint,
      in textView: NoteTextView,
      window: NSWindow
    ) {
      let windowPoint = textView.convert(viewPoint, to: nil)
      guard
        let event = NSEvent.mouseEvent(
          with: type,
          location: windowPoint,
          modifierFlags: [],
          timestamp: 0,
          windowNumber: window.windowNumber,
          context: nil,
          eventNumber: 0,
          clickCount: 1,
          pressure: 1)
      else {
        Issue.record("Failed to construct NSEvent for \(type)")
        return
      }
      switch type {
      case .leftMouseDown:
        textView.mouseDown(with: event)
      case .leftMouseDragged:
        textView.mouseDragged(with: event)
      case .leftMouseUp:
        textView.mouseUp(with: event)
      default:
        break
      }
    }
  #endif
}
